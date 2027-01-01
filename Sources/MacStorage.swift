import Darwin
import Foundation

// Each location owns a disjoint subtree. The overview measures allocated blocks,
// while the existing folder browser reports logical file sizes.
struct MacStorage {
  enum Area: String {
    case downloads = "Downloads"
    case documents = "Documents"
    case desktop = "Desktop"
    case projects = "Projects"
    case machines = "Virtual machines"
    case developer = "Developer tools"
    case caches = "User caches"
    case apps = "Applications"
    case support = "Application support"
    case backups = "Backups"
    case media = "Photos, music & movies"
    case assistants = "Developer assistants"

    var advice: String {
      switch self {
      case .downloads: "Check old installers and archives. Keep anything you cannot download again."
      case .caches: "Use each app’s cache controls. Cached files can return."
      case .developer:
        "Review unused simulators in Xcode settings. Keep archives needed for releases."
      case .machines: "Disk images may contain databases. Manage them with their VM tools."
      case .projects: "Check generated builds and renders. Keep source files and original assets."
      case .apps: "Review unused apps and use the developer’s uninstaller where available."
      case .support, .assistants:
        "May include account data, settings and conversation history. Use the app’s own controls."
      case .backups: "Verify another working backup before making changes."
      case .media: "Manage libraries through their apps. Keep originals."
      default: "Check for redundant exports. Confirm your originals first."
      }
    }
    var personal: Bool { [.downloads, .desktop, .documents, .projects].contains(self) }
  }

  struct Location {
    let area: Area
    let url: URL
    var bytes: Int64 = 0
    var skipped = 0
    var limited = false
    var largestFolders = [DiskReport.Item]()
    mutating func recordFolder(_ path: String, size: Int64) {
      guard size > 0, largestFolders.count < 5 || size > (largestFolders.last?.bytes ?? 0) else {
        return
      }
      largestFolders.append(
        .init(id: URL(fileURLWithPath: path, isDirectory: true), bytes: size, directory: true))
      largestFolders.sort { $0.bytes > $1.bytes }
      if largestFolders.count > 5 { largestFolders.removeLast() }
    }
  }

  static func locations(home: URL) -> [Location] {
    let paths: [(Area, String)] = [
      (.downloads, "Downloads"), (.machines, ".lima"), (.caches, "Library/Caches"),
      (.developer, "Library/Developer"), (.documents, "Documents"), (.desktop, "Desktop"),
      (.projects, "Projects"), (.apps, "Applications"), (.apps, "/Applications"),
      (.backups, "Backups"), (.media, "Pictures"), (.media, "Music"), (.media, "Movies"),
      (.support, "Library/Application Support"), (.assistants, ".codex"), (.assistants, ".claude"),
      (.developer, ".npm"), (.developer, ".cache"),
    ]
    return paths.map { area, path in
      Location(
        area: area,
        url: path.hasPrefix("/")
          ? URL(fileURLWithPath: path, isDirectory: true)
          : home.appendingPathComponent(path, isDirectory: true))
    }
  }

  struct Match: Identifiable {
    let id: URL
    let other: URL
    let size: Int64
  }
  var locations = [Location]()
  var installers = DiskReport.Bucket()
  var matches = [Match]()
  var verified = false
  var verificationLimited = false
  var unreadable = 0
  var scanned: Int64 { locations.reduce(0) { $0 + $1.bytes } }
  func remainder(used: Int64) -> Int64 { max(0, used - scanned) }
  var totals: [(area: Area, bytes: Int64)] {
    Dictionary(grouping: locations, by: \.area).map { key, items in
      (area: key, bytes: items.reduce(Int64(0)) { $0 + $1.bytes })
    }.sorted { $0.bytes == $1.bytes ? $0.area.rawValue < $1.area.rawValue : $0.bytes > $1.bytes }
  }

  static func scan(
    _ roots: [Location], device: dev_t, verify: Bool,
    limit: Int? = nil, readBudget: Int64 = 4_000_000_000,
    progress: @Sendable (String) -> Void = { _ in }
  ) throws -> Self {
    let scanner = StorageWalk(device: device, verify: verify)
    for var root in roots {
      try Task.checkCancellation()
      progress(root.area.rawValue)
      scanner.remaining =
        limit ?? ([.apps, .projects, .caches].contains(root.area) ? 500_000 : 100_000)
      let fd = open(root.url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
      if fd < 0 {
        if errno == ENOENT { continue }
        root.skipped += 1
      } else {
        try scanner.visit(fd, root.url.path, &root, depth: 0, personal: root.area.personal)
      }
      scanner.report.locations.append(root)
    }
    if verify {
      scanner.report.verified = true
      progress("Comparing local files")
      try scanner.compare(budget: readBudget)
    }
    return scanner.report
  }
}

private final class StorageWalk {
  let device: dev_t
  let verify: Bool
  let cutoff = Date().addingTimeInterval(-30 * 86400)
  var remaining = 0
  var report = MacStorage()
  var links = Set<ino_t>()
  var candidates = [Int64: [String]]()
  var retained = 0

  init(device: dev_t, verify: Bool) {
    self.device = device
    self.verify = verify
  }

  // Consume the descriptor even on cancellation. Bound work independently per
  // location so a large project tree cannot crowd out all the other categories.
  func visit(
    _ fd: Int32, _ path: String, _ root: inout MacStorage.Location, depth: Int, personal: Bool
  ) throws {
    var dirInfo = stat()
    guard depth < 64, fstat(fd, &dirInfo) == 0, dirInfo.st_dev == device,
      let stream = fdopendir(fd)
    else {
      close(fd)
      root.skipped += 1
      return
    }
    defer { closedir(stream) }
    while true {
      try Task.checkCancellation()
      errno = 0
      guard let entry = readdir(stream) else {
        if errno != 0 { root.skipped += 1 }
        return
      }
      let name = withUnsafeBytes(of: &entry.pointee.d_name) {
        String(validatingCString: $0.baseAddress!.assumingMemoryBound(to: CChar.self))
      }
      guard let name else {
        root.skipped += 1
        continue
      }
      if name == "." || name == ".." { continue }
      guard remaining > 0 else {
        root.limited = true
        return
      }
      remaining -= 1
      var info = stat()
      guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0, info.st_dev == device else {
        root.skipped += 1
        continue
      }
      if info.st_flags & UInt32(SF_DATALESS) != 0 {
        root.skipped += 1
        continue
      }
      if info.st_mode & S_IFMT == S_IFDIR {
        let child = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard child >= 0 else {
          root.skipped += 1
          continue
        }
        let eligible =
          personal && !name.hasPrefix(".")
          && ![
            ".app", ".bundle", ".photoslibrary", ".framework", ".xcodeproj", ".pkg", ".vmwarevm",
          ].contains(where: name.lowercased().hasSuffix)
        let previous = root.bytes
        try visit(child, path + "/" + name, &root, depth: depth + 1, personal: eligible)
        if depth == 0 { root.recordFolder(path + "/" + name, size: root.bytes - previous) }
        if root.limited { return }
        continue
      }
      guard info.st_mode & S_IFMT == S_IFREG else { continue }
      if info.st_nlink > 1 {
        guard links.count < 20_000 else {
          root.skipped += 1
          continue
        }
        guard links.insert(info.st_ino).inserted else { continue }
      }
      let allocated = info.st_blocks * 512
      root.bytes += allocated
      guard personal, info.st_nlink == 1, !name.hasPrefix("."), allocated > 0 else { continue }
      if root.area == .downloads {
        let modified = Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec))
        if modified <= cutoff, StorageKind.classify((name as NSString).pathExtension) == .installers
        {
          report.installers.add(
            .init(
              id: URL(fileURLWithPath: path + "/" + name), bytes: allocated, directory: false,
              modified: modified))
        }
      }
      if verify && info.st_size >= 1_000_000 {
        if retained < 20_000 {
          candidates[info.st_size, default: []].append(path + "/" + name)
          retained += 1
        } else {
          report.verificationLimited = true
        }
      }
    }
  }

  // A size match alone is never reported. Compare in bounded chunks, verify
  // identities and re-check metadata after reading. Skip ambiguous links.
  func compare(budget: Int64) throws {
    var left = budget
    var attempts = 0
    for size in candidates.keys.sorted(by: >) {
      guard let paths = candidates[size], paths.count > 1 else { continue }
      var representatives = [String]()
      for path in paths {
        try Task.checkCancellation()
        var matched = false
        for other in representatives {
          attempts += 1
          guard attempts <= 5000, report.matches.count < 100 else {
            report.verificationLimited = true
            return
          }
          if size > left / 2 {
            report.verificationLimited = true
            break
          }
          if try identical(path, other, size: size, left: &left) {
            report.matches.append(
              .init(id: URL(fileURLWithPath: path), other: URL(fileURLWithPath: other), size: size))
            matched = true
            break
          }
        }
        if !matched { representatives.append(path) }
      }
    }
  }

  private func identical(_ a: String, _ b: String, size: Int64, left: inout Int64) throws -> Bool {
    func valid(_ s: stat) -> Bool {
      s.st_dev == device && s.st_mode & S_IFMT == S_IFREG && s.st_nlink == 1 && s.st_size == size
        && s.st_flags & UInt32(SF_DATALESS) == 0
    }
    func unchanged(_ path: String, _ before: stat) -> Bool {
      var now = stat()
      return lstat(path, &now) == 0 && valid(now) && now.st_ino == before.st_ino
        && now.st_ctimespec.tv_sec == before.st_ctimespec.tv_sec
        && now.st_ctimespec.tv_nsec == before.st_ctimespec.tv_nsec
    }
    let flags = O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC
    let x = open(a, flags)
    guard x >= 0 else {
      report.unreadable += 1
      return false
    }
    defer { close(x) }
    let y = open(b, flags)
    guard y >= 0 else {
      report.unreadable += 1
      return false
    }
    defer { close(y) }
    var s = stat()
    var r = stat()
    guard fstat(x, &s) == 0, fstat(y, &r) == 0, valid(s), valid(r), s.st_ino != r.st_ino else {
      report.unreadable += 1
      return false
    }
    var first = [UInt8](repeating: 0, count: 131072)
    var second = first
    var remaining = size
    while remaining > 0 {
      try Task.checkCancellation()
      let n = min(Int(remaining), first.count)
      left -= Int64(n * 2)
      guard read(x, &first, n) == n, read(y, &second, n) == n else {
        report.unreadable += 1
        return false
      }
      if memcmp(first, second, n) != 0 { return false }
      remaining -= Int64(n)
    }
    return unchanged(a, s) && unchanged(b, r)
  }
}

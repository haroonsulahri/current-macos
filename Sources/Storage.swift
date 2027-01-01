import SwiftUI

enum StorageKind: String, CaseIterable {
  case apps = "Apps"
  case video = "Videos"
  case pictures = "Images"
  case audio = "Audio"
  case archives = "Archives"
  case installers = "Installers & disk images"
  case documents = "Documents"
  case other = "Other files"

  static func classify(_ ext: String) -> Self {
    switch ext.lowercased() {
    case "mov", "mp4", "webm", "m4v", "avi", "mkv", "mpeg": return .video
    case "jpg", "jpeg", "png", "gif", "heic", "webp", "tiff", "svg", "dng", "psd": return .pictures
    case "mp3", "m4a", "wav", "aac", "flac", "aiff": return .audio
    case "zip", "7z", "rar", "tar", "gz", "xz", "bz2", "tgz": return .archives
    case "dmg", "pkg", "iso", "mpkg": return .installers
    case "pdf", "pages", "numbers", "key", "doc", "docx", "pptx", "xlsx", "csv", "txt", "md", "rtf":
      return .documents
    default: return .other
    }
  }

  var tint: Color {
    switch self {
    case .apps: .indigo
    case .video: .pink
    case .pictures: .orange
    case .audio: .purple
    case .archives: .teal
    case .installers: .blue
    case .documents: .green
    case .other: .gray
    }
  }
}

struct DiskReport {
  struct Bucket {
    var bytes: Int64 = 0
    var count = 0
    var largest = [Item]()
    mutating func add(_ item: Item) {
      bytes += item.bytes
      count += 1
      DiskReport.rank(item, in: &largest)
    }
  }
  var categories = [StorageKind: Bucket]()
  var review = Bucket()
  var kinds: [StorageKind] {
    categories.keys.sorted {
      let a = categories[$0]?.bytes ?? 0
      let b = categories[$1]?.bytes ?? 0
      return a == b ? $0.rawValue < $1.rawValue : a > b
    }
  }
  private static func rank(_ item: Item, in list: inout [Item]) {
    guard list.count < 30 || item.bytes > (list.last?.bytes ?? 0) else { return }
    list.insert(item, at: list.firstIndex { $0.bytes < item.bytes } ?? list.count)
    if list.count > 30 { list.removeLast() }
  }

  struct Item: Identifiable {
    let id: URL
    var bytes: Int64
    let directory: Bool
    var modified: Date? = nil
  }
  var entries = [Item]()
  var largest = [Item]()
  var files = 0, skipped = 0
  var bytes: Int64 = 0
  var limited = false

  // Sum logical file sizes. No file contents are opened, and no links followed.
  static func scan(_ root: URL, limit: Int = 200_000) throws -> Self {
    let keys: Set<URLResourceKey> = [
      .isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey, .volumeIdentifierKey,
    ]
    let base = try root.resourceValues(forKeys: keys)
    guard base.isDirectory == true, base.isSymbolicLink != true else {
      throw CocoaError(.fileReadUnsupportedScheme)
    }
    var report = Self()
    var top = [URL: Item]()
    var omitted = 0
    guard
      let walk = FileManager.default.enumerator(
        at: root, includingPropertiesForKeys: Array(keys), options: [],
        errorHandler: { _, _ in
          omitted += 1
          return true
        })
    else { throw CocoaError(.fileReadNoPermission) }
    let cutoff = Date().addingTimeInterval(-30 * 86400)
    let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    var appLevel: Int? =
      root.pathComponents.contains { $0.lowercased().hasSuffix(".app") } ? 0 : nil
    var count = 0
    var parent: URL?
    for case let file as URL in walk {
      try Task.checkCancellation()
      count += 1
      guard count <= limit else {
        report.limited = true
        break
      }
      if walk.level == 1 { parent = nil }
      guard let info = try? file.resourceValues(forKeys: keys), info.isSymbolicLink != true,
        info.volumeIdentifier?.isEqual(base.volumeIdentifier) == true
      else {
        walk.skipDescendants()
        omitted += 1
        continue
      }
      if walk.level == 1 {
        if top.count >= 10000 {
          report.limited = true
          break
        }
        parent = file
        top[file] = Item(id: file, bytes: 0, directory: info.isDirectory == true)
      }
      if let level = appLevel, walk.level <= level { appLevel = nil }
      if info.isDirectory == true, appLevel == nil, file.pathExtension.lowercased() == "app" {
        appLevel = walk.level
      }
      guard info.isRegularFile == true, let parent else { continue }
      guard let size = info.fileSize else {
        omitted += 1
        continue
      }
      let amount = Int64(size)
      report.bytes += amount
      report.files += 1
      top[parent]?.bytes += amount
      let item = Item(id: file, bytes: amount, directory: false)
      rank(item, in: &report.largest)
      let kind: StorageKind = appLevel == nil ? .classify(file.pathExtension) : .apps
      report.categories[kind, default: Bucket()].add(item)
      if kind != .apps, amount > 0,
        kind == .installers || kind == .archives
          || (amount >= 500_000_000 && file.deletingLastPathComponent() == downloads),
        let date = try? file.resourceValues(forKeys: [.contentModificationDateKey])
          .contentModificationDate,
        date <= cutoff
      {
        var candidate = item
        candidate.modified = date
        report.review.add(candidate)
      }
    }
    report.entries = top.values.sorted { $0.bytes > $1.bytes }
    report.skipped = omitted
    return report
  }
}

struct DiskPanel: View {
  let usage: StorageUsage?
  @State private var folder: URL?
  @State private var report: DiskReport?
  @State private var issue = ""
  @State private var scanning = false
  private enum Page: String, CaseIterable {
    case overview = "Overview"
    case folders = "Top level"
    case files = "Largest files"
    case review = "Review"
  }
  @State private var page = Page.overview
  @State private var selected: StorageKind?
  @State private var generation = UUID()
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("Storage analyzer").font(.title.bold())
        Spacer()
        if scanning {
          ProgressView().controlSize(.small)
          Button("Cancel") {
            folder = nil
            generation = UUID()
            scanning = false
          }
        } else {
          if folder != nil { Button("Rescan") { start(folder) } }
          Button("Home") { start(FileManager.default.homeDirectoryForCurrentUser) }
          Button("Downloads") {
            start(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first)
          }
          Button("Applications") { start(URL(fileURLWithPath: "/Applications", isDirectory: true)) }
          Button("Choose folder…") {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.prompt = "Scan"
            if panel.runModal() == .OK { start(panel.url) }
          }.buttonStyle(.borderedProminent)
        }
      }
      StorageMeter(usage: usage)
      if let folder {
        Text(folder.path).font(.headline).lineLimit(1).truncationMode(.middle).help(folder.path)
      }
      if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
      if let report {
        HStack {
          Text("\(report.files) files · " + Transfer.label(Double(report.bytes))).font(.headline)
          Spacer()
          Picker("View", selection: $page) {
            ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.segmented).labelsHidden().frame(width: 390)
        }
        if report.skipped > 0 || report.limited {
          Text(
            "Partial results · \(report.skipped) skipped. "
              + (report.limited
                ? "Scan limit reached. Choose a smaller folder."
                : "Some links, mounted volumes or restricted files were skipped.")
          ).foregroundStyle(.orange)
        }
        let rows = rowsForPage(report)
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 8) {
            if page == .overview && selected == nil && report.files > 0 {
              breakdown(report)
            } else {
              if page == .overview, let selected {
                Button("‹ All categories") { self.selected = nil }
                Text(
                  selected == .apps
                    ? "Largest files inside apps · Keep app contents intact"
                    : "\(selected.rawValue) · Up to 30 largest files"
                ).font(.headline)
              }
              if page == .review {
                Text(
                  "\(report.review.count) to review · "
                    + Transfer.label(Double(report.review.bytes))
                ).font(.headline)
                Text(
                  "Last modified 30+ days ago · Installers, disk images, archives and large downloads (500 MB+). Showing up to 30. Check for backups and originals in Finder."
                ).foregroundStyle(.secondary)
              }
              if rows.isEmpty {
                ContentUnavailableView(
                  page == .review ? "No matches in scanned files" : "No files found",
                  systemImage: "folder")
              }
              ForEach(rows) { item in
                HStack(spacing: 14) {
                  Image(systemName: item.directory ? "folder.fill" : "doc.fill").foregroundStyle(
                    blue)
                  VStack(alignment: .leading, spacing: 5) {
                    Text(item.id.lastPathComponent).lineLimit(1).truncationMode(.middle).help(
                      item.id.path)
                    ProgressView(value: Double(item.bytes) / Double(max(report.bytes, 1))).tint(
                      .indigo)
                  }
                  if let modified = item.modified {
                    Text(modified, style: .date).foregroundStyle(.secondary).help("Last modified")
                  }
                  Text(Transfer.label(Double(item.bytes))).monospacedDigit()
                  if item.directory && item.id.pathExtension.lowercased() != "app" {
                    Button("Scan") { start(item.id) }
                  }
                  Button {
                    NSWorkspace.shared.activateFileViewerSelecting([item.id])
                  } label: {
                    Label("Show in Finder", systemImage: "magnifyingglass").labelStyle(.iconOnly)
                  }.help("Show in Finder")
                }.padding(12).background(.background.opacity(0.75), in: .rect(cornerRadius: 14))
              }
            }
          }
        }
      } else {
        ContentUnavailableView(
          scanning ? "Measuring folder sizes…" : "Find what takes up space",
          systemImage: "externaldrive",
          description: Text(
            "Scan Home for a breakdown by file type, or choose a smaller folder. Review older files in Downloads. Nothing is deleted or saved."
          ))
      }
      Text(
        "Startup disk capacity is shown above. Folder sizes include hidden items and use logical bytes. Cloud files, shared copies and compression can change actual disk use."
      ).font(.caption).foregroundStyle(.secondary)
    }.padding(24).task(id: generation) {
      guard let folder, scanning else { return }
      let worker = Task.detached(priority: .utility) { try DiskReport.scan(folder) }
      let result = await withTaskCancellationHandler(
        operation: { await worker.result }, onCancel: { worker.cancel() })
      guard !Task.isCancelled else { return }
      scanning = false
      switch result {
      case .success(let data): report = data
      case .failure(let error): issue = error.localizedDescription
      }
    }
  }
  private func rowsForPage(_ data: DiskReport) -> [DiskReport.Item] {
    switch page {
    case .overview: return selected.flatMap { data.categories[$0]?.largest } ?? []
    case .folders: return data.entries
    case .files: return data.largest
    case .review: return data.review.largest
    }
  }

  @ViewBuilder private func breakdown(_ data: DiskReport) -> some View {
    Text("What’s taking up space in this scan?").font(.headline)
    GeometryReader { proxy in
      HStack(spacing: 0) {
        ForEach(data.kinds, id: \.self) { kind in
          let size = data.categories[kind]?.bytes ?? 0
          kind.tint.frame(width: proxy.size.width * Double(size) / Double(max(1, data.bytes)))
        }
      }.clipShape(Capsule())
    }.frame(height: 14).accessibilityHidden(true)
    ForEach(data.kinds, id: \.self) { kind in
      if let group = data.categories[kind] {
        Button {
          selected = kind
        } label: {
          HStack(spacing: 12) {
            Circle().fill(kind.tint).frame(width: 12, height: 12)
            Text(kind.rawValue).fontWeight(.medium)
            Text("\(group.count) files").foregroundStyle(.secondary)
            Spacer()
            Text(
              Double(group.bytes) / Double(max(1, data.bytes)),
              format: .percent.precision(.fractionLength(1))
            ).foregroundStyle(.secondary)
            Text(Transfer.label(Double(group.bytes))).frame(minWidth: 98, alignment: .trailing)
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
          }.monospacedDigit().padding(12).background(
            .background.opacity(0.75), in: .rect(cornerRadius: 14)
          ).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
    }
  }

  func start(_ url: URL?) {
    guard let url else { return }
    folder = url
    report = nil
    issue = ""
    page = .overview
    selected = nil
    scanning = true
    generation = UUID()
  }
}

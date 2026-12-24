import Combine
import CryptoKit
import Foundation

enum UpdateError: String, LocalizedError {
  case invalid = "This update could not be verified. The installed app is unchanged."
  case access =
    "Could not reach a public Current release. Check your connection or try again later."
  case write =
    "Automatic installation needs a writable Applications folder. Reinstall in your user Applications folder."
  var errorDescription: String? { rawValue }
}
struct VerifiedRelease {
  static let repo = "haroonsulahri/current-macos"
  static let file = "Current-" + (archName()) + ".zip"
  static func archName() -> String {
    #if arch(arm64)
      return "arm64"
    #else
      return "x86_64"
    #endif
  }
  static func verify(_ archive: Data, signature: Data, publicKey: Data) throws {
    guard archive.count <= 64 * 1024 * 1024,
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey),
      key.isValidSignature(signature, for: archive)
    else { throw UpdateError.invalid }
  }
  static func newer(_ version: String, than current: String) -> Bool {
    func parts(_ s: String) -> [Int]? {
      let a = s.split(separator: ".", omittingEmptySubsequences: false)
      guard a.count == 3,
        a.allSatisfy({ !$0.isEmpty && $0.count < 9 && $0.allSatisfy({ $0.isASCII && $0.isNumber }) }
        )
      else { return nil }
      return a.compactMap { Int($0) }
    }
    guard let old = parts(current), let new = parts(version) else { return false }
    return old.lexicographicallyPrecedes(new)
  }
  let archive: Data, signature: Data, version: String
  static func command(_ tool: String, _ args: [String], cwd: URL) throws -> String {
    let task = Process()
    let output = Pipe()
    task.executableURL = URL(fileURLWithPath: tool)
    task.arguments = args
    task.currentDirectoryURL = cwd
    task.standardInput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    task.standardOutput = output
    task.environment = [
      "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"
    ]
    try task.run()
    let limit = DispatchWorkItem { [weak task] in if let task, task.isRunning { task.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: limit)
    let data = output.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    limit.cancel()
    guard task.terminationStatus == 0 else { throw UpdateError.access }
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
  }
  struct Listing: Decodable {
    let tag_name: String
    let draft, prerelease: Bool
    let assets: [Asset]
    struct Asset: Decodable { let name: String }
  }

  // Accept only stable version tags with both artifacts for this architecture.
  static func candidate(_ data: Data, current: String) throws -> String? {
    let listings = try JSONDecoder().decode([Listing].self, from: data)
    var best = current
    for item in listings
    where !item.draft && !item.prerelease && item.tag_name.hasPrefix("v") {
      let version = String(item.tag_name.dropFirst("v".count))
      let assets = Set(item.assets.map { $0.name })
      if assets.contains(file), assets.contains(file + ".sig"), newer(version, than: best) {
        best = version
      }
    }
    return best == current ? nil : best
  }

  static func fetch(current: String, publicKey: Data) throws -> Self? {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(
      at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: dir) }
    func download(_ address: String, limit: Int) throws -> Data {
      let output = dir.appendingPathComponent(UUID().uuidString)
      _ = try command(
        "/usr/bin/curl",
        [
          "--disable", "--silent", "--fail", "--location", "--proto", "=https",
          "--proto-redir", "=https", "--max-redirs", "4", "--max-time", "45",
          "--max-filesize", String(limit), "--output", output.path, address,
        ], cwd: dir)
      guard let size = try output.resourceValues(forKeys: [.fileSizeKey]).fileSize,
        size > 0, size <= limit
      else { throw UpdateError.invalid }
      return try Data(contentsOf: output)
    }
    let listings = try download(
      "https://api.github.com/repos/" + repo + "/releases", limit: 4_194_304)
    guard let version = try candidate(listings, current: current) else { return nil }
    let base = "https://github.com/" + repo + "/releases/download/v" + version + "/"
    let signature = try download(base + file + ".sig", limit: 64)
    let archive = try download(base + file, limit: 64 * 1024 * 1024)
    try verify(archive, signature: signature, publicKey: publicKey)
    return Self(archive: archive, signature: signature, version: version)
  }
  func install(over target: URL, current: String, publicKey: Data) throws {
    let fm = FileManager.default
    try Self.verify(archive, signature: signature, publicKey: publicKey)
    guard Self.newer(version, than: current), target.lastPathComponent == "Current.app",
      !((try target.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink ?? true)
    else { throw UpdateError.invalid }
    let parent = target.deletingLastPathComponent()
    guard fm.isWritableFile(atPath: parent.path) else { throw UpdateError.write }
    let scratch = parent.appendingPathComponent(".current-" + UUID().uuidString)
    try fm.createDirectory(
      at: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: scratch) }
    try archive.write(to: scratch.appendingPathComponent("release.zip"))
    _ = try Self.command("/usr/bin/ditto", ["-x", "-k", "release.zip", "."], cwd: scratch)
    let app = scratch.appendingPathComponent("Current.app")
    guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
      info["CFBundleIdentifier"] as? String == "com.haroone.current",
      info["CFBundleShortVersionString"] as? String == version,
      info["CFBundleExecutable"] as? String == "Current",
      try Data(contentsOf: app.appendingPathComponent("Contents/Resources/update-public.key"))
        == publicKey
    else { throw UpdateError.invalid }
    _ = try Self.command(
      "/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path], cwd: scratch)
    guard renamex_np(app.path, target.path, UInt32(RENAME_SWAP)) == 0 else {
      throw UpdateError.write
    }
  }
}
final class UpdateCenter: ObservableObject {
  @Published var automatic = UserDefaults.standard.bool(forKey: "automaticUpdates") {
    didSet {
      UserDefaults.standard.set(automatic, forKey: "automaticUpdates")
      if automatic { check() } else { accepted = false }
    }
  }
  @Published var busy = false
  @Published var message =
    UserDefaults.standard.string(forKey: "updateMessage") ?? "Checks are off until you opt in."
  @Published var ready = false
  private var accepted = false
  private var pending: VerifiedRelease?
  private var timer: Timer?
  private let version =
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
  private let key =
    (try? Data(
      contentsOf: Bundle.main.bundleURL.appendingPathComponent(
        "Contents/Resources/update-public.key"))) ?? Data()
  func start() {
    timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
      self?.due()
    }
    due()
  }
  func due() {
    if automatic
      && Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: "lastUpdateCheck")
        >= 86400
    {
      check()
    }
  }
  func check() {
    guard !busy else { return }
    busy = true
    message = "Checking for updates…"
    let current = version
    let publicKey = key
    DispatchQueue.global(qos: .utility).async {
      let result = Result { try VerifiedRelease.fetch(current: current, publicKey: publicKey) }
      DispatchQueue.main.async {
        self.busy = false
        switch result {
        case .failure(let error): self.message = error.localizedDescription
        case .success(let release):
          self.pending = release
          self.ready = release != nil
          self.message =
            release.map { "Verified Current " + $0.version } ?? "No newer stable release found."
          if release != nil && self.automatic { self.accept() }
          UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheck")
        }
        UserDefaults.standard.set(self.message, forKey: "updateMessage")
      }
    }
  }
  func accept() {
    accepted = true
    ready = false
    message = "Verified update will install when you quit Current."
  }
  func finish() {
    guard accepted, let pending else { return }
    do {
      try pending.install(over: Bundle.main.bundleURL, current: version, publicKey: key)
      UserDefaults.standard.set("Installed Current " + pending.version, forKey: "updateMessage")
    } catch { UserDefaults.standard.set(error.localizedDescription, forKey: "updateMessage") }
  }
}

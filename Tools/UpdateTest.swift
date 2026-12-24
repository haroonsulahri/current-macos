import Foundation

@main struct UpdateTest {
  static func main() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let target = dir.appendingPathComponent("Current.app")
    try fm.createDirectory(at: target, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let key = try Data(contentsOf: URL(fileURLWithPath: "Packaging/update-public.key"))
    let version = "1.0.0"
    let file = URL(fileURLWithPath: "dist/" + version + "/" + VerifiedRelease.file)
    let update: VerifiedRelease
    if CommandLine.arguments.contains("--remote") {
      guard let fetched = try VerifiedRelease.fetch(current: "0.0.0", publicKey: key) else {
        throw UpdateError.access
      }
      update = fetched
    } else {
      update = try VerifiedRelease(
        archive: Data(contentsOf: file),
        signature: Data(contentsOf: file.appendingPathExtension("sig")), version: version)
      let pkg = file.deletingLastPathComponent().appendingPathComponent(
        "Current-" + version + "-" + VerifiedRelease.archName() + ".pkg")
      try VerifiedRelease.verify(
        Data(contentsOf: pkg), signature: Data(contentsOf: pkg.appendingPathExtension("sig")),
        publicKey: key)
    }
    try update.install(over: target, current: "0.0.0", publicKey: key)
    let remaining = try fm.contentsOfDirectory(atPath: dir.path)
    precondition(remaining == ["Current.app"], "Update left extra files beside Current")
    guard fm.isExecutableFile(atPath: target.appendingPathComponent("Contents/MacOS/Current").path)
    else { throw UpdateError.invalid }
    do {
      try update.install(over: target, current: update.version, publicKey: key)
      preconditionFailure()
    } catch UpdateError.invalid {}
    print("PASS Signed archive installed into temporary folder. Repeated version refused.")
  }
}

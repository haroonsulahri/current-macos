import Foundation

func checkMacStorage() throws {
  let fm = FileManager.default
  let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent(
    UUID().uuidString)
  let files = root.appendingPathComponent("Downloads")
  let app = files.appendingPathComponent("Archive.app")
  let cache = root.appendingPathComponent("Library/Caches")
  try fm.createDirectory(at: app, withIntermediateDirectories: true)
  defer { try? fm.removeItem(at: root) }
  try fm.createDirectory(at: cache, withIntermediateDirectories: true)
  let data = Data(repeating: 65, count: 1_100_000)
  var different = data
  different[different.count - 1] = 66
  let a = files.appendingPathComponent("a.dmg")
  let b = files.appendingPathComponent("b.mov")
  let recent = files.appendingPathComponent("c.pkg")
  try data.write(to: a)
  try data.write(to: b)
  try different.write(to: recent)
  try data.write(to: app.appendingPathComponent("embedded.dmg"))
  try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: a.path)
  let shared = cache.appendingPathComponent("one")
  try data.write(to: shared)
  try fm.linkItem(at: shared, to: cache.appendingPathComponent("two"))
  try fm.createSymbolicLink(at: files.appendingPathComponent("alias"), withDestinationURL: cache)
  try fm.createSymbolicLink(at: files.appendingPathComponent("alias-file"), withDestinationURL: a)
  let alias = root.appendingPathComponent("Desktop")
  try fm.createSymbolicLink(at: alias, withDestinationURL: files)
  var info = stat()
  precondition(lstat(shared.path, &info) == 0)
  let roots = MacStorage.locations(home: root).filter {
    [.downloads, .desktop, .caches].contains($0.area)
  }
  let scan = try MacStorage.scan(roots, device: info.st_dev, verify: false)
  precondition(!scan.verified && scan.matches.isEmpty)
  precondition(
    scan.locations.first(where: { $0.area == .downloads })?.largestFolders.first?.id.path
      == app.path)
  precondition(scan.installers.count == 1 && scan.installers.largest.first?.id.path == a.path)
  precondition(scan.locations.first(where: { $0.area == .desktop })?.skipped == 1)
  precondition(scan.totals.first(where: { $0.area == .caches })?.bytes == info.st_blocks * 512)
  precondition(scan.remainder(used: scan.scanned + 50) == 50 && scan.remainder(used: 0) == 0)
  let checked = try MacStorage.scan(roots, device: info.st_dev, verify: true)
  precondition(checked.verified && checked.matches.count == 1 && !checked.verificationLimited)
  let match = checked.matches[0]
  precondition(Set([match.id.path, match.other.path]) == Set([a.path, b.path]))
  let bounded = try MacStorage.scan(roots, device: info.st_dev, verify: true, readBudget: 1)
  precondition(bounded.verificationLimited && bounded.matches.isEmpty)
  let small = try MacStorage.scan(roots, device: info.st_dev, verify: false, limit: 1)
  precondition(small.locations.contains(where: \.limited))
  let foreign = try MacStorage.scan(roots, device: -1, verify: true)
  precondition(foreign.scanned == 0 && foreign.matches.isEmpty)
  let unchanged = try Data(contentsOf: a)
  precondition(unchanged == data && fm.fileExists(atPath: b.path))
  print("PASS  Mac storage, allocated sizes, links, old installers, byte comparison and limits")
}

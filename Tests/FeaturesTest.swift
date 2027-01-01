import Foundation

func checkFeatures() throws {
  let fm = FileManager.default
  let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
  try fm.createDirectory(at: root, withIntermediateDirectories: true)
  defer { try? fm.removeItem(at: root) }
  let folder = root.appendingPathComponent("Example.app", isDirectory: true)
  try fm.createDirectory(at: folder, withIntermediateDirectories: false)
  for i in 1...40 {
    try Data(repeating: 1, count: i).write(to: folder.appendingPathComponent("file-\(i)"))
  }
  try fm.createSymbolicLink(at: root.appendingPathComponent("loop"), withDestinationURL: root)
  let disk = try DiskReport.scan(root)
  precondition(
    disk.bytes == 820 && disk.files == 40 && disk.entries.count == 1 && disk.skipped == 1)
  precondition(
    disk.largest.count == 30 && disk.largest.first?.bytes == 40 && disk.entries.first?.bytes == 820)
  let small = try DiskReport.scan(root, limit: 3)
  precondition(small.limited)
  precondition(disk.categories[.apps]?.bytes == 820)
  precondition(disk.categories[.apps]?.largest.count == 30)
  let old = Date().addingTimeInterval(-31 * 86400)
  for (name, size) in [
    ("old.ZIP", 17), ("recent.pkg", 35), ("clip.MOV", 29),
    ("keep.pdf", 27), ("Example.app/internal.zip", 18), ("empty.dmg", 0),
  ] {
    let url = root.appendingPathComponent(name)
    try Data(repeating: 1, count: size).write(to: url)
    if name != "recent.pkg" {
      try fm.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
    }
  }
  let grouped = try DiskReport.scan(root)
  precondition(grouped.categories.values.reduce(0) { $0 + $1.bytes } == grouped.bytes)
  precondition(grouped.categories.values.reduce(0) { $0 + $1.count } == grouped.files)
  precondition(grouped.kinds.first == .apps && grouped.categories[.apps]?.bytes == 838)
  precondition(grouped.categories[.video]?.bytes == 29)
  precondition(grouped.review.count == 1 && grouped.review.bytes == 17)
  precondition(grouped.review.largest.first?.id.lastPathComponent == "old.ZIP")
  let empty = try DiskReport.scan(root, limit: 0)
  precondition(empty.limited && empty.kinds.isEmpty && empty.review.count == 0)
  let items = StartupEntry.parse(
    """
    Records for UID 501 : sample
    UUID: A
    Name: Mail
    Type: login item (0x4)
    Disposition: [enabled, allowed, notified]
    Identifier: mail
    UUID: B
    Name: Helper
    Type: agent (0x8)
    Disposition: [disabled, allowed]
    Identifier: helper
    Records for UID 502 : sample
    UUID: C
    Name: Other
    Type: agent (0x8)
    """, uid: 501)
  precondition(items.map(\.status) == ["Disabled", "Enabled"])
  var sample = Reading()
  sample.netOK = true
  sample.transfers = ["Example": Transfer(received: 120, sent: 40)]
  let date = Date()
  var book = TrafficBook()
  for i in 0...40 {
    sample.sampled = Calendar.current.date(byAdding: .day, value: i - 40, to: date)!
    book.record(sample)
  }
  precondition(book.days.count == 31)
  precondition(book.totals(.day, at: date)["Example"]?.total == 160)
  let calendar = Calendar.current
  for unit in [Calendar.Component.weekOfYear, .month] {
    let start = calendar.dateInterval(of: unit, for: date)!.start
    let count = calendar.dateComponents([.day], from: start, to: date).day! + 1
    precondition(book.totals(unit, at: date)["Example"]?.sent == Double(count) * 40)
  }
  let url = root.appendingPathComponent("test.json")
  let store = Insights(url: url)
  store.record(sample)
  precondition(store.traffic.days.isEmpty)
  store.trackTraffic = true
  store.record(sample)
  sample.external = false
  store.record(sample)
  store.save(flush: true)
  let restored = Insights(url: url)
  precondition(restored.traffic.totals(.day, at: date)["Example"]?.total == 160)
  restored.clear()
  precondition(Insights(url: url).traffic.days.isEmpty)
  let damaged = url.appendingPathExtension("traffic")
  try Data("bad data".utf8).write(to: damaged)
  let recovery = Insights(url: url)
  recovery.trackTraffic = true
  recovery.save(flush: true)
  let saved = try Data(contentsOf: damaged)
  precondition(!recovery.trafficIssue.isEmpty && saved == Data("bad data".utf8))
  recovery.clear()
  precondition(!fm.fileExists(atPath: damaged.path))
  sample.external = true
  sample.transfers = Dictionary(
    uniqueKeysWithValues: (0..<300).map { ("test-\($0)", Transfer(sent: 1)) })
  var capped = TrafficBook()
  capped.record(sample)
  let rows = capped.totals(.day, at: date)
  precondition(rows.count == 257 && rows["Other processes"]?.sent == 44)
  sample.storage = StorageUsage(total: 100, available: 8)
  precondition(Finding.evaluate(sample, limits: Limits()).first?.scope == 12)
  sample.cpu = 78
  var minute = Minute(id: Int(date.timeIntervalSince1970 / 60))
  minute.record(sample)
  sample.cpu = 20
  precondition(Finding.context(sample, history: [minute]).last?.scope == 6)
  print(
    "PASS  Folder scan, limits, symlinks, startup ownership, traffic periods, consent, reset, insights"
  )
}

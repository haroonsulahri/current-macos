import Foundation

func checkInsights() throws {
  let base = Date().addingTimeInterval(-4000)
  var reading = Reading()
  var limits = Limits()
  var detector = Detector()
  func at(_ offset: Int) -> Set<Trigger> {
    reading.sampled = base.addingTimeInterval(Double(offset))
    return Set(detector.check(reading, limits).map(\.kind))
  }
  reading.charge = "Charging"
  reading.battery = 10
  reading.cpu = 94
  precondition(at(0).isEmpty)
  reading.cpu = 15
  precondition(at(10).isEmpty)
  reading.cpu = 88
  reading.pressure = "Elevated"
  reading.charge = "Discharging"
  reading.discharge = 26
  precondition(at(20) == [.low])
  for i in stride(from: 30, through: 70, by: 10) { precondition(at(i).isEmpty) }
  precondition(at(80) == [.cpu, .pressure, .drain])
  reading.hot = true
  precondition(at(90) == [.heat])
  precondition(at(100).isEmpty)
  reading.hot = false
  precondition(at(110).isEmpty)
  reading.hot = true
  precondition(at(120).isEmpty)
  precondition(at(1000) == [.heat])
  limits.enabled = []
  precondition(at(1100).isEmpty)
  limits.enabled = [.cpu]
  precondition(at(1110).isEmpty)
  precondition(at(1300).isEmpty)
  print(
    "PASS  Alert thresholds, transient load, thermal state, cooldown, disabled rules and sleep gaps"
  )
  let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    .appendingPathComponent("test.json")
  defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
  let store = Insights(url: url)
  reading.hot = false
  reading.battery = 80
  reading.cpu = 20
  reading.pressure = "Normal"
  reading.discharge = 12
  reading.jobs = [
    Job(
      pid: 123, parent: 1, uid: 501, nice: 0, state: "S", cpu: 2, ram: 123456,
      path: "PrivateExampleTask", start: 1, power: 0.75)
  ]
  reading.sampled = Date(timeIntervalSince1970: floor(base.timeIntervalSince1970 / 60) * 60)
  store.record(reading)
  reading.cpu = 50
  reading.sampled.addTimeInterval(5)
  store.record(reading)
  precondition(
    store.timeline.points.count == 1 && store.timeline.points[0].measures[.cpu]?.mean == 35)
  precondition(store.timeline.points[0].measures[.cpu]?.peak == 50)
  precondition(store.timeline.points[0].measures[.energy]?.mean == 0.75)
  precondition(store.timeline.points[0].measures[.traffic] == nil)
  precondition(store.peaks.values.first?.name == "PrivateExampleTask")
  store.save(flush: true)
  let raw = try String(contentsOf: url, encoding: .utf8)
  precondition(!raw.contains("PrivateExampleTask"))
  let restored = Insights(url: url)
  precondition(restored.timeline.points.count == 1 && restored.peaks.isEmpty)
  restored.timeline.trim(base.addingTimeInterval(86500))
  precondition(restored.timeline.points.isEmpty)
  store.clear()
  precondition(Insights(url: url).timeline.points.isEmpty)
  print("PASS  Minute averages, peak task, privacy, file round trip, 24-hour expiry and clear")
}

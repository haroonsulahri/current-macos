import Foundation

func checkBatteryUsage() throws {
  var usage = BatteryUsage()
  var r = Reading()
  var clock = 1000.0
  func sample(_ level: Double, _ seconds: Double, _ watts: Double? = 10, ac: Bool = false) {
    r.sampled.addTimeInterval(seconds)
    clock += seconds
    r.charge = ac ? "On AC" : "Discharging"
    r.battery = level
    r.discharge = watts
    usage.record(r, now: clock)
  }
  sample(90, 0)
  for i in 1...60 { sample(90 - Double(i / 30), 10) }
  precondition(usage.session?.hourly == 12 && usage.session?.average == 10)
  sample(89, 5)
  sample(88, 5)
  precondition(usage.cycle.used == 2)
  sample(84, 3600)
  precondition(usage.session?.seconds == 610 && usage.cycle.used == 2)
  sample(84, 5, ac: true)
  precondition(usage.previous?.used == 2 && usage.session == nil)
  sample(100, 10, 20)
  for i in 1...97 { sample(100 - Double(i), 10, 20) }
  let encoded = try JSONEncoder().encode(Timeline(batteryUsage: usage))
  usage = try JSONDecoder().decode(Timeline.self, from: encoded).batteryUsage!
  sample(1, 20, 20)
  precondition(usage.completed?.used == 100 && usage.cycle.used == 1)
  precondition(usage.completed?.seconds == 1590 && usage.cycle.seconds == 10)
  precondition(usage.completed?.average == (6100.0 + 19600.0) / 1590)
  sample(1, 10, nil, ac: true)
  sample(80, 5, nil)
  sample(79, 10, nil)
  precondition(usage.session?.average == nil && usage.session?.hourly == nil)
  let old = try JSONDecoder().decode(Timeline.self, from: Data(#"{"points":[],"events":[]}"#.utf8))
  precondition(old.batteryUsage == nil)
  print(
    "PASS  Battery sessions, sleep, charge rebound, partial cycles, weighted draw and migration")
}

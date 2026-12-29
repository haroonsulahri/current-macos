import Foundation

func checkBatteryTrends() throws {
  var u = BatteryUsage()
  var r = Reading()
  var clock = 10000.0
  func read(_ value: Double, _ mode: String = "Charging", _ dt: Double = 20, sleep: Bool = false) {
    clock += sleep ? 1 : dt
    r.sampled.addTimeInterval(dt)
    r.battery = value
    r.charge = mode
    u.record(r, now: clock)
  }
  func persist() throws {
    let data = try JSONEncoder().encode(u)
    precondition(data.count < 5000)
    u = try JSONDecoder().decode(BatteryUsage.self, from: data)
  }
  precondition(u.forecast == nil && u.history.scenarios == nil)
  for n in 0...100 {
    read(Double(n), n == 100 ? "Charged" : "Charging")
    if n == 55 { try persist() }
  }
  read(100, "Charged")
  precondition(u.history.middleCharges == [1200] && u.history.fullCharges == [2000])
  read(19)
  for n in stride(from: 21, through: 81, by: 2) { read(Double(n)) }
  precondition(u.history.middleCharges == [1200, 600])
  precondition(BatteryTrends.chargingMean(u.history.middleCharges) == 900)
  precondition(BatteryTrends.chargingMean([]) == nil)
  for mode in ["On AC", "Discharging", "", "sleep", "gap", "jump", "reversal"] {
    read(80, "On AC")
    for i in 0...100 {
      if i == 50 {
        switch mode {
        case "sleep": read(49, "Charging", 20, sleep: true)
        case "gap": read(49, "Charging", 60)
        case "jump": read(57)
        case "reversal": read(48)
        default: read(49, mode)
        }
      }
      read(Double(i))
    }
  }
  precondition(u.history.middleCharges.count == 2 && u.history.fullCharges.count == 1)
  for _ in 1...35 {
    read(0, "On AC")
    for n in 0...100 { read(Double(n)) }
  }
  precondition(u.history.fullCharges.count == 30 && u.history.middleCharges.count == 30)
  try persist()

  u = BatteryUsage()
  for n in 20..<80 { read(Double(n)) }
  read(80, "On AC")
  read(80, "On AC")
  precondition(u.history.middleCharges == [1200] && u.history.fullCharges.isEmpty)

  // Known 10-hour runtime. Crossing from 100 to 99 anchors the first block.
  u = BatteryUsage()
  for tick in 0...1200 {
    read(100 - Double(tick / 12), "Discharging", 30)
    if tick == 240 { precondition(u.forecast == 36000) }
    if tick == 321 { try persist() }
  }
  precondition(u.history.cycles == [36000] && u.history.blocks.count == 9)
  precondition(u.history.scenarios == nil)
  read(0, "On AC")
  for tick in 0...132 { read(100 - Double(tick / 12), "Discharging", 30) }
  precondition(u.history.scenarios == [36000, 36000, 36000])
  read(86, "Discharging", 50)
  read(80, "Discharging")
  precondition(u.history.blocks.count == 10 && u.cycle.used == 11)
  // Migrate the single completed cycle only once, including across a restart.
  u = try JSONDecoder().decode(
    BatteryUsage.self,
    from: Data(
      #"{"completed":{"seconds":18000,"used":100,"wattSeconds":0,"measured":0},"cycle":{"seconds":0,"used":0,"wattSeconds":0,"measured":0}}"#
        .utf8))
  precondition(u.forecast == 18000)
  for _ in 1...2 {
    read(100, "On AC")
    try persist()
  }
  precondition(u.history.cycles == [18000])
  for i in 1...35 { u.trends?.finishCycle(Double(i) * 3600) }
  precondition(u.history.cycles.count == 30 && u.history.mean(30) == 20.5 * 3600)
  precondition(u.history.mean(10) == 30.5 * 3600 && u.history.mean(5) == 33 * 3600)
  precondition(u.forecast == 33 * 3600 && abs(u.history.change! - 100 * 5.0 / 28) < 0.001)
  for _ in 1...5 { u.trends?.finishCycle(10 * 3600) }
  precondition(u.history.change! < 0)
  var trends = BatteryTrends()
  trends.blocks = (1...11).reversed().map { Double($0) * 600 }
  precondition(trends.scenarios == [54000, 36000, 18000])
  try persist()
  let store = Insights()
  store.timeline.batteryUsage = u
  store.clear()
  precondition(store.timeline.batteryUsage == nil)
  print(
    "PASS  Charge crossings, gaps, 5/10/30 cycles, trend, forecasts, workload percentiles, retention, reset and migration"
  )
}

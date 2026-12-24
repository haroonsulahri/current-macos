import Foundation

func checkBatteryETA() {
  var r = Reading()
  let date = Calendar.current.date(
    from: DateComponents(year: 2026, month: 1, day: 15, hour: 23, minute: 30))!
  r.sampled = date
  let data = ["Time to Full Charge": 75, "Time to Empty": 19]
  r.charge = "Charging"
  r.updateBatteryEstimate(from: data)
  let clock = date.addingTimeInterval(4500).formatted(date: .omitted, time: .shortened)
  precondition(r.estimate == "Full around " + clock + " tomorrow · 1h 15m left")
  r.charge = "Discharging"
  r.updateBatteryEstimate(from: data)
  precondition(r.estimate.hasPrefix("Empty around ") && r.estimate.hasSuffix(" · 19 min left"))
  precondition(!r.estimate.contains("tomorrow"))
  for invalid in [-1, 0, 65535, Int.max] {
    r.updateBatteryEstimate(from: ["Time to Empty": invalid])
    precondition(r.batteryETA.isEmpty && r.estimate.contains("unavailable"))
  }
  r.charge = "Charging"
  r.updateBatteryEstimate(from: [:])
  precondition(r.batteryETA.isEmpty && r.estimate.contains("Waiting"))
  r.charge = "On AC"
  r.updateBatteryEstimate(from: data)
  precondition(r.batteryETA.isEmpty && r.estimate.contains("Not charging"))
  r.charge = "Charged"
  r.updateBatteryEstimate(from: data)
  precondition(r.batteryETA.isEmpty && r.estimate == "Fully charged")
  print("PASS  Full and empty times, midnight, unknown estimates, AC hold and full battery")
}

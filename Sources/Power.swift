import Foundation
import IOKit.ps

struct Health {
  var cycles: Int?, capacity: String?, condition: String?
  static func from(_ data: Data) -> Health {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let rows = root["SPPowerDataType"] as? [[String: Any]],
      let row = rows.compactMap({ $0["sppower_battery_health_info"] as? [String: Any] }).first
    else { return Health() }
    let state = row["sppower_battery_health"] as? String
    return Health(
      cycles: row["sppower_battery_cycle_count"] as? Int,
      capacity: row["sppower_battery_health_maximum_capacity"] as? String,
      condition: state == "Good" ? "Normal" : state)
  }
}

extension Reading {
  mutating func updateBatteryEstimate(from source: [String: Any]) {
    let unplugged = charge == "Discharging"
    let key = unplugged ? "Time to Empty" : "Time to Full Charge"
    batteryETA = ""
    guard unplugged || charge == "Charging" else {
      estimate = charge == "Charged" ? "Fully charged" : "Connected to power · Not charging"
      return
    }
    guard let minutes = source[key] as? Int, (1...10080).contains(minutes) else {
      estimate = unplugged ? "Runtime estimate unavailable" : "Waiting for a charging estimate"
      return
    }
    let finish = sampled.addingTimeInterval(Double(minutes) * 60)
    let calendar = Calendar.current
    let time = finish.formatted(date: .omitted, time: .shortened)
    let when: String
    if calendar.isDate(sampled, inSameDayAs: finish) {
      when = time
    } else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: sampled),
      calendar.isDate(tomorrow, inSameDayAs: finish)
    {
      when = time + " tomorrow"
    } else {
      when = finish.formatted(date: .abbreviated, time: .shortened)
    }
    let duration = minutes < 60 ? "\(minutes) min" : "\(minutes / 60)h \(minutes % 60)m"
    batteryETA = (unplugged ? "Empty around " : "Full around ") + when
    estimate = batteryETA + " · " + duration + " left"
  }
}

final class PowerReader {
  private var health = Health(), nextCheck = Date.distantPast
  func read(_ out: inout Reading) {
    guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
      let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [AnyObject]
    else { return }
    for source in sources {
      guard
        let dict = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue()
          as? [String: Any],
        dict["Type"] as? String == "InternalBattery", let level = dict["Current Capacity"] as? Int,
        let full = dict["Max Capacity"] as? Int, full > 0
      else { continue }
      out.battery = min(100, max(0, Double(level) * 100 / Double(full)))
      let battery = dict["Power Source State"] as? String == "Battery Power"
      let charging = dict["Is Charging"] as? Bool == true
      out.charge =
        battery ? "Discharging" : level >= full ? "Charged" : charging ? "Charging" : "On AC"
      out.updateBatteryEstimate(from: dict)
      if Date() >= nextCheck {
        health = Health.from(
          Data(run("/usr/sbin/system_profiler", ["-json", "SPPowerDataType"], timeout: 8).utf8))
        nextCheck = Date().addingTimeInterval(health.cycles == nil ? 1800 : 21600)
      }
      out.health = health
      let service = IOServiceGetMatchingService(
        kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
      guard service != 0 else { return }
      defer { IOObjectRelease(service) }
      func number(_ key: String) -> Double? {
        (IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
          .takeRetainedValue() as? NSNumber)?.doubleValue
      }
      if out.health.cycles == nil { out.health.cycles = number("CycleCount").map(Int.init) }
      guard let a = number("Amperage"), let v = number("Voltage"), abs(a) < 50000, v > 0, v < 30000
      else { return }
      let w = abs(a * v) / 1e6
      if a < 0 && battery { out.discharge = w }
      out.watts = String(format: "%.1f W %@", w, a < 0 ? "out" : a > 0 ? "in" : "")
      return
    }
  }
}

enum RefreshPolicy {
  static func interval(_ base: Int, adaptive: Bool, onBattery: Bool, hidden: Bool, lowPower: Bool)
    -> Int
  {
    guard adaptive else { return base }
    if hidden || lowPower { return max(10, base) }
    if onBattery { return max(5, base) }
    return base
  }
}

import Foundation
import UserNotifications

enum Measure: String, CaseIterable, Codable {
  case cpu = "CPU"
  case ram = "Memory"
  case traffic = "Network"
  case battery = "Battery"
  case drain = "Battery draw"
  case energy = "Task power"
  case cpuHeat = "CPU heat"
  case gpuHeat = "GPU heat"
  case cellHeat = "Battery heat"
  case driveHeat = "Storage heat"
  static let temperatures: [Measure] = [.cpuHeat, .gpuHeat, .cellHeat, .driveHeat]
  func format(_ value: Double) -> String {
    switch self {
    case .cpuHeat, .gpuHeat, .cellHeat, .driveHeat: return fmt(value) + " °C"
    case .traffic: return rate(value)
    case .energy, .drain: return fmt(value) + " W"
    default: return fmt(value) + "%"
    }
  }
  var explanation: String {
    switch self {
    case .cpuHeat, .gpuHeat, .cellHeat, .driveHeat:
      return
        "The graph averages the hottest available reading each minute. macOS reports thermal pressure separately."
    case .cpu: return "Across all logical cores. Individual tasks can use more than one core."
    case .ram: return "Share of installed RAM in use. Check pressure before closing tasks."
    case .traffic:
      return "Combined uploads and downloads using the network setting active at each sample."
    case .battery: return "Battery charge reported by macOS."
    case .drain: return "Net battery output while discharging. Charging intervals are excluded."
    case .energy:
      return
        "Sum of available task CPU power estimates. Display, GPU and unreported tasks are excluded."
    }
  }
}

struct Average: Codable {
  var sum = 0.0, count = 0, peak = 0.0
  var mean: Double { sum / Double(max(1, count)) }
  mutating func add(_ value: Double) {
    sum += value
    count += 1
    peak = max(peak, value)
  }
}
struct Minute: Identifiable, Codable {
  let id: Int
  var date: Date { Date(timeIntervalSince1970: Double(id) * 60) }
  var measures = [Measure: Average]()
  mutating func record(_ r: Reading) {
    for key in Measure.temperatures {
      if let value = r.heat.values(key).max() { measures[key, default: Average()].add(value) }
    }
    measures[.cpu, default: Average()].add(r.cpu)
    measures[.ram, default: Average()].add(100 * r.ram / r.total)
    if r.netOK { measures[.traffic, default: Average()].add(r.down + r.up) }
    if !r.charge.isEmpty { measures[.battery, default: Average()].add(r.battery) }
    if let w = r.discharge { measures[.drain, default: Average()].add(w) }
    let energy = r.jobs.compactMap(\.power)
    if !energy.isEmpty { measures[.energy, default: Average()].add(energy.reduce(0, +)) }
  }
}

enum Trigger: String, CaseIterable, Codable {
  case cpu = "High CPU"
  case pressure = "Memory pressure"
  case heat = "Thermal pressure"
  case low = "Low battery"
  case drain = "Fast battery drain"
  func condition(_ r: Reading, _ p: Limits) -> Bool {
    switch self {
    case .cpu: return r.cpu >= Double(p.cpu)
    case .pressure: return r.pressure == "Elevated" || r.pressure == "Critical"
    case .heat: return r.hot
    case .low: return r.charge == "Discharging" && r.battery <= Double(p.battery)
    case .drain: return (r.discharge ?? 0) >= Double(p.watts)
    }
  }
  func detail(_ r: Reading) -> String {
    switch self {
    case .cpu: return fmt(r.cpu) + "% across the Mac. Check the CPU column for busy tasks."
    case .pressure: return r.pressure + " memory pressure. Save work and close unused apps."
    case .heat: return "macOS reports serious or critical heat. Performance may be reduced."
    case .low: return "\(Int(r.battery))% remaining. Connect a charger when convenient."
    case .drain: return fmt(r.discharge ?? 0) + " W leaving the battery. Review the Power column."
    }
  }
}
struct Limits: Codable, Equatable {
  var cpu = 85, battery = 20, watts = 25, duration = 60
  var enabled = Set(Trigger.allCases)
  var banners = false
}
struct WarningEvent: Identifiable, Codable {
  var id = UUID()
  let date: Date, kind: Trigger, text: String
}
struct Detector {
  var since = [Trigger: Date](), last = [Trigger: Date](), fired = Set<Trigger>(), previous: Date?
  mutating func check(_ r: Reading, _ p: Limits) -> [WarningEvent] {
    let now = r.sampled
    if let previous, !(0...25).contains(now.timeIntervalSince(previous)) { since.removeAll() }
    previous = now
    var events = [WarningEvent]()
    for kind in Trigger.allCases {
      guard p.enabled.contains(kind), kind.condition(r, p) else {
        since[kind] = nil
        fired.remove(kind)
        continue
      }
      if since[kind] == nil { since[kind] = now }
      let delay = kind == .low || kind == .heat ? 0 : p.duration
      guard !fired.contains(kind), now.timeIntervalSince(since[kind]!) >= Double(delay),
        now.timeIntervalSince(last[kind] ?? .distantPast) >= 900
      else { continue }
      fired.insert(kind)
      last[kind] = now
      events.append(WarningEvent(date: now, kind: kind, text: kind.detail(r)))
    }
    return events
  }
}
struct Timeline: Codable {
  var batteryUsage: BatteryUsage?
  var points = [Minute](), events = [WarningEvent]()
  mutating func trim(_ date: Date) {
    let minute = Int(date.timeIntervalSince1970 / 60)
    points.removeAll { $0.id <= minute - 1440 || $0.id > minute }
    events.removeAll { date.timeIntervalSince($0.date) > 86400 || $0.date > date }
  }
}
struct PeakTask {
  let name: String, watts: Double, date: Date
}
final class Insights: ObservableObject {
  static let location = FileManager.default.urls(
    for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(
      "Current/history.json")
  private let url: URL?
  private let writer = DispatchQueue(label: "Current.history", qos: .utility)
  var timeline = Timeline(), detector = Detector()
  private(set) var traffic = TrafficBook()
  @Published var trafficIssue = ""
  @Published var trackTraffic = false {
    didSet {
      if url == Insights.location { UserDefaults.standard.set(trackTraffic, forKey: "trackTraffic") }
      if !trackTraffic { saveTraffic() }
    }
  }
  private var trafficURL: URL? { url?.appendingPathExtension("traffic") }
  private var unreadableTraffic = false
  private func saveTraffic() {
    guard !unreadableTraffic else { return }
    guard let file = trafficURL else { return }
    let snapshot = traffic
    writer.async {
      do {
        if snapshot.days.isEmpty {
          if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        } else {
          try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
          try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
        }
      } catch {
        DispatchQueue.main.async { self.trafficIssue = "Could not update saved internet totals. " + error.localizedDescription }
      }
    }
  }
  func clearTraffic() {
    unreadableTraffic = false
    traffic = TrafficBook()
    trafficIssue = ""
    saveTraffic()
    objectWillChange.send()
  }
  var tasks = TaskSeries()
  // Keep names in memory only. Disk history contains aggregate counters and alerts.
  var peaks = [Int: PeakTask]()
  @Published var issue = ""
  @Published var latest: WarningEvent?
  @Published var limits = Limits() {
    didSet {
      if url != nil {
        UserDefaults.standard.set(try? JSONEncoder().encode(limits), forKey: "alertLimits")
      }
      if oldValue.cpu != limits.cpu || oldValue.duration != limits.duration
        || oldValue.watts != limits.watts
      {
        detector.since.removeAll()
      }
    }
  }
  init(url: URL? = nil) {
    self.url = url
    guard let url else { return }
    if url == Insights.location { trackTraffic = UserDefaults.standard.bool(forKey: "trackTraffic") }
    if let file = trafficURL, FileManager.default.fileExists(atPath: file.path) {
      do {
        traffic = try JSONDecoder().decode(TrafficBook.self, from: Data(contentsOf: file))
        let count = traffic.days.count
        traffic.trim(Date())
        if traffic.days.count != count { saveTraffic() }
      } catch {
        unreadableTraffic = true
        trafficIssue = "Saved internet totals could not be read. Clear totals to resume saving."
      }
    }
    if let data = UserDefaults.standard.data(forKey: "alertLimits"),
      let config = try? JSONDecoder().decode(Limits.self, from: data)
    {
      limits = config
    }
    for candidate in [url, url.appendingPathExtension("previous")] {
      guard let d = try? Data(contentsOf: candidate),
        var stored = try? JSONDecoder().decode(Timeline.self, from: d)
      else { continue }
      if candidate != url { issue = "Recovered the previous saved history after a read error." }
      stored.trim(Date())
      timeline = stored
      for event in stored.events { detector.last[event.kind] = event.date }
      break
    }
  }
  func record(_ r: Reading) {
    if trackTraffic { traffic.record(r) }
    tasks.append(r)
    if timeline.batteryUsage == nil { timeline.batteryUsage = BatteryUsage() }
    timeline.batteryUsage?.record(r)
    let minute = Int(r.sampled.timeIntervalSince1970 / 60)
    let fresh = timeline.points.last?.id != minute
    if fresh {
      if !trackTraffic && !traffic.days.isEmpty {
        let count = traffic.days.count
        traffic.trim(r.sampled)
        if traffic.days.count != count { saveTraffic() }
      }
      timeline.trim(r.sampled)
      peaks = peaks.filter { $0.key > minute - 1440 && $0.key <= minute }
      if timeline.points.last?.id != minute { timeline.points.append(Minute(id: minute)) }
    }
    timeline.points[timeline.points.count - 1].record(r)
    if let task = r.jobs.max(by: { ($0.power ?? 0) < ($1.power ?? 0) }), let watts = task.power,
      watts > (peaks[minute]?.watts ?? 0)
    {
      peaks[minute] = PeakTask(name: task.title, watts: watts, date: r.sampled)
    }
    let events = detector.check(r, limits)
    for event in events {
      latest = event
      timeline.events.append(event)
      if limits.banners { notify(title: event.kind.rawValue, body: event.text) }
    }
    if fresh || !events.isEmpty { save() }
    objectWillChange.send()
  }
  func clear() {
    clearTraffic()
    timeline = Timeline()
    peaks.removeAll()
    tasks = TaskSeries()
    latest = nil
    save(flush: true, clearing: true)
    objectWillChange.send()
  }
  func save(flush: Bool = false, clearing: Bool = false) {
    guard let url else { return }
    if trackTraffic || (!traffic.days.isEmpty && flush) { saveTraffic() }
    let snapshot = timeline
    writer.async {
      do {
        try FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let backup = url.appendingPathExtension("previous")
        let encoded = try JSONEncoder().encode(snapshot)
        if clearing {
          if FileManager.default.fileExists(atPath: backup.path) {
            try FileManager.default.removeItem(at: backup)
          }
        } else if let previous = try? Data(contentsOf: url),
          (try? JSONDecoder().decode(Timeline.self, from: previous)) != nil
        {
          try previous.write(to: backup, options: .atomic)
        }
        try encoded.write(to: url, options: .atomic)
      } catch {
        DispatchQueue.main.async {
          self.issue = "History could not be saved. " + error.localizedDescription
        }
      }
    }
    if flush { writer.sync {} }
  }
  func enable(_ on: Bool) {
    issue = ""
    if !on {
      limits.banners = false
      return
    }
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, error in
      DispatchQueue.main.async {
        self.limits.banners = granted
        if !granted {
          self.issue =
            error?.localizedDescription
            ?? "Allow Current in System Settings → Notifications. In-app alerts still work."
        }
      }
    }
  }
  func notify(title: String, body: String) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { settings in
      guard settings.authorizationStatus == .authorized else {
        DispatchQueue.main.async {
          self.limits.banners = false
          self.issue = "Allow Current in System Settings → Notifications."
        }
        return
      }
      center.add(
        UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
      ) { error in
        if let error { DispatchQueue.main.async { self.issue = error.localizedDescription } }
      }
    }
  }
}

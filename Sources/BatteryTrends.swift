import SwiftUI

// Keep summaries only. All durations are in seconds.
struct BatteryTrends: Codable {
  var cycles: [Double] = []
  var middleCharges: [Double] = []
  var fullCharges: [Double] = []
  var blocks: [Double] = []
  private var charging: ChargeRun?
  private var blockStart: Date?
  private var blockLevel: Double?

  init(previous: BatteryTotals? = nil) {
    if let previous, previous.used == 100, previous.seconds > 0 { cycles = [previous.seconds] }
  }

  mutating func finishCycle(_ seconds: Double) {
    cycles.append(seconds)
    if cycles.count > 30 { cycles.removeFirst() }
  }

  static func chargingMean(_ samples: [Double]) -> Double? {
    guard !samples.isEmpty else { return nil }
    return samples.reduce(0.0, +) / Double(samples.count)
  }

  func mean(_ count: Int) -> Double? {
    guard count > 0, cycles.count >= count else { return nil }
    return cycles.suffix(count).reduce(0, +) / Double(count)
  }

  var change: Double? {
    guard let recent = mean(5), cycles.count >= 10 else { return nil }
    let prior = cycles.suffix(10).prefix(5).reduce(0, +) / 5
    return prior > 0 ? (recent / prior - 1) * 100 : nil
  }

  // Compare equal amounts of energy as reported by the charge gauge.
  // Anchor at a downward crossing to avoid starting partway through a percent.
  mutating func observeDrop(from high: Double, to low: Double, at date: Date, dt: Double) {
    guard high > low else { return }
    guard let start = blockStart, let level = blockLevel else {
      blockStart = date
      blockLevel = low
      return
    }
    guard low <= level - 10 else { return }
    let crossing = date.addingTimeInterval(-dt * (level - 10 - low) / (high - low))
    let elapsed = crossing.timeIntervalSince(start)
    if elapsed > 0 {
      blocks.append(elapsed)
      if blocks.count > 60 { blocks.removeFirst() }
    }
    blockStart = crossing
    blockLevel = level - 10
  }

  var scenarios: [Double]? {
    guard blocks.count >= 10 else { return nil }
    let times = blocks.sorted()
    return [0.8, 0.5, 0.2].map { fraction in
      let position = Double(times.count - 1) * fraction
      let i = Int(position)
      return 10 * (times[i] + (times[i + 1] - times[i]) * (position - Double(i)))
    }
  }

  mutating func interrupt() {
    blockStart = nil
    blockLevel = nil
    charging = nil
  }

  mutating func observePower(_ r: Reading, now: Double) {
    blockStart = nil
    blockLevel = nil
    let active = r.charge == "Charging"
    // macOS can switch to AC hold on the sample that reaches a charge limit.
    guard
      active || (r.charge == "Charged" && r.battery == 100)
        || (r.charge == "On AC" && r.battery >= 80)
    else {
      charging = nil
      return
    }
    let level = r.battery
    guard var run = charging, level >= run.level, level - run.level <= 3,
      BatteryUsage.continuous(r.sampled.timeIntervalSince(run.date), now - run.uptime)
    else {
      charging = active && level <= 20 ? ChargeRun(r, now) : nil
      return
    }
    // Interpolate only inside adjacent valid samples, never across an AC hold.
    func crossing(_ target: Double) -> Date? {
      guard run.level < target, level >= target else { return nil }
      return run.date.addingTimeInterval(
        r.sampled.timeIntervalSince(run.date) * (target - run.level) / (level - run.level))
    }
    if let date = crossing(20) { run.twenty = date }
    if let start = run.twenty, let end = crossing(80) {
      middleCharges.append(end.timeIntervalSince(start))
      if middleCharges.count > 30 { middleCharges.removeFirst() }
    }
    if let start = run.zero, let end = crossing(100) {
      fullCharges.append(end.timeIntervalSince(start))
      if fullCharges.count > 30 { fullCharges.removeFirst() }
    }
    run.date = r.sampled
    run.level = level
    run.uptime = now
    charging = active && level < 100 && (level < 80 || run.zero != nil) ? run : nil
  }

  private struct ChargeRun: Codable {
    var level: Double
    var date: Date
    var uptime: Double
    var zero: Date?
    var twenty: Date?
    init(_ r: Reading, _ now: Double) {
      level = r.battery
      date = r.sampled
      uptime = now
      if level == 0 { zero = date }
      if level == 20 { twenty = date }
    }
  }
}

extension BatteryUsage {
  static func continuous(_ dt: Double, _ elapsed: Double) -> Bool {
    dt > 0 && dt <= 30 && elapsed > 0 && abs(elapsed - dt) < 1
  }

  var history: BatteryTrends { trends ?? BatteryTrends(previous: completed) }

  var forecast: Double? {
    let data = history
    if let typical = data.mean(min(5, data.cycles.count)) { return typical }
    guard cycle.used >= 20, cycle.seconds >= 1800 else { return nil }
    return cycle.seconds * 100 / cycle.used
  }
}

struct BatteryTrendsCard: View {
  let usage: BatteryUsage
  @Environment(\.colorScheme) private var scheme
  private var ink: Color { scheme == .dark ? .white : .black }
  private func duration(_ seconds: Double) -> String {
    let minutes = Int(min(1e9, max(0, seconds / 60)))
    if minutes < 1 { return "<1 min" }
    return minutes < 60 ? "\(minutes) min" : "\(minutes/60)h \(minutes%60)m"
  }

  private func values(_ labels: [String], _ results: [String]) -> some View {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 10)], spacing: 10) {
      ForEach(labels.indices, id: \.self) { i in
        VStack(alignment: .leading, spacing: 6) {
          Text(labels[i]).font(.callout).foregroundStyle(ink.opacity(0.78))
          Text(results[i]).font(.headline).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
          .background(blue.opacity(0.09), in: .rect(cornerRadius: 12))
          .accessibilityElement(children: .combine)
      }
    }
  }

  private func chargeLabel(_ samples: [Double]) -> String {
    guard let mean = BatteryTrends.chargingMean(samples) else { return "No full interval yet" }
    let unit = samples.count == 1 ? "charge" : "charges"
    return "\(duration(mean)) · \(samples.count) \(unit)"
  }

  var body: some View {
    let data = usage.history
    let count = data.cycles.count
    let scenarios = data.scenarios
    VStack(alignment: .leading, spacing: 12) {
      Label("Full-charge runtime", systemImage: "clock").font(.title3.bold())
      if let prediction = usage.forecast {
        Text("About " + duration(prediction)).font(.title.bold()).monospacedDigit()
        Text(
          count == 0
            ? "Early estimate from the current partial cycle."
            : count == 1
              ? "Based on one measured cycle."
              : "Based on the last \(min(count,5)) measured cycles.")
      } else {
        Text("An early estimate needs at least 30 minutes awake and 20% used.")
      }
      Text(
        "Expected awake time from 100% at similar usage. The time remaining above comes from macOS."
      ).foregroundStyle(ink.opacity(0.78))
      values(
        ["Light", "Normal", "Heavy"],
        scenarios?.map(duration) ?? Array(repeating: "Learning", count: 3))
      Text(
        scenarios == nil
          ? "Learning your usage patterns · \(data.blocks.count)/10 uninterrupted 10% drops recorded."
          : "Based on \(data.blocks.count) measured 10% drops. Light, normal and heavy reflect your slower, typical and faster drain rates."
      ).foregroundStyle(ink.opacity(0.78))
      Divider()
      Label("Average runtime per cycle", systemImage: "chart.line.uptrend.xyaxis").font(.headline)
        .foregroundStyle(ink)
      values(
        ["Last 5", "Last 10", "Last 30"],
        [5, 10, 30].map { n in
          data.mean(n).map(duration) ?? "\(count)/\(n) cycles"
        })
      if let delta = data.change {
        Text(
          abs(delta) < 0.05
            ? "Runtime was steady across the last two groups of five cycles."
            : "The last five cycles lasted \(fmt(abs(delta)))% \(delta > 0 ? "longer" : "less time") on average than the previous five."
        )
        .fontWeight(.medium)
        Text("Workload, display brightness and battery health can all affect this trend.")
          .foregroundStyle(ink.opacity(0.78))
      } else {
        Text("After 10 cycles, compare the latest five with the previous five.").foregroundStyle(
          .secondary)
      }
      Divider()
      Label("Average charging time", systemImage: "bolt.fill").font(.headline).foregroundStyle(ink)
      values(
        ["20% to 80%", "0% to 100%"],
        [chargeLabel(data.middleCharges), chargeLabel(data.fullCharges)])
      Text(
        "Only uninterrupted, observed ranges count. Sleep, holds and gaps can leave these blank. No need to drain your Mac to zero."
      )
      .foregroundStyle(ink.opacity(0.78))
    }.padding(20).background(blue.opacity(0.06), in: .rect(cornerRadius: 20))
      .foregroundStyle(ink)
  }
}

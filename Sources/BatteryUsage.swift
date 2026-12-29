import SwiftUI

struct BatteryTotals: Codable {
  var seconds = 0.0, used = 0.0, wattSeconds = 0.0, measured = 0.0

  mutating func add(seconds dt: Double, drop: Double, watts: Double?) {
    seconds += dt
    used += drop
    if let watts {
      wattSeconds += watts * dt
      measured += dt
    }
  }

  var average: Double? {
    measured > 0 && measured >= seconds * 0.8 ? wattSeconds / measured : nil
  }
  var hourly: Double? {
    seconds >= 600 && used >= 2 ? used * 3600 / seconds : nil
  }
  var duration: String {
    let minutes = Int(seconds / 60)
    if minutes == 0 { return "<1 min" }
    return minutes < 60 ? "\(minutes) min" : "\(minutes / 60)h \(minutes % 60)m"
  }
}

struct BatteryUsage: Codable {
  var session: BatteryTotals?
  var previous: BatteryTotals?
  var cycle = BatteryTotals()
  var completed: BatteryTotals?
  var trends: BatteryTrends?
  var low: Double?
  var last: Date?
  var uptime: Double?
  var draw: Double?

  mutating func record(_ r: Reading, now: Double = ProcessInfo.processInfo.systemUptime) {
    if trends == nil { trends = BatteryTrends(previous: completed) }
    guard !r.charge.isEmpty, (0...100).contains(r.battery) else {
      trends?.interrupt()
      last = nil
      return
    }
    guard r.charge == "Discharging" else {
      trends?.observePower(r, now: now)
      if let session, session.seconds > 0 { previous = session }
      session = nil
      last = nil
      low = nil
      uptime = nil
      draw = nil
      return
    }
    defer {
      last = r.sampled
      uptime = now
      draw = r.discharge
    }
    if session == nil { session = BatteryTotals() }
    guard let last, let uptime, let baseline = low else {
      trends?.interrupt()
      low = r.battery
      return
    }
    let dt = r.sampled.timeIntervalSince(last)
    // Ignore sleep, clock adjustments and gaps in monitoring. Never count a
    // bounce in the reported charge twice within a continuous interval.
    guard Self.continuous(dt, now - uptime), baseline - r.battery <= 3 else {
      trends?.interrupt()
      low = r.battery
      return
    }
    let drop = max(0, baseline - r.battery)
    low = min(baseline, r.battery)
    trends?.observeDrop(from: baseline, to: r.battery, at: r.sampled, dt: dt)
    let watts = draw.flatMap { old in r.discharge.map { (old + $0) / 2 } }
    session?.add(seconds: dt, drop: drop, watts: watts)
    let remaining = 100 - cycle.used
    if drop >= remaining && drop > 0 {
      let part = dt * remaining / drop
      cycle.add(seconds: part, drop: remaining, watts: watts)
      trends?.finishCycle(cycle.seconds)
      completed = cycle
      cycle = BatteryTotals()
      cycle.add(seconds: dt - part, drop: drop - remaining, watts: watts)
    } else {
      cycle.add(seconds: dt, drop: drop, watts: watts)
    }
  }
}

struct BatteryUsageCard: View {
  let usage: BatteryUsage
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label("Battery use", systemImage: "chart.bar.fill")
        .font(.title3.weight(.semibold)).foregroundStyle(.primary)
      if let live = usage.session { summary("Since unplugging", live) }
      if let previous = usage.previous { summary("Last session", previous) }
      if let completed = usage.completed { summary("Last full cycle", completed) }
      if usage.session == nil && usage.previous == nil {
        Text("Unplug your Mac to start measuring battery use.").foregroundStyle(.secondary)
      }
      Divider()
      HStack {
        Text(usage.completed == nil ? "First cycle" : "Next cycle").fontWeight(.medium)
        Spacer()
        Text("\(Int(usage.cycle.used))% of 100% used").monospacedDigit()
      }
      ProgressView(value: usage.cycle.used, total: 100).tint(blue)
      Text(
        "A cycle adds up to 100% used across charges. Averages cover monitored time awake on battery. The hourly rate needs 10 minutes and a 2% drop."
      )
      .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    .padding(20).background(blue.opacity(0.06), in: .rect(cornerRadius: 20))
    .glassEffect(.regular, in: .rect(cornerRadius: 20))
  }

  func summary(_ title: String, _ totals: BatteryTotals) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack {
        Text(title).fontWeight(.medium)
        Spacer()
        detail(totals)
      }.fixedSize(horizontal: false, vertical: true).lineLimit(1)
      VStack(alignment: .leading) {
        Text(title).fontWeight(.medium)
        detail(totals)
      }
    }
  }
  func detail(_ totals: BatteryTotals) -> some View {
    let rate = totals.hourly.map { fmt($0) + "%/h" } ?? "Rate pending"
    let watts = totals.average.map { " · " + fmt($0) + " W avg" } ?? ""
    return Text("\(Int(totals.used))% used · \(totals.duration) · " + rate + watts)
      .monospacedDigit().foregroundStyle(.secondary)
  }
}

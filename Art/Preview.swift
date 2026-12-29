import SwiftUI

// Render a sample dashboard for the README without sampling this computer.
@main struct Preview {
  @MainActor static func main() throws {
    let app = NSApplication.shared
    app.appearance = NSAppearance(named: .aqua)
    app.applicationIconImage = NSImage(contentsOfFile: "Art/Current.png")
    let model = Model(live: false)
    model.scope = 2
    model.interval = 3
    model.data = Reading(
      pressure: "Normal", swap: 0, cpu: 18.4, ram: 19.2 * 1_073_741_824, total: 32 * 1_073_741_824,
      down: 2_850_000, up: 189200, battery: 82, charge: "Discharging", watts: "12.4 W out",
      netOK: true)
    model.data.updateBatteryEstimate(from: ["Time to Empty": 305])
    model.data.storage = StorageUsage(total: 994_600_000_000, available: 718_300_000_000)
    model.data.heat = HeatReading(
      state: "Normal", cpu: [42, 44, 46.2], gpu: [36, 38.1], battery: [25.6, 25.2], storage: [29.4],
      fans: [0, 0])
    let names = [
      "VirtualMachine", "node", "postgres", "php", "redis-server", "esbuild", "nginx", "python3",
    ]
    let ports = ["", "5173", "5432", "8080", "6379", "", "8443", "8000"]
    let memory = [6200, 874, 523, 278, 191, 126, 74, 42]
    for i in names.indices {
      let name = names[i]
      model.data.jobs.append(
        Job(
          pid: Int32(2401 + 37 * i), parent: 1, uid: getuid(), nice: 0, state: "S",
          cpu: [8.4, 6.2, 1.8, 1.4, 0.9, 0.6, 0.2, 0.1][i], ram: Double(memory[i]) * 1_048_576,
          path: name, start: 1, project: i < 4 ? "Storefront" : "Studio",
          ports: ports[i].isEmpty ? [] : [ports[i]], vm: i == 0 ? "store-dev" : "",
          down: Double(6 + i) * 1200, up: Double(9 - i) * 560, power: 0.88 / Double(i + 1)))
    }
    model.history = [
      [12, 14, 11, 12, 23, 21, 17, 16, 17, 14, 13, 11, 19, 27, 19, 14, 13, 16, 18],
      [52, 51, 51, 52, 53, 54, 56, 56, 56, 55, 55, 56, 57, 56, 56, 57, 59, 60, 60],
      [2, 1, 1, 3, 6, 2, 1, 1, 4, 7, 1, 2, 3, 2, 1, 1, 5, 2, 3],
      [86, 86, 86, 85, 85, 85, 85, 85, 84, 84, 84, 84, 83, 83, 83, 83, 82, 82, 82],
    ]
    model.data.jobs[1].folder = "/Projects/Storefront"
    try render(Dashboard(m: model).frame(width: 1160, height: 730), "Dashboard", dark: false)
    try render(Inspector(m: model, original: model.data.jobs[1]), "Inspector", dark: true)
    try render(Quick(m: model), "MenuBar", dark: true)
    var sample = model.data
    for i in 0..<60 {
      sample.sampled = Date().addingTimeInterval(Double(i - 59) * 60)
      sample.cpu = Double(14 + (i * 13) % 8) + 5 * sin(Double(i) / 3) + (i > 20 && i < 30 ? 39 : 0)
      sample.heat.cpu = [36 + sample.cpu * 0.42]
      model.insights.record(sample)
    }
    for i in 0..<85 {
      sample.sampled = Date().addingTimeInterval(Double(i - 84) * 3)
      sample.jobs[1].cpu =
        Double(5 + (i * 11) % 7) + 3 * sin(Double(i) / 4) + (i > 44 && i < 53 ? 22 : 0)
      sample.heat.cpu = [36 + sample.cpu * 0.42]
      model.insights.record(sample)
    }
    model.scope = 8
    try render(
      Dashboard(m: model, expanded: ["project:Storefront"]).frame(width: 1160, height: 730),
      "Groups", dark: false)
    try render(
      Inspector(m: model, original: model.data.jobs[1], showHistory: true), "TaskHistory",
      dark: true)
    model.scope = 6
    try render(Dashboard(m: model).frame(width: 1160, height: 730), "History", dark: false)
    model.scope = 9
    try render(Dashboard(m: model).frame(width: 1160, height: 730), "Heat", dark: false)
    model.data.health = Health(cycles: 43, capacity: "99%", condition: "Normal")
    model.insights.timeline.batteryUsage = BatteryUsage(
      session: BatteryTotals(seconds: 5400, used: 18, wattSeconds: 64800, measured: 5400),
      previous: BatteryTotals(seconds: 7200, used: 20, wattSeconds: 72000, measured: 7200),
      cycle: BatteryTotals(seconds: 12600, used: 38),
      completed: BatteryTotals(seconds: 30000, used: 100, wattSeconds: 360000, measured: 30000))
    model.scope = 11
    var trends = BatteryTrends()
    trends.cycles = [20940, 21840, 20220, 22620, 22380, 24000, 22500, 23700, 25800, 30000]
    trends.blocks = [1140, 1350, 1620, 2040, 2160, 2400, 2700, 2940, 3300, 3540, 3780]
    trends.fullCharges = [8280, 8520]
    trends.middleCharges = [3000, 3180, 3180]
    model.insights.timeline.batteryUsage?.trends = trends
    try render(Dashboard(m: model).frame(width: 1160, height: 1700), "Battery", dark: false)
    let card = BatteryTrendsCard(usage: model.insights.timeline.batteryUsage!)
      .frame(width: 790).fixedSize(horizontal: false, vertical: true)
    try render(card, "BatteryTrends", dark: true)
    try render(card, "BatteryTrendsLight", dark: false)
    model.scope = 10
    try render(Dashboard(m: model).frame(width: 1160, height: 760), "Diagnostics", dark: false)
    model.insights.trackTraffic = true
    sample.transfers = [
      "Safari": Transfer(received: 2_300_000_000, sent: 75_000_000),
      "Music": Transfer(received: 815_000_000, sent: 2_500_000),
      "Mail": Transfer(received: 130_000_000, sent: 45_000_000),
    ]
    model.insights.record(sample)
    model.scope = 13
    try render(Dashboard(m: model).frame(width: 1160, height: 760), "Traffic", dark: true)
    model.scope = 7
    try render(Dashboard(m: model).frame(width: 1160, height: 730), "Alerts", dark: false)

    model.scope = 0
    model.data.jobs = []
    let apps = ["Safari", "Photos", "Mail", "Music", "Messages", "Notes", "Finder", "Calendar"]
    for (i, appName) in apps.enumerated() {
      let directory = i == 0 ? "/Applications" : i == 6 ? "/System/Library/CoreServices" : "/System/Applications"
      model.data.jobs.append(
        Job(
          pid: Int32(1200 + 51 * i), parent: 1, uid: getuid(), nice: 0, state: "S",
          cpu: [8.4, 3.2, 1.8, 1.4, 0.9, 0.6, 0.2, 0.1][i],
          ram: Double([1536, 814, 427, 312, 268, 196, 124, 91][i]) * 1_048_576,
          path: "\(directory)/\(appName).app/Contents/MacOS/\(appName)", start: 1, project: "",
          ports: [], vm: "", down: Double(8 - i) * 8200, up: Double(8 - i) * 450,
          power: 0.91 / Double(i + 1)))
    }
    try render(Dashboard(m: model).frame(width: 1160, height: 730), "Overview", dark: false)
  }

  @MainActor static func render<V: View>(_ content: V, _ name: String, dark: Bool) throws {
    let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
    NSApp.appearance = appearance
    let view = NSHostingView(
      rootView: content.background(Color(nsColor: .windowBackgroundColor))
        .environment(\.colorScheme, dark ? .dark : .light))
    view.appearance = appearance
    view.frame = NSRect(origin: .zero, size: view.fittingSize)
    view.layoutSubtreeIfNeeded()
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try rep.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: "Art/\(name).png"))
  }
}

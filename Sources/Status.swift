import ServiceManagement
import SwiftUI

struct Finding: Identifiable {
  let id: String, symbol: String, detail: String, scope: Int
  static func context(_ r: Reading, history: [Minute]) -> [Self] {
    var items = [Self]()
    if let group = AppGroup.make(r.jobs, query: "", sort: 1, ascending: false).first(where: { $0.id.hasPrefix("app:") }),
      let bytes = group.values[1], bytes > 0 {
      items.append(Self(id: group.name + " leads app memory use", symbol: "memorychip",
        detail: ram(bytes) + " across " + String(group.members.count) + " processes. Shared memory may count twice. " +
          (r.pressure == "Normal" ? "Pressure is normal, so there’s no need to quit it just to free RAM." : "Check memory pressure before closing anything."),
        scope: 8))
    }
    if r.netOK, let job = r.jobs.max(by: { ($0.down ?? 0) + ($0.up ?? 0) < ($1.down ?? 0) + ($1.up ?? 0) }),
       (job.down ?? 0) + (job.up ?? 0) > 0 {
      items.append(Self(id: job.title + " leads network activity", symbol: "network",
        detail: "Receiving " + rate(job.down ?? 0) + " and sending " + rate(job.up ?? 0) + ". Check for a transfer or sync before quitting.",scope: 3))
    }
    let recent = history.suffix(6).filter { r.sampled.timeIntervalSince($0.date) < 300 }
    if let peak = recent.compactMap({ $0.measures[.cpu]?.peak }).max(), peak >= 60, r.cpu < peak - 25 {
      items.append(Self(id:"CPU demand has eased",symbol:"chart.xyaxis.line",
        detail:"The last five minutes peaked at " + fmt(peak) + "%. CPU is now " + fmt(r.cpu) + "%. Check the trend before taking action.",scope:6))
    }
    return items
  }
  static func evaluate(_ r: Reading, limits: Limits) -> [Self] {
    var items = [Self]()
    func add(_ title: String, _ icon: String, _ detail: String, _ scope: Int) {
      items.append(Self(id: title, symbol: icon, detail: detail, scope: scope))
    }
    if let disk = r.storage, disk.fraction >= 0.9 {
      add("Storage is nearly full", "internaldrive", Transfer.label(Double(disk.available)) + " available. Review large folders before moving files.", 12)
    }
    if r.hot {
      add(
        "Thermal pressure is " + r.heat.state.lowercased(), "thermometer.high",
        "macOS may reduce performance. Check Heat and let heavy jobs finish before starting more.",
        9)
    }
    if r.pressure == "Elevated" || r.pressure == "Critical" {
      let name = r.jobs.max { $0.ram < $1.ram }?.title ?? "your largest task"
      add(
        "Memory pressure is " + r.pressure.lowercased(), "memorychip",
        "Review \(name) and related processes. Save your work before closing an unused app. Pausing keeps RAM allocated.",
        8)
    }
    if r.cpu >= Double(limits.cpu) {
      let top = r.jobs.max { $0.cpu < $1.cpu }
      add(
        "High processor demand", "cpu",
        "\(top?.title ?? "A task") leads CPU use right now. Check its task history for sustained load before lowering its priority.",
        0)
    }
    if r.charge == "Discharging" && r.battery <= Double(limits.battery) {
      add(
        "Low charge", "battery.25percent",
        "Connect a charger or use Low Power Mode. Save open work before running long jobs.", 11)
    }
    if let drain = r.discharge, drain >= Double(limits.watts) {
      let lead = r.jobs.max { ($0.power ?? 0) < ($1.power ?? 0) }
      let name = lead.flatMap { ($0.power ?? 0) > 0 ? $0.title : nil }
      add(
        "Elevated battery draw", "bolt.fill",
        (name.map { "\($0) has the highest measured CPU power. " } ?? "")
          + "Check power history and screen brightness. Display and GPU use also affect battery draw.",
        6)
    }
    if r.jobs.contains(where: { $0.paused && $0.mine }) {
      add(
        "Paused tasks are holding resources", "pause.circle",
        "Review paused tasks if a local website or app has stopped responding.", 4)
    }
    return items
  }
}

struct StatusPanel: View {
  @ObservedObject var model: Model
  var battery: Bool
  var body: some View {
    let r = model.data
    let findings = Finding.evaluate(r, limits: model.insights.limits)
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        HStack {
          Text(battery ? "Battery health" : "Smart insights").font(
            .system(size: 25, weight: .bold, design: .rounded))
          Spacer()
          Text(r.sampled, style: .time).foregroundStyle(.secondary)
          Button {
            model.refresh()
          } label: {
            Image(systemName: "arrow.clockwise")
          }.buttonStyle(.glass).help("Refresh readings")
        }
        if battery {
          if r.charge.isEmpty {
            ContentUnavailableView(
              "Battery unavailable", systemImage: "battery.0percent",
              description: Text("No internal battery has reported a charge level."))
          } else {
            VStack(alignment: .leading, spacing: 15) {
              HStack {
                Label(
                  r.charge,
                  systemImage: r.charge == "Charging"
                    ? "battery.100percent.bolt" : "battery.75percent"
                ).font(.title3.weight(.semibold))
                Spacer()
                Text("\(Int(r.battery))%").font(
                  .system(size: 34, weight: .semibold, design: .rounded))
              }
              ProgressView(value: r.battery, total: 100).tint(r.battery <= 20 ? .orange : .green)
              HStack {
                Label(
                  r.estimate.isEmpty ? "Time estimate unavailable" : r.estimate,
                  systemImage: "clock"
                )
                .help(
                  "Based on the latest macOS estimate. Power use and charging speed can change it.")
                Spacer()
                Text(r.watts)
              }.foregroundStyle(.secondary)
            }.padding(20).background(.green.opacity(0.08), in: .rect(cornerRadius: 20)).glassEffect(
              .regular, in: .rect(cornerRadius: 20))
            BatteryUsageCard(usage: model.insights.timeline.batteryUsage ?? BatteryUsage())
            HStack(spacing: 12) {
              tile("Maximum capacity", r.health.capacity ?? "—", "battery.100percent", .green)
              tile(
                "Cycle count", r.health.cycles.map(String.init) ?? "—",
                "arrow.triangle.2.circlepath", blue)
              tile("Condition", r.health.condition ?? "—", "heart", .pink)
            }
            Text(
              "Charge shows how full your battery is now. Maximum capacity compares a full charge with the battery when new. Health readings come from macOS and refresh every six hours."
            ).foregroundStyle(.secondary)
            BatteryTrendsCard(usage: model.insights.timeline.batteryUsage ?? BatteryUsage())
            box("Charging insights", "bolt.circle", chargeHint(r), .green)
            HStack {
              Button("Battery history") {
                model.historyMetric = .battery
                model.scope = 6
              }
              Button("Power draw") {
                model.historyMetric = .drain
                model.scope = 6
              }
              Button("Battery temperature") { model.scope = 9 }
            }.buttonStyle(.glass)
          }
        } else {
          Overview(m: model)
          if !r.jobs.isEmpty && !model.history[0].isEmpty {
            ForEach(Finding.context(r, history: model.insights.timeline.points)) { item in
              Button {
                model.scope = item.scope
                model.query = ""
              } label: {
                box(item.id, item.symbol, item.detail + "  →  " + scopes[item.scope], blue)
              }.buttonStyle(.plain)
            }
          }
          if r.jobs.isEmpty || model.history[0].isEmpty {
            ProgressView("Collecting readings…")
          } else if findings.isEmpty {
            box(
              "No active warnings", "checkmark.circle.fill",
              "Current readings are below your alert thresholds. If a slowdown has passed, check History for spikes.",
              .green)
          } else {
            ForEach(findings) { finding in
              Button {
                model.scope = finding.scope
                model.query = ""
              } label: {
                box(
                  finding.id, finding.symbol, finding.detail + "  →  " + scopes[finding.scope],
                  .orange)
              }.buttonStyle(.plain)
            }
          }
          HStack(spacing: 12) {
            tile("Memory pressure", r.pressure, "memorychip", .purple)
            tile("Thermal pressure", r.heat.state, "thermometer.medium", .orange)
            tile("Swap", r.swap.map(ram) ?? "—", "internaldrive", blue)
          }
          Text(
            "These are clues from the latest sample. Alerts wait for sustained activity where configured. Current never closes apps automatically."
          ).foregroundStyle(.secondary)
          HStack {
            Button("Review history") { model.scope = 6 }
            Button("Alert settings") { model.scope = 7 }
          }.buttonStyle(.glass)
        }
      }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
    }
  }
  func chargeHint(_ r: Reading) -> String {
    if r.charge == "Discharging" {
      return
        "Battery output includes your display, processor and other hardware. Compare Battery draw with Task power in History to investigate fast drain."
    }
    if r.charge == "Charging" {
      return
        "The wattage shows net power entering the battery. The adapter also supplies the Mac, so its rating can be higher."
    }
    return "External power is connected. macOS can pause charging while managing battery health."
  }
  func box(_ title: String, _ symbol: String, _ body: String, _ color: Color) -> some View {
    HStack(alignment: .top, spacing: 14) {
      Image(systemName: symbol).font(.title2).foregroundStyle(color)
      VStack(alignment: .leading, spacing: 6) {
        Text(title).font(.headline)
        Text(body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Spacer()
    }.padding(18).background(color.opacity(0.08), in: .rect(cornerRadius: 16)).contentShape(
      Rectangle())
  }
  func tile(_ label: String, _ value: String, _ icon: String, _ color: Color) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(label, systemImage: icon).foregroundStyle(color)
      Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).lineLimit(1)
        .minimumScaleFactor(0.65)
    }.padding(16).frame(maxWidth: .infinity, alignment: .leading).glassEffect(
      .regular, in: .rect(cornerRadius: 16))
  }
}

struct PreferencesPanel: View {
  @ObservedObject var m: Model
  @ObservedObject var updater: UpdateCenter
  @Stored var section = 0
  @Stored private var login = SMAppService.mainApp.status
  @Stored private var problem = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(
        "Current " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
      ).font(.title2.bold())
      Picker("Settings", selection: $section) {
        Text("General").tag(0)
        Text("Menu bar").tag(1)
        Text("Updates").tag(2)
      }.labelsHidden().pickerStyle(.segmented)
      if section == 0 {
        Toggle(
          "Open at login",
          isOn: Binding(
            get: { login == .enabled || login == .requiresApproval },
            set: { value in
              do {
                if value {
                  try SMAppService.mainApp.register()
                } else {
                  try SMAppService.mainApp.unregister()
                }
                problem = ""
              } catch { problem = error.localizedDescription }
              login = SMAppService.mainApp.status
            }))
        if login == .requiresApproval {
          Button("Review in Login Items") { SMAppService.openSystemSettingsLoginItems() }
        }
        if !problem.isEmpty { Text(problem).foregroundStyle(.orange) }
        Picker("Refresh every", selection: $m.interval) {
          ForEach([2, 3, 5, 10], id: \.self) { i in Text("\(i) seconds").tag(i) }
        }
        Toggle("Adaptive refresh", isOn: $m.adaptive)
        Text("Allow at least 5 seconds on battery and 10 seconds when hidden or in Low Power Mode.")
          .foregroundStyle(.secondary)
        Toggle("Include localhost traffic", isOn: $m.includeLoopback)
        Text("External includes LAN and internet. Localhost also counts traffic within this Mac.")
          .foregroundStyle(.secondary)
        if !m.watched.isEmpty {
          Divider()
          Text("Watchlist").font(.headline)
          ScrollView {
            ForEach(m.watched.sorted(), id: \.self) { key in
              HStack {
                Text(key).lineLimit(1).truncationMode(.middle).help(key)
                Spacer()
                Button {
                  m.watched.remove(key)
                } label: {
                  Image(systemName: "xmark.circle")
                }.buttonStyle(.plain)
              }
            }
          }.frame(height: min(110, CGFloat(m.watched.count) * 26))
        }
      } else if section == 1 {
        Text("Show next to the waveform").font(.headline)
        Toggle("CPU usage", isOn: $m.menuCPU)
        Toggle("Memory used", isOn: $m.menuRAM)
        Toggle("CPU temperature", isOn: $m.menuHeat)
        Toggle("Storage available", isOn: $m.menuStorage)
        Toggle("Battery percentage", isOn: $m.menuBattery)
        Toggle("Download and upload speed", isOn: $m.menuNetwork)
        Text(m.menuText.isEmpty ? "Icon only" : m.menuText).monospacedDigit().padding(10)
          .background(.quaternary, in: Capsule())
        Text("Choose fewer readings if space around the camera is limited.").foregroundStyle(
          .secondary)
      } else {
        Toggle("Automatically install verified updates", isOn: $updater.automatic)
        Text(
          "Checks public GitHub releases daily. No account required. Verified updates take effect on the next launch. No monitoring data is uploaded."
        ).foregroundStyle(.secondary)
        Button("Check for updates") { updater.check() }.disabled(updater.busy)
        Text(updater.message).foregroundStyle(.secondary).fixedSize(
          horizontal: false, vertical: true)
        if updater.ready && !updater.automatic { Button("Install on quit") { updater.accept() } }
      }
    }.padding(20).frame(width: 355).onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in login = SMAppService.mainApp.status }
  }
}

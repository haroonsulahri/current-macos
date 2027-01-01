import SwiftUI

typealias Stored<T> = SwiftUI.State<T>
func fmt(_ d: Double) -> String { String(format: "%.1f", d) }
func gb(_ v: Double) -> String { fmt(v / 1_073_741_824) + " GB" }
func ram(_ v: Double) -> String { v >= 1_073_741_824 ? gb(v) : fmt(v / 1_048_576) + " MB" }
func rate(_ v: Double) -> String {
  v >= 1e6 ? fmt(v / 1e6) + " MB/s" : v >= 1000 ? fmt(v / 1000) + " KB/s" : "\(Int(v)) B/s"
}
func power(_ v: Double) -> String { v >= 1 ? fmt(v) + " W" : "\(Int(v*1000)) mW" }
let blue = Color(red: 0.07, green: 0.46, blue: 0.98)

let scopes = [
  "All tasks", "My processes", "Local servers", "Network activity", "Paused", "Watchlist",
  "History", "Alerts", "App groups", "Heat", "Smart insights", "Battery health", "Storage analyzer", "Internet usage", "Startup manager",
]
let symbols = [
  "square.grid.2x2", "macwindow", "server.rack", "arrow.up.arrow.down", "pause.circle", "star",
  "clock.arrow.circlepath", "bell", "square.stack.3d.up", "thermometer.medium", "stethoscope",
  "battery.75percent", "internaldrive", "chart.bar", "power",
]
let fields = ["CPU", "Memory", "Download", "Upload", "Power"]
func score(_ j: Job, _ k: Int) -> Double {
  switch k {
  case 0: return j.cpu
  case 1: return j.ram
  case 2: return j.down ?? -1
  case 3: return j.up ?? -1
  default: return j.power ?? -1
  }
}
class Model: ObservableObject {
  @Published var data = Reading()
  @Published var history = [[Double]](repeating: [], count: 4)
  @Published var scope = 0
  @Published var historyMetric = Measure.cpu
  @Published var adaptive = UserDefaults.standard.object(forKey: "adaptive") as? Bool ?? true {
    didSet {
      UserDefaults.standard.set(adaptive, forKey: "adaptive")
      schedule()
    }
  }
  @Published var menuCPU = UserDefaults.standard.bool(forKey: "menuCPU") {
    didSet { UserDefaults.standard.set(menuCPU, forKey: "menuCPU") }
  }
  @Published var menuRAM = UserDefaults.standard.bool(forKey: "menuRAM") {
    didSet { UserDefaults.standard.set(menuRAM, forKey: "menuRAM") }
  }
  @Published var menuHeat = UserDefaults.standard.bool(forKey: "menuHeat") {
    didSet { UserDefaults.standard.set(menuHeat, forKey: "menuHeat") }
  }
  @Published var menuStorage = UserDefaults.standard.bool(forKey: "menuStorage") {
    didSet { UserDefaults.standard.set(menuStorage, forKey: "menuStorage") }
  }
  @Published var menuBattery = UserDefaults.standard.bool(forKey: "menuBattery") {
    didSet { UserDefaults.standard.set(menuBattery, forKey: "menuBattery") }
  }
  @Published var menuNetwork = UserDefaults.standard.bool(forKey: "menuNetwork") {
    didSet { UserDefaults.standard.set(menuNetwork, forKey: "menuNetwork") }
  }
  var menuText: String {
    var words = [String]()
    if menuCPU { words.append("CPU " + String(Int(data.cpu.rounded())) + "%") }
    if menuRAM { words.append(gb(data.ram)) }
    if menuHeat, let t = data.heat.cpu.max() { words.append(String(format: "%.0f°C", t)) }
    if menuStorage, let disk = data.storage { words.append(Transfer.label(Double(disk.available)) + " free") }
    if menuBattery, !data.charge.isEmpty { words.append("BAT " + String(Int(data.battery)) + "%") }
    if menuNetwork, data.netOK { words.append("↓" + rate(data.down) + " ↑" + rate(data.up)) }
    return words.joined(separator: "  ")
  }
  let updates = UpdateCenter()
  private(set) var actualInterval = 3
  private var liveMode = false
  @Published var query = ""
  @Published var watched = Set(UserDefaults.standard.stringArray(forKey: "watched") ?? []) {
    didSet { UserDefaults.standard.set(Array(watched), forKey: "watched") }
  }
  @Published var interval = UserDefaults.standard.integer(forKey: "interval") {
    didSet {
      UserDefaults.standard.set(interval, forKey: "interval")
      schedule()
    }
  }
  @Published var includeLoopback = UserDefaults.standard.bool(forKey: "localTraffic") {
    didSet {
      UserDefaults.standard.set(includeLoopback, forKey: "localTraffic")
      history[2] = []
      refresh()
    }
  }
  var timer: Timer?
  private func schedule() {
    guard liveMode else { return }
    let requested = RefreshPolicy.interval(
      interval, adaptive: adaptive, onBattery: data.charge == "Discharging",
      hidden: !NSApp.windows.contains {
        $0.isVisible && $0.occlusionState.contains(.visible) && $0.canBecomeMain
      }, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
    if timer?.isValid == true && actualInterval == requested { return }
    actualInterval = requested
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: Double(actualInterval), repeats: true) {
      [weak self] _ in self?.refresh()
    }
    timer?.tolerance = Double(actualInterval) * 0.12
  }
  let sampler = Sampler()
  var busy = false
  let insights: Insights
  init(live: Bool = true) {
    insights = Insights(url: live ? Insights.location : nil)
    guard live else { return }
    liveMode = true
    Delegate.insights = insights
    Delegate.updates = updates
    updates.start()
    for event in [
      NSApplication.didBecomeActiveNotification, NSWindow.didChangeOcclusionStateNotification,
    ] {
      NotificationCenter.default.addObserver(forName: event, object: nil, queue: .main) {
        [weak self] _ in
        guard let self else { return }
        self.schedule()
        if Date().timeIntervalSince(self.data.sampled) >= Double(self.actualInterval) {
          self.refresh()
        }
      }
    }
    NotificationCenter.default.addObserver(
      forName: Notification.Name("CurrentShowAlerts"), object: nil, queue: .main
    ) { [weak self] _ in
      self?.scope = 7
      self?.insights.latest = nil
    }
    refresh()
    if ![2, 3, 5, 10].contains(interval) { interval = 3 }
    schedule()
  }
  func refresh() {
    guard !busy else { return }
    busy = true
    let external = !includeLoopback
    let track = insights.trackTraffic
    let economical = adaptive && actualInterval >= 5
    DispatchQueue.global(qos: .utility).async {
      let a = self.sampler.sample(external: external, economical: economical, track: track)
      DispatchQueue.main.async {
        if a.external == self.includeLoopback {
          self.busy = false
          self.refresh()
          return
        }
        let first = self.data.jobs.isEmpty
        Controls.shared.reconcile(a.jobs)
        self.data = a
        self.schedule()
        self.busy = false
        if first {
          DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.refresh() }
          return
        }
        self.insights.record(a)
        let values = [a.cpu, a.ram / a.total * 100, a.down + a.up, a.battery]
        self.history = zip(self.history, values).map { Array(($0 + [$1]).suffix(48)) }
      }
    }
  }
}
struct Trend: View {
  let values: [Double], color: Color
  var body: some View {
    Canvas { ctx, size in
      guard values.count > 1 else { return }
      var path = Path()
      let high = max(1, values.max() ?? 1)
      for (i, v) in values.enumerated() {
        let p = CGPoint(
          x: Double(i) * size.width / Double(values.count - 1),
          y: size.height * (1 - 0.88 * v / high))
        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
      }
      ctx.stroke(path, with: .color(color), lineWidth: 1.8)
      path.addLine(to: .init(x: size.width, y: size.height))
      path.addLine(to: .init(x: 0, y: size.height))
      ctx.fill(
        path,
        with: .linearGradient(
          Gradient(colors: [color.opacity(0.28), color.opacity(0.01)]), startPoint: .zero,
          endPoint: .init(x: 0, y: size.height)))
    }
  }
}
struct Metric: View {
  let name: String, icon: String, value: String, note: String, tint: Color, values: [Double]
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Label(name, systemImage: icon).font(.headline).foregroundStyle(tint)
      Text(value).font(.system(size: 25, weight: .semibold, design: .rounded)).monospacedDigit()
        .minimumScaleFactor(0.65)
      Text(note).font(.caption).foregroundStyle(.secondary).minimumScaleFactor(0.7)
      Trend(values: values, color: tint).frame(height: 26).padding(.horizontal, -14)
    }.lineLimit(1).padding([.top, .horizontal], 14).frame(maxWidth: .infinity, alignment: .leading)
      .background(
        LinearGradient(
          colors: [tint.opacity(0.13), tint.opacity(0.025)], startPoint: .topLeading,
          endPoint: .bottomTrailing)
      )
      .clipShape(RoundedRectangle(cornerRadius: 18)).glassEffect(
        .regular, in: .rect(cornerRadius: 18))
  }
}
struct StorageMeter: View {
  let usage: StorageUsage?
  var compact = false

  private func size(_ bytes: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .decimal)
  }

  var body: some View {
    Group {
      if let usage {
        let used = size(usage.used) + " used"
        let left = size(usage.available) + " available"
        let bar = ProgressView(value: usage.fraction).progressViewStyle(.linear)
          .tint(usage.fraction >= 0.9 ? Color.orange : .indigo)
        if compact {
          VStack(spacing: 5) {
            HStack {
              Text("Storage")
              Spacer()
              Text(size(usage.total) + " total").foregroundStyle(.secondary)
            }
            bar
            HStack {
              Text(used)
              Spacer()
              Text(left)
            }.font(.caption)
          }
        } else {
          HStack(spacing: 12) {
            Label("Storage", systemImage: "internaldrive").fontWeight(.semibold)
            Text(used + " of " + size(usage.total)).foregroundStyle(.secondary)
            bar
            Text(left).fontWeight(.medium)
          }.padding(.horizontal, 14).padding(.vertical, 9).glassEffect()
        }
      } else {
        LabeledContent("Storage", value: "Unavailable").foregroundStyle(.secondary)
      }
    }.monospacedDigit().accessibilityElement(children: .combine)
      .help("Startup disk space. macOS may also count space it can reclaim as available.")
  }
}

struct Overview: View {
  @ObservedObject var m: Model
  var body: some View {
    let a = m.data
    let ready = !m.history[0].isEmpty
    HStack(spacing: 12) {
      Metric(
        name: "CPU", icon: "cpu", value: ready ? fmt(a.cpu) + "%" : "—",
        note: "\(ProcessInfo.processInfo.activeProcessorCount) logical cores", tint: blue,
        values: m.history[0])
      Metric(
        name: "Memory", icon: "memorychip", value: gb(a.ram), note: "of " + gb(a.total) + " in use",
        tint: .purple, values: m.history[1])
      Metric(
        name: a.external ? "External" : "All traffic", icon: "network",
        value: a.netOK ? rate(a.down) : "—",
        note: a.netOK ? "↓ In    ↑ " + rate(a.up) : "Waiting for traffic data", tint: .teal,
        values: m.history[2])
      Metric(
        name: "Battery", icon: "battery.75percent",
        value: a.charge.isEmpty ? "—" : "\(Int(a.battery))%",
        note: a.batteryETA.isEmpty ? a.charge + "  " + a.watts : a.batteryETA,
        tint: .green, values: m.history[3]
      ).help([a.estimate, a.watts].filter { !$0.isEmpty }.joined(separator: " · "))
    }
  }
}
struct Badge: View {
  let j: Job
  var body: some View {
    if let range = j.path.range(of: ".app/") {
      Image(nsImage: NSWorkspace.shared.icon(forFile: String(j.path[..<range.upperBound])))
        .resizable().frame(width: 29, height: 29)
    } else {
      Image(
        systemName: j.local
          ? (j.vm.isEmpty ? "terminal.fill" : "shippingbox.fill") : "gearshape.fill"
      )
      .foregroundStyle(j.local ? blue : .secondary).frame(width: 28, height: 28).background(
        .quaternary, in: .rect(cornerRadius: 8))
    }
  }
}
struct Row: View {
  let j: Job, k: Int
  var body: some View {
    HStack(spacing: 7) {
      Badge(j: j)
      VStack(alignment: .leading, spacing: 2) {
        Text(j.title).fontWeight(.medium).truncationMode(.middle)
        Text(j.detail).font(.caption).foregroundStyle(j.paused ? Color.orange : Color.secondary)
      }.frame(maxWidth: .infinity, alignment: .leading)
      Text(String(j.pid)).foregroundStyle(.secondary).frame(width: 54, alignment: .trailing)
      ForEach(0..<5, id: \.self) { i in
        let values = [
          fmt(j.cpu) + "%", ram(j.ram), j.down.map(rate) ?? "—", j.up.map(rate) ?? "—",
          j.power.map(power) ?? "—",
        ]
        Text(values[i]).foregroundStyle(k == i ? blue : Color.primary).frame(
          width: 88, alignment: .trailing)
      }
      Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary).frame(width: 14)
    }.monospacedDigit().lineLimit(1).padding(.horizontal, 12).frame(height: 48).contentShape(
      Rectangle())
  }
}
struct Inspector: View {
  @ObservedObject var m: Model
  let original: Job
  @Stored private var action: OperationKind?
  @Stored private var message = ""
  @Stored private var busy = false
  @Stored var showHistory = false
  @Environment(\.dismiss) var dismiss
  func button(_ op: OperationKind) -> some View {
    Button(op.rawValue) { action = op }.disabled(busy)
  }
  var body: some View {
    let live = m.data.jobs.first { $0.id == original.id }
    let j = live ?? original
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Badge(j: j)
        Text(j.title).font(.title2.bold()).lineLimit(1).truncationMode(.middle)
        Spacer()
        Button {
          if m.watched.contains(j.watchKey) {
            m.watched.remove(j.watchKey)
          } else {
            m.watched.insert(j.watchKey)
          }
        } label: {
          Image(systemName: m.watched.contains(j.watchKey) ? "star.fill" : "star").foregroundStyle(
            .orange)
        }.help("Toggle watchlist for this program or project")
        Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
      }
      Picker("Task view", selection: $showHistory) {
        Text("Details").tag(false)
        Text("Task history").tag(true)
      }.pickerStyle(.segmented).labelsHidden()
      if showHistory {
        TaskHistory(series: m.insights.tasks, job: j)
      } else {
        if !j.explanation.isEmpty { Text(j.explanation).foregroundStyle(.secondary) }
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
          GridRow {
            Text("Process").foregroundStyle(.secondary)
            Text(
              "PID \(j.pid)   ·   Parent \(j.parent)   ·   "
                + (j.uid == getuid() ? "Your account" : "System or other user"))
          }
          GridRow {
            Text("Location").foregroundStyle(.secondary)
            Text(j.path).textSelection(.enabled)
          }
          if !j.folder.isEmpty {
            GridRow {
              Text("Folder").foregroundStyle(.secondary)
              Text(j.folder).textSelection(.enabled)
            }
          }
          if !j.ports.isEmpty {
            GridRow {
              Text("TCP ports").foregroundStyle(.secondary)
              Text(j.ports.joined(separator: ", ")).textSelection(.enabled)
            }
          }
          GridRow {
            Text("Resources").foregroundStyle(.secondary)
            Text(
              fmt(j.cpu) + "% CPU   ·   " + ram(j.ram) + " RAM   ·   " + (j.power.map(power) ?? "—")
                + " estimated CPU power")
          }
          GridRow {
            Text("Network").foregroundStyle(.secondary)
            Text("↓ " + (j.down.map(rate) ?? "—") + "    ↑ " + (j.up.map(rate) ?? "—"))
          }
        }
        HStack {
          Button("Copy PID") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(String(j.pid), forType: .string)
          }
          if j.folder.hasPrefix("/") && j.folder != "/" {
            Button("Open folder") {
              NSWorkspace.shared.open(URL(fileURLWithPath: j.folder, isDirectory: true))
            }
          }
          if j.path.hasPrefix("/") && FileManager.default.fileExists(atPath: j.path) {
            Button("Show in Finder") {
              NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: j.path)])
            }
          }
        }
        Divider()
        if live == nil {
          Text("This task has ended.")
        } else if !j.vm.isEmpty {
          Text(
            "This is a complete Linux environment. Stopping it shuts down all websites and databases inside it through Lima."
          )
          button(.stop)
        } else if j.name == "WindowServer" {
          Text(
            "View only. Stopping WindowServer can log you out. Its CPU reading is per core. Close unused windows to reduce drawing work."
          ).foregroundStyle(.secondary)
        } else if j.protected {
          Text(
            "View only. Current protects system processes, managed helpers and infrastructure. For Lima services, select the corresponding VM to shut it down."
          ).foregroundStyle(.secondary)
        } else {
          Text(
            "Lower priority gives other tasks more CPU time when your Mac is busy. Pausing keeps memory in use."
          ).foregroundStyle(.secondary)
          HStack {
            button(j.paused ? .resume : .pause)
            if !j.paused {
              button(.slow).disabled(j.nice >= 20)
              Spacer()
              button(.stop).foregroundStyle(.red)
            }
          }
        }
        if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
      }
    }.padding(26).frame(width: 530).fixedSize(horizontal: false, vertical: true)
      .alert(item: $action) { op in
        let proceed = {
          busy = true
          message = "Working…"
          Controls.shared.perform(op, j) { result in
            message = result
            busy = false
            m.refresh()
          }
        }
        return Alert(
          title: Text("\(op.rawValue) — \(j.title) (\(j.pid))?"), message: Text(op.warning),
          primaryButton: op == .stop
            ? .destructive(Text(op.rawValue), action: proceed)
            : .default(Text(op.rawValue), action: proceed), secondaryButton: .cancel())
      }
  }
}
struct Dashboard: View {
  @Environment(\.openWindow) private var openDashboard
  @ObservedObject var m: Model
  @Stored private var options = false
  @Stored var expanded = Set<String>()
  @Stored private var sort = 1
  @Stored private var ascending = false
  @Stored private var selected: Job?
  @Stored private var help = false
  var jobs: [Job] { Self.filtered(m, sort: sort, ascending: ascending) }
  static func filtered(_ m: Model, sort: Int, ascending: Bool) -> [Job] {
    m.data.jobs.filter { j in
      switch m.scope {
      case 1: if j.uid != getuid() { return false }
      case 2: if !j.local { return false }
      case 3: if (j.down ?? 0) + (j.up ?? 0) == 0 { return false }
      case 4: if !j.paused { return false }
      case 5: if !m.watched.contains(j.watchKey) { return false }
      default: break
      }
      return m.query.isEmpty
        || "\(j.title) \(j.pid) \(j.path) \(j.folder) \(j.detail)".localizedCaseInsensitiveContains(
          m.query)
    }.sorted {
      let a = score($0, sort)
      let b = score($1, sort)
      if a == b { return $0.pid < $1.pid }
      if a < 0 || b < 0 { return a > b }
      return ascending ? a < b : a > b
    }
  }
  var sidebar: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44)
        Text("Current").font(.system(size: 21, weight: .bold, design: .rounded))
      }.padding(.bottom, 8)
      Text("Activity").font(.caption.bold()).foregroundStyle(.secondary).padding(.leading, 10)
      ScrollView {
        VStack(alignment: .leading, spacing: 3) {
      ForEach([0, 10, 8, 1, 2, 3, 13, 12, 14, 4, 5, 9, 11, 6, 7], id: \.self) { i in
        Button {
          if i == 7 { m.insights.latest = nil }
          if i == 6 { m.historyMetric = .cpu }
          m.scope = i
          m.query = ""
        } label: {
          HStack {
            Image(systemName: symbols[i]).frame(width: 19).foregroundStyle(
              m.scope == i ? .white : blue)
            Text(scopes[i])
            if i == 9, let c = m.data.heat.cpu.max() {
              Spacer()
              Text(String(format: "%.0f°C", c)).monospacedDigit().font(.caption.bold())
            }
            if i == 7 && m.insights.latest != nil {
              Circle().fill(.orange).frame(width: 8, height: 8)
            }
            Spacer()
          }
          .padding(.horizontal, 10).padding(.vertical, 6).foregroundStyle(
            m.scope == i ? Color.white : Color.primary
          ).background(
            m.scope == i ? blue : Color.clear, in: .capsule
          ).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
        }
      }
      VStack(alignment: .leading, spacing: 7) {
        Text("Memory pressure").font(.caption).foregroundStyle(.secondary)
        HStack {
          Circle().fill(
            m.data.pressure == "Normal"
              ? Color.green : m.data.pressure == "Critical" ? Color.red : Color.orange
          ).frame(width: 8, height: 8)
          Text(m.data.pressure).fontWeight(.medium)
        }
        if let swap = m.data.swap {
          Text("Swap  " + ram(swap)).font(.caption).foregroundStyle(.secondary)
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(
        .quaternary.opacity(0.6), in: .rect(cornerRadius: 14)
      ).padding(.bottom, 6)
      Button {
        options.toggle()
      } label: {
        Label("Preferences", systemImage: "slider.horizontal.3")
      }.buttonStyle(.plain).padding(6)
        .popover(isPresented: $options) { PreferencesPanel(m: m, updater: m.updates) }
      Button {
        help.toggle()
      } label: {
        Label("Reading the numbers", systemImage: "questionmark.circle")
      }.buttonStyle(.plain).foregroundStyle(.secondary).padding(6)
        .popover(isPresented: $help) {
          VStack(alignment: .leading, spacing: 12) {
            Text("Reading the numbers").font(.title3.bold())
            Text(
              "CPU shows the whole Mac. Each task uses 100% for one fully busy core, so it can exceed 100%."
            )
            Text(
              "Memory includes wired and compressed RAM. Task footprints may include shared memory. Normal pressure means macOS can handle demand. Swap is disk space used for memory."
            )
            Text(
              "External excludes localhost. All traffic may count both ends of a local transfer. A dash means no measurement."
            )
            Text(
              "Power estimates CPU energy per second. The battery card shows net charging or discharging, including the effect of the screen and other hardware."
            )
            Text(
              "Local servers includes project tools and TCP listeners. A listening port does not necessarily mean a public website. Each Lima VM includes all tasks running inside it."
            )
          }.padding(20).frame(width: 355)
        }
    }.padding(14).frame(width: 202).frame(maxHeight: .infinity).background(.ultraThinMaterial)
  }
  var body: some View {
    let rows = m.scope < 6 ? jobs : []
    let grouped = m.scope == 8
    let groups =
      grouped ? AppGroup.make(m.data.jobs, query: m.query, sort: sort, ascending: ascending) : []
    let count = grouped ? groups.count : rows.count
    HStack(spacing: 0) {
      sidebar
      if m.scope == 12 {
        StorageCenter(usage: m.data.storage)
      } else if m.scope == 13 {
        TrafficPanel(model: m, store: m.insights)
      } else if m.scope == 14 {
        StartupPanel()
      } else if m.scope == 10 || m.scope == 11 {
        StatusPanel(model: m, battery: m.scope == 11)
      } else if m.scope == 9 {
        HistoryPanel(store: m.insights, heat: m.data.heat, metric: .cpuHeat)
      } else if m.scope == 6 {
        HistoryPanel(store: m.insights, metric: m.historyMetric)
      } else if m.scope == 7 {
        AlertsPanel(store: m.insights)
      } else {
        VStack(spacing: 18) {
          HStack {
            Text(scopes[m.scope]).font(.system(size: 25, weight: .bold, design: .rounded))
            Text("\(count)").font(.callout.bold()).foregroundStyle(.secondary).padding(
              .horizontal, 9
            ).padding(.vertical, 4).background(.quaternary, in: .capsule)
            Spacer()
            HStack {
              Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
              TextField("Task, project, port or PID", text: $m.query).textFieldStyle(.plain)
              if !m.query.isEmpty {
                Button {
                  m.query = ""
                } label: {
                  Image(systemName: "xmark.circle.fill")
                }.buttonStyle(.plain)
              }
            }
            .padding(.horizontal, 12).frame(width: 237, height: 32).glassEffect()
            Button {
              m.refresh()
            } label: {
              Image(systemName: "arrow.clockwise")
            }.buttonStyle(.glass).help("Refresh now")
          }
          Overview(m: m)
          Button {
            m.query = ""
            m.scope = 12
          } label: {
            StorageMeter(usage: m.data.storage)
          }.buttonStyle(.plain).help("Explore storage by file type and review older files")
          VStack(spacing: 0) {
            HStack(spacing: 7) {
              Text(grouped ? "App or project" : "Task").frame(
                maxWidth: .infinity, alignment: .leading)
              Text(grouped ? "Tasks" : "PID").frame(width: 54, alignment: .trailing)
              ForEach(fields.indices, id: \.self) { i in
                Button {
                  if sort == i {
                    ascending.toggle()
                  } else {
                    sort = i
                    ascending = false
                  }
                } label: {
                  HStack(spacing: 3) {
                    Text(fields[i])
                    if i == sort {
                      Image(systemName: ascending ? "chevron.up" : "chevron.down").font(.caption2)
                    }
                  }
                  .frame(width: 88, alignment: .trailing).foregroundStyle(
                    sort == i ? blue : Color.secondary
                  ).contentShape(Rectangle())
                }.buttonStyle(.plain)
              }
              Spacer().frame(width: 14)
            }.font(.caption.bold()).foregroundStyle(.secondary).padding(12)
            Divider()
            ScrollView {
              LazyVStack(spacing: 0) {
                if grouped {
                  ForEach(groups) { group in
                    let open = expanded.contains(group.id)
                    Button {
                      if open { expanded.remove(group.id) } else { expanded.insert(group.id) }
                    } label: {
                      GroupRow(group: group, sort: sort, expanded: open)
                    }.buttonStyle(.plain)
                    if open {
                      ForEach(group.members) { job in
                        Button {
                          selected = job
                        } label: {
                          Row(j: job, k: sort).padding(.leading, 18)
                        }.buttonStyle(.plain)
                        Divider().padding(.leading, 66)
                      }
                    }
                    Divider()
                  }
                }
                ForEach(rows) { j in
                  Button {
                    selected = j
                  } label: {
                    Row(j: j, k: sort)
                  }.buttonStyle(.plain)
                  Divider().padding(.leading, 48)
                }
              }
            }.id("\(sort)-\(ascending)-\(m.scope)-\(m.query)").overlay {
              if count == 0 {
                if m.scope == 5 && m.query.isEmpty {
                  ContentUnavailableView(
                    "No watched tasks running", systemImage: "star",
                    description: Text(
                      "Select a task and click its star to follow this program across launches."))
                } else {
                  ContentUnavailableView(
                    m.data.jobs.isEmpty ? "Reading tasks…" : "No matching tasks",
                    systemImage: "rectangle.stack")
                }
              }
            }
          }.background(.background.opacity(0.76), in: .rect(cornerRadius: 17)).overlay(
            RoundedRectangle(cornerRadius: 17).stroke(.quaternary))
          HStack {
            Circle().fill(.green).frame(width: 7, height: 7)
            Text("Live · \(m.actualInterval) sec")
            Text(m.data.sampled, style: .time)
            Spacer()
            if let alert = m.insights.latest {
              Button {
                m.scope = 7
                m.insights.latest = nil
              } label: {
                Label(alert.kind.rawValue + " · Review alert", systemImage: "bell.fill")
                  .foregroundStyle(.orange)
              }.buttonStyle(.plain)
            } else {
              Text(
                grouped
                  ? "Expand a group · Totals include available readings and may count shared RAM twice"
                  : "Select a task for details and history")
            }
          }.font(.caption).foregroundStyle(.secondary)
        }.padding(20)
      }
    }.background(
      LinearGradient(
        colors: [blue.opacity(0.085), Color.purple.opacity(0.035), .clear], startPoint: .topLeading,
        endPoint: .bottomTrailing)
    )
    .frame(minWidth: 1040, minHeight: 660).onAppear {
      let open = openDashboard
      Delegate.reopen = {
        open(id: "home")
        NSApp.activate(ignoringOtherApps: true)
      }
    }.sheet(item: $selected) { Inspector(m: m, original: $0) }
  }
}
struct Quick: View {
  @ObservedObject var m: Model
  @Environment(\.openWindow) var openWindow
  @Environment(\.dismiss) var dismiss
  func show(_ i: Int) {
    m.scope = i
    m.query = ""
    dismiss()
    openWindow(id: "home")
    NSApp.activate(ignoringOtherApps: true)
  }
  var body: some View {
    let d = m.data
    VStack(alignment: .leading, spacing: 11) {
      HStack {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 31, height: 31)
        Text("Current").font(.headline)
        Spacer()
        Text("\(d.jobs.count) tasks").foregroundStyle(.secondary)
      }
      LabeledContent("CPU", value: fmt(d.cpu) + "%")
      Button {
        show(9)
      } label: {
        HStack {
          Label("CPU heat", systemImage: "thermometer.medium")
          Spacer()
          Text((d.heat.cpu.max().map { Measure.cpuHeat.format($0) + " · " } ?? "") + d.heat.state)
          Image(systemName: "chevron.right").font(.caption)
        }
      }.buttonStyle(.plain)
      LabeledContent("Memory", value: gb(d.ram) + " / " + gb(d.total))
      StorageMeter(usage: d.storage, compact: true)
      LabeledContent(
        d.external ? "External" : "All traffic",
        value: d.netOK ? "↓ " + rate(d.down) + "  ↑ " + rate(d.up) : "—")
      LabeledContent("Battery", value: d.charge.isEmpty ? "—" : "\(Int(d.battery))% · " + d.charge)
      if !d.estimate.isEmpty { Text(d.estimate).font(.caption).foregroundStyle(.secondary) }
      Divider()
      if let event = m.insights.latest {
        Button {
          m.insights.latest = nil
          show(7)
        } label: {
          Label(event.kind.rawValue, systemImage: "bell.fill").foregroundStyle(.orange)
        }
      }
      Text("Most memory").font(.caption.bold()).foregroundStyle(.secondary)
      ForEach(Array(d.jobs.sorted { $0.ram > $1.ram }.prefix(3))) { j in
        LabeledContent(j.title, value: ram(j.ram)).lineLimit(1)
      }
      Divider()
      HStack {
        Button("All tasks") { show(0) }
        Button("Local servers") { show(2) }
        Spacer()
        Button("Quit") { NSApp.terminate(nil) }
      }
    }.padding(16).frame(width: 320).monospacedDigit()
  }
}
#if !TESTING
  @main struct CurrentApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject var model = Model()
    var body: some Scene {
      Window("Current", id: "home") { Dashboard(m: model) }.defaultSize(width: 1160, height: 760)
        .windowStyle(.hiddenTitleBar)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
      MenuBarExtra {
        Quick(m: model)
      } label: {
        HStack(spacing: 4) {
          Image(systemName: model.insights.latest == nil ? "waveform.path.ecg" : "bell.badge.fill")
            .accessibilityLabel("Current")
          if !model.menuText.isEmpty { Text(model.menuText).monospacedDigit() }
        }
      }
      .menuBarExtraStyle(.window)
    }
  }
#endif

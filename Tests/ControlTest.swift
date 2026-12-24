import Darwin
import Foundation

@main struct ControlTest {
  static func main() throws {
    if CommandLine.arguments.dropFirst().first == "--crash-fixture" {
      try crashFixture()
      return
    }
    try checkProduction()
    checkBatteryETA()
    try checkBatteryUsage()
    try checkInsights()
    try checkHeat()
    checkTaskActivity()
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sleep")
    p.arguments = ["60"]
    try p.run()
    defer {
      if p.isRunning {
        kill(p.processIdentifier, SIGCONT)
        p.terminate()
      }
    }
    let s = Sampler()
    let first = s.sample()
    precondition(!first.jobs.isEmpty && first.ram > 0 && first.total > 0)
    precondition(first.jobs.first(where: { $0.pid == 1 })?.protected == true)
    precondition(first.jobs.first(where: { $0.pid == getpid() })?.protected == true)
    precondition(!first.netOK)
    usleep(300000)
    let next = s.sample()
    precondition((0...100).contains(next.cpu) && (0...100).contains(next.battery))
    precondition(next.down >= 0 && next.up >= 0)
    precondition(next.jobs.allSatisfy { ($0.power ?? 0) >= 0 && $0.ram >= 0 })
    precondition(!s.sample(external: false).netOK)
    print("PASS  Sampling, protected processes and network baseline reset")
    func job() -> Job { s.sample().jobs.first { $0.pid == p.processIdentifier }! }
    let original = job()
    var stale = original
    stale.start += 1
    Controls.shared.perform(.pause, stale) { precondition($0.contains("changed")) }
    precondition(!job().paused)
    var blocked = original
    blocked.path = "/System/Library/Example"
    Controls.shared.perform(.pause, blocked) { precondition($0.contains("protected")) }
    precondition(!job().paused)
    var server = original
    server.path = "node"
    server.project = "Example"
    server.ports = ["5173"]
    precondition(server.local && server.watchKey == "Example/node" && server.title.contains("Vite"))
    precondition(Controls.limaCommand("demo") == ["stop", "--tty=false", "demo"])
    for invalid in ["", "--force", "..", "../../demo"] {
      precondition(Controls.limaCommand(invalid) == nil)
    }
    precondition(
      rate(1200) == "1.2 KB/s" && ram(1_073_741_824) == "1.0 GB" && power(0.125) == "125 mW")
    print("PASS  Stale identity, system guard, labels, units and Lima command validation")
    func act(_ op: OperationKind) { Controls.shared.perform(op, job()) { print(op.rawValue, $0) } }
    if original.nice < 20 {
      act(.slow)
      precondition(job().nice > original.nice)
    }
    act(.pause)
    precondition(job().paused)
    Controls.shared.perform(.stop, job()) { precondition($0.contains("Resume")) }
    act(.resume)
    precondition(!job().paused)
    act(.pause)
    Controls.shared.cleanup()
    precondition(!job().paused)
    act(.stop)
    p.waitUntilExit()
    precondition(p.terminationStatus == SIGTERM)
    Controls.shared.perform(.pause, original) { precondition($0.contains("changed")) }
    print("PASS  Controls, normal quit cleanup and ended process handling")
    let defaults = UserDefaults.standard
    let keys = ["interval", "localTraffic", "watched"]
    let saved = keys.map { defaults.object(forKey: $0) }
    defer { for (k, v) in zip(keys, saved) { defaults.set(v, forKey: k) } }
    let model = Model(live: false)
    model.interval = 5
    model.includeLoopback = true
    model.watched = ["Example/node"]
    let restored = Model(live: false)
    precondition(
      restored.interval == 5 && restored.includeLoopback && restored.watched == ["Example/node"])
    model.timer?.invalidate()
    restored.timer?.invalidate()
    model.data.jobs = [original, server]
    model.scope = 5
    precondition(Dashboard.filtered(model, sort: 1, ascending: false).count == 1)
    model.scope = 2
    model.query = "5173"
    precondition(
      Dashboard.filtered(model, sort: 1, ascending: false).first?.title == "Vite · Node.js")
    model.query = ""
    model.scope = 3
    precondition(Dashboard.filtered(model, sort: 2, ascending: true).isEmpty)
    model.scope = 0
    model.data.jobs[1].ram = original.ram + 1
    precondition(
      Dashboard.filtered(model, sort: 1, ascending: false).first?.ram == original.ram + 1)
    precondition(Dashboard.filtered(model, sort: 1, ascending: true).first?.ram == original.ram)
    print("PASS  Scope filters, port search and two-way memory sorting")
    print("PASS  Preferences and watchlist round trip")
  }
}

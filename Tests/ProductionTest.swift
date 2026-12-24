import CryptoKit
import Darwin
import Foundation

func crashFixture() throws {
  let pid = Int32(CommandLine.arguments[2])!
  guard
    let job = Sampler().sample().jobs.first(where: {
      $0.pid == pid && $0.parent == getppid() && $0.path == "/bin/sleep"
    })
  else { exit(1) }
  Controls.shared.perform(.pause, job) { _ in }
  usleep(100000)
  guard PauseIdentity.matches(job.pid, job.start, stopped: true) else { exit(1) }
  kill(getpid(), SIGKILL)
}
func checkProduction() throws {
  // The sleeping target must outlive the monitor and not be orphaned with it.
  let target = Process()
  target.executableURL = URL(fileURLWithPath: "/bin/sleep")
  target.arguments = ["60"]
  try target.run()
  let pid = target.processIdentifier
  defer {
    if target.isRunning {
      kill(pid, SIGCONT)
      target.terminate()
    }
  }
  let start = usage(pid)!.ri_proc_start_abstime
  let fixture = Process()
  fixture.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
  fixture.arguments = ["--crash-fixture", String(pid)]
  try fixture.run()
  fixture.waitUntilExit()
  precondition(fixture.terminationStatus == SIGKILL)
  for _ in 0..<40 {
    if PauseIdentity.matches(pid, start, stopped: false) { break }
    usleep(50000)
  }
  let resumed = PauseIdentity.matches(pid, start, stopped: false)
  if usage(pid)?.ri_proc_start_abstime == start {
    kill(pid, SIGCONT)
    kill(pid, SIGTERM)
  }
  precondition(resumed)
  print("PASS  Paused child resumed after forced monitor exit")
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let file = directory.appendingPathComponent("history.json")
  let s = Insights(url: file)
  s.record(Reading())
  s.save(flush: true)
  try Data("incomplete".utf8).write(to: file)
  let restored = Insights(url: file)
  precondition(restored.timeline.points.count == 1 && !restored.issue.isEmpty)
  restored.clear()
  precondition(
    !FileManager.default.fileExists(atPath: file.appendingPathExtension("previous").path))
  let health = Health.from(
    Data(
      #"{"SPPowerDataType":[{"sppower_battery_health_info":{"sppower_battery_cycle_count":42,"sppower_battery_health":"Good","sppower_battery_health_maximum_capacity":"99%"}}]}"#
        .utf8))
  precondition(health.cycles == 42 && health.condition == "Normal" && health.capacity == "99%")
  precondition(Health.from(Data()).cycles == nil)
  for (b, h, l, want) in [
    (false, false, false, 3), (true, false, false, 5), (true, true, false, 10),
    (false, false, true, 10),
  ] {
    precondition(
      RefreshPolicy.interval(3, adaptive: true, onBattery: b, hidden: h, lowPower: l) == want)
    precondition(
      RefreshPolicy.interval(3, adaptive: false, onBattery: b, hidden: h, lowPower: l) == 3)
  }
  var reading = Reading()
  reading.pressure = "Normal"
  precondition(Finding.evaluate(reading, limits: Limits()).isEmpty)
  reading.hot = true
  reading.charge = "Discharging"
  reading.battery = 10
  reading.pressure = "Critical"
  reading.cpu = 90
  precondition(Finding.evaluate(reading, limits: Limits()).map(\.scope) == [9, 8, 0, 11])
  let key = Curve25519.Signing.PrivateKey()
  let data = Data("fixture".utf8)
  let signature = try key.signature(for: data)
  try VerifiedRelease.verify(data, signature: signature, publicKey: key.publicKey.rawRepresentation)
  do {
    try VerifiedRelease.verify(
      data + Data([1]), signature: signature, publicKey: key.publicKey.rawRepresentation)
    preconditionFailure()
  } catch UpdateError.invalid {}
  precondition(VerifiedRelease.newer("2.10.0", than: "2.9.0"))
  let entries: [[String: Any]] = [
    "v1.0.1", "v1.1.0", "other-v9.0.0", "v2.0.1",
    "v3.0.0", "v4.0.0", "v../5.0.0", "v1.0.2",
  ].map { tag in
    [
      "tag_name": tag, "draft": tag == "v3.0.0", "prerelease": tag == "v2.0.1",
      "assets": tag == "v4.0.0"
        ? [] : [["name": VerifiedRelease.file], ["name": VerifiedRelease.file + ".sig"]],
    ]
  }
  let feed = try JSONSerialization.data(withJSONObject: entries)
  let best = try VerifiedRelease.candidate(feed, current: "1.0.0")
  let same = try VerifiedRelease.candidate(feed, current: "1.1.0")
  precondition(best == "1.1.0" && same == nil)
  print("PASS  Public feed selection, version ordering, channel and asset filters")
  for bad in ["1.0.0", "2.0.0", "2.0.1-beta", "../file", "9.8.", "a.b.c"] {
    precondition(!VerifiedRelease.newer(bad, than: "2.0.0"))
  }
  print(
    "PASS  Corrupt history recovery, clear, battery health, cadence, diagnostics, signed update and tamper rejection"
  )
}

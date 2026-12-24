import AppKit
import UserNotifications

enum OperationKind: String, Identifiable {
  case pause = "Pause"
  case resume = "Resume"
  case slow = "Lower priority"
  case stop = "Stop"
  var id: String { rawValue }
  var warning: String {
    switch self {
    case .pause:
      return
        "The task will freeze and may hold files or connections open. Resume it here or quit Current to resume tasks paused by Current."
    case .resume: return "Allow this task to run again."
    case .slow:
      return
        "Give other tasks preference when the CPU is busy. This does not free RAM. Restart the task to restore its usual priority."
    case .stop:
      return
        "Save your work first. Unsaved changes may be lost and connected websites may go offline. Some services restart automatically."
    }
  }
}
class Controls {
  static let shared = Controls()
  static func limaCommand(_ vm: String) -> [String]? {
    guard !vm.isEmpty, !vm.hasPrefix("-"), !vm.contains("/"), vm != ".", vm != ".." else {
      return nil
    }
    return ["stop", "--tty=false", vm]
  }
  var suspended = [String: Job]()
  private var guards = [String: PauseGuard]()
  func reconcile(_ jobs: [Job]) {
    guard !suspended.isEmpty else { return }
    for (id, job) in suspended
    where !PauseIdentity.matches(job.pid, job.start, stopped: true) || guards[id]?.alive != true {
      if PauseIdentity.matches(job.pid, job.start, stopped: true) { kill(job.pid, SIGCONT) }
      guards.removeValue(forKey: id)?.disarm()
      suspended.removeValue(forKey: id)
    }
  }
  func perform(_ op: OperationKind, _ j: Job, done: @escaping (String) -> Void) {
    guard j.start != 0, usage(j.pid)?.ri_proc_start_abstime == j.start, j.mine else {
      done("Task has changed or ended. Refresh and try again.")
      return
    }
    if op == .stop, let args = Self.limaCommand(j.vm),
      j.name == "com.apple.Virtualization.VirtualMachine"
    {
      let p = Process()
      guard
        let executable = [
          NSHomeDirectory() + "/.local/bin/limactl", "/opt/homebrew/bin/limactl",
          "/usr/local/bin/limactl",
        ].first(where: { FileManager.default.isExecutableFile(atPath: $0) })
      else {
        done("Lima was not found.")
        return
      }
      p.executableURL = URL(fileURLWithPath: executable)
      p.arguments = args
      var env = ProcessInfo.processInfo.environment
      env["PATH"] =
        NSHomeDirectory()
        + "/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
      p.environment = env
      p.terminationHandler = { proc in
        DispatchQueue.main.async {
          done(
            proc.terminationStatus == 0
              ? "Shutdown completed." : "Lima could not shut down this VM. Check Lima’s status.")
        }
      }
      do { try p.run() } catch { done(error.localizedDescription) }
      return
    }
    guard !j.protected else {
      done("This task is protected.")
      return
    }
    var result: Int32 = 0
    switch op {
    case .slow: result = setpriority(PRIO_PROCESS, UInt32(j.pid), Int32(min(20, j.nice + 5)))
    case .pause:
      guard !j.paused, suspended[j.id] == nil, let helper = PauseGuard(j),
        PauseIdentity.matches(j.pid, j.start, stopped: false)
      else {
        done("Could not arm crash recovery. The task was left running.")
        return
      }
      result = kill(j.pid, SIGSTOP)
      if result == 0 {
        suspended[j.id] = j
        guards[j.id] = helper
      } else {
        helper.disarm()
      }
    case .resume:
      result = kill(j.pid, SIGCONT)
      if result == 0 {
        suspended[j.id] = nil
        guards.removeValue(forKey: j.id)?.disarm()
      }
    case .stop:
      if j.paused || suspended[j.id] != nil {
        done("Resume this task before stopping it.")
        return
      }
      if let app = NSRunningApplication(processIdentifier: j.pid), app.activationPolicy == .regular
      {
        done(
          app.terminate()
            ? "Quit requested. Check the app for save prompts." : "The app declined to quit.")
        return
      }
      result = kill(j.pid, SIGTERM)
    }
    done(
      result == 0
        ? (op == .stop ? "Stop requested. Check the list for changes." : "Request succeeded.")
        : String(cString: strerror(errno)))
  }
  func cleanup() {
    for j in suspended.values where usage(j.pid)?.ri_proc_start_abstime == j.start {
      if run("/bin/ps", ["-p", String(j.pid), "-o", "state="]).trimmingCharacters(
        in: .whitespacesAndNewlines
      ).hasPrefix("T") {
        kill(j.pid, SIGCONT)
      }
    }
    suspended.removeAll()
    guards.removeAll()
  }
}
class Delegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
  static weak var updates: UpdateCenter?
  static weak var insights: Insights?
  func applicationDidFinishLaunching(_ notification: Notification) {
    UNUserNotificationCenter.current().delegate = self
  }
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) { completionHandler([.banner, .list]) }
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    DispatchQueue.main.async {
      Self.reopen?()
      NotificationCenter.default.post(name: Notification.Name("CurrentShowAlerts"), object: nil)
      completionHandler()
    }
  }

  static var reopen: (() -> Void)?
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if let action = Self.reopen {
      action()
      return false
    }
    return true
  }
  func applicationWillTerminate(_ notification: Notification) {
    Self.insights?.save(flush: true)
    Controls.shared.cleanup()
    Self.updates?.finish()
  }
}

import Darwin
import Foundation

// A pipe is held only by Current. EOF on exit or a crash releases the monitored task.
enum PauseIdentity {
  static func matches(_ pid: Int32, _ start: UInt64, stopped: Bool) -> Bool {
    guard pid > 1, pid != getpid(), start != 0 else { return false }
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout.size(ofValue: info))
    guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
      info.pbi_uid == getuid(), (info.pbi_status == 4) == stopped
    else { return false }
    var r = rusage_info_v6()
    return withUnsafeMutablePointer(to: &r) {
      proc_pid_rusage(
        pid, RUSAGE_INFO_V6,
        UnsafeMutableRawPointer($0).assumingMemoryBound(to: rusage_info_t?.self))
    } == 0 && r.ri_proc_start_abstime == start
  }
}
#if PAUSE_HELPER
  @main struct Watch {
    static func main() {
      guard CommandLine.arguments.count == 3, let pid = Int32(CommandLine.arguments[1]),
        let start = UInt64(CommandLine.arguments[2]),
        PauseIdentity.matches(pid, start, stopped: false)
      else { exit(1) }
      // Signal readiness before Current pauses anything.
      FileHandle.standardOutput.write(Data([1]))
      let disarmed = FileHandle.standardInput.readData(ofLength: 1)
      if disarmed.isEmpty && PauseIdentity.matches(pid, start, stopped: true) { kill(pid, SIGCONT) }
    }
  }
#else
  final class PauseGuard {
    private let input = Pipe(), process = Process()
    init?(_ job: Job) {
      #if TESTING
        let file = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
          .appendingPathComponent("CurrentPauseGuard")
      #else
        let file = Bundle.main.bundleURL.appendingPathComponent(
          "Contents/Helpers/CurrentPauseGuard")
      #endif
      process.executableURL = file
      process.arguments = [String(job.pid), String(job.start)]
      let output = Pipe()
      process.standardInput = input
      process.standardOutput = output
      do { try process.run() } catch { return nil }
      var fd = pollfd(
        fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
      guard poll(&fd, 1, 1500) > 0, output.fileHandleForReading.readData(ofLength: 1) == Data([1]),
        process.isRunning
      else {
        try? input.fileHandleForWriting.close()
        return nil
      }
    }
    var alive: Bool { process.isRunning }
    func disarm() {
      guard process.isRunning else { return }
      try? input.fileHandleForWriting.write(contentsOf: Data([1]))
      try? input.fileHandleForWriting.close()
    }
    deinit { try? input.fileHandleForWriting.close() }
  }
#endif

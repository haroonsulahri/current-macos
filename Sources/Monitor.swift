import Darwin
import Foundation

func run(_ path: String, _ args: [String], timeout: Double = 4) -> String {
  let p = Process()
  let pipe = Pipe()
  p.executableURL = URL(fileURLWithPath: path)
  p.arguments = args
  p.environment = [
    "LC_ALL": "C", "PATH": "/usr/bin:/usr/sbin:/bin:/sbin", "HOME": NSHomeDirectory(),
  ]
  p.standardOutput = pipe
  p.standardError = FileHandle.nullDevice
  do { try p.run() } catch { return "" }
  let deadline = DispatchWorkItem { [weak p] in if let p, p.isRunning { p.terminate() } }
  DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: deadline)
  defer { deadline.cancel() }
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  guard p.terminationStatus == 0 else { return "" }
  return String(decoding: data, as: UTF8.self)
}
func usage(_ pid: Int32) -> rusage_info_v6? {
  var r = rusage_info_v6()
  return withUnsafeMutablePointer(to: &r) {
    proc_pid_rusage(
      pid, RUSAGE_INFO_V6, UnsafeMutableRawPointer($0).assumingMemoryBound(to: rusage_info_t?.self))
  } == 0 ? r : nil
}
struct Job: Identifiable {
  var pid: Int32, parent: Int32, uid: UInt32, nice: Int, state: String, cpu: Double, ram: Double,
    path: String, start: UInt64
  var id: String { "\(pid)-\(start)" }
  var name: String {
    guard let slash = path.lastIndex(of: "/") else { return path }
    return String(path[path.index(after: slash)...])
  }
  var project = "", folder = "", ports = [String](), vm = "", down: Double?, up: Double?,
    power: Double?
  var local: Bool { !project.isEmpty || !ports.isEmpty }
  var watchKey: String { project.isEmpty ? path : project + "/" + name }
  var explanation: String {
    if !vm.isEmpty {
      return "A Linux virtual machine. Its memory includes every service inside it."
    }
    if name == "limactl" {
      return
        "Lima connects local ports to a Linux environment. Stop the associated VM to close its forwarded ports."
    }
    if name == "php" { return "Runs PHP code, often the backend of a local website." }
    if name == "node" {
      return
        "Runs JavaScript outside the browser. Development servers use it to rebuild and preview websites."
    }
    if name == "esbuild" {
      return "Builds web assets. A development server may restart it automatically."
    }
    if name == "WindowServer" {
      return "macOS draws windows and manages displays with this process."
    }
    if name.hasPrefix("mds") || name.hasPrefix("mdworker") {
      return "Spotlight indexes files for search. Activity often increases after file changes."
    }
    if !ports.isEmpty {
      return
        "Accepts TCP connections. A listening port alone does not mean this task is accessible from the internet."
    }
    if path.contains(".app/Contents/Frameworks/") {
      return
        "A supporting process for its parent application. Quit the main app to close related helpers."
    }
    if path.hasPrefix("/System/") {
      return "Managed by macOS. Some system tasks run only when needed."
    }
    return ""
  }
  var mine: Bool { uid == getuid() && pid != getpid() }
  var paused: Bool { state.hasPrefix("T") }
  var protected: Bool {
    !mine || name == "CurrentPauseGuard" || start == 0 || path.hasPrefix("/Library/Apple/")
      || path.contains(".xpc/")
      || path.contains(".appex/") || path.contains("/Helpers/")
      || path.contains("/Library/PrivilegedHelperTools/") || path.hasPrefix("/System/")
      || path.hasPrefix("/usr/libexec/") || path.hasPrefix("/sbin/") || path.hasPrefix("/usr/sbin/")
      || [
        "limactl", "ssh", "login", "launchd", "sudo", "mysqld", "postgres", "mariadbd",
        "redis-server", "bash", "zsh", "sh", "fish", "tmux",
      ].contains(name) || path.contains(".lima/") || path.contains(".app/Contents/Frameworks/")
  }
  var title: String {
    if !vm.isEmpty { return vm + " · Lima VM" }
    if name == "limactl" && !project.isEmpty { return project + " · Port forwarding" }
    if name == "node" && ports.contains("5173") { return "Vite · Node.js" }
    if name == "php" && !ports.isEmpty { return "PHP server" }
    return name
  }
  var detail: String {
    var parts = [String]()
    if !vm.isEmpty { parts.append("Linux virtual machine") }
    if !project.isEmpty && vm.isEmpty && name != "limactl" { parts.append(project) }
    if !ports.isEmpty { parts.append(":" + ports.joined(separator: "  :")) }
    if paused { parts.append("Paused") } else if nice > 0 { parts.append("Priority +\(nice)") }
    if parts.isEmpty {
      parts.append(
        path.contains(".app/")
          ? ((path.components(separatedBy: ".app/")[0] as NSString).lastPathComponent)
          : (mine ? "Background task" : "macOS"))
    }
    return parts.joined(separator: "  ·  ")
  }
}
// APFS shares space between volumes. Count all space unavailable to the
// startup data volume as used, without scanning files or counting purgeable space as free.
struct StorageUsage: Equatable {
  let total: Int
  let available: Int
  var used: Int { total - available }
  var fraction: Double { Double(used) / Double(total) }

  init?(total: Int, available: Int) {
    guard total > 0, (0...total).contains(available) else { return nil }
    self.total = total
    self.available = available
  }

  static func read() -> Self? {
    let volume = URL(fileURLWithPath: "/System/Volumes/Data", isDirectory: true)
    guard let info = try? volume.resourceValues(forKeys: [
      .volumeTotalCapacityKey, .volumeAvailableCapacityKey
    ]), let total = info.volumeTotalCapacity, let free = info.volumeAvailableCapacity
    else { return nil }
    return Self(total: total, available: free)
  }
}

struct Reading {
  var storage: StorageUsage?
  var transfers = [String: Transfer]()
  var health = Health()
  var heat = HeatReading()
  var discharge: Double?, hot = false, estimate = "", batteryETA = ""
  var pressure = "Unavailable", swap: Double?, external = true, sampled = Date()
  var jobs = [Job](), cpu = 0.0, ram = 0.0, total = Double(ProcessInfo.processInfo.physicalMemory),
    down = 0.0, up = 0.0, battery = 0.0, charge = "", watts = "", netOK = false
}
class Sampler {
  private let powerReader = PowerReader()
  private let thermometer = Thermometer()
  var ticks = [UInt32](), previous = [String: (Double, Double, Double)](), time = 0.0
  var dirs = [Int32: String](), ports = [Int32: [String]](), vms = [Int32: String](), round = 0
  var lastExternal: Bool?
  private var previousWall = Date.distantPast
  var lastPorts = Date.distantPast
  var identities = [Int32: UInt64]()
  func sample(external: Bool = true, economical: Bool = false, track: Bool = false) -> Reading {
    var out = Reading()
    out.external = external
    out.storage = StorageUsage.read()
    if lastExternal != external || out.sampled.timeIntervalSince(previousWall) > 30 {
      previous.removeAll()
      time = 0
      lastExternal = external
    }
    previousWall = out.sampled
    let raw = run("/bin/ps", ["-axww", "-o", "pid=,ppid=,uid=,ni=,state=,%cpu=,rss=,comm="])
    for line in raw.split(separator: "\n") {
      let f = line.split(maxSplits: 7, whereSeparator: { $0.isWhitespace })
      guard f.count == 8, let pid = Int32(f[0]), pid != 0, let uid = UInt32(f[2]) else { continue }
      let r = usage(pid)
      var j = Job(
        pid: pid, parent: Int32(f[1]) ?? 0, uid: uid, nice: Int(f[3]) ?? 0, state: String(f[4]),
        cpu: Double(f[5]) ?? 0, ram: Double(r?.ri_phys_footprint ?? 0),
        path: String(f[7]).trimmingCharacters(in: .whitespaces),
        start: r?.ri_proc_start_abstime ?? 0)
      if j.ram == 0 { j.ram = (Double(f[6]) ?? 0) * 1024 }
      j.power = r.map { Double($0.ri_energy_nj) }
      out.jobs.append(j)
    }
    let changed = out.jobs.contains {
      identities[$0.pid] != $0.start
        && ($0.path.hasSuffix("limactl") || $0.path.hasSuffix("VirtualMachine"))
    }
    if out.sampled.timeIntervalSince(lastPorts) >= (economical ? 25 : 10) || changed {
      lastPorts = out.sampled
      identities = Dictionary(out.jobs.map { ($0.pid, $0.start) }, uniquingKeysWith: { a, _ in a })
      ports = [:]
      dirs = [:]
      vms = [:]
      var p: Int32 = 0
      for s in run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fn"]).split(separator: "\n")
      {
        if s.first == "p" { p = Int32(s.dropFirst()) ?? 0 }
        if s.first == "n", let port = s.split(separator: ":").last, Int(port) != nil,
          !(ports[p] ?? []).contains(String(port))
        {
          ports[p, default: []].append(String(port))
        }
      }
      let candidates = out.jobs.filter {
        $0.mine
          && (ports[$0.pid] != nil
            || [
              "node", "php", "python", "python3", "ruby", "bun", "java", "esbuild", "limactl",
              "com.apple.Virtualization.VirtualMachine",
            ].contains($0.name.lowercased()) || $0.name.contains("VirtualMachine"))
      }
      if !candidates.isEmpty {
        var cwd = false
        for s in run(
          "/usr/sbin/lsof",
          ["-nP", "-p", candidates.map { String($0.pid) }.joined(separator: ","), "-Ffn"]
        ).split(separator: "\n") {
          if s.first == "p" {
            p = Int32(s.dropFirst()) ?? 0
            cwd = false
          }
          if s.first == "f" { cwd = s == "fcwd" }
          if s.first == "n" {
            let path = String(s.dropFirst())
            if cwd { dirs[p] = path }
            let prefix = NSHomeDirectory() + "/.lima/"
            if path.hasPrefix(prefix),
              let n = path.dropFirst(prefix.count).split(separator: "/").first
            {
              vms[p] = String(n)
            }
          }
        }
      }
    }
    round += 1
    var net = [Int32: (Double, Double)]()
    for s in run(
      "/usr/bin/nettop",
      ["-P", "-n", "-L", "1", "-x", "-J", "bytes_in,bytes_out"]
        + (external ? ["-t", "external"] : [])
    ).split(separator: "\n") {
      let a = s.split(separator: ",")
      if a.count >= 3, let pid = Int32(a[0].split(separator: ".").last ?? ""), let d = Double(a[1]),
        let u = Double(a[2])
      {
        net[pid] = (d, u)
      }
    }
    let now = ProcessInfo.processInfo.systemUptime
    let dt = max(0.1, now - time)
    out.netOK = !net.isEmpty && time > 0
    var next = [String: (Double, Double, Double)]()
    for i in out.jobs.indices {
      var j = out.jobs[i]
      let pid = j.pid
      if identities[pid] == j.start {
        j.folder = dirs[pid] ?? ""
        j.ports = ports[pid] ?? []
        if let vm = vms[pid] {
          j.project = vm
          if j.name.contains("VirtualMachine") { j.vm = vm }
        } else if let range = j.folder.range(of: "/Projects/") {
          j.project = String(j.folder[range.upperBound...].split(separator: "/").first ?? "")
        } else if ["php", "nginx", "httpd", "mysqld", "postgres", "redis-server", "mariadbd"]
          .contains(j.name)
        {
          j.project = "Local service"
        }
      }
      let pair = net[pid] ?? (-1, -1)
      let energy = j.power ?? -1
      next[j.id] = (pair.0, pair.1, energy)
      j.power = nil
      if let old = previous[j.id] {
        if old.0 >= 0 && pair.0 >= old.0 && pair.1 >= old.1 {
          j.down = (pair.0 - old.0) / dt
          j.up = (pair.1 - old.1) / dt
          out.down += j.down!
          out.up += j.up!
          if track && external && (pair.0 > old.0 || pair.1 > old.1) {
            let name: String
            if let range = j.path.range(of: ".app/") {
              name = (String(j.path[..<range.lowerBound]) as NSString).lastPathComponent
            } else { name = j.name }
            out.transfers[String(name.prefix(128)), default: Transfer()].add(
              Transfer(received: pair.0 - old.0, sent: pair.1 - old.1))
          }
        }
        if old.2 >= 0 && energy >= old.2 { j.power = (energy - old.2) / dt / 1e9 }
      }
      out.jobs[i] = j
    }
    time = now
    previous = next
    var pressure: Int32 = 0
    var size = MemoryLayout<Int32>.size
    if sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &size, nil, 0) == 0 {
      out.pressure = [1: "Normal", 2: "Elevated", 4: "Critical"][pressure] ?? "Unavailable"
    }
    var swap = xsw_usage()
    size = MemoryLayout.size(ofValue: swap)
    if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { out.swap = Double(swap.xsu_used) }
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    var info = host_cpu_load_info()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
    _ = withUnsafeMutablePointer(to: &info) {
      host_statistics(
        host, HOST_CPU_LOAD_INFO,
        UnsafeMutableRawPointer($0).assumingMemoryBound(to: integer_t.self), &count)
    }
    let t = info.cpu_ticks
    let cur = [t.0, t.1, t.2, t.3]
    let delta = zip(cur, ticks).map { Double($0 &- $1) }
    if delta.count == 4 { out.cpu = 100 * (1 - delta[2] / max(1, delta.reduce(0, +))) }
    ticks = cur
    var mem = vm_statistics64()
    var n = mach_msg_type_number_t(MemoryLayout.size(ofValue: mem) / 4)
    _ = withUnsafeMutablePointer(to: &mem) {
      host_statistics64(
        host, HOST_VM_INFO64, UnsafeMutableRawPointer($0).assumingMemoryBound(to: integer_t.self),
        &n)
    }
    out.ram =
      (Double(mem.internal_page_count) + Double(mem.wire_count) + Double(mem.compressor_page_count)
        - Double(mem.purgeable_count)) * Double(vm_kernel_page_size)
    let thermal = ProcessInfo.processInfo.thermalState
    out.heat = thermometer.sample(thermal)
    out.hot = thermal == .serious || thermal == .critical
    powerReader.read(&out)
    return out
  }
}

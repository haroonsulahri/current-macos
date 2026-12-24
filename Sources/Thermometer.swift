import Foundation
import IOKit

// Read-only AppleSMC client. No fan control, writes or elevated privileges.
final class Thermometer {
  private var port: io_connect_t = 0
  private var formats = [String: (UInt32, UInt32)]()
  private var retry = Date.distantPast
  deinit { if port != 0 { IOServiceClose(port) } }
  private func connect() -> Bool {
    if port != 0 { return true }
    guard Date() >= retry else { return false }
    retry = Date().addingTimeInterval(60)
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
    guard service != 0 else { return false }
    defer { IOObjectRelease(service) }
    return IOServiceOpen(service, mach_task_self_, 0, &port) == KERN_SUCCESS
  }
  static func code(_ key: String) -> UInt32 {
    key.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
  }
  private func request(_ key: String, size: UInt32? = nil) -> Data? {
    guard key.utf8.count == 4, connect() else { return nil }
    var input = Data(count: 80)
    var output = Data(count: 80)
    var length = 80
    input.withUnsafeMutableBytes { (ptr: UnsafeMutableRawBufferPointer) in
      ptr.storeBytes(of: Self.code(key), as: UInt32.self)
      ptr.storeBytes(of: size ?? 0, toByteOffset: 28, as: UInt32.self)
      ptr[42] = size == nil ? 9 : 5
    }
    let result = input.withUnsafeBytes { src in
      output.withUnsafeMutableBytes { dst in
        IOConnectCallStructMethod(port, 2, src.baseAddress, 80, dst.baseAddress, &length)
      }
    }
    if result != KERN_SUCCESS {
      IOServiceClose(port)
      port = 0
      formats.removeAll()
      return nil
    }
    guard length >= 52, output[40] == 0 else { return nil }
    return output
  }
  func read(_ key: String) -> Double? {
    if formats[key] == nil {
      guard let info = request(key) else { return nil }
      formats[key] = info.withUnsafeBytes {
        (
          $0.loadUnaligned(fromByteOffset: 28, as: UInt32.self),
          $0.loadUnaligned(fromByteOffset: 32, as: UInt32.self)
        )
      }
    }
    guard let (count, type) = formats[key], count == 4, type == Self.code("flt "),
      let data = request(key, size: count)
    else { return nil }
    let value = data.withUnsafeBytes {
      Double($0.loadUnaligned(fromByteOffset: 48, as: Float.self))
    }
    return value.isFinite ? value : nil
  }
}

struct HeatReading {
  var state = "Unavailable"
  var cpu = [Double](), gpu = [Double](), battery = [Double](), storage = [Double]()
  var fans = [Int?]()
  static func valid(_ v: Double) -> Bool { v.isFinite && v > 0 && v < 130 }
  func values(_ metric: Measure) -> [Double] {
    switch metric {
    case .cpuHeat: return cpu
    case .gpuHeat: return gpu
    case .cellHeat: return battery
    case .driveHeat: return storage
    default: return []
    }
  }
  var fanText: String {
    let reports = fans.enumerated().compactMap { index, rpm in
      rpm.map { "Fan \(index+1)   \($0) RPM" }
    }
    return reports.isEmpty ? "Fan speed unavailable" : reports.joined(separator: "     ·     ")
  }
}

extension Thermometer {
  // Key layout verified on an M5 Pro. Don't label unknown models' sensors as CPU/GPU.
  private static let m5Pro: Bool = {
    var name = [CChar](repeating: 0, count: 128)
    var size = 128
    guard sysctlbyname("machdep.cpu.brand_string", &name, &size, nil, 0) == 0 else { return false }
    return String(cString: name) == "Apple M5 Pro"
  }()
  private static let processorKeys = "048CGKORUXadgjmpuy".map { "Tp0" + String($0) }
  private static let graphicsKeys = [
    "Tg08", "Tg0C", "Tg0O", "Tg0R", "Tg0U", "Tg0X", "Tg0a", "Tg0d", "Tg0g", "Tg0j",
    "Tg12", "Tg16", "Tg1I", "Tg1M", "Tg1Q", "Tg1U", "Tg1Y", "Tg1c", "Tg1k", "Tg1o", "Tg1x",
    "Tg29", "Tg2D", "Tg2P", "Tg2T", "Tg2X", "Tg2b", "Tg2f", "Tg2j", "Tg2n", "Tg2r",
    "Tg3B", "Tg3F", "Tg3R", "Tg3V", "Tg3Z", "Tg3d", "Tg3h", "Tg3l", "Tg3t", "Tg3x", "Tg43",
  ]
  func sample(_ thermal: ProcessInfo.ThermalState) -> HeatReading {
    var result = HeatReading()
    switch thermal {
    case .nominal: result.state = "Normal"
    case .fair: result.state = "Fair"
    case .serious: result.state = "Serious"
    case .critical: result.state = "Critical"
    @unknown default: break
    }
    func temperatures(_ keys: [String]) -> [Double] {
      keys.compactMap(read).filter(HeatReading.valid)
    }
    if Self.m5Pro {
      result.cpu = temperatures(Self.processorKeys)
      result.gpu = temperatures(Self.graphicsKeys)
    }
    result.battery = temperatures(["TB1T", "TB2T"])
    result.storage = temperatures(["TH0x"])
    result.fans = ["F0Ac", "F1Ac"].map { key in
      guard let rpm = read(key), (0...20000).contains(rpm) else { return nil }
      return Int(rpm.rounded())
    }
    return result
  }
}

import Foundation

@main struct Endurance {
  static func main() throws {
    let store = Insights()
    var reading = Reading()
    let base = Date().addingTimeInterval(-48 * 3600)
    reading.jobs = (1...1000).map { i in
      Job(
        pid: Int32(i), parent: 1, uid: 501, nice: 0, state: "S", cpu: 1, ram: 1_048_576,
        path: "Synthetic-\(i)", start: 1, down: 100, up: 30, power: 0.004)
    }
    reading.charge = "Discharging"
    reading.battery = 85
    reading.netOK = true
    store.trackTraffic = true
    reading.transfers = ["Synthetic": Transfer(received: 100, sent: 30)]
    reading.heat = HeatReading(state: "Normal", cpu: [44], gpu: [39], battery: [25], storage: [27])
    var footprints = [Int]()
    for tick in 0..<34560 {
      reading.sampled = base.addingTimeInterval(Double(tick) * 5)
      reading.cpu = tick % 720 < 20 ? 92 : 10
      store.record(reading)
      if tick % 4320 == 4319 {
        footprints.append(Int(usage(getpid())!.ri_phys_footprint / 1_048_576))
        precondition(
          store.timeline.points.count <= 1440 && store.tasks.frames.count <= 61
            && store.peaks.count <= 1440)
      }
    }
    let total = store.traffic.days.values.reduce(0.0) { $0 + ($1["Synthetic"]?.total ?? 0) }
    precondition(total == 34560 * 130 && store.traffic.days.count <= 4)
    let saved = try JSONEncoder().encode(store.timeline)
    let loaded = try JSONDecoder().decode(Timeline.self, from: saved)
    precondition(loaded.points.count == 1440 && loaded.events.count == 24)
    print(
      "PASS  48 simulated hours / 34,560 samples / 1,000 tasks /", loaded.events.count,
      "alerts retained. Footprint in MiB every six simulated hours:", footprints)
  }
}

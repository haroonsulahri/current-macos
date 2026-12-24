import Darwin
import Foundation

@main struct Benchmark {
  static func main() {
    let count = Int(CommandLine.arguments.dropFirst().first ?? "") ?? 24
    let sampler = Sampler()
    let store = Insights()
    var jobs = 0
    let period = Double(CommandLine.arguments.dropFirst(2).first ?? "") ?? 0
    let start = Date()
    var work = 0.0
    var samples = [UInt64]()
    for i in 0..<count {
      if period > 0 { Thread.sleep(until: start.addingTimeInterval(Double(i) * period)) }
      let before = Date()
      autoreleasepool {
        let r = sampler.sample()
        jobs = r.jobs.count
        store.record(r)
      }
      work -= before.timeIntervalSinceNow
      if (i + 1) % 10 == 0 || i + 1 == count {
        if let n = usage(getpid())?.ri_phys_footprint { samples.append(n) }
      }
    }
    print(
      "samples", count, "jobs", jobs, "ms/sample",
      Int(work * 1000 / Double(count)), "footprint MiB",
      samples.map { Double($0) / 1_048_576 })
    print(
      "task frames", store.tasks.frames.count, "bytes per sample",
      MemoryLayout<TaskSeries.Sample>.stride)
  }
}

import Charts
import SwiftUI

// Totals have no PID. Only individual rows can open the process inspector.
struct AppGroup: Identifiable {
  let id: String, name: String, members: [Job], values: [Double?]
  var kind: String {
    id.hasPrefix("app:")
      ? "Application" : id.hasPrefix("vm:") ? "Lima environment" : "Local project"
  }
  static func key(_ job: Job) -> String? {
    if let boundary = job.path.range(of: ".app/") {
      return "app:" + String(job.path[..<boundary.lowerBound])
    }
    if !job.vm.isEmpty || (job.name == "limactl" && !job.project.isEmpty) {
      return "vm:" + (job.vm.isEmpty ? job.project : job.vm)
    }
    if !job.project.isEmpty && job.project != "Local service" {
      return "project:" + job.project
    }
    return nil
  }
  static func make(_ jobs: [Job], query: String, sort: Int, ascending: Bool) -> [Self] {
    var buckets = [String: [Job]]()
    for job in jobs {
      if let id = key(job) { buckets[id, default: []].append(job) }
    }
    let groups: [Self] = buckets.compactMap { id, items in
      let name = (id.split(separator: ":", maxSplits: 1).last.map(String.init) ?? id) as NSString
      if !query.isEmpty && !name.lastPathComponent.localizedCaseInsensitiveContains(query)
        && !items.contains(where: {
          "\($0.title) \($0.pid) \($0.detail) \($0.path) \($0.folder)"
            .localizedCaseInsensitiveContains(query)
        })
      {
        return nil
      }
      let totals: [Double?] = fields.indices.map { column in
        let known = items.map { score($0, column) }.filter { $0 >= 0 }
        return known.isEmpty ? nil : known.reduce(0, +)
      }
      let members = items.sorted { a, b in
        let x = score(a, sort)
        let y = score(b, sort)
        if x == y { return a.pid < b.pid }
        if x < 0 || y < 0 { return x > y }
        return ascending ? x < y : x > y
      }
      return Self(id: id, name: name.lastPathComponent, members: members, values: totals)
    }
    return groups.sorted { a, b in
      let x = a.values[sort] ?? -1
      let y = b.values[sort] ?? -1
      if x == y { return a.id < b.id }
      if x < 0 || y < 0 { return x > y }
      return ascending ? x < y : x > y
    }
  }
}

func displayValue(_ value: Double, _ index: Int) -> String {
  switch index {
  case 0: return fmt(value) + "%"
  case 1: return ram(value)
  case 2, 3: return rate(value)
  default: return power(value)
  }
}
struct GroupRow: View {
  let group: AppGroup, sort: Int, expanded: Bool
  var body: some View {
    HStack(spacing: 7) {
      Badge(j: group.members[0])
      VStack(alignment: .leading, spacing: 2) {
        Text(group.name).fontWeight(.semibold).truncationMode(.middle)
        Text(group.kind).font(.caption).foregroundStyle(.secondary)
      }.frame(maxWidth: .infinity, alignment: .leading)
      Text("\(group.members.count)").foregroundStyle(.secondary).frame(
        width: 54, alignment: .trailing)
      ForEach(fields.indices, id: \.self) { i in
        Text(group.values[i].map { displayValue($0, i) } ?? "—").foregroundStyle(
          sort == i ? blue : Color.primary
        ).frame(width: 88, alignment: .trailing)
      }
      Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.caption).foregroundStyle(
        blue
      ).frame(width: 14)
    }.monospacedDigit().lineLimit(1).padding(.horizontal, 12).frame(height: 52)
      .background(expanded ? blue.opacity(0.09) : Color.clear).contentShape(Rectangle())
  }
}

// Short, in-memory samples. Store only numeric counters and a process identity.
struct TaskSeries {
  struct Sample {
    let start: UInt64, pathHash: Int, cpu: Float, memory: Float, down: Float, up: Float,
      watts: Float
    func value(_ index: Int) -> Double {
      switch index {
      case 0: return Double(cpu)
      case 1: return Double(memory)
      case 2: return Double(down)
      case 3: return Double(up)
      default: return Double(watts)
      }
    }
  }
  struct Frame {
    let time: Date, external: Bool, values: [Int32: Sample]
  }
  var frames = [Frame]()
  mutating func append(_ r: Reading) {
    var values = [Int32: Sample]()
    values.reserveCapacity(r.jobs.count)
    for j in r.jobs {
      values[j.pid] = Sample(
        start: j.start, pathHash: j.path.hashValue, cpu: Float(j.cpu), memory: Float(j.ram),
        down: Float(j.down ?? -1),
        up: Float(j.up ?? -1), watts: Float(j.power ?? -1))
    }
    frames.removeAll { r.sampled.timeIntervalSince($0.time) > 300 || $0.time >= r.sampled }
    if frames.count >= 151 { frames.removeFirst() }
    frames.append(Frame(time: r.sampled, external: r.external, values: values))
  }
  func points(for job: Job, metric: Int) -> [PlotPoint] {
    var result = [PlotPoint]()
    var segment = 0
    for (i, frame) in frames.enumerated() {
      guard let sample = frame.values[job.pid], sample.start == job.start,
        sample.pathHash == job.path.hashValue, sample.value(metric) >= 0
      else {
        segment += 1
        continue
      }
      if i > 0
        && (frame.time.timeIntervalSince(frames[i - 1].time) > 25
          || ((metric == 2 || metric == 3) && frame.external != frames[i - 1].external))
      {
        segment += 1
      }
      result.append(PlotPoint(id: i, date: frame.time, value: sample.value(metric), group: segment))
    }
    return result
  }
}

struct TaskHistory: View {
  let series: TaskSeries, job: Job
  @Stored private var metric = 0
  @Stored private var selected: Date?
  var body: some View {
    let points = series.points(for: job, metric: metric)
    let values = points.map(\.value)
    let active =
      selected.flatMap { date in
        points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
      } ?? points.last
    VStack(alignment: .leading, spacing: 16) {
      Picker("Metric", selection: $metric) {
        ForEach(fields.indices, id: \.self) { i in Text(fields[i]).tag(i) }
      }.labelsHidden().pickerStyle(.segmented)
      if let active, let first = points.first, let last = points.last {
        HStack {
          number(active.date.formatted(date: .omitted, time: .standard), active.value)
          number("Average", values.reduce(0, +) / Double(values.count))
          number("Peak", values.max() ?? 0)
        }
        Chart {
          ForEach(points) { p in
            LineMark(
              x: .value("Time", p.date), y: .value("Usage", p.value),
              series: .value("Segment", p.group)
            ).foregroundStyle(blue).lineStyle(.init(lineWidth: 2))
          }
          RuleMark(x: .value("Sample", active.date)).foregroundStyle(.secondary.opacity(0.3))
          PointMark(x: .value("Sample", active.date), y: .value("Usage", active.value))
            .foregroundStyle(blue)
        }.chartXScale(domain: min(first.date, last.date.addingTimeInterval(-15))...last.date)
          .chartXSelection(value: $selected)
          .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
              AxisGridLine()
              AxisValueLabel {
                if let n = v.as(Double.self) { Text(displayValue(max(0, n), metric)) }
              }
            }
          }.frame(height: 165)
        Text("\(points.count) readings · PID \(String(job.pid)) · Select a point to inspect it.")
          .font(.caption).foregroundStyle(.secondary)
      } else {
        ContentUnavailableView(
          "No readings yet", systemImage: "chart.xyaxis.line",
          description: Text("macOS may not report this measurement for this process.")
        ).frame(height: 228)
      }
      Text(
        "Up to five minutes of samples for this process, kept in memory. A restart begins a new chart."
      ).foregroundStyle(.secondary)
    }.onChange(of: metric) { selected = nil }
  }
  func number(_ title: String, _ value: Double) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).foregroundStyle(.secondary).font(.caption)
      Text(displayValue(value, metric)).font(.system(size: 18, weight: .semibold, design: .rounded))
        .monospacedDigit()
    }.frame(maxWidth: .infinity, alignment: .leading).padding(10).background(
      .quaternary, in: .rect(cornerRadius: 12))
  }
}

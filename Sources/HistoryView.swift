import Charts
import SwiftUI

struct PlotPoint: Identifiable {
  let id: Int, date: Date, value: Double, group: Int
}
struct HistoryPanel: View {
  @ObservedObject var store: Insights
  var heat: HeatReading? = nil
  @Stored var metric = Measure.cpu
  @Stored private var range = 60
  @Stored private var selection: Date?
  @Stored private var confirm = false
  var body: some View {
    let end = store.timeline.points.last?.id ?? Int(Date().timeIntervalSince1970 / 60)
    let start = end - range + 1
    let samples = store.timeline.points.filter { $0.id >= start }
    let numbers = samples.compactMap { $0.measures[metric] }
    let points = plot(samples)
    let chosen =
      selection.flatMap { date in
        points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
      } ?? points.last
    let peak = store.peaks.filter { $0.key >= start }.values.max { $0.watts < $1.watts }
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(heat == nil ? "History" : "Heat").font(
          .system(size: 25, weight: .bold, design: .rounded))
        Spacer()
        Picker("Interval", selection: $range) {
          Text("15 min").tag(15)
          Text("1 hour").tag(60)
          Text("6 hours").tag(360)
          Text("24 hours").tag(1440)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 300)
        Button {
          confirm = true
        } label: {
          Image(systemName: "trash")
        }.buttonStyle(.glass).help("Clear saved history and alerts")
      }
      if let heat {
        HeatCards(heat: heat, metric: $metric)
      } else {
        Picker("Metric", selection: $metric) {
          ForEach(Measure.allCases.filter { !Measure.temperatures.contains($0) }, id: \.self) {
            item in Text(item.rawValue).tag(item)
          }
        }.pickerStyle(.segmented).labelsHidden()
      }
      if let chosen {
        HStack(spacing: 18) {
          stat(
            (heat == nil ? "" : "Minute · ")
              + chosen.date.formatted(date: .omitted, time: .shortened), metric.format(chosen.value)
          )
          stat(
            heat == nil ? "Average" : metric.rawValue + " · Average",
            metric.format(
              numbers.reduce(0) { $0 + $1.sum }
                / Double(max(1, numbers.reduce(0) { $0 + $1.count }))))
          stat("Peak sample", metric.format(numbers.map(\.peak).max() ?? 0))
        }
        Chart {
          ForEach(points) { point in
            LineMark(
              x: .value("Time", point.date), y: .value(metric.rawValue, point.value),
              series: .value("Segment", point.group)
            ).foregroundStyle(blue).lineStyle(StrokeStyle(lineWidth: 2.3))
          }
          RuleMark(x: .value("Time", chosen.date)).foregroundStyle(.secondary.opacity(0.45))
            .lineStyle(StrokeStyle(dash: [4, 4]))
          PointMark(x: .value("Time", chosen.date), y: .value(metric.rawValue, chosen.value))
            .foregroundStyle(blue).symbolSize(58)
        }.chartXScale(
          domain: Date(
            timeIntervalSince1970: Double(start) * 60)...Date(
              timeIntervalSince1970: Double(end + 1) * 60)
        )
        .chartXSelection(value: $selection)
        .chartYAxis {
          AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
            AxisGridLine()
            AxisValueLabel { if let n = v.as(Double.self) { Text(metric.format(n)) } }
          }
        }.padding(16).frame(maxHeight: .infinity).background(
          .background.opacity(0.72), in: .rect(cornerRadius: 18))
      } else {
        ContentUnavailableView(
          "No readings yet", systemImage: "chart.xyaxis.line",
          description: Text(
            heat != nil
              ? "This temperature sensor is unavailable. macOS thermal pressure remains visible above."
              : metric == .drain
                ? "Battery draw appears while unplugged and discharging."
                : "Leave Current running to collect readings.")
        ).frame(maxHeight: .infinity)
      }
      Text(metric.explanation).foregroundStyle(.secondary)
      if let peak, heat == nil {
        HStack {
          Image(systemName: "bolt.fill").foregroundStyle(.orange)
          Text("Highest task power this session")
          Spacer()
          Text(peak.name).lineLimit(1).truncationMode(.middle).bold()
          Text(power(peak.watts))
          Text(peak.date, style: .time).foregroundStyle(.secondary)
        }
        .padding(12).background(.quaternary, in: .rect(cornerRadius: 12))
      }
      Text(
        "One-minute averages · Select a time on the graph to inspect it. Charts cover 24 hours. Battery session and cycle summaries are kept separately."
      ).font(.caption).foregroundStyle(.secondary)
      if !store.issue.isEmpty { Text(store.issue).foregroundStyle(.orange) }
    }.padding(24).onChange(of: metric) { selection = nil }.onChange(of: range) { selection = nil }
      .alert("Clear history and alerts?", isPresented: $confirm) {
        Button("Clear", role: .destructive) { store.clear() }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("This removes saved measurements, internet totals, battery summaries and the in-app alert log. Monitoring will continue.")
      }
  }
  func plot(_ samples: [Minute]) -> [PlotPoint] {
    var group = 0
    var last = -1
    var result = [PlotPoint]()
    for sample in samples {
      guard let n = sample.measures[metric] else { continue }
      if last + 1 != sample.id { group += 1 }
      result.append(PlotPoint(id: sample.id, date: sample.date, value: n.mean, group: group))
      last = sample.id
    }
    return result
  }
  func stat(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(label).foregroundStyle(.secondary)
      Text(value).font(.system(size: 23, weight: .semibold, design: .rounded)).monospacedDigit()
    }
    .frame(maxWidth: .infinity, alignment: .leading).padding(15).glassEffect(
      .regular, in: .rect(cornerRadius: 16))
  }
}

struct AlertsPanel: View {
  @ObservedObject var store: Insights
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        Text("Alerts").font(.system(size: 25, weight: .bold, design: .rounded))
        HStack {
          Label("macOS notifications", systemImage: "bell.badge")
          Spacer()
          if store.limits.banners {
            Button("Send test") {
              store.notify(title: "Current", body: "Your monitoring notifications are working.")
            }
          }
          Toggle(
            "macOS notifications",
            isOn: Binding(get: { store.limits.banners }, set: { store.enable($0) })
          ).labelsHidden().toggleStyle(.switch)
        }.padding(16).glassEffect(.regular, in: .rect(cornerRadius: 16))
        if !store.issue.isEmpty { Text(store.issue).foregroundStyle(.orange) }
        Text(
          "In-app alerts work while Current runs. Enable notifications above for banners when the dashboard is closed."
        ).foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Text("Sustained activity").font(.headline)
            Spacer()
            Picker("Alert after", selection: $store.limits.duration) {
              ForEach([30, 60, 120, 300], id: \.self) { n in
                Text(n < 60 ? "30 seconds" : "\(n/60) min").tag(n)
              }
            }.fixedSize()
          }
          rule(.cpu, "Across the whole Mac") {
            Stepper("\(store.limits.cpu)%", value: $store.limits.cpu, in: 50...100, step: 5)
          }
          rule(.pressure, "Elevated or critical memory pressure") { EmptyView() }
          rule(.drain, "Battery output while discharging") {
            Stepper("\(store.limits.watts) W", value: $store.limits.watts, in: 5...100, step: 5)
          }
          Divider()
          Text("Immediate alerts").font(.headline)
          rule(.low, "While running on battery") {
            Stepper("\(store.limits.battery)%", value: $store.limits.battery, in: 5...50, step: 5)
          }
          rule(.heat, "Serious or critical heat reported by macOS") { EmptyView() }
        }.padding(16).background(.background.opacity(0.7), in: .rect(cornerRadius: 16))
        Text(
          "One alert per episode, with a 15-minute cooldown per category. Current never closes a task automatically."
        ).font(.caption).foregroundStyle(.secondary)
        Text("Last 24 hours").font(.headline)
        if store.timeline.events.isEmpty { Text("No alerts recorded.").foregroundStyle(.secondary) }
        ForEach(store.timeline.events.reversed()) { event in
          HStack {
            VStack(alignment: .leading) {
              Text(event.kind.rawValue).bold()
              Text(event.text).foregroundStyle(.secondary)
            }
            Spacer()
            Text(event.date, format: .dateTime.weekday().hour().minute())
          }.padding(12).background(.quaternary, in: .rect(cornerRadius: 12))
        }
      }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
    }
  }
  func rule<Content: View>(_ trigger: Trigger, _ detail: String, @ViewBuilder extra: () -> Content)
    -> some View
  {
    HStack {
      Toggle(
        trigger.rawValue,
        isOn: Binding(
          get: { store.limits.enabled.contains(trigger) },
          set: { on in
            if on {
              store.limits.enabled.insert(trigger)
            } else {
              store.limits.enabled.remove(trigger)
            }
          })
      ).frame(width: 166, alignment: .leading)
      Text(detail).foregroundStyle(.secondary)
      Spacer()
      extra().fixedSize().disabled(!store.limits.enabled.contains(trigger))
    }
  }
}

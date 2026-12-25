import SwiftUI

struct Transfer: Codable, Equatable {
  var received = 0.0, sent = 0.0
  var total: Double { received + sent }
  mutating func add(_ value: Transfer) {
    received += value.received
    sent += value.sent
  }
  static func label(_ bytes: Double) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(min(9e18, max(0, bytes))), countStyle: .decimal)
  }
}

// Store only daily totals. A sample spanning midnight belongs to its ending day.
struct TrafficBook: Codable {
  var days = [Int: [String: Transfer]]()
  static func day(_ date: Date) -> Int {
    let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
    return (parts.year ?? 0) * 10000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
  }
  mutating func trim(_ date: Date) {
    let first = Self.day(Calendar.current.date(byAdding: .day, value: -30, to: date) ?? date)
    let last = Self.day(date)
    days = days.filter { $0.key >= first && $0.key <= last }
  }
  mutating func record(_ r: Reading) {
    guard r.external && r.netOK && !r.transfers.isEmpty else { return }
    let today = Self.day(r.sampled)
    if days[today] == nil {
      trim(r.sampled)
      days[today] = [:]
    }
    for (name, bytes) in r.transfers where bytes.total > 0 && bytes.total.isFinite {
      let key = days[today]![name] != nil || days[today]!.count < 256 ? name : "Other processes"
      days[today, default: [:]][key, default: Transfer()].add(bytes)
    }
  }
  func totals(_ period: Calendar.Component, at date: Date) -> [String: Transfer] {
    let start = Self.day(Calendar.current.dateInterval(of: period, for: date)?.start ?? date)
    let end = Self.day(date)
    var rows = [String: Transfer]()
    for (day, bucket) in days where day >= start && day <= end {
      for (name, amount) in bucket { rows[name, default: Transfer()].add(amount) }
    }
    return rows
  }
}

struct TrafficPanel: View {
  @ObservedObject var model: Model
  @ObservedObject var store: Insights
  @State private var period = Calendar.Component.day
  @State private var clearing = false
  var body: some View {
    let rows = store.traffic.totals(period, at: model.data.sampled)
    let sum = rows.values.reduce(into: Transfer()) { $0.add($1) }
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("Internet usage").font(.title.bold())
        Spacer()
        Toggle("Track usage", isOn: $store.trackTraffic).toggleStyle(.switch)
        Button {
          clearing = true
        } label: {
          Label("Clear totals", systemImage: "trash")
        }
        .disabled(store.traffic.days.isEmpty && store.trafficIssue.isEmpty)
      }
      Text(
        "Optional tracking saves daily app or process names and byte totals on this Mac for 31 days. No destinations or browsing history. Turning it off pauses recording."
      )
      .foregroundStyle(.secondary)
      Picker("Period", selection: $period) {
        Text("Today").tag(Calendar.Component.day)
        Text("This week").tag(Calendar.Component.weekOfYear)
        Text("This month").tag(Calendar.Component.month)
      }.pickerStyle(.segmented).labelsHidden()
      HStack(spacing: 12) {
        tile("Downloaded", sum.received, "arrow.down.circle", blue)
        tile("Uploaded", sum.sent, "arrow.up.circle", .purple)
        tile("Total", sum.total, "arrow.up.arrow.down", .teal)
      }
      if !store.trackTraffic {
        Label("Tracking is off. Enable it to start collecting totals.", systemImage: "pause.circle")
      } else if model.includeLoopback {
        Button("Tracking paused · Switch to external traffic") { model.includeLoopback = false }
      } else if !model.data.netOK {
        Text("Waiting for network counters…")
      }
      if !store.trafficIssue.isEmpty { Text(store.trafficIssue).foregroundStyle(.orange) }
      if rows.isEmpty {
        ContentUnavailableView("No transfers recorded", systemImage: "network")
      } else {
        HStack {
          Text("App or process")
          Spacer()
          ForEach(["Download", "Upload", "Total"], id: \.self) {
            Text($0).frame(width: 105, alignment: .trailing)
          }
        }.font(.caption.bold()).foregroundStyle(.secondary).padding(.horizontal, 12)
        ScrollView {
          LazyVStack(spacing: 8) {
            ForEach(
              rows.keys.sorted {
                let a = rows[$0]!.total
                let b = rows[$1]!.total
                return a == b ? $0 < $1 : a > b
              }, id: \.self
            ) { name in
              if let row = rows[name] {
                HStack {
                  VStack(alignment: .leading) {
                    Text(name).lineLimit(1).help(name)
                    ProgressView(value: row.total / max(sum.total, 1)).tint(.teal)
                  }
                  cell(row.received)
                  cell(row.sent)
                  cell(row.total)
                }.padding(12).background(.background.opacity(0.7), in: .rect(cornerRadius: 12))
              }
            }
          }
        }
      }
      Text(
        "Estimates while Current is running. External traffic can include LAN and VPN traffic. Short connections, sleep and missing samples can affect totals. Apps with the same name are combined."
      )
      .font(.caption).foregroundStyle(.secondary)
    }.padding(24).alert("Clear all saved internet totals?", isPresented: $clearing) {
      Button("Clear", role: .destructive) { store.clearTraffic() }
      Button("Cancel", role: .cancel) {}
    }
  }
  func cell(_ bytes: Double) -> some View {
    Text(Transfer.label(bytes)).monospacedDigit().frame(width: 105, alignment: .trailing)
  }
  func tile(_ label: String, _ bytes: Double, _ symbol: String, _ tint: Color) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Label(label, systemImage: symbol).foregroundStyle(tint)
      Text(Transfer.label(bytes)).font(.title2.bold()).monospacedDigit()
    }.frame(maxWidth: .infinity, alignment: .leading).padding(16).background(
      tint.opacity(0.09), in: .rect(cornerRadius: 16))
  }
}

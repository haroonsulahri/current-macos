import SwiftUI

struct HeatCards: View {
  let heat: HeatReading
  @Binding var metric: Measure
  var body: some View {
    VStack(spacing: 14) {
      HStack {
        Label("Thermal pressure", systemImage: "thermometer.medium").foregroundStyle(.secondary)
        Text(heat.state).fontWeight(.semibold).foregroundStyle(
          heat.state == "Normal" ? Color.green : Color.orange)
        Spacer()
        Label(heat.fanText, systemImage: "fanblades").monospacedDigit()
      }.padding(.horizontal, 4)
      HStack(spacing: 12) {
        card(.cpuHeat, "CPU", "cpu", .orange)
        card(.gpuHeat, "GPU", "display", .purple)
        card(.cellHeat, "Battery", "battery.75percent", .green)
        card(.driveHeat, "Storage", "internaldrive", blue)
      }
    }
  }
  func card(_ key: Measure, _ name: String, _ icon: String, _ tint: Color) -> some View {
    let values = heat.values(key)
    let active = metric == key
    return Button {
      metric = key
    } label: {
      VStack(alignment: .leading, spacing: 6) {
        Label(name, systemImage: icon).font(.headline).foregroundStyle(tint)
        Text(values.max().map { key.format($0) } ?? "—").font(
          .system(size: 25, weight: .semibold, design: .rounded)
        ).monospacedDigit()
        Text(
          values.isEmpty
            ? "No sensor data" : values.count == 1 ? "1 sensor" : "Max of \(values.count) sensors"
        ).font(.caption).foregroundStyle(.secondary)
      }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(active ? 0.14 : 0.04), in: .rect(cornerRadius: 16))
        .overlay(
          RoundedRectangle(cornerRadius: 16).stroke(active ? tint : Color.clear, lineWidth: 1.5)
        )
        .glassEffect(.regular, in: .rect(cornerRadius: 16)).contentShape(Rectangle())
    }.buttonStyle(.plain).help("View " + name + " temperature history")
  }
}

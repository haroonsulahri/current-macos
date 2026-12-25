import ServiceManagement
import SwiftUI

// sfltool is a diagnostic snapshot, not an API for changing permissions.
// Ignore unknown records and other users. Never show command arguments.
struct StartupEntry: Identifiable {
  let id: String, name: String, kind: String, status: String
  static func parse(_ text: String, uid: UInt32 = getuid()) -> [Self] {
    var entries = [String: Self]()
    var owner = ""
    var fields = [String: String]()
    func finish() {
      guard owner == String(uid) || owner == "0",
        let type = fields["Type"]?.components(separatedBy: " (").first?.lowercased(),
        ["login item", "agent", "daemon", "legacy agent", "legacy daemon", "background tasks"]
          .contains(type),
        let name = fields["Name"], !name.isEmpty, let key = fields["Identifier"] ?? fields["UUID"]
      else { return }
      let flags = fields["Disposition"] ?? ""
      let status =
        flags.contains("disallowed")
        ? "Blocked"
        : flags.contains("disabled")
          ? "Disabled"
          : flags.contains("enabled") && flags.contains("allowed") ? "Enabled" : "Unknown"
      let id = owner + ":" + key
      entries[id] = Self(
        id: id, name: name, kind: type.capitalized + (owner == "0" ? " · System" : ""),
        status: status)
    }
    for raw in text.split(separator: "\n") {
      let line = raw.trimmingCharacters(in: .whitespaces)
      if line.hasPrefix("Records for UID ") {
        finish()
        fields = [:]
        owner = String(line.dropFirst("Records for UID ".count).prefix(while: { $0 != " " }))
      } else if let sep = line.firstIndex(of: ":") {
        let key = String(line[..<sep])
        if key == "UUID" {
          finish()
          fields = [:]
        }
        if ["UUID", "Name", "Type", "Identifier", "Disposition"].contains(key) {
          fields[key] = line[line.index(after: sep)...].trimmingCharacters(in: .whitespaces)
        }
      }
    }
    finish()
    return entries.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
}

struct StartupPanel: View {
  @State private var rows = [StartupEntry]()
  @State private var loading = false
  @State private var requested = false
  @State private var search = ""
  @State private var login = SMAppService.mainApp.status
  @State private var issue = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("Startup manager").font(.title.bold())
        Spacer()
        Button("Manage Login Items…") { SMAppService.openSystemSettingsLoginItems() }.buttonStyle(
          .borderedProminent)
      }
      Text(
        "Review login apps and background services registered with macOS. Use System Settings to make changes to other apps. Registration does not mean a service is running."
      ).foregroundStyle(.secondary)
      Toggle(
        "Open Current at login",
        isOn: Binding(
          get: { login == .enabled || login == .requiresApproval },
          set: { on in
            do {
              if on {
                try SMAppService.mainApp.register()
              } else {
                try SMAppService.mainApp.unregister()
              }
              issue = ""
            } catch { issue = error.localizedDescription }
            login = SMAppService.mainApp.status
          })
      ).toggleStyle(.switch)
      if login == .requiresApproval {
        Text("Approve Current in Login Items.").foregroundStyle(.orange)
      }
      if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
      Divider()
      HStack {
        TextField("Filter by name or type", text: $search).textFieldStyle(.roundedBorder)
        if loading { ProgressView().controlSize(.small) }
        Button(requested ? "Refresh" : "Read startup items") {
          requested = true
          loading = true
          DispatchQueue.global(qos: .utility).async {
            let snapshot = StartupEntry.parse(run("/usr/bin/sfltool", ["dumpbtm"], timeout: 25))
            DispatchQueue.main.async {
              rows = snapshot
              loading = false
            }
          }
        }.disabled(loading)
      }
      if rows.isEmpty {
        ContentUnavailableView(
          loading
            ? "Reading registrations…"
            : requested ? "No readable registrations" : "Review what starts with your Mac",
          systemImage: "power",
          description: Text(
            "Read a local snapshot on demand, or open Login Items for the authoritative list."))
      } else {
        List(
          rows.filter {
            search.isEmpty || ($0.name + " " + $0.kind).localizedCaseInsensitiveContains(search)
          }
        ) { row in
          HStack {
            Image(systemName: row.kind.contains("Login") ? "macwindow" : "gearshape")
              .foregroundStyle(blue)
            VStack(alignment: .leading) {
              Text(row.name).fontWeight(.medium)
              Text(row.kind).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(row.status).foregroundStyle(row.status == "Enabled" ? Color.green : .secondary)
          }.padding(.vertical, 5)
        }.scrollContentBackground(.hidden)
      }
      Text(
        "Snapshot only. macOS may hide some entries or report outdated statuses. Refresh after editing Login Items."
      ).font(.caption).foregroundStyle(.secondary)
    }.padding(24).onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in login = SMAppService.mainApp.status }
  }
}

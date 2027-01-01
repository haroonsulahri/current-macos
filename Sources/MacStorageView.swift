import SwiftUI

struct StorageCenter: View {
  let usage: StorageUsage?
  @State private var folderMode = false
  @State private var data: MacStorage?
  @State private var verify = false
  @State private var busy = false
  @State private var status = ""
  @State private var token = UUID()
  @State private var expanded = Set<MacStorage.Area>()
  @State private var review = false

  var body: some View {
    VStack(spacing: 0) {
      Picker("Storage mode", selection: $folderMode) {
        Text("Mac overview").tag(false)
        Text("Folder analyzer").tag(true)
      }.pickerStyle(.segmented).labelsHidden().frame(width: 300).padding(.top, 16).disabled(busy)
      if folderMode {
        DiskPanel(usage: usage)
      } else {
        VStack(alignment: .leading, spacing: 14) {
          HStack {
            Text("Mac Storage Overview").font(.title.bold())
            Spacer()
            if busy {
              ProgressView().controlSize(.small)
              Text(status).foregroundStyle(.secondary)
              Button("Cancel") {
                token = UUID()
                busy = false
                status = ""
              }
            } else {
              Toggle("Check duplicates", isOn: $verify)
              Button(data == nil ? "Scan Mac" : "Rescan") {
                data = nil
                expanded.removeAll()
                busy = true
                status = "Preparing…"
                token = UUID()
              }.buttonStyle(.borderedProminent)
            }
          }
          StorageMeter(usage: usage, compact: true)
          Text(
            verify
              ? "Also compares local files of 1 MB or more in Downloads, Desktop, Documents and Projects. Reads up to 4 GB. No files are removed."
              : "On-demand scan of common folders and apps on the startup disk. Only file metadata is read. Nothing is deleted."
          ).font(.callout).foregroundStyle(.secondary)
          if let data {
            results(data)
          } else if !busy {
            ContentUnavailableView(
              "See where your space goes", systemImage: "internaldrive",
              description: Text(
                status.isEmpty
                  ? "Scan to compare projects, virtual machines, developer tools, caches and more. Review older installers before making changes in Finder."
                  : status))
          } else {
            Spacer()
          }
        }.padding(24)
      }
    }.task(id: token) {
      guard busy else { return }
      let id = token
      let compare = verify
      let home = FileManager.default.homeDirectoryForCurrentUser
      let worker = Task.detached(priority: .utility) {
        var disk = stat()
        guard stat("/System/Volumes/Data", &disk) == 0 else { throw CocoaError(.fileReadUnknown) }
        return try MacStorage.scan(
          MacStorage.locations(home: home), device: disk.st_dev, verify: compare
        ) { message in
          Task { @MainActor in if token == id && busy { status = message } }
        }
      }
      let result = await withTaskCancellationHandler(
        operation: { await worker.result }, onCancel: { worker.cancel() })
      guard !Task.isCancelled, token == id else { return }
      busy = false
      switch result {
      case .success(let scan):
        data = scan
        status = ""
        review = false
      case .failure(let error): status = error.localizedDescription
      }
    }
  }

  private func size(_ bytes: Int64) -> String { Transfer.label(Double(bytes)) }

  @ViewBuilder private func results(_ scan: MacStorage) -> some View {
    let totals = scan.totals
    let used = Int64(usage?.used ?? 0)
    let remainder = scan.remainder(used: used)
    HStack {
      Text(size(scan.scanned) + " measured").font(.headline)
      if used > 0 && scan.scanned <= used {
        Text("· " + size(remainder) + " unaccounted for").foregroundStyle(.secondary)
      }
      Spacer()
      Picker("Results", selection: $review) {
        Text("Breakdown").tag(false)
        Text("Review").tag(true)
      }.pickerStyle(.segmented).labelsHidden().frame(width: 210)
    }
    if scan.locations.contains(where: { $0.skipped > 0 || $0.limited }) {
      Text("Partial scan · Expand marked locations to see skipped items or limits.")
        .foregroundStyle(.orange)
    }
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 10) {
        if review {
          suggestions(scan)
        } else {
          GeometryReader { geo in
            HStack(spacing: 0) {
              ForEach(totals, id: \.area) { row in
                color(row.area).frame(
                  width: geo.size.width * Double(row.bytes) / Double(max(used, scan.scanned, 1)))
              }
              Color.secondary.opacity(0.18)
            }.clipShape(Capsule())
          }.frame(height: 16).accessibilityHidden(true)
          ForEach(totals, id: \.area) { row in
            let locations = scan.locations.filter { $0.area == row.area }
            VStack(alignment: .leading, spacing: 9) {
              Button {
                if !expanded.insert(row.area).inserted { expanded.remove(row.area) }
              } label: {
                HStack {
                  Circle().fill(color(row.area)).frame(width: 12, height: 12)
                  Text(row.area.rawValue).font(.headline)
                  if locations.contains(where: { $0.limited || $0.skipped > 0 }) {
                    Text("Partial").foregroundStyle(.orange)
                  }
                  Spacer()
                  Text(size(row.bytes)).monospacedDigit()
                  Image(systemName: expanded.contains(row.area) ? "chevron.down" : "chevron.right")
                }.contentShape(Rectangle())
              }.buttonStyle(.plain)
              if expanded.contains(row.area) {
                Text(row.area.advice).foregroundStyle(.secondary)
                ForEach(locations, id: \.url) { place in
                  fileRow(place.url, size(place.bytes))
                  ForEach(place.largestFolders) { child in
                    fileRow(child.id, size(child.bytes)).padding(.leading, 18).foregroundStyle(
                      .secondary)
                  }
                  if place.skipped > 0 || place.limited {
                    Text(
                      "\(place.skipped) skipped"
                        + (place.limited ? " · Scan limit reached" : "")
                    ).font(.caption).foregroundStyle(.orange)
                  }
                }
              }
            }.padding(12).background(.background.opacity(0.75), in: .rect(cornerRadius: 14))
          }
        }
      }
    }.id(review)
    Text(
      "Estimates use allocated file sizes. Shared blocks can count twice. Gray includes macOS, snapshots, inaccessible and unscanned files."
    ).font(.caption).foregroundStyle(.secondary)
  }

  @ViewBuilder private func suggestions(_ scan: MacStorage) -> some View {
    Text(
      "Older installers in Downloads · \(scan.installers.count) · " + size(scan.installers.bytes)
    ).font(.headline)
    Text(
      "Up to 30 disk images or installers last modified 30+ days ago. Verify the app is installed and keep any backups."
    ).foregroundStyle(.secondary)
    ForEach(scan.installers.largest) { file in fileRow(file.id, size(file.bytes)) }
    Divider()
    Text("Duplicate files").font(.headline)
    if scan.verified {
      Text(
        "\(scan.matches.count) byte-for-byte matches · Shared copies may occupy little additional space. Check both paths before making changes."
      ).foregroundStyle(.secondary)
      if scan.verificationLimited || scan.unreadable > 0 {
        Text(
          "Partial comparison · \(scan.unreadable) read failures"
            + (scan.verificationLimited ? " · Safety limit reached" : "")
        ).foregroundStyle(.orange)
      }
      ForEach(scan.matches) { match in
        VStack(alignment: .leading) {
          fileRow(match.other, size(match.size))
          fileRow(match.id, size(match.size))
        }.padding(10).background(.background.opacity(0.75), in: .rect(cornerRadius: 12))
      }
    } else {
      Text("Enable Check duplicates and rescan to compare local files.").foregroundStyle(.secondary)
    }
    Divider()
    Text("Where to look next").font(.headline)
    ForEach(scan.totals.filter { $0.bytes > 0 }, id: \.area) { row in
      Text(row.area.rawValue + " · " + size(row.bytes)).bold()
      Text(row.area.advice).foregroundStyle(.secondary)
    }
  }

  private func fileRow(_ url: URL, _ label: String) -> some View {
    HStack {
      Text(url.path).lineLimit(1).truncationMode(.middle).help(url.path)
      Spacer()
      Text(label).monospacedDigit()
      Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
  }

  private func color(_ area: MacStorage.Area) -> Color {
    switch area {
    case .projects: .blue
    case .machines: .indigo
    case .developer: .teal
    case .caches: .orange
    case .downloads: .cyan
    case .media: .pink
    case .apps: .purple
    case .support: .brown
    case .backups: .green
    case .desktop: .yellow
    case .documents: .mint
    case .assistants: .red
    }
  }
}

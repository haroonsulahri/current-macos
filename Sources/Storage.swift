import SwiftUI

struct DiskReport {
  struct Item: Identifiable {
    let id: URL
    var bytes: Int64
    let directory: Bool
  }
  var entries = [Item]()
  var largest = [Item]()
  var files = 0, skipped = 0
  var bytes: Int64 = 0
  var limited = false

  // Sum logical file sizes. No file contents are opened, and no links followed.
  static func scan(_ root: URL, limit: Int = 200_000) throws -> Self {
    let keys: Set<URLResourceKey> = [
      .isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey, .volumeIdentifierKey,
    ]
    let base = try root.resourceValues(forKeys: keys)
    guard base.isDirectory == true, base.isSymbolicLink != true else {
      throw CocoaError(.fileReadUnsupportedScheme)
    }
    var report = Self()
    var top = [URL: Item]()
    var omitted = 0
    guard
      let walk = FileManager.default.enumerator(
        at: root, includingPropertiesForKeys: Array(keys), options: [],
        errorHandler: { _, _ in
          omitted += 1
          return true
        })
    else { throw CocoaError(.fileReadNoPermission) }
    var count = 0
    var parent: URL?
    for case let file as URL in walk {
      try Task.checkCancellation()
      count += 1
      guard count <= limit else {
        report.limited = true
        break
      }
      if walk.level == 1 { parent = nil }
      guard let info = try? file.resourceValues(forKeys: keys), info.isSymbolicLink != true,
        info.volumeIdentifier?.isEqual(base.volumeIdentifier) == true
      else {
        walk.skipDescendants()
        omitted += 1
        continue
      }
      if walk.level == 1 {
        if top.count >= 10000 {
          report.limited = true
          break
        }
        parent = file
        top[file] = Item(id: file, bytes: 0, directory: info.isDirectory == true)
      }
      guard info.isRegularFile == true, let parent else { continue }
      guard let size = info.fileSize else {
        omitted += 1
        continue
      }
      let amount = Int64(size)
      report.bytes += amount
      report.files += 1
      top[parent]?.bytes += amount
      if report.largest.count < 30 || amount > (report.largest.last?.bytes ?? 0) {
        report.largest.append(Item(id: file, bytes: amount, directory: false))
        report.largest.sort { $0.bytes > $1.bytes }
        if report.largest.count > 30 { report.largest.removeLast() }
      }
    }
    report.entries = top.values.sorted { $0.bytes > $1.bytes }
    report.skipped = omitted
    return report
  }
}

struct DiskPanel: View {
  let usage: StorageUsage?
  @State private var folder: URL?
  @State private var report: DiskReport?
  @State private var issue = ""
  @State private var scanning = false
  @State private var filesOnly = false
  @State private var generation = UUID()
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("Storage analyzer").font(.title.bold())
        Spacer()
        if scanning {
          ProgressView().controlSize(.small)
          Button("Cancel") {
            folder = nil
            generation = UUID()
            scanning = false
          }
        } else {
          if folder != nil { Button("Rescan") { start(folder) } }
          Button("Applications") { start(URL(fileURLWithPath: "/Applications", isDirectory: true)) }
          Button("Choose folder…") {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.prompt = "Scan"
            if panel.runModal() == .OK { start(panel.url) }
          }.buttonStyle(.borderedProminent)
        }
      }
      StorageMeter(usage: usage)
      if let folder {
        Text(folder.path).font(.headline).lineLimit(1).truncationMode(.middle).help(folder.path)
      }
      if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
      if let report {
        HStack {
          Text("\(report.files) files · " + Transfer.label(Double(report.bytes))).font(.headline)
          Spacer()
          Picker("View", selection: $filesOnly) {
            Text("Top level").tag(false)
            Text("Largest files").tag(true)
          }.pickerStyle(.segmented).labelsHidden().frame(width: 250)
        }
        if report.skipped > 0 || report.limited {
          Text(
            "Partial results · \(report.skipped) skipped. "
              + (report.limited
                ? "Scan limit reached. Choose a smaller folder."
                : "Some links, mounted volumes or restricted files were skipped.")
          ).foregroundStyle(.orange)
        }
        let rows = filesOnly ? report.largest : report.entries
        if rows.isEmpty {
          ContentUnavailableView("No items found", systemImage: "folder")
        } else {
          ScrollView {
            LazyVStack(spacing: 8) {
              ForEach(rows) { item in
                HStack(spacing: 14) {
                  Image(systemName: item.directory ? "folder.fill" : "doc.fill").foregroundStyle(
                    blue)
                  VStack(alignment: .leading, spacing: 5) {
                    Text(item.id.lastPathComponent).lineLimit(1).truncationMode(.middle).help(
                      item.id.path)
                    ProgressView(value: Double(item.bytes) / Double(max(report.bytes, 1))).tint(
                      .indigo)
                  }
                  Text(Transfer.label(Double(item.bytes))).monospacedDigit()
                  if item.directory && item.id.pathExtension != "app" {
                    Button("Scan") { start(item.id) }
                  }
                  Button {
                    NSWorkspace.shared.activateFileViewerSelecting([item.id])
                  } label: {
                    Label("Show in Finder", systemImage: "magnifyingglass").labelStyle(.iconOnly)
                  }.help("Show in Finder")
                }.padding(12).background(.background.opacity(0.75), in: .rect(cornerRadius: 14))
              }
            }
          }
        }
      } else {
        ContentUnavailableView(
          scanning ? "Measuring folder sizes…" : "Find what takes up space",
          systemImage: "externaldrive",
          description: Text(
            "Choose a folder to see its contents by size and up to 30 largest files. Nothing is deleted or saved."
          ))
      }
      Text(
        "Startup disk capacity is shown above. Folder sizes include hidden items and use logical bytes. Cloud files, shared copies and compression can change actual disk use."
      ).font(.caption).foregroundStyle(.secondary)
    }.padding(24).task(id: generation) {
      guard let folder, scanning else { return }
      let worker = Task.detached(priority: .utility) { try DiskReport.scan(folder) }
      let result = await withTaskCancellationHandler(
        operation: { await worker.result }, onCancel: { worker.cancel() })
      guard !Task.isCancelled else { return }
      scanning = false
      switch result {
      case .success(let data): report = data
      case .failure(let error): issue = error.localizedDescription
      }
    }
  }
  func start(_ url: URL?) {
    guard let url else { return }
    folder = url
    report = nil
    issue = ""
    filesOnly = false
    scanning = true
    generation = UUID()
  }
}

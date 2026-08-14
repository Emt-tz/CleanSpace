import SwiftUI
import AppKit

/// Drill-down disk map for finding what's eating space anywhere on the system,
/// including protected areas like /System and /Library.
struct ExplorerView: View {
    @EnvironmentObject var state: AppState

    private let roots: [(String, String, String)] = [
        ("Macintosh HD", "/", "internaldrive"),
        ("System", "/System", "gearshape.2"),
        ("Library", "/Library", "building.columns"),
        ("Home", NSHomeDirectory(), "house"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .navigationTitle("Storage Explorer")
        .onAppear {
            if state.explorerItems.isEmpty && !state.isExploring {
                state.explore(NSHomeDirectory(), pushHistory: false)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Image(systemName: "chart.pie.fill").font(.title).foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Storage Explorer").font(.title2.bold())
                    Text("Drill into any folder — including system areas — to find exactly what's using space. Some system folders need Full Disk Access to read fully.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack(spacing: 8) {
                ForEach(roots, id: \.1) { name, path, icon in
                    Button {
                        state.explore(path)
                    } label: {
                        Label(name, systemImage: icon)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            HStack(spacing: 8) {
                Button { state.explorerBack() } label: { Image(systemName: "chevron.left") }
                    .disabled(!state.explorerCanGoBack)
                Button { state.explorerUp() } label: { Image(systemName: "chevron.up") }
                Text(state.explorerPath)
                    .font(.callout.monospaced())
                    .lineLimit(1).truncationMode(.head)
                    .foregroundStyle(.secondary)
                Spacer()
                if state.isExploring { ProgressView().controlSize(.small) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            HStack(spacing: 8) {
                if !state.explorerDeniedPaths.isEmpty {
                    Image(systemName: "lock.fill").foregroundStyle(.orange)
                    Text("\(state.explorerDeniedPaths.count) folder(s) need admin access to measure.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("System folder sizes can be inaccurate without root — use admin to measure exactly.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if state.isMeasuringAdmin {
                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Measuring…").font(.caption) }
                } else {
                    Button {
                        // Measure every subfolder here accurately (one prompt).
                        let dirs = state.explorerItems.filter(\.isDir).map(\.path)
                        state.measureAsAdmin(paths: dirs)
                    } label: {
                        Label("Measure all as Admin", systemImage: "lock.open.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(state.explorerItems.filter(\.isDir).isEmpty)
                }
            }
        }
        .padding(20)
    }

    @ViewBuilder
    private var content: some View {
        if state.isExploring && state.explorerItems.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text("Measuring \(state.explorerPath)…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if state.explorerItems.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "lock.doc").font(.system(size: 40)).foregroundStyle(.secondary)
                Text("Nothing readable here").font(.headline)
                Text("This folder is empty or requires Full Disk Access to read.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let maxSize = max(state.explorerItems.map(\.size).max() ?? 1, 1)
            List(state.explorerItems) { item in
                ExplorerRow(
                    item: item,
                    fraction: Double(item.size) / Double(maxSize),
                    isComputing: state.explorerPending.contains(item.path),
                    denied: item.denied ?? false,
                    canMeasureAdmin: !state.isMeasuringAdmin
                ) {
                    state.explorerEnter(item)
                } reveal: {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
                } measureAdmin: {
                    state.measureAsAdmin(paths: [item.path])
                }
            }
            .listStyle(.inset)
        }
    }
}

struct ExplorerRow: View {
    let item: ScanItem
    let fraction: Double
    var isComputing: Bool = false
    var denied: Bool = false
    var canMeasureAdmin: Bool = true
    let enter: () -> Void
    let reveal: () -> Void
    var measureAdmin: () -> Void = {}

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: denied ? "lock.fill" : (item.isDir ? "folder.fill" : "doc.fill"))
                .foregroundStyle(denied ? .orange : (item.isDir ? .teal : .secondary))
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name).lineLimit(1)
                if !denied {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.15))
                            Capsule().fill(Color.teal.opacity(0.7))
                                .frame(width: max(4, geo.size.width * fraction))
                        }
                    }
                    .frame(height: 5)
                }
            }

            if denied {
                Text("No access")
                    .font(.caption.weight(.medium)).foregroundStyle(.orange)
                    .frame(width: 80, alignment: .trailing)
            } else if isComputing {
                ProgressView().controlSize(.small)
                    .frame(width: 80, alignment: .trailing)
            } else {
                Text(formatBytes(item.size))
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(width: 80, alignment: .trailing)
            }

            if denied {
                Button(action: measureAdmin) { Image(systemName: "lock.open.fill") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.orange)
                    .disabled(!canMeasureAdmin)
                    .help("Measure this folder with administrator rights")
            }

            Button(action: reveal) { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .help("Reveal in Finder")

            if item.isDir && !denied {
                Button(action: enter) { Image(systemName: "chevron.right") }
                    .buttonStyle(.borderless)
                    .help("Open folder")
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { if item.isDir && !denied { enter() } }
    }
}

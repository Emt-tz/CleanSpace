import SwiftUI
import AppKit

struct ApplicationsView: View {
    @EnvironmentObject var state: AppState
    @State private var pendingUninstall: ScanItem?

    private var category: CategoryResult? { state.category(CategoryID.applications) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .navigationTitle("Applications")
        .confirmationDialog(
            "Uninstall \(pendingUninstall?.name ?? "")?",
            isPresented: Binding(
                get: { pendingUninstall != nil },
                set: { if !$0 { pendingUninstall = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Uninstall & Remove Leftovers", role: .destructive) {
                if let app = pendingUninstall { state.uninstallApps([app.path]) }
                pendingUninstall = nil
            }
            Button("Cancel", role: .cancel) { pendingUninstall = nil }
        } message: {
            Text("The app is moved to Trash and its cache, preferences and support files are removed.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Image(systemName: "app.badge").font(.title).foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Applications").font(.title2.bold())
                    Text("Your installed apps by size. Uninstall trashes the app and clears its leftover files.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if let cat = category {
                    VStack(alignment: .trailing) {
                        Text(formatBytes(cat.currentSize))
                            .font(.title2.weight(.bold).monospacedDigit())
                        Text("\(cat.items.count) apps").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if category == nil {
                Button {
                    state.selection = AppState.SidebarID.overview
                    state.scanAll()
                } label: {
                    Label("Run a scan to list apps", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
    }

    @ViewBuilder
    private var content: some View {
        if let cat = category, !cat.items.isEmpty {
            let maxSize = cat.items.first?.size ?? 1
            List(cat.items) { app in
                AppRow(app: app, fraction: Double(app.size) / Double(max(maxSize, 1))) {
                    pendingUninstall = app
                } reveal: {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
                }
                .disabled(state.isDeleting)
            }
            .listStyle(.inset)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "app.dashed").font(.system(size: 40)).foregroundStyle(.secondary)
                Text("No apps scanned yet").font(.headline)
                Text("Run a scan from the Overview to list installed apps.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct AppRow: View {
    let app: ScanItem
    let fraction: Double
    let uninstall: () -> Void
    let reveal: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                .resizable().frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 4) {
                Text((app.name as NSString).deletingPathExtension).lineLimit(1)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.15))
                        Capsule().fill(Color.blue.opacity(0.7))
                            .frame(width: max(4, geo.size.width * fraction))
                    }
                }
                .frame(height: 5)
            }

            Text(formatBytes(app.size))
                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: 80, alignment: .trailing)

            Button(action: reveal) { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .help("Reveal in Finder")

            Button("Uninstall", role: .destructive, action: uninstall)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.vertical, 4)
    }
}

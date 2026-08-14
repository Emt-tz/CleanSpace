import SwiftUI

struct ContentView: View {
    @EnvironmentObject var state: AppState
    @State private var showCleanConfirm = false
    // Keep the sidebar pinned open so navigation is always available.
    @State private var columns: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView()
                .frame(minWidth: 240)
                .navigationSplitViewColumnWidth(min: 240, ideal: 260, max: 340)
        } detail: {
            VStack(spacing: 0) {
                if !state.hasFullDiskAccess {
                    FDABanner()
                }
                DetailView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Clean bar as the last row of the stack → always visible at the
                // bottom of the content, never off-screen or under an overlay.
                if !state.selectedPaths.isEmpty {
                    CleanBar(showConfirm: $showCleanConfirm)
                }
            }
            .frame(minWidth: 640, minHeight: 540)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    state.selection = AppState.SidebarID.overview
                } label: {
                    Label("Overview", systemImage: "house")
                }
                .help("Back to Overview")
            }
            if !state.selectedPaths.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showCleanConfirm = true
                    } label: {
                        Label("Clean \(state.selectedItems.count) · \(formatBytes(state.selectedSize))",
                              systemImage: "trash.fill")
                    }
                    .tint(state.selectedContainsRisky ? .red : CSColor.accent)
                    .disabled(state.isDeleting)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    state.scanAll()
                } label: {
                    Label(state.isScanning ? "Scanning…" : "Scan", systemImage: "magnifyingglass")
                }
                .disabled(state.isScanning)
            }
        }
        .confirmationDialog(
            "Delete \(state.selectedItems.count) item(s) — \(formatBytes(state.selectedSize))?",
            isPresented: $showCleanConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Permanently", role: .destructive) {
                state.cleanSelected()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if state.selectedContainsRisky {
                Text("⚠️ Your selection includes Caution/Risky items. This cannot be undone.\n\n\(cautionRiskyReasons)")
            } else {
                Text("These are caches, logs and trash. They will be removed permanently.")
            }
        }
        .alert("Some items could not be removed", isPresented: $state.showDeleteFailures) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failureMessage)
        }
    }

    /// Reasons for the caution/risky items in the current selection, deduplicated
    /// by category (many items in one category share the same explanation).
    private var cautionRiskyReasons: String {
        var seen = Set<String>()
        var lines: [String] = []
        for item in state.selectedItems where item.safety != .safe {
            guard let reason = item.reason, !reason.isEmpty, !seen.contains(item.category) else { continue }
            seen.insert(item.category)
            lines.append("• \(reason)")
        }
        return lines.joined(separator: "\n")
    }

    private var failureMessage: String {
        let sample = state.deleteFailures.prefix(6)
            .map { "• \(URL(fileURLWithPath: $0.path).lastPathComponent): \($0.error)" }
            .joined(separator: "\n")
        let extra = state.deleteFailures.count > 6 ? "\n…and \(state.deleteFailures.count - 6) more." : ""
        return "\(sample)\(extra)\n\nItems in system locations may need Full Disk Access or admin rights (System Settings ▸ Privacy & Security ▸ Full Disk Access)."
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        List(selection: $state.selection) {
            Section {
                Label("Overview", systemImage: "gauge.with.dots.needle.67percent")
                    .tag(AppState.SidebarID.overview)
            }

            let cleanable = state.categories.filter { $0.id != CategoryID.duplicates }
            if !cleanable.isEmpty {
                Section("Cleanable") {
                    ForEach(cleanable) { cat in
                        CategoryRow(category: cat)
                            .tag(cat.id)
                    }
                }
            } else if state.isScanning {
                Section("Cleanable") {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Scanning…").foregroundStyle(.secondary)
                    }
                }
            }

            Section("Tools") {
                HStack(spacing: 10) {
                    Image(systemName: "doc.on.doc.fill")
                        .foregroundStyle(.purple)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Duplicate Finder")
                        if state.duplicatesScanned {
                            Text("\(state.duplicateGroups.count) groups")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if state.duplicatesScanned {
                        Text(formatBytes(state.duplicatesWasted))
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .padding(.vertical, 2)
                .tag(CategoryID.duplicates)

                HStack(spacing: 10) {
                    Image(systemName: "chart.pie.fill")
                        .foregroundStyle(.teal)
                        .frame(width: 20)
                    Text("Storage Explorer")
                    Spacer()
                }
                .padding(.vertical, 2)
                .tag(CategoryID.explorer)

                HStack(spacing: 10) {
                    Image(systemName: "network")
                        .foregroundStyle(.green)
                        .frame(width: 20)
                    Text("Network")
                    Spacer()
                }
                .padding(.vertical, 2)
                .tag(CategoryID.network)

                HStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath")
                        .foregroundStyle(.indigo)
                        .frame(width: 20)
                    Text("Time Machine")
                    Spacer()
                    if !state.snapshots.isEmpty {
                        Text("\(state.snapshots.count)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
                .tag(CategoryID.snapshots)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(.blue)
                Text("CleanSpace").font(.headline)
                Spacer()
            }
            .padding(.horizontal, CSSpacing.md + 2)
            .padding(.vertical, CSSpacing.sm)
            .background(.regularMaterial)
        }
        .safeAreaInset(edge: .bottom) {
            if state.isScanning {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: CSSpacing.sm) {
                        ProgressView().controlSize(.small)
                        Text(state.scanStatus.isEmpty ? "Scanning…" : state.scanStatus)
                            .csCaption()
                    }
                    if state.scanTotal > 0 {
                        ProgressView(value: Double(state.scanDone), total: Double(state.scanTotal))
                            .progressViewStyle(.linear)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(CSSpacing.md)
                .background(.regularMaterial)
            }
        }
    }
}

struct CategoryRow: View {
    let category: CategoryResult
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: category.icon)
                .foregroundStyle(category.safety.color)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(category.name).font(.body)
                Text("\(category.items.count) items").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Text(formatBytes(category.currentSize))
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Detail router

struct DetailView: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        if state.selection == AppState.SidebarID.overview {
            OverviewView()
        } else if state.selection == CategoryID.duplicates {
            DuplicatesView()
        } else if state.selection == CategoryID.explorer {
            ExplorerView()
        } else if state.selection == CategoryID.network {
            NetworkView()
        } else if state.selection == CategoryID.snapshots {
            SnapshotsView()
        } else if state.selection == CategoryID.applications {
            ApplicationsView()
        } else if state.selection == CategoryID.hiddenFiles {
            HiddenFilesView()
        } else if let cat = state.category(state.selection) {
            CategoryDetailView(categoryID: cat.id)
        } else {
            OverviewView()
        }
    }
}

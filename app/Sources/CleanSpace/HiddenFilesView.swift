import SwiftUI

/// Hidden Files category detail — same data as any other category, but
/// displayed grouped by parent folder instead of as a flat list. Grouping is
/// done client-side (via `deletingLastPathComponent`) so the Rust/FFI shape
/// stays untouched; every `ScanItem` in this category is flat, same as any
/// other category's items.
struct HiddenFilesView: View {
    @EnvironmentObject var state: AppState

    private var category: CategoryResult? { state.category(CategoryID.hiddenFiles) }

    /// Items bucketed by parent folder, each bucket sorted largest-first, and
    /// buckets themselves ordered by their largest item.
    private func groups(_ category: CategoryResult) -> [(folder: String, items: [ScanItem])] {
        var buckets: [String: [ScanItem]] = [:]
        for item in category.items {
            let parent = URL(fileURLWithPath: item.path).deletingLastPathComponent().path
            buckets[parent, default: []].append(item)
        }
        return buckets
            .map { (folder: $0.key, items: $0.value.sorted { $0.size > $1.size }) }
            .sorted { ($0.items.first?.size ?? 0) > ($1.items.first?.size ?? 0) }
    }

    var body: some View {
        if let category {
            VStack(spacing: 0) {
                header(category)
                Divider()
                if category.items.isEmpty {
                    emptyState(category)
                } else {
                    itemList(category)
                }
            }
            .navigationTitle(category.name)
        } else {
            ContentUnavailableViewCompat(
                title: "Nothing scanned yet",
                systemImage: "magnifyingglass",
                description: "Run a scan to populate this category."
            )
        }
    }

    private func header(_ category: CategoryResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Image(systemName: category.icon)
                    .font(.title)
                    .foregroundStyle(category.safety.color)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(category.name).font(.title2.bold())
                        SafetyBadge(safety: category.safety)
                    }
                    Text(category.description)
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text(formatBytes(category.currentSize))
                        .font(.title2.weight(.bold).monospacedDigit())
                    Text("\(category.items.count) items")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Label(
                "Dotfiles are often config files apps rely on. Review each item before deleting.",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.caption)
            .foregroundStyle(category.safety.color)

            HStack(spacing: 8) {
                Button("Select All") { state.selectAll(in: category) }
                Button("Select Safe") { state.selectAll(in: category, upTo: .safe) }
                Button("Deselect") { state.deselectAll(in: category) }
                Spacer()
            }
            .controlSize(.small)
            .buttonStyle(.bordered)
        }
        .padding(20)
    }

    private func itemList(_ category: CategoryResult) -> some View {
        List {
            ForEach(groups(category), id: \.folder) { group in
                Section {
                    ForEach(group.items) { item in
                        ItemRow(item: item, isSelected: state.isSelected(item.path)) {
                            state.toggle(item)
                        }
                    }
                } header: {
                    Text(group.folder)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .listStyle(.inset)
        .safeAreaInset(edge: .bottom) {
            if !state.selectedPaths.isEmpty {
                Color.clear.frame(height: 70)
            }
        }
    }

    private func emptyState(_ category: CategoryResult) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 40)).foregroundStyle(.secondary)
            Text("No stray hidden files found").font(.headline)
            Text("This category is already clean.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

import SwiftUI

struct CategoryDetailView: View {
    @EnvironmentObject var state: AppState
    let categoryID: String

    private var category: CategoryResult? { state.category(categoryID) }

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
        VStack(alignment: .leading, spacing: CSSpacing.md) {
            HStack(alignment: .top) {
                Image(systemName: category.icon)
                    .font(.title)
                    .foregroundStyle(category.safety.color)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(category.name).csTitle()
                        SafetyBadge(safety: category.safety)
                    }
                    Text(category.description)
                        .csBody().foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text(formatBytes(category.currentSize))
                        .font(.title2.weight(.bold).monospacedDigit())
                    Text("\(category.items.count) items")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            if category.safety != .safe {
                Label(
                    category.safety == .risky
                        ? "This category contains real user data. Review each item before deleting."
                        : "Review items here — some may take time to rebuild.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(category.safety.color)
            }

            HStack(spacing: CSSpacing.sm) {
                Button("Select All") { state.selectAll(in: category) }
                Button("Select Safe") { state.selectAll(in: category, upTo: .safe) }
                Button("Deselect") { state.deselectAll(in: category) }
                Spacer()
            }
            .controlSize(.small)
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(CSSpacing.xl - 4)
    }

    private func itemList(_ category: CategoryResult) -> some View {
        List {
            ForEach(category.items) { item in
                ItemRow(item: item, isSelected: state.isSelected(item.path)) {
                    state.toggle(item)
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
            Text("Nothing to clean here").font(.headline)
            if category.needsPermission {
                Text("This location may require Full Disk Access.\nSystem Settings ▸ Privacy & Security ▸ Full Disk Access, then add this app and re-scan.")
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            } else {
                Text("This category is already clean.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

/// Minimal stand-in so the app builds on macOS 13 (ContentUnavailableView is 14+).
struct ContentUnavailableViewCompat: View {
    let title: String
    let systemImage: String
    let description: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage).font(.system(size: 40)).foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(description).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

import SwiftUI

struct DuplicatesView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .navigationTitle("Duplicate Finder")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: CSSpacing.md) {
            HStack(alignment: .top) {
                Image(systemName: "doc.on.doc.fill")
                    .font(.title).foregroundStyle(.purple)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Duplicate Finder").csTitle()
                    Text("Finds byte-for-byte identical files in your home folder (≥ 4 MB). One copy of each is always kept.")
                        .csBody().foregroundStyle(.secondary)
                }
                Spacer()
                if state.duplicatesScanned {
                    VStack(alignment: .trailing) {
                        Text(formatBytes(state.duplicatesWasted))
                            .font(.title2.weight(.bold).monospacedDigit())
                        Text("\(state.duplicateGroups.count) groups")
                            .csCaption()
                    }
                }
            }

            HStack(spacing: CSSpacing.sm) {
                Button {
                    state.scanDuplicates()
                } label: {
                    Label(state.isScanningDuplicates ? "Scanning…" : "Scan for Duplicates",
                          systemImage: "magnifyingglass")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(state.isScanningDuplicates)

                if state.duplicatesScanned && !state.duplicateGroups.isEmpty {
                    Button("Select All Extra Copies") { state.selectAllDuplicates() }
                        .buttonStyle(SecondaryButtonStyle())
                }
                Spacer()
            }
            .controlSize(.regular)
        }
        .padding(CSSpacing.xl - 4)
    }

    @ViewBuilder
    private var content: some View {
        if state.isScanningDuplicates {
            VStack(spacing: 12) {
                ProgressView()
                Text("Scanning your files… this can take a moment.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !state.duplicatesScanned {
            VStack(spacing: 10) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 44)).foregroundStyle(.secondary)
                Text("No scan yet").font(.headline)
                Text("Run a scan to find duplicated files wasting space.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if state.duplicateGroups.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "sparkles").font(.system(size: 44)).foregroundStyle(.green)
                Text("No duplicates found").font(.headline)
                Text("Nothing to reclaim here.").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(state.duplicateGroups) { group in
                    DupGroupView(group: group)
                }
            }
            .listStyle(.inset)
            .safeAreaInset(edge: .bottom) {
                if !state.selectedPaths.isEmpty { Color.clear.frame(height: 70) }
            }
        }
    }
}

struct DupGroupView: View {
    @EnvironmentObject var state: AppState
    let group: DupGroup

    var body: some View {
        Section {
            ForEach(Array(group.files.enumerated()), id: \.element) { index, path in
                DupFileRow(
                    path: path,
                    isKeeper: index == 0,
                    isSelected: state.isSelected(path),
                    onToggle: { state.togglePath(path) }
                )
            }
        } header: {
            HStack {
                Text("\(group.count) copies · \(formatBytes(group.size)) each")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("wastes \(formatBytes(group.wasted))")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}

struct DupFileRow: View {
    let path: String
    let isKeeper: Bool
    let isSelected: Bool
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if isKeeper {
                Image(systemName: "star.fill")
                    .foregroundStyle(.yellow)
                    .help("This copy is kept")
            } else {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.5))
                    .onTapGesture(perform: onToggle)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text((path as NSString).lastPathComponent)
                    .lineLimit(1)
                    .foregroundStyle(isKeeper ? .secondary : .primary)
                Text((path as NSString).deletingLastPathComponent)
                    .font(.caption2).foregroundStyle(.tertiary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if isKeeper {
                Text("Keep").font(.caption.weight(.medium)).foregroundStyle(.green)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture { if !isKeeper { onToggle() } }
    }
}

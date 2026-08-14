import SwiftUI

/// Time Machine local (APFS) snapshot cleaner. These hidden snapshots often
/// hide several GB inside macOS's "System Data".
struct SnapshotsView: View {
    @EnvironmentObject var state: AppState
    @State private var confirmDeleteAll = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .navigationTitle("Time Machine")
        .onAppear {
            if state.snapshots.isEmpty && !state.isLoadingSnapshots {
                state.loadSnapshots()
            }
        }
        .confirmationDialog(
            "Delete all \(state.snapshots.count) local snapshot(s)?",
            isPresented: $confirmDeleteAll,
            titleVisibility: .visible
        ) {
            Button("Delete All", role: .destructive) {
                state.deleteSnapshots(state.snapshots.map(\.timestamp))
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This frees the space they occupy and asks for your administrator password. Your Time Machine backups on external drives are unaffected.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: CSSpacing.md) {
            HStack(alignment: .top) {
                Image(systemName: "clock.arrow.circlepath").font(.title).foregroundStyle(.indigo)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Time Machine Snapshots").csTitle()
                    Text("Local APFS snapshots macOS keeps on your startup disk. Deleting them frees space and does not touch external backups.")
                        .csBody().foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }

            HStack(spacing: CSSpacing.sm) {
                Button {
                    state.loadSnapshots()
                } label: {
                    Label(state.isLoadingSnapshots ? "Refreshing…" : "Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(state.isLoadingSnapshots)

                if !state.snapshots.isEmpty {
                    Button(role: .destructive) {
                        confirmDeleteAll = true
                    } label: {
                        if state.isDeletingSnapshots {
                            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Deleting…") }
                        } else {
                            Label("Delete All", systemImage: "trash")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(state.isDeletingSnapshots)
                }
                Spacer()
            }
            .controlSize(.regular)

            if let msg = state.snapshotMessage {
                Text(msg).csCaption()
            }
        }
        .padding(CSSpacing.xl - 4)
    }

    @ViewBuilder
    private var content: some View {
        if state.isLoadingSnapshots && state.snapshots.isEmpty {
            VStack(spacing: 10) { ProgressView(); Text("Reading snapshots…").foregroundStyle(.secondary) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if state.snapshots.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 44)).foregroundStyle(.green)
                Text("No local snapshots").font(.headline)
                Text("macOS isn't holding any local Time Machine snapshots right now.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(state.snapshots) { snap in
                HStack(spacing: 12) {
                    Image(systemName: "camera.aperture").foregroundStyle(.indigo)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snap.date).font(.body)
                        Text(snap.name).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                    }
                    Spacer()
                    Button("Delete", role: .destructive) {
                        state.deleteSnapshots([snap.timestamp])
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(state.isDeletingSnapshots)
                }
                .padding(.vertical, 3)
            }
            .listStyle(.inset)
        }
    }
}

import SwiftUI

/// Floating action bar that appears whenever items are selected for cleaning.
struct CleanBar: View {
    @EnvironmentObject var state: AppState
    @Binding var showConfirm: Bool

    var body: some View {
        HStack(spacing: CSSpacing.lg) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(state.selectedItems.count) selected")
                    .font(.headline)
                Text(formatBytes(state.selectedSize))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            if state.selectedContainsRisky {
                Label("Includes risky items", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
            }

            Spacer()

            Button("Clear") { state.selectedPaths.removeAll() }
                .buttonStyle(SecondaryButtonStyle())
                .controlSize(.large)
                .disabled(state.isDeleting)

            if state.selectedNeedsAdmin {
                Button {
                    state.cleanSelectedWithAdmin()
                } label: {
                    Label("Clean (Admin)", systemImage: "lock.shield.fill")
                        .frame(width: 130)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .help("Removes system-owned items with administrator rights (asks for your password).")
                .disabled(state.isDeleting)
            }

            Button {
                showConfirm = true
            } label: {
                if state.isDeleting {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Cleaning…")
                    }
                    .frame(width: 120)
                } else {
                    Label("Clean", systemImage: "trash.fill")
                        .frame(width: 120)
                }
            }
            .buttonStyle(PrimaryButtonStyle(tint: state.selectedContainsRisky ? .red : CSColor.accent))
            .controlSize(.large)
            .disabled(state.isDeleting)
        }
        .padding(.horizontal, CSSpacing.xl - 4)
        .padding(.vertical, CSSpacing.md)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

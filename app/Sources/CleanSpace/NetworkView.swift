import SwiftUI

/// Live per-app network usage — which apps are using the internet most.
struct NetworkView: View {
    @EnvironmentObject var monitor: Monitor

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .navigationTitle("Network")
        // Only sample while this view is on screen (kept alive by the menu-bar
        // toggle otherwise) — saves battery when the tab isn't open.
        .onAppear { monitor.setNetworkViewVisible(true) }
        .onDisappear { monitor.setNetworkViewVisible(false) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: CSSpacing.lg - 2) {
            HStack(alignment: .top) {
                Image(systemName: "network").font(.title).foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Network Activity").csTitle()
                    Text("Live download/upload per app, updated every 2 seconds.")
                        .csBody().foregroundStyle(.secondary)
                }
                Spacer()
                if let top = monitor.topNetworkApp {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("Top: \(top.name)").font(.callout.weight(.semibold))
                        Text("\(formatBytes(top.total))/s").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: 16) {
                Label("\(formatBytes(monitor.networkDown))/s", systemImage: "arrow.down")
                    .foregroundStyle(.blue)
                Label("\(formatBytes(monitor.networkUp))/s", systemImage: "arrow.up")
                    .foregroundStyle(.orange)
                Spacer()
                Sparkline(values: monitor.networkHistory, color: .green)
                    .frame(width: 220, height: 34)
            }
            .font(.callout.weight(.medium).monospacedDigit())
        }
        .padding(CSSpacing.xl - 4)
    }

    @ViewBuilder
    private var content: some View {
        if monitor.networkProcs.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text("Sampling network activity…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let maxTotal = max(monitor.networkProcs.map(\.total).max() ?? 1, 1)
            List(monitor.networkProcs) { proc in
                NetRow(proc: proc, fraction: Double(proc.total) / Double(maxTotal))
            }
            .listStyle(.inset)
        }
    }
}

struct NetRow: View {
    let proc: NetProc
    let fraction: Double

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "app.fill").foregroundStyle(.green.opacity(0.8)).frame(width: 18)

            VStack(alignment: .leading, spacing: 4) {
                Text(proc.name).lineLimit(1)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.15))
                        Capsule().fill(Color.green.opacity(0.7))
                            .frame(width: max(4, geo.size.width * fraction))
                    }
                }
                .frame(height: 5)
            }

            HStack(spacing: 10) {
                Label("\(formatBytes(proc.bytesIn))/s", systemImage: "arrow.down")
                    .foregroundStyle(.blue)
                Label("\(formatBytes(proc.bytesOut))/s", systemImage: "arrow.up")
                    .foregroundStyle(.orange)
            }
            .font(.caption.monospacedDigit())
            .labelStyle(.titleAndIcon)
            .frame(width: 200, alignment: .trailing)
        }
        .padding(.vertical, 4)
    }
}

import SwiftUI
import AppKit

/// The panel shown when the menu-bar item is clicked.
struct MenuBarView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var monitor: Monitor
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("CleanSpace").font(.headline)

            if let disk = monitor.bootDisk {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(disk.name).font(.subheadline.weight(.medium))
                        Spacer()
                        Text("\(Int(disk.usedFraction * 100))% used")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    DiskBar(disk: disk)
                    HStack {
                        Label(formatBytes(disk.free) + " free", systemImage: "externaldrive.badge.checkmark")
                            .font(.caption).foregroundStyle(.green)
                        Spacer()
                        Text("of \(formatBytes(disk.total))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("Reading disk…").foregroundStyle(.secondary)
            }

            if let mem = monitor.memory {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Memory", systemImage: "memorychip")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text("\(mem.pressure)% used")
                            .font(.caption).foregroundStyle(memColor(mem))
                    }
                    MemoryBar(memory: mem)
                    HStack {
                        Text("\(formatBytes(mem.used)) used").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(formatBytes(mem.free)) free").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            if !monitor.networkProcs.isEmpty || !monitor.networkHistory.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Network", systemImage: "network")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text("↓\(shortRate(monitor.networkDown)) ↑\(shortRate(monitor.networkUp))")
                            .font(.caption.monospacedDigit()).foregroundStyle(.green)
                    }
                    Sparkline(values: monitor.networkHistory, color: .green)
                        .frame(height: 28)
                    if let top = monitor.topNetworkApp {
                        HStack {
                            Text("Top: \(top.name)").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text("\(formatBytes(top.total))/s").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if state.hasScanned {
                Divider()
                HStack {
                    Text("Reclaimable").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text(formatBytes(state.totalReclaimable))
                        .font(.callout.weight(.semibold)).foregroundStyle(.blue)
                }
            }

            Divider()

            Button {
                openMainWindow()
                state.scanAll()
            } label: {
                Label("Scan Now", systemImage: "magnifyingglass").frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderedProminent)

            Button {
                openMainWindow()
            } label: {
                Label("Open CleanSpace", systemImage: "macwindow").frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.bordered)

            Button(role: .destructive) {
                NSApp.terminate(nil)
            } label: {
                Label("Quit", systemImage: "power").frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.bordered)
        }
        .padding(14)
        .frame(width: 260)
        .onAppear {
            monitor.refreshDisks()
            monitor.refreshMemory()
        }
    }

    private func memColor(_ m: MemoryInfo) -> Color {
        switch m.usedFraction {
        case ..<0.7: return .green
        case ..<0.9: return .orange
        default: return .red
        }
    }

    private func openMainWindow() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && $0.contentView != nil }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
    }
}

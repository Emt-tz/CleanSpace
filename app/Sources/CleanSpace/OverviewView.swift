import SwiftUI

struct OverviewView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var monitor: Monitor
    @State private var showCleanSafeConfirm = false
    @State private var showRemainderActions = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header

                if let disk = monitor.bootDisk {
                    diskCard(disk)
                    storageBreakdownCard(disk)
                }

                if let mem = monitor.memory {
                    memoryCard(mem)
                }

                reclaimableCard

                if !state.categories.isEmpty {
                    categoryGrid
                }
            }
            .padding(CSSpacing.xl + 4)
            .padding(.bottom, state.selectedPaths.isEmpty ? 0 : 80)
        }
        .navigationTitle("Overview")
        .onAppear { state.loadStorageMap() }
        .confirmationDialog(
            "Clean \(state.safeItems.count) safe item(s) — \(formatBytes(state.safeSize))?",
            isPresented: $showCleanSafeConfirm,
            titleVisibility: .visible
        ) {
            Button("Clean Safe Items", role: .destructive) { state.cleanAllSafe() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes every Safe cache, log, trash and Xcode-junk item across all categories. These regenerate automatically. Caution/Risky items are not touched.")
        }
    }

    private var cleanSafeLabel: String {
        if state.isDeleting { return "Cleaning…" }
        if state.hasScanned && state.safeSize > 0 {
            return "Clean All Safe · \(formatBytes(state.safeSize))"
        }
        return "Clean All Safe"
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("CleanSpace")
                    .font(.largeTitle.bold())
                Text("Monitor and reclaim disk space — safely.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let freed = state.lastFreed, freed > 0 {
                Label("Freed \(formatBytes(freed))", systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color.green.opacity(0.12), in: Capsule())
            }
        }
    }

    private func diskCard(_ disk: DiskInfo) -> some View {
        CardView(padding: 18) {
            VStack(alignment: .leading, spacing: CSSpacing.lg - 2) {
                HStack {
                    Image(systemName: "internaldrive.fill").foregroundStyle(.blue)
                    Text(disk.name).csSectionHeader()
                    Spacer()
                    Text("\(Int(disk.usedFraction * 100))% used")
                        .csBody().foregroundStyle(.secondary)
                }
                DiskBar(disk: disk)
                HStack(spacing: CSSpacing.md) {
                    StatPill(title: "Used", value: formatBytes(disk.used))
                    StatPill(title: "Free", value: formatBytes(disk.free), tint: .green)
                    StatPill(title: "Total", value: formatBytes(disk.total))
                }
            }
        }
    }

    /// One row in the storage map: a measured bucket or the remainder.
    private struct SpaceRow: Identifiable {
        let id = UUID()
        let name: String
        let size: UInt64
        let color: Color
        let path: String?     // drill target in the Explorer; nil for the remainder
        let remainder: Bool
    }

    /// Cap on individual buckets shown before folding the smallest into a
    /// single summary row — keeps the card scannable even when the home
    /// directory has 80+ top-level entries.
    private static let maxVisibleBuckets = 12

    /// Build the storage-map rows: the biggest measured buckets, the smallest
    /// folded into one "N more locations" row, then the leftover remainder
    /// computed live from the disk's used bytes, so the rows always sum to
    /// used space regardless of when telemetry arrived.
    private func spaceRows(_ disk: DiskInfo) -> [SpaceRow] {
        let palette: [Color] = [.blue, .teal, .indigo, .purple, .pink, .cyan, .mint, .orange, .yellow, .red]
        let sortedBuckets = state.storage.buckets.sorted { $0.size > $1.size }
        var rows: [SpaceRow] = sortedBuckets.prefix(Self.maxVisibleBuckets).enumerated().map { i, b in
            SpaceRow(name: b.name, size: b.size, color: palette[i % palette.count],
                     path: b.path, remainder: false)
        }
        let folded = sortedBuckets.dropFirst(Self.maxVisibleBuckets)
        if !folded.isEmpty {
            let foldedSize = folded.reduce(0) { $0 + $1.size }
            rows.append(SpaceRow(name: "\(folded.count) more locations", size: foldedSize,
                                 color: .gray, path: nil, remainder: false))
        }
        let measured = state.storage.buckets.reduce(0) { $0 + $1.size }
        let remainder = disk.used > measured ? disk.used - measured : 0
        if remainder > 0 {
            rows.append(SpaceRow(name: "Other / system overhead", size: remainder,
                                 color: .gray, path: nil, remainder: true))
        }
        return rows.sorted { $0.size > $1.size }
    }

    private func storageBreakdownCard(_ disk: DiskInfo) -> some View {
        CardView(padding: 18) {
            VStack(alignment: .leading, spacing: CSSpacing.lg - 2) {
                HStack {
                    Image(systemName: "chart.bar.doc.horizontal").foregroundStyle(.teal)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Where your space went").csSectionHeader()
                        Text("\(formatBytes(disk.used)) used across everything below")
                            .csCaption()
                    }
                    if state.isMeasuringStorage {
                        ProgressView().controlSize(.small).padding(.leading, 4)
                    }
                    Spacer()
                    Button {
                        state.explore("/")
                        state.selection = CategoryID.explorer
                    } label: {
                        Label("Explore", systemImage: "chart.pie.fill").font(.callout)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .controlSize(.small)
                    .help("Open the Storage Explorer to drill into any folder, including system areas.")
                }

                if state.isMeasuringStorage && state.storage.buckets.isEmpty {
                    HStack(spacing: CSSpacing.sm) {
                        ProgressView().controlSize(.small)
                        Text("Measuring the whole disk — this can take a minute…")
                            .csBody().foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                } else {
                    let rows = spaceRows(disk)
                    let maxSize = max(rows.map(\.size).max() ?? 1, 1)
                    VStack(spacing: 9) {
                        ForEach(rows) { row in
                            storageRow(row, maxSize: maxSize)
                        }
                    }
                    Text("Every used byte is accounted for: your home folders, the major system areas, and the remainder (other accounts, snapshots, swap and purgeable space). Click a folder to drill in.")
                        .csCaption()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .confirmationDialog("Reclaim or reveal this space",
                            isPresented: $showRemainderActions, titleVisibility: .visible) {
            Button("Check Time Machine snapshots") {
                state.loadSnapshots()
                state.selection = CategoryID.snapshots
            }
            if !state.hasFullDiskAccess {
                Button("Grant Full Disk Access…") { state.openFullDiskAccessSettings() }
            }
            Button("Explore whole disk (measure as admin)") {
                state.explore("/")
                state.selection = CategoryID.explorer
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This space isn't held by one folder — it's APFS local snapshots, swap, purgeable space, other user accounts, and (with Full Disk Access off) protected system areas. Time Machine snapshots are usually the biggest reclaimable slice on a full disk.")
        }
    }

    @ViewBuilder
    private func storageRow(_ row: SpaceRow, maxSize: UInt64) -> some View {
        let content = HStack(spacing: 12) {
            Text(row.name)
                .font(.callout)
                .foregroundStyle(row.remainder ? .secondary : .primary)
                .lineLimit(1)
                .frame(width: 170, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.12))
                    Capsule().fill(row.color.gradient)
                        .frame(width: max(6, geo.size.width * (Double(row.size) / Double(maxSize))))
                }
            }
            .frame(height: 10)
            Text(formatBytes(row.size))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 76, alignment: .trailing)
            Image(systemName: row.remainder ? "ellipsis.circle" : (row.path != nil ? "chevron.right" : "circle.dashed"))
                .font(.caption2)
                .foregroundStyle(row.path != nil || row.remainder ? Color.secondary : Color.clear)
                .frame(width: 12)
        }

        if let path = row.path {
            Button {
                state.explore(path)
                state.selection = CategoryID.explorer
            } label: { content }
            .buttonStyle(.plain)
        } else if row.remainder {
            // The unattributed remainder: tapping offers the actions that can
            // actually shrink it, since no single folder holds this space.
            Button { showRemainderActions = true } label: { content }
                .buttonStyle(.plain)
                .help("Space we can't pin to one folder — APFS snapshots, swap, purgeable space and (with Full Disk Access off) protected system areas. Click to reclaim or reveal it.")
        } else {
            // Folded summary row for the smallest buckets — not individually
            // actionable, so no button/chevron affordance.
            content
                .help("The smallest locations, combined so the list stays scannable.")
        }
    }

    private func memoryCard(_ mem: MemoryInfo) -> some View {
        CardView(padding: 18) {
            VStack(alignment: .leading, spacing: CSSpacing.lg - 2) {
                HStack {
                    Image(systemName: "memorychip").foregroundStyle(.purple)
                    Text("Memory (RAM)").csSectionHeader()
                    Spacer()
                    Text("\(mem.pressure)% used")
                        .csBody().foregroundStyle(.secondary)
                }
                MemoryBar(memory: mem)
                HStack(spacing: CSSpacing.md) {
                    StatPill(title: "Used", value: formatBytes(mem.used))
                    StatPill(title: "Free", value: formatBytes(mem.free), tint: .green)
                    StatPill(title: "Total", value: formatBytes(mem.total))
                }
            }
        }
    }

    private var reclaimableCard: some View {
        CardView(padding: CSSpacing.xl - 4, background: Color.blue.opacity(0.06)) {
            HStack(spacing: CSSpacing.xl - 4) {
                VStack(alignment: .leading, spacing: CSSpacing.xs) {
                    Text("Reclaimable")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text(state.hasScanned ? formatBytes(state.totalReclaimable) : "—")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundStyle(.blue)
                    if state.isScanning {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(state.scanStatus.isEmpty ? "Scanning…" : state.scanStatus)
                                .csCaption()
                            if state.scanTotal > 0 {
                                ProgressView(value: Double(state.scanDone), total: Double(state.scanTotal))
                                    .progressViewStyle(.linear)
                                    .frame(width: 240)
                            }
                        }
                    } else {
                        Text(state.hasScanned
                             ? "across \(state.categories.count) categories"
                             : "Run a scan to see what can be cleaned")
                            .csCaption()
                    }
                }
                Spacer()
                VStack(spacing: CSSpacing.sm + 2) {
                    Button {
                        state.scanAll()
                    } label: {
                        Label(state.isScanning ? "Scanning…" : "Scan Now", systemImage: "magnifyingglass")
                            .frame(width: 180)
                    }
                    .controlSize(.large)
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(state.isScanning)

                    Button {
                        showCleanSafeConfirm = true
                    } label: {
                        Label(cleanSafeLabel, systemImage: "checkmark.shield.fill")
                            .frame(width: 180)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .disabled(!state.hasScanned || state.isScanning || state.isDeleting || state.safeItems.isEmpty)
                }
            }
        }
    }

    private var categoryGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: CSSpacing.lg - 2)], spacing: CSSpacing.lg - 2) {
            ForEach(state.categories) { cat in
                Button {
                    state.selection = cat.id
                } label: {
                    VStack(alignment: .leading, spacing: CSSpacing.sm) {
                        HStack {
                            Image(systemName: cat.icon).foregroundStyle(cat.safety.color)
                            Spacer()
                            SafetyBadge(safety: cat.safety)
                        }
                        Text(cat.name).csSectionHeader().foregroundStyle(.primary)
                        Text(formatBytes(cat.currentSize))
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text("\(cat.items.count) items")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(CSSpacing.lg - 2)
                    .background(CSColor.card, in: RoundedRectangle(cornerRadius: CSRadius.md))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

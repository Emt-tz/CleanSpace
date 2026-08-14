import SwiftUI

/// Small colored capsule showing an item's safety level.
struct SafetyBadge: View {
    let safety: Safety
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: safety.icon).font(.system(size: 9, weight: .bold))
            Text(safety.label).font(.system(size: 10, weight: .semibold))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(safety.color.opacity(0.16), in: Capsule())
        .foregroundStyle(safety.color)
    }
}

/// Horizontal disk-usage bar with used/free segmentation.
struct DiskBar: View {
    let disk: DiskInfo
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.secondary.opacity(0.15))
                RoundedRectangle(cornerRadius: 6)
                    .fill(barColor.gradient)
                    .frame(width: max(6, geo.size.width * disk.usedFraction))
            }
        }
        .frame(height: 12)
    }

    private var barColor: Color {
        switch disk.usedFraction {
        case ..<0.7: return .blue
        case ..<0.9: return .orange
        default: return .red
        }
    }
}

/// Warning bar shown when the app lacks Full Disk Access, with a one-click
/// button that deep-links to the correct System Settings pane.
struct FDABanner: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.title3)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("Full Disk Access is off")
                    .font(.subheadline.weight(.semibold))
                Text("System and protected folders show “No access”. Grant access to measure and clean them, then reopen CleanSpace.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Recheck") { state.checkFullDiskAccess() }
                .buttonStyle(.bordered)
            Button("Grant Access") { state.openFullDiskAccessSettings() }
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.12))
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// Horizontal memory-usage bar.
struct MemoryBar: View {
    let memory: MemoryInfo
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.secondary.opacity(0.15))
                RoundedRectangle(cornerRadius: 6)
                    .fill(barColor.gradient)
                    .frame(width: max(6, geo.size.width * memory.usedFraction))
            }
        }
        .frame(height: 10)
    }

    private var barColor: Color {
        switch memory.usedFraction {
        case ..<0.7: return .green
        case ..<0.9: return .orange
        default: return .red
        }
    }
}

/// A filled line graph of recent values (e.g. network throughput over time).
struct Sparkline: View {
    let values: [Double]
    var color: Color = .green

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let maxV = max(values.max() ?? 1, 1)
            let n = values.count
            let points: [CGPoint] = values.enumerated().map { i, v in
                let x = n <= 1 ? 0 : w * CGFloat(i) / CGFloat(n - 1)
                let y = h * (1 - CGFloat(v / maxV))
                return CGPoint(x: x, y: y)
            }

            ZStack {
                if points.count > 1 {
                    // Soft area fill under the line.
                    Path { p in
                        p.move(to: CGPoint(x: points[0].x, y: h))
                        for pt in points { p.addLine(to: pt) }
                        p.addLine(to: CGPoint(x: points[points.count - 1].x, y: h))
                        p.closeSubpath()
                    }
                    .fill(color.opacity(0.18))

                    // The line itself.
                    Path { p in
                        p.move(to: points[0])
                        for pt in points.dropFirst() { p.addLine(to: pt) }
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                } else {
                    Rectangle().fill(Color.secondary.opacity(0.08))
                }
            }
        }
    }
}

/// A labeled statistic pill used in the overview header.
struct StatPill: View {
    let title: String
    let value: String
    var tint: Color = .primary
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}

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

/// A reusable card container: card background, rounded corners, standard padding.
struct CardView<Content: View>: View {
    var padding: CGFloat = CSSpacing.md
    var radius: CGFloat = CSRadius.lg
    var background: Color = CSColor.card
    var bordered: Bool = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(background, in: RoundedRectangle(cornerRadius: radius))
            .overlay {
                if bordered {
                    RoundedRectangle(cornerRadius: radius)
                        .stroke(CSColor.cardBorder, lineWidth: 1)
                }
            }
    }
}

/// Prominent, filled call-to-action style built on the accent color.
struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = CSColor.accent
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, CSSpacing.md)
            .padding(.vertical, CSSpacing.sm)
            .background(tint.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: CSRadius.sm))
            .foregroundStyle(.white)
    }
}

/// Lightweight outlined style for secondary actions.
struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = CSColor.accent
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, CSSpacing.md)
            .padding(.vertical, CSSpacing.sm)
            .background(tint.opacity(configuration.isPressed ? 0.16 : 0.08), in: RoundedRectangle(cornerRadius: CSRadius.sm))
            .foregroundStyle(tint)
    }
}

/// Shared rendering for horizontal usage bars (disk, memory, etc).
private struct UsageBarCore: View {
    let fraction: Double
    let goodColor: Color
    var height: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: height / 2)
                    .fill(Color.secondary.opacity(0.15))
                RoundedRectangle(cornerRadius: height / 2)
                    .fill(barColor.gradient)
                    .frame(width: max(height / 2, geo.size.width * fraction))
            }
        }
        .frame(height: height)
    }

    private var barColor: Color {
        CSColor.usageColor(fraction: fraction, goodColor: goodColor)
    }
}

/// Generic horizontal usage bar with a configurable "good" color, used for
/// disk, memory or any other bounded-fraction metric.
struct UsageBar: View {
    let fraction: Double
    var labelPrimary: String? = nil
    var labelSecondary: String? = nil
    var goodColor: Color = .blue
    var height: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: CSSpacing.xs) {
            if labelPrimary != nil || labelSecondary != nil {
                HStack {
                    if let labelPrimary { Text(labelPrimary).csBody() }
                    Spacer()
                    if let labelSecondary { Text(labelSecondary).csCaption() }
                }
            }
            UsageBarCore(fraction: fraction, goodColor: goodColor, height: height)
        }
    }
}

/// Horizontal disk-usage bar with used/free segmentation. Kept as a thin
/// wrapper around `UsageBar` so existing call sites don't need to change.
struct DiskBar: View {
    let disk: DiskInfo
    var body: some View {
        UsageBar(fraction: disk.usedFraction, goodColor: .blue, height: 12)
    }
}

/// Warning bar shown when the app lacks Full Disk Access, with a one-click
/// button that deep-links to the correct System Settings pane.
struct FDABanner: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        HStack(spacing: CSSpacing.md) {
            Image(systemName: "lock.shield.fill")
                .font(.title3)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("Full Disk Access is off")
                    .font(.subheadline.weight(.semibold))
                Text("System and protected folders show “No access”. Grant access to measure and clean them, then reopen CleanSpace.")
                    .csCaption()
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Recheck") { state.checkFullDiskAccess() }
                .buttonStyle(SecondaryButtonStyle())
            Button("Grant Access") { state.openFullDiskAccessSettings() }
                .buttonStyle(PrimaryButtonStyle(tint: .orange))
        }
        .padding(.horizontal, CSSpacing.lg)
        .padding(.vertical, CSSpacing.sm + 2)
        .background(Color.orange.opacity(0.12))
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// Horizontal memory-usage bar. Kept as a thin wrapper around `UsageBar`.
struct MemoryBar: View {
    let memory: MemoryInfo
    var body: some View {
        UsageBar(fraction: memory.usedFraction, goodColor: .green, height: 10)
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
                .csCaption()
            Text(value)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(CSSpacing.md)
        .background(CSColor.cardStrong, in: RoundedRectangle(cornerRadius: CSRadius.sm + 2))
    }
}

/// A row representing one scannable item (used in category detail lists).
/// Restyled with SafetyBadge + design tokens, consistent row height and
/// middle-truncated long paths.
struct ItemRow: View {
    let item: ScanItem
    let isSelected: Bool
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: CSSpacing.md) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.5))
                .onTapGesture(perform: onToggle)

            Image(systemName: item.isDir ? "folder.fill" : "doc.fill")
                .foregroundStyle(.secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).lineLimit(1)
                Text(item.path)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let reason = item.reason, !reason.isEmpty {
                    Text(reason)
                        .font(.caption2)
                        .foregroundStyle(item.safety.color)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Spacer()
            SafetyBadge(safety: item.safety)
            Text(formatBytes(item.size))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .trailing)
        }
        .frame(minHeight: 28)
        .padding(.vertical, CSSpacing.xs - 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: onToggle)
    }
}

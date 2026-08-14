import SwiftUI

/// Centralized design tokens for CleanSpace. All new UI should reach for these
/// rather than ad hoc colors, spacing, radii or fonts, so the app reads as one
/// consistent system and stays easy to re-theme.
enum CSColor {
    /// Main window/page background.
    static let background = Color(nsColor: .windowBackgroundColor)
    /// Card / grouped-content background. System-derived so light/dark mode
    /// keep working automatically.
    static let card = Color.secondary.opacity(0.06)
    /// Slightly stronger card background for emphasis (e.g. hero cards).
    static let cardStrong = Color.secondary.opacity(0.08)
    /// Hairline border for cards that need one.
    static let cardBorder = Color.secondary.opacity(0.15)
    /// App accent color.
    static let accent = Color.accentColor

    /// Safety-status color mapping shared by `Safety` and any bar/badge that
    /// needs a safe/caution/risky color without depending on Models.swift.
    static func safetyColor(_ safety: Safety) -> Color {
        switch safety {
        case .safe: return .green
        case .caution: return .orange
        case .risky: return .red
        }
    }

    /// Generic threshold coloring used by usage bars (disk, memory, etc).
    /// `goodColor` is the color shown below the first threshold.
    static func usageColor(fraction: Double, goodColor: Color) -> Color {
        switch fraction {
        case ..<0.7: return goodColor
        case ..<0.9: return .orange
        default: return .red
        }
    }
}

enum CSSpacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 24
}

enum CSRadius {
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
}

// MARK: - Typography

extension View {
    /// Large page/screen title (e.g. "CleanSpace", section detail titles).
    func csTitle() -> some View {
        self.font(.title2.bold())
    }

    /// Section header within a card or list (e.g. "Where your space went").
    func csSectionHeader() -> some View {
        self.font(.headline)
    }

    /// Standard body text.
    func csBody() -> some View {
        self.font(.callout)
    }

    /// Secondary/caption text.
    func csCaption() -> some View {
        self.font(.caption).foregroundStyle(.secondary)
    }
}

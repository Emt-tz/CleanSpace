import Foundation
import SwiftUI

/// Safety classification mirrored from the Rust core.
enum Safety: String, Codable {
    case safe
    case caution
    case risky

    var label: String {
        switch self {
        case .safe: return "Safe"
        case .caution: return "Caution"
        case .risky: return "Risky"
        }
    }

    var color: Color {
        switch self {
        case .safe: return .green
        case .caution: return .orange
        case .risky: return .red
        }
    }

    var icon: String {
        switch self {
        case .safe: return "checkmark.shield.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .risky: return "exclamationmark.octagon.fill"
        }
    }
}

/// A single scannable / deletable entry.
struct ScanItem: Codable, Identifiable, Hashable {
    let path: String
    let name: String
    var size: UInt64
    let isDir: Bool
    let safety: Safety
    let category: String
    var denied: Bool?
    /// Short, human-readable "what happens if you delete this" explanation,
    /// generated locally in the Rust core (no network, no LLM).
    var reason: String?

    var id: String { path }
}

/// One cleanable category and its scanned contents.
struct CategoryResult: Codable, Identifiable {
    let id: String
    let name: String
    let description: String
    let icon: String
    let safety: Safety
    let totalSize: UInt64
    let needsPermission: Bool
    var items: [ScanItem]

    /// Live size based on the items still present (updates after deletion).
    var currentSize: UInt64 { items.reduce(0) { $0 + $1.size } }
}

/// Lightweight category metadata (no scan performed yet).
struct CategoryMeta: Codable, Identifiable {
    let id: String
    let name: String
    let description: String
    let icon: String
    let safety: Safety
    let needsPermission: Bool
}

/// Filesystem usage for one mounted volume.
struct DiskInfo: Codable, Identifiable {
    let mount: String
    let name: String
    let total: UInt64
    let free: UInt64
    let used: UInt64

    var id: String { mount }
    var usedFraction: Double {
        total == 0 ? 0 : Double(used) / Double(total)
    }
}

/// Physical memory usage.
struct MemoryInfo: Codable {
    let total: UInt64
    let used: UInt64
    let free: UInt64
    let pressure: UInt32

    var usedFraction: Double {
        total == 0 ? 0 : Double(used) / Double(total)
    }
}

/// A process's network usage over the last sampling interval (~1s).
struct NetProc: Codable, Identifiable {
    let name: String
    let bytesIn: UInt64
    let bytesOut: UInt64
    let total: UInt64
    var id: String { name }
}

/// An APFS local Time Machine snapshot.
struct Snapshot: Codable, Identifiable {
    let name: String
    let timestamp: String
    let date: String
    var id: String { timestamp }
}

/// Whole-volume storage accounting for the Overview. `buckets` are the user's
/// home folders plus major system areas; `unattributed` is everything left over
/// (other accounts, snapshots, swap, purgeable, root-only folders) so that
/// `measured + unattributed == diskUsed`.
struct StorageMap: Codable {
    var diskUsed: UInt64 = 0
    var diskFree: UInt64 = 0
    var diskTotal: UInt64 = 0
    var measured: UInt64 = 0
    var unattributed: UInt64 = 0
    var buckets: [ScanItem] = []
}

/// Result of a batch scan.
struct ScanResult: Codable {
    let categories: [CategoryResult]
    let totalReclaimable: UInt64
    let errors: [String]
}

/// A single failed deletion.
struct DeleteError: Codable, Identifiable {
    let path: String
    let error: String
    var id: String { path }
}

/// Outcome of a delete request.
struct DeleteResult: Codable {
    let freed: UInt64
    let deleted: [String]
    let failed: [DeleteError]
}

/// A set of byte-for-byte identical files.
struct DupGroup: Codable, Identifiable {
    let hash: String
    let size: UInt64
    let wasted: UInt64
    let count: Int
    let files: [String]

    var id: String { "\(hash)-\(size)" }
    /// Copies safe to delete (everything except the one we keep).
    var removable: [String] { Array(files.dropFirst()) }
    var keeper: String { files.first ?? "" }
}

/// Result of the strict-guard filter used before privileged deletion.
struct FilterResult: Codable {
    let allowed: [String]
    let refused: [DeleteError]
}

enum CategoryID {
    static let duplicates = "duplicates"
    static let largeFiles = "large_files"
    static let systemCaches = "system_caches"
    static let systemLogs = "system_logs"
    static let applications = "applications"
    static let explorer = "__explorer__"
    static let network = "__network__"
    static let snapshots = "__snapshots__"

    /// Categories whose items are individual user files (file-level guard).
    static let fileLevel: Set<String> = [duplicates, largeFiles]
    /// Categories that typically require admin/Full Disk Access.
    static let adminLevel: Set<String> = [systemCaches, systemLogs]
}

/// Human-readable byte formatting.
func formatBytes(_ bytes: UInt64) -> String {
    let fmt = ByteCountFormatter()
    fmt.countStyle = .file
    fmt.allowedUnits = [.useGB, .useMB, .useKB]
    return fmt.string(fromByteCount: Int64(bytes))
}

/// Compact transfer-rate formatting for the menu bar, e.g. "1.2M", "512K".
func shortRate(_ bytesPerSec: UInt64) -> String {
    let d = Double(bytesPerSec)
    if d >= 1_000_000_000 { return String(format: "%.1fG", d / 1e9) }
    if d >= 1_000_000 { return String(format: "%.1fM", d / 1e6) }
    if d >= 1_000 { return String(format: "%.0fK", d / 1e3) }
    return "\(bytesPerSec)B"
}

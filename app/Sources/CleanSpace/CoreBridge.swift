import Foundation
import CCleanSpaceCore

/// Thin, memory-safe wrapper over the Rust C ABI. Every call copies the
/// returned JSON into Swift and immediately frees the Rust allocation.
enum Core {
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    /// Copy a Rust-owned C string into `Data`, then free it.
    private static func take(_ ptr: UnsafeMutablePointer<CChar>?) -> Data {
        guard let ptr else { return Data() }
        defer { cs_free_string(ptr) }
        return Data(bytes: ptr, count: strlen(ptr))
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ data: Data) -> T? {
        guard !data.isEmpty else { return nil }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            NSLog("CleanSpace decode error for \(T.self): \(error)")
            return nil
        }
    }

    // MARK: - Public API

    static func disks() -> [DiskInfo] {
        decode([DiskInfo].self, take(cs_disk_summary())) ?? []
    }

    static func categories() -> [CategoryMeta] {
        decode([CategoryMeta].self, take(cs_categories())) ?? []
    }

    static func scan(categoryID: String) -> CategoryResult? {
        categoryID.withCString { c in
            decode(CategoryResult.self, take(cs_scan_category(c)))
        }
    }

    static func scanAll() -> ScanResult? {
        decode(ScanResult.self, take(cs_scan_all()))
    }

    private static func requestJSON(_ paths: [String], sizes: [UInt64]? = nil) -> String? {
        var body: [String: Any] = ["paths": paths]
        if let sizes { body["sizes"] = sizes }
        guard
            let json = try? JSONSerialization.data(withJSONObject: body),
            let str = String(data: json, encoding: .utf8)
        else { return nil }
        return str
    }

    /// - Parameter sizes: sizes already known from the scan that produced
    ///   `paths`, same order — lets the Rust side skip re-walking each
    ///   directory just to report bytes freed. Omit when sizes aren't known
    ///   up front; the core falls back to measuring them itself.
    static func delete(paths: [String], sizes: [UInt64]? = nil) -> DeleteResult {
        guard let str = requestJSON(paths, sizes: sizes) else {
            return DeleteResult(freed: 0, deleted: [], failed: [])
        }
        let data = str.withCString { take(cs_delete($0)) }
        return decode(DeleteResult.self, data) ?? DeleteResult(freed: 0, deleted: [], failed: [])
    }

    /// Delete individual user files (large files / duplicates).
    static func deleteFiles(paths: [String], sizes: [UInt64]? = nil) -> DeleteResult {
        guard let str = requestJSON(paths, sizes: sizes) else {
            return DeleteResult(freed: 0, deleted: [], failed: [])
        }
        let data = str.withCString { take(cs_delete_files($0)) }
        return decode(DeleteResult.self, data) ?? DeleteResult(freed: 0, deleted: [], failed: [])
    }

    /// Validate paths through the strict guard without deleting.
    static func filterDeletable(paths: [String]) -> FilterResult {
        guard let str = requestJSON(paths) else {
            return FilterResult(allowed: [], refused: [])
        }
        let data = str.withCString { take(cs_filter_deletable($0)) }
        return decode(FilterResult.self, data) ?? FilterResult(allowed: [], refused: [])
    }

    static func findDuplicates() -> [DupGroup] {
        decode([DupGroup].self, take(cs_find_duplicates())) ?? []
    }

    /// Immediate-children size breakdown of any directory (Storage Explorer).
    static func dirBreakdown(path: String) -> [ScanItem] {
        path.withCString { decode([ScanItem].self, take(cs_dir_breakdown($0))) ?? [] }
    }

    /// Recursive on-disk size of one directory, pruning firmlinked mounts (so
    /// `/System` doesn't re-count the data volume). Used to stream the Overview
    /// storage-map buckets. Call off the main thread.
    static func entrySizePruned(path: String) -> (size: UInt64, denied: Bool) {
        struct ES: Codable { let size: UInt64; let denied: Bool }
        let data = path.withCString { take(cs_entry_size_pruned($0)) }
        if let e = decode(ES.self, data) { return (e.size, e.denied) }
        return (0, false)
    }

    /// Cheap immediate-children listing (files sized, dirs at 0).
    static func listDir(path: String) -> [ScanItem] {
        path.withCString { decode([ScanItem].self, take(cs_list_dir($0))) ?? [] }
    }

    /// Recursive size of a single path, plus whether it was unreadable.
    static func entrySize(path: String) -> (size: UInt64, denied: Bool) {
        struct ES: Codable { let size: UInt64; let denied: Bool }
        let data = path.withCString { take(cs_entry_size($0)) }
        if let e = decode(ES.self, data) { return (e.size, e.denied) }
        return (0, false)
    }

    /// Whether this process currently has Full Disk Access.
    static func hasFullDiskAccess() -> Bool {
        let data = take(cs_has_full_disk_access())
        return (String(data: data, encoding: .utf8) ?? "false").contains("true")
    }

    /// Current physical memory usage.
    static func memoryInfo() -> MemoryInfo? {
        decode(MemoryInfo.self, take(cs_memory_info()))
    }

    /// Per-process network usage over ~1s (blocks ~2s while sampling).
    static func networkUsage() -> [NetProc] {
        decode([NetProc].self, take(cs_network_usage())) ?? []
    }

    /// APFS local Time Machine snapshots.
    static func listSnapshots() -> [Snapshot] {
        decode([Snapshot].self, take(cs_list_snapshots())) ?? []
    }

    /// Uninstall apps: trash each and remove leftovers.
    static func uninstallApps(paths: [String]) -> DeleteResult {
        guard let str = requestJSON(paths) else {
            return DeleteResult(freed: 0, deleted: [], failed: [])
        }
        let data = str.withCString { take(cs_uninstall_apps($0)) }
        return decode(DeleteResult.self, data) ?? DeleteResult(freed: 0, deleted: [], failed: [])
    }
}

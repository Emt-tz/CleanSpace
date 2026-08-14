import Foundation
import SwiftUI
import AppKit

/// Central observable state for the whole app. All mutation happens on the main
/// actor; heavy scanning/deletion is dispatched to background tasks.
@MainActor
final class AppState: ObservableObject {
    @Published var categories: [CategoryResult] = []
    @Published var selection: String = SidebarID.overview

    /// Paths the user has ticked for removal, across all categories.
    @Published var selectedPaths: Set<String> = []

    @Published var isScanning = false
    @Published var scanStatus = ""
    @Published var hasScanned = false
    @Published var scanDone = 0
    @Published var scanTotal = 0

    @Published var isDeleting = false
    @Published var lastFreed: UInt64?
    @Published var deleteFailures: [DeleteError] = []
    @Published var showDeleteFailures = false

    @Published var duplicateGroups: [DupGroup] = []
    @Published var isScanningDuplicates = false
    @Published var duplicatesScanned = false

    @Published var explorerPath: String = "/"
    @Published var explorerItems: [ScanItem] = []
    @Published var isExploring = false
    @Published var explorerPending: Set<String> = []
    private var explorerStack: [String] = []
    private var exploreToken = 0

    @Published var hasFullDiskAccess = true
    @Published var isMeasuringAdmin = false

    /// Whole-volume storage map (home folders + system areas + remainder) shown
    /// on the Overview so every used byte is accounted for, not just cleanable
    /// junk.
    @Published var storage = StorageMap()
    @Published var isMeasuringStorage = false
    @Published var hasMeasuredStorage = false

    @Published var snapshots: [Snapshot] = []
    @Published var isLoadingSnapshots = false
    @Published var isDeletingSnapshots = false
    @Published var snapshotMessage: String?

    enum SidebarID {
        static let overview = "__overview__"
    }

    init() {
        checkFullDiskAccess()
    }

    /// Telemetry (disk/RAM/network) lives in `Monitor` so its frequent updates
    /// don't re-render the scan UI.
    private var monitor: Monitor { Monitor.shared }

    // MARK: - Full Disk Access

    func checkFullDiskAccess() {
        Task.detached(priority: .userInitiated) {
            let ok = Core.hasFullDiskAccess()
            await MainActor.run { self.hasFullDiskAccess = ok }
        }
    }

    /// Deep-link straight to System Settings ▸ Privacy & Security ▸ Full Disk Access.
    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Scanning

    /// Live reclaimable total. Uses each category's `currentSize` (recomputed
    /// from the items still present) so it shrinks after a clean instead of
    /// staying frozen at the original `totalSize`.
    var totalReclaimable: UInt64 {
        categories.reduce(0) { $0 + $1.currentSize }
    }

    /// Scan every category concurrently. Results stream into the UI as each
    /// finishes, so fast categories appear in ~1s while slower ones (dev junk,
    /// applications) fill in — total wall time ≈ the single slowest category.
    func scanAll() {
        guard !isScanning else { return }
        isScanning = true
        hasScanned = false
        categories = []
        selectedPaths = []
        lastFreed = nil
        scanDone = 0
        scanTotal = 0

        Task {
            let metas = await Task.detached { Core.categories() }.value
            let total = metas.count
            self.scanTotal = total

            // Scan one category at a time. Each is fast on its own; running all
            // 12 filesystem walks at once starves the shared walker thread pool
            // and can hang, so sequential is both reliable and plenty quick.
            for (i, meta) in metas.enumerated() {
                self.scanStatus = "Scanning \(meta.name)… (\(i + 1)/\(total))"
                let result = await Task.detached { Core.scan(categoryID: meta.id) }.value
                self.scanDone = i + 1
                if let result {
                    self.categories.append(result)
                }
            }

            // Re-attach a previously computed duplicates category, if any.
            if !self.duplicateGroups.isEmpty {
                self.installDuplicatesCategory(self.duplicateGroups)
            }
            self.scanStatus = ""
            self.isScanning = false
            self.hasScanned = true
            self.monitor.refreshDisks()
        }
    }

    func category(_ id: String) -> CategoryResult? {
        categories.first { $0.id == id }
    }

    // MARK: - Storage map (Overview)

    /// Major boot-volume areas outside the user's home. Each is a disjoint
    /// top-level tree, so nothing is double-counted.
    private static let systemAreas: [(name: String, path: String, safety: Safety)] = [
        ("Applications", "/Applications", .caution),
        ("macOS System", "/System", .risky),
        ("System Library", "/Library", .caution),
        ("System Data (var, logs, caches)", "/private", .risky),
    ]

    /// Measure the whole boot volume so the Overview shows where every used byte
    /// went. Buckets (home folders + system areas) are sized concurrently and
    /// stream in as each finishes; the leftover is reported as an explicit
    /// remainder so `measured + unattributed == diskUsed`.
    func loadStorageMap(force: Bool = false) {
        guard !isMeasuringStorage, force || !hasMeasuredStorage else { return }
        isMeasuringStorage = true

        let disk = monitor.bootDisk
        storage = StorageMap(diskUsed: disk?.used ?? 0,
                             diskFree: disk?.free ?? 0,
                             diskTotal: disk?.total ?? 0)

        // Seed the fixed system areas immediately (no disk access needed) so the
        // card and the actionable remainder row show at once — the remainder
        // starts at ~all-used and shrinks as buckets fill in. The home folders
        // stream in after the (potentially slow) top-level listing returns.
        storage.buckets = AppState.systemAreas.map {
            ScanItem(path: $0.path, name: $0.name, size: 0, isDir: true,
                     safety: $0.safety, category: "storage_map", denied: false)
        }
        recomputeUnattributed()

        let home = NSHomeDirectory()
        Task {
            let kids = await Task.detached { Core.listDir(path: home) }.value
            let homeFiles = kids.filter { !$0.isDir }
            let homeDirs = kids.filter { $0.isDir && !($0.denied ?? false) }
            self.storage.buckets.append(contentsOf: homeFiles)
            self.storage.buckets.append(contentsOf: homeDirs)
            self.storage.buckets.sort { $0.size > $1.size }
            self.recomputeUnattributed()
            // Size both the home dirs and the system areas concurrently.
            let paths = homeDirs.map(\.path) + AppState.systemAreas.map(\.path)
            self.streamStorageSizes(paths: paths)
        }
    }

    /// Size each storage bucket concurrently (max 4 at once), folding results in
    /// as they arrive and keeping the biggest on top.
    private func streamStorageSizes(paths: [String]) {
        guard !paths.isEmpty else {
            isMeasuringStorage = false
            hasMeasuredStorage = true
            return
        }
        Task {
            await withTaskGroup(of: (String, UInt64, Bool).self) { group in
                var iterator = paths.makeIterator()
                let limit = 4
                func addNext() {
                    if let p = iterator.next() {
                        group.addTask {
                            let r = await Task.detached { Core.entrySizePruned(path: p) }.value
                            return (p, r.size, r.denied)
                        }
                    }
                }
                for _ in 0..<limit { addNext() }
                while let (p, size, denied) = await group.next() {
                    if let idx = self.storage.buckets.firstIndex(where: { $0.path == p }) {
                        self.storage.buckets[idx].size = size
                        self.storage.buckets[idx].denied = denied
                    }
                    self.storage.buckets.sort { $0.size > $1.size }
                    self.recomputeUnattributed()
                    addNext()
                }
            }
            self.isMeasuringStorage = false
            self.hasMeasuredStorage = true
        }
    }

    /// Keep `measured` and the leftover `unattributed` in sync with the buckets.
    /// Re-reads the live disk figures each time so a cold launch (where
    /// `bootDisk` was momentarily nil when measuring began) still gets a correct
    /// remainder once telemetry arrives, instead of locking in a zero.
    private func recomputeUnattributed() {
        if let disk = monitor.bootDisk {
            storage.diskUsed = disk.used
            storage.diskFree = disk.free
            storage.diskTotal = disk.total
        }
        let measured = storage.buckets.reduce(0) { $0 + $1.size }
        storage.measured = measured
        storage.unattributed = storage.diskUsed > measured ? storage.diskUsed - measured : 0
    }

    // MARK: - Duplicate detection

    func scanDuplicates() {
        guard !isScanningDuplicates else { return }
        isScanningDuplicates = true
        duplicatesScanned = false

        Task {
            let groups = await Task.detached { Core.findDuplicates() }.value
            self.duplicateGroups = groups
            self.installDuplicatesCategory(groups)
            self.isScanningDuplicates = false
            self.duplicatesScanned = true
        }
    }

    /// Turn duplicate groups into a normal category so the existing selection
    /// and cleaning machinery works. Items are the removable copies (all but
    /// one per group).
    private func installDuplicatesCategory(_ groups: [DupGroup]) {
        var items: [ScanItem] = []
        for g in groups {
            for path in g.removable {
                items.append(ScanItem(
                    path: path,
                    name: (path as NSString).lastPathComponent,
                    size: g.size,
                    isDir: false,
                    safety: .caution,
                    category: CategoryID.duplicates,
                    denied: false
                ))
            }
        }
        let total = items.reduce(0) { $0 + $1.size }
        let cat = CategoryResult(
            id: CategoryID.duplicates,
            name: "Duplicates",
            description: "Byte-for-byte identical files. One copy of each is kept.",
            icon: "doc.on.doc.fill",
            safety: .caution,
            totalSize: total,
            needsPermission: false,
            items: items
        )
        categories.removeAll { $0.id == CategoryID.duplicates }
        if !items.isEmpty {
            categories.append(cat)
        }
    }

    // MARK: - Selection

    func isSelected(_ path: String) -> Bool { selectedPaths.contains(path) }

    func toggle(_ item: ScanItem) { togglePath(item.path) }

    func togglePath(_ path: String) {
        if selectedPaths.contains(path) {
            selectedPaths.remove(path)
        } else {
            selectedPaths.insert(path)
        }
    }

    /// Select every removable duplicate copy (keeps one per group).
    func selectAllDuplicates() {
        for g in duplicateGroups {
            for p in g.removable { selectedPaths.insert(p) }
        }
    }

    var duplicatesWasted: UInt64 {
        duplicateGroups.reduce(0) { $0 + $1.wasted }
    }

    /// Select every item in a category (optionally only the ones matching a
    /// maximum risk level).
    func selectAll(in category: CategoryResult, upTo maxRisk: Safety? = nil) {
        for item in category.items where risk(item.safety, atMost: maxRisk) {
            selectedPaths.insert(item.path)
        }
    }

    func deselectAll(in category: CategoryResult) {
        for item in category.items {
            selectedPaths.remove(item.path)
        }
    }

    private func risk(_ s: Safety, atMost max: Safety?) -> Bool {
        guard let max else { return true }
        let order: [Safety] = [.safe, .caution, .risky]
        return (order.firstIndex(of: s) ?? 2) <= (order.firstIndex(of: max) ?? 2)
    }

    /// One-click: select all `safe` items across every category.
    func selectAllSafe() {
        for cat in categories {
            for item in cat.items where item.safety == .safe {
                selectedPaths.insert(item.path)
            }
        }
    }

    /// Every `safe` item across all categories (caches, logs, trash, Xcode junk).
    var safeItems: [ScanItem] {
        categories.flatMap { $0.items }.filter { $0.safety == .safe }
    }

    var safeSize: UInt64 { safeItems.reduce(0) { $0 + $1.size } }

    /// Select every safe item and immediately clean it (used by "Clean All Safe").
    func cleanAllSafe() {
        selectAllSafe()
        cleanSelected()
    }

    var selectedItems: [ScanItem] {
        categories.flatMap { $0.items }.filter { selectedPaths.contains($0.path) }
    }

    var selectedSize: UInt64 {
        selectedItems.reduce(0) { $0 + $1.size }
    }

    var selectedContainsRisky: Bool {
        selectedItems.contains { $0.safety != .safe }
    }

    /// True when the selection includes items that live in system locations and
    /// will likely need admin rights to remove.
    var selectedNeedsAdmin: Bool {
        selectedItems.contains { CategoryID.adminLevel.contains($0.category) }
    }

    // MARK: - Deletion

    /// Route each selected item to the correct engine: individual user files
    /// (large files / duplicates) use the file-level guard; everything else
    /// uses the strict root guard.
    func cleanSelected() {
        guard !isDeleting, !selectedPaths.isEmpty else { return }
        isDeleting = true

        let items = selectedItems
        let fileItems = items.filter { CategoryID.fileLevel.contains($0.category) }
        let bulkItems = items.filter { !CategoryID.fileLevel.contains($0.category) }
        let filePaths = fileItems.map(\.path)
        let fileSizes = fileItems.map(\.size)
        let bulkPaths = bulkItems.map(\.path)
        let bulkSizes = bulkItems.map(\.size)

        Task {
            let combined = await Task.detached { () -> DeleteResult in
                var freed: UInt64 = 0
                var deleted: [String] = []
                var failed: [DeleteError] = []
                if !bulkPaths.isEmpty {
                    let r = Core.delete(paths: bulkPaths, sizes: bulkSizes)
                    freed += r.freed; deleted += r.deleted; failed += r.failed
                }
                if !filePaths.isEmpty {
                    let r = Core.deleteFiles(paths: filePaths, sizes: fileSizes)
                    freed += r.freed; deleted += r.deleted; failed += r.failed
                }
                return DeleteResult(freed: freed, deleted: deleted, failed: failed)
            }.value
            self.applyDeletion(combined)
        }
    }

    /// Remove system-owned items with administrator privileges (prompts for a
    /// password). Paths are re-validated by the strict guard first.
    func cleanSelectedWithAdmin() {
        guard !isDeleting, !selectedPaths.isEmpty else { return }
        isDeleting = true

        let items = selectedItems
        let paths = items.map(\.path)
        let sizeByPath = Dictionary(items.map { ($0.path, $0.size) }, uniquingKeysWith: { a, _ in a })

        Task {
            let result = await Task.detached { () -> DeleteResult in
                let filtered = Core.filterDeletable(paths: paths)
                let outcome = AdminCleaner.delete(paths: filtered.allowed)
                var failed = filtered.refused
                var freed: UInt64 = 0
                var deleted: [String] = []
                switch outcome {
                case .success(let removed):
                    deleted = removed
                    freed = removed.reduce(0) { $0 + (sizeByPath[$1] ?? 0) }
                case .failure(let message):
                    failed += filtered.allowed.map { DeleteError(path: $0, error: message) }
                }
                return DeleteResult(freed: freed, deleted: deleted, failed: failed)
            }.value
            self.applyDeletion(result)
        }
    }

    // MARK: - Applications

    func uninstallApps(_ paths: [String]) {
        guard !isDeleting, !paths.isEmpty else { return }
        isDeleting = true
        Task {
            let result = await Task.detached { Core.uninstallApps(paths: paths) }.value
            self.applyDeletion(result)
        }
    }

    // MARK: - Storage Explorer

    var explorerCanGoBack: Bool { !explorerStack.isEmpty }

    /// List a directory instantly, then stream in folder sizes in the
    /// background (bounded concurrency) so the UI never blocks — even on
    /// `~/Library` or `/`, which hold millions of files.
    func explore(_ path: String, pushHistory: Bool = true) {
        if pushHistory && path != explorerPath {
            explorerStack.append(explorerPath)
        }
        exploreToken &+= 1
        let token = exploreToken
        explorerPath = path
        isExploring = true
        explorerItems = []
        explorerPending = []

        Task {
            let kids = await Task.detached { Core.listDir(path: path) }.value
            guard token == self.exploreToken else { return }
            self.explorerItems = kids
            self.isExploring = false
            // Only size readable directories; ones already flagged denied stay
            // as "No access" and don't need a walk.
            let dirs = kids.filter { $0.isDir && !($0.denied ?? false) }.map(\.path)
            self.explorerPending = Set(dirs)
            self.streamSizes(token: token, dirs: dirs)
        }
    }

    /// Compute directory sizes concurrently (max 6 at once) and fold each result
    /// into the list as it arrives, keeping the biggest on top.
    private func streamSizes(token: Int, dirs: [String]) {
        guard !dirs.isEmpty else { return }
        Task {
            await withTaskGroup(of: (String, UInt64, Bool).self) { group in
                var iterator = dirs.makeIterator()
                let limit = 6
                func addNext() {
                    if let p = iterator.next() {
                        group.addTask {
                            let r = await Task.detached { Core.entrySize(path: p) }.value
                            return (p, r.size, r.denied)
                        }
                    }
                }
                for _ in 0..<limit { addNext() }
                while let (p, size, denied) = await group.next() {
                    if token == self.exploreToken {
                        if let idx = self.explorerItems.firstIndex(where: { $0.path == p }) {
                            self.explorerItems[idx].size = size
                            self.explorerItems[idx].denied = denied
                        }
                        self.explorerPending.remove(p)
                        self.explorerItems.sort { $0.size > $1.size }
                    }
                    addNext()
                }
            }
        }
    }

    func explorerEnter(_ item: ScanItem) {
        if item.isDir { explore(item.path) }
    }

    func explorerUp() {
        let parent = (explorerPath as NSString).deletingLastPathComponent
        if !parent.isEmpty && parent != explorerPath {
            explore(parent)
        }
    }

    func explorerBack() {
        if let p = explorerStack.popLast() { explore(p, pushHistory: false) }
    }

    /// All currently-locked folders in the explorer view.
    var explorerDeniedPaths: [String] {
        explorerItems.filter { $0.isDir && ($0.denied ?? false) }.map(\.path)
    }

    /// Measure locked (root-owned / protected) folders using admin `du`. One
    /// password prompt sizes the whole batch; results fold back into the list.
    func measureAsAdmin(paths: [String]) {
        guard !isMeasuringAdmin, !paths.isEmpty else { return }
        isMeasuringAdmin = true
        let token = exploreToken
        Task {
            let sizes = await Task.detached { AdminSizer.measure(paths: paths) }.value
            if token == self.exploreToken {
                for (path, size) in sizes {
                    if let idx = self.explorerItems.firstIndex(where: { $0.path == path }) {
                        self.explorerItems[idx].size = size
                        self.explorerItems[idx].denied = false
                    }
                }
                self.explorerItems.sort { $0.size > $1.size }
            }
            self.isMeasuringAdmin = false
        }
    }

    // MARK: - Time Machine snapshots

    func loadSnapshots() {
        guard !isLoadingSnapshots else { return }
        isLoadingSnapshots = true
        snapshotMessage = nil
        Task {
            let s = await Task.detached { Core.listSnapshots() }.value
            self.snapshots = s
            self.isLoadingSnapshots = false
        }
    }

    /// Delete local snapshots by timestamp using `tmutil` with admin rights
    /// (one password prompt for the whole batch).
    func deleteSnapshots(_ timestamps: [String]) {
        guard !isDeletingSnapshots, !timestamps.isEmpty else { return }
        isDeletingSnapshots = true
        snapshotMessage = nil
        let cmd = timestamps
            .map { "/usr/bin/tmutil deletelocalsnapshots \($0)" }
            .joined(separator: "; ")
        Task {
            let r = await Task.detached { AdminRun.shell(cmd) }.value
            let refreshed = await Task.detached { Core.listSnapshots() }.value
            self.snapshots = refreshed
            self.isDeletingSnapshots = false
            self.snapshotMessage = r.ok
                ? "Deleted. \(refreshed.count) snapshot(s) remaining."
                : "Could not delete: \(r.output.trimmingCharacters(in: .whitespacesAndNewlines))"
            self.monitor.refreshDisks()
        }
    }

    private func applyDeletion(_ result: DeleteResult) {
        let deletedSet = Set(result.deleted)
        for idx in categories.indices {
            categories[idx].items.removeAll { deletedSet.contains($0.path) }
        }
        duplicateGroups.removeAll { g in g.removable.allSatisfy { deletedSet.contains($0) } }
        selectedPaths = []
        lastFreed = result.freed
        deleteFailures = result.failed
        showDeleteFailures = !result.failed.isEmpty
        isDeleting = false
        monitor.refreshDisks()
    }
}

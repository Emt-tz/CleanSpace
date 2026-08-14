import Foundation

/// Holds the fast-changing system telemetry (disk, memory, network) separately
/// from `AppState`. Keeping this apart is what stops 1-second network ticks from
/// re-rendering the whole app (scan lists, explorer, etc.) — only the small
/// views that actually show telemetry observe this object.
@MainActor
final class Monitor: ObservableObject {
    static let shared = Monitor()

    @Published var disks: [DiskInfo] = []
    @Published var memory: MemoryInfo?

    @Published var networkProcs: [NetProc] = []
    @Published var networkDown: UInt64 = 0
    @Published var networkUp: UInt64 = 0
    /// Rolling per-second total throughput (down+up) for the sparkline.
    @Published var networkHistory: [Double] = []

    var bootDisk: DiskInfo? { disks.first }
    var topNetworkApp: NetProc? { networkProcs.first }
    var totalDownRate: UInt64 { networkDown }
    var totalUpRate: UInt64 { networkUp }

    private var timer: Timer?
    private var netMonitor: NetworkMonitor?
    private let historyLength = 60

    // Network streaming is only run when something actually displays it.
    private var menuWantsNetwork = true
    private var viewWantsNetwork = false

    private init() {
        refreshDisks()
        refreshMemory()
        startTimer()
        recomputeNetworkActivation()
    }

    // MARK: - Disk & memory (low frequency)

    /// Refresh disk + memory every 10s — cheap and plenty for a monitor.
    private func startTimer() {
        let t = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshMemory()
                self?.refreshDisks()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refreshDisks() {
        Task.detached(priority: .utility) {
            let d = Core.disks()
            await MainActor.run { self.disks = d }
        }
    }

    func refreshMemory() {
        Task.detached(priority: .utility) {
            let m = Core.memoryInfo()
            await MainActor.run { self.memory = m }
        }
    }

    // MARK: - Network streaming (gated)

    /// The menu-bar network readout wants live data (from the Settings toggle).
    func setMenuNetworkEnabled(_ on: Bool) {
        menuWantsNetwork = on
        recomputeNetworkActivation()
    }

    /// The Network view is on screen and wants live data.
    func setNetworkViewVisible(_ visible: Bool) {
        viewWantsNetwork = visible
        recomputeNetworkActivation()
    }

    private func recomputeNetworkActivation() {
        let shouldRun = menuWantsNetwork || viewWantsNetwork
        if shouldRun {
            startNetworkMonitor()
        } else {
            stopNetworkMonitor()
        }
    }

    private func startNetworkMonitor() {
        guard netMonitor == nil else { return }
        let monitor = NetworkMonitor { [weak self] procs, down, up in
            Task { @MainActor in
                self?.applyNetworkSample(procs: procs, down: down, up: up)
            }
        }
        monitor.start()
        netMonitor = monitor
    }

    private func stopNetworkMonitor() {
        netMonitor?.stop()
        netMonitor = nil
        // Clear so stale numbers don't linger in the UI.
        networkProcs = []
        networkDown = 0
        networkUp = 0
        networkHistory = []
    }

    private func applyNetworkSample(procs: [NetProc], down: UInt64, up: UInt64) {
        networkProcs = procs
        networkDown = down
        networkUp = up
        networkHistory.append(Double(down + up))
        if networkHistory.count > historyLength {
            networkHistory.removeFirst(networkHistory.count - historyLength)
        }
    }
}

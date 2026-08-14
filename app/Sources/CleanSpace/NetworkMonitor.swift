import Foundation

/// Streams `nettop` continuously (one sample per second) and emits per-second
/// per-app rates by diffing consecutive cumulative counters. This gives ~1s
/// live updates without relaunching a command each tick.
final class NetworkMonitor {
    /// Called for every completed 1-second sample with (top procs, downBytes/s, upBytes/s).
    private let onSample: ([NetProc], UInt64, UInt64) -> Void

    private var process: Process?
    private var lineRemainder = ""
    private var current: [String: (UInt64, UInt64)] = [:]
    private var inSample = false
    private var previous: [String: (UInt64, UInt64)]?

    init(onSample: @escaping ([NetProc], UInt64, UInt64) -> Void) {
        self.onSample = onSample
    }

    func start() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        // -s 2: one sample every 2 seconds — live enough for a monitor while
        // roughly halving CPU wakeups vs 1s (kinder to battery).
        p.arguments = ["-P", "-x", "-n", "-J", "bytes_in,bytes_out", "-l", "0", "-s", "2"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            self?.ingest(data)
        }
        do { try p.run() } catch { return }
        process = p
    }

    func stop() {
        process?.terminate()
        process = nil
    }

    deinit { stop() }

    private func ingest(_ data: Data) {
        guard let chunk = String(data: data, encoding: .utf8) else { return }
        var lines = (lineRemainder + chunk).components(separatedBy: "\n")
        lineRemainder = lines.removeLast() // trailing partial line
        for line in lines { handle(line) }
    }

    private func handle(_ raw: String) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("time") {
            finalize()          // close out the previous sample
            current = [:]
            inSample = true
            return
        }
        guard inSample, !line.isEmpty else { return }

        // "<timestamp> <proc.pid (may contain spaces)> <bytes_in> <bytes_out>"
        let toks = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard toks.count >= 4,
              let bout = UInt64(toks[toks.count - 1]),
              let bin = UInt64(toks[toks.count - 2]) else { return }
        let procPid = toks[1..<(toks.count - 2)].joined(separator: " ")
        let name = stripPid(procPid)
        var entry = current[name] ?? (0, 0)
        entry.0 += bin
        entry.1 += bout
        current[name] = entry
    }

    /// Diff the just-completed cumulative sample against the previous one to get
    /// per-second rates.
    private func finalize() {
        guard inSample, !current.isEmpty else { return }
        defer { previous = current }
        guard let prev = previous else { return } // need two samples for a rate

        var procs: [NetProc] = []
        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0
        for (name, cur) in current {
            let p = prev[name] ?? (0, 0)
            let din = cur.0 >= p.0 ? cur.0 - p.0 : 0
            let dout = cur.1 >= p.1 ? cur.1 - p.1 : 0
            let total = din + dout
            if total > 0 {
                procs.append(NetProc(name: name, bytesIn: din, bytesOut: dout, total: total))
                totalIn += din
                totalOut += dout
            }
        }
        procs.sort { $0.total > $1.total }
        if procs.count > 30 { procs = Array(procs.prefix(30)) }
        onSample(procs, totalIn, totalOut)
    }

    private func stripPid(_ s: String) -> String {
        if let dot = s.lastIndex(of: ".") {
            let pid = s[s.index(after: dot)...]
            if !pid.isEmpty && pid.allSatisfy({ $0.isNumber }) {
                return String(s[s.startIndex..<dot])
            }
        }
        return s
    }
}

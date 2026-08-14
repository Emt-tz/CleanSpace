import Foundation

/// Runs an arbitrary shell command with administrator privileges via
/// `osascript` (single native password prompt). Used for operations that need
/// root but aren't file deletions, e.g. `tmutil deletelocalsnapshots`.
enum AdminRun {
    /// Returns (success, combined output/error text).
    static func shell(_ command: String) -> (ok: Bool, output: String) {
        // Escape for embedding inside an AppleScript double-quoted string.
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let apple = "do shell script \"\(escaped)\" with administrator privileges"

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", apple]
        let outPipe = Pipe()
        let errPipe = Pipe()
        task.standardOutput = outPipe
        task.standardError = errPipe

        do {
            try task.run()
        } catch {
            return (false, error.localizedDescription)
        }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()

        let out = String(data: outData, encoding: .utf8) ?? ""
        let err = String(data: errData, encoding: .utf8) ?? ""
        return (task.terminationStatus == 0, out.isEmpty ? err : out)
    }
}

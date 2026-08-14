import Foundation

enum AdminOutcome {
    case success([String])   // paths confirmed removed
    case failure(String)     // message (e.g. cancelled / error)
}

/// Removes files/dirs that require administrator privileges by shelling out to
/// `osascript ... with administrator privileges`, which shows the standard
/// macOS authentication prompt. Paths are expected to be pre-validated by the
/// Rust strict guard (`Core.filterDeletable`) — this only performs the removal.
enum AdminCleaner {
    static func delete(paths: [String]) -> AdminOutcome {
        guard !paths.isEmpty else { return .success([]) }

        let tmp = FileManager.default.temporaryDirectory
        let pathsFile = tmp.appendingPathComponent("cleanspace-admin-\(UUID().uuidString).list")
        let scriptFile = tmp.appendingPathComponent("cleanspace-admin-\(UUID().uuidString).sh")

        let listContents = paths.joined(separator: "\n")
        let script = """
        #!/bin/sh
        while IFS= read -r p; do
          [ -n "$p" ] && /bin/rm -rf "$p"
        done < "$1"
        """

        do {
            try listContents.write(to: pathsFile, atomically: true, encoding: .utf8)
            try script.write(to: scriptFile, atomically: true, encoding: .utf8)
        } catch {
            return .failure("Could not stage deletion: \(error.localizedDescription)")
        }
        defer {
            try? FileManager.default.removeItem(at: pathsFile)
            try? FileManager.default.removeItem(at: scriptFile)
        }

        let apple = "do shell script \"/bin/sh '\(scriptFile.path)' '\(pathsFile.path)'\" with administrator privileges"

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", apple]
        let errPipe = Pipe()
        task.standardError = errPipe
        task.standardOutput = Pipe()

        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            return .failure("Failed to launch privileged helper: \(error.localizedDescription)")
        }

        if task.terminationStatus != 0 {
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            let msg = String(data: data, encoding: .utf8) ?? ""
            if msg.lowercased().contains("cancel") {
                return .failure("Authentication cancelled.")
            }
            return .failure(msg.isEmpty ? "Privileged deletion failed." : msg.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // Confirm which paths are actually gone.
        let removed = paths.filter { !FileManager.default.fileExists(atPath: $0) }
        return .success(removed)
    }
}

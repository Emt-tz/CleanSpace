import Foundation

/// Measures the size of root-owned / permission-denied folders using
/// `du` run with administrator privileges (one password prompt for the whole
/// batch). Returns a map of path → size in bytes for the paths it could size.
enum AdminSizer {
    static func measure(paths: [String]) -> [String: UInt64] {
        guard !paths.isEmpty else { return [:] }

        let tmp = FileManager.default.temporaryDirectory
        let listFile = tmp.appendingPathComponent("cleanspace-du-\(UUID().uuidString).list")
        let scriptFile = tmp.appendingPathComponent("cleanspace-du-\(UUID().uuidString).sh")

        // Emit "<kilobytes>\t<path>" per line so the output is easy to parse.
        let script = """
        #!/bin/sh
        while IFS= read -r p; do
          [ -z "$p" ] && continue
          kb=$(/usr/bin/du -sk -x "$p" 2>/dev/null | /usr/bin/awk '{print $1}')
          printf '%s\\t%s\\n' "$kb" "$p"
        done < "$1"
        """

        do {
            try paths.joined(separator: "\n").write(to: listFile, atomically: true, encoding: .utf8)
            try script.write(to: scriptFile, atomically: true, encoding: .utf8)
        } catch {
            return [:]
        }
        defer {
            try? FileManager.default.removeItem(at: listFile)
            try? FileManager.default.removeItem(at: scriptFile)
        }

        let apple = "do shell script \"/bin/sh '\(scriptFile.path)' '\(listFile.path)'\" with administrator privileges"

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", apple]
        let outPipe = Pipe()
        task.standardOutput = outPipe
        task.standardError = Pipe()

        do {
            try task.run()
        } catch {
            return [:]
        }
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        if task.terminationStatus != 0 { return [:] }

        var result: [String: UInt64] = [:]
        let text = String(data: data, encoding: .utf8) ?? ""
        // osascript wraps multiline shell output; split on both \n and \r.
        for line in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2, let kb = UInt64(parts[0].trimmingCharacters(in: .whitespaces)) else { continue }
            result[String(parts[1])] = kb * 1024
        }
        return result
    }
}

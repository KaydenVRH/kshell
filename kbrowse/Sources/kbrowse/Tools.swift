import AppKit

enum Tools {
    /// Homebrew's tools, which an app launched from Finder doesn't have on PATH.
    static let environment: [String: String] = {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
        return environment
    }()

    static func run(_ tool: String, _ arguments: [String],
                    onLine: ((String) -> Void)? = nil, onExit: ((Int32) -> Void)? = nil) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [tool] + arguments
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        var buffer = Data()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            buffer.append(data)
            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = String(decoding: buffer[..<newline], as: UTF8.self)
                buffer.removeSubrange(...newline)
                if let onLine { DispatchQueue.main.async { onLine(line) } }
            }
        }
        process.terminationHandler = { process in
            pipe.fileHandleForReading.readabilityHandler = nil
            let code = process.terminationStatus
            DispatchQueue.main.async { onExit?(code) }
        }
        do {
            try process.run()
        } catch {
            NSLog("kbrowse: \(tool): \(error)")
            onExit?(-1)
        }
    }

    /// Through kshell's notification centre when kshell is there, macOS's otherwise.
    static func notify(_ title: String, _ body: String) {
        let kshell = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/kshell").path
        if FileManager.default.isExecutableFile(atPath: kshell),
           let json = try? JSONSerialization.data(withJSONObject: ["app": "kbrowse", "title": title, "body": body]) {
            run(kshell, ["trigger", "notify", String(decoding: json, as: UTF8.self)])
            return
        }
        func quoted(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        run("osascript", ["-e", "display notification \(quoted(body)) with title \(quoted(title))"])
    }

    /// `name`, or `name (2)` and so on when that's taken.
    static func freeName(_ name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var candidate = folder.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent(ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)")
            n += 1
        }
        return candidate
    }
}

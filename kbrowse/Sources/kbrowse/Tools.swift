import AppKit

/// Every call to AeroSpace runs off the main thread, one after another.
/// AeroSpace reads kbrowse's windows through Accessibility, which kbrowse's
/// main thread answers: waiting on AeroSpace from there deadlocks the two
/// until Accessibility gives up, most of a minute later.
enum AeroSpace {
    static let path = ["/opt/homebrew/bin/aerospace", "/usr/local/bin/aerospace"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }
    private static let queue = DispatchQueue(label: "dev.kayden.kbrowse.aerospace", qos: .userInitiated)

    /// Brings `window` to the focused workspace and focuses it. AeroSpace files
    /// the panel under the workspace it first appeared on, and focusing it
    /// from elsewhere would switch back there. It also does the focusing:
    /// macOS doesn't let an app that's in the background bring itself forward.
    /// `done` gets the window that had focus, for `refocus` (empty when that
    /// was the panel), or nil without AeroSpace.
    static func summon(_ window: NSWindow, then done: @escaping (String?) -> Void) {
        guard let path else {
            done(nil)
            return
        }
        let id = String(window.windowNumber)
        queue.async {
            let workspace = run(path, ["list-workspaces", "--focused"]) ?? ""
            let previous = run(path, ["list-windows", "--focused", "--format", "%{window-id}"]) ?? ""
            // A window that has just come on screen takes AeroSpace a moment to notice.
            for _ in 0..<40 {
                if lines(run(path, ["list-windows", "--all", "--format", "%{window-id}"])).contains(id) { break }
                usleep(25_000)
            }
            if !workspace.isEmpty { _ = run(path, ["move-node-to-workspace", "--window-id", id, workspace]) }
            _ = run(path, ["focus", "--window-id", id])
            DispatchQueue.main.async { done(previous == id ? "" : previous) }
        }
    }

    /// Whether `window` is on the workspace on screen; nil without AeroSpace.
    static func isOnFocusedWorkspace(_ window: NSWindow, then done: @escaping (Bool?) -> Void) {
        guard let path else {
            done(nil)
            return
        }
        let id = String(window.windowNumber)
        queue.async {
            let here = windows(path).contains(id)
            DispatchQueue.main.async { done(here) }
        }
    }

    /// Focus to `previous` when it's on this workspace, or else to another
    /// window that is. Never to another workspace, which is where macOS's own
    /// choice (the app used last) would take AeroSpace.
    static func refocus(previous: String?, leaving window: NSWindow) {
        guard let path else { return }
        let id = String(window.windowNumber)
        queue.async {
            let here = windows(path).filter { $0 != id }
            guard let target = here.first(where: { $0 == previous }) ?? here.first else { return }
            _ = run(path, ["focus", "--window-id", target])
        }
    }

    private static func windows(_ path: String) -> [String] {
        lines(run(path, ["list-windows", "--workspace", "focused", "--format", "%{window-id}"]))
    }

    private static func lines(_ output: String?) -> [String] {
        (output ?? "").split(separator: "\n").map(String.init)
    }

    private static func run(_ path: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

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

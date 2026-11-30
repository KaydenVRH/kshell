import Foundation

/// `kshell setup`: from a fresh install to a working shell — a config, a
/// stable signature, the permissions, kshell starting at login, and the lines
/// AeroSpace needs. Safe to run again: every step checks before it acts.
public enum Setup {
    public static func run(only step: String? = nil) {
        switch step {
        case "aerospace": return aerospace(always: true)
        case "signature":
            say("Signature")
            return signature()
        case "themes":
            say("Theme files")
            return themes(always: true)
        default: break
        }

        say("Config")
        if KShellPaths.seedConfigIfNeeded() {
            done("wrote a starter config to \(KShellPaths.configFile.path)")
        } else if FileManager.default.fileExists(atPath: KShellPaths.configFile.path) {
            done("\(KShellPaths.configFile.path)")
        } else {
            fail("no example config to start from (\(KShellPaths.resources?.path ?? "kshell's resources weren't found"))")
        }

        say("Theme files")
        themes(always: false)

        say("Signature")
        signature()

        say("Starting kshell")
        start()

        say("Permissions")
        permissions()

        say("AeroSpace")
        aerospace(always: false)

        print("\n" + Doctor.report())
    }

    // MARK: - Steps

    /// The flagships' files for kitty, neovim and Claude Code, copied in where
    /// each tool keeps its own — only for tools that are set up here (unless
    /// asked for by name), and never over a file that's already there.
    static func themes(always: Bool) {
        guard let shipped = KShellPaths.resources?.appendingPathComponent("themes"),
              FileManager.default.fileExists(atPath: shipped.path) else {
            return fail("kshell's theme files weren't found")
        }
        let home = ProcessInfo.processInfo.environment["HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser
        let config = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].map { URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".config")
        let targets: [(tool: String, from: String, to: URL, present: URL)] = [
            ("kitty", "kitty", config.appendingPathComponent("kitty"), config.appendingPathComponent("kitty")),
            ("neovim", "nvim/colors", config.appendingPathComponent("nvim/colors"), config.appendingPathComponent("nvim")),
            ("Claude Code", "claude", home.appendingPathComponent(".claude/themes"), home.appendingPathComponent(".claude")),
        ]
        let files = FileManager.default
        for target in targets {
            guard always || files.fileExists(atPath: target.present.path) else {
                note("\(target.tool): not set up here, skipped")
                continue
            }
            let source = shipped.appendingPathComponent(target.from)
            let names = (try? files.contentsOfDirectory(atPath: source.path))?.sorted() ?? []
            try? files.createDirectory(at: target.to, withIntermediateDirectories: true)
            var added = 0
            for name in names where !files.fileExists(atPath: target.to.appendingPathComponent(name).path) {
                if (try? files.copyItem(at: source.appendingPathComponent(name),
                                        to: target.to.appendingPathComponent(name))) != nil { added += 1 }
            }
            done(added == 0 ? "\(target.tool): all \(names.count) already there"
                            : "\(target.tool): added \(added) to \(target.to.path)")
        }
    }

    static func signature() {
        guard let app = Signing.bundle else {
            done("a development build: scripts/build.sh signs it")
            return
        }
        if !Signing.hasCertificate {
            note("""
            macOS ties kshell's permissions to its signature, and without a paid
            Apple certificate each upgrade would arrive as a stranger and lose them.
            A certificate made on this Mac keeps the signature the same. If macOS
            asks whether codesign may use it, choose Always Allow.
            """)
            do {
                try Signing.createCertificate()
                done("made the \"\(Signing.certificateName)\" certificate in your login keychain")
            } catch {
                return fail("couldn't make the certificate: \(error)")
            }
        }
        if Signing.signer(of: app) == Signing.certificateName {
            return done("signed with \"\(Signing.certificateName)\"")
        }
        do {
            try Signing.sign(app)
            done("signed \(app.path)")
        } catch {
            fail("couldn't sign \(app.path): \(error)")
        }
    }

    static func start() {
        if IPCClient.isInstanceRunning() {
            // Signed afresh: start over as the new signature.
            if Signing.bundle != nil, let brew = Doctor.which("brew"), isHomebrewInstall {
                _ = Signing.run(brew, ["services", "restart", "kshell"])
                waitForShell()
                return done("restarted (brew services)")
            }
            return done("already running")
        }
        if isHomebrewInstall, let brew = Doctor.which("brew") {
            let result = Signing.run(brew, ["services", "start", "kshell"])
            if result.status == 0, waitForShell() {
                return done("started, and starts at login (brew services)")
            }
            fail("`brew services start kshell` didn't start it: \(result.output.trimmingCharacters(in: .whitespacesAndNewlines))")
        } else {
            note("start it with `kshell &`, or from a launch agent to have it start at login")
        }
    }

    static func permissions() {
        guard IPCClient.isInstanceRunning() else { return fail("kshell isn't running, so it can't ask yet") }
        let answers = IPCClient.ask("doctor").map(Doctor.parse) ?? [:]
        let missing = [("screen_recording", "Screen Recording"), ("accessibility", "Accessibility"), ("calendar", "Calendar")]
            .filter { answers[$0.0] != "true" }
        guard !missing.isEmpty else { return done("all granted") }
        _ = IPCClient.send("request_permissions")
        note("""
        kshell is asking for \(missing.map(\.1).joined(separator: ", ")). Allow it in the prompts, or in
        System Settings → Privacy & Security. Screen Recording takes effect after a
        restart of kshell (`brew services restart kshell`).
        """)
    }

    static func aerospace(always: Bool) {
        let config = AeroSpaceConfig.read()
        let missing = AeroSpaceConfig.checks.filter { check in !(config.map { check.isPresent($0) } ?? false) }
        if missing.isEmpty, !always { return done("its config already calls kshell") }
        let kshell = Doctor.which("kshell") ?? CommandLine.arguments[0]
        if !always {
            note("Add these to \(AeroSpaceConfig.paths[0].path) (merge the bindings into your [mode.main.binding]), then `aerospace reload-config`:")
        }
        print(AeroSpaceConfig.snippet(kshell: kshell).split(separator: "\n", omittingEmptySubsequences: false)
            .map { "    " + $0 }.joined(separator: "\n"))
    }

    // MARK: - Helpers

    /// Installed by Homebrew (`brew services` can run it).
    static var isHomebrewInstall: Bool {
        guard let app = Signing.bundle?.path else { return false }
        return app.contains("/Cellar/") || app.hasPrefix("/opt/homebrew/") || app.hasPrefix("/usr/local/")
    }

    @discardableResult
    static func waitForShell(seconds: Double = 8) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if IPCClient.isInstanceRunning() { return true }
            usleep(200_000)
        }
        return false
    }

    static func say(_ title: String) { print("\n\(title)") }
    static func done(_ message: String) { print("  ✓ \(message)") }
    static func fail(_ message: String) { print("  ✗ \(message)") }
    static func note(_ message: String) {
        print(message.split(separator: "\n").map { "    " + $0 }.joined(separator: "\n"))
    }
}

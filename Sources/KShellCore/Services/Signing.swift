import Foundation

/// A code signature that stays the same from one build to the next.
///
/// macOS ties the permissions kshell needs — Screen Recording, Accessibility,
/// Calendar — to its signature. Built from source with no certificate, every
/// build is signed ad hoc, its signature is the build itself, and an upgrade
/// loses every permission. Signed with a certificate, the signature names the
/// certificate instead, and the permissions carry over.
///
/// Without a paid Developer ID, the certificate is a self-signed one made on
/// this Mac (`kshell setup`) and kept in the login keychain. It needs no trust
/// settings: `codesign` signs with it as it is, and macOS only checks that the
/// next build is signed by the same one.
public enum Signing {
    /// The certificate's name in the keychain.
    public static let certificateName = "kshell local signing"
    public static let identifier = "dev.kayden.kshell"

    /// Where the certificate lives: the login keychain, unless
    /// `KSHELL_KEYCHAIN` names another (one on the keychain search list).
    static var keychain: String? { ProcessInfo.processInfo.environment["KSHELL_KEYCHAIN"] }

    /// Whether this Mac has the certificate.
    public static var hasCertificate: Bool {
        run("/usr/bin/security", ["find-identity", "-p", "codesigning"] + (keychain.map { [$0] } ?? []))
            .output.contains("\"\(certificateName)\"")
    }

    /// Who signed `path`: a certificate's name, `adhoc`, or nil when unsigned.
    public static func signer(of path: URL) -> String? {
        let result = run("/usr/bin/codesign", ["-dvv", path.path])
        guard result.status == 0 else { return nil }
        if let authority = result.output.split(separator: "\n").first(where: { $0.hasPrefix("Authority=") }) {
            return String(authority.dropFirst("Authority=".count))
        }
        return result.output.contains("Signature=adhoc") ? "adhoc" : nil
    }

    /// The app bundle the running kshell is inside, if it is in one.
    public static var bundle: URL? {
        guard let resources = KShellPaths.resources, resources.lastPathComponent == "Resources" else { return nil }
        let app = resources.deletingLastPathComponent().deletingLastPathComponent()
        return app.pathExtension == "app" ? app : nil
    }

    /// Make the certificate and put it in the login keychain. macOS asks once,
    /// the first time `codesign` uses it, whether it may.
    public static func createCertificate() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("kshell-signing-\(getpid())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = directory.appendingPathComponent("cert.cnf")
        try """
        [req]
        distinguished_name = dn
        x509_extensions = ext
        prompt = no
        [dn]
        CN = \(certificateName)
        [ext]
        basicConstraints = critical,CA:false
        keyUsage = critical,digitalSignature
        extendedKeyUsage = critical,codeSigning
        """.write(to: config, atomically: true, encoding: .utf8)

        let key = directory.appendingPathComponent("key.pem").path
        let cert = directory.appendingPathComponent("cert.pem").path
        let bundle = directory.appendingPathComponent("identity.p12").path
        // A throwaway password: the file lives only until it's imported.
        let password = UUID().uuidString
        for (tool, arguments) in [
            ("/usr/bin/openssl", ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", cert,
                                  "-days", "3650", "-config", config.path]),
            ("/usr/bin/openssl", ["pkcs12", "-export", "-inkey", key, "-in", cert, "-out", bundle,
                                  "-passout", "pass:\(password)"]),
            ("/usr/bin/security", ["import", bundle, "-P", password, "-T", "/usr/bin/codesign"]
                + (keychain.map { ["-k", $0] } ?? [])),
        ] {
            let result = run(tool, arguments)
            guard result.status == 0 else { throw Failure(message: "\(tool) failed: \(result.output)") }
        }
    }

    /// Sign `app` with the certificate.
    public static func sign(_ app: URL) throws {
        let result = run("/usr/bin/codesign", ["--force", "--deep", "--sign", certificateName,
                                               "--identifier", identifier, app.path]
                             + (keychain.map { ["--keychain", $0] } ?? []))
        guard result.status == 0 else { throw Failure(message: result.output) }
    }

    /// When kshell runs from an app bundle that a rebuild left signed ad hoc
    /// (a Homebrew upgrade) and this Mac has the certificate: sign it again and
    /// start over as the re-signed app, before macOS sees it without its
    /// permissions. Returns only if there was nothing to do.
    public static func resignAndRelaunchIfNeeded() {
        let environment = ProcessInfo.processInfo.environment
        guard environment["KSHELL_RESIGNED"] == nil, let app = bundle,
              signer(of: app) != certificateName, hasCertificate,
              (try? sign(app)) != nil else { return }
        setenv("KSHELL_RESIGNED", "1", 1)
        let executable = app.appendingPathComponent("Contents/MacOS/kshell").path
        var arguments = CommandLine.arguments.map { strdup($0) }
        arguments[0] = strdup(executable)
        arguments.append(nil)
        execv(executable, arguments)
    }

    public struct Failure: Error, CustomStringConvertible {
        public let message: String
        public var description: String { message }
    }

    static func run(_ tool: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        guard (try? process.run()) != nil else { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

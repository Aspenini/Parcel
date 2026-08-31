import Foundation

/// Signs payloads and finished artifacts.
///
/// Bundles are signed from the inside out — nested frameworks, XPC services,
/// helpers and libraries first, the bundle itself last — because each bundle
/// seals a hash of everything it contains.
public final class CodeSigner {
    public var configuration: ParcelConfiguration

    private var applicationIdentityCache: SigningIdentity?
    private var installerIdentityCache: SigningIdentity?

    public init(configuration: ParcelConfiguration) {
        self.configuration = configuration
    }

    // MARK: Identities

    public func applicationIdentity() throws -> SigningIdentity {
        if let applicationIdentityCache { return applicationIdentityCache }
        let identity = try IdentityStore.shared.resolve(
            kind: .application,
            explicitName: configuration.signing.applicationIdentity,
            teamID: configuration.signing.teamID
        )
        applicationIdentityCache = identity
        return identity
    }

    public func installerIdentity() throws -> SigningIdentity {
        if let installerIdentityCache { return installerIdentityCache }
        let identity = try IdentityStore.shared.resolve(
            kind: .installer,
            explicitName: configuration.signing.installerIdentity,
            teamID: configuration.signing.teamID
        )
        installerIdentityCache = identity
        return identity
    }

    // MARK: Signing

    /// Signs a staged payload item, choosing the right treatment for a bundle,
    /// a library or a plain executable.
    public func sign(_ url: URL) throws {
        guard FileSystem.exists(url) else {
            throw ParcelError("Nothing to sign at \(url.path).")
        }
        try stripExtendedAttributes(url)

        if FileSystem.isBundle(url) {
            try signBundle(url)
        } else {
            try signCode(url, isMainBundle: false)
        }
    }

    /// Signs nested code depth-first, then the bundle itself.
    public func signBundle(_ bundle: URL) throws {
        let console = Console.shared
        let nested = nestedCode(in: bundle)

        if !nested.isEmpty {
            console.detail("\(nested.count) nested item(s) inside \(bundle.lastPathComponent)")
        }
        for item in nested {
            try signCode(item, isMainBundle: false)
        }
        try signCode(bundle, isMainBundle: true)
    }

    private func signCode(_ url: URL, isMainBundle: Bool) throws {
        let identity = try applicationIdentity()
        let codesign = try Toolchain.shared.require(.codesign)

        var arguments = ["--force", "--sign", identity.name]
        if configuration.signing.hardenedRuntime {
            arguments += ["--options", "runtime"]
        }
        if configuration.signing.timestamp {
            arguments.append("--timestamp")
        }
        // Entitlements describe the application itself; applying them to a
        // nested library would be wrong and is usually rejected.
        if isMainBundle, let entitlements = configuration.signing.entitlements {
            arguments += ["--entitlements", configuration.resolve(entitlements).path]
        }
        arguments.append(url.path)

        try Shell.check(
            codesign, arguments,
            failureMessage: "Could not sign \(FileSystem.displayPath(url)).",
            hint: "Check that the certificate is valid and its private key is in your keychain."
        )
        Console.shared.detail("signed \(url.lastPathComponent)")
    }

    /// Collects everything inside a bundle that has to be signed in its own
    /// right, ordered deepest first.
    func nestedCode(in bundle: URL) -> [URL] {
        var found: [URL] = []

        for child in FileSystem.recursiveContents(of: bundle) {
            if child.path == bundle.path { continue }

            if FileSystem.isBundle(child) {
                found.append(child)
                continue
            }
            if FileSystem.isDirectory(child) { continue }

            let ext = child.pathExtension.lowercased()
            if ext == "dylib" || ext == "so" {
                found.append(child)
                continue
            }
            // Executables without an extension: helper tools and the bundle's
            // own main binary, which is signed as part of the bundle.
            if ext.isEmpty, FileSystem.isExecutable(child), isMachO(child) {
                if child.deletingLastPathComponent().lastPathComponent == "MacOS",
                   child.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == "Contents",
                   child.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path == bundle.path {
                    continue
                }
                found.append(child)
            }
        }

        // Deepest first, so a framework is only sealed once everything it
        // contains already carries a signature.
        return found.sorted { $0.pathComponents.count > $1.pathComponents.count }
    }

    /// Extended attributes left over from downloads or copies make `codesign`
    /// fail with a resource-fork error.
    private func stripExtendedAttributes(_ url: URL) throws {
        guard let xattr = Toolchain.shared.path(for: .xattr) else { return }
        _ = try? Shell.run(xattr, ["-cr", url.path])
    }

    func isMachO(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 4), data.count == 4 else { return false }

        let magic = data.withUnsafeBytes { $0.load(as: UInt32.self) }
        let machOMagics: Set<UInt32> = [
            0xFEED_FACE, 0xCEFA_EDFE,      // 32-bit, both byte orders
            0xFEED_FACF, 0xCFFA_EDFE,      // 64-bit
            0xCAFE_BABE, 0xBEBA_FECA,      // universal
        ]
        return machOMagics.contains(magic)
    }

    // MARK: Verification

    /// Checks a signed bundle the way the system will.
    public func verify(_ url: URL) throws {
        let codesign = try Toolchain.shared.require(.codesign)
        try Shell.check(
            codesign, ["--verify", "--deep", "--strict", "--verbose=2", url.path],
            failureMessage: "\(url.lastPathComponent) did not pass signature verification."
        )
        Console.shared.detail("verified \(url.lastPathComponent)")
    }
}

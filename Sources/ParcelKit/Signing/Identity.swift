import Foundation

public enum IdentityKind: String, CaseIterable {
    case application
    case installer

    /// The certificate common-name prefix Apple issues for this purpose.
    public var certificatePrefix: String {
        switch self {
        case .application: return "Developer ID Application:"
        case .installer: return "Developer ID Installer:"
        }
    }

    public var description: String {
        switch self {
        case .application: return "Developer ID Application"
        case .installer: return "Developer ID Installer"
        }
    }
}

public struct SigningIdentity: Equatable {
    /// The certificate common name, which is what `codesign --sign` expects.
    public var name: String
    public var sha1: String

    public init(name: String, sha1: String) {
        self.name = name
        self.sha1 = sha1
    }

    /// Apple appends the team identifier in parentheses, e.g.
    /// "Developer ID Application: Example (ABCDE12345)".
    public var teamID: String? {
        guard name.hasSuffix(")"), let open = name.lastIndex(of: "(") else { return nil }
        let inner = name[name.index(after: open)..<name.index(before: name.endIndex)]
        let value = String(inner).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    public func matches(_ kind: IdentityKind) -> Bool {
        name.hasPrefix(kind.certificatePrefix)
    }
}

/// Reads the signing identities available in the user's keychains. Parcel
/// discovers the right certificate automatically where it can, so most
/// configurations only need a team identifier.
public final class IdentityStore {
    public static let shared = IdentityStore()

    private var cached: [SigningIdentity]?
    private let lock = NSLock()

    public init() {}

    public func identities() -> [SigningIdentity] {
        lock.lock()
        if let cached { lock.unlock(); return cached }
        lock.unlock()

        var found: [SigningIdentity] = []
        if let security = Toolchain.shared.path(for: .security),
           let result = try? Shell.run(security, ["find-identity", "-v"]), result.succeeded {
            found = Self.parse(result.standardOutput)
        }

        lock.lock(); cached = found; lock.unlock()
        return found
    }

    /// Picks the identity to use for a kind, honouring an explicit override and
    /// narrowing by team when one is configured.
    public func resolve(
        kind: IdentityKind,
        explicitName: String?,
        teamID: String?
    ) throws -> SigningIdentity {
        let all = identities()

        if let explicitName {
            if let exact = all.first(where: { $0.name == explicitName }) { return exact }
            if let prefixed = all.first(where: { $0.name.hasPrefix(explicitName) }) { return prefixed }
            throw ParcelError(
                "No signing identity matching '\(explicitName)' is installed.",
                detail: Self.describe(all),
                hint: "Run 'parcel doctor' to see the identities Parcel can find."
            )
        }

        var candidates = all.filter { $0.matches(kind) }
        if let teamID {
            let narrowed = candidates.filter { $0.teamID == teamID }
            if narrowed.isEmpty, !candidates.isEmpty {
                throw ParcelError(
                    "No \(kind.description) certificate for team \(teamID).",
                    detail: Self.describe(candidates),
                    hint: "Check TeamID in [Signing], or set \(kind == .application ? "ApplicationIdentity" : "InstallerIdentity") explicitly."
                )
            }
            candidates = narrowed
        }

        guard let chosen = candidates.first else {
            throw ParcelError(
                "No \(kind.description) certificate is installed.",
                detail: all.isEmpty ? nil : Self.describe(all),
                hint: "Download it from developer.apple.com and add it to your login keychain."
            )
        }
        if candidates.count > 1 {
            Console.shared.warning(
                "Several \(kind.description) certificates are installed; using \"\(chosen.name)\"."
            )
        }
        return chosen
    }

    public func hasIdentity(kind: IdentityKind, teamID: String? = nil) -> Bool {
        identities().contains { $0.matches(kind) && (teamID == nil || $0.teamID == teamID) }
    }

    /// Parses `security find-identity -v` output lines of the form
    /// `  1) <sha1> "<common name>"`.
    static func parse(_ output: String) -> [SigningIdentity] {
        var identities: [SigningIdentity] = []
        for line in output.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let parenthesis = trimmed.firstIndex(of: ")") else { continue }
            guard Int(trimmed[trimmed.startIndex..<parenthesis]) != nil else { continue }

            let rest = trimmed[trimmed.index(after: parenthesis)...].trimmingCharacters(in: .whitespaces)
            let parts = rest.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2 else { continue }

            let sha1 = String(parts[0])
            var name = String(parts[1]).trimmingCharacters(in: .whitespaces)
            guard name.hasPrefix("\"") else { continue }
            name.removeFirst()
            if let closing = name.lastIndex(of: "\"") { name = String(name[name.startIndex..<closing]) }

            identities.append(SigningIdentity(name: name, sha1: sha1))
        }
        return identities
    }

    private static func describe(_ identities: [SigningIdentity]) -> String? {
        guard !identities.isEmpty else { return nil }
        return "Installed identities:\n" + identities.map { "    " + $0.name }.joined(separator: "\n")
    }
}

import Foundation

/// Reports whether the machine can build, sign and notarize. It needs no
/// project, because the point is to check the environment.
public struct Doctor {
    public init() {}

    private struct Check {
        var passed: Bool
        var label: String
        var note: String?
        /// A failure that only blocks part of the workflow, such as signing.
        var optional: Bool = false
    }

    public func run() -> Bool {
        let console = Console.shared
        var groups: [(String, [Check])] = []

        groups.append(("System", systemChecks()))
        groups.append(("Packaging", toolChecks([.pkgbuild, .productbuild, .hdiutil, .ditto])))
        groups.append(("Signing", signingChecks()))
        groups.append(("Notarization", notarizationChecks()))

        console.blank()
        console.line(console.bold("Parcel Doctor"))

        for (title, checks) in groups {
            console.blank()
            console.line(console.bold(title))
            for check in checks {
                let mark = check.passed ? console.green("\u{2713}") : (check.optional ? console.yellow("!") : console.red("\u{2717}"))
                var line = "\(mark) \(check.label)"
                if let note = check.note { line += "  " + console.dim(note) }
                console.indented { console.line(line) }
            }
        }

        let blocking = groups.flatMap(\.1).filter { !$0.passed && !$0.optional }
        let optional = groups.flatMap(\.1).filter { !$0.passed && $0.optional }

        console.blank()
        if blocking.isEmpty && optional.isEmpty {
            console.line(console.green("Parcel is ready."))
        } else if blocking.isEmpty {
            console.line("Parcel can build packages and disk images.")
            console.line(console.dim("Signing and notarization need the items marked above."))
        } else {
            console.line(console.red("Parcel cannot build yet."))
            console.line(console.dim("Install the Xcode Command Line Tools with 'xcode-select --install'."))
        }
        console.blank()

        return blocking.isEmpty
    }

    // MARK: Groups

    private func systemChecks() -> [Check] {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let versionText = "\(version.majorVersion).\(version.minorVersion)"
        let supported = version.majorVersion >= 13

        var checks = [
            Check(
                passed: supported,
                label: supported ? "Supported macOS version" : "macOS \(versionText) is older than Parcel supports",
                note: "macOS \(versionText)"
            ),
        ]

        if let developerDirectory = Toolchain.shared.developerDirectory() {
            checks.append(Check(passed: true, label: "Xcode Command Line Tools", note: developerDirectory))
        } else {
            checks.append(Check(
                passed: false,
                label: "Xcode Command Line Tools",
                note: "run 'xcode-select --install'"
            ))
        }
        return checks
    }

    private func toolChecks(_ tools: [Toolchain.Tool]) -> [Check] {
        tools.map { tool in
            let path = Toolchain.shared.path(for: tool)
            return Check(
                passed: path != nil,
                label: tool.rawValue,
                note: path.map { Console.shared.verbosity >= .verbose ? $0 : "" }.flatMap { $0.isEmpty ? nil : $0 }
            )
        }
    }

    private func signingChecks() -> [Check] {
        var checks = toolChecks([.codesign, .productsign, .security])

        let identities = IdentityStore.shared.identities()
        for kind in IdentityKind.allCases {
            let matching = identities.filter { $0.matches(kind) }
            if let first = matching.first {
                let note = matching.count > 1 ? "\(matching.count) installed" : (first.teamID ?? "")
                checks.append(Check(
                    passed: true,
                    label: kind.description,
                    note: note.isEmpty ? nil : note
                ))
            } else {
                checks.append(Check(
                    passed: false,
                    label: kind.description,
                    note: "not installed",
                    optional: true
                ))
            }
        }
        return checks
    }

    private func notarizationChecks() -> [Check] {
        let tools: [Toolchain.Tool] = [.notarytool, .stapler]
        return tools.map { tool in
            let path = Toolchain.shared.path(for: tool)
            return Check(
                passed: path != nil,
                label: tool.rawValue,
                note: path == nil ? "ships with Xcode" : nil,
                optional: path == nil
            )
        }
    }
}

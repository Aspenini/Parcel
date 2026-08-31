import Foundation

public struct NotarizationResult {
    public var submissionID: String?
    public var status: String
    public var message: String?

    public var accepted: Bool {
        status.caseInsensitiveCompare("Accepted") == .orderedSame
    }
}

/// Submits artifacts to Apple, waits for the verdict, then staples the ticket
/// so the result travels with the file.
public struct Notarizer {
    public var configuration: ParcelConfiguration

    public init(configuration: ParcelConfiguration) {
        self.configuration = configuration
    }

    private func profile() throws -> String {
        guard let profile = configuration.notarization.profile else {
            throw ParcelError(
                "[Notarization] is missing Profile.",
                hint: "Create one with 'parcel credentials add <name>'."
            )
        }
        return profile
    }

    private func notarytool() throws -> (String, [String]) {
        if let direct = Toolchain.shared.path(for: .notarytool) {
            return (direct, [])
        }
        let xcrun = try Toolchain.shared.require(.xcrun)
        return (xcrun, ["notarytool"])
    }

    // MARK: Submission

    /// Uploads and blocks until Apple returns a verdict. Rejections come back
    /// with the log Apple produced, because that is the only thing that
    /// explains them.
    @discardableResult
    public func submit(_ artifact: URL) throws -> NotarizationResult {
        let console = Console.shared
        let (launchPath, prefix) = try notarytool()
        let profileName = try profile()

        console.line("Submitting \(artifact.lastPathComponent) to Apple. This usually takes a few minutes.")

        let result = try Shell.run(launchPath, prefix + [
            "submit", artifact.path,
            "--keychain-profile", profileName,
            "--wait",
            "--output-format", "json",
        ])

        guard let parsed = parse(result.standardOutput) else {
            throw ParcelError(
                "Could not read the response from notarytool.",
                detail: result.combinedOutput,
                hint: "Check that the keychain profile '\(profileName)' exists: parcel credentials check \(profileName)."
            )
        }

        if parsed.accepted {
            console.success("Notarized \(artifact.lastPathComponent)")
            return parsed
        }

        let log = parsed.submissionID.flatMap { fetchLog(submissionID: $0, profileName: profileName) }
        throw ParcelError(
            "Apple rejected \(artifact.lastPathComponent) with status '\(parsed.status)'.",
            detail: log ?? parsed.message ?? result.combinedOutput,
            hint: parsed.submissionID.map {
                "Full log: xcrun notarytool log \($0) --keychain-profile \(profileName)"
            }
        )
    }

    private func fetchLog(submissionID: String, profileName: String) -> String? {
        guard let (launchPath, prefix) = try? notarytool() else { return nil }
        guard let result = try? Shell.run(launchPath, prefix + [
            "log", submissionID, "--keychain-profile", profileName,
        ]), result.succeeded else { return nil }

        let text = result.trimmedOutput
        return text.isEmpty ? nil : text
    }

    func parse(_ json: String) -> NotarizationResult? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = object["status"] as? String
        else { return nil }

        return NotarizationResult(
            submissionID: object["id"] as? String,
            status: status,
            message: object["message"] as? String
        )
    }

    // MARK: Stapling

    /// Attaches the notarization ticket so the artifact validates offline.
    public func staple(_ artifact: URL) throws {
        let stapler = try Toolchain.shared.path(for: .stapler).map { ($0, [String]()) }
            ?? (Toolchain.shared.require(.xcrun), ["stapler"])

        try Shell.check(
            stapler.0, stapler.1 + ["staple", artifact.path],
            failureMessage: "Could not staple the notarization ticket to \(artifact.lastPathComponent).",
            hint: "Apple sometimes needs a minute to publish the ticket after accepting a submission."
        )
        Console.shared.success("Stapled \(artifact.lastPathComponent)")
    }

    /// Confirms the stapled artifact is what the system will accept.
    public func verify(_ artifact: URL) throws {
        let stapler = try Toolchain.shared.path(for: .stapler).map { ($0, [String]()) }
            ?? (Toolchain.shared.require(.xcrun), ["stapler"])

        try Shell.check(
            stapler.0, stapler.1 + ["validate", artifact.path],
            failureMessage: "\(artifact.lastPathComponent) has no valid notarization ticket."
        )

        guard let spctl = Toolchain.shared.path(for: .spctl) else { return }
        let type = artifact.pathExtension.lowercased() == "pkg" ? "install" : "open"
        var arguments = ["--assess", "--type", type, "--verbose=2"]
        if type == "open" { arguments += ["--context", "context:primary-signature"] }
        arguments.append(artifact.path)

        let assessment = try Shell.run(spctl, arguments)
        if assessment.succeeded {
            Console.shared.success("Gatekeeper accepts \(artifact.lastPathComponent)")
        } else {
            Console.shared.warning("Gatekeeper did not accept \(artifact.lastPathComponent).")
            Console.shared.detail(assessment.combinedOutput)
        }
    }
}

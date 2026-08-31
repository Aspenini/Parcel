import Foundation

/// Assembles the installer package: component packages, installer resources,
/// a distribution file and finally a signed product archive.
public struct PKGBuilder {
    public var configuration: ParcelConfiguration
    public var signer: CodeSigner?

    public init(configuration: ParcelConfiguration, signer: CodeSigner?) {
        self.configuration = configuration
        self.signer = signer
    }

    public func build(plan: StagingPlan) throws -> URL {
        let console = Console.shared
        let buildDirectory = configuration.buildDirectory

        let packagesDirectory = buildDirectory.appendingPathComponent("packages")
        let componentPackages = try ComponentBuilder(configuration: configuration).build(
            components: plan.components,
            scriptsDirectory: plan.scriptsDirectory,
            into: packagesDirectory
        )
        console.detail("\(componentPackages.count) component package(s)")

        let resources = try InstallerResourceBuilder(configuration: configuration)
            .stage(into: buildDirectory.appendingPathComponent("resources"))

        let distribution = buildDirectory.appendingPathComponent("distribution.xml")
        try DistributionBuilder(
            configuration: configuration,
            components: plan.components,
            resources: resources
        ).write(to: distribution)

        let output = configuration.pkgURL
        try FileSystem.createDirectory(output.deletingLastPathComponent())
        try FileSystem.remove(output)

        var arguments = [
            "--distribution", distribution.path,
            "--package-path", packagesDirectory.path,
        ]
        if let resourceDirectory = resources.directory {
            arguments += ["--resources", resourceDirectory.path]
        }
        if let signer, configuration.signing.enabled {
            let identity = try signer.installerIdentity()
            arguments += ["--sign", identity.name]
            console.detail("signing installer with \(identity.name)")
        }
        arguments.append(output.path)

        let productbuild = try Toolchain.shared.require(.productbuild)
        try Shell.check(
            productbuild, arguments,
            failureMessage: "productbuild failed.",
            hint: "Run again with --verbose to see the full output."
        )

        return output
    }

    /// Confirms the finished package carries a usable signature. Gatekeeper is
    /// the thing that actually decides, so ask it rather than trusting the
    /// build steps.
    public func verify(_ package: URL) throws {
        let console = Console.shared
        guard configuration.signing.enabled else { return }

        if let pkgutil = Toolchain.shared.path(for: .pkgutil) {
            let result = try Shell.run(pkgutil, ["--check-signature", package.path])
            guard result.succeeded else {
                throw ParcelError(
                    "The built package is not correctly signed.",
                    detail: result.combinedOutput
                )
            }
            console.detail(result.trimmedOutput)
        }

        guard let spctl = Toolchain.shared.path(for: .spctl) else { return }
        let assessment = try Shell.run(spctl, ["--assess", "--type", "install", "--verbose=2", package.path])
        if assessment.succeeded {
            console.success("Gatekeeper accepts \(package.lastPathComponent)")
        } else if configuration.notarization.enabled {
            // Before notarization completes this is expected, so only mention
            // it rather than failing the build.
            console.detail("gatekeeper: \(assessment.combinedOutput)")
        } else {
            console.warning(
                "Gatekeeper does not yet accept \(package.lastPathComponent); it has not been notarized."
            )
        }
    }
}

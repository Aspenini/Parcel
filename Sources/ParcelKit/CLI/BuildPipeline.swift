import Foundation

public struct BuildOptions {
    public var dryRun = false
    public var skipNotarization = false
    public var keepIntermediates = false

    public init(dryRun: Bool = false, skipNotarization: Bool = false, keepIntermediates: Bool = false) {
        self.dryRun = dryRun
        self.skipNotarization = skipNotarization
        self.keepIntermediates = keepIntermediates
    }
}

/// The release flow: stage, sign the payload, build the artifacts, sign them,
/// send them to Apple, staple the result and check it.
///
/// The package is notarized and stapled before a disk image is built around it,
/// so a package extracted from the image carries its own ticket.
public struct BuildPipeline {
    public var configuration: ParcelConfiguration
    public var options: BuildOptions

    public init(configuration: ParcelConfiguration, options: BuildOptions = BuildOptions()) {
        self.configuration = configuration
        self.options = options
    }

    private var notarizing: Bool {
        configuration.notarization.enabled && !options.skipNotarization
    }

    // MARK: Run

    @discardableResult
    public func run() throws -> [URL] {
        let console = Console.shared
        let started = Date()

        console.blank()
        console.line(console.bold(configuration.package.name) + " " + console.dim(configuration.package.version))
        console.line(console.dim(FileSystem.displayPath(configuration.sourceURL)))
        console.blank()

        let stager = Stager(configuration: configuration)

        console.step("Staging")
        let plan = try console.indented { try stager.stage() }
        try console.indented {
            for item in plan.allItems {
                console.line(console.dim(FileSystem.displayPath(item.source) + "  →  " + item.installPath))
            }
            console.success("\(plan.allItems.count) item\(plan.allItems.count == 1 ? "" : "s") staged")
        }

        let signer = configuration.signing.enabled ? CodeSigner(configuration: configuration) : nil
        if let signer {
            console.blank()
            console.step("Signing")
            try console.indented { try signPayload(plan: plan, signer: signer) }
        }

        var artifacts: [URL] = []

        if configuration.pkg.enabled {
            console.blank()
            console.step("Package")
            let package = try console.indented { () -> URL in
                let builder = PKGBuilder(configuration: configuration, signer: signer)
                let url = try builder.build(plan: plan)
                console.success(FileSystem.displayPath(url))
                try builder.verify(url)
                return url
            }
            if notarizing {
                console.blank()
                console.step("Notarizing \(package.lastPathComponent)")
                try console.indented { try notarize(package) }
            }
            artifacts.append(package)
        }

        if configuration.dmg.enabled {
            console.blank()
            console.step("Disk image")
            let image = try console.indented { () -> URL in
                let url = try DMGBuilder(configuration: configuration, signer: signer)
                    .build(plan: plan, packageURL: configuration.pkg.enabled ? configuration.pkgURL : nil)
                console.success(FileSystem.displayPath(url))
                return url
            }
            if notarizing {
                console.blank()
                console.step("Notarizing \(image.lastPathComponent)")
                try console.indented { try notarize(image) }
            }
            artifacts.append(image)
        }

        if !options.keepIntermediates {
            try? FileSystem.remove(configuration.buildDirectory)
        }

        report(artifacts: artifacts, elapsed: Date().timeIntervalSince(started))
        return artifacts
    }

    private func signPayload(plan: StagingPlan, signer: CodeSigner) throws {
        let console = Console.shared

        guard !plan.signTargets.isEmpty else {
            console.line(console.dim("nothing in the payload is marked for signing"))
            return
        }
        for target in plan.signTargets {
            try signer.sign(target)
            try signer.verify(target)
            console.success(target.lastPathComponent)
        }
    }

    private func notarize(_ artifact: URL) throws {
        let notarizer = Notarizer(configuration: configuration)
        try notarizer.submit(artifact)
        if configuration.notarization.staple {
            try notarizer.staple(artifact)
            try notarizer.verify(artifact)
        }
    }

    private func report(artifacts: [URL], elapsed: TimeInterval) {
        let console = Console.shared
        console.blank()

        let duration = String(format: "%.1fs", elapsed)
        console.line(console.green(console.bold("Built")) + " in " + duration)
        for artifact in artifacts {
            let size = FileSystem.formatSize(fileSize(artifact))
            console.indented {
                console.line(FileSystem.displayPath(artifact) + "  " + console.dim(size))
            }
        }
        console.blank()
    }

    private func fileSize(_ url: URL) -> Int64 {
        let attributes = try? FileSystem.manager.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    // MARK: Dry run

    /// Reports exactly what a build would do, without touching anything.
    public func printPlan() throws {
        let console = Console.shared
        let plan = try Stager(configuration: configuration).plan()

        console.blank()
        console.line(console.bold("Would stage:"))
        console.blank()
        for component in plan.components {
            if !component.isBase {
                console.line(console.dim("  [\(component.name)]"))
            }
            for item in component.items {
                console.line("  " + FileSystem.displayPath(item.source))
                var line = "      → " + item.installPath
                if let mode = item.mode { line += console.dim("  mode \(mode)") }
                console.line(line)
            }
        }

        if configuration.signing.enabled {
            console.blank()
            console.line(console.bold("Would sign:"))
            if plan.signTargets.isEmpty {
                console.line(console.dim("  nothing"))
            }
            for target in plan.signTargets {
                console.line("    " + target.lastPathComponent)
            }
            if configuration.pkg.enabled {
                console.line("    " + configuration.pkgFileName)
            }
            if configuration.dmg.enabled {
                console.line("    " + configuration.dmgFileName)
            }
        }

        console.blank()
        console.line(console.bold("Would build:"))
        if configuration.pkg.enabled {
            console.line("    " + FileSystem.displayPath(configuration.pkgURL))
        }
        if configuration.dmg.enabled {
            console.line("    " + FileSystem.displayPath(configuration.dmgURL))
            console.line(console.dim("        containing: \(configuration.effectiveDMGContents.rawValue)"))
        }

        if notarizing {
            console.blank()
            console.line(console.bold("Would notarize:"))
            if configuration.pkg.enabled { console.line("    " + configuration.pkgFileName) }
            if configuration.dmg.enabled { console.line("    " + configuration.dmgFileName) }
            if let profile = configuration.notarization.profile {
                console.line(console.dim("        using keychain profile '\(profile)'"))
            }
        }
        console.blank()
    }
}

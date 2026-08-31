import Foundation

public enum Parcel {
    public static let version = "0.1.0"

    /// Entry point. Returns the process exit status.
    public static func main(arguments: [String]) -> Int32 {
        let console = Console.shared

        do {
            let parsed = try ArgumentParser.parse(arguments)

            console.verbosity = parsed.verbosity
            if parsed.noColor { console.useColor = false }

            if parsed.showHelp {
                print(ArgumentParser.helpText())
                return 0
            }

            try run(parsed)
            return 0

        } catch let error as ValidationFailure {
            console.blank()
            console.line(console.red("\(error.errorCount) error\(error.errorCount == 1 ? "" : "s") found."))
            return 1

        } catch let error as ParcelError {
            console.blank()
            console.error(error.message)
            if let detail = error.detail, !detail.isEmpty {
                FileHandle.standardError.write(Data((detail + "\n").utf8))
            }
            if let hint = error.hint {
                FileHandle.standardError.write(Data((console.dim("hint: " + hint) + "\n").utf8))
            }
            return 1

        } catch {
            console.error(error.localizedDescription)
            return 1
        }
    }

    // MARK: Dispatch

    private static func run(_ parsed: ParsedArguments) throws {
        switch parsed.command {
        case .help:
            print(ArgumentParser.helpText())
        case .version:
            print("parcel \(version)")
        case .doctor:
            if !Doctor().run() { throw ValidationFailure(errorCount: 1) }
        case .credentials:
            try credentials(parsed)
        case .build:
            try build(parsed)
        case .check:
            try check(parsed)
        case .sign:
            try sign(parsed)
        case .notarize:
            try notarize(parsed)
        case .clean:
            try clean(parsed)
        }
    }

    private static func configuration(_ parsed: ParsedArguments) throws -> ParcelConfiguration {
        let url = try ConfigurationLoader.locate(parsed.configurationPath)
        return try ConfigurationLoader.loadStrict(
            url,
            defines: parsed.defines,
            outputOverride: parsed.outputOverride
        )
    }

    // MARK: Commands

    private static func build(_ parsed: ParsedArguments) throws {
        let configuration = try configuration(parsed)
        let options = BuildOptions(
            dryRun: parsed.dryRun,
            skipNotarization: parsed.skipNotarization,
            keepIntermediates: parsed.keepIntermediates
        )
        let pipeline = BuildPipeline(configuration: configuration, options: options)

        if parsed.dryRun {
            try pipeline.printPlan()
        } else {
            try pipeline.run()
        }
    }

    /// Validation only. Everything wrong is reported at once, because fixing
    /// one problem at a time is tedious.
    private static func check(_ parsed: ParsedArguments) throws {
        let console = Console.shared
        let url = try ConfigurationLoader.locate(parsed.configurationPath)
        let result = try ConfigurationLoader.load(
            url,
            defines: parsed.defines,
            outputOverride: parsed.outputOverride
        )

        console.blank()
        console.line(console.bold(FileSystem.displayPath(url)))
        console.blank()

        result.diagnostics.report()

        let errors = result.diagnostics.errors.count
        let warnings = result.diagnostics.warnings.count

        if errors > 0 {
            throw ValidationFailure(errorCount: errors)
        }

        try summarize(result.configuration)

        console.blank()
        if warnings > 0 {
            console.line(console.yellow("Valid, with \(warnings) warning\(warnings == 1 ? "" : "s")."))
        } else {
            console.success("Valid.")
        }
        console.blank()
    }

    private static func summarize(_ configuration: ParcelConfiguration) throws {
        let console = Console.shared
        let plan = try Stager(configuration: configuration).plan()

        console.line(
            configuration.package.name + " " + configuration.package.version
                + console.dim("  " + configuration.package.identifier)
        )
        console.blank()

        console.line(console.bold("Payload"))
        console.indented {
            for component in plan.components {
                if !component.isBase {
                    let requirement = component.required ? "required" : (component.enabledByDefault ? "optional, on by default" : "optional")
                    console.line(component.name + console.dim("  (\(requirement))"))
                }
                for item in component.items {
                    console.line(console.dim(item.installPath))
                }
            }
        }

        console.blank()
        console.line(console.bold("Would produce"))
        console.indented {
            if configuration.pkg.enabled {
                console.line(FileSystem.displayPath(configuration.pkgURL))
            }
            if configuration.dmg.enabled {
                console.line(
                    FileSystem.displayPath(configuration.dmgURL)
                        + console.dim("  containing the \(configuration.effectiveDMGContents.rawValue)")
                )
            }
        }

        console.blank()
        console.line(console.bold("Release"))
        console.indented {
            console.line("signing      " + (configuration.signing.enabled ? "enabled" : console.dim("disabled")))
            console.line("notarization " + (configuration.notarization.enabled ? "enabled" : console.dim("disabled")))
        }
    }

    private static func sign(_ parsed: ParsedArguments) throws {
        let console = Console.shared
        let configuration = try configuration(parsed)

        guard configuration.signing.enabled else {
            throw ParcelError(
                "[Signing] is not enabled in \(FileSystem.displayPath(configuration.sourceURL)).",
                hint: "Add [Signing] with Enabled=true."
            )
        }

        let plan = try Stager(configuration: configuration).stage()
        let signer = CodeSigner(configuration: configuration)

        console.blank()
        console.step("Signing")
        try console.indented {
            for target in plan.signTargets {
                try signer.sign(target)
                try signer.verify(target)
                console.success(target.lastPathComponent)
            }
            if plan.signTargets.isEmpty {
                console.line(console.dim("nothing in the payload is marked for signing"))
            }
            console.line(console.dim("signed copies are in " + FileSystem.displayPath(configuration.buildDirectory)))
        }
        console.blank()
    }

    /// Notarizes artifacts that a previous build already produced, which is what
    /// you want after a build that ran with --no-notarize.
    private static func notarize(_ parsed: ParsedArguments) throws {
        let console = Console.shared
        let configuration = try configuration(parsed)

        guard configuration.notarization.enabled else {
            throw ParcelError(
                "[Notarization] is not enabled in \(FileSystem.displayPath(configuration.sourceURL)).",
                hint: "Add [Notarization] with Enabled=true and a Profile."
            )
        }

        var artifacts: [URL] = []
        if configuration.pkg.enabled { artifacts.append(configuration.pkgURL) }
        if configuration.dmg.enabled { artifacts.append(configuration.dmgURL) }

        let missing = artifacts.filter { !FileSystem.exists($0) }
        guard missing.isEmpty else {
            throw ParcelError(
                "Nothing to notarize: \(missing.map(\.lastPathComponent).joined(separator: ", ")) not built yet.",
                hint: "Run 'parcel build \(FileSystem.displayPath(configuration.sourceURL))' first."
            )
        }

        let notarizer = Notarizer(configuration: configuration)
        for artifact in artifacts {
            console.blank()
            console.step(artifact.lastPathComponent)
            try console.indented {
                try notarizer.submit(artifact)
                if configuration.notarization.staple {
                    try notarizer.staple(artifact)
                    try notarizer.verify(artifact)
                }
            }
        }
        console.blank()
    }

    /// Removes what Parcel produced. Intermediates go by default; the finished
    /// artifacts only with --all, since they are the point of the exercise.
    private static func clean(_ parsed: ParsedArguments) throws {
        let console = Console.shared
        let url = try ConfigurationLoader.locate(parsed.configurationPath)

        // Cleaning must work even when the configuration no longer validates,
        // so errors are tolerated here as long as the file parsed.
        let result = try ConfigurationLoader.load(
            url,
            defines: parsed.defines,
            outputOverride: parsed.outputOverride,
            checkCertificates: false
        )
        let configuration = result.configuration

        var removed: [URL] = []

        if FileSystem.exists(configuration.buildDirectory) {
            try FileSystem.remove(configuration.buildDirectory)
            removed.append(configuration.buildDirectory)
        }

        if parsed.removeArtifacts {
            for artifact in [configuration.pkgURL, configuration.dmgURL] where FileSystem.exists(artifact) {
                try FileSystem.remove(artifact)
                removed.append(artifact)
            }
        }

        console.blank()
        if removed.isEmpty {
            console.line("Nothing to clean.")
        } else {
            for item in removed {
                console.success("Removed " + FileSystem.displayPath(item))
            }
            if !parsed.removeArtifacts {
                console.line(console.dim("Built artifacts were kept; use --all to remove them too."))
            }
        }
        console.blank()
    }

    private static func credentials(_ parsed: ParsedArguments) throws {
        let console = Console.shared

        guard let subcommand = parsed.operands.first else {
            console.line("Usage:")
            console.line("  parcel credentials add <profile>")
            console.line("  parcel credentials check <profile>")
            console.line("  parcel credentials remove <profile>")
            console.blank()
            console.line(console.dim("Profiles live in the keychain, so a .parcel file only ever names one."))
            return
        }

        let name = parsed.operands.dropFirst().first

        switch subcommand.lowercased() {
        case "add":
            guard let name else { throw ParcelError("'parcel credentials add' needs a profile name.") }
            try Credentials.add(profile: name)
        case "check":
            guard let name else { throw ParcelError("'parcel credentials check' needs a profile name.") }
            try Credentials.check(profile: name)
        case "remove", "delete":
            guard let name else { throw ParcelError("'parcel credentials remove' needs a profile name.") }
            try Credentials.remove(profile: name)
        default:
            throw ParcelError(
                "Unknown credentials subcommand '\(subcommand)'.",
                hint: "Use add, check or remove."
            )
        }
    }
}

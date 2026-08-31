import Foundation

public enum Command: String, CaseIterable {
    case build
    case check
    case sign
    case notarize
    case clean
    case doctor
    case credentials
    case help
    case version

    /// Commands that operate on a `.parcel` file.
    public var needsConfiguration: Bool {
        switch self {
        case .build, .check, .sign, .notarize, .clean: return true
        case .doctor, .credentials, .help, .version: return false
        }
    }

    public var summary: String {
        switch self {
        case .build: return "Stage, sign, package and notarize a release"
        case .check: return "Validate a configuration without building"
        case .sign: return "Stage and sign the payload only"
        case .notarize: return "Notarize and staple artifacts that were already built"
        case .clean: return "Remove build intermediates"
        case .doctor: return "Check that this machine can build, sign and notarize"
        case .credentials: return "Manage keychain-backed notarization profiles"
        case .help: return "Show this help"
        case .version: return "Show the Parcel version"
        }
    }
}

public struct ParsedArguments {
    public var command: Command = .help
    public var configurationPath: String?
    /// Positional arguments after the command that are not a configuration
    /// path, used by `credentials`.
    public var operands: [String] = []

    public var dryRun = false
    public var verbosity: Verbosity = .normal
    public var defines: [String: String] = [:]
    public var outputOverride: String?
    public var keepIntermediates = false
    public var skipNotarization = false
    public var removeArtifacts = false
    public var noColor = false
    public var showHelp = false
}

public enum ArgumentParser {
    public static func parse(_ arguments: [String]) throws -> ParsedArguments {
        var parsed = ParsedArguments()
        var positionals: [String] = []
        var index = 0

        func next(_ flag: String) throws -> String {
            index += 1
            guard index < arguments.count else {
                throw ParcelError("\(flag) needs a value.")
            }
            return arguments[index]
        }

        while index < arguments.count {
            let argument = arguments[index]

            switch argument {
            case "--dry-run", "-n":
                parsed.dryRun = true
            case "--verbose", "-v":
                parsed.verbosity = .verbose
            case "--quiet", "-q":
                parsed.verbosity = .quiet
            case "--keep-intermediates":
                parsed.keepIntermediates = true
            case "--no-notarize":
                parsed.skipNotarization = true
            case "--all":
                parsed.removeArtifacts = true
            case "--no-color":
                parsed.noColor = true
            case "--help", "-h":
                parsed.showHelp = true
            case "--version", "-V":
                parsed.command = .version
                return parsed
            case "--output", "-o":
                parsed.outputOverride = try next(argument)
            case "--define", "-D":
                let definition = try next(argument)
                guard let separator = definition.firstIndex(of: "=") else {
                    throw ParcelError(
                        "--define expects NAME=VALUE, but found '\(definition)'."
                    )
                }
                let name = String(definition[definition.startIndex..<separator])
                parsed.defines[name] = String(definition[definition.index(after: separator)...])
            default:
                if argument.hasPrefix("-"), argument.count > 1 {
                    throw ParcelError(
                        "Unknown option '\(argument)'.",
                        hint: "Run 'parcel help' to see the available options."
                    )
                }
                positionals.append(argument)
            }
            index += 1
        }

        guard let first = positionals.first else {
            parsed.command = .help
            return parsed
        }
        guard let command = Command(rawValue: first.lowercased()) else {
            throw ParcelError(
                "Unknown command '\(first)'.",
                hint: "Commands: " + Command.allCases.filter { $0 != .help }.map(\.rawValue).joined(separator: ", ")
            )
        }
        parsed.command = command

        let rest = Array(positionals.dropFirst())
        if command.needsConfiguration {
            parsed.configurationPath = rest.first
            parsed.operands = Array(rest.dropFirst())
        } else {
            parsed.operands = rest
        }
        return parsed
    }

    public static func helpText() -> String {
        let console = Console.shared
        var lines: [String] = []

        lines.append(console.bold("parcel") + " — a scriptable installer and distribution builder for macOS")
        lines.append("")
        lines.append(console.bold("Usage"))
        lines.append("  parcel <command> [configuration] [options]")
        lines.append("")
        lines.append(console.bold("Commands"))
        for command in Command.allCases {
            lines.append("  " + command.rawValue.padding(toLength: 13, withPad: " ", startingAt: 0) + command.summary)
        }
        lines.append("")
        lines.append(console.bold("Options"))
        let options: [(String, String)] = [
            ("-n, --dry-run", "Report what a build would do, without doing it"),
            ("-v, --verbose", "Show the native commands and their output"),
            ("-q, --quiet", "Print only errors"),
            ("-o, --output <dir>", "Override [Package] OutputDirectory"),
            ("-D, --define <k>=<v>", "Set a {Variable} available to the configuration"),
            ("    --no-notarize", "Build and sign, but skip Apple"),
            ("    --keep-intermediates", "Leave the staging directory in place"),
            ("    --all", "With clean, also remove the built artifacts"),
            ("    --no-color", "Disable coloured output"),
            ("-h, --help", "Show this help"),
        ]
        for (flag, description) in options {
            lines.append("  " + flag.padding(toLength: 26, withPad: " ", startingAt: 0) + description)
        }
        lines.append("")
        lines.append(console.bold("Examples"))
        lines.append("  parcel build packaging/release.parcel")
        lines.append("  parcel check packaging/release.parcel")
        lines.append("  parcel build packaging/release.parcel --dry-run")
        lines.append("  parcel credentials add parcel-release")
        lines.append("  parcel doctor")
        lines.append("")
        lines.append(console.dim("A configuration may be omitted when the project holds exactly one .parcel file."))
        return lines.joined(separator: "\n")
    }
}

import Foundation

/// Finds, parses and validates a `.parcel` file.
public enum ConfigurationLoader {
    /// Directories searched when no configuration is named on the command line.
    static let searchDirectories = [".", "packaging", "installer", "dist/config", "macos"]

    /// Resolves the configuration to operate on. Naming one is normal; when it
    /// is omitted Parcel looks in the places projects conventionally keep them.
    public static func locate(_ path: String?) throws -> URL {
        if let path {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
            if FileSystem.isDirectory(url) {
                let found = configurations(in: url)
                return try single(found, describing: FileSystem.displayPath(url))
            }
            guard FileSystem.exists(url) else {
                throw ParcelError(
                    "No configuration file at \(path).",
                    hint: url.pathExtension.isEmpty ? "Parcel configurations use the .parcel extension." : nil
                )
            }
            return url
        }

        let cwd = URL(fileURLWithPath: FileSystem.manager.currentDirectoryPath)
        var found: [URL] = []
        for directory in searchDirectories {
            found += configurations(in: cwd.appendingPathComponent(directory))
        }
        guard !found.isEmpty else {
            throw ParcelError(
                "No .parcel configuration found.",
                hint: "Name one explicitly, for example: parcel build packaging/release.parcel"
            )
        }
        return try single(found, describing: "this project")
    }

    private static func configurations(in directory: URL) -> [URL] {
        guard FileSystem.isDirectory(directory) else { return [] }
        let entries = (try? FileSystem.manager.contentsOfDirectory(atPath: directory.path)) ?? []
        return entries
            .filter { $0.hasSuffix(".parcel") && !$0.hasPrefix(".") }
            .sorted()
            .map { directory.appendingPathComponent($0).standardizedFileURL }
    }

    /// A project may hold several packaging targets, so an ambiguous match is
    /// reported rather than guessed at.
    private static func single(_ found: [URL], describing subject: String) throws -> URL {
        if found.count == 1 { return found[0] }
        if found.isEmpty {
            throw ParcelError("No .parcel configuration in \(subject).")
        }
        throw ParcelError(
            "\(subject) has more than one configuration.",
            detail: found.map { "    " + FileSystem.displayPath($0) }.joined(separator: "\n"),
            hint: "Name the one you want, for example: parcel build \(FileSystem.displayPath(found[0]))"
        )
    }

    /// Variables available to every configuration, before the environment and
    /// any `--define` values are layered on top.
    public static func builtinVariables(for url: URL) -> [String: String] {
        [
            "ConfigurationDirectory": url.deletingLastPathComponent().path,
            "ConfigurationName": url.deletingPathExtension().lastPathComponent,
        ]
    }

    public struct LoadResult {
        public var configuration: ParcelConfiguration
        public var diagnostics: DiagnosticBag
    }

    /// Parses and validates. Diagnostics are returned rather than printed so
    /// each command can present them in its own way.
    public static func load(
        _ url: URL,
        defines: [String: String] = [:],
        outputOverride: String? = nil,
        checkCertificates: Bool = true
    ) throws -> LoadResult {
        let bag = DiagnosticBag()

        var variables = VariableTable(builtinVariables(for: url))
        variables.merge(VariableTable.fromEnvironment().asDictionary)
        variables.merge(defines)

        let document = try ParcelParser.parse(contentsOf: url, into: bag)
        var configuration = ConfigurationDecoder.decode(document, variables: variables, into: bag)

        if let outputOverride {
            configuration.package.outputDirectory = FileSystem.resolve(
                outputOverride,
                relativeTo: URL(fileURLWithPath: FileSystem.manager.currentDirectoryPath)
            )
        }

        // Validation reads the filesystem and the keychain, both of which only
        // make sense once the file itself parsed cleanly.
        if !bag.hasErrors {
            Validator(configuration: configuration, checkCertificates: checkCertificates).validate(into: bag)
        }

        return LoadResult(configuration: configuration, diagnostics: bag)
    }

    /// Loads and fails if anything is wrong, after printing every diagnostic.
    public static func loadStrict(
        _ url: URL,
        defines: [String: String] = [:],
        outputOverride: String? = nil
    ) throws -> ParcelConfiguration {
        let result = try load(url, defines: defines, outputOverride: outputOverride)
        result.diagnostics.report()
        if result.diagnostics.hasErrors {
            throw ValidationFailure(errorCount: result.diagnostics.errors.count)
        }
        return result.configuration
    }
}

extension VariableTable {
    var asDictionary: [String: String] {
        var out: [String: String] = [:]
        for name in names {
            out[name] = self[name]
        }
        return out
    }
}

import Foundation

// MARK: - Diagnostics

public struct SourceLocation: Equatable, CustomStringConvertible {
    public var file: URL
    public var line: Int

    public init(file: URL, line: Int) {
        self.file = file
        self.line = line
    }

    public var description: String {
        "\(FileSystem.displayPath(file)):\(line)"
    }
}

public struct Diagnostic {
    public enum Severity: String {
        case error
        case warning
    }

    public var severity: Severity
    public var message: String
    public var location: SourceLocation?
    public var hint: String?

    public init(_ severity: Severity, _ message: String, at location: SourceLocation? = nil, hint: String? = nil) {
        self.severity = severity
        self.message = message
        self.location = location
        self.hint = hint
    }

    public static func error(_ message: String, at location: SourceLocation? = nil, hint: String? = nil) -> Diagnostic {
        Diagnostic(.error, message, at: location, hint: hint)
    }

    public static func warning(_ message: String, at location: SourceLocation? = nil, hint: String? = nil) -> Diagnostic {
        Diagnostic(.warning, message, at: location, hint: hint)
    }
}

/// Collects diagnostics so parsing and validation can report everything wrong
/// with a configuration in one pass rather than failing on the first problem.
public final class DiagnosticBag {
    public private(set) var diagnostics: [Diagnostic] = []

    public init() {}

    public func add(_ diagnostic: Diagnostic) {
        diagnostics.append(diagnostic)
    }

    public var errors: [Diagnostic] { diagnostics.filter { $0.severity == .error } }
    public var warnings: [Diagnostic] { diagnostics.filter { $0.severity == .warning } }
    public var hasErrors: Bool { !errors.isEmpty }

    /// Prints every diagnostic in file order, so reading the report top to
    /// bottom matches reading the configuration top to bottom.
    public func report(to console: Console = .shared) {
        let ordered = diagnostics.enumerated().sorted { left, right in
            let leftLine = left.element.location?.line ?? 0
            let rightLine = right.element.location?.line ?? 0
            if leftLine != rightLine { return leftLine < rightLine }
            return left.offset < right.offset
        }.map(\.element)

        for diagnostic in ordered {
            let prefix = diagnostic.location.map { "\($0): " } ?? ""
            switch diagnostic.severity {
            case .error:
                console.error(prefix + diagnostic.message)
            case .warning:
                console.warning(prefix + diagnostic.message)
            }
            if let hint = diagnostic.hint {
                console.line(console.dim("       hint: " + hint))
            }
        }
    }
}

// MARK: - Settings

public struct PackageSettings {
    public var name: String = ""
    public var identifier: String = ""
    public var version: String = ""
    public var outputDirectory: URL
    public var nameLocation: SourceLocation?
    public var identifierLocation: SourceLocation?
    public var versionLocation: SourceLocation?

    public init(outputDirectory: URL) {
        self.outputDirectory = outputDirectory
    }

    /// Filesystem-safe stem shared by every artifact this configuration builds.
    public var artifactStem: String {
        let stem = version.isEmpty ? name : "\(name)-\(version)"
        return stem.replacingOccurrences(of: "/", with: "-")
    }
}

public struct ApplicationSettings {
    public var source: String
    public var destination: String?
    public var sign: Bool?
    public var location: SourceLocation

    public init(source: String, destination: String?, sign: Bool?, location: SourceLocation) {
        self.source = source
        self.destination = destination
        self.sign = sign
        self.location = location
    }
}

public struct ScriptSettings {
    public var preInstall: String?
    public var postInstall: String?
    public var preInstallLocation: SourceLocation?
    public var postInstallLocation: SourceLocation?

    public init() {}

    public var isEmpty: Bool { preInstall == nil && postInstall == nil }
}

public struct InstallerSettings {
    public var welcome: String?
    public var readme: String?
    public var license: String?
    public var conclusion: String?
    public var background: String?
    public var title: String?
    public var allowCustomization: Bool = true
    public var locations: [String: SourceLocation] = [:]

    public init() {}

    public var isEmpty: Bool {
        welcome == nil && readme == nil && license == nil && conclusion == nil && background == nil
    }
}

public struct SigningSettings {
    public var enabled: Bool = false
    public var teamID: String?
    public var applicationIdentity: String?
    public var installerIdentity: String?
    public var entitlements: String?
    public var hardenedRuntime: Bool = true
    public var timestamp: Bool = true
    public var location: SourceLocation?

    public init() {}
}

public struct NotarizationSettings {
    public var enabled: Bool = false
    public var profile: String?
    public var staple: Bool = true
    public var location: SourceLocation?

    public init() {}
}

public struct PKGSettings {
    public var enabled: Bool = true
    public var fileName: String?
    public var installLocation: String = "/"
    public var location: SourceLocation?

    public init() {}
}

public enum DMGContents: String {
    /// The built installer package.
    case pkg
    /// The application bundle, with the usual drag-to-Applications layout.
    case application
    /// The whole staged payload, laid out as it would be installed.
    case payload
}

public struct DMGSettings {
    public var enabled: Bool = false
    public var contents: DMGContents?
    public var volumeName: String?
    public var volumeIcon: String?
    public var background: String?
    public var fileName: String?
    public var windowWidth: Int = 640
    public var windowHeight: Int = 400
    public var iconSize: Int = 96
    public var appPosition: Point?
    public var applicationsPosition: Point?
    public var applicationsSymlink: Bool?
    public var compressed: Bool = true
    public var location: SourceLocation?

    public init() {}

    /// True when the configuration asks for anything beyond a plain image, in
    /// which case the image has to be mounted and arranged in the Finder.
    public var needsCustomLayout: Bool {
        background != nil || appPosition != nil || applicationsPosition != nil || volumeIcon != nil
    }
}

public struct Point: Equatable {
    public var x: Int
    public var y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    public static func parse(_ text: String) -> Point? {
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let x = Int(parts[0]), let y = Int(parts[1]) else { return nil }
        return Point(x: x, y: y)
    }
}

// MARK: - Configuration

/// A fully decoded `.parcel` file. Paths are still stored as written; they are
/// resolved against `baseDirectory` at use time.
public struct ParcelConfiguration {
    public var sourceURL: URL
    public var baseDirectory: URL
    public var package: PackageSettings
    public var application: ApplicationSettings?
    public var files: [FilePayload] = []
    public var components: [ComponentSpec] = []
    public var scripts = ScriptSettings()
    public var installer = InstallerSettings()
    public var signing = SigningSettings()
    public var notarization = NotarizationSettings()
    public var pkg = PKGSettings()
    public var dmg = DMGSettings()

    public init(sourceURL: URL, baseDirectory: URL, package: PackageSettings) {
        self.sourceURL = sourceURL
        self.baseDirectory = baseDirectory
        self.package = package
    }

    public func resolve(_ path: String) -> URL {
        FileSystem.resolve(path, relativeTo: baseDirectory)
    }

    /// Where intermediate build products live. Kept beside the output directory
    /// so `parcel clean` has one predictable place to remove.
    public var buildDirectory: URL {
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        return package.outputDirectory
            .appendingPathComponent(".parcel")
            .appendingPathComponent(stem)
    }

    /// The effective DMG payload, filling in the default the user did not state.
    public var effectiveDMGContents: DMGContents {
        if let contents = dmg.contents { return contents }
        if pkg.enabled { return .pkg }
        if application != nil { return .application }
        return .payload
    }

    public var pkgFileName: String {
        pkg.fileName ?? "\(package.artifactStem).pkg"
    }

    public var dmgFileName: String {
        dmg.fileName ?? "\(package.artifactStem).dmg"
    }

    public var pkgURL: URL {
        package.outputDirectory.appendingPathComponent(pkgFileName)
    }

    public var dmgURL: URL {
        package.outputDirectory.appendingPathComponent(dmgFileName)
    }
}

import Foundation

/// Locates the native tools Parcel drives. Some of them (`notarytool`,
/// `stapler`) live inside the active developer directory rather than on the
/// base system and have to be found through `xcrun`.
public final class Toolchain {
    public static let shared = Toolchain()

    private var cache: [String: String?] = [:]
    private let lock = NSLock()

    public init() {}

    public enum Tool: String, CaseIterable {
        case pkgbuild
        case productbuild
        case productsign
        case hdiutil
        case codesign
        case spctl
        case pkgutil
        case security
        case notarytool
        case stapler
        case xcrun
        case osascript
        case ditto
        case chmod
        case xattr
        case sips
        case rez = "Rez"
        case setfile = "SetFile"

        /// Tools that ship with Xcode rather than the base system.
        public var requiresDeveloperDirectory: Bool {
            switch self {
            case .notarytool, .stapler, .rez, .setfile: return true
            default: return false
            }
        }

        public var displayName: String { rawValue }
    }

    /// Absolute path for a tool, or nil when it is not installed.
    public func path(for tool: Tool) -> String? {
        lock.lock()
        if let cached = cache[tool.rawValue] { lock.unlock(); return cached }
        lock.unlock()

        var resolved: String? = nil
        if !tool.requiresDeveloperDirectory {
            for directory in ["/usr/bin/", "/bin/", "/usr/sbin/", "/sbin/"] {
                let candidate = directory + tool.rawValue
                if FileManager.default.isExecutableFile(atPath: candidate) {
                    resolved = candidate
                    break
                }
            }
        }
        if resolved == nil { resolved = searchPATH(tool.rawValue) }
        if resolved == nil { resolved = xcrunPath(for: tool.rawValue) }

        lock.lock(); cache[tool.rawValue] = resolved; lock.unlock()
        return resolved
    }

    /// Absolute path, or a `ParcelError` naming what is missing and how to get it.
    public func require(_ tool: Tool) throws -> String {
        guard let path = path(for: tool) else {
            throw ParcelError(
                "Required tool '\(tool.rawValue)' was not found.",
                hint: tool.requiresDeveloperDirectory
                    ? "It ships with Xcode. Run 'parcel doctor' to check the toolchain."
                    : "Install the Xcode Command Line Tools with 'xcode-select --install'."
            )
        }
        return path
    }

    private func xcrunPath(for name: String) -> String? {
        guard let xcrun = searchPATH("xcrun") ?? existing("/usr/bin/xcrun") else { return nil }
        guard let result = try? Shell.run(xcrun, ["-f", name]), result.succeeded else { return nil }
        let candidate = result.trimmedOutput
        return candidate.isEmpty ? nil : candidate
    }

    private func existing(_ path: String) -> String? {
        FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    private func searchPATH(_ name: String) -> String? {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        for directory in path.split(separator: ":") {
            let candidate = String(directory) + "/" + name
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    /// The selected developer directory, when there is one.
    public func developerDirectory() -> String? {
        guard let xcodeSelect = searchPATH("xcode-select") ?? existing("/usr/bin/xcode-select") else { return nil }
        guard let result = try? Shell.run(xcodeSelect, ["-p"]), result.succeeded else { return nil }
        let value = result.trimmedOutput
        return value.isEmpty ? nil : value
    }

    public func macOSVersion() -> OperatingSystemVersion {
        ProcessInfo.processInfo.operatingSystemVersion
    }
}

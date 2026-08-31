import Foundation

/// Filesystem helpers shared by staging, packaging and image building.
public enum FileSystem {
    public static var manager: FileManager { FileManager.default }

    // MARK: Inspection

    public static func exists(_ url: URL) -> Bool {
        manager.fileExists(atPath: url.path)
    }

    public static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        let found = manager.fileExists(atPath: url.path, isDirectory: &isDir)
        return found && isDir.boolValue
    }

    public static func isExecutable(_ url: URL) -> Bool {
        manager.isExecutableFile(atPath: url.path)
    }

    /// True for a directory that looks like a bundle (`.app`, `.framework`,
    /// `.xpc`, …), which must be copied and signed as a unit.
    public static func isBundle(_ url: URL) -> Bool {
        let bundleExtensions: Set<String> = [
            "app", "framework", "xpc", "appex", "bundle", "plugin", "kext", "systemextension", "qlgenerator", "prefpane",
        ]
        return isDirectory(url) && bundleExtensions.contains(url.pathExtension.lowercased())
    }

    // MARK: Mutation

    public static func createDirectory(_ url: URL) throws {
        do {
            try manager.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw ParcelError(
                "Could not create directory \(url.path).",
                detail: error.localizedDescription
            )
        }
    }

    public static func remove(_ url: URL) throws {
        guard exists(url) else { return }
        do {
            try manager.removeItem(at: url)
        } catch {
            throw ParcelError("Could not remove \(url.path).", detail: error.localizedDescription)
        }
    }

    /// Recreates `url` as an empty directory.
    public static func resetDirectory(_ url: URL) throws {
        try remove(url)
        try createDirectory(url)
    }

    /// Copies preserving metadata. `ditto` is used because it keeps extended
    /// attributes and resource forks that matter inside signed bundles.
    public static func copy(from source: URL, to destination: URL) throws {
        try createDirectory(destination.deletingLastPathComponent())
        try remove(destination)
        let ditto = try Toolchain.shared.require(.ditto)
        try Shell.check(
            ditto, ["--noqtn", source.path, destination.path],
            failureMessage: "Could not copy \(source.path) to \(destination.path)."
        )
    }

    public static func setMode(_ mode: String, on url: URL) throws {
        guard let value = UInt16(mode, radix: 8) else {
            throw ParcelError("'\(mode)' is not a valid octal file mode.")
        }
        do {
            try manager.setAttributes([.posixPermissions: NSNumber(value: value)], ofItemAtPath: url.path)
        } catch {
            throw ParcelError("Could not set mode \(mode) on \(url.path).", detail: error.localizedDescription)
        }
    }

    public static func write(_ text: String, to url: URL) throws {
        try createDirectory(url.deletingLastPathComponent())
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            throw ParcelError("Could not write \(url.path).", detail: error.localizedDescription)
        }
    }

    public static func createSymlink(at url: URL, pointingTo target: String) throws {
        try remove(url)
        do {
            try manager.createSymbolicLink(atPath: url.path, withDestinationPath: target)
        } catch {
            throw ParcelError("Could not create symlink \(url.path) -> \(target).", detail: error.localizedDescription)
        }
    }

    // MARK: Extended attributes

    /// Attributes macOS attaches to files as they are copied around. They carry
    /// no meaning inside a package, but `pkgbuild` has to preserve them as
    /// AppleDouble sidecars, so the payload ends up littered with `._` entries.
    /// Signatures and anything else the developer put there are left alone.
    static let noisyExtendedAttributes: Set<String> = [
        "com.apple.provenance",
        "com.apple.quarantine",
        "com.apple.macl",
        "com.apple.lastuseddate#PS",
        "com.apple.FinderInfo",
    ]

    static let noisyExtendedAttributePrefixes = ["com.apple.metadata:"]

    /// Removes the noisy attributes from a staged item and everything below it.
    public static func stripNoisyExtendedAttributes(at url: URL) {
        stripNoisyExtendedAttributes(atPath: url.path)
        for child in recursiveContents(of: url) {
            stripNoisyExtendedAttributes(atPath: child.path)
        }
    }

    private static func stripNoisyExtendedAttributes(atPath path: String) {
        for name in extendedAttributeNames(atPath: path) where isNoisy(name) {
            _ = removexattr(path, name, XATTR_NOFOLLOW)
        }
    }

    private static func isNoisy(_ name: String) -> Bool {
        noisyExtendedAttributes.contains(name)
            || noisyExtendedAttributePrefixes.contains { name.hasPrefix($0) }
    }

    static func extendedAttributeNames(atPath path: String) -> [String] {
        let length = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        guard length > 0 else { return [] }

        var buffer = [CChar](repeating: 0, count: length)
        guard listxattr(path, &buffer, length, XATTR_NOFOLLOW) == length else { return [] }

        // The buffer is a run of NUL-terminated names.
        return buffer.split(separator: 0, omittingEmptySubsequences: true).compactMap { fragment in
            String(bytes: fragment.map { UInt8(bitPattern: $0) }, encoding: .utf8)
        }
    }

    // MARK: Traversal

    /// Every regular file and symlink below `url`, depth-first.
    public static func recursiveContents(of url: URL) -> [URL] {
        guard let enumerator = manager.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: []
        ) else { return [] }
        var results: [URL] = []
        for case let child as URL in enumerator { results.append(child) }
        return results
    }

    public static func directorySize(of url: URL) -> Int64 {
        var total: Int64 = 0
        for child in recursiveContents(of: url) {
            let values = try? child.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
            let size = values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0
            total += Int64(size)
        }
        return total
    }

    // MARK: Globbing

    /// Expands a source pattern. Wildcards are supported in the final path
    /// component only, plus the common `dir/*` form meaning "the contents of".
    public static func expand(pattern: URL) throws -> [URL] {
        let last = pattern.lastPathComponent
        guard last.contains("*") || last.contains("?") || last.contains("[") else {
            return exists(pattern) ? [pattern] : []
        }

        let parent = pattern.deletingLastPathComponent()
        guard isDirectory(parent) else { return [] }

        let entries: [String]
        do {
            entries = try manager.contentsOfDirectory(atPath: parent.path)
        } catch {
            throw ParcelError("Could not read directory \(parent.path).", detail: error.localizedDescription)
        }

        return entries
            .filter { !$0.hasPrefix(".") }
            .filter { fnmatch(last, $0, 0) == 0 }
            .sorted()
            .map { parent.appendingPathComponent($0) }
    }

    public static func containsWildcard(_ path: String) -> Bool {
        let last = (path as NSString).lastPathComponent
        return last.contains("*") || last.contains("?") || last.contains("[")
    }

    // MARK: Paths

    /// Resolves a possibly-relative configuration path against the directory
    /// holding the `.parcel` file, so configs work from any working directory.
    public static func resolve(_ path: String, relativeTo base: URL) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") {
            return URL(fileURLWithPath: expanded).standardizedFileURL
        }
        return base.appendingPathComponent(expanded).standardizedFileURL
    }

    /// Presents a path relative to the current directory when that is shorter.
    public static func displayPath(_ url: URL) -> String {
        let cwd = manager.currentDirectoryPath
        let path = url.standardizedFileURL.path
        if path.hasPrefix(cwd + "/") {
            return String(path.dropFirst(cwd.count + 1))
        }
        return path
    }

    public static func formatSize(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

import Foundation

/// One `Source`/`Destination` pair from a `[Files]`, `[Application]` or
/// `[Component]` section.
public struct FilePayload {
    public var source: String
    public var destination: String
    public var mode: String?
    public var sign: Bool
    public var location: SourceLocation

    public init(source: String, destination: String, mode: String? = nil, sign: Bool = false, location: SourceLocation) {
        self.source = source
        self.destination = destination
        self.mode = mode
        self.sign = sign
        self.location = location
    }

    /// A trailing slash on the destination means "into this directory", which
    /// is the only sensible reading for a wildcard source.
    public var destinationIsDirectory: Bool {
        destination.hasSuffix("/")
    }

    public var expectsMultipleSources: Bool {
        FileSystem.containsWildcard(source)
    }
}

/// A source file paired with the absolute path it will occupy inside the
/// staged install root.
public struct ResolvedPayloadItem {
    public var source: URL
    /// Absolute install path, e.g. `/usr/local/bin/mytool`.
    public var installPath: String
    public var mode: String?
    public var sign: Bool
    public var location: SourceLocation

    public init(source: URL, installPath: String, mode: String?, sign: Bool, location: SourceLocation) {
        self.source = source
        self.installPath = installPath
        self.mode = mode
        self.sign = sign
        self.location = location
    }
}

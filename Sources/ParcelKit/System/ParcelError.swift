import Foundation

/// A user-facing failure. Parcel prints these without a stack trace, because
/// almost every failure here is a configuration or environment problem rather
/// than a bug.
public struct ParcelError: Error, CustomStringConvertible {
    public var message: String
    public var detail: String?
    public var hint: String?

    public init(_ message: String, detail: String? = nil, hint: String? = nil) {
        self.message = message
        self.detail = detail
        self.hint = hint
    }

    public var description: String {
        var out = message
        if let detail, !detail.isEmpty { out += "\n" + detail }
        if let hint, !hint.isEmpty { out += "\nhint: " + hint }
        return out
    }
}

/// Thrown when validation produced at least one error diagnostic. The
/// diagnostics have already been printed by the time this surfaces.
public struct ValidationFailure: Error {
    public var errorCount: Int
    public init(errorCount: Int) { self.errorCount = errorCount }
}

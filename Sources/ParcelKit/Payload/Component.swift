import Foundation

/// A `[Component "Name"]` section. Components become individual component
/// packages inside the final product archive, so the installer can offer them
/// as separate choices.
public struct ComponentSpec {
    public var name: String
    public var identifier: String?
    public var required: Bool = true
    public var enabledByDefault: Bool = true
    public var visible: Bool = true
    public var files: [FilePayload] = []
    public var location: SourceLocation

    public init(name: String, location: SourceLocation) {
        self.name = name
        self.location = location
    }

    /// Stable, reverse-DNS-safe fragment derived from the component name.
    public var slug: String {
        let allowed = CharacterSet.alphanumerics
        var out = ""
        var lastWasSeparator = false
        for scalar in name.unicodeScalars {
            if allowed.contains(scalar) {
                out.unicodeScalars.append(scalar)
                lastWasSeparator = false
            } else if !lastWasSeparator, !out.isEmpty {
                out.append("-")
                lastWasSeparator = true
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "component" : out.lowercased()
    }

    /// The identifier for this component's package, derived from the product
    /// identifier unless the configuration overrides it.
    public func packageIdentifier(productIdentifier: String) -> String {
        identifier ?? "\(productIdentifier).\(slug)"
    }
}

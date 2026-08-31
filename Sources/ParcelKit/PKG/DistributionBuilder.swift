import Foundation

/// Writes the distribution file that turns component packages into a product
/// archive. This is the document Installer reads to decide what to show, which
/// pages to display and which pieces the user may deselect.
public struct DistributionBuilder {
    public var configuration: ParcelConfiguration
    public var components: [StagedComponent]
    public var resources: StagedInstallerResources

    public init(
        configuration: ParcelConfiguration,
        components: [StagedComponent],
        resources: StagedInstallerResources
    ) {
        self.configuration = configuration
        self.components = components
        self.resources = resources
    }

    public func makeXML() -> String {
        let package = configuration.package
        var lines: [String] = []

        lines.append("<?xml version=\"1.0\" encoding=\"utf-8\"?>")
        lines.append("<installer-gui-script minSpecVersion=\"2\">")
        lines.append("    <title>\(escape(configuration.installer.title ?? package.name))</title>")
        if let organization = organizationIdentifier() {
            lines.append("    <organization>\(escape(organization))</organization>")
        }
        lines.append("    <options customize=\"\(customizeMode)\" require-scripts=\"false\" rootVolumeOnly=\"true\"/>")

        appendPage(&lines, tag: "welcome", resource: resources.welcome)
        appendPage(&lines, tag: "readme", resource: resources.readme)
        appendPage(&lines, tag: "license", resource: resources.license)
        appendPage(&lines, tag: "conclusion", resource: resources.conclusion)

        if let background = resources.background {
            lines.append("    <background file=\"\(escape(background))\" alignment=\"bottomleft\" scaling=\"proportional\"/>")
            lines.append("    <background-darkAqua file=\"\(escape(background))\" alignment=\"bottomleft\" scaling=\"proportional\"/>")
        }

        lines.append("    <choices-outline>")
        for component in components {
            lines.append("        <line choice=\"\(escape(choiceIdentifier(for: component)))\"/>")
        }
        lines.append("    </choices-outline>")

        for component in components {
            lines.append(contentsOf: choiceElement(for: component))
        }

        for component in components {
            lines.append(
                "    <pkg-ref id=\"\(escape(component.identifier))\" version=\"\(escape(package.version))\""
                    + " onConclusion=\"none\">\(escape(component.packageFileName))</pkg-ref>"
            )
        }

        lines.append("</installer-gui-script>")
        return lines.joined(separator: "\n") + "\n"
    }

    public func write(to url: URL) throws {
        try FileSystem.write(makeXML(), to: url)
        Console.shared.detail("distribution written to \(url.path)")
    }

    // MARK: Pieces

    /// Only offer customisation when there is genuinely something to choose.
    private var customizeMode: String {
        let optional = components.contains { !$0.required && $0.visible }
        guard optional, configuration.installer.allowCustomization else { return "never" }
        return "allow"
    }

    private func choiceIdentifier(for component: StagedComponent) -> String {
        component.isBase ? "\(configuration.package.identifier).base.choice" : "\(component.identifier).choice"
    }

    private func choiceElement(for component: StagedComponent) -> [String] {
        var attributes: [String] = [
            "id=\"\(escape(choiceIdentifier(for: component)))\"",
            "title=\"\(escape(component.name))\"",
        ]

        // Required components are still listed in the customise pane, just
        // greyed out, so the user can see everything the installer will do.
        attributes.append("visible=\"\(component.visible ? "true" : "false")\"")
        attributes.append("start_selected=\"\(component.required || component.enabledByDefault ? "true" : "false")\"")
        attributes.append("start_enabled=\"\(component.required ? "false" : "true")\"")

        return [
            "    <choice " + attributes.joined(separator: " ") + ">",
            "        <pkg-ref id=\"\(escape(component.identifier))\"/>",
            "    </choice>",
        ]
    }

    private func appendPage(_ lines: inout [String], tag: String, resource: InstallerResource?) {
        guard let resource else { return }
        lines.append(
            "    <\(tag) file=\"\(escape(resource.fileName))\" mime-type=\"\(escape(resource.mimeType))\"/>"
        )
    }

    /// The identifier without its last component, which is conventionally the
    /// organisation that produced the package.
    private func organizationIdentifier() -> String? {
        let parts = configuration.package.identifier.split(separator: ".")
        guard parts.count > 1 else { return nil }
        return parts.dropLast().joined(separator: ".")
    }

    private func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

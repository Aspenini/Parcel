import Foundation

public struct InstallerResource {
    public var fileName: String
    public var mimeType: String
}

/// The resource directory handed to `productbuild --resources`, together with
/// the file names the distribution file has to reference.
public struct StagedInstallerResources {
    public var directory: URL?
    public var welcome: InstallerResource?
    public var readme: InstallerResource?
    public var license: InstallerResource?
    public var conclusion: InstallerResource?
    public var background: String?

    public var isEmpty: Bool {
        directory == nil
    }
}

/// Prepares the welcome, read-me, licence and conclusion pages. Markdown is
/// converted to HTML because Installer does not understand it directly.
public struct InstallerResourceBuilder {
    public var configuration: ParcelConfiguration

    public init(configuration: ParcelConfiguration) {
        self.configuration = configuration
    }

    public func stage(into directory: URL) throws -> StagedInstallerResources {
        let settings = configuration.installer
        guard !settings.isEmpty else { return StagedInstallerResources() }

        try FileSystem.resetDirectory(directory)
        var staged = StagedInstallerResources(directory: directory)

        staged.welcome = try convert(settings.welcome, named: "welcome", into: directory)
        staged.readme = try convert(settings.readme, named: "readme", into: directory)
        staged.license = try convert(settings.license, named: "license", into: directory)
        staged.conclusion = try convert(settings.conclusion, named: "conclusion", into: directory)

        if let background = settings.background {
            let source = configuration.resolve(background)
            let fileName = "background." + source.pathExtension.lowercased()
            try FileSystem.copy(from: source, to: directory.appendingPathComponent(fileName))
            staged.background = fileName
        }

        return staged
    }

    private func convert(_ path: String?, named role: String, into directory: URL) throws -> InstallerResource? {
        guard let path else { return nil }
        let source = configuration.resolve(path)

        guard FileSystem.exists(source) else {
            throw ParcelError("Installer \(role) '\(path)' does not exist.")
        }

        switch source.pathExtension.lowercased() {
        case "md", "markdown":
            let text: String
            do {
                text = try String(contentsOf: source, encoding: .utf8)
            } catch {
                throw ParcelError("Could not read installer \(role) '\(path)'.", detail: error.localizedDescription)
            }
            let fileName = role + ".html"
            let title = configuration.installer.title ?? configuration.package.name
            try FileSystem.write(Markdown.render(text, title: title), to: directory.appendingPathComponent(fileName))
            Console.shared.detail("installer \(role): converted \(source.lastPathComponent) to HTML")
            return InstallerResource(fileName: fileName, mimeType: "text/html")

        case "rtf":
            let fileName = role + ".rtf"
            try FileSystem.copy(from: source, to: directory.appendingPathComponent(fileName))
            return InstallerResource(fileName: fileName, mimeType: "text/rtf")

        case "html", "htm":
            let fileName = role + ".html"
            try FileSystem.copy(from: source, to: directory.appendingPathComponent(fileName))
            return InstallerResource(fileName: fileName, mimeType: "text/html")

        case "txt", "text", "":
            let fileName = role + ".txt"
            try FileSystem.copy(from: source, to: directory.appendingPathComponent(fileName))
            return InstallerResource(fileName: fileName, mimeType: "text/plain")

        default:
            throw ParcelError(
                "Installer \(role) '\(path)' has an unsupported format.",
                hint: "Use Markdown, plain text, RTF or HTML."
            )
        }
    }
}

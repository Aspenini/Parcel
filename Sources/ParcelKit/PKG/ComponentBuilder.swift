import Foundation

/// Wraps `pkgbuild`. Each staged component becomes one component package; the
/// product archive is assembled from these.
public struct ComponentBuilder {
    public var configuration: ParcelConfiguration

    public init(configuration: ParcelConfiguration) {
        self.configuration = configuration
    }

    /// Builds every component package into `directory` and returns their paths
    /// in the same order as the components.
    public func build(
        components: [StagedComponent],
        scriptsDirectory: URL?,
        into directory: URL
    ) throws -> [URL] {
        try FileSystem.resetDirectory(directory)
        let pkgbuild = try Toolchain.shared.require(.pkgbuild)

        var built: [URL] = []
        for component in components {
            let output = directory.appendingPathComponent(component.packageFileName)
            var arguments = [
                "--root", component.root.path,
                "--identifier", component.identifier,
                "--version", configuration.package.version,
                "--install-location", configuration.pkg.installLocation,
            ]

            // Scripts belong to the base payload: a component package that runs
            // them would fire again for every optional piece the user selects.
            if component.isBase, let scriptsDirectory {
                arguments += ["--scripts", scriptsDirectory.path]
            }
            arguments.append(output.path)

            try Shell.check(
                pkgbuild, arguments,
                failureMessage: "pkgbuild failed for component '\(component.name)'."
            )
            Console.shared.detail("built \(FileSystem.displayPath(output))")
            built.append(output)
        }
        return built
    }
}

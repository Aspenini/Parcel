import Foundation

public extension ParcelConfiguration {
    /// `[Application]` expressed as an ordinary payload. The section is
    /// convenience syntax for installing a bundle into /Applications, not a
    /// separate kind of thing.
    var applicationPayload: FilePayload? {
        guard let application else { return nil }
        let destination = application.destination
            ?? "/Applications/" + FileSystem.resolve(application.source, relativeTo: baseDirectory).lastPathComponent
        return FilePayload(
            source: application.source,
            destination: destination,
            mode: nil,
            sign: application.sign ?? signing.enabled,
            location: application.location
        )
    }

    /// Payloads that are not attached to a named component.
    var basePayloads: [FilePayload] {
        var payloads: [FilePayload] = []
        if let applicationPayload { payloads.append(applicationPayload) }
        payloads.append(contentsOf: files)
        return payloads
    }

    var allPayloads: [FilePayload] {
        basePayloads + components.flatMap(\.files)
    }

    /// True when something in the payload is an application bundle that Parcel
    /// will be signing.
    var needsApplicationSigning: Bool {
        guard signing.enabled else { return false }
        if application != nil { return true }
        return allPayloads.contains { $0.sign || $0.source.hasSuffix(".app") }
    }
}

/// One component's worth of staged files, ready for `pkgbuild`.
public struct StagedComponent {
    public var name: String
    public var identifier: String
    public var root: URL
    public var items: [ResolvedPayloadItem]
    public var required: Bool
    public var enabledByDefault: Bool
    public var visible: Bool
    public var isBase: Bool

    public var packageFileName: String {
        identifier.replacingOccurrences(of: "/", with: "-") + ".pkg"
    }
}

public struct StagingPlan {
    public var components: [StagedComponent]
    public var scriptsDirectory: URL?
    /// Staged paths that must be signed, deepest first.
    public var signTargets: [URL]
    /// The staged application bundle, when there is one. Used by the DMG
    /// builder for the drag-to-Applications layout.
    public var applicationPath: URL?

    public var allItems: [ResolvedPayloadItem] {
        components.flatMap(\.items)
    }

    public var isEmpty: Bool { allItems.isEmpty }
}

/// Builds the internal filesystem that mirrors the requested install layout.
/// Sources are copied rather than moved or modified, so signing never touches
/// the developer's build output.
public struct Stager {
    public var configuration: ParcelConfiguration

    public init(configuration: ParcelConfiguration) {
        self.configuration = configuration
    }

    private var stagingRoot: URL {
        configuration.buildDirectory.appendingPathComponent("staging")
    }

    // MARK: Planning

    /// Resolves every payload to a concrete source and install path without
    /// touching the filesystem. `--dry-run` reports exactly this.
    public func plan() throws -> StagingPlan {
        var components: [StagedComponent] = []

        let baseItems = try resolve(payloads: configuration.basePayloads)
        if !baseItems.isEmpty || configuration.components.isEmpty {
            components.append(StagedComponent(
                name: configuration.package.name,
                identifier: configuration.package.identifier,
                root: stagingRoot.appendingPathComponent("base"),
                items: baseItems,
                required: true,
                enabledByDefault: true,
                visible: !configuration.components.isEmpty,
                isBase: true
            ))
        }

        for component in configuration.components {
            let items = try resolve(payloads: component.files)
            components.append(StagedComponent(
                name: component.name,
                identifier: component.packageIdentifier(productIdentifier: configuration.package.identifier),
                root: stagingRoot.appendingPathComponent("components").appendingPathComponent(component.slug),
                items: items,
                required: component.required,
                enabledByDefault: component.enabledByDefault,
                visible: component.visible,
                isBase: false
            ))
        }

        let plan = StagingPlan(
            components: components,
            scriptsDirectory: configuration.scripts.isEmpty
                ? nil
                : configuration.buildDirectory.appendingPathComponent("scripts"),
            signTargets: signTargets(in: components),
            applicationPath: applicationPath(in: components)
        )
        return plan
    }

    private func resolve(payloads: [FilePayload]) throws -> [ResolvedPayloadItem] {
        var items: [ResolvedPayloadItem] = []

        for payload in payloads {
            let source = configuration.resolve(payload.source)

            if payload.expectsMultipleSources {
                let matches = try FileSystem.expand(pattern: source)
                guard !matches.isEmpty else {
                    throw ParcelError(
                        "Source pattern '\(payload.source)' matches no files.",
                        hint: "Patterns resolve relative to \(FileSystem.displayPath(configuration.baseDirectory))."
                    )
                }
                for match in matches {
                    items.append(ResolvedPayloadItem(
                        source: match,
                        installPath: join(directory: payload.destination, name: match.lastPathComponent),
                        mode: payload.mode,
                        sign: payload.sign,
                        location: payload.location
                    ))
                }
                continue
            }

            guard FileSystem.exists(source) else {
                throw ParcelError(
                    "Source '\(payload.source)' does not exist.",
                    hint: "Paths resolve relative to \(FileSystem.displayPath(configuration.baseDirectory))."
                )
            }

            let installPath = payload.destinationIsDirectory
                ? join(directory: payload.destination, name: source.lastPathComponent)
                : payload.destination

            items.append(ResolvedPayloadItem(
                source: source,
                installPath: installPath,
                mode: payload.mode,
                sign: payload.sign,
                location: payload.location
            ))
        }
        return items
    }

    private func join(directory: String, name: String) -> String {
        directory.hasSuffix("/") ? directory + name : directory + "/" + name
    }

    private func signTargets(in components: [StagedComponent]) -> [URL] {
        components.flatMap { component in
            component.items.filter(\.sign).map { stagedURL(of: $0, in: component) }
        }
    }

    private func applicationPath(in components: [StagedComponent]) -> URL? {
        for component in components {
            for item in component.items where item.source.pathExtension.lowercased() == "app" {
                return stagedURL(of: item, in: component)
            }
        }
        return nil
    }

    /// Where an item lands inside its component's staging root.
    public func stagedURL(of item: ResolvedPayloadItem, in component: StagedComponent) -> URL {
        component.root.appendingPathComponent(String(item.installPath.drop(while: { $0 == "/" })))
    }

    // MARK: Execution

    /// Copies every payload into place and applies modes. Returns the same plan
    /// so callers can hand it straight to the package and image builders.
    @discardableResult
    public func stage() throws -> StagingPlan {
        let plan = try plan()
        let console = Console.shared

        try FileSystem.resetDirectory(stagingRoot)

        for component in plan.components {
            try FileSystem.createDirectory(component.root)
            console.detail("staging \(component.identifier) in \(component.root.path)")

            for item in component.items {
                let destination = stagedURL(of: item, in: component)
                try FileSystem.copy(from: item.source, to: destination)
                FileSystem.stripNoisyExtendedAttributes(at: destination)
                if let mode = item.mode {
                    try FileSystem.setMode(mode, on: destination)
                }
                console.detail("  \(FileSystem.displayPath(item.source)) -> \(item.installPath)")
            }
        }

        if let scriptsDirectory = plan.scriptsDirectory {
            try stageScripts(into: scriptsDirectory)
        }

        return plan
    }

    /// `pkgbuild --scripts` expects a directory holding executables named
    /// exactly `preinstall` and `postinstall`.
    private func stageScripts(into directory: URL) throws {
        try FileSystem.resetDirectory(directory)

        let scripts: [(String, String?)] = [
            ("preinstall", configuration.scripts.preInstall),
            ("postinstall", configuration.scripts.postInstall),
        ]

        for (name, path) in scripts {
            guard let path else { continue }
            let source = configuration.resolve(path)
            let destination = directory.appendingPathComponent(name)
            try FileSystem.copy(from: source, to: destination)
            try FileSystem.setMode("755", on: destination)
            Console.shared.detail("script \(name) <- \(FileSystem.displayPath(source))")
        }
    }
}

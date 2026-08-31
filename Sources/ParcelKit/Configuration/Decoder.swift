import Foundation

/// Reads typed values out of one logical section, tracking which keys were
/// understood so anything left over can be reported as a likely typo.
final class SectionReader {
    let displayName: String
    let url: URL
    private var entries: [RawEntry]
    private var used: Set<Int> = []
    private let variables: VariableTable
    let bag: DiagnosticBag
    let headerLocation: SourceLocation?

    init(
        displayName: String,
        url: URL,
        entries: [RawEntry],
        headerLine: Int?,
        variables: VariableTable,
        bag: DiagnosticBag
    ) {
        self.displayName = displayName
        self.url = url
        self.entries = entries
        self.variables = variables
        self.bag = bag
        self.headerLocation = headerLine.map { SourceLocation(file: url, line: $0) }
    }

    var isEmpty: Bool { entries.isEmpty }

    func location(ofLine line: Int) -> SourceLocation {
        SourceLocation(file: url, line: line)
    }

    /// The last occurrence of a key wins, matching how most INI-style formats
    /// behave when a value is overridden further down the file.
    func raw(_ key: String) -> RawEntry? {
        var found: RawEntry?
        for (index, entry) in entries.enumerated() where entry.key.caseInsensitiveCompare(key) == .orderedSame {
            used.insert(index)
            found = entry
        }
        return found
    }

    func string(_ key: String) -> (value: String, location: SourceLocation)? {
        guard let entry = raw(key) else { return nil }
        let location = location(ofLine: entry.line)
        let expanded = variables.expand(entry.value, at: location, into: bag)
        if expanded.isEmpty {
            bag.add(.error("\(key) in [\(displayName)] is empty.", at: location))
            return nil
        }
        return (expanded, location)
    }

    func bool(_ key: String) -> (value: Bool, location: SourceLocation)? {
        guard let entry = raw(key) else { return nil }
        let location = location(ofLine: entry.line)
        let text = variables.expand(entry.value, at: location, into: bag).lowercased()
        switch text {
        case "true", "yes", "on", "1", "enabled":
            return (true, location)
        case "false", "no", "off", "0", "disabled":
            return (false, location)
        default:
            bag.add(.error(
                "\(key) in [\(displayName)] expects true or false, but found '\(entry.value)'.",
                at: location
            ))
            return nil
        }
    }

    func int(_ key: String) -> (value: Int, location: SourceLocation)? {
        guard let entry = raw(key) else { return nil }
        let location = location(ofLine: entry.line)
        let text = variables.expand(entry.value, at: location, into: bag)
        guard let value = Int(text) else {
            bag.add(.error("\(key) in [\(displayName)] expects a whole number, but found '\(entry.value)'.", at: location))
            return nil
        }
        return (value, location)
    }

    func point(_ key: String) -> (value: Point, location: SourceLocation)? {
        guard let entry = raw(key) else { return nil }
        let location = location(ofLine: entry.line)
        let text = variables.expand(entry.value, at: location, into: bag)
        guard let point = Point.parse(text) else {
            bag.add(.error(
                "\(key) in [\(displayName)] expects 'x,y', but found '\(entry.value)'.",
                at: location
            ))
            return nil
        }
        return (point, location)
    }

    /// Splits the section into records that each begin with `key`, which is how
    /// `[Files]` expresses more than one payload in a single section.
    func records(startingWith key: String) -> [[RawEntry]] {
        var records: [[RawEntry]] = []
        var current: [RawEntry] = []
        for (index, entry) in entries.enumerated() {
            // Keys the decoder already consumed describe the section as a
            // whole, not a payload, and may legitimately precede the first
            // Source line.
            if used.contains(index) { continue }
            used.insert(index)
            if entry.key.caseInsensitiveCompare(key) == .orderedSame {
                if !current.isEmpty { records.append(current) }
                current = [entry]
            } else if current.isEmpty {
                bag.add(.error(
                    "'\(entry.key)' in [\(displayName)] appears before any \(key).",
                    at: location(ofLine: entry.line),
                    hint: "Each entry starts with \(key)=."
                ))
            } else {
                current.append(entry)
            }
        }
        if !current.isEmpty { records.append(current) }
        return records
    }

    func value(in record: [RawEntry], key: String) -> (value: String, location: SourceLocation)? {
        guard let entry = record.last(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame }) else { return nil }
        let location = location(ofLine: entry.line)
        return (variables.expand(entry.value, at: location, into: bag), location)
    }

    func boolValue(in record: [RawEntry], key: String) -> Bool? {
        guard let (text, location) = value(in: record, key: key) else { return nil }
        switch text.lowercased() {
        case "true", "yes", "on", "1": return true
        case "false", "no", "off", "0": return false
        default:
            bag.add(.error("\(key) expects true or false, but found '\(text)'.", at: location))
            return nil
        }
    }

    /// Reports keys the decoder never asked for, which are almost always typos.
    func reportUnknownKeys(known: [String]) {
        let knownSet = Set(known.map { $0.lowercased() })
        for (index, entry) in entries.enumerated() where !used.contains(index) {
            if knownSet.contains(entry.key.lowercased()) { continue }
            bag.add(.warning(
                "Unknown key '\(entry.key)' in [\(displayName)].",
                at: location(ofLine: entry.line),
                hint: "Known keys: " + known.sorted().joined(separator: ", ")
            ))
        }
    }
}

/// Turns a parsed document into a `ParcelConfiguration`.
public enum ConfigurationDecoder {
    static let knownSections: Set<String> = [
        "package", "application", "files", "component", "scripts",
        "installer", "signing", "notarization", "pkg", "dmg",
    ]

    public static func decode(
        _ document: RawDocument,
        variables: VariableTable,
        into bag: DiagnosticBag
    ) -> ParcelConfiguration {
        let url = document.url
        let base = url.deletingLastPathComponent()

        for section in document.sections where !knownSections.contains(section.name.lowercased()) {
            bag.add(.warning(
                "Unknown section [\(section.displayName)].",
                at: SourceLocation(file: url, line: section.line),
                hint: "Known sections: " + knownSections.sorted().joined(separator: ", ")
            ))
        }

        func reader(_ name: String) -> SectionReader {
            let matching = document.sections(named: name)
            return SectionReader(
                displayName: name,
                url: url,
                entries: matching.flatMap(\.entries),
                headerLine: matching.first?.line,
                variables: variables,
                bag: bag
            )
        }

        // [Package]
        let packageReader = reader("Package")
        if packageReader.isEmpty && packageReader.headerLocation == nil {
            bag.add(.error(
                "Missing required section [Package].",
                at: SourceLocation(file: url, line: 1),
                hint: "Every configuration needs a Name, Identifier and Version."
            ))
        }
        let outputText = packageReader.string("OutputDirectory")?.value ?? "dist"
        var package = PackageSettings(outputDirectory: FileSystem.resolve(outputText, relativeTo: base))
        if let (value, location) = packageReader.string("Name") {
            package.name = value
            package.nameLocation = location
        }
        if let (value, location) = packageReader.string("Identifier") {
            package.identifier = value
            package.identifierLocation = location
        }
        if let (value, location) = packageReader.string("Version") {
            package.version = value
            package.versionLocation = location
        }
        packageReader.reportUnknownKeys(known: ["Name", "Identifier", "Version", "OutputDirectory"])

        var configuration = ParcelConfiguration(sourceURL: url, baseDirectory: base, package: package)

        // [Application]
        let applicationReader = reader("Application")
        if let (source, location) = applicationReader.string("Source") {
            configuration.application = ApplicationSettings(
                source: source,
                destination: applicationReader.string("Destination")?.value,
                sign: applicationReader.bool("Sign")?.value,
                location: location
            )
        } else if applicationReader.headerLocation != nil {
            bag.add(.error(
                "[Application] needs a Source.",
                at: applicationReader.headerLocation,
                hint: "For example: Source=../build/MyApp.app"
            ))
        }
        applicationReader.reportUnknownKeys(known: ["Source", "Destination", "Sign"])

        // [Files]
        let filesReader = reader("Files")
        configuration.files = decodePayloads(from: filesReader)

        // [Component "..."]
        for section in document.sections(named: "Component") {
            guard let label = section.label, !label.isEmpty else {
                bag.add(.error(
                    "A component needs a name.",
                    at: SourceLocation(file: url, line: section.line),
                    hint: "Write it as [Component \"CLI\"]."
                ))
                continue
            }
            let componentReader = SectionReader(
                displayName: "Component \"\(label)\"",
                url: url,
                entries: section.entries,
                headerLine: section.line,
                variables: variables,
                bag: bag
            )
            var component = ComponentSpec(name: label, location: SourceLocation(file: url, line: section.line))
            component.identifier = componentReader.raw("Identifier").map { entry in
                variables.expand(entry.value, at: componentReader.location(ofLine: entry.line), into: bag)
            }
            component.required = componentReader.bool("Required")?.value ?? true
            component.enabledByDefault = componentReader.bool("Default")?.value ?? true
            component.visible = componentReader.bool("Visible")?.value ?? true
            component.files = decodePayloads(from: componentReader)
            if component.files.isEmpty {
                bag.add(.error(
                    "Component \"\(label)\" has no Source.",
                    at: component.location
                ))
            }
            configuration.components.append(component)
        }

        // [Scripts]
        let scriptsReader = reader("Scripts")
        if let (value, location) = scriptsReader.string("PreInstall") {
            configuration.scripts.preInstall = value
            configuration.scripts.preInstallLocation = location
        }
        if let (value, location) = scriptsReader.string("PostInstall") {
            configuration.scripts.postInstall = value
            configuration.scripts.postInstallLocation = location
        }
        scriptsReader.reportUnknownKeys(known: ["PreInstall", "PostInstall"])

        // [Installer]
        let installerReader = reader("Installer")
        for key in ["Welcome", "Readme", "License", "Conclusion", "Background"] {
            guard let (value, location) = installerReader.string(key) else { continue }
            configuration.installer.locations[key] = location
            switch key {
            case "Welcome": configuration.installer.welcome = value
            case "Readme": configuration.installer.readme = value
            case "License": configuration.installer.license = value
            case "Conclusion": configuration.installer.conclusion = value
            default: configuration.installer.background = value
            }
        }
        configuration.installer.title = installerReader.string("Title")?.value
        configuration.installer.allowCustomization = installerReader.bool("AllowCustomization")?.value ?? true
        installerReader.reportUnknownKeys(
            known: ["Welcome", "Readme", "License", "Conclusion", "Background", "Title", "AllowCustomization"]
        )

        // [Signing]
        let signingReader = reader("Signing")
        configuration.signing.location = signingReader.headerLocation
        configuration.signing.enabled = signingReader.bool("Enabled")?.value ?? (signingReader.headerLocation != nil)
        configuration.signing.teamID = signingReader.string("TeamID")?.value
        configuration.signing.applicationIdentity = signingReader.string("ApplicationIdentity")?.value
        configuration.signing.installerIdentity = signingReader.string("InstallerIdentity")?.value
        configuration.signing.entitlements = signingReader.string("Entitlements")?.value
        configuration.signing.hardenedRuntime = signingReader.bool("HardenedRuntime")?.value ?? true
        configuration.signing.timestamp = signingReader.bool("Timestamp")?.value ?? true
        signingReader.reportUnknownKeys(known: [
            "Enabled", "TeamID", "ApplicationIdentity", "InstallerIdentity",
            "Entitlements", "HardenedRuntime", "Timestamp",
        ])

        // [Notarization]
        let notarizationReader = reader("Notarization")
        configuration.notarization.location = notarizationReader.headerLocation
        configuration.notarization.enabled = notarizationReader.bool("Enabled")?.value ?? (notarizationReader.headerLocation != nil)
        configuration.notarization.profile = notarizationReader.string("Profile")?.value
            ?? notarizationReader.string("KeychainProfile")?.value
        configuration.notarization.staple = notarizationReader.bool("Staple")?.value ?? true
        notarizationReader.reportUnknownKeys(known: ["Enabled", "Profile", "KeychainProfile", "Staple"])

        // [PKG] and [DMG]. A section that is present but silent means "yes";
        // enabling only a DMG turns the package off, which is what the absence
        // of a [PKG] section is asking for.
        let pkgReader = reader("PKG")
        let dmgReader = reader("DMG")

        configuration.dmg.location = dmgReader.headerLocation
        configuration.dmg.enabled = dmgReader.bool("Enabled")?.value ?? (dmgReader.headerLocation != nil)

        configuration.pkg.location = pkgReader.headerLocation
        configuration.pkg.enabled = pkgReader.bool("Enabled")?.value
            ?? (pkgReader.headerLocation != nil ? true : !configuration.dmg.enabled)
        configuration.pkg.fileName = pkgReader.string("FileName")?.value
        configuration.pkg.installLocation = pkgReader.string("InstallLocation")?.value ?? "/"
        pkgReader.reportUnknownKeys(known: ["Enabled", "FileName", "InstallLocation"])

        if let (text, location) = dmgReader.string("Contents") {
            if let contents = DMGContents(rawValue: text.lowercased()) {
                configuration.dmg.contents = contents
            } else {
                bag.add(.error(
                    "Contents in [DMG] expects PKG, Application or Payload, but found '\(text)'.",
                    at: location
                ))
            }
        }
        if let (text, location) = dmgReader.string("Layout") {
            switch text.lowercased() {
            case "dragtoapplications":
                configuration.dmg.applicationsSymlink = true
            case "plain", "none":
                configuration.dmg.applicationsSymlink = false
            default:
                bag.add(.error(
                    "Layout in [DMG] expects DragToApplications or Plain, but found '\(text)'.",
                    at: location
                ))
            }
        }
        if let explicit = dmgReader.bool("ApplicationsShortcut")?.value {
            configuration.dmg.applicationsSymlink = explicit
        }
        configuration.dmg.volumeName = dmgReader.string("VolumeName")?.value
        configuration.dmg.volumeIcon = dmgReader.string("VolumeIcon")?.value
        configuration.dmg.background = dmgReader.string("Background")?.value
        configuration.dmg.fileName = dmgReader.string("FileName")?.value
        configuration.dmg.windowWidth = dmgReader.int("WindowWidth")?.value ?? 640
        configuration.dmg.windowHeight = dmgReader.int("WindowHeight")?.value ?? 400
        configuration.dmg.iconSize = dmgReader.int("IconSize")?.value ?? 96
        configuration.dmg.appPosition = dmgReader.point("AppPosition")?.value
        configuration.dmg.applicationsPosition = dmgReader.point("ApplicationsPosition")?.value
        configuration.dmg.compressed = dmgReader.bool("Compressed")?.value ?? true
        dmgReader.reportUnknownKeys(known: [
            "Enabled", "Contents", "Layout", "ApplicationsShortcut", "VolumeName", "VolumeIcon",
            "Background", "FileName", "WindowWidth", "WindowHeight", "IconSize",
            "AppPosition", "ApplicationsPosition", "Compressed",
        ])

        return configuration
    }

    /// Reads the repeated Source/Destination records shared by `[Files]` and
    /// component sections.
    /// Reads the repeated Source/Destination records shared by `[Files]` and
    /// component sections.
    private static func decodePayloads(from reader: SectionReader) -> [FilePayload] {
        let knownKeys: Set<String> = ["source", "destination", "mode", "sign"]
        var payloads: [FilePayload] = []

        for record in reader.records(startingWith: "Source") {
            guard let (source, location) = reader.value(in: record, key: "Source") else { continue }

            for entry in record where !knownKeys.contains(entry.key.lowercased()) {
                reader.bag.add(.warning(
                    "Unknown key '\(entry.key)' in [\(reader.displayName)].",
                    at: reader.location(ofLine: entry.line),
                    hint: "A payload entry accepts Source, Destination, Mode and Sign."
                ))
            }

            guard let destination = reader.value(in: record, key: "Destination")?.value, !destination.isEmpty else {
                reader.bag.add(.error(
                    "'\(source)' has no Destination.",
                    at: location,
                    hint: "Add the absolute install path, for example Destination=/usr/local/bin/mytool."
                ))
                continue
            }

            payloads.append(FilePayload(
                source: source,
                destination: destination,
                mode: reader.value(in: record, key: "Mode")?.value,
                sign: reader.boolValue(in: record, key: "Sign") ?? false,
                location: location
            ))
        }
        return payloads
    }
}

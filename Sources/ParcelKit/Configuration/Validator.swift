import Foundation

/// Checks a configuration against the things that would otherwise only fail
/// halfway through a build, or worse, produce a package that installs badly.
public struct Validator {
    public var configuration: ParcelConfiguration
    public var checkCertificates: Bool

    public init(configuration: ParcelConfiguration, checkCertificates: Bool = true) {
        self.configuration = configuration
        self.checkCertificates = checkCertificates
    }

    public func validate(into bag: DiagnosticBag) {
        validatePackage(into: bag)
        validatePayloads(into: bag)
        validateScripts(into: bag)
        validateInstallerResources(into: bag)
        validateOutputs(into: bag)
        validateSigning(into: bag)
        validateNotarization(into: bag)
        validateDMG(into: bag)
    }

    // MARK: Package

    private func validatePackage(into bag: DiagnosticBag) {
        let package = configuration.package
        let fallback = SourceLocation(file: configuration.sourceURL, line: 1)

        if package.name.isEmpty {
            bag.add(.error("[Package] is missing Name.", at: fallback))
        }
        if package.version.isEmpty {
            bag.add(.error("[Package] is missing Version.", at: fallback))
        } else if !package.version.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" || $0.isLetter || $0 == "+" }) {
            bag.add(.warning(
                "Version '\(package.version)' contains unusual characters.",
                at: package.versionLocation
            ))
        }

        if package.identifier.isEmpty {
            bag.add(.error(
                "[Package] is missing Identifier.",
                at: fallback,
                hint: "Use a reverse-DNS identifier such as com.example.myapp."
            ))
        } else {
            validateIdentifier(package.identifier, at: package.identifierLocation, label: "Identifier", into: bag)
        }

        for component in configuration.components {
            guard let identifier = component.identifier else { continue }
            validateIdentifier(identifier, at: component.location, label: "Component identifier", into: bag)
        }
    }

    private func validateIdentifier(
        _ identifier: String,
        at location: SourceLocation?,
        label: String,
        into bag: DiagnosticBag
    ) {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-")
        if identifier.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            bag.add(.error(
                "\(label) '\(identifier)' contains characters that are not allowed.",
                at: location,
                hint: "Use letters, digits, hyphens and dots only."
            ))
        } else if !identifier.contains(".") {
            bag.add(.warning(
                "\(label) '\(identifier)' is not in reverse-DNS form.",
                at: location,
                hint: "For example com.example.\(identifier)."
            ))
        }
        if identifier.hasPrefix(".") || identifier.hasSuffix(".") || identifier.contains("..") {
            bag.add(.error("\(label) '\(identifier)' has an empty component.", at: location))
        }
    }

    // MARK: Payloads

    private func validatePayloads(into bag: DiagnosticBag) {
        let payloads = configuration.allPayloads

        if payloads.isEmpty {
            bag.add(.error(
                "The configuration installs nothing.",
                at: SourceLocation(file: configuration.sourceURL, line: 1),
                hint: "Add an [Application] Source, or a [Files] entry."
            ))
            return
        }

        var seenDestinations: [String: SourceLocation] = [:]

        for payload in payloads {
            validateSource(payload, into: bag)
            validateDestination(payload, seen: &seenDestinations, into: bag)

            if let mode = payload.mode {
                if mode.count > 4 || mode.isEmpty || UInt16(mode, radix: 8) == nil {
                    bag.add(.error(
                        "Mode '\(mode)' is not a valid octal permission.",
                        at: payload.location,
                        hint: "Use a value such as 755 or 644."
                    ))
                }
            }
        }
    }

    private func validateSource(_ payload: FilePayload, into bag: DiagnosticBag) {
        let source = configuration.resolve(payload.source)

        if payload.expectsMultipleSources {
            let matches = (try? FileSystem.expand(pattern: source)) ?? []
            if matches.isEmpty {
                bag.add(.error(
                    "Source pattern '\(payload.source)' matches no files.",
                    at: payload.location,
                    hint: "Patterns are resolved relative to \(FileSystem.displayPath(configuration.baseDirectory))."
                ))
            }
            if !payload.destinationIsDirectory {
                bag.add(.error(
                    "A wildcard source needs a directory destination.",
                    at: payload.location,
                    hint: "End the destination with a slash, for example \(payload.destination)/."
                ))
            }
            return
        }

        guard FileSystem.exists(source) else {
            bag.add(.error(
                "Source '\(payload.source)' does not exist.",
                at: payload.location,
                hint: "Paths are resolved relative to \(FileSystem.displayPath(configuration.baseDirectory))."
            ))
            return
        }

        if source.pathExtension.lowercased() == "app" {
            validateAppBundle(source, at: payload.location, into: bag)
        } else if !FileSystem.isDirectory(source) {
            validateExecutableExpectations(payload, source: source, into: bag)
        }
    }

    /// A malformed `.app` produces a package that installs a directory macOS
    /// will refuse to launch, so it is worth catching early.
    private func validateAppBundle(_ url: URL, at location: SourceLocation, into bag: DiagnosticBag) {
        guard FileSystem.isDirectory(url) else {
            bag.add(.error("'\(FileSystem.displayPath(url))' ends in .app but is not a bundle directory.", at: location))
            return
        }
        let infoPlist = url.appendingPathComponent("Contents/Info.plist")
        guard FileSystem.exists(infoPlist) else {
            bag.add(.error(
                "'\(url.lastPathComponent)' has no Contents/Info.plist.",
                at: location,
                hint: "Parcel packages finished application bundles; it does not build them."
            ))
            return
        }

        guard let data = try? Data(contentsOf: infoPlist),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            bag.add(.error("Could not read \(url.lastPathComponent)/Contents/Info.plist.", at: location))
            return
        }

        guard let executableName = plist["CFBundleExecutable"] as? String else {
            bag.add(.error("'\(url.lastPathComponent)' has no CFBundleExecutable.", at: location))
            return
        }
        let executable = url.appendingPathComponent("Contents/MacOS").appendingPathComponent(executableName)
        if !FileSystem.exists(executable) {
            bag.add(.error(
                "'\(url.lastPathComponent)' declares executable '\(executableName)' but Contents/MacOS/\(executableName) is missing.",
                at: location
            ))
        } else if !FileSystem.isExecutable(executable) {
            bag.add(.error("'\(url.lastPathComponent)/Contents/MacOS/\(executableName)' is not executable.", at: location))
        }
        if plist["CFBundleIdentifier"] as? String == nil {
            bag.add(.warning("'\(url.lastPathComponent)' has no CFBundleIdentifier.", at: location))
        }
    }

    private func validateExecutableExpectations(_ payload: FilePayload, source: URL, into bag: DiagnosticBag) {
        let binaryDirectories = ["/usr/local/bin/", "/usr/local/sbin/", "/opt/homebrew/bin/", "/usr/local/libexec/"]
        let looksLikeBinary = binaryDirectories.contains { payload.destination.hasPrefix($0) }
        guard looksLikeBinary else { return }

        if payload.mode == nil, !FileSystem.isExecutable(source) {
            bag.add(.warning(
                "'\(payload.source)' installs into \(payload.destination) but is not executable.",
                at: payload.location,
                hint: "Add Mode=755."
            ))
        }
        if payload.sign, !FileSystem.isExecutable(source) {
            bag.add(.warning("'\(payload.source)' is marked for signing but is not an executable file.", at: payload.location))
        }
    }

    private func validateDestination(
        _ payload: FilePayload,
        seen: inout [String: SourceLocation],
        into bag: DiagnosticBag
    ) {
        let destination = payload.destination

        guard destination.hasPrefix("/") else {
            bag.add(.error(
                "Destination '\(destination)' is not an absolute install path.",
                at: payload.location,
                hint: "Install paths start at the root of the target volume, for example /usr/local/bin/mytool."
            ))
            return
        }
        if destination == "/" {
            bag.add(.error("Destination cannot be the volume root.", at: payload.location))
            return
        }
        if destination.contains("..") {
            bag.add(.error("Destination '\(destination)' contains '..'.", at: payload.location))
            return
        }

        let protectedPrefixes = ["/System/", "/bin/", "/sbin/", "/usr/bin/", "/usr/sbin/", "/usr/lib/"]
        if let match = protectedPrefixes.first(where: { destination.hasPrefix($0) }) {
            bag.add(.error(
                "Destination '\(destination)' is inside \(match), which is protected by the system.",
                at: payload.location,
                hint: "Command-line tools normally install into /usr/local/bin."
            ))
        }

        if !payload.expectsMultipleSources {
            let key = destination.hasSuffix("/") ? String(destination.dropLast()) : destination
            if let previous = seen[key] {
                bag.add(.error(
                    "Two payloads install to '\(key)'.",
                    at: payload.location,
                    hint: "The other one is at \(previous)."
                ))
            } else {
                seen[key] = payload.location
            }
        }
    }

    // MARK: Scripts

    private func validateScripts(into bag: DiagnosticBag) {
        let scripts: [(String, String?, SourceLocation?)] = [
            ("PreInstall", configuration.scripts.preInstall, configuration.scripts.preInstallLocation),
            ("PostInstall", configuration.scripts.postInstall, configuration.scripts.postInstallLocation),
        ]

        for (label, path, location) in scripts {
            guard let path else { continue }
            let url = configuration.resolve(path)
            guard FileSystem.exists(url) else {
                bag.add(.error("\(label) script '\(path)' does not exist.", at: location))
                continue
            }
            if FileSystem.isDirectory(url) {
                bag.add(.error("\(label) script '\(path)' is a directory.", at: location))
                continue
            }
            if let contents = try? String(contentsOf: url, encoding: .utf8), !contents.hasPrefix("#!") {
                bag.add(.warning(
                    "\(label) script '\(path)' has no #! line.",
                    at: location,
                    hint: "Installer scripts are executed directly; start with #!/bin/sh."
                ))
            }
        }

        if !configuration.scripts.isEmpty, !configuration.components.isEmpty {
            bag.add(.warning(
                "[Scripts] applies to the base payload only; component packages run no scripts.",
                at: configuration.scripts.preInstallLocation ?? configuration.scripts.postInstallLocation
            ))
        }
    }

    // MARK: Installer resources

    private func validateInstallerResources(into bag: DiagnosticBag) {
        let resources: [(String, String?)] = [
            ("Welcome", configuration.installer.welcome),
            ("Readme", configuration.installer.readme),
            ("License", configuration.installer.license),
            ("Conclusion", configuration.installer.conclusion),
            ("Background", configuration.installer.background),
        ]

        for (label, path) in resources {
            guard let path else { continue }
            let location = configuration.installer.locations[label]
            let url = configuration.resolve(path)
            guard FileSystem.exists(url) else {
                bag.add(.error("Installer \(label.lowercased()) '\(path)' does not exist.", at: location))
                continue
            }
            if label == "Background" {
                let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "tif", "tiff", "pdf"]
                if !imageExtensions.contains(url.pathExtension.lowercased()) {
                    bag.add(.error("Installer background '\(path)' is not an image.", at: location))
                }
                continue
            }
            let supported: Set<String> = ["md", "markdown", "txt", "text", "rtf", "html", "htm"]
            if !supported.contains(url.pathExtension.lowercased()) {
                bag.add(.error(
                    "Installer \(label.lowercased()) '\(path)' has an unsupported format.",
                    at: location,
                    hint: "Use Markdown, plain text, RTF or HTML."
                ))
            }
        }

        if !configuration.installer.isEmpty, !configuration.pkg.enabled {
            bag.add(.warning(
                "[Installer] pages are only used by the package installer, which is disabled.",
                at: configuration.installer.locations.values.first
            ))
        }
    }

    // MARK: Outputs

    private func validateOutputs(into bag: DiagnosticBag) {
        let fallback = SourceLocation(file: configuration.sourceURL, line: 1)

        if !configuration.pkg.enabled && !configuration.dmg.enabled {
            bag.add(.error(
                "Both [PKG] and [DMG] are disabled, so there is nothing to build.",
                at: configuration.pkg.location ?? configuration.dmg.location ?? fallback
            ))
        }

        if !configuration.pkg.installLocation.hasPrefix("/") {
            bag.add(.error(
                "InstallLocation '\(configuration.pkg.installLocation)' is not an absolute path.",
                at: configuration.pkg.location
            ))
        }

        let outputParent = configuration.package.outputDirectory.deletingLastPathComponent()
        if !FileSystem.exists(outputParent) {
            bag.add(.warning(
                "Output directory \(FileSystem.displayPath(configuration.package.outputDirectory)) does not exist yet.",
                at: fallback,
                hint: "Parcel will create it."
            ))
        }
    }

    // MARK: Signing and notarization

    private func validateSigning(into bag: DiagnosticBag) {
        let signing = configuration.signing

        let wantsSignedPayload = configuration.allPayloads.contains(where: \.sign)
        if !signing.enabled {
            if wantsSignedPayload {
                bag.add(.warning(
                    "Payloads are marked Sign=true but [Signing] is not enabled.",
                    at: configuration.allPayloads.first(where: \.sign)?.location
                ))
            }
            return
        }

        if let teamID = signing.teamID {
            if teamID.count != 10 || !teamID.allSatisfy({ $0.isLetter || $0.isNumber }) {
                bag.add(.warning(
                    "TeamID '\(teamID)' does not look like a ten-character Apple team identifier.",
                    at: signing.location
                ))
            }
        }

        if let entitlements = signing.entitlements {
            let url = configuration.resolve(entitlements)
            if !FileSystem.exists(url) {
                bag.add(.error("Entitlements file '\(entitlements)' does not exist.", at: signing.location))
            }
        }

        guard checkCertificates else { return }

        if configuration.needsApplicationSigning {
            checkIdentity(.application, explicit: signing.applicationIdentity, into: bag)
        }
        if configuration.pkg.enabled {
            checkIdentity(.installer, explicit: signing.installerIdentity, into: bag)
        }
    }

    private func checkIdentity(_ kind: IdentityKind, explicit: String?, into bag: DiagnosticBag) {
        do {
            let identity = try IdentityStore.shared.resolve(
                kind: kind,
                explicitName: explicit,
                teamID: configuration.signing.teamID
            )
            Console.shared.detail("\(kind.description): \(identity.name)")
        } catch let error as ParcelError {
            bag.add(.error(error.message, at: configuration.signing.location, hint: error.hint))
        } catch {
            bag.add(.error(error.localizedDescription, at: configuration.signing.location))
        }
    }

    private func validateNotarization(into bag: DiagnosticBag) {
        let notarization = configuration.notarization
        guard notarization.enabled else { return }

        if !configuration.signing.enabled {
            bag.add(.error(
                "Notarization requires signing, but [Signing] is not enabled.",
                at: notarization.location,
                hint: "Apple only notarizes artifacts signed with a Developer ID certificate."
            ))
        }
        if notarization.profile == nil {
            bag.add(.error(
                "[Notarization] is missing Profile.",
                at: notarization.location,
                hint: "Create one with 'parcel credentials add <name>'; secrets never belong in a .parcel file."
            ))
        }
        if checkCertificates, Toolchain.shared.path(for: .notarytool) == nil {
            bag.add(.error(
                "notarytool was not found.",
                at: notarization.location,
                hint: "It ships with Xcode. Run 'parcel doctor'."
            ))
        }
    }

    // MARK: DMG

    private func validateDMG(into bag: DiagnosticBag) {
        let dmg = configuration.dmg
        guard dmg.enabled else { return }

        switch configuration.effectiveDMGContents {
        case .pkg where !configuration.pkg.enabled:
            bag.add(.error(
                "[DMG] Contents=PKG, but [PKG] is disabled.",
                at: dmg.location,
                hint: "Enable [PKG], or set Contents=Application."
            ))
        case .application where configuration.application == nil:
            bag.add(.error(
                "[DMG] Contents=Application, but the configuration has no [Application].",
                at: dmg.location
            ))
        default:
            break
        }

        if let name = dmg.volumeName, name.count > 27 {
            bag.add(.warning(
                "Volume name '\(name)' is longer than 27 characters and will be truncated when mounted.",
                at: dmg.location
            ))
        }

        if dmg.windowWidth < 200 || dmg.windowHeight < 150 {
            bag.add(.error(
                "The disk image window is too small at \(dmg.windowWidth)x\(dmg.windowHeight).",
                at: dmg.location
            ))
        }

        for (label, position) in [("AppPosition", dmg.appPosition), ("ApplicationsPosition", dmg.applicationsPosition)] {
            guard let position else { continue }
            if position.x < 0 || position.y < 0 || position.x > dmg.windowWidth || position.y > dmg.windowHeight {
                bag.add(.warning(
                    "\(label) \(position.x),\(position.y) lies outside the \(dmg.windowWidth)x\(dmg.windowHeight) window.",
                    at: dmg.location
                ))
            }
        }

        if configuration.effectiveDMGContents == .pkg, dmg.appPosition != nil {
            bag.add(.warning(
                "AppPosition has no effect when the disk image contains a package.",
                at: dmg.location
            ))
        }
    }
}

import Foundation

/// Builds the distribution disk image.
///
/// The straightforward case — an application and a shortcut to /Applications —
/// needs no more than one `hdiutil` invocation. Anything with a background or
/// fixed icon positions has to be mounted read-write, arranged, then converted
/// to a compressed read-only image.
public struct DMGBuilder {
    public var configuration: ParcelConfiguration
    public var signer: CodeSigner?

    public init(configuration: ParcelConfiguration, signer: CodeSigner?) {
        self.configuration = configuration
        self.signer = signer
    }

    private var sourceDirectory: URL {
        configuration.buildDirectory.appendingPathComponent("dmg")
    }

    private var volumeName: String {
        configuration.dmg.volumeName ?? configuration.package.name
    }

    // MARK: Building

    /// - Parameters:
    ///   - plan: the staged payload, used for the application and payload layouts.
    ///   - packageURL: the built installer package, when the image carries one.
    public func build(plan: StagingPlan, packageURL: URL?) throws -> URL {
        let console = Console.shared

        let contents = try stageContents(plan: plan, packageURL: packageURL)
        let output = configuration.dmgURL
        try FileSystem.createDirectory(output.deletingLastPathComponent())
        try FileSystem.remove(output)

        if configuration.dmg.needsCustomLayout {
            try buildWithLayout(contents: contents, output: output)
        } else {
            try buildDirect(output: output)
        }

        if configuration.signing.enabled, let signer {
            let identity = try signer.applicationIdentity()
            let codesign = try Toolchain.shared.require(.codesign)
            var arguments = ["--force", "--sign", identity.name]
            if configuration.signing.timestamp { arguments.append("--timestamp") }
            arguments.append(output.path)
            try Shell.check(codesign, arguments, failureMessage: "Could not sign \(output.lastPathComponent).")
            console.detail("signed \(output.lastPathComponent)")
        }

        return output
    }

    /// The names placed at the top level of the volume, in the order they were
    /// added. The layout script positions them by name.
    private struct StagedContents {
        var primaryName: String?
        var hasApplicationsShortcut: Bool
        var backgroundFileName: String?
    }

    private func stageContents(plan: StagingPlan, packageURL: URL?) throws -> StagedContents {
        try FileSystem.resetDirectory(sourceDirectory)
        var contents = StagedContents(primaryName: nil, hasApplicationsShortcut: false, backgroundFileName: nil)

        switch configuration.effectiveDMGContents {
        case .pkg:
            guard let packageURL else {
                throw ParcelError(
                    "The disk image is set to contain the installer package, but no package was built.",
                    hint: "Enable [PKG], or set Contents=Application in [DMG]."
                )
            }
            let name = "Install \(configuration.package.name).pkg"
            try FileSystem.copy(from: packageURL, to: sourceDirectory.appendingPathComponent(name))
            contents.primaryName = name

        case .application:
            guard let applicationPath = plan.applicationPath else {
                throw ParcelError(
                    "The disk image is set to contain an application, but the payload has no .app bundle.",
                    hint: "Add an [Application] Source."
                )
            }
            let name = applicationPath.lastPathComponent
            try FileSystem.copy(from: applicationPath, to: sourceDirectory.appendingPathComponent(name))
            contents.primaryName = name

        case .payload:
            guard let base = plan.components.first(where: \.isBase) else {
                throw ParcelError("The disk image has no payload to carry.")
            }
            let entries = (try? FileSystem.manager.contentsOfDirectory(atPath: base.root.path)) ?? []
            for entry in entries {
                try FileSystem.copy(
                    from: base.root.appendingPathComponent(entry),
                    to: sourceDirectory.appendingPathComponent(entry)
                )
            }
            contents.primaryName = entries.first
        }

        // A drag-to-Applications shortcut only makes sense next to an app.
        let wantsShortcut = configuration.dmg.applicationsSymlink
            ?? (configuration.effectiveDMGContents == .application)
        if wantsShortcut {
            try FileSystem.createSymlink(
                at: sourceDirectory.appendingPathComponent("Applications"),
                pointingTo: "/Applications"
            )
            contents.hasApplicationsShortcut = true
        }

        if let background = configuration.dmg.background {
            let source = configuration.resolve(background)
            let fileName = "background." + source.pathExtension.lowercased()
            try FileSystem.copy(
                from: source,
                to: sourceDirectory.appendingPathComponent(".background").appendingPathComponent(fileName)
            )
            contents.backgroundFileName = fileName
        }

        if let icon = configuration.dmg.volumeIcon {
            try FileSystem.copy(
                from: configuration.resolve(icon),
                to: sourceDirectory.appendingPathComponent(".VolumeIcon.icns")
            )
        }

        return contents
    }

    /// One shot: compress straight from the staging folder.
    private func buildDirect(output: URL) throws {
        let hdiutil = try Toolchain.shared.require(.hdiutil)
        try Shell.check(
            hdiutil,
            [
                "create",
                "-srcfolder", sourceDirectory.path,
                "-volname", volumeName,
                "-fs", "HFS+",
                "-format", configuration.dmg.compressed ? "UDZO" : "UDRO",
                "-imagekey", "zlib-level=9",
                "-quiet",
                output.path,
            ],
            failureMessage: "hdiutil could not create \(output.lastPathComponent)."
        )
    }

    /// Mount, arrange in the Finder, then compress.
    private func buildWithLayout(contents: StagedContents, output: URL) throws {
        let console = Console.shared
        let hdiutil = try Toolchain.shared.require(.hdiutil)

        let temporaryImage = configuration.buildDirectory.appendingPathComponent("staged.dmg")
        try FileSystem.remove(temporaryImage)

        try Shell.check(
            hdiutil,
            [
                "create",
                "-srcfolder", sourceDirectory.path,
                "-volname", volumeName,
                "-fs", "HFS+",
                "-format", "UDRW",
                "-size", "\(writableImageSizeMB())m",
                "-quiet",
                temporaryImage.path,
            ],
            failureMessage: "hdiutil could not create the writable disk image."
        )

        // The image has to mount under /Volumes for the Finder to treat it as a
        // disk it can be told about, so hdiutil picks the mount point and we
        // read back where it landed.
        let mountPoint = try attach(temporaryImage)

        do {
            try applyLayout(contents: contents, mountPoint: mountPoint)
        } catch {
            try? detach(mountPoint: mountPoint)
            throw error
        }
        try detach(mountPoint: mountPoint)

        try Shell.check(
            hdiutil,
            [
                "convert", temporaryImage.path,
                "-format", configuration.dmg.compressed ? "UDZO" : "UDRO",
                "-imagekey", "zlib-level=9",
                "-quiet",
                "-o", output.path,
            ],
            failureMessage: "hdiutil could not compress the disk image."
        )
        try FileSystem.remove(temporaryImage)
        console.detail("laid out and compressed \(output.lastPathComponent)")
    }

    /// Mounts the writable image and returns where it actually appeared.
    /// macOS appends a suffix when a volume of the same name is already
    /// mounted, so the path cannot be assumed.
    private func attach(_ image: URL) throws -> URL {
        let hdiutil = try Toolchain.shared.require(.hdiutil)
        let result = try Shell.check(
            hdiutil,
            ["attach", image.path, "-readwrite", "-noverify", "-noautoopen", "-plist"],
            failureMessage: "Could not mount the disk image for layout."
        )

        guard let data = result.standardOutput.data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let mountPoint = entities.compactMap({ $0["mount-point"] as? String }).first
        else {
            throw ParcelError(
                "Could not tell where the disk image was mounted.",
                detail: result.combinedOutput
            )
        }
        Console.shared.detail("mounted at \(mountPoint)")
        return URL(fileURLWithPath: mountPoint)
    }

    private func applyLayout(contents: StagedContents, mountPoint: URL) throws {
        var positions: [(name: String, position: Point)] = []
        if let name = contents.primaryName, let position = configuration.dmg.appPosition {
            positions.append((name, position))
        }
        if contents.hasApplicationsShortcut, let position = configuration.dmg.applicationsPosition {
            positions.append(("Applications", position))
        }

        let layout = DMGLayout(
            volumeName: mountPoint.lastPathComponent,
            windowWidth: configuration.dmg.windowWidth,
            windowHeight: configuration.dmg.windowHeight,
            iconSize: configuration.dmg.iconSize,
            backgroundFileName: contents.backgroundFileName,
            itemPositions: positions
        )

        if !layout.isEmpty {
            guard let osascript = Toolchain.shared.path(for: .osascript) else {
                Console.shared.warning("osascript is unavailable; the disk image keeps the default Finder layout.")
                return
            }
            let result = try Shell.run(osascript, ["-"], stdin: layout.makeScript())
            if !result.succeeded {
                // Driving the Finder needs Automation permission, which a build
                // machine often withholds. The image is still perfectly usable.
                Console.shared.warning(
                    "Could not arrange the disk image window; it keeps the default Finder layout."
                )
                Console.shared.detail(result.combinedOutput)
            }
        }

        if configuration.dmg.volumeIcon != nil {
            try setCustomIconFlag(on: mountPoint)
        }
    }

    /// The custom volume icon only shows once the volume carries the custom
    /// icon flag, which only `SetFile` can write.
    private func setCustomIconFlag(on mountPoint: URL) throws {
        guard let setFile = Toolchain.shared.path(for: .setfile) else {
            Console.shared.warning("SetFile is unavailable; the custom volume icon will not be shown.")
            return
        }
        let result = try Shell.run(setFile, ["-a", "C", mountPoint.path])
        if !result.succeeded {
            Console.shared.warning("Could not mark the volume as having a custom icon.")
        }
    }

    private func detach(mountPoint: URL) throws {
        let hdiutil = try Toolchain.shared.require(.hdiutil)

        // The Finder frequently still holds the volume for a moment after the
        // layout script finishes, so give it a few tries before forcing.
        for attempt in 1...4 {
            let result = try Shell.run(hdiutil, ["detach", mountPoint.path, "-quiet"])
            if result.succeeded { return }
            if attempt == 3 {
                Console.shared.detail("volume still busy; forcing detach")
                let forced = try Shell.run(hdiutil, ["detach", mountPoint.path, "-force", "-quiet"])
                if forced.succeeded { return }
            }
            Thread.sleep(forTimeInterval: 1.0)
        }
        throw ParcelError(
            "Could not unmount the disk image at \(mountPoint.path).",
            hint: "Close any Finder window showing the volume and try again."
        )
    }

    /// Writable images need slack for the Finder's own metadata, so the payload
    /// size alone is not enough.
    private func writableImageSizeMB() -> Int {
        let bytes = FileSystem.directorySize(of: sourceDirectory)
        let megabytes = Double(bytes) / 1_000_000
        return max(32, Int(megabytes * 1.4) + 24)
    }
}

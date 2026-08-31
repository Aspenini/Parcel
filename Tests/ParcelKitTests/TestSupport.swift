import XCTest
@testable import ParcelKit

/// A throwaway directory that holds a `.parcel` file and whatever payload the
/// test needs to point at.
final class Fixture {
    let root: URL
    let packagingDirectory: URL

    init() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("parcel-tests-" + UUID().uuidString)
        packagingDirectory = root.appendingPathComponent("packaging")
        try FileSystem.createDirectory(packagingDirectory)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    func file(_ relativePath: String, contents: String = "x", mode: String? = nil) throws -> URL {
        let url = root.appendingPathComponent(relativePath)
        try FileSystem.write(contents, to: url)
        if let mode { try FileSystem.setMode(mode, on: url) }
        return url
    }

    /// A structurally valid application bundle, which is what the validator
    /// checks for.
    @discardableResult
    func appBundle(_ relativePath: String, identifier: String = "com.example.app") throws -> URL {
        let bundle = root.appendingPathComponent(relativePath)
        let name = bundle.deletingPathExtension().lastPathComponent
        try FileSystem.createDirectory(bundle.appendingPathComponent("Contents/MacOS"))
        try FileSystem.write("#!/bin/sh\n", to: bundle.appendingPathComponent("Contents/MacOS/\(name)"))
        try FileSystem.setMode("755", on: bundle.appendingPathComponent("Contents/MacOS/\(name)"))

        let plist: [String: Any] = [
            "CFBundleExecutable": name,
            "CFBundleIdentifier": identifier,
            "CFBundleName": name,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: bundle.appendingPathComponent("Contents/Info.plist"))
        return bundle
    }

    /// Writes a configuration and returns it decoded, with its diagnostics.
    func load(_ text: String, name: String = "test.parcel") throws -> ConfigurationLoader.LoadResult {
        let url = packagingDirectory.appendingPathComponent(name)
        try FileSystem.write(text, to: url)
        return try ConfigurationLoader.load(url, checkCertificates: false)
    }

    func decode(_ text: String, name: String = "test.parcel") throws -> (ParcelConfiguration, DiagnosticBag) {
        let url = packagingDirectory.appendingPathComponent(name)
        try FileSystem.write(text, to: url)

        let bag = DiagnosticBag()
        let document = try ParcelParser.parse(contentsOf: url, into: bag)
        let configuration = ConfigurationDecoder.decode(
            document,
            variables: VariableTable(ConfigurationLoader.builtinVariables(for: url)),
            into: bag
        )
        return (configuration, bag)
    }
}

extension DiagnosticBag {
    func hasError(containing text: String) -> Bool {
        errors.contains { $0.message.contains(text) }
    }

    func hasWarning(containing text: String) -> Bool {
        warnings.contains { $0.message.contains(text) }
    }

    var messages: String {
        diagnostics.map { "\($0.severity.rawValue): \($0.message)" }.joined(separator: "\n")
    }
}

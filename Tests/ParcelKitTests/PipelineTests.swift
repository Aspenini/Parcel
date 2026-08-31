import XCTest
@testable import ParcelKit

/// End-to-end coverage: these drive the real `pkgbuild` and `productbuild`, so
/// they check that what Parcel hands the native tools is actually acceptable.
final class PipelineTests: XCTestCase {
    private var fixture: Fixture!

    override func setUpWithError() throws {
        fixture = try Fixture()
        Console.shared.verbosity = .quiet
    }

    override func tearDown() {
        Console.shared.verbosity = .normal
    }

    func testBuildsAnUnsignedCommandLinePackage() throws {
        try fixture.file("build/quark", contents: "#!/bin/sh\necho quark\n", mode: "755")

        let result = try fixture.load("""
        [Package]
        Name=MyTool
        Identifier=com.example.mytool
        Version=1.0.0
        OutputDirectory=../dist

        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755

        [PKG]
        Enabled=true
        """)
        XCTAssertFalse(result.diagnostics.hasErrors, result.diagnostics.messages)

        let artifacts = try BuildPipeline(configuration: result.configuration).run()

        XCTAssertEqual(artifacts.count, 1)
        XCTAssertEqual(artifacts[0].lastPathComponent, "MyTool-1.0.0.pkg")
        XCTAssertTrue(FileSystem.exists(artifacts[0]))
        XCTAssertTrue(payloadPaths(of: artifacts[0]).contains("./usr/local/bin/quark"))
    }

    func testBuildsAPackageWithInstallerPagesAndScripts() throws {
        try fixture.file("build/quark", mode: "755")
        try fixture.file("packaging/resources/welcome.md", contents: "# Hello\n\nWelcome.\n")
        try fixture.file("packaging/scripts/after.sh", contents: "#!/bin/sh\nexit 0\n", mode: "755")

        let result = try fixture.load("""
        [Package]
        Name=MyTool
        Identifier=com.example.mytool
        Version=1.0.0
        OutputDirectory=../dist

        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755

        [Scripts]
        PostInstall=scripts/after.sh

        [Installer]
        Welcome=resources/welcome.md
        """)
        XCTAssertFalse(result.diagnostics.hasErrors, result.diagnostics.messages)

        let artifacts = try BuildPipeline(
            configuration: result.configuration,
            options: BuildOptions(keepIntermediates: true)
        ).run()

        let expanded = try expand(artifacts[0])
        XCTAssertTrue(FileSystem.exists(expanded.appendingPathComponent("Resources/welcome.html")))
        XCTAssertTrue(FileSystem.exists(expanded.appendingPathComponent("com.example.mytool.pkg/Scripts/postinstall")))
    }

    func testBuildsAMultiComponentPackage() throws {
        try fixture.file("build/quark", mode: "755")
        try fixture.appBundle("build/Quark.app")

        let result = try fixture.load("""
        [Package]
        Name=Quark Suite
        Identifier=com.example.suite
        Version=2.0.0
        OutputDirectory=../dist

        [Component "Application"]
        Source=../build/Quark.app
        Destination=/Applications/Quark.app

        [Component "CLI"]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        Required=false
        """)
        XCTAssertFalse(result.diagnostics.hasErrors, result.diagnostics.messages)

        let artifacts = try BuildPipeline(configuration: result.configuration).run()
        let expanded = try expand(artifacts[0])

        XCTAssertTrue(FileSystem.exists(expanded.appendingPathComponent("com.example.suite.application.pkg")))
        XCTAssertTrue(FileSystem.exists(expanded.appendingPathComponent("com.example.suite.cli.pkg")))

        let distribution = try String(
            contentsOf: expanded.appendingPathComponent("Distribution"),
            encoding: .utf8
        )
        XCTAssertTrue(distribution.contains("customize=\"allow\""))
    }

    func testBuildsADiskImageAroundThePackage() throws {
        try fixture.file("build/quark", mode: "755")

        let result = try fixture.load("""
        [Package]
        Name=MyTool
        Identifier=com.example.mytool
        Version=1.0.0
        OutputDirectory=../dist

        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755

        [PKG]
        Enabled=true

        [DMG]
        Enabled=true
        Contents=PKG
        VolumeName=MyTool
        """)
        XCTAssertFalse(result.diagnostics.hasErrors, result.diagnostics.messages)

        let artifacts = try BuildPipeline(configuration: result.configuration).run()

        XCTAssertEqual(artifacts.map(\.lastPathComponent), ["MyTool-1.0.0.pkg", "MyTool-1.0.0.dmg"])
        XCTAssertTrue(FileSystem.exists(artifacts[1]))
    }

    func testIntermediatesAreRemovedUnlessAskedFor() throws {
        try fixture.file("build/quark", mode: "755")

        let result = try fixture.load("""
        [Package]
        Name=MyTool
        Identifier=com.example.mytool
        Version=1.0.0
        OutputDirectory=../dist

        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        """)

        try BuildPipeline(configuration: result.configuration).run()
        XCTAssertFalse(FileSystem.exists(result.configuration.buildDirectory))

        try BuildPipeline(
            configuration: result.configuration,
            options: BuildOptions(keepIntermediates: true)
        ).run()
        XCTAssertTrue(FileSystem.exists(result.configuration.buildDirectory))
    }

    // MARK: Helpers

    private func expand(_ package: URL) throws -> URL {
        let destination = fixture.root
            .appendingPathComponent("expanded-" + UUID().uuidString)
        let result = try Shell.run("/usr/sbin/pkgutil", ["--expand", package.path, destination.path])
        XCTAssertTrue(result.succeeded, result.combinedOutput)
        return destination
    }

    private func payloadPaths(of package: URL) -> [String] {
        guard let expanded = try? expand(package) else { return [] }
        let boms = FileSystem.recursiveContents(of: expanded).filter { $0.lastPathComponent == "Bom" }
        return boms.flatMap { bom -> [String] in
            guard let result = try? Shell.run("/usr/bin/lsbom", ["-p", "f", bom.path]), result.succeeded else { return [] }
            return result.standardOutput.split(separator: "\n").map(String.init)
        }
    }
}

import XCTest
@testable import ParcelKit

final class StagingTests: XCTestCase {
    private var fixture: Fixture!

    override func setUpWithError() throws {
        fixture = try Fixture()
    }

    private let header = """
    [Package]
    Name=Quark
    Identifier=com.example.quark
    Version=1.0.0

    """

    private func plan(_ text: String) throws -> StagingPlan {
        let result = try fixture.load(header + text)
        XCTAssertFalse(result.diagnostics.hasErrors, result.diagnostics.messages)
        return try Stager(configuration: result.configuration).plan()
    }

    func testResolvesInstallPaths() throws {
        try fixture.file("build/quark", mode: "755")

        let plan = try plan("""
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        """)

        XCTAssertEqual(plan.allItems.count, 1)
        XCTAssertEqual(plan.allItems[0].installPath, "/usr/local/bin/quark")
        XCTAssertEqual(plan.allItems[0].mode, "755")
    }

    func testExpandsWildcardsIntoTheDestinationDirectory() throws {
        try fixture.file("assets/a.txt")
        try fixture.file("assets/b.txt")

        let plan = try plan("""
        [Files]
        Source=../assets/*
        Destination=/Library/Quark/Resources/
        """)

        XCTAssertEqual(
            plan.allItems.map(\.installPath).sorted(),
            ["/Library/Quark/Resources/a.txt", "/Library/Quark/Resources/b.txt"]
        )
    }

    func testATrailingSlashMeansIntoThatDirectory() throws {
        try fixture.file("build/quark")

        let plan = try plan("""
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/
        """)

        XCTAssertEqual(plan.allItems[0].installPath, "/usr/local/bin/quark")
    }

    func testComponentsBecomeSeparateStagingRoots() throws {
        try fixture.file("build/quark", mode: "755")
        try fixture.appBundle("build/Quark.app")

        let plan = try plan("""
        [Component "Application"]
        Source=../build/Quark.app
        Destination=/Applications/Quark.app

        [Component "CLI"]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        Required=false
        """)

        XCTAssertEqual(plan.components.count, 2)
        XCTAssertEqual(plan.components.map(\.name), ["Application", "CLI"])
        XCTAssertNotEqual(plan.components[0].root, plan.components[1].root)
        XCTAssertEqual(plan.components[1].identifier, "com.example.quark.cli")
        XCTAssertFalse(plan.components[1].required)
    }

    func testBasePayloadBecomesTheBaseComponent() throws {
        try fixture.appBundle("build/Quark.app")

        let plan = try plan("""
        [Application]
        Source=../build/Quark.app
        """)

        XCTAssertEqual(plan.components.count, 1)
        XCTAssertTrue(plan.components[0].isBase)
        XCTAssertEqual(plan.components[0].identifier, "com.example.quark")
    }

    func testSignTargetsPointAtStagedCopies() throws {
        try fixture.file("build/quark", mode: "755")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        Sign=true

        [Signing]
        Enabled=true
        """)
        let plan = try Stager(configuration: result.configuration).plan()

        XCTAssertEqual(plan.signTargets.count, 1)
        XCTAssertTrue(plan.signTargets[0].path.contains("staging"))
        XCTAssertTrue(plan.signTargets[0].path.hasSuffix("/usr/local/bin/quark"))
    }

    func testStagingCopiesFilesIntoTheInstallLayout() throws {
        try fixture.file("build/quark", contents: "binary", mode: "755")
        try fixture.file("config/default.conf", contents: "setting=1")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755

        Source=../config/default.conf
        Destination=/Library/Application Support/Quark/default.conf
        Mode=644
        """)

        let stager = Stager(configuration: result.configuration)
        let plan = try stager.stage()
        let base = try XCTUnwrap(plan.components.first)

        let binary = base.root.appendingPathComponent("usr/local/bin/quark")
        let configuration = base.root.appendingPathComponent("Library/Application Support/Quark/default.conf")

        XCTAssertTrue(FileSystem.exists(binary))
        XCTAssertTrue(FileSystem.exists(configuration))
        XCTAssertEqual(try String(contentsOf: binary, encoding: .utf8), "binary")

        let attributes = try FileManager.default.attributesOfItem(atPath: binary.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.int16Value, 0o755)
    }

    func testStagingLeavesTheSourceUntouched() throws {
        let source = try fixture.file("build/quark", contents: "binary", mode: "644")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        """)
        _ = try Stager(configuration: result.configuration).stage()

        let attributes = try FileManager.default.attributesOfItem(atPath: source.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.int16Value, 0o644)
    }

    func testScriptsAreStagedWithTheNamesPkgbuildExpects() throws {
        try fixture.file("build/quark", mode: "755")
        try fixture.file("packaging/scripts/after.sh", contents: "#!/bin/sh\nexit 0\n", mode: "755")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755

        [Scripts]
        PostInstall=scripts/after.sh
        """)

        let plan = try Stager(configuration: result.configuration).stage()
        let directory = try XCTUnwrap(plan.scriptsDirectory)

        XCTAssertTrue(FileSystem.exists(directory.appendingPathComponent("postinstall")))
        XCTAssertFalse(FileSystem.exists(directory.appendingPathComponent("preinstall")))
        XCTAssertTrue(FileSystem.isExecutable(directory.appendingPathComponent("postinstall")))
    }
}

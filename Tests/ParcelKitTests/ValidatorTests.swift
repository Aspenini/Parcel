import XCTest
@testable import ParcelKit

final class ValidatorTests: XCTestCase {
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

    func testAcceptsAWellFormedConfiguration() throws {
        try fixture.file("build/quark", mode: "755")
        try fixture.appBundle("build/Quark.app")

        let result = try fixture.load(header + """
        [Application]
        Source=../build/Quark.app

        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        """)

        XCTAssertFalse(result.diagnostics.hasErrors, result.diagnostics.messages)
    }

    func testRejectsMissingSource() throws {
        let result = try fixture.load(header + """
        [Files]
        Source=../build/absent
        Destination=/usr/local/bin/absent
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "does not exist"))
    }

    func testRejectsRelativeDestination() throws {
        try fixture.file("build/quark")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=usr/local/bin/quark
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "not an absolute install path"))
    }

    func testRejectsProtectedInstallLocation() throws {
        try fixture.file("build/quark")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/bin/quark
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "protected by the system"))
    }

    func testRejectsDuplicateDestinations() throws {
        try fixture.file("build/quark")
        try fixture.file("build/other")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark

        Source=../build/other
        Destination=/usr/local/bin/quark
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "Two payloads install to"))
    }

    func testRejectsInvalidMode() throws {
        try fixture.file("build/quark")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=99x
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "not a valid octal permission"))
    }

    func testRequiresDirectoryDestinationForWildcards() throws {
        try fixture.file("assets/a.txt")

        let result = try fixture.load(header + """
        [Files]
        Source=../assets/*
        Destination=/Library/Quark/Resources
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "wildcard source needs a directory destination"))
    }

    func testAcceptsWildcardIntoDirectory() throws {
        try fixture.file("assets/a.txt")
        try fixture.file("assets/b.txt")

        let result = try fixture.load(header + """
        [Files]
        Source=../assets/*
        Destination=/Library/Quark/Resources/
        """)

        XCTAssertFalse(result.diagnostics.hasErrors, result.diagnostics.messages)
    }

    func testRejectsWildcardMatchingNothing() throws {
        try FileSystem.createDirectory(fixture.root.appendingPathComponent("assets"))

        let result = try fixture.load(header + """
        [Files]
        Source=../assets/*
        Destination=/Library/Quark/Resources/
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "matches no files"))
    }

    func testRejectsAppBundleWithoutInfoPlist() throws {
        try FileSystem.createDirectory(fixture.root.appendingPathComponent("build/Broken.app/Contents/MacOS"))

        let result = try fixture.load(header + """
        [Application]
        Source=../build/Broken.app
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "no Contents/Info.plist"))
    }

    func testRejectsAppBundleWithMissingExecutable() throws {
        let bundle = try fixture.appBundle("build/Quark.app")
        try FileSystem.remove(bundle.appendingPathComponent("Contents/MacOS/Quark"))

        let result = try fixture.load(header + """
        [Application]
        Source=../build/Quark.app
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "is missing"))
    }

    func testRejectsAConfigurationThatInstallsNothing() throws {
        let result = try fixture.load(header + """
        [PKG]
        Enabled=true
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "installs nothing"))
    }

    func testRejectsDisablingBothOutputs() throws {
        try fixture.file("build/quark")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark

        [PKG]
        Enabled=false

        [DMG]
        Enabled=false
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "nothing to build"))
    }

    func testNotarizationRequiresSigning() throws {
        try fixture.file("build/quark")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark

        [Notarization]
        Enabled=true
        Profile=release
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "Notarization requires signing"))
    }

    func testNotarizationRequiresProfile() throws {
        try fixture.file("build/quark")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark

        [Signing]
        Enabled=true

        [Notarization]
        Enabled=true
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "missing Profile"))
    }

    func testDiskImageOfPackageRequiresPackage() throws {
        try fixture.file("build/quark")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark

        [PKG]
        Enabled=false

        [DMG]
        Enabled=true
        Contents=PKG
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "[PKG] is disabled"))
    }

    func testWarnsAboutUnsignedPayloadMarkedForSigning() throws {
        try fixture.file("build/quark", mode: "755")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        Sign=true
        """)

        XCTAssertTrue(result.diagnostics.hasWarning(containing: "[Signing] is not enabled"))
    }

    func testWarnsAboutNonExecutableCommandLineTool() throws {
        try fixture.file("build/quark", mode: "644")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        """)

        XCTAssertTrue(result.diagnostics.hasWarning(containing: "not executable"))
    }

    func testRejectsMissingInstallerPage() throws {
        try fixture.file("build/quark", mode: "755")

        let result = try fixture.load(header + """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755

        [Installer]
        Welcome=resources/absent.md
        """)

        XCTAssertTrue(result.diagnostics.hasError(containing: "does not exist"))
    }

    func testWarnsAboutIdentifierThatIsNotReverseDNS() throws {
        try fixture.file("build/quark", mode: "755")

        let result = try fixture.load("""
        [Package]
        Name=Quark
        Identifier=quark
        Version=1.0.0

        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        """)

        XCTAssertTrue(result.diagnostics.hasWarning(containing: "reverse-DNS"))
    }
}

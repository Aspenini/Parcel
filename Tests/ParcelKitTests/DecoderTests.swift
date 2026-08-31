import XCTest
@testable import ParcelKit

final class DecoderTests: XCTestCase {
    private var fixture: Fixture!

    override func setUpWithError() throws {
        fixture = try Fixture()
    }

    func testDecodesPackageSettings() throws {
        let (configuration, bag) = try fixture.decode("""
        [Package]
        Name=Quark Downloader
        Identifier=com.example.quark
        Version=1.2.0
        OutputDirectory=../dist
        """)

        XCTAssertFalse(bag.hasErrors, bag.messages)
        XCTAssertEqual(configuration.package.name, "Quark Downloader")
        XCTAssertEqual(configuration.package.identifier, "com.example.quark")
        XCTAssertEqual(configuration.package.artifactStem, "Quark Downloader-1.2.0")
        XCTAssertEqual(configuration.package.outputDirectory.lastPathComponent, "dist")
    }

    func testOutputDirectoryDefaultsBesideTheConfiguration() throws {
        let (configuration, _) = try fixture.decode("""
        [Package]
        Name=Q
        Identifier=com.example.q
        Version=1.0
        """)

        XCTAssertEqual(
            configuration.package.outputDirectory,
            fixture.packagingDirectory.appendingPathComponent("dist").standardizedFileURL
        )
    }

    func testSplitsFilesIntoSeparateEntries() throws {
        let (configuration, bag) = try fixture.decode("""
        [Package]
        Name=Q
        Identifier=com.example.q
        Version=1.0

        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        Sign=true

        Source=../config/default.conf
        Destination=/Library/Application Support/Quark/default.conf
        Mode=644
        """)

        XCTAssertFalse(bag.hasErrors, bag.messages)
        XCTAssertEqual(configuration.files.count, 2)
        XCTAssertEqual(configuration.files[0].mode, "755")
        XCTAssertTrue(configuration.files[0].sign)
        XCTAssertEqual(configuration.files[1].destination, "/Library/Application Support/Quark/default.conf")
        XCTAssertFalse(configuration.files[1].sign)
    }

    func testApplicationDefaultsToApplicationsFolder() throws {
        let (configuration, _) = try fixture.decode("""
        [Package]
        Name=Q
        Identifier=com.example.q
        Version=1.0

        [Application]
        Source=../build/Quark Downloader.app
        """)

        XCTAssertEqual(configuration.applicationPayload?.destination, "/Applications/Quark Downloader.app")
    }

    func testDecodesComponents() throws {
        let (configuration, bag) = try fixture.decode("""
        [Package]
        Name=Q
        Identifier=com.example.q
        Version=1.0

        [Component "CLI"]
        Required=false
        Default=true
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755

        [Component "Developer Tools"]
        Source=../dev/*
        Destination=/Library/Q/Developer/
        Required=false
        Default=false
        """)

        XCTAssertFalse(bag.hasErrors, bag.messages)
        XCTAssertEqual(configuration.components.count, 2)
        XCTAssertFalse(configuration.components[0].required)
        XCTAssertTrue(configuration.components[0].enabledByDefault)
        XCTAssertFalse(configuration.components[1].enabledByDefault)
        XCTAssertEqual(configuration.components[1].slug, "developer-tools")
        XCTAssertEqual(
            configuration.components[1].packageIdentifier(productIdentifier: "com.example.q"),
            "com.example.q.developer-tools"
        )
    }

    func testKeysBeforeSourceStillBelongToTheComponent() throws {
        let (configuration, bag) = try fixture.decode("""
        [Package]
        Name=Q
        Identifier=com.example.q
        Version=1.0

        [Component "CLI"]
        Required=false
        Source=../build/quark
        Destination=/usr/local/bin/quark
        """)

        XCTAssertFalse(bag.hasErrors, bag.messages)
        XCTAssertEqual(configuration.components[0].files.count, 1)
    }

    func testPackageIsTheDefaultOutput() throws {
        let (configuration, _) = try fixture.decode("""
        [Package]
        Name=Q
        Identifier=com.example.q
        Version=1.0
        """)

        XCTAssertTrue(configuration.pkg.enabled)
        XCTAssertFalse(configuration.dmg.enabled)
    }

    func testEnablingOnlyADiskImageTurnsThePackageOff() throws {
        let (configuration, _) = try fixture.decode("""
        [Package]
        Name=Q
        Identifier=com.example.q
        Version=1.0

        [DMG]
        Enabled=true
        """)

        XCTAssertTrue(configuration.dmg.enabled)
        XCTAssertFalse(configuration.pkg.enabled)
    }

    func testBothOutputsCanBeEnabled() throws {
        let (configuration, _) = try fixture.decode("""
        [Package]
        Name=Q
        Identifier=com.example.q
        Version=1.0

        [PKG]
        Enabled=true

        [DMG]
        Enabled=true
        Contents=PKG
        """)

        XCTAssertTrue(configuration.pkg.enabled)
        XCTAssertTrue(configuration.dmg.enabled)
        XCTAssertEqual(configuration.effectiveDMGContents, .pkg)
    }

    func testDiskImageDefaultsToTheApplicationWhenThereIsNoPackage() throws {
        let (configuration, _) = try fixture.decode("""
        [Package]
        Name=Q
        Identifier=com.example.q
        Version=1.0

        [Application]
        Source=../build/Q.app

        [PKG]
        Enabled=false

        [DMG]
        Enabled=true
        """)

        XCTAssertEqual(configuration.effectiveDMGContents, .application)
    }

    func testDragToApplicationsLayout() throws {
        let (configuration, bag) = try fixture.decode("""
        [Package]
        Name=Q
        Identifier=com.example.q
        Version=1.0

        [DMG]
        Enabled=true
        Layout=DragToApplications
        AppPosition=180,200
        ApplicationsPosition=540,200
        WindowWidth=720
        WindowHeight=420
        """)

        XCTAssertFalse(bag.hasErrors, bag.messages)
        XCTAssertEqual(configuration.dmg.applicationsSymlink, true)
        XCTAssertEqual(configuration.dmg.appPosition, Point(x: 180, y: 200))
        XCTAssertEqual(configuration.dmg.windowWidth, 720)
        XCTAssertTrue(configuration.dmg.needsCustomLayout)
    }

    func testWarnsAboutUnknownKeysAndSections() throws {
        let (_, bag) = try fixture.decode("""
        [Package]
        Name=Q
        Identifer=com.example.q
        Version=1.0

        [Flavour]
        Kind=chocolate
        """)

        XCTAssertTrue(bag.hasWarning(containing: "Unknown key 'Identifer'"))
        XCTAssertTrue(bag.hasWarning(containing: "Unknown section [Flavour]"))
    }

    func testReportsPayloadWithoutDestination() throws {
        let (_, bag) = try fixture.decode("""
        [Package]
        Name=Q
        Identifier=com.example.q
        Version=1.0

        [Files]
        Source=../build/quark
        """)

        XCTAssertTrue(bag.hasError(containing: "has no Destination"))
    }

    func testRejectsMalformedBoolean() throws {
        let (_, bag) = try fixture.decode("""
        [Package]
        Name=Q
        Identifier=com.example.q
        Version=1.0

        [PKG]
        Enabled=perhaps
        """)

        XCTAssertTrue(bag.hasError(containing: "expects true or false"))
    }
}

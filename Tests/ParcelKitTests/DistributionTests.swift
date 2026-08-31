import XCTest
@testable import ParcelKit

final class DistributionTests: XCTestCase {
    private var fixture: Fixture!

    override func setUpWithError() throws {
        fixture = try Fixture()
    }

    private func distribution(for text: String) throws -> String {
        let result = try fixture.load("""
        [Package]
        Name=Quark Suite
        Identifier=com.example.quark
        Version=2.0.0

        """ + text)
        XCTAssertFalse(result.diagnostics.hasErrors, result.diagnostics.messages)

        let plan = try Stager(configuration: result.configuration).plan()
        return DistributionBuilder(
            configuration: result.configuration,
            components: plan.components,
            resources: StagedInstallerResources()
        ).makeXML()
    }

    func testSingleComponentInstallerOffersNoChoices() throws {
        try fixture.file("build/quark", mode: "755")

        let xml = try distribution(for: """
        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        """)

        XCTAssertTrue(xml.contains("customize=\"never\""))
        XCTAssertTrue(xml.contains("<title>Quark Suite</title>"))
        XCTAssertTrue(xml.contains("<organization>com.example</organization>"))
        XCTAssertTrue(xml.contains("id=\"com.example.quark\" version=\"2.0.0\""))
    }

    func testOptionalComponentsMakeTheInstallerCustomisable() throws {
        try fixture.appBundle("build/Quark.app")
        try fixture.file("build/quark", mode: "755")

        let xml = try distribution(for: """
        [Component "Application"]
        Source=../build/Quark.app
        Destination=/Applications/Quark.app
        Required=true

        [Component "CLI"]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        Required=false
        Default=false
        """)

        XCTAssertTrue(xml.contains("customize=\"allow\""))
        // The required component is listed but cannot be switched off.
        XCTAssertTrue(xml.contains(
            "id=\"com.example.quark.application.choice\" title=\"Application\" visible=\"true\" start_selected=\"true\" start_enabled=\"false\""
        ))
        XCTAssertTrue(xml.contains(
            "id=\"com.example.quark.cli.choice\" title=\"CLI\" visible=\"true\" start_selected=\"false\" start_enabled=\"true\""
        ))
    }

    func testInstallerPagesAreReferenced() throws {
        try fixture.file("build/quark", mode: "755")
        let result = try fixture.load("""
        [Package]
        Name=Quark
        Identifier=com.example.quark
        Version=1.0.0

        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        """)

        var resources = StagedInstallerResources()
        resources.welcome = InstallerResource(fileName: "welcome.html", mimeType: "text/html")
        resources.license = InstallerResource(fileName: "license.txt", mimeType: "text/plain")
        resources.background = "background.png"

        let plan = try Stager(configuration: result.configuration).plan()
        let xml = DistributionBuilder(
            configuration: result.configuration,
            components: plan.components,
            resources: resources
        ).makeXML()

        XCTAssertTrue(xml.contains("<welcome file=\"welcome.html\" mime-type=\"text/html\"/>"))
        XCTAssertTrue(xml.contains("<license file=\"license.txt\" mime-type=\"text/plain\"/>"))
        XCTAssertFalse(xml.contains("<readme"))
        XCTAssertTrue(xml.contains("<background file=\"background.png\""))
    }

    func testEscapesTextThatWouldBreakTheXML() throws {
        try fixture.file("build/quark", mode: "755")

        let result = try fixture.load("""
        [Package]
        Name=Bits & Bobs <Pro>
        Identifier=com.example.bits
        Version=1.0.0

        [Files]
        Source=../build/quark
        Destination=/usr/local/bin/quark
        Mode=755
        """)

        let plan = try Stager(configuration: result.configuration).plan()
        let xml = DistributionBuilder(
            configuration: result.configuration,
            components: plan.components,
            resources: StagedInstallerResources()
        ).makeXML()

        XCTAssertTrue(xml.contains("<title>Bits &amp; Bobs &lt;Pro&gt;</title>"))
        XCTAssertNoThrow(try XMLDocument(xmlString: xml))
    }
}

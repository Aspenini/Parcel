import XCTest
@testable import ParcelKit

final class ParserTests: XCTestCase {
    private let url = URL(fileURLWithPath: "/tmp/test.parcel")

    private func parse(_ text: String) -> (RawDocument, DiagnosticBag) {
        let bag = DiagnosticBag()
        return (ParcelParser.parse(text: text, url: url, into: bag), bag)
    }

    func testReadsSectionsAndKeys() {
        let (document, bag) = parse("""
        [Package]
        Name=Quark
        Version = 1.2.0
        """)

        XCTAssertFalse(bag.hasErrors)
        XCTAssertEqual(document.sections.count, 1)
        XCTAssertEqual(document.sections[0].name, "Package")
        XCTAssertEqual(document.sections[0].entries.map(\.key), ["Name", "Version"])
        XCTAssertEqual(document.sections[0].entries[1].value, "1.2.0")
    }

    func testIgnoresCommentsAndBlankLines() {
        let (document, bag) = parse("""
        # a comment
        ; another one

        [PKG]
        Enabled=true
        """)

        XCTAssertFalse(bag.hasErrors)
        XCTAssertEqual(document.sections.count, 1)
        XCTAssertEqual(document.sections[0].entries.count, 1)
    }

    func testReadsLabelledSections() {
        let (document, _) = parse("""
        [Component "Developer Tools"]
        Source=tools
        """)

        XCTAssertEqual(document.sections[0].name, "Component")
        XCTAssertEqual(document.sections[0].label, "Developer Tools")
        XCTAssertEqual(document.sections[0].displayName, "Component \"Developer Tools\"")
    }

    func testKeepsEqualsSignsInsideValues() {
        let (document, _) = parse("""
        [Signing]
        ApplicationIdentity=Developer ID Application: Example (A=B)
        """)

        XCTAssertEqual(document.sections[0].entries[0].value, "Developer ID Application: Example (A=B)")
    }

    func testPreservesSpacesInsidePaths() {
        let (document, _) = parse("""
        [Application]
        Source=../build/My Great App.app
        """)

        XCTAssertEqual(document.sections[0].entries[0].value, "../build/My Great App.app")
    }

    func testStripsSurroundingQuotes() {
        let (document, _) = parse("""
        [DMG]
        VolumeName="Quark Downloader"
        """)

        XCTAssertEqual(document.sections[0].entries[0].value, "Quark Downloader")
    }

    func testReportsKeyBeforeAnySection() {
        let (_, bag) = parse("Name=Quark")

        XCTAssertTrue(bag.hasErrors)
        XCTAssertEqual(bag.errors.first?.location?.line, 1)
    }

    func testReportsUnterminatedSectionHeader() {
        let (_, bag) = parse("[Package\nName=Quark")

        XCTAssertTrue(bag.hasErrors)
        XCTAssertTrue(bag.errors.contains { $0.message.contains("Unterminated section header") })
    }

    func testReportsLineWithoutSeparator() {
        let (_, bag) = parse("""
        [Package]
        Name
        """)

        XCTAssertTrue(bag.errors.contains { $0.message.contains("Key=Value") })
        XCTAssertEqual(bag.errors.first?.location?.line, 2)
    }

    func testMergesRepeatedSections() {
        let (document, _) = parse("""
        [Files]
        Source=a
        Destination=/tmp/a

        [PKG]
        Enabled=true

        [Files]
        Source=b
        Destination=/tmp/b
        """)

        XCTAssertEqual(document.entries(inSectionNamed: "Files").count, 4)
    }
}

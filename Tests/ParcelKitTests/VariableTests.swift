import XCTest
@testable import ParcelKit

final class VariableTests: XCTestCase {
    private let location = SourceLocation(file: URL(fileURLWithPath: "/tmp/test.parcel"), line: 7)

    func testExpandsKnownVariables() {
        let table = VariableTable(["CargoPackageName": "quark", "CargoPackageVersion": "1.2.0"])
        let bag = DiagnosticBag()

        let result = table.expand("/usr/local/bin/{CargoPackageName}", at: location, into: bag)

        XCTAssertEqual(result, "/usr/local/bin/quark")
        XCTAssertFalse(bag.hasErrors)
    }

    func testExpandsSeveralInOneValue() {
        let table = VariableTable(["Name": "quark", "Version": "1.2.0"])
        let bag = DiagnosticBag()

        XCTAssertEqual(table.expand("{Name}-{Version}.pkg", at: location, into: bag), "quark-1.2.0.pkg")
    }

    func testReportsUnknownVariable() {
        let bag = DiagnosticBag()

        _ = VariableTable(["Known": "x"]).expand("{Unknown}", at: location, into: bag)

        XCTAssertTrue(bag.hasErrors)
        XCTAssertEqual(bag.errors.first?.location?.line, 7)
        XCTAssertTrue(bag.errors.first?.hint?.contains("{Known}") ?? false)
    }

    func testReportsUnterminatedReference() {
        let bag = DiagnosticBag()

        _ = VariableTable().expand("{Name", at: location, into: bag)

        XCTAssertTrue(bag.errors.contains { $0.message.contains("Unterminated") })
    }

    func testDoubledBracesAreLiteral() {
        let bag = DiagnosticBag()

        XCTAssertEqual(VariableTable().expand("{{Name}}", at: location, into: bag), "{Name}")
        XCTAssertFalse(bag.hasErrors)
    }

    func testReadsVariablesFromTheEnvironment() {
        let table = VariableTable.fromEnvironment([
            "PARCEL_VAR_CargoBinary": "/tmp/target/release/quark",
            "PATH": "/usr/bin",
        ])

        XCTAssertEqual(table["CargoBinary"], "/tmp/target/release/quark")
        XCTAssertNil(table["PATH"])
    }
}

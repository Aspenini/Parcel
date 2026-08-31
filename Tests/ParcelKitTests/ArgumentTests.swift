import XCTest
@testable import ParcelKit

final class ArgumentTests: XCTestCase {
    func testParsesCommandAndConfiguration() throws {
        let parsed = try ArgumentParser.parse(["build", "packaging/release.parcel"])

        XCTAssertEqual(parsed.command, .build)
        XCTAssertEqual(parsed.configurationPath, "packaging/release.parcel")
    }

    func testConfigurationMayBeOmitted() throws {
        let parsed = try ArgumentParser.parse(["check"])

        XCTAssertEqual(parsed.command, .check)
        XCTAssertNil(parsed.configurationPath)
    }

    func testParsesFlagsBeforeAndAfterPositionals() throws {
        let parsed = try ArgumentParser.parse(["--verbose", "build", "a.parcel", "--dry-run"])

        XCTAssertEqual(parsed.command, .build)
        XCTAssertEqual(parsed.configurationPath, "a.parcel")
        XCTAssertEqual(parsed.verbosity, .verbose)
        XCTAssertTrue(parsed.dryRun)
    }

    func testParsesDefinitions() throws {
        let parsed = try ArgumentParser.parse([
            "build", "-D", "CargoPackageName=quark", "--define", "CargoPackageVersion=1.2.0",
        ])

        XCTAssertEqual(parsed.defines["CargoPackageName"], "quark")
        XCTAssertEqual(parsed.defines["CargoPackageVersion"], "1.2.0")
    }

    func testDefinitionValuesMayContainEqualsSigns() throws {
        let parsed = try ArgumentParser.parse(["build", "-D", "Flags=-a=1"])

        XCTAssertEqual(parsed.defines["Flags"], "-a=1")
    }

    func testRejectsMalformedDefinition() {
        XCTAssertThrowsError(try ArgumentParser.parse(["build", "-D", "novalue"]))
    }

    func testRejectsUnknownCommand() {
        XCTAssertThrowsError(try ArgumentParser.parse(["frobnicate"]))
    }

    func testRejectsUnknownOption() {
        XCTAssertThrowsError(try ArgumentParser.parse(["build", "--wat"]))
    }

    func testCredentialsTakesOperandsRatherThanAConfiguration() throws {
        let parsed = try ArgumentParser.parse(["credentials", "add", "parcel-release"])

        XCTAssertEqual(parsed.command, .credentials)
        XCTAssertNil(parsed.configurationPath)
        XCTAssertEqual(parsed.operands, ["add", "parcel-release"])
    }

    func testDoctorNeedsNoConfiguration() throws {
        XCTAssertFalse(try ArgumentParser.parse(["doctor"]).command.needsConfiguration)
        XCTAssertTrue(try ArgumentParser.parse(["build"]).command.needsConfiguration)
    }

    func testNoArgumentsShowsHelp() throws {
        XCTAssertEqual(try ArgumentParser.parse([]).command, .help)
    }

    func testOutputOverride() throws {
        let parsed = try ArgumentParser.parse(["build", "a.parcel", "-o", "/tmp/out"])

        XCTAssertEqual(parsed.outputOverride, "/tmp/out")
    }
}

import XCTest
@testable import ParcelKit

final class IdentityParsingTests: XCTestCase {
    private let output = """
      1) A1B2C3D4E5F60718293A4B5C6D7E8F9012345678 "Developer ID Application: Example Ltd (ABCDE12345)"
      2) 00112233445566778899AABBCCDDEEFF00112233 "Developer ID Installer: Example Ltd (ABCDE12345)"
      3) FFEEDDCCBBAA99887766554433221100FFEEDDCC "Apple Development: someone@example.com (XYZ9876543)"
         3 valid identities found
    """

    func testParsesTheIdentityList() {
        let identities = IdentityStore.parse(output)

        XCTAssertEqual(identities.count, 3)
        XCTAssertEqual(identities[0].name, "Developer ID Application: Example Ltd (ABCDE12345)")
        XCTAssertEqual(identities[0].sha1, "A1B2C3D4E5F60718293A4B5C6D7E8F9012345678")
    }

    func testExtractsTheTeamIdentifier() {
        let identities = IdentityStore.parse(output)

        XCTAssertEqual(identities[0].teamID, "ABCDE12345")
        XCTAssertEqual(identities[2].teamID, "XYZ9876543")
    }

    func testMatchesCertificateKind() {
        let identities = IdentityStore.parse(output)

        XCTAssertTrue(identities[0].matches(.application))
        XCTAssertFalse(identities[0].matches(.installer))
        XCTAssertTrue(identities[1].matches(.installer))
        XCTAssertFalse(identities[2].matches(.application))
    }

    func testIgnoresNonIdentityLines() {
        XCTAssertTrue(IdentityStore.parse("     0 valid identities found").isEmpty)
        XCTAssertTrue(IdentityStore.parse("").isEmpty)
    }
}

final class NestedCodeTests: XCTestCase {
    private var fixture: Fixture!

    override func setUpWithError() throws {
        fixture = try Fixture()
    }

    private func signer() throws -> CodeSigner {
        let result = try fixture.load("""
        [Package]
        Name=Quark
        Identifier=com.example.quark
        Version=1.0.0

        [Application]
        Source=../build/Quark.app

        [Signing]
        Enabled=true
        """)
        return CodeSigner(configuration: result.configuration)
    }

    func testFindsNestedLibrariesAndSkipsTheMainExecutable() throws {
        let bundle = try fixture.appBundle("build/Quark.app")
        try fixture.file("build/Quark.app/Contents/Frameworks/libhelper.dylib")
        try fixture.file("build/Quark.app/Contents/Resources/data.json", contents: "{}")

        let nested = try signer().nestedCode(in: bundle)
        let names = nested.map(\.lastPathComponent)

        XCTAssertTrue(names.contains("libhelper.dylib"))
        XCTAssertFalse(names.contains("Quark"), "the main executable is sealed with the bundle")
        XCTAssertFalse(names.contains("data.json"))
    }

    func testFindsNestedBundles() throws {
        let bundle = try fixture.appBundle("build/Quark.app")
        try fixture.appBundle("build/Quark.app/Contents/XPCServices/Helper.xpc", identifier: "com.example.helper")

        let nested = try signer().nestedCode(in: bundle)

        XCTAssertTrue(nested.map(\.lastPathComponent).contains("Helper.xpc"))
    }

    func testOrdersDeepestFirst() throws {
        let bundle = try fixture.appBundle("build/Quark.app")
        try fixture.appBundle("build/Quark.app/Contents/XPCServices/Helper.xpc", identifier: "com.example.helper")
        try fixture.file("build/Quark.app/Contents/XPCServices/Helper.xpc/Contents/Frameworks/libdeep.dylib")
        try fixture.file("build/Quark.app/Contents/Frameworks/libshallow.dylib")

        let nested = try signer().nestedCode(in: bundle)
        let deep = try XCTUnwrap(nested.firstIndex { $0.lastPathComponent == "libdeep.dylib" })
        let helper = try XCTUnwrap(nested.firstIndex { $0.lastPathComponent == "Helper.xpc" })

        XCTAssertLessThan(deep, helper, "a framework must be signed after everything inside it")
    }
}

final class NotarizationResponseTests: XCTestCase {
    private var notarizer: Notarizer!

    override func setUpWithError() throws {
        let fixture = try Fixture()
        let result = try fixture.load("""
        [Package]
        Name=Quark
        Identifier=com.example.quark
        Version=1.0.0
        """)
        notarizer = Notarizer(configuration: result.configuration)
    }

    func testReadsAnAcceptedSubmission() throws {
        let parsed = try XCTUnwrap(notarizer.parse("""
        {"id":"abc-123","message":"Processing complete","status":"Accepted"}
        """))

        XCTAssertTrue(parsed.accepted)
        XCTAssertEqual(parsed.submissionID, "abc-123")
    }

    func testReadsARejectedSubmission() throws {
        let parsed = try XCTUnwrap(notarizer.parse("""
        {"id":"abc-123","message":"Processing complete","status":"Invalid"}
        """))

        XCTAssertFalse(parsed.accepted)
        XCTAssertEqual(parsed.status, "Invalid")
    }

    func testRejectsUnreadableOutput() {
        XCTAssertNil(notarizer.parse("notarytool: command not found"))
        XCTAssertNil(notarizer.parse(""))
    }
}

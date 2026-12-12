// Mirror cycle 453 iOS STAGED tests — XmlSupport XXE
// contract (Android PR #90 XmlSupportTest, translated).
// UNVERIFIED-ON-APPLE (no Xcode here).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class XmlSupportPolicyTests: XCTestCase {
    typealias P = XmlSupportPolicy

    private let xxeLlsd =
        "<!DOCTYPE llsd ["
            + "<!ENTITY xxe SYSTEM \"file:///etc/passwd\">]>"
            + "<llsd><string>&xxe;</string></llsd>"

    func testForbiddenDeclarationsRejected() {
        XCTAssertTrue(P.containsForbiddenDeclaration(
            Data(xxeLlsd.utf8)
        ))
        XCTAssertTrue(P.containsForbiddenDeclaration(
            Data("<!DOCTYPE root><root/>".utf8)
        ))
        XCTAssertTrue(P.containsForbiddenDeclaration(
            Data("<!doctype root><root/>".utf8)
        ))
        XCTAssertFalse(P.containsForbiddenDeclaration(
            Data("<llsd><string>ok</string></llsd>".utf8)
        ))
        XCTAssertNil(P.hardenedParser(data: Data(xxeLlsd.utf8)))
    }

    func testHardenedParserPinsExternalEntitiesOff() {
        let parser = P.hardenedParser(
            data: Data("<llsd><string>ok</string></llsd>".utf8)
        )
        XCTAssertNotNil(parser)
        XCTAssertFalse(parser!.shouldResolveExternalEntities)
    }

    func testEscapeXmlDefaultAndQuoteModes() {
        XCTAssertEqual(P.escapeXml(""), "")
        XCTAssertEqual(P.escapeXml("plain text 123"),
                       "plain text 123")
        XCTAssertEqual(
            P.escapeXml("a & b <tag> \"quoted\" 'single'"),
            "a &amp; b &lt;tag&gt; \"quoted\" 'single'"
        )
        XCTAssertEqual(
            P.escapeXml("a & b <tag> \"quoted\" 'single'",
                        escapeQuotes: true),
            "a &amp; b &lt;tag&gt; &quot;quoted&quot; "
                + "&apos;single&apos;"
        )
    }

    func testSurfaceDispositions() {
        XCTAssertEqual(P.surfaces, [
            .colladaCredited, .poserLlsdStagedFix,
            .xmlRpcCoreOwned, .gridInfoCoreOwned,
        ])
        XCTAssertTrue(P.gridInfoFallsBackToNil)
        XCTAssertTrue(P.xmlRpcInvalidXmlMessage
            .contains("not valid XML"))
        XCTAssertTrue(P.colladaInvalidXmlPrefix
            .hasPrefix("Invalid Collada (.dae) XML:"))
    }
}

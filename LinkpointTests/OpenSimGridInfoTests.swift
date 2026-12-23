import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class OpenSimGridInfoTests: XCTestCase {
    // MARK: - URL Construction

    func testGridInfoURLFromStandardOpenSimLoginURIs() throws {
        XCTAssertEqual(
            try OpenSimGridInfoClient.gridInfoURL(fromLoginURL: "https://grid.example.org:8002/").absoluteString,
            "https://grid.example.org:8002/get_grid_info"
        )
        XCTAssertEqual(
            try OpenSimGridInfoClient.gridInfoURL(fromLoginURL: "https://grid.example.org:8002").absoluteString,
            "https://grid.example.org:8002/get_grid_info"
        )
        XCTAssertEqual(
            try OpenSimGridInfoClient.gridInfoURL(fromLoginURL: "http://127.0.0.1:9000/login").absoluteString,
            "http://127.0.0.1:9000/get_grid_info"
        )
        XCTAssertEqual(
            try OpenSimGridInfoClient.gridInfoURL(fromLoginURL: "https://grid.example.org:8002/get_grid_info").absoluteString,
            "https://grid.example.org:8002/get_grid_info"
        )
    }

    func testGridInfoURLRejectsRemoteHTTPWithoutConsentAndAllowsWithConsent() throws {
        XCTAssertThrowsError(
            try OpenSimGridInfoClient.gridInfoURL(
                fromLoginURL: "http://legacy.opensim.example:8002/",
                allowInsecureHTTP: false
            )
        ) { error in
            XCTAssertEqual(
                error as? OpenSimGridInfoError,
                .insecureHTTPNotAllowed(host: "legacy.opensim.example")
            )
        }

        let allowed = try OpenSimGridInfoClient.gridInfoURL(
            fromLoginURL: "http://legacy.opensim.example:8002/",
            allowInsecureHTTP: true
        )
        XCTAssertEqual(allowed.absoluteString, "http://legacy.opensim.example:8002/get_grid_info")
    }

    func testMakeRequestBypassesHTTPCache() throws {
        let url = try OpenSimGridInfoClient.gridInfoURL(fromLoginURL: "https://grid.example.org:8002/")
        let request = OpenSimGridInfoClient.makeRequest(for: url)
        XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalAndRemoteCacheData)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store")
        XCTAssertFalse(CachingHttp.isCacheableGet(url: url))
    }

    // MARK: - XML Parsing & XXE / HTML Hardening

    func testParsesAllStandardGridInfoFields() {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <gridinfo>
            <gridname>Example OpenSim Grid</gridname>
            <gridnick>examplegrid</gridnick>
            <login>https://login.example.org:8002/</login>
            <welcome>https://example.org/welcome</welcome>
            <economy>https://example.org/currency</economy>
            <help>https://example.org/help</help>
            <register>https://example.org/register</register>
            <password>https://example.org/forgot-password</password>
        </gridinfo>
        """
        let parsed = OpenSimGridInfoParser.parse(Data(xml.utf8))
        XCTAssertEqual(
            parsed,
            OpenSimGridInfo(
                gridName: "Example OpenSim Grid",
                gridNick: "examplegrid",
                loginUrl: "https://login.example.org:8002/",
                welcomeUrl: "https://example.org/welcome",
                economyUrl: "https://example.org/currency",
                helpUrl: "https://example.org/help",
                registerUrl: "https://example.org/register",
                passwordUrl: "https://example.org/forgot-password"
            )
        )
    }

    func testParsesLocalRegionGridInfoXMLFormat() {
        let xml = LocalRegion.gridInfoXML(host: "127.0.0.1", httpPort: LocalRegion.defaultHTTPPort)
        let parsed = OpenSimGridInfoParser.parse(Data(xml.utf8))
        XCTAssertEqual(parsed?.gridName, LocalRegion.regionName)
        XCTAssertEqual(parsed?.gridNick, LocalRegion.gridNick)
        XCTAssertEqual(parsed?.loginUrl, LocalRegion.loginURL(host: "127.0.0.1", httpPort: LocalRegion.defaultHTTPPort))
        XCTAssertNil(parsed?.welcomeUrl)
        XCTAssertNil(parsed?.economyUrl)
        XCTAssertNil(parsed?.helpUrl)
        XCTAssertNil(parsed?.registerUrl)
        XCTAssertNil(parsed?.passwordUrl)
    }

    func testParserReadsDirectChildrenOnly() {
        let xml = """
        <?xml version="1.0"?>
        <gridinfo>
            <gridname>Direct Grid</gridname>
            <nested><register>https://evil.example/register</register></nested>
        </gridinfo>
        """
        let parsed = OpenSimGridInfoParser.parse(Data(xml.utf8))
        XCTAssertEqual(parsed?.gridName, "Direct Grid")
        XCTAssertNil(parsed?.registerUrl)
    }

    func testParserRejectsXXEAndNonXMLHTML() {
        let xxeDoctype = """
        <?xml version="1.0"?>
        <!DOCTYPE gridinfo [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>
        <gridinfo><gridname>&xxe;</gridname></gridinfo>
        """
        XCTAssertNil(OpenSimGridInfoParser.parse(Data(xxeDoctype.utf8)))

        let html = "<html><head><title>404 Not Found</title></head><body>Not found</body></html>"
        XCTAssertNil(OpenSimGridInfoParser.parse(Data(html.utf8)))

        let plainText = "Not an XML document"
        XCTAssertNil(OpenSimGridInfoParser.parse(Data(plainText.utf8)))
    }

    // MARK: - Login Redirect Validation

    func testValidateAcceptsSameRegistrableDomainHTTPSOverride() throws {
        let info = OpenSimGridInfo(
            gridName: "Example Grid",
            loginUrl: "https://login.example.org:8002/"
        )
        let result = try OpenSimGridInfoClient.validate(
            info,
            initialLoginURL: "https://grid.example.org:8002/"
        )
        XCTAssertEqual(result.resolvedGridName, "Example Grid")
        XCTAssertEqual(result.resolvedLoginUrl, "https://login.example.org:8002/")
    }

    func testValidateRejectsCrossDomainLoginRedirect() {
        let info = OpenSimGridInfo(
            gridName: "Phish Grid",
            loginUrl: "https://attacker.invalid:8002/"
        )
        XCTAssertThrowsError(
            try OpenSimGridInfoClient.validate(
                info,
                initialLoginURL: "https://grid.example.org:8002/"
            )
        ) { error in
            if case .unsafeLoginRedirect = error as? OpenSimGridInfoError {
                // expected
            } else {
                XCTFail("Expected unsafeLoginRedirect, got \(error)")
            }
        }
    }

    func testValidateRejectsHTTPSToHTTPDowngradeAndDisallowedLocalTarget() {
        let downgrade = OpenSimGridInfo(
            gridName: "Downgrade Grid",
            loginUrl: "http://grid.example.org:8002/"
        )
        XCTAssertThrowsError(
            try OpenSimGridInfoClient.validate(
                downgrade,
                initialLoginURL: "https://grid.example.org:8002/"
            )
        )

        let loopback = OpenSimGridInfo(
            gridName: "Loopback Redirect",
            loginUrl: "https://127.0.0.1:9000/"
        )
        XCTAssertThrowsError(
            try OpenSimGridInfoClient.validate(
                loopback,
                initialLoginURL: "https://grid.example.org:8002/"
            )
        )
    }

    // MARK: - Account Links Resolution

    func testOpenSimAccountLinksResolvesValidatedHTTPSAndGatedHTTP() {
        let httpsRecord = CustomGridRecord(
            key: "custom:grid-1",
            label: "HTTPS Grid",
            loginUrl: "https://grid.example.org:8002/",
            allowInsecureHTTP: false,
            registerUrl: "https://grid.example.org/register",
            passwordUrl: "https://grid.example.org/password"
        )
        let httpsLinks = OpenSimAccountLinks.resolve(for: httpsRecord)
        XCTAssertEqual(httpsLinks.registerURL?.absoluteString, "https://grid.example.org/register")
        XCTAssertEqual(httpsLinks.passwordURL?.absoluteString, "https://grid.example.org/password")

        let httpBlockedRecord = CustomGridRecord(
            key: "custom:grid-2",
            label: "HTTP Blocked",
            loginUrl: "https://grid.example.org:8002/",
            allowInsecureHTTP: false,
            registerUrl: "http://grid.example.org/register",
            passwordUrl: "http://grid.example.org/password"
        )
        let blockedLinks = OpenSimAccountLinks.resolve(for: httpBlockedRecord)
        XCTAssertNil(blockedLinks.registerURL)
        XCTAssertNil(blockedLinks.passwordURL)

        let httpAllowedRecord = CustomGridRecord(
            key: "custom:grid-3",
            label: "HTTP Allowed",
            loginUrl: "http://grid.example.org:8002/",
            allowInsecureHTTP: true,
            registerUrl: "http://grid.example.org/register",
            passwordUrl: "http://grid.example.org/password"
        )
        let allowedLinks = OpenSimAccountLinks.resolve(for: httpAllowedRecord)
        XCTAssertEqual(allowedLinks.registerURL?.absoluteString, "http://grid.example.org/register")
        XCTAssertEqual(allowedLinks.passwordURL?.absoluteString, "http://grid.example.org/password")

        let unsafeRecord = CustomGridRecord(
            key: "custom:grid-4",
            label: "Unsafe Links",
            loginUrl: "https://grid.example.org:8002/",
            allowInsecureHTTP: true,
            registerUrl: "javascript:alert(1)",
            passwordUrl: "https://user:pass@grid.example.org/password"
        )
        let unsafeLinks = OpenSimAccountLinks.resolve(for: unsafeRecord)
        XCTAssertNil(unsafeLinks.registerURL)
        XCTAssertNil(unsafeLinks.passwordURL)
    }

    // MARK: - HTTP Fetch with Mock URLProtocol

    private final class MockGridInfoURLProtocol: URLProtocol {
        static var handler: ((URLRequest) -> (statusCode: Int, headers: [String: String], body: Data))?

        override static func canInit(with request: URLRequest) -> Bool { true }
        override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            guard let handler = Self.handler, let url = request.url else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            let result = handler(request)
            let response = HTTPURLResponse(
                url: url,
                statusCode: result.statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: result.headers
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: result.body)
            client?.urlProtocolDidFinishLoading(self)
        }

        override func stopLoading() {}
    }

    private func makeMockSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockGridInfoURLProtocol.self]
        return URLSession(configuration: config)
    }

    func testFetchEndToEndAndRejectsOversizedAndHTTPError() async throws {
        defer { MockGridInfoURLProtocol.handler = nil }
        let session = makeMockSession()
        defer { session.finishTasksAndInvalidate() }

        MockGridInfoURLProtocol.handler = { _ in
            let body = Data(LocalRegion.gridInfoXML(host: "127.0.0.1", httpPort: 9000).utf8)
            return (200, ["Content-Type": "application/xml"], body)
        }
        let result = try await OpenSimGridInfoClient.fetch(
            loginURL: "http://127.0.0.1:9000/login",
            allowInsecureHTTP: false,
            session: session
        )
        XCTAssertEqual(result.resolvedGridName, LocalRegion.regionName)
        XCTAssertEqual(result.resolvedLoginUrl, "http://127.0.0.1:9000/login")

        // Oversized response (> 1 MiB) must fail safely.
        MockGridInfoURLProtocol.handler = { _ in
            let oversized = Data(repeating: 0x41, count: HttpResponseCapPolicy.maxGridInfoResponseBytes + 1)
            return (200, ["Content-Type": "application/xml"], oversized)
        }
        do {
            _ = try await OpenSimGridInfoClient.fetch(
                loginURL: "https://grid.example.org:8002/",
                session: session
            )
            XCTFail("Expected responseTooLarge error")
        } catch let error as OpenSimGridInfoError {
            XCTAssertEqual(
                error,
                .responseTooLarge(maxBytes: HttpResponseCapPolicy.maxGridInfoResponseBytes)
            )
        }

        // HTTP 404 must fail with httpError.
        MockGridInfoURLProtocol.handler = { _ in
            (404, ["Content-Type": "text/html"], Data("<html>Not Found</html>".utf8))
        }
        do {
            _ = try await OpenSimGridInfoClient.fetch(
                loginURL: "https://grid.example.org:8002/",
                session: session
            )
            XCTFail("Expected httpError")
        } catch let error as OpenSimGridInfoError {
            XCTAssertEqual(error, .httpError(statusCode: 404))
        }
    }
}

final class GridSplashLabelsTests: XCTestCase {
    func testEnglishStatusKindsByteIdentical() {
        let labels = GridSplashLabels.english
        XCTAssertEqual(labels.checking, "Checking\u{2026}")
        XCTAssertEqual(labels.unavailable, "Unavailable")
        XCTAssertEqual(
            labels.statusDescription(
                kind: .customLocal, serverDescription: ""
            ),
            "Custom / local development grid"
        )
        XCTAssertEqual(
            labels.statusDescription(
                kind: .opensimReachable,
                serverDescription: ""
            ),
            "OpenSim Grid Info reachable"
        )
        XCTAssertEqual(
            labels.statusDescription(
                kind: .statusReceived, serverDescription: ""
            ),
            "Status received"
        )
    }

    func testServerDescriptionPassesThroughVerbatim() {
        let labels = GridSplashLabels.english
        XCTAssertEqual(
            labels.statusDescription(
                kind: .server,
                serverDescription: "Grid is up"
            ),
            "Grid is up"
        )
        XCTAssertNil(labels.statusDescription(
            kind: .server, serverDescription: "  "
        ))
        XCTAssertNil(labels.statusDescription(
            kind: nil, serverDescription: "Grid is up"
        ))
    }

    func testEnglishErrorKindsByteIdentical() {
        let labels = GridSplashLabels.english
        XCTAssertEqual(
            labels.errorText(
                kind: .infoHttp(statusCode: 503),
                rawError: "ignored"
            ),
            "Grid info returned HTTP 503"
        )
        XCTAssertEqual(
            labels.errorText(
                kind: .statusHttp(statusCode: 404),
                rawError: nil
            ),
            "Grid status returned HTTP 404"
        )
        XCTAssertEqual(
            labels.errorText(
                kind: .infoUnreachable, rawError: nil
            ),
            "Unable to reach grid info"
        )
        XCTAssertEqual(
            labels.errorText(
                kind: .statusUnreachable, rawError: nil
            ),
            "Unable to reach grid status"
        )
        XCTAssertEqual(
            labels.errorText(kind: nil, rawError: "boom"),
            "boom"
        )
        XCTAssertNil(labels.errorText(
            kind: nil, rawError: nil
        ))
    }

    func testResolveDegradesPerField() {
        let labels = GridSplashLabels.resolve { key in
            switch key {
            case L10n.Shell.GridSplash.checking:
                return "Pruefung"
            case L10n.Shell.GridSplash.errorInfoHttp:
                return "Info HTTP %1$lld!"
            case L10n.Shell.GridSplash.errorStatusHttp:
                return "no placeholder"
            default:
                return key.rawValue
            }
        }
        XCTAssertEqual(labels.checking, "Pruefung")
        XCTAssertEqual(
            labels.errorText(
                kind: .infoHttp(statusCode: 500),
                rawError: nil
            ),
            "Info HTTP 500!"
        )
        XCTAssertEqual(
            labels.errorText(
                kind: .statusHttp(statusCode: 500),
                rawError: nil
            ),
            "Grid status returned HTTP 500"
        )
        XCTAssertEqual(labels.unavailable, "Unavailable")
    }
}

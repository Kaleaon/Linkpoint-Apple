// XCTest goldens for EndpointSecurityPolicy.swift (mirror
// cycle 469, Android PR #296 merge 1cf86c09).
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM.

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

private struct AgentProfileMockStub: Sendable {
    let statusCode: Int
    let headers: [String: String]
    let body: Data
}

private final class AgentProfileMockURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var stubs: [URL: AgentProfileMockStub] = [:]
    private static var seenRequests: [URLRequest] = []

    static func register(url: URL, stub: AgentProfileMockStub) {
        lock.lock()
        stubs[url] = stub
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        stubs.removeAll()
        seenRequests.removeAll()
        lock.unlock()
    }

    static func recordedRequests() -> [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return seenRequests
    }

    private static func stub(for url: URL) -> AgentProfileMockStub? {
        lock.lock()
        defer { lock.unlock() }
        return stubs[url]
    }

    override static func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url else { return false }
        return stub(for: url) != nil
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url, let stub = Self.stub(for: url) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        Self.lock.lock()
        Self.seenRequests.append(request)
        Self.lock.unlock()
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: stub.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: stub.headers
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if !stub.body.isEmpty {
                self.client?.urlProtocol(self, didLoad: stub.body)
            }
            self.client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}

private struct PolicyGatewayMockStub {
    let statusCode: Int
    let headers: [String: String]
    let chunks: [Data]
    let redirectLocation: URL?

    init(
        statusCode: Int,
        headers: [String: String] = [:],
        chunks: [Data] = [],
        redirectLocation: URL? = nil
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.chunks = chunks
        self.redirectLocation = redirectLocation
    }
}

private final class PolicyGatewayMockURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var stubs: [String: PolicyGatewayMockStub] = [:]
    private static var recordedURLs: [String] = []

    static func register(url: URL, stub: PolicyGatewayMockStub) {
        lock.lock()
        stubs[url.absoluteString] = stub
        lock.unlock()
    }

    static func unregister(url: URL) {
        lock.lock()
        stubs.removeValue(forKey: url.absoluteString)
        lock.unlock()
    }

    static func clearRecordedURLs() {
        lock.lock()
        recordedURLs.removeAll()
        lock.unlock()
    }

    static func snapshotRecordedURLs() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return recordedURLs
    }

    private static func stub(for url: URL) -> PolicyGatewayMockStub? {
        lock.lock()
        defer { lock.unlock() }
        return stubs[url.absoluteString]
    }

    override static func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url else { return false }
        return stub(for: url) != nil
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.lock.lock()
        Self.recordedURLs.append(url.absoluteString)
        let stub = Self.stubs[url.absoluteString]
        Self.lock.unlock()

        guard let stub else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: stub.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: stub.headers
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        if let redirectLocation = stub.redirectLocation {
            var redirectRequest = URLRequest(url: redirectLocation)
            redirectRequest.httpMethod = "GET"
            client?.urlProtocol(
                self,
                wasRedirectedTo: redirectRequest,
                redirectResponse: response
            )
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for chunk in stub.chunks {
            client?.urlProtocol(self, didLoad: chunk)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class EndpointSecurityPolicyTests: XCTestCase {
    typealias P = EndpointSecurityPolicy

    func testLoopbackLiteralsExactOnly() {
        XCTAssertTrue(P.isLoopbackHost("localhost"))
        XCTAssertTrue(P.isLoopbackHost("127.0.0.1"))
        XCTAssertTrue(P.isLoopbackHost("[::1]"))
        XCTAssertTrue(P.isLoopbackHost("0:0:0:0:0:0:0:1"))
        XCTAssertFalse(P.isLoopbackHost("127.0.0.1.attacker.example"))
        XCTAssertFalse(P.isLoopbackHost("localhost.attacker.example"))
        XCTAssertFalse(P.isLoopbackHost(nil))
    }

    func testDisallowedIpv4Ranges() {
        for host in ["0.1.2.3", "10.0.0.5", "100.64.0.1", "100.127.255.1",
                     "127.0.0.2", "169.254.1.1", "172.16.0.1", "172.31.0.1",
                     "192.168.1.1", "224.0.0.1", "240.0.0.1", "255.255.255.255"] {
            XCTAssertTrue(P.isDisallowedIpv4(P.parseIpv4(host)!), host)
        }
        for host in ["8.8.8.8", "100.63.0.1", "100.128.0.1", "172.32.0.1",
                     "192.169.0.1", "1.1.1.1"] {
            XCTAssertFalse(P.isDisallowedIpv4(P.parseIpv4(host)!), host)
        }
    }

    func testDisallowedIpv6Ranges() {
        for host in ["::", "::1", "::ffff:127.0.0.1", "::ffff:8.8.8.8",
                     "fc00::1", "fd12::1", "fe80::1", "febf::1",
                     "fec0::1", "ff02::1"] {
            XCTAssertTrue(P.isDisallowedIpv6(P.parseIpv6(host)!), host)
        }
        XCTAssertFalse(P.isDisallowedIpv6(P.parseIpv6("2606:4700:4700::1111")!))
        XCTAssertNil(P.parseIpv6("12345::1"))
        XCTAssertNil(P.parseIpv6("1::2::3"))
    }

    func testPublicOnlyBlocksLiteralPrivateAllowLocalPermits() throws {
        XCTAssertThrowsError(try P.publicOnly.validateUrl("https://192.168.1.1/cap"))
        XCTAssertThrowsError(try P.publicOnly.validateUrl("http://127.0.0.1:9000/"))
        XCTAssertThrowsError(try P.publicOnly.validateUrl("https://[::ffff:10.0.0.1]/"))
        XCTAssertNoThrow(try P.allowLocal.validateUrl("http://127.0.0.1:9000/"))
        XCTAssertNoThrow(try P.publicOnly.validateUrl("https://login.agni.lindenlab.com/"))
    }

    func testParseRejectsUserinfoSchemeAndBadPort() {
        XCTAssertThrowsError(try P.parseHttpUrl("https://user:pass@example.com/"))
        XCTAssertThrowsError(try P.parseHttpUrl("ftp://example.com/"))
        XCTAssertThrowsError(try P.parseHttpUrl("https://example.com:99999/"))
        XCTAssertThrowsError(try P.parseHttpUrl(""))
    }

    func testRequireHttpsOrLoopback() throws {
        XCTAssertNoThrow(try P.requireHttpsOrLoopback("https://login.osgrid.org/"))
        XCTAssertNoThrow(try P.requireHttpsOrLoopback("http://127.0.0.1:9000/"))
        XCTAssertThrowsError(try P.requireHttpsOrLoopback("http://login.osgrid.org/"))
        XCTAssertThrowsError(try P.requireHttpsOrLoopback(
            "http://localhost:9000/", allowLoopback: false
        ))
    }

    func testExplicitLocalAndGridPolicy() {
        XCTAssertTrue(P.isExplicitLocalUrl("http://192.168.1.10:9000/"))
        XCTAssertTrue(P.isExplicitLocalUrl("http://localhost:9000/"))
        XCTAssertFalse(P.isExplicitLocalUrl("https://login.osgrid.org/"))
        XCTAssertEqual(P.policyForGrid(key: "local", localKey: "local",
                                       isCustom: false, loginUrl: "https://x.example/"),
                       .allowLocal)
        XCTAssertEqual(P.policyForGrid(key: "custom", localKey: "local",
                                       isCustom: true, loginUrl: "http://10.0.0.9:9000/"),
                       .allowLocal)
        XCTAssertEqual(P.policyForGrid(key: "agni", localKey: "local",
                                       isCustom: false, loginUrl: "http://127.0.0.1:9000/"),
                       .publicOnly)
    }

    func testRedirectHopRules() throws {
        let current = URL(string: "https://login.example.com/cgi-bin/login.cgi")!
        XCTAssertNoThrow(try P.publicOnly.validateRedirectHop(
            method: "GET", current: current, location: "/next"
        ))
        XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
            method: "GET", current: current, location: "http://login.example.com/next"
        ))
        XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
            method: "POST", current: current, location: "https://other.example.com/next"
        ))
        XCTAssertNoThrow(try P.publicOnly.validateRedirectHop(
            method: "POST", current: current, location: "https://login.example.com/next"
        ))
        XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
            method: "GET", current: current, location: "https://169.254.169.254/latest"
        ))
        XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
            method: "GET", current: current, location: ""
        ))
    }

    func testRedirectDecisionRewriteStripAndBound() throws {
        let current = URL(string: "https://a.example.com/start")!
        let decision = try P.publicOnly.redirectDecision(
            status: 302, method: "POST", current: current,
            location: "https://a.example.com/done", redirectsSoFar: 0
        )
        // s1826: same-host cap POST on 302 preserves
        // method and body (Android 13c99ecc).
        XCTAssertEqual(decision.nextMethod, "POST")
        XCTAssertFalse(decision.dropBody)
        XCTAssertFalse(decision.stripSensitiveHeaders)
        let cross = try P.publicOnly.redirectDecision(
            status: 307, method: "GET", current: current,
            location: "https://b.example.com/done", redirectsSoFar: 4
        )
        XCTAssertEqual(cross.nextMethod, "GET")
        XCTAssertTrue(cross.stripSensitiveHeaders)
        XCTAssertThrowsError(try P.publicOnly.redirectDecision(
            status: 307, method: "GET", current: current,
            location: "https://b.example.com/done", redirectsSoFar: 5
        ))
        XCTAssertEqual(P.maxRedirects, 5)
        XCTAssertEqual(P.redirectStatuses, [301, 302, 303, 307, 308])
    }

    func testLoginRedirectSameSite() throws {
        XCTAssertNoThrow(try P.validateLoginRedirectTarget(
            initialUrl: "https://login.example.com/",
            candidateUrl: "https://auth.example.com/next"
        ))
        XCTAssertNoThrow(try P.validateLoginRedirectTarget(
            initialUrl: "https://login.example.co.uk/",
            candidateUrl: "https://auth.example.co.uk/next"
        ))
        XCTAssertThrowsError(try P.validateLoginRedirectTarget(
            initialUrl: "https://login.example.com/",
            candidateUrl: "https://login.evil.com/next"
        ))
        XCTAssertThrowsError(try P.validateLoginRedirectTarget(
            initialUrl: "https://login.example.co.uk/",
            candidateUrl: "https://login.other.co.uk/next"
        ))
        XCTAssertThrowsError(try P.validateLoginRedirectTarget(
            initialUrl: "https://login.example.com/",
            candidateUrl: "http://login.example.com/next"
        ))
        XCTAssertNoThrow(try P.validateLoginRedirectTarget(
            initialUrl: "http://127.0.0.1:9000/",
            candidateUrl: "http://127.0.0.1:9000/next"
        ))
    }

    func testSplashHttpsOnlyAndCapsFilter() {
        XCTAssertEqual(P.selectHttpsSplashUrl(
            ["http://www.osgrid.org/welcome", "https://www.osgrid.org/welcome"]
        ),
        "https://www.osgrid.org/welcome")
        XCTAssertEqual(P.selectHttpsSplashUrl([nil, "http://x.example/"]), "")
        XCTAssertTrue(P.shouldBlockSplashNavigation("http://x.example/"))
        XCTAssertFalse(P.shouldBlockSplashNavigation("https://x.example/"))
        let caps = P.publicOnly.filterCapabilityUrls([
            "EventQueueGet": "https://sim.example.com/cap",
            "Bad": "https://192.168.1.1/cap",
            "Worse": "file:///etc/passwd",
        ])
        XCTAssertEqual(caps, ["EventQueueGet": "https://sim.example.com/cap"])
    }

    func testAtsContractPinned() {
        XCTAssertFalse(P.atsAllowsArbitraryLoads)
        XCTAssertTrue(P.atsAllowsArbitraryLoadsForMedia)
        XCTAssertTrue(P.atsAllowsLocalNetworking)
    }

    // MARK: - Redirect Delegate & Ephemeral Session Factory

    private func makeHttpResponse(
        url: String,
        statusCode: Int,
        location: String
    ) -> HTTPURLResponse {
        HTTPURLResponse(
            url: URL(string: url)!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Location": location]
        )!
    }

    func testRedirectDelegateBlocksLoopbackDowngradeAndCrossOriginPost() {
        let delegate = EndpointPolicyRedirectDelegate(policy: .publicOnly)

        // 302 from public HTTPS URL to loopback HTTP target is blocked.
        let initialGet = URLRequest(url: URL(string: "https://sim.example.com/cap/asset")!)
        let loopbackTarget = URLRequest(url: URL(string: "http://127.0.0.1:8080/internal-probe")!)
        let loopbackResp = makeHttpResponse(
            url: "https://sim.example.com/cap/asset",
            statusCode: 302,
            location: "http://127.0.0.1:8080/internal-probe"
        )
        XCTAssertNil(delegate.resolveRedirect(
            taskIdentifier: 1,
            response: loopbackResp,
            originalRequest: initialGet,
            newRequest: loopbackTarget
        ))

        // HTTPS-to-HTTP downgrade to same public host is blocked.
        let downgradeTarget = URLRequest(url: URL(string: "http://sim.example.com/cap/asset")!)
        let downgradeResp = makeHttpResponse(
            url: "https://sim.example.com/cap/asset",
            statusCode: 302,
            location: "http://sim.example.com/cap/asset"
        )
        XCTAssertNil(delegate.resolveRedirect(
            taskIdentifier: 2,
            response: downgradeResp,
            originalRequest: initialGet,
            newRequest: downgradeTarget
        ))

        // Cross-origin POST redirect is blocked.
        var initialPost = URLRequest(url: URL(string: "https://sim.example.com/cap/inventory")!)
        initialPost.httpMethod = "POST"
        initialPost.httpBody = Data("{}".utf8)
        let crossOriginTarget = URLRequest(url: URL(string: "https://other.example.com/cap/inventory")!)
        let crossOriginResp = makeHttpResponse(
            url: "https://sim.example.com/cap/inventory",
            statusCode: 307,
            location: "https://other.example.com/cap/inventory"
        )
        XCTAssertNil(delegate.resolveRedirect(
            taskIdentifier: 3,
            response: crossOriginResp,
            originalRequest: initialPost,
            newRequest: crossOriginTarget
        ))
    }

    func testRedirectDelegateStripsHeadersDropsBodyAndEnforcesMaxHops() {
        let delegate = EndpointPolicyRedirectDelegate(policy: .publicOnly)

        // Cross-host GET redirect strips Authorization and Cookie headers.
        let initialGet = URLRequest(url: URL(string: "https://a.example.com/start")!)
        var crossHostNext = URLRequest(url: URL(string: "https://b.example.com/next")!)
        crossHostNext.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
        crossHostNext.setValue("sid=123", forHTTPHeaderField: "Cookie")
        crossHostNext.setValue("application/json", forHTTPHeaderField: "Accept")
        let crossHostResp = makeHttpResponse(
            url: "https://a.example.com/start",
            statusCode: 302,
            location: "https://b.example.com/next"
        )
        let sanitizedCross = delegate.resolveRedirect(
            taskIdentifier: 10,
            response: crossHostResp,
            originalRequest: initialGet,
            newRequest: crossHostNext
        )
        XCTAssertEqual(sanitizedCross?.url?.absoluteString, "https://b.example.com/next")
        XCTAssertNil(sanitizedCross?.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(sanitizedCross?.value(forHTTPHeaderField: "Cookie"))
        XCTAssertEqual(sanitizedCross?.value(forHTTPHeaderField: "Accept"), "application/json")

        // 302 on same-host POST preserves method, body,
        // and body headers (s1826, Android 13c99ecc).
        var initialPost = URLRequest(url: URL(string: "https://a.example.com/submit")!)
        initialPost.httpMethod = "POST"
        initialPost.httpBody = Data("payload".utf8)
        var postNext = URLRequest(url: URL(string: "https://a.example.com/done")!)
        postNext.httpMethod = "POST"
        postNext.httpBody = Data("payload".utf8)
        postNext.setValue("application/json", forHTTPHeaderField: "Content-Type")
        postNext.setValue("7", forHTTPHeaderField: "Content-Length")
        let postResp = makeHttpResponse(
            url: "https://a.example.com/submit",
            statusCode: 302,
            location: "https://a.example.com/done"
        )
        let sanitizedPost = delegate.resolveRedirect(
            taskIdentifier: 11,
            response: postResp,
            originalRequest: initialPost,
            newRequest: postNext
        )
        XCTAssertEqual(sanitizedPost?.httpMethod, "POST")
        XCTAssertEqual(sanitizedPost?.httpBody, Data("payload".utf8))
        XCTAssertEqual(sanitizedPost?.value(forHTTPHeaderField: "Content-Type"),
                       "application/json")
        XCTAssertEqual(sanitizedPost?.value(forHTTPHeaderField: "Content-Length"),
                       "7")

        // Redirect chain exceeding 5 hops is halted on the 6th hop.
        let hopResp = makeHttpResponse(
            url: "https://a.example.com/hop",
            statusCode: 302,
            location: "https://a.example.com/hop-next"
        )
        let hopReq = URLRequest(url: URL(string: "https://a.example.com/hop-next")!)
        for hop in 0 ..< P.maxRedirects {
            let allowed = delegate.resolveRedirect(
                taskIdentifier: 99,
                response: hopResp,
                originalRequest: initialGet,
                newRequest: hopReq
            )
            XCTAssertNotNil(allowed, "Expected hop \(hop + 1) to succeed")
        }
        let sixth = delegate.resolveRedirect(
            taskIdentifier: 99,
            response: hopResp,
            originalRequest: initialGet,
            newRequest: hopReq
        )
        XCTAssertNil(sixth, "Expected hop 6 to be blocked by maxRedirects")

        // Under .allowLocal, HTTP local-to-local redirect is permitted.
        let localDelegate = EndpointPolicyRedirectDelegate(policy: .allowLocal)
        let localInitial = URLRequest(url: URL(string: "http://127.0.0.1:9000/start")!)
        let localNext = URLRequest(url: URL(string: "http://127.0.0.1:9000/next")!)
        let localResp = makeHttpResponse(
            url: "http://127.0.0.1:9000/start",
            statusCode: 302,
            location: "http://127.0.0.1:9000/next"
        )
        XCTAssertNotNil(localDelegate.resolveRedirect(
            taskIdentifier: 20,
            response: localResp,
            originalRequest: localInitial,
            newRequest: localNext
        ))
    }

    func testSessionFactoryHolderAndNotecardSessionAttachRedirectDelegate() {
        let holder = EndpointPolicySessionHolder(policy: .publicOnly)
        XCTAssertNil(holder.currentConfiguration.urlCache)
        XCTAssertNil(holder.currentConfiguration.httpCookieStorage)
        XCTAssertEqual(holder.currentConfiguration.requestCachePolicy, .reloadIgnoringLocalCacheData)
        XCTAssertFalse(holder.currentConfiguration.httpShouldSetCookies)
        let initialDelegate = holder.currentSession.delegate as? EndpointPolicyRedirectDelegate
        XCTAssertEqual(initialDelegate?.policy, .publicOnly)

        let initialSession = holder.currentSession
        holder.updatePolicy(.allowLocal)
        XCTAssertTrue(holder.currentSession !== initialSession)
        let updatedDelegate = holder.currentSession.delegate as? EndpointPolicyRedirectDelegate
        XCTAssertEqual(updatedDelegate?.policy, .allowLocal)

        holder.resetAndInvalidate(policy: .publicOnly)
        let resetDelegate = holder.currentSession.delegate as? EndpointPolicyRedirectDelegate
        XCTAssertEqual(resetDelegate?.policy, .publicOnly)

        let notecardSession = NotecardFetchSession.makeSession(policy: .publicOnly)
        defer { notecardSession.invalidateAndCancel() }
        let notecardDelegate = notecardSession.delegate as? EndpointPolicyRedirectDelegate
        XCTAssertEqual(notecardDelegate?.policy, .publicOnly)
    }

    @MainActor
    func testSessionLifecycleStoreFiltersCapabilitiesByActivePolicy() {
        let suiteName = "linkpoint.test.endpoint-policy.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SessionLifecycleStore(defaults: defaults)
        var forwarded: [String: String] = [:]
        store.onCapabilitiesChanged = { caps in forwarded = caps }

        store.updateEndpointSecurityPolicy(allowsLocal: false)
        store.applyCapabilities([
            "ViewerAsset": "https://sim.example.com/cap/viewer-asset",
            "InventoryAPIv3": "http://127.0.0.1:8080/internal-probe",
            "NewFileAgentInventory": "http://192.168.1.1/upload",
            "BadLinkLocal": "http://169.254.169.254/latest",
            "BadScheme": "file:///etc/passwd",
        ])
        XCTAssertEqual(store.sessionCapabilities, [
            "ViewerAsset": "https://sim.example.com/cap/viewer-asset",
        ])
        XCTAssertEqual(forwarded, store.sessionCapabilities)

        // Under .allowLocal, explicit local OpenSimulator capabilities are preserved.
        store.updateEndpointSecurityPolicy(allowsLocal: true)
        store.applyCapabilities([
            "ViewerAsset": "http://127.0.0.1:9000/cap/viewer-asset",
            "InventoryAPIv3": "http://192.168.1.50:9000/cap/ais3",
            "BadScheme": "ftp://127.0.0.1:9000/cap",
        ])
        XCTAssertEqual(store.sessionCapabilities, [
            "ViewerAsset": "http://127.0.0.1:9000/cap/viewer-asset",
            "InventoryAPIv3": "http://192.168.1.50:9000/cap/ais3",
        ])

        store.resetForLogout()
        XCTAssertEqual(store.endpointSecurityPolicy, .publicOnly)
        XCTAssertTrue(store.sessionCapabilities.isEmpty)
    }

    @MainActor
    func testMapTileLoaderAndTeleportStoreEnforceEndpointSecurityPolicy() async {
        final class RecordedURLs: @unchecked Sendable {
            private let lock = NSLock()
            private var urls: [URL] = []
            func append(_ url: URL) {
                lock.lock()
                urls.append(url)
                lock.unlock()
            }

            var snapshot: [URL] {
                lock.lock()
                defer { lock.unlock() }
                return urls
            }
        }
        let fetchedURLs = RecordedURLs()
        let loader = MapTileLoader(maxEntries: 8, endpointSecurityPolicy: .publicOnly) { url in
            fetchedURLs.append(url)
            return Data([0x89, 0x50, 0x4E, 0x47])
        }
        XCTAssertNil(loader.sessionConfiguration.urlCache)
        XCTAssertNil(loader.sessionConfiguration.httpCookieStorage)
        XCTAssertEqual((loader.sessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)

        XCTAssertNil(loader.requestTile(x: 1000, y: 1000, mapServerURL: "http://127.0.0.1:8080/internal-probe"))
        XCTAssertNil(loader.requestTile(x: 1000, y: 1000, mapServerURL: "http://192.168.1.1/tile"))
        XCTAssertTrue(fetchedURLs.snapshot.isEmpty)

        loader.updateEndpointSecurityPolicy(.allowLocal)
        XCTAssertEqual((loader.sessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .allowLocal)
        let localTask = loader.requestTile(x: 1000, y: 1000, mapServerURL: "http://127.0.0.1:9000/map")
        await localTask?.value
        XCTAssertEqual(fetchedURLs.snapshot.count, 1)
        XCTAssertEqual(fetchedURLs.snapshot.first?.absoluteString, "http://127.0.0.1:9000/map/map-1-1000-1000-objects.jpg")

        let teleportStore = TeleportStore()
        XCTAssertNil(teleportStore.mapTileSessionConfiguration.urlCache)
        XCTAssertEqual((teleportStore.mapTileSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)

        teleportStore.configureMapServerURL("http://127.0.0.1:8080/internal-probe", gridKey: "osgrid")
        XCTAssertNil(teleportStore.mapServerURL)
        XCTAssertNil(teleportStore.worldMapTileStore.tileURL(x: 1000, y: 1000))

        teleportStore.configureMapServerURL("http://127.0.0.1:9000/map/", gridKey: "local", policy: .allowLocal)
        XCTAssertEqual(teleportStore.mapServerURL, "http://127.0.0.1:9000/map")
        XCTAssertEqual(
            teleportStore.worldMapTileStore.tileURL(x: 1000, y: 1000)?.absoluteString,
            "http://127.0.0.1:9000/map/map-1-1000-1000-objects.jpg"
        )

        teleportStore.resetForLogout()
        XCTAssertEqual(teleportStore.endpointSecurityPolicy, .publicOnly)
        XCTAssertEqual((teleportStore.mapTileSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)
    }

    @MainActor
    func testCommerceInventoryStoreEnforcesEndpointSecurityPolicy() async {
        let store = CommerceInventoryStore()
        store.bindSession(
            gridKey: "osgrid",
            name: "Tester Resident",
            agentId: UUID(),
            endpointSecurityPolicy: .publicOnly
        )

        XCTAssertNil(store.notecardSessionConfiguration.urlCache)
        XCTAssertNil(store.notecardSessionConfiguration.httpCookieStorage)
        XCTAssertEqual((store.notecardSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)
        XCTAssertNil(store.capabilitySessionConfiguration.urlCache)
        XCTAssertEqual((store.capabilitySessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)

        var networkCalls = 0
        store.onPerformInventoryLinkRequest = { _ in
            networkCalls += 1
            let resp = HTTPURLResponse(
                url: URL(string: "http://127.0.0.1:9000/cap/ais3")!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: nil
            )!
            return (Data("{}".utf8), resp)
        }

        // Under .publicOnly, disallowed capability URLs are dropped and createInventoryLink issues no network traffic.
        let blockedCaps = [
            "http://127.0.0.1:8080/cap/ais3",
            "http://192.168.1.1/cap/ais3",
            "http://169.254.169.254/latest",
            "file:///etc/passwd",
        ]
        for cap in blockedCaps {
            store.applyCapabilities(["InventoryAPIv3": cap])
            _ = await store.createInventoryLink(
                folderId: UUID(),
                targetId: UUID(),
                assetType: 0,
                invType: 0,
                name: "Test",
                description: ""
            )
        }
        XCTAssertEqual(networkCalls, 0)

        // Under .publicOnly, ViewerAsset loopback cap is rejected before invoking onFetchNotecardText.
        var notecardHandlerCalls = 0
        store.onFetchNotecardText = { _, _, _, completion in
            notecardHandlerCalls += 1
            completion("ok", nil)
        }
        store.applyCapabilities(["ViewerAsset": "http://127.0.0.1:8080/cap/viewer-asset"])
        var notecardError: Error?
        store.fetchNotecardText(assetId: UUID()) { _, error in
            notecardError = error
        }
        XCTAssertNotNil(notecardError)
        XCTAssertEqual(notecardHandlerCalls, 0)

        // Under .publicOnly, confirmSnapshotUpload rejects loopback uploader URL without issuing network traffic.
        do {
            _ = try await store.confirmSnapshotUpload(
                uploaderURL: URL(string: "http://127.0.0.1:8080/internal-probe")!,
                j2kBytes: Data([0xFF, 0x4F, 0xFF, 0x51]),
                width: 64,
                height: 64
            )
            XCTFail("Expected .invalidCapabilityURL for loopback uploaderURL under .publicOnly")
        } catch let error as SnapshotUploadError {
            XCTAssertEqual(error, .invalidCapabilityURL)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // Under .allowLocal, explicit local OpenSimulator InventoryAPIv3 capability is permitted.
        store.bindSession(
            gridKey: "local",
            name: "Local Dev",
            agentId: UUID(),
            endpointSecurityPolicy: .allowLocal
        )
        XCTAssertEqual((store.notecardSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .allowLocal)
        XCTAssertEqual((store.capabilitySessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .allowLocal)
        store.applyCapabilities(["InventoryAPIv3": "http://127.0.0.1:9000/cap/ais3"])
        _ = await store.createInventoryLink(
            folderId: UUID(),
            targetId: UUID(),
            assetType: 0,
            invType: 0,
            name: "LocalLink",
            description: ""
        )
        XCTAssertEqual(networkCalls, 1)

        // Logout resets policy and invalidates sessions back to .publicOnly.
        store.resetForLogout()
        XCTAssertEqual(store.endpointSecurityPolicy, .publicOnly)
        XCTAssertEqual((store.notecardSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)
        XCTAssertEqual((store.capabilitySessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)
    }

    func testTrailingDotAndSubdomainLocalhostBlocked() {
        for host in ["localhost.", "localhost...", "sub.localhost", "sub.localhost.", "127.0.0.1."] {
            XCTAssertTrue(P.isLoopbackHost(host), host)
        }
        XCTAssertFalse(P.isLoopbackHost("notlocalhost"))
        XCTAssertFalse(P.isLoopbackHost("localhost.attacker.example."))

        for url in [
            "https://localhost./",
            "https://sub.localhost/",
            "https://sub.localhost./",
            "https://127.0.0.1./",
            "https://./",
        ] {
            XCTAssertThrowsError(try P.publicOnly.validateUrl(url), url)
        }

        XCTAssertTrue(P.isExplicitLocalUrl("http://localhost.:9000/"))
        XCTAssertTrue(P.isExplicitLocalUrl("http://sub.localhost:9000/"))
        XCTAssertTrue(P.isExplicitLocalUrl("http://127.0.0.1.:9000/"))
        XCTAssertNoThrow(try P.allowLocal.validateUrl("http://localhost.:9000/"))
        XCTAssertNoThrow(try P.allowLocal.validateUrl("http://sub.localhost:9000/"))
    }

    func testAlternateIpv4LiteralsParsedAndBlocked() {
        XCTAssertEqual(P.parseIpv4("127.0.0.1."), [127, 0, 0, 1])
        XCTAssertEqual(P.parseIpv4("127.1"), [127, 0, 0, 1])
        XCTAssertEqual(P.parseIpv4("2130706433"), [127, 0, 0, 1])
        XCTAssertEqual(P.parseIpv4("0x7f000001"), [127, 0, 0, 1])
        XCTAssertEqual(P.parseIpv4("0177.0.0.1"), [127, 0, 0, 1])
        XCTAssertEqual(P.parseIpv4("0x7f.0.0.1"), [127, 0, 0, 1])
        XCTAssertNil(P.parseIpv4("08.0.0.1"))
        XCTAssertNil(P.parseIpv4("127.0.0.256"))

        let blockedHosts = [
            "127.0.0.1.",
            "127.1",
            "2130706433",
            "0x7f000001",
            "0177.0.0.1",
            "08.0.0.1",
            "127.0.0.256",
        ]
        let current = URL(string: "https://login.example.com/start")!
        for host in blockedHosts {
            XCTAssertThrowsError(try P.publicOnly.validateUrl("https://\(host)/"), host)
            XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
                method: "GET", current: current, location: "https://\(host)/next"
            ), host)
        }

        XCTAssertTrue(P.isExplicitLocalUrl("http://127.1:9000/"))
        XCTAssertTrue(P.isExplicitLocalUrl("http://0177.0.0.1:9000/"))
        XCTAssertNoThrow(try P.publicOnly.validateUrl("https://8.8.8.8/"))
        XCTAssertNoThrow(try P.publicOnly.validateUrl("https://login.agni.lindenlab.com/"))
        XCTAssertNoThrow(try P.allowLocal.validateUrl("http://127.1:9000/"))
    }

    func testCrossOriginPutPatchDeleteRedirectsBlocked() throws {
        let current = try XCTUnwrap(URL(string: "https://sim.example.com/cap/agent-profile/agent-1"))

        for method in ["PUT", "PATCH", "DELETE"] {
            XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
                method: method,
                current: current,
                location: "https://evil.example.com/steal"
            ), "Expected cross-origin \(method) redirect to be blocked")
            XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
                method: method,
                current: current,
                location: "http://127.0.0.1:8080/internal"
            ), "Expected loopback \(method) redirect to be blocked")
        }

        // Same-origin HTTPS PUT redirect remains permitted.
        XCTAssertNoThrow(try P.publicOnly.validateRedirectHop(
            method: "PUT",
            current: current,
            location: "https://sim.example.com/cap/agent-profile-v2/agent-1"
        ))

        // EndpointPolicyRedirectDelegate blocks HTTP 307 and 308 PUT redirects to loopback or cross-origin hosts.
        let delegate = EndpointPolicyRedirectDelegate(policy: .publicOnly)
        var initialPut = URLRequest(url: current)
        initialPut.httpMethod = "PUT"
        initialPut.httpBody = Data("<llsd><map/></llsd>".utf8)

        let blockedTargets = [
            "http://127.0.0.1:8080/internal-probe",
            "https://127.0.0.1:8443/internal-probe",
            "https://other.example.com/steal-profile",
        ]
        var taskId = 200
        for statusCode in [307, 308] {
            for target in blockedTargets {
                taskId += 1
                var proposed = URLRequest(url: try XCTUnwrap(URL(string: target)))
                proposed.httpMethod = "PUT"
                let response = makeHttpResponse(
                    url: current.absoluteString,
                    statusCode: statusCode,
                    location: target
                )
                XCTAssertNil(
                    delegate.resolveRedirect(
                        taskIdentifier: taskId,
                        response: response,
                        originalRequest: initialPut,
                        newRequest: proposed
                    ),
                    "Expected HTTP \(statusCode) PUT redirect to \(target) to be blocked"
                )
            }

            // Same-origin HTTPS 307/308 PUT redirect is allowed and preserves PUT.
            taskId += 1
            let sameOriginTarget = "https://sim.example.com/cap/agent-profile-v2/agent-1"
            var sameOriginProposed = URLRequest(url: try XCTUnwrap(URL(string: sameOriginTarget)))
            sameOriginProposed.httpMethod = "PUT"
            let sameOriginResp = makeHttpResponse(
                url: current.absoluteString,
                statusCode: statusCode,
                location: sameOriginTarget
            )
            let resolved = delegate.resolveRedirect(
                taskIdentifier: taskId,
                response: sameOriginResp,
                originalRequest: initialPut,
                newRequest: sameOriginProposed
            )
            XCTAssertEqual(resolved?.url?.absoluteString, sameOriginTarget)
            XCTAssertEqual(resolved?.httpMethod, "PUT")
        }
    }

    func testAgentProfileEndpointUrlValidationAndErrorFormatting() throws {
        let agentId = try XCTUnwrap(UUID(uuidString: "11111111-2222-3333-4444-555555555555"))

        // Under .publicOnly, valid HTTPS capability URL succeeds.
        let validHttps = try AgentProfileUpdateCodec.resolveCapabilityEndpointUrl(
            capBase: "https://sim.example.com/cap/agent-profile/",
            agentId: agentId,
            policy: .publicOnly
        )
        XCTAssertEqual(
            validHttps.absoluteString,
            "https://sim.example.com/cap/agent-profile/11111111-2222-3333-4444-555555555555"
        )

        // Under .publicOnly, cleartext http:// and private/loopback hosts are rejected.
        let rejectedUnderPublic = [
            "http://sim.example.com/cap/agent-profile",
            "http://127.0.0.1:9000/cap/agent-profile",
            "https://192.168.1.10/cap/agent-profile",
            "https://user:pass@sim.example.com/cap/agent-profile",
        ]
        for capBase in rejectedUnderPublic {
            XCTAssertThrowsError(
                try AgentProfileUpdateCodec.resolveCapabilityEndpointUrl(
                    capBase: capBase,
                    agentId: agentId,
                    policy: .publicOnly
                ),
                "Expected \(capBase) to be rejected under .publicOnly"
            ) { error in
                XCTAssertTrue(error is EndpointBlockedError)
                let message = AgentProfileUpdateCodec.formatErrorMessage(error)
                XCTAssertTrue(message.hasPrefix("Could not save profile:"))
            }
        }

        // Under .allowLocal, local OpenSimulator http:// capability URLs are permitted.
        let localHttp = try AgentProfileUpdateCodec.resolveCapabilityEndpointUrl(
            capBase: "http://127.0.0.1:9000/cap/agent-profile/",
            agentId: agentId,
            policy: .allowLocal
        )
        XCTAssertEqual(
            localHttp.absoluteString,
            "http://127.0.0.1:9000/cap/agent-profile/11111111-2222-3333-4444-555555555555"
        )

        // HttpResponseCapError formats a clear user-facing error message.
        let streamingCapMsg = AgentProfileUpdateCodec.formatErrorMessage(
            HttpResponseCapError.bodyExceeds(limit: HttpResponseCapPolicy.maxCapabilityResponseBytes)
        )
        XCTAssertTrue(streamingCapMsg.contains("1048576"))
        XCTAssertTrue(streamingCapMsg.hasPrefix("Could not save profile:"))

        let declaredCapMsg = AgentProfileUpdateCodec.formatErrorMessage(
            HttpResponseCapError.declaredLengthExceeds(
                declared: 2_097_152,
                limit: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        )
        XCTAssertTrue(declaredCapMsg.contains("2097152"))
        XCTAssertTrue(declaredCapMsg.contains("1048576"))
    }

    func testAgentProfilePerformUpdateEnforcesPolicyRedirectsAndResponseCap() async throws {
        defer { AgentProfileMockURLProtocol.reset() }

        let agentId = try XCTUnwrap(UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"))
        let draft = ResidentProfileEditDraft(about: "Updated bio")
        let holder = EndpointPolicySessionHolder(
            policy: .publicOnly,
            timeoutIntervalForRequest: 30,
            protocolClasses: [AgentProfileMockURLProtocol.self]
        )
        defer { holder.resetAndInvalidate() }

        // 1. Non-HTTPS URL under .publicOnly is rejected before any network request.
        let insecureBase = "http://sim.example.com/cap/agent-profile"
        let insecureUrl = try XCTUnwrap(URL(string: "\(insecureBase)/\(agentId.uuidString.lowercased())"))
        AgentProfileMockURLProtocol.register(
            url: insecureUrl,
            stub: AgentProfileMockStub(statusCode: 200, headers: [:], body: Data())
        )
        do {
            try await AgentProfileUpdateCodec.performUpdate(
                capBase: insecureBase,
                agentId: agentId,
                draft: draft,
                policy: .publicOnly,
                sessionHolder: holder
            )
            XCTFail("Expected non-HTTPS AgentProfile URL to be rejected under .publicOnly")
        } catch let blocked as EndpointBlockedError {
            XCTAssertTrue(blocked.message.contains("HTTPS"))
        }
        XCTAssertTrue(AgentProfileMockURLProtocol.recordedRequests().isEmpty)

        // 2. Valid HTTPS PUT succeeds and carries LLSD XML headers.
        let validBase = "https://sim.example.com/cap/agent-profile"
        let validUrl = try XCTUnwrap(URL(string: "\(validBase)/\(agentId.uuidString.lowercased())"))
        AgentProfileMockURLProtocol.register(
            url: validUrl,
            stub: AgentProfileMockStub(statusCode: 200, headers: ["Content-Length": "0"], body: Data())
        )
        try await AgentProfileUpdateCodec.performUpdate(
            capBase: validBase,
            agentId: agentId,
            draft: draft,
            policy: .publicOnly,
            sessionHolder: holder
        )
        let lastValidReq = try XCTUnwrap(AgentProfileMockURLProtocol.recordedRequests().last)
        XCTAssertEqual(lastValidReq.httpMethod, "PUT")
        XCTAssertEqual(lastValidReq.value(forHTTPHeaderField: "Content-Type"), "application/llsd+xml")

        // 3. Response exceeding 1 MiB (HttpResponseCapPolicy.maxCapabilityResponseBytes) is rejected.
        let oversizedBase = "https://sim.example.com/cap/agent-profile-oversized"
        let oversizedUrl = try XCTUnwrap(URL(string: "\(oversizedBase)/\(agentId.uuidString.lowercased())"))
        let overCapBytes = HttpResponseCapPolicy.maxCapabilityResponseBytes + 1
        AgentProfileMockURLProtocol.register(
            url: oversizedUrl,
            stub: AgentProfileMockStub(
                statusCode: 200,
                headers: ["Content-Length": "\(overCapBytes)"],
                body: Data(count: 1)
            )
        )
        do {
            try await AgentProfileUpdateCodec.performUpdate(
                capBase: oversizedBase,
                agentId: agentId,
                draft: draft,
                policy: .publicOnly,
                sessionHolder: holder
            )
            XCTFail("Expected response over 1 MiB to be rejected")
        } catch let capError as HttpResponseCapError {
            XCTAssertEqual(
                capError,
                .declaredLengthExceeds(
                    declared: Int64(overCapBytes),
                    limit: HttpResponseCapPolicy.maxCapabilityResponseBytes
                )
            )
            XCTAssertTrue(AgentProfileUpdateCodec.formatErrorMessage(capError).contains("1048576"))
        }

        // 4. Unfollowed 307/308 redirect responses fail cleanly without succeeding.
        for statusCode in [307, 308] {
            let redirectBase = "https://sim.example.com/cap/agent-profile-redirect-\(statusCode)"
            let redirectUrl = try XCTUnwrap(URL(string: "\(redirectBase)/\(agentId.uuidString.lowercased())"))
            AgentProfileMockURLProtocol.register(
                url: redirectUrl,
                stub: AgentProfileMockStub(
                    statusCode: statusCode,
                    headers: ["Location": "http://127.0.0.1:8080/internal-probe"],
                    body: Data()
                )
            )
            do {
                try await AgentProfileUpdateCodec.performUpdate(
                    capBase: redirectBase,
                    agentId: agentId,
                    draft: draft,
                    policy: .publicOnly,
                    sessionHolder: holder
                )
                XCTFail("Expected HTTP \(statusCode) redirect response to fail")
            } catch let transportError as AgentProfileUpdateCodec.UpdateTransportError {
                XCTAssertEqual(transportError, .httpStatus(statusCode))
            }
        }

        // 5. Under .allowLocal, local OpenSimulator http:// capability PUT succeeds, and reset restores .publicOnly.
        holder.updatePolicy(.allowLocal)
        let localBase = "http://127.0.0.1:9000/cap/agent-profile"
        let localUrl = try XCTUnwrap(URL(string: "\(localBase)/\(agentId.uuidString.lowercased())"))
        AgentProfileMockURLProtocol.register(
            url: localUrl,
            stub: AgentProfileMockStub(statusCode: 200, headers: ["Content-Length": "0"], body: Data())
        )
        try await AgentProfileUpdateCodec.performUpdate(
            capBase: localBase,
            agentId: agentId,
            draft: draft,
            policy: .allowLocal,
            sessionHolder: holder
        )

        holder.resetAndInvalidate()
        XCTAssertEqual(holder.currentPolicy, .publicOnly)
        XCTAssertEqual((holder.currentSession.delegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)
    }

    func testScriptSourceFetchBlocksLocalAndPrivateRedirects() async throws {
        let capUrl = "https://sim.example.com/cap/viewer-asset"
        let redirectCases: [(status: Int, target: String)] = [
            (301, "http://127.0.0.1:8080/internal-secret"),
            (302, "http://192.168.1.10/router-admin"),
            (307, "http://10.0.0.5/private-service"),
            (308, "http://169.254.169.254/latest/meta-data/"),
        ]

        let config = NotecardFetchSession.makeConfiguration()
        config.protocolClasses = [ScriptSourceRedirectMockURLProtocol.self]
        let guardedSession = EndpointPolicySessionFactory.makeSession(
            configuration: config,
            policy: .publicOnly
        )
        defer { guardedSession.invalidateAndCancel() }

        for testCase in redirectCases {
            ScriptSourceRedirectMockURLProtocol.reset()
            defer { ScriptSourceRedirectMockURLProtocol.reset() }

            let assetId = UUID()
            let requestUrl = URL(
                string: "\(capUrl)?lsltext_id=\(assetId.uuidString.lowercased())"
            )!
            let targetUrl = URL(string: testCase.target)!

            ScriptSourceRedirectMockURLProtocol.register(
                url: requestUrl,
                stub: .redirect(statusCode: testCase.status, location: testCase.target)
            )
            ScriptSourceRedirectMockURLProtocol.register(
                url: targetUrl,
                stub: .ok(body: "SECRET_INTERNAL_BODY")
            )

            do {
                _ = try await NotecardFetchSession.fetchScriptSource(
                    assetId: assetId,
                    viewerAssetCapUrl: capUrl,
                    policy: .publicOnly,
                    session: guardedSession
                )
                XCTFail(
                    "Expected redirect \(testCase.status) to \(testCase.target) to be blocked"
                )
            } catch let error as InventoryBridgeError {
                XCTAssertEqual(
                    error,
                    .notecardFetchFailed(testCase.status),
                    "Expected HTTP \(testCase.status) failure for blocked redirect to \(testCase.target)"
                )
            }

            let visited = ScriptSourceRedirectMockURLProtocol.recordedURLs()
            XCTAssertEqual(visited, [requestUrl])
            XCTAssertFalse(
                visited.contains(targetUrl),
                "Blocked redirect target \(testCase.target) must never be requested"
            )
        }
    }

    func testScriptSourceFetchReturnsDecodedUtf8OnValid200() async throws {
        ScriptSourceRedirectMockURLProtocol.reset()
        defer { ScriptSourceRedirectMockURLProtocol.reset() }

        let capUrl = "https://sim.example.com/cap/viewer-asset"
        let assetId = UUID()
        let requestUrl = URL(
            string: "\(capUrl)?lsltext_id=\(assetId.uuidString.lowercased())"
        )!
        let expectedScript = "default {\n    state_entry() {\n        llSay(0, \"Hello — 世界\");\n    }\n}\n"

        ScriptSourceRedirectMockURLProtocol.register(
            url: requestUrl,
            stub: .ok(body: expectedScript)
        )

        let config = NotecardFetchSession.makeConfiguration()
        config.protocolClasses = [ScriptSourceRedirectMockURLProtocol.self]
        let guardedSession = EndpointPolicySessionFactory.makeSession(
            configuration: config,
            policy: .publicOnly
        )
        defer { guardedSession.invalidateAndCancel() }

        let decoded = try await NotecardFetchSession.fetchScriptSource(
            assetId: assetId,
            viewerAssetCapUrl: capUrl,
            policy: .publicOnly,
            session: guardedSession
        )
        XCTAssertEqual(decoded, expectedScript)
        XCTAssertEqual(ScriptSourceRedirectMockURLProtocol.recordedURLs(), [requestUrl])
    }

    @MainActor
    func testCommerceStorePassesGuardedSessionToScriptFetch() async throws {
        let store = CommerceInventoryStore()
        store.bindSession(
            gridKey: "agni",
            name: "Tester Resident",
            agentId: UUID(),
            endpointSecurityPolicy: .publicOnly
        )

        var capturedPolicy: EndpointSecurityPolicy?
        var capturedUrlCache: URLCache?
        store.onFetchScriptSource = { _, session in
            capturedPolicy = (session.delegate as? EndpointPolicyRedirectDelegate)?.policy
            capturedUrlCache = session.configuration.urlCache
            return "default {}"
        }

        let target = LSLEditorTarget.inventoryScript(
            item: InventoryItemInfo(
                id: UUID(),
                parentId: UUID(),
                name: "Guard Script",
                assetType: 10,
                description: "",
                assetId: UUID()
            )
        )

        let source = try await store.fetchScriptSource(target: target)
        XCTAssertEqual(source, "default {}")
        XCTAssertEqual(capturedPolicy, .publicOnly)
        XCTAssertNil(capturedUrlCache)

        store.updateEndpointSecurityPolicy(.allowLocal)
        _ = try await store.fetchScriptSource(target: target)
        XCTAssertEqual(capturedPolicy, .allowLocal)

        store.resetForLogout()
        XCTAssertEqual(
            (store.notecardSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy,
            .publicOnly
        )
    }

    func testLiveAgentProfileGatewayEnforcesRedirectsPolicyUpdatesAndByteCap() async throws {
        let avatarId = UUID()
        let avatarQuery = avatarId.uuidString.lowercased()
        let validXml = """
        <llsd><map>
            <key>id</key><uuid>\(avatarQuery)</uuid>
            <key>sl_about_text</key><string>Policy Protected Bio</string>
        </map></llsd>
        """
        let remoteCap = "https://sim.example.com/cap/agent-profile-\(UUID().uuidString)"
        let remoteRequestURL = try XCTUnwrap(
            AgentProfileLlsdCodec.buildProfileURL(capabilityUrl: remoteCap, avatarId: avatarId)
        )
        let loopbackTarget = try XCTUnwrap(URL(string: "http://127.0.0.1:8080/internal-profile"))
        let rfc1918Target = try XCTUnwrap(URL(string: "http://192.168.1.25/internal-profile"))
        let localCap = "http://127.0.0.1:9000/cap/agent-profile-\(UUID().uuidString)"
        let localRequestURL = try XCTUnwrap(
            AgentProfileLlsdCodec.buildProfileURL(capabilityUrl: localCap, avatarId: avatarId)
        )

        var activePolicy: EndpointSecurityPolicy = .publicOnly
        var activeCap: String? = remoteCap
        let holder = EndpointPolicySessionHolder(
            policy: .publicOnly,
            timeoutIntervalForRequest: 30,
            timeoutIntervalForResource: 60,
            protocolClasses: [PolicyGatewayMockURLProtocol.self]
        )
        let gateway = LiveAgentProfileGateway(
            capabilityUrlProvider: { activeCap },
            endpointPolicyProvider: { activePolicy },
            hasSessionProvider: { true },
            maxResponseBytes: 256,
            sessionHolder: holder
        )

        // Default configuration preserves timeouts, ephemeral settings, and redirect delegate.
        let defaultGateway = LiveAgentProfileGateway(
            capabilityUrlProvider: { remoteCap },
            endpointPolicyProvider: { .publicOnly },
            hasSessionProvider: { true }
        )
        XCTAssertEqual(defaultGateway.sessionConfiguration?.timeoutIntervalForRequest, 30)
        XCTAssertEqual(defaultGateway.sessionConfiguration?.timeoutIntervalForResource, 60)
        XCTAssertNil(defaultGateway.sessionConfiguration?.urlCache)
        XCTAssertNil(defaultGateway.sessionConfiguration?.httpCookieStorage)
        XCTAssertEqual(
            defaultGateway.sessionConfiguration?.requestCachePolicy,
            .reloadIgnoringLocalCacheData
        )
        XCTAssertEqual(
            (defaultGateway.sessionDelegate as? EndpointPolicyRedirectDelegate)?.policy,
            .publicOnly
        )

        // Redirects to loopback and RFC 1918 targets are rejected under .publicOnly.
        let initialDelegate = try XCTUnwrap(
            gateway.sessionDelegate as? EndpointPolicyRedirectDelegate
        )
        XCTAssertEqual(initialDelegate.policy, .publicOnly)
        for target in [loopbackTarget, rfc1918Target] {
            let redirectResp = try XCTUnwrap(HTTPURLResponse(
                url: remoteRequestURL,
                statusCode: 302,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": target.absoluteString]
            ))
            XCTAssertNil(initialDelegate.resolveRedirect(
                taskIdentifier: 101,
                response: redirectResp,
                originalRequest: URLRequest(url: remoteRequestURL),
                newRequest: URLRequest(url: target)
            ))

            PolicyGatewayMockURLProtocol.clearRecordedURLs()
            PolicyGatewayMockURLProtocol.register(
                url: remoteRequestURL,
                stub: PolicyGatewayMockStub(
                    statusCode: 302,
                    headers: ["Location": target.absoluteString],
                    redirectLocation: target
                )
            )
            PolicyGatewayMockURLProtocol.register(
                url: target,
                stub: PolicyGatewayMockStub(
                    statusCode: 200,
                    chunks: [Data(validXml.utf8)]
                )
            )
            defer {
                PolicyGatewayMockURLProtocol.unregister(url: remoteRequestURL)
                PolicyGatewayMockURLProtocol.unregister(url: target)
            }

            let outcome = await gateway.fetchProfile(avatarId: avatarId, hasSession: true)
            if case .unavailable = outcome {
                // expected
            } else {
                XCTFail("Expected .unavailable when redirect targets \(target.absoluteString), got \(outcome)")
            }
            XCTAssertFalse(
                PolicyGatewayMockURLProtocol.snapshotRecordedURLs().contains(target.absoluteString),
                "Disallowed redirect target \(target.absoluteString) must never be contacted"
            )
        }

        // Oversized responses exceeding the configured byte cap fail cleanly.
        let oversizedBio = String(repeating: "A", count: 512)
        let oversizedXml = """
        <llsd><map>
            <key>id</key><uuid>\(avatarQuery)</uuid>
            <key>sl_about_text</key><string>\(oversizedBio)</string>
        </map></llsd>
        """
        let oversizedData = Data(oversizedXml.utf8)
        PolicyGatewayMockURLProtocol.register(
            url: remoteRequestURL,
            stub: PolicyGatewayMockStub(
                statusCode: 200,
                headers: ["Content-Length": "\(oversizedData.count)"],
                chunks: [oversizedData]
            )
        )
        defer { PolicyGatewayMockURLProtocol.unregister(url: remoteRequestURL) }
        let oversizedOutcome = await gateway.fetchProfile(avatarId: avatarId, hasSession: true)
        if case .unavailable = oversizedOutcome {
            // expected
        } else {
            XCTFail("Expected .unavailable for oversized profile response, got \(oversizedOutcome)")
        }

        // Switching to a local grid updates the holder policy and permits local requests.
        let sessionBeforeSwitch = holder.currentSession
        activePolicy = .allowLocal
        activeCap = localCap
        PolicyGatewayMockURLProtocol.register(
            url: localRequestURL,
            stub: PolicyGatewayMockStub(
                statusCode: 200,
                chunks: [Data(validXml.utf8)]
            )
        )
        defer { PolicyGatewayMockURLProtocol.unregister(url: localRequestURL) }

        let localOutcome = await gateway.fetchProfile(avatarId: avatarId, hasSession: true)
        XCTAssertTrue(holder.currentSession !== sessionBeforeSwitch)
        XCTAssertEqual(
            (gateway.sessionDelegate as? EndpointPolicyRedirectDelegate)?.policy,
            .allowLocal
        )
        if case .loaded(let payload) = localOutcome {
            XCTAssertEqual(payload.bio, "Policy Protected Bio")
        } else {
            XCTFail("Expected .loaded on local grid under .allowLocal, got \(localOutcome)")
        }
    }

    @MainActor
    func testLiveExtEnvironmentGatewayEnforcesRedirectsPolicyUpdatesAndByteCap() async throws {
        let ownerId = UUID()
        let parcel = ParcelAdminParcel(localId: 7, ownerId: ownerId)
        let authority = ParcelAdminAuthorityContext(parcel: parcel, selfId: ownerId, groups: [])
        let draft = EepDraftState.fromEnvironment(
            EepEnvironmentSnapshot(regionName: "Caldera", parcelLocalId: 7, parcelName: "Pier")
        )
        let remoteCap = "https://sim.example.com/cap/ext-env-\(UUID().uuidString)"
        let remoteRequestURL = try XCTUnwrap(
            ExtEnvironmentLlsdCodec.buildRequestURL(
                capabilityUrl: remoteCap,
                scope: .parcel,
                parcelLocalId: 7
            )
        )
        let loopbackTarget = try XCTUnwrap(URL(string: "http://127.0.0.1:8080/internal-env"))
        let rfc1918Target = try XCTUnwrap(URL(string: "http://10.0.0.8/internal-env"))
        let localCap = "http://127.0.0.1:9000/cap/ext-env-\(UUID().uuidString)"
        let localRequestURL = try XCTUnwrap(
            ExtEnvironmentLlsdCodec.buildRequestURL(
                capabilityUrl: localCap,
                scope: .parcel,
                parcelLocalId: 7
            )
        )
        let okResponse = Data("<llsd><map><key>success</key><boolean>true</boolean></map></llsd>".utf8)

        var activePolicy: EndpointSecurityPolicy = .publicOnly
        var activeCaps: [String: String] = ["ExtEnvironment": remoteCap]
        let holder = EndpointPolicySessionHolder(
            policy: .publicOnly,
            timeoutIntervalForRequest: 30,
            timeoutIntervalForResource: 60,
            protocolClasses: [PolicyGatewayMockURLProtocol.self]
        )
        let gateway = LiveExtEnvironmentGateway(
            capabilitiesProvider: { activeCaps },
            endpointPolicyProvider: { activePolicy },
            maxResponseBytes: 128,
            sessionHolder: holder
        )

        // Default configuration preserves timeouts, ephemeral settings, and redirect delegate.
        let defaultGateway = LiveExtEnvironmentGateway(
            capabilitiesProvider: { activeCaps },
            endpointPolicyProvider: { .publicOnly }
        )
        XCTAssertEqual(defaultGateway.sessionConfiguration?.timeoutIntervalForRequest, 30)
        XCTAssertEqual(defaultGateway.sessionConfiguration?.timeoutIntervalForResource, 60)
        XCTAssertNil(defaultGateway.sessionConfiguration?.urlCache)
        XCTAssertNil(defaultGateway.sessionConfiguration?.httpCookieStorage)
        XCTAssertEqual(
            defaultGateway.sessionConfiguration?.requestCachePolicy,
            .reloadIgnoringLocalCacheData
        )
        XCTAssertEqual(
            (defaultGateway.sessionDelegate as? EndpointPolicyRedirectDelegate)?.policy,
            .publicOnly
        )

        // Redirects to loopback and RFC 1918 targets are rejected under .publicOnly.
        let initialDelegate = try XCTUnwrap(
            gateway.sessionDelegate as? EndpointPolicyRedirectDelegate
        )
        for target in [loopbackTarget, rfc1918Target] {
            let redirectResp = try XCTUnwrap(HTTPURLResponse(
                url: remoteRequestURL,
                statusCode: 302,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": target.absoluteString]
            ))
            XCTAssertNil(initialDelegate.resolveRedirect(
                taskIdentifier: 202,
                response: redirectResp,
                originalRequest: URLRequest(url: remoteRequestURL),
                newRequest: URLRequest(url: target)
            ))

            PolicyGatewayMockURLProtocol.clearRecordedURLs()
            PolicyGatewayMockURLProtocol.register(
                url: remoteRequestURL,
                stub: PolicyGatewayMockStub(
                    statusCode: 302,
                    headers: ["Location": target.absoluteString],
                    redirectLocation: target
                )
            )
            PolicyGatewayMockURLProtocol.register(
                url: target,
                stub: PolicyGatewayMockStub(
                    statusCode: 200,
                    chunks: [okResponse]
                )
            )
            defer {
                PolicyGatewayMockURLProtocol.unregister(url: remoteRequestURL)
                PolicyGatewayMockURLProtocol.unregister(url: target)
            }

            let outcome = await gateway.applyEnvironment(
                draft: draft,
                scope: .parcel,
                parcelLocalId: 7,
                parcelName: "Pier",
                regionName: "Caldera",
                authority: authority,
                isEstateManager: false,
                hasSession: true
            )
            if case .failed = outcome {
                // expected
            } else {
                XCTFail("Expected .failed when redirect targets \(target.absoluteString), got \(outcome)")
            }
            XCTAssertFalse(
                PolicyGatewayMockURLProtocol.snapshotRecordedURLs().contains(target.absoluteString),
                "Disallowed redirect target \(target.absoluteString) must never be contacted"
            )
        }

        // Oversized responses exceeding the configured byte cap fail cleanly.
        let oversizedBody = Data(repeating: 0x20, count: 256)
        PolicyGatewayMockURLProtocol.register(
            url: remoteRequestURL,
            stub: PolicyGatewayMockStub(
                statusCode: 200,
                headers: ["Content-Length": "\(oversizedBody.count)"],
                chunks: [oversizedBody]
            )
        )
        defer { PolicyGatewayMockURLProtocol.unregister(url: remoteRequestURL) }
        let oversizedOutcome = await gateway.applyEnvironment(
            draft: draft,
            scope: .parcel,
            parcelLocalId: 7,
            parcelName: "Pier",
            regionName: "Caldera",
            authority: authority,
            isEstateManager: false,
            hasSession: true
        )
        if case .failed = oversizedOutcome {
            // expected
        } else {
            XCTFail("Expected .failed for oversized ExtEnvironment response, got \(oversizedOutcome)")
        }

        // Switching to a local grid updates the holder policy and permits local applies.
        let sessionBeforeSwitch = holder.currentSession
        activePolicy = .allowLocal
        activeCaps = ["ExtEnvironment": localCap]
        PolicyGatewayMockURLProtocol.register(
            url: localRequestURL,
            stub: PolicyGatewayMockStub(
                statusCode: 200,
                chunks: [okResponse]
            )
        )
        defer { PolicyGatewayMockURLProtocol.unregister(url: localRequestURL) }

        let localOutcome = await gateway.applyEnvironment(
            draft: draft,
            scope: .parcel,
            parcelLocalId: 7,
            parcelName: "Pier",
            regionName: "Caldera",
            authority: authority,
            isEstateManager: false,
            hasSession: true
        )
        XCTAssertTrue(holder.currentSession !== sessionBeforeSwitch)
        XCTAssertEqual(
            (gateway.sessionDelegate as? EndpointPolicyRedirectDelegate)?.policy,
            .allowLocal
        )
        if case .applied = localOutcome {
            // expected
        } else {
            XCTFail("Expected .applied on local grid under .allowLocal, got \(localOutcome)")
        }
    }

    func testStreamingCacheControllerMakeDirectSessionAttachesRedirectDelegate() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-streaming-policy-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let controller = StreamingCacheController(
            rootDir: tempDir,
            streamingLimitBytes: StreamingCacheController.minSimpleCacheBytes,
            downloadsLimitBytes: StreamingCacheController.minDownloadCacheBytes
        )
        let publicSession = controller.makeDirectSession()
        defer { publicSession.invalidateAndCancel() }

        XCTAssertEqual(
            publicSession.configuration.timeoutIntervalForRequest,
            StreamingCacheController.readTimeoutSeconds
        )
        XCTAssertEqual(
            publicSession.configuration.timeoutIntervalForResource,
            StreamingCacheController.resourceTimeoutSeconds
        )
        XCTAssertEqual(
            publicSession.configuration.requestCachePolicy,
            .reloadIgnoringLocalCacheData
        )
        XCTAssertNil(publicSession.configuration.urlCache)
        XCTAssertNil(publicSession.configuration.httpCookieStorage)
        XCTAssertFalse(publicSession.configuration.httpShouldSetCookies)

        let publicDelegate = try XCTUnwrap(
            publicSession.delegate as? EndpointPolicyRedirectDelegate
        )
        XCTAssertEqual(publicDelegate.policy, .publicOnly)

        let mediaOrigin = try XCTUnwrap(URL(string: "https://media.example.com/stream.mp3"))
        for blockedTarget in [
            "http://127.0.0.1:8080/admin",
            "http://192.168.1.1/status",
            "http://10.0.0.5/internal",
        ] {
            let targetURL = try XCTUnwrap(URL(string: blockedTarget))
            let redirectResp = try XCTUnwrap(HTTPURLResponse(
                url: mediaOrigin,
                statusCode: 302,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": blockedTarget]
            ))
            XCTAssertNil(publicDelegate.resolveRedirect(
                taskIdentifier: 303,
                response: redirectResp,
                originalRequest: URLRequest(url: mediaOrigin),
                newRequest: URLRequest(url: targetURL)
            ))
        }

        let localSession = controller.makeDirectSession(policy: .allowLocal)
        defer { localSession.invalidateAndCancel() }
        let localDelegate = try XCTUnwrap(
            localSession.delegate as? EndpointPolicyRedirectDelegate
        )
        XCTAssertEqual(localDelegate.policy, .allowLocal)
        let localOrigin = try XCTUnwrap(URL(string: "http://127.0.0.1:9000/stream.mp3"))
        let localNext = try XCTUnwrap(URL(string: "http://127.0.0.1:9000/chunk-1.mp3"))
        let localRedirectResp = try XCTUnwrap(HTTPURLResponse(
            url: localOrigin,
            statusCode: 302,
            httpVersion: "HTTP/1.1",
            headerFields: ["Location": localNext.absoluteString]
        ))
        XCTAssertNotNil(localDelegate.resolveRedirect(
            taskIdentifier: 304,
            response: localRedirectResp,
            originalRequest: URLRequest(url: localOrigin),
            newRequest: URLRequest(url: localNext)
        ))
    }

    @MainActor
    func testSoundAssetPipelineUsesEphemeralRedirectGuardedSessionAndBlocksLocalRedirects() {
        var activePolicy: EndpointSecurityPolicy = .publicOnly
        let pipeline = WorldSoundAssetPipeline(
            capabilityUrlProvider: { "https://asset-cdn.secondlife.com/cap/viewer-asset" },
            policyProvider: { activePolicy }
        )

        // Default sound session uses ephemeral configuration with no cache or cookie jar.
        XCTAssertNotNil(pipeline.soundSessionConfiguration)
        XCTAssertNil(pipeline.soundSessionConfiguration?.urlCache)
        XCTAssertNil(pipeline.soundSessionConfiguration?.httpCookieStorage)
        XCTAssertEqual(
            pipeline.soundSessionConfiguration?.requestCachePolicy,
            .reloadIgnoringLocalCacheData
        )
        XCTAssertEqual(pipeline.soundSessionConfiguration?.httpShouldSetCookies, false)
        XCTAssertEqual(pipeline.soundSessionConfiguration?.timeoutIntervalForRequest, 15)

        let delegate = pipeline.soundSessionDelegate as? EndpointPolicyRedirectDelegate
        XCTAssertEqual(delegate?.policy, .publicOnly)

        // 302 redirect from a valid HTTPS ViewerAsset sound URL to loopback or RFC 1918 is blocked under .publicOnly.
        let soundId = UUID()
        let initialUrl = ViewerAssetSoundURL.build(
            capabilityUrl: "https://asset-cdn.secondlife.com/cap/viewer-asset",
            soundId: soundId,
            policy: .publicOnly
        )!
        let initialRequest = URLRequest(url: initialUrl)
        let blockedTargets = [
            "http://127.0.0.1:8080/healthz",
            "http://10.0.0.1/internal-audio",
            "http://172.16.0.1/internal-audio",
            "http://192.168.1.1/internal-audio",
            "https://192.168.1.10/sound.ogg",
        ]
        for (index, target) in blockedTargets.enumerated() {
            let redirectResp = makeHttpResponse(
                url: initialUrl.absoluteString,
                statusCode: 302,
                location: target
            )
            let nextReq = URLRequest(url: URL(string: target)!)
            XCTAssertNil(
                delegate?.resolveRedirect(
                    taskIdentifier: 500 + index,
                    response: redirectResp,
                    originalRequest: initialRequest,
                    newRequest: nextReq
                ),
                "Expected redirect to \(target) to be blocked under .publicOnly"
            )
        }

        // Updating policy switches the redirect delegate to .allowLocal.
        activePolicy = .allowLocal
        pipeline.updateEndpointSecurityPolicy(.allowLocal)
        let localDelegate = pipeline.soundSessionDelegate as? EndpointPolicyRedirectDelegate
        XCTAssertEqual(localDelegate?.policy, .allowLocal)

        // cancelInFlight resets and invalidates the session back to .publicOnly.
        pipeline.cancelInFlight()
        let resetDelegate = pipeline.soundSessionDelegate as? EndpointPolicyRedirectDelegate
        XCTAssertEqual(resetDelegate?.policy, .publicOnly)
    }

    func testEphemeralCapabilityHTTPTransportEnforcesEndpointPolicyAndRedirects() async throws {
        let transport = EphemeralCapabilityHTTPTransport()
        XCTAssertEqual(transport.currentPolicy, .publicOnly)
        XCTAssertNil(transport.configuration.urlCache)
        XCTAssertNil(transport.configuration.httpCookieStorage)
        XCTAssertFalse(transport.configuration.httpShouldSetCookies)
        XCTAssertEqual(transport.configuration.requestCachePolicy, .reloadIgnoringLocalCacheData)

        let publicDelegate = try XCTUnwrap(transport.sessionDelegate as? EndpointPolicyRedirectDelegate)
        XCTAssertEqual(publicDelegate.policy, .publicOnly)

        // Direct requests to loopback, private, link-local, or non-HTTP(S) URLs fail closed before network dispatch.
        let blockedDirectURLs = [
            "http://127.0.0.1:8080/cap/AgentPreferences",
            "https://127.0.0.1:8443/cap/UpdateAgentInventory",
            "https://192.168.1.10/cap/NewFileAgentInventory",
            "http://169.254.169.254/latest/meta-data",
            "file:///etc/passwd",
        ]
        for rawURL in blockedDirectURLs {
            let request = URLRequest(url: URL(string: rawURL)!)
            do {
                _ = try await transport.send(request)
                XCTFail("Expected EndpointBlockedError for \(rawURL)")
            } catch is EndpointBlockedError {
                // Expected fail-closed behavior.
            } catch {
                XCTFail("Expected EndpointBlockedError for \(rawURL), got \(error)")
            }
        }

        // Attached redirect delegate blocks 30x SSRF and HTTPS-to-HTTP downgrades under .publicOnly.
        let initialReq = URLRequest(url: URL(string: "https://sim.secondlife.com/cap/upload")!)
        let blockedRedirects = [
            "http://127.0.0.1:8080/internal-probe",
            "https://127.0.0.1:8443/internal-probe",
            "https://10.0.0.5/internal-lan",
            "https://192.168.1.1/internal-lan",
            "http://169.254.169.254/latest/meta-data",
            "http://sim.secondlife.com/cap/downgraded",
        ]
        for (index, target) in blockedRedirects.enumerated() {
            let resp = makeHttpResponse(
                url: "https://sim.secondlife.com/cap/upload",
                statusCode: 302,
                location: target
            )
            let nextReq = URLRequest(url: URL(string: target)!)
            XCTAssertNil(
                publicDelegate.resolveRedirect(
                    taskIdentifier: 1000 + index,
                    response: resp,
                    originalRequest: initialReq,
                    newRequest: nextReq
                ),
                "Expected redirect to \(target) to be blocked under .publicOnly"
            )
        }

        // Compliant public HTTPS redirect remains allowed.
        let allowedResp = makeHttpResponse(
            url: "https://sim.secondlife.com/cap/upload",
            statusCode: 307,
            location: "https://sim2.secondlife.com/cap/upload"
        )
        let allowedNext = URLRequest(url: URL(string: "https://sim2.secondlife.com/cap/upload")!)
        XCTAssertEqual(
            publicDelegate.resolveRedirect(
                taskIdentifier: 1100,
                response: allowedResp,
                originalRequest: initialReq,
                newRequest: allowedNext
            )?.url?.absoluteString,
            "https://sim2.secondlife.com/cap/upload"
        )

        // Policy update replaces the URLSession and attaches an .allowLocal redirect delegate.
        let initialSession = transport.session
        transport.updatePolicy(.allowLocal)
        XCTAssertTrue(transport.session !== initialSession)
        XCTAssertEqual(transport.currentPolicy, .allowLocal)
        let localDelegate = try XCTUnwrap(transport.sessionDelegate as? EndpointPolicyRedirectDelegate)
        XCTAssertEqual(localDelegate.policy, .allowLocal)

        let localInit = URLRequest(url: URL(string: "http://127.0.0.1:9000/cap/start")!)
        let localNext = URLRequest(url: URL(string: "http://127.0.0.1:9000/cap/next")!)
        let localResp = makeHttpResponse(
            url: "http://127.0.0.1:9000/cap/start",
            statusCode: 307,
            location: "http://127.0.0.1:9000/cap/next"
        )
        XCTAssertEqual(
            localDelegate.resolveRedirect(
                taskIdentifier: 1200,
                response: localResp,
                originalRequest: localInit,
                newRequest: localNext
            )?.url?.absoluteString,
            "http://127.0.0.1:9000/cap/next"
        )

        // resetAndInvalidate replaces the session and restores .publicOnly.
        let localSession = transport.session
        transport.resetAndInvalidate(policy: .publicOnly)
        XCTAssertTrue(transport.session !== localSession)
        XCTAssertEqual(transport.currentPolicy, .publicOnly)
        XCTAssertEqual((transport.sessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)
    }

    @MainActor
    func testCapabilityClientsWireAndResetEndpointSecurityPolicyAcrossStores() {
        let inventoryStore = CommerceInventoryStore()
        XCTAssertEqual((inventoryStore.shapeSyncSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)
        XCTAssertEqual((inventoryStore.uploadSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)

        inventoryStore.updateEndpointSecurityPolicy(.allowLocal)
        XCTAssertEqual(inventoryStore.shapeSyncCoordinator.endpointSecurityPolicy, .allowLocal)
        XCTAssertEqual((inventoryStore.shapeSyncSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .allowLocal)
        XCTAssertEqual((inventoryStore.uploadSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .allowLocal)

        // Switching to a public grid resets both capability transports to .publicOnly.
        inventoryStore.bindSession(
            gridKey: "agni",
            name: "Public Resident",
            agentId: UUID(),
            endpointSecurityPolicy: .publicOnly
        )
        XCTAssertEqual(inventoryStore.shapeSyncCoordinator.endpointSecurityPolicy, .publicOnly)
        XCTAssertEqual((inventoryStore.shapeSyncSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)
        XCTAssertEqual((inventoryStore.uploadSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)

        // Switching to local OpenSim enables .allowLocal, and logout resets back to .publicOnly.
        inventoryStore.bindSession(
            gridKey: "local",
            name: "Local Dev",
            agentId: UUID(),
            endpointSecurityPolicy: .allowLocal
        )
        XCTAssertEqual((inventoryStore.shapeSyncSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .allowLocal)
        XCTAssertEqual((inventoryStore.uploadSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .allowLocal)

        inventoryStore.resetForLogout()
        XCTAssertEqual(inventoryStore.shapeSyncCoordinator.endpointSecurityPolicy, .publicOnly)
        XCTAssertEqual((inventoryStore.shapeSyncSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)
        XCTAssertEqual((inventoryStore.uploadSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)

        let renderingStore = RenderingSettingsStore()
        XCTAssertEqual(renderingStore.endpointSecurityPolicy, .publicOnly)
        XCTAssertEqual((renderingStore.hoverSyncSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)

        // Under .publicOnly, loopback AgentPreferences capability is filtered out.
        renderingStore.bindSession(gridKey: "agni", name: "Public Resident", endpointSecurityPolicy: .publicOnly)
        renderingStore.applyCapabilities([
            HoverHeightSyncPolicy.agentPreferencesCapName: "http://127.0.0.1:8080/cap/AgentPreferences",
        ])
        renderingStore.setQuickPrefsHoverHeight(0.25, syncImmediately: true)
        XCTAssertEqual(renderingStore.hoverSyncCoordinator.lastOutcome, .localOnly(.capUnavailable))

        // Under .allowLocal, HoverSyncCoordinator updates its delegate policy.
        renderingStore.updateEndpointSecurityPolicy(.allowLocal)
        XCTAssertEqual(renderingStore.endpointSecurityPolicy, .allowLocal)
        XCTAssertEqual(renderingStore.hoverSyncCoordinator.endpointSecurityPolicy, .allowLocal)
        XCTAssertEqual((renderingStore.hoverSyncSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .allowLocal)

        // Logout resets RenderingSettingsStore and HoverSyncCoordinator back to .publicOnly.
        renderingStore.resetForLogout()
        XCTAssertEqual(renderingStore.endpointSecurityPolicy, .publicOnly)
        XCTAssertEqual(renderingStore.hoverSyncCoordinator.endpointSecurityPolicy, .publicOnly)
        XCTAssertEqual((renderingStore.hoverSyncSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)
    }
}

private enum ScriptSourceMockStub {
    case ok(body: String)
    case redirect(statusCode: Int, location: String)
}

private final class ScriptSourceRedirectMockURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var stubs: [URL: ScriptSourceMockStub] = [:]
    private static var requests: [URL] = []

    private let stateLock = NSLock()
    private var stopped = false

    static func reset() {
        lock.lock()
        stubs.removeAll()
        requests.removeAll()
        lock.unlock()
    }

    static func register(url: URL, stub: ScriptSourceMockStub) {
        lock.lock()
        stubs[url] = stub
        lock.unlock()
    }

    static func recordedURLs() -> [URL] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    private static func recordAndLookup(url: URL) -> ScriptSourceMockStub? {
        lock.lock()
        defer { lock.unlock() }
        requests.append(url)
        return stubs[url]
    }

    private static func hasStub(for url: URL) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stubs[url] != nil
    }

    override static func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url else { return false }
        return hasStub(for: url)
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    private var isStopped: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return stopped
    }

    override func startLoading() {
        guard let url = request.url, let stub = Self.recordAndLookup(url: url) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }

        switch stub {
        case .ok(let body):
            let data = Data(body.utf8)
            guard let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Length": "\(data.count)"]
            ) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self, !self.isStopped else { return }
                self.client?.urlProtocol(
                    self,
                    didReceive: response,
                    cacheStoragePolicy: .notAllowed
                )
                self.client?.urlProtocol(self, didLoad: data)
                self.client?.urlProtocolDidFinishLoading(self)
            }
        case .redirect(let statusCode, let location):
            guard let redirectUrl = URL(string: location, relativeTo: url)?.absoluteURL,
                  let response = HTTPURLResponse(
                      url: url,
                      statusCode: statusCode,
                      httpVersion: "HTTP/1.1",
                      headerFields: ["Location": location]
                  ) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            var redirectRequest = URLRequest(url: redirectUrl)
            redirectRequest.httpMethod = request.httpMethod ?? "GET"
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self, !self.isStopped else { return }
                self.client?.urlProtocol(
                    self,
                    wasRedirectedTo: redirectRequest,
                    redirectResponse: response
                )
                DispatchQueue.global(qos: .userInitiated).asyncAfter(
                    deadline: .now() + 0.02
                ) { [weak self] in
                    guard let self, !self.isStopped else { return }
                    self.client?.urlProtocol(
                        self,
                        didReceive: response,
                        cacheStoragePolicy: .notAllowed
                    )
                    self.client?.urlProtocolDidFinishLoading(self)
                }
            }
        }
    }

    override func stopLoading() {
        stateLock.lock()
        stopped = true
        stateLock.unlock()
    }
}

final class TrustedGridDomainsTests: XCTestCase {
    private typealias Policy = TrustedGridDomains

    func testRegistryExactAndSorted() {
        XCTAssertEqual(Policy.domains, [
            "lindenlab.com",
            "secondlife.com",
            "secondlife.io",
            "secondlifegrid.net",
        ])
    }

    func testExactAndSubdomainTrust() {
        for host in [
            "lindenlab.com", "secondlife.com",
            "secondlife.io", "secondlifegrid.net",
            "simhost.agni.secondlife.io",
            "login.agni.lindenlab.com",
            "a.b.secondlifegrid.net",
            "xn--nxasmq6b.secondlife.com",
        ] {
            XCTAssertTrue(Policy.isTrustedHost(host), host)
        }
    }

    func testNormalization() {
        XCTAssertTrue(Policy.isTrustedHost(
            "  SIMHOST.Agni.SecondLife.IO. "
        ))
        XCTAssertTrue(Policy.isTrustedHost("secondlife.com.."))
    }

    func testSpoofsReject() {
        for host in [
            "evilsecondlife.io",
            "notsecondlifegrid.net",
            "secondlife.com.evil.example",
            "simhost.agni.secondlife.io.evil.example",
            "secondlife.io.example",
            "lindenlab.com.evil.example",
        ] {
            XCTAssertFalse(Policy.isTrustedHost(host), host)
        }
    }

    func testMalformedReject() {
        for host in [
            "", "   ", ".secondlife.io",
            "sim..secondlife.io", "secondlife_io",
            "[secondlife.io]", "secondlife.io:443",
            "user@secondlife.io", "secondlife.io/path",
        ] {
            XCTAssertFalse(Policy.isTrustedHost(host), host)
        }
        XCTAssertFalse(Policy.isTrustedHost(nil))
        XCTAssertFalse(Policy.isTrustedHost(
            "secondlife.io\u{0000}"
        ))
        // Cyrillic lookalike fails closed.
        XCTAssertFalse(Policy.isTrustedHost(
            "s\u{0435}condlife.io"
        ))
    }

    func testParcelMediaCleartextDeniedForAllRegistry() {
        for host in [
            "stream.lindenlab.com",
            "stream.secondlife.com",
            "simhost.agni.secondlife.io",
            "a.secondlifegrid.net",
        ] {
            XCTAssertFalse(
                EndpointSecurityPolicy
                    .isParcelMediaUrlAllowed(
                        "http://" + host + "/audio"
                    ),
                host
            )
        }
        // s1849 (Android ff40c49b): GitHub update domains
        // are HTTPS-only for parcel media too; OSgrid and
        // Kitely are NOT hardcoded HTTPS-only, so their
        // cleartext parcel media follows the arbitrary
        // public-host rule.
        for host in [
            "github.com",
            "api.github.com",
            "gist.github.com",
            "raw.githubusercontent.com",
        ] {
            XCTAssertFalse(
                EndpointSecurityPolicy
                    .isParcelMediaUrlAllowed(
                        "http://" + host + "/audio"
                    ),
                host
            )
            XCTAssertTrue(
                EndpointSecurityPolicy
                    .isParcelMediaUrlAllowed(
                        "https://" + host + "/audio"
                    ),
                host
            )
        }
        for host in [
            "osgrid.org",
            "login.osgrid.org",
            "kitely.com",
            "grid.kitely.com",
            "github.com.evil.example",
            "notgithub.com",
        ] {
            XCTAssertTrue(
                EndpointSecurityPolicy
                    .isParcelMediaUrlAllowed(
                        "http://" + host + "/audio"
                    ),
                host
            )
        }
        XCTAssertTrue(
            EndpointSecurityPolicy.atsExceptionDomains
                .isEmpty
        )
        XCTAssertFalse(
            EndpointSecurityPolicy.atsAllowsArbitraryLoads
        )
    }
}

final class SharedMediaExternalGuardPolicyTests: XCTestCase {
    func testCanOpenExternalUrlMatchesAndroidVectors() {
        // Allowed public HTTP and HTTPS parcel media
        // URLs when not blocked by the guard.
        XCTAssertTrue(SharedMediaExternalGuardPolicy
            .canOpenExternalUrl(
                "https://public4.example/kiosk",
                isBlockedByGuard: false
            ))
        XCTAssertTrue(SharedMediaExternalGuardPolicy
            .canOpenExternalUrl(
                "http://public4.example/stream.mp4",
                isBlockedByGuard: false
            ))
        XCTAssertTrue(SharedMediaExternalGuardPolicy
            .canOpenExternalUrl(
                "https://secondlife.com/media",
                isBlockedByGuard: false
            ))

        // Suppressed whenever the active probe blocked
        // the target.
        XCTAssertFalse(SharedMediaExternalGuardPolicy
            .canOpenExternalUrl(
                "https://public4.example/kiosk",
                isBlockedByGuard: true
            ))
        XCTAssertFalse(SharedMediaExternalGuardPolicy
            .canOpenExternalUrl(
                "http://public4.example/stream.mp4",
                isBlockedByGuard: true
            ))

        // Loopback, private IPs, userinfo credentials,
        // cleartext grid hosts, non-HTTP schemes.
        for url in [
            "http://127.0.0.1/secret",
            "http://localhost/admin",
            "http://[::1]/",
            "http://10.0.0.1/internal",
            "http://192.168.1.1/status",
            "https://user:pass@public4.example/kiosk",
            "http://user@public4.example/stream",
            "http://secondlife.com/media",
            "http://login.agni.lindenlab.com/page",
            "about:blank",
            "file:///etc/passwd",
            "data:text/html,hi",
            "",
        ] {
            XCTAssertFalse(
                SharedMediaExternalGuardPolicy
                    .canOpenExternalUrl(
                        url, isBlockedByGuard: false
                    ),
                url
            )
        }
    }

    func testHttpsToHttpDowngradeMatchesAndroidVectors() {
        XCTAssertTrue(SharedMediaExternalGuardPolicy
            .isHttpsToHttpDowngrade(
                from: "https://public4.example/page",
                to: "http://public4.example/insecure"
            ))
        XCTAssertTrue(SharedMediaExternalGuardPolicy
            .isHttpsToHttpDowngrade(
                from: "https://public4.example/page",
                to: "http://other.example/path"
            ))
        XCTAssertTrue(SharedMediaExternalGuardPolicy
            .isHttpsToHttpDowngrade(
                from: "HTTPS://public4.example/page",
                to: "HTTP://public4.example/path"
            ))

        XCTAssertFalse(SharedMediaExternalGuardPolicy
            .isHttpsToHttpDowngrade(
                from: "https://public4.example/page",
                to: "https://other.example/path"
            ))
        XCTAssertFalse(SharedMediaExternalGuardPolicy
            .isHttpsToHttpDowngrade(
                from: "http://public4.example/page",
                to: "https://public4.example/secure"
            ))
        XCTAssertFalse(SharedMediaExternalGuardPolicy
            .isHttpsToHttpDowngrade(
                from: "http://public4.example/page",
                to: "http://other.example/page"
            ))
        XCTAssertFalse(SharedMediaExternalGuardPolicy
            .isHttpsToHttpDowngrade(
                from: "https://public4.example/page",
                to: "about:blank"
            ))
        XCTAssertFalse(SharedMediaExternalGuardPolicy
            .isHttpsToHttpDowngrade(
                from: nil,
                to: "http://public4.example/page"
            ))
        XCTAssertFalse(SharedMediaExternalGuardPolicy
            .isHttpsToHttpDowngrade(
                from: "about:blank",
                to: "http://public4.example/page"
            ))
    }
}

final class GridPlatformTests: XCTestCase {
    func testKeyPrecedenceWinsOverHostAndFeatures() {
        XCTAssertEqual(GridPlatform.detect(
            gridKey: " Agni ",
            loginUrl: "https://evil.example/login",
            simulatorFeatures: ["OpenSimExtras": nil]
        ),
        .secondLife)
        XCTAssertEqual(GridPlatform.detect(
            gridKey: "local",
            loginUrl: "https://login.agni.secondlife.com/",
            simulatorFeatures: nil
        ), .local)
        XCTAssertEqual(GridPlatform.detect(
            gridKey: "osgrid", loginUrl: nil,
            simulatorFeatures: nil
        ), .opensim)
    }

    func testIosOnlyKeys() {
        XCTAssertEqual(GridPlatform.detect(
            gridKey: "mock", loginUrl: nil,
            simulatorFeatures: nil
        ), .local)
        XCTAssertEqual(GridPlatform.detect(
            gridKey: "legacy-mock", loginUrl: nil,
            simulatorFeatures: nil
        ), .local)
        XCTAssertEqual(GridPlatform.detect(
            gridKey: "opensim-local",
            loginUrl: "http://127.0.0.1:9000/",
            simulatorFeatures: nil
        ), .opensim)
    }

    func testCustomFallsThrough() {
        XCTAssertEqual(GridPlatform.detect(
            gridKey: "custom",
            loginUrl: "https://login.agni.secondlife.com/",
            simulatorFeatures: nil
        ), .secondLife)
        XCTAssertEqual(GridPlatform.detect(
            gridKey: "custom",
            loginUrl: "https://grid.example.org/",
            simulatorFeatures: nil,
            isCustomGrid: true
        ), .opensim)
    }

    func testLoopbackNeedsExtrasForOpensim() {
        for url in ["http://127.0.0.1:9000/",
                    "http://localhost:9000/",
                    "http://[::1]:9000/"] {
            XCTAssertEqual(GridPlatform.detect(
                gridKey: nil, loginUrl: url,
                simulatorFeatures: nil
            ), .local, url)
            XCTAssertEqual(GridPlatform.detect(
                gridKey: nil, loginUrl: url,
                simulatorFeatures: ["OpenSimExtras": nil]
            ),
            .opensim, url)
        }
    }

    func testTrustedBeatsExtrasAndSpoofFallsToCatchAll() {
        XCTAssertEqual(GridPlatform.detect(
            gridKey: nil,
            loginUrl: "https://login.secondlife.io/",
            simulatorFeatures: ["OpenSimExtras": "x"]
        ),
        .secondLife)
        XCTAssertEqual(GridPlatform.detect(
            gridKey: nil,
            loginUrl: "https://secondlife.com.evil.example/",
            simulatorFeatures: nil
        ), .opensim)
    }

    func testExtrasGridInfoAndCatchAll() {
        XCTAssertEqual(GridPlatform.detect(
            gridKey: nil, loginUrl: nil,
            simulatorFeatures: ["OpenSimExtras": nil]
        ),
        .opensim)
        XCTAssertEqual(GridPlatform.detect(
            gridKey: nil, loginUrl: nil,
            simulatorFeatures: nil,
            hasGridInfoUrl: true
        ), .opensim)
        XCTAssertEqual(GridPlatform.detect(
            gridKey: nil,
            loginUrl: "https://unknown.example.net/",
            simulatorFeatures: nil
        ), .opensim)
    }

    func testUnknownAndSecondLifeKey() {
        XCTAssertEqual(GridPlatform.detect(
            gridKey: nil, loginUrl: nil,
            simulatorFeatures: nil
        ), .unknown)
        XCTAssertEqual(GridPlatform.detect(
            gridKey: "", loginUrl: "not a url",
            simulatorFeatures: [:]
        ), .unknown)
        XCTAssertTrue(GridPlatform.isSecondLifeKey("ADITI"))
        XCTAssertFalse(GridPlatform.isSecondLifeKey("osgrid"))
        XCTAssertFalse(GridPlatform.isSecondLifeKey(nil))
    }
}

final class GridCapabilityProfileTests: XCTestCase {
    private func profile(
        _ platform: GridPlatform,
        caps: [String: String] = [:],
        extras: [String: String] = [:],
        booleans: [String: Bool] = [:]
    ) -> GridCapabilityProfile {
        GridCapabilityProfile(
            platform: platform,
            capabilities: caps,
            openSimExtras: extras,
            simulatorFeatureBooleans: booleans
        )
    }

    func testSecondLifeOnlyFlags() {
        for platform in [GridPlatform.secondLife,
                         .opensim, .local, .unknown] {
            let p = profile(platform)
            XCTAssertEqual(p.singleUseSeedCapability,
                           platform == .secondLife)
            XCTAssertEqual(p.supportsSlStunDefaults,
                           platform == .secondLife)
            XCTAssertEqual(
                p.supportsUdpInventoryFolderFetch,
                platform != .secondLife
            )
        }
    }

    func testDirectDeliveryPlatformGate() {
        let caps = ["DirectDelivery": "https://x/dd"]
        XCTAssertTrue(profile(.secondLife, caps: caps)
            .supportsDirectDelivery)
        XCTAssertTrue(profile(.unknown, caps: caps)
            .supportsDirectDelivery)
        XCTAssertFalse(profile(.opensim, caps: caps)
            .supportsDirectDelivery)
        XCTAssertFalse(profile(.local, caps: caps)
            .supportsDirectDelivery)
        XCTAssertFalse(profile(.secondLife)
            .supportsDirectDelivery)
    }

    func testCapabilityLookupAndCleaning() {
        let p = GridCapabilityProfile(
            platform: .secondLife,
            seedCapabilityUrl: "  https://x/seed  ",
            capabilities: [
                "ViewerAsset": " https://x/va ",
                "Blank": "   ",
                "  ": "https://x/no-key",
            ]
        )
        XCTAssertEqual(p.seedCapabilityUrl,
                       "https://x/seed")
        XCTAssertEqual(p.capability("ViewerAsset"),
                       " https://x/va ")
        XCTAssertNil(p.capability("Blank"))
        XCTAssertNil(p.capability("Missing"))
        XCTAssertEqual(p.capabilities.count, 1)
    }

    func testExtrasIsolatedToOpenSim() {
        let extras = ["export-supported": "TRUE"]
        XCTAssertTrue(profile(.opensim, extras: extras)
            .supportsOpenSimExport)
        XCTAssertTrue(profile(.secondLife, extras: extras)
            .openSimExtras.isEmpty)
        XCTAssertFalse(profile(.secondLife, extras: extras)
            .supportsOpenSimExport)
        XCTAssertFalse(profile(.opensim, extras: [
            "export-supported": " true ",
        ]).supportsOpenSimExport)
    }

    func testPbrAndBakesBooleanSemantics() {
        let caps = ["ViewerAsset": "https://x/va"]
        XCTAssertTrue(profile(.secondLife, caps: caps)
            .supportsPbrMaterials)
        XCTAssertFalse(profile(
            .secondLife, caps: caps,
            booleans: ["PBRTerrainEnabled": false]
        )
        .supportsPbrMaterials)
        XCTAssertFalse(profile(.local, caps: caps)
            .supportsPbrMaterials)
        XCTAssertFalse(profile(.secondLife)
            .supportsPbrMaterials)
        XCTAssertTrue(profile(
            .opensim,
            booleans: ["BakesOnMeshEnabled": true]
        )
        .supportsBakesOnMesh)
        XCTAssertFalse(profile(
            .opensim,
            booleans: ["BakesOnMeshEnabled": false]
        )
        .supportsBakesOnMesh)
        XCTAssertTrue(profile(.secondLife, caps: [
            "UpdateAvatarAppearance": "https://x/ua",
        ]).supportsBakesOnMesh)
    }

    func testNamedCapabilityFlags() {
        let p = profile(.secondLife, caps: [
            "InventoryAPIv3": "https://x/ais",
            "FetchInventory2": "https://x/fi",
            "ProvisionVoiceAccountRequest": "https://x/v",
            "NewFileAgentInventory": "https://x/up",
            "ExtEnvironment": "https://x/env",
            "ReadOfflineMsgs": "https://x/off",
            "MapLayer": "https://x/map",
            "ServerReleaseNotes": "https://x/notes",
            "UploadBakedTexture": "https://x/bake",
            "PersistentChatConversationsRequest":
                "https://x/pcc",
        ])
        XCTAssertTrue(p.supportsAis3)
        XCTAssertTrue(p.supportsFetchInventory2)
        XCTAssertTrue(p.supportsWebRtcVoice)
        XCTAssertTrue(p.supportsNewFileUpload)
        XCTAssertTrue(p.supportsEnvironmentCap)
        XCTAssertTrue(p.supportsOfflineMsgsCap)
        XCTAssertTrue(p.supportsMapLayerCap)
        XCTAssertTrue(p.supportsServerReleaseNotes)
        XCTAssertTrue(p.supportsUploadBakedTexture)
        XCTAssertFalse(p.supportsServerChatHistoryCap)
        let both = profile(.secondLife, caps: [
            "PersistentChatConversationsRequest":
                "https://x/pcc",
            "PersistentChatHistoryRequest":
                "https://x/pch",
        ])
        XCTAssertTrue(both.supportsServerChatHistoryCap)
    }

    func testFetchInventoryDescendentsVariant() {
        XCTAssertTrue(profile(.opensim, caps: [
            "FetchInventoryDescendents2": "https://x/fid",
        ]).supportsFetchInventory2)
        XCTAssertFalse(profile(.opensim)
            .supportsFetchInventory2)
    }
}

final class GridCapabilityProfileSessionWiring1758Tests:
    XCTestCase {
    private func makeStore() -> (SessionLifecycleStore, String) {
        let suiteName =
            "linkpoint.test.grid-profile.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return (SessionLifecycleStore(defaults: defaults),
                suiteName)
    }

    func testAgniProfileDerivesFromLiveCapabilities() {
        let (store, suite) = makeStore()
        defer {
            UserDefaults.standard
                .removePersistentDomain(forName: suite)
        }
        store.persistLoginSuccessPrefs(
            gridKey: "agni", name: "", start: ""
        )
        store.applyCapabilities([
            "ViewerAsset":
                "https://sim.example.com/cap/viewer-asset",
            "DirectDelivery":
                "https://sim.example.com/cap/direct",
            "InventoryAPIv3":
                "https://sim.example.com/cap/ais3",
        ])
        let profile = store.gridCapabilityProfile
        XCTAssertEqual(profile.platform, .secondLife)
        XCTAssertTrue(profile.supportsViewerAsset)
        XCTAssertTrue(profile.supportsDirectDelivery)
        XCTAssertTrue(profile.supportsAis3)
        XCTAssertTrue(profile.singleUseSeedCapability)
        XCTAssertFalse(
            profile.supportsUdpInventoryFolderFetch
        )
    }

    func testOpenSimProfileRefusesDirectDelivery() {
        let (store, suite) = makeStore()
        defer {
            UserDefaults.standard
                .removePersistentDomain(forName: suite)
        }
        store.persistLoginSuccessPrefs(
            gridKey: "osgrid", name: "", start: ""
        )
        store.applyCapabilities([
            "DirectDelivery":
                "https://sim.example.com/cap/direct",
        ])
        let profile = store.gridCapabilityProfile
        XCTAssertEqual(profile.platform, .opensim)
        XCTAssertFalse(profile.supportsDirectDelivery)
        XCTAssertTrue(
            profile.supportsUdpInventoryFolderFetch
        )
        XCTAssertFalse(profile.singleUseSeedCapability)
    }

    func testLocalProfileRefusesPbr() {
        let (store, suite) = makeStore()
        defer {
            UserDefaults.standard
                .removePersistentDomain(forName: suite)
        }
        store.persistLoginSuccessPrefs(
            gridKey: "local", name: "", start: ""
        )
        store.applyCapabilities([
            "ViewerAsset":
                "https://sim.example.com/cap/viewer-asset",
        ])
        let profile = store.gridCapabilityProfile
        XCTAssertEqual(profile.platform, .local)
        XCTAssertTrue(profile.supportsViewerAsset)
        XCTAssertFalse(profile.supportsPbrMaterials)
    }

    func testProfileTracksForgetAndLogoutReset() {
        let (store, suite) = makeStore()
        defer {
            UserDefaults.standard
                .removePersistentDomain(forName: suite)
        }
        store.persistLoginSuccessPrefs(
            gridKey: "agni", name: "", start: ""
        )
        let envUrl = "https://sim.example.com/cap/env"
        store.applyCapabilities(["ExtEnvironment": envUrl])
        XCTAssertTrue(
            store.gridCapabilityProfile
                .supportsEnvironmentCap
        )
        XCTAssertTrue(store.forgetGoneCapability(
            "ExtEnvironment", matching: envUrl
        ))
        XCTAssertFalse(
            store.gridCapabilityProfile
                .supportsEnvironmentCap
        )
        store.applyCapabilities([
            "ViewerAsset":
                "https://sim.example.com/cap/viewer-asset",
        ])
        XCTAssertTrue(
            store.gridCapabilityProfile.supportsViewerAsset
        )
        store.resetForLogout()
        XCTAssertFalse(
            store.gridCapabilityProfile.supportsViewerAsset
        )
        XCTAssertTrue(
            store.gridCapabilityProfile.capabilities.isEmpty
        )
    }
}

final class GridCapabilityInputsFeed913Tests: XCTestCase {
    private func makeStore() -> (SessionLifecycleStore, String) {
        let suiteName =
            "linkpoint.test.grid-inputs.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return (SessionLifecycleStore(defaults: defaults),
                suiteName)
    }

    func testOpenSimExtrasFeedExportFlag() {
        let (store, suite) = makeStore()
        defer {
            UserDefaults.standard
                .removePersistentDomain(forName: suite)
        }
        store.persistLoginSuccessPrefs(
            gridKey: "osgrid", name: "", start: ""
        )
        XCTAssertFalse(
            store.gridCapabilityProfile.supportsOpenSimExport
        )
        store.applyGridCapabilityInputs(
            seedCapabilityUrl: " https://sim.example.com/cap/seed ",
            openSimExtras: ["export-supported": "TRUE"],
            simulatorFeatureBooleans: nil
        )
        let profile = store.gridCapabilityProfile
        XCTAssertTrue(profile.supportsOpenSimExport)
        XCTAssertEqual(
            profile.seedCapabilityUrl,
            "https://sim.example.com/cap/seed"
        )
    }

    func testFeatureBooleansFeedPbrAndBakesOnMesh() {
        let (store, suite) = makeStore()
        defer {
            UserDefaults.standard
                .removePersistentDomain(forName: suite)
        }
        store.persistLoginSuccessPrefs(
            gridKey: "agni", name: "", start: ""
        )
        store.applyCapabilities([
            "ViewerAsset":
                "https://sim.example.com/cap/viewer-asset",
        ])
        XCTAssertTrue(
            store.gridCapabilityProfile.supportsPbrMaterials
        )
        XCTAssertFalse(
            store.gridCapabilityProfile.supportsBakesOnMesh
        )
        store.applyGridCapabilityInputs(
            seedCapabilityUrl: nil,
            openSimExtras: ["export-supported": "true"],
            simulatorFeatureBooleans: [
                "PBRTerrainEnabled": false,
                "BakesOnMeshEnabled": true,
            ]
        )
        let profile = store.gridCapabilityProfile
        XCTAssertFalse(profile.supportsPbrMaterials)
        XCTAssertTrue(profile.supportsBakesOnMesh)
        // Extras stay isolated to OpenSim (s1753).
        XCTAssertTrue(profile.openSimExtras.isEmpty)
        XCTAssertFalse(profile.supportsOpenSimExport)
    }

    func testPartialApplyPreservesOtherInputs() {
        let (store, suite) = makeStore()
        defer {
            UserDefaults.standard
                .removePersistentDomain(forName: suite)
        }
        store.persistLoginSuccessPrefs(
            gridKey: "osgrid", name: "", start: ""
        )
        store.applyGridCapabilityInputs(
            seedCapabilityUrl: "https://sim.example.com/seed",
            openSimExtras: ["export-supported": "true"],
            simulatorFeatureBooleans: [
                "BakesOnMeshEnabled": true,
            ]
        )
        store.applyGridCapabilityInputs(
            seedCapabilityUrl: nil,
            openSimExtras: nil,
            simulatorFeatureBooleans: [
                "BakesOnMeshEnabled": false,
            ]
        )
        let profile = store.gridCapabilityProfile
        XCTAssertEqual(
            profile.seedCapabilityUrl,
            "https://sim.example.com/seed"
        )
        XCTAssertTrue(profile.supportsOpenSimExport)
        XCTAssertFalse(profile.supportsBakesOnMesh)
        // Explicit empty clears, nil does not.
        store.applyGridCapabilityInputs(
            seedCapabilityUrl: "",
            openSimExtras: [:],
            simulatorFeatureBooleans: nil
        )
        XCTAssertEqual(
            store.gridCapabilityProfile.seedCapabilityUrl, ""
        )
        XCTAssertFalse(
            store.gridCapabilityProfile.supportsOpenSimExport
        )
    }

    func testLogoutClearsGridInputs() {
        let (store, suite) = makeStore()
        defer {
            UserDefaults.standard
                .removePersistentDomain(forName: suite)
        }
        store.persistLoginSuccessPrefs(
            gridKey: "osgrid", name: "", start: ""
        )
        store.applyGridCapabilityInputs(
            seedCapabilityUrl: "https://sim.example.com/seed",
            openSimExtras: ["export-supported": "true"],
            simulatorFeatureBooleans: [
                "BakesOnMeshEnabled": true,
            ]
        )
        XCTAssertTrue(
            store.gridCapabilityProfile.supportsOpenSimExport
        )
        store.resetForLogout()
        let profile = store.gridCapabilityProfile
        XCTAssertEqual(profile.seedCapabilityUrl, "")
        XCTAssertTrue(profile.openSimExtras.isEmpty)
        XCTAssertTrue(
            profile.simulatorFeatureBooleans.isEmpty
        )
        XCTAssertFalse(profile.supportsOpenSimExport)
        XCTAssertFalse(profile.supportsBakesOnMesh)
    }
}

final class GridSluaAndLimits1759Tests: XCTestCase {
    func testSluaBooleanAndStringAndNumberFlags() {
        XCTAssertTrue(GridCapabilityProfile(
            simulatorFeatureBooleans: ["SLuaEnabled": true]
        ).supportsSlua)
        XCTAssertTrue(GridCapabilityProfile(
            simulatorFeatureStrings: ["LuauEnabled": " TRUE "]
        ).supportsSlua)
        XCTAssertTrue(GridCapabilityProfile(
            simulatorFeatureStrings: ["SluaEnabled": "1"]
        ).supportsSlua)
        XCTAssertTrue(GridCapabilityProfile(
            simulatorFeatureNumbers: ["SLuaEnabled": 2]
        ).supportsSlua)
        XCTAssertFalse(GridCapabilityProfile(
            simulatorFeatureNumbers: ["SLuaEnabled": 0.5]
        ).supportsSlua)
        XCTAssertFalse(GridCapabilityProfile(
            simulatorFeatureStrings: ["SLuaEnabled": "yes"]
        ).supportsSlua)
        XCTAssertFalse(GridCapabilityProfile().supportsSlua)
    }

    func testSluaAdvertisedTargetsAndSupportedList() {
        let profile = GridCapabilityProfile(
            simulatorFeatureLists: [
                "ScriptLanguages": [" LSL ", "SLua"],
            ]
        )
        XCTAssertTrue(profile.supportsSlua)
        XCTAssertEqual(profile.supportedScriptTargets,
                       [.mono, .lsl2, .slua])
        XCTAssertEqual(GridCapabilityProfile()
            .supportedScriptTargets, [.mono, .lsl2])
    }

    func testSluaTargetWirePrecedence() {
        XCTAssertEqual(GridCapabilityProfile(
            simulatorFeatureStrings: [
                "SLuaTarget": " Custom ",
                "ScriptTargetSLua": "slua",
            ]
        )
        .sluaTargetWireValue, "custom")
        XCTAssertEqual(GridCapabilityProfile(
            simulatorFeatureLists: [
                "ScriptTargets": ["slua", "luau"],
            ]
        )
        .sluaTargetWireValue, "luau")
        XCTAssertEqual(GridCapabilityProfile(
            simulatorFeatureLists: [
                "ScriptTargets": ["slua"],
            ]
        )
        .sluaTargetWireValue, "slua")
        XCTAssertEqual(GridCapabilityProfile(
            simulatorFeatureBooleans: ["SLuaEnabled": true]
        )
        .sluaTargetWireValue, "luau")
        XCTAssertEqual(GridCapabilityProfile()
            .sluaTargetWireValue, "luau")
    }

    func testScriptTargetWireMapping() {
        XCTAssertEqual(GridScriptTarget.mono.wireValue, "mono")
        XCTAssertEqual(GridScriptTarget.lsl2.wireValue, "lsl2")
        XCTAssertEqual(GridScriptTarget.slua.wireValue, "luau")
        XCTAssertEqual(GridScriptTarget.fromWireValue(" LSO "),
                       .lsl2)
        XCTAssertEqual(GridScriptTarget.fromWireValue("slua"),
                       .slua)
        XCTAssertEqual(GridScriptTarget.fromWireValue("junk"),
                       .mono)
        XCTAssertEqual(GridScriptTarget.fromMonoFlag(true),
                       .mono)
        XCTAssertEqual(GridScriptTarget.fromMonoFlag(false),
                       .lsl2)
        XCTAssertEqual(GridScriptTarget.slua
            .wireValue(sluaOverride: " SLUA "), "slua")
        XCTAssertEqual(GridScriptTarget.mono
            .wireValue(sluaOverride: "slua"), "mono")
    }

    func testServerLimitsParsingAndFallbacks() {
        let profile = GridCapabilityProfile(
            platform: .opensim,
            openSimExtras: ["say-range": "25.5",
                            "shout-range": "bad"],
            simulatorFeatureBooleans: [
                "MeshRezEnabled": true,
            ],
            simulatorFeatureStrings: [
                "MaxInventoryItemsTransfer": " 42 ",
                "ShoutRange": "100",
                "WhisperRange": "2.5",
            ],
            simulatorFeatureNumbers: [
                "MaxAgentGroups": 60.9,
                "SayRange": 20,
            ],
            loginMaxAgentGroups: 30
        )
        let limits = profile.serverLimits
        XCTAssertEqual(limits.maxAgentGroups, 60)
        XCTAssertEqual(limits.maxInventoryItemsTransfer, 42)
        XCTAssertEqual(limits.sayRange, 25.5)
        XCTAssertEqual(limits.shoutRange, 100)
        XCTAssertEqual(limits.whisperRange, 2.5)
        XCTAssertEqual(limits.meshUploadEnabled, true)
        XCTAssertEqual(GridCapabilityProfile(
            loginMaxAgentGroups: 30
        )
        .serverLimits.maxAgentGroups, 30)
        XCTAssertEqual(GridCapabilityProfile()
            .serverLimits, GridServerLimits())
    }

    func testExtrasRangesIsolatedOffOpenSim() {
        let profile = GridCapabilityProfile(
            platform: .secondLife,
            openSimExtras: ["say-range": "25.5"]
        )
        XCTAssertNil(profile.serverLimits.sayRange)
    }

    // c963: Android 13c99ecc per-grid cleartext/TLS
    // opt-in + ViewerAsset CDN + dropped names.
    func testCleartextCapsOptInAndViewerAssetCdn() throws {
        XCTAssertFalse(P.publicOnly.allowCleartextCaps)
        XCTAssertFalse(P.publicOnly.allowInsecureTls)
        XCTAssertTrue(P.allowLocal.allowCleartextCaps)
        let opted = P.policyForGrid(
            key: "osgrid", localKey: "local", isCustom: false,
            loginUrl: "http://login.osgrid.org/",
            allowCleartextCaps: true, allowInsecureTls: true
        )
        XCTAssertFalse(opted.allowsLocal)
        XCTAssertTrue(opted.allowCleartextCaps)
        XCTAssertTrue(opted.allowInsecureTls)
        XCTAssertNoThrow(try opted
            .requireHttpsOrLoopbackOrGridOptIn(
                "http://login.osgrid.org/cap"
            ))
        XCTAssertThrowsError(try P.publicOnly
            .requireHttpsOrLoopbackOrGridOptIn(
                "http://login.osgrid.org/cap"
            ))
        let strict = P.publicOnly
            .filterCapabilityUrlsReportingDropped([
                "ViewerAsset":
                    "http://asset-cdn.glb.agni.lindenlab.com/cap",
                "EventQueueGet": "http://sim.example.com/cap",
                "InventoryAPIv3": "https://sim.example.com/cap",
                "SpoofAsset": "http://asset-cdn.example.com/cap",
            ])
        XCTAssertEqual(strict.caps, [
            "ViewerAsset":
                "http://asset-cdn.glb.agni.lindenlab.com/cap",
            "InventoryAPIv3": "https://sim.example.com/cap",
        ])
        XCTAssertEqual(strict.droppedCleartextCaps,
                       ["EventQueueGet", "SpoofAsset"])
        let open = opted.filterCapabilityUrlsReportingDropped([
            "EventQueueGet": "http://sim.example.com/cap",
        ])
        XCTAssertEqual(open.caps.count, 1)
        XCTAssertTrue(open.droppedCleartextCaps.isEmpty)
        // Local private-literal caps still survive.
        XCTAssertEqual(P.allowLocal.filterCapabilityUrls([
            "InventoryAPIv3": "http://192.168.1.50:9000/cap",
        ]).count, 1)
    }

    // s1826: Android 13c99ecc redirect slice --
    // downgrade opt-in / Linden GET, POST preserved.
    func testRedirectDowngradeOptInAndPostPreservation() throws {
        let opted = P.policyForGrid(
            key: "osgrid", localKey: "local", isCustom: false,
            loginUrl: "http://login.osgrid.org/",
            allowCleartextCaps: true, allowInsecureTls: false
        )
        let httpsCap = URL(string: "https://sim.example.com/cap")!
        // Strict grid: public downgrade still blocked.
        XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
            method: "GET", current: httpsCap,
            location: "http://sim.example.com/cap"
        ))
        // Cleartext-opted grid: downgrade followed.
        XCTAssertNoThrow(try opted.validateRedirectHop(
            method: "GET", current: httpsCap,
            location: "http://sim.example.com/cap"
        ))
        // Linden CDN GET downgrade allowed even strict;
        // POST downgrade to the same host is not.
        XCTAssertNoThrow(try P.publicOnly.validateRedirectHop(
            method: "GET", current: httpsCap,
            location: "http://asset-cdn.glb.agni.lindenlab.com/a"
        ))
        XCTAssertThrowsError(try P.publicOnly.validateRedirectHop(
            method: "POST", current: httpsCap,
            location: "http://asset-cdn.glb.agni.lindenlab.com/a"
        ))
        // Same-host http->https POST upgrade allowed.
        XCTAssertNoThrow(try opted.validateRedirectHop(
            method: "POST",
            current: URL(string: "http://login.osgrid.org/cap")!,
            location: "https://login.osgrid.org/cap"
        ))
        // 303 POST same-host preserved; 303 GET rewrites.
        let post303 = try P.publicOnly.redirectDecision(
            status: 303, method: "POST", current: httpsCap,
            location: "https://sim.example.com/done",
            redirectsSoFar: 0
        )
        XCTAssertEqual(post303.nextMethod, "POST")
        XCTAssertFalse(post303.dropBody)
        let get303 = try P.publicOnly.redirectDecision(
            status: 303, method: "GET", current: httpsCap,
            location: "https://sim.example.com/done",
            redirectsSoFar: 0
        )
        XCTAssertEqual(get303.nextMethod, "GET")
        XCTAssertTrue(get303.dropBody)
        // Cross-host POST 302 is an error, never a
        // silently bodyless GET.
        XCTAssertThrowsError(try P.publicOnly.redirectDecision(
            status: 302, method: "POST", current: httpsCap,
            location: "https://other.example.com/done",
            redirectsSoFar: 0
        ))
    }

    // c964: unverified-TLS opt-in decision -- only a
    // server-trust challenge on an opted-in grid is
    // accepted unverified (Android 13c99ecc).
    func testUnverifiedTlsOptInDecision() {
        let opted = P.policyForGrid(
            key: "custom", localKey: "local", isCustom: true,
            loginUrl: "https://sim.example.com/",
            allowCleartextCaps: false, allowInsecureTls: true
        )
        XCTAssertTrue(opted.acceptsUnverifiedServerTrust(
            authenticationMethod: NSURLAuthenticationMethodServerTrust
        ))
        // Strict grids never accept unverified trust.
        XCTAssertFalse(P.publicOnly
            .acceptsUnverifiedServerTrust(
                authenticationMethod: NSURLAuthenticationMethodServerTrust
            ))
        XCTAssertFalse(P.allowLocal
            .acceptsUnverifiedServerTrust(
                authenticationMethod: NSURLAuthenticationMethodServerTrust
            ))
        // Non-server-trust challenges keep default
        // handling even on an opted-in grid.
        XCTAssertFalse(opted.acceptsUnverifiedServerTrust(
            authenticationMethod: NSURLAuthenticationMethodHTTPBasic
        ))
        XCTAssertFalse(opted.acceptsUnverifiedServerTrust(
            authenticationMethod: NSURLAuthenticationMethodClientCertificate
        ))
    }

    // c966: ATS scoped cleartext route -- https is
    // ATS-safe anywhere, http loads only on an
    // opted-in/local grid and only via the pinned
    // transport, strict grids block it outright.
    func testCapabilityTransportRouteScopesCleartext() {
        let httpsCap = URL(string: "https://sim.example.com/cap")!
        let httpCap = URL(string: "http://sim.example.com/cap")!
        let opted = P.policyForGrid(
            key: "custom", localKey: "local", isCustom: true,
            loginUrl: "https://sim.example.com/",
            allowCleartextCaps: true, allowInsecureTls: false
        )
        XCTAssertEqual(
            P.publicOnly.capabilityTransportRoute(for: httpsCap),
            .urlSession
        )
        XCTAssertEqual(
            P.publicOnly.capabilityTransportRoute(for: httpCap),
            .blocked
        )
        XCTAssertFalse(P.publicOnly.isCapabilitySchemeAllowed(httpCap))
        XCTAssertEqual(
            opted.capabilityTransportRoute(for: httpCap),
            .pinnedCleartext
        )
        XCTAssertTrue(opted.isCapabilitySchemeAllowed(httpCap))
        XCTAssertEqual(
            P.allowLocal.capabilityTransportRoute(for: httpCap),
            .pinnedCleartext
        )
        // Non-http(s) schemes never ride either route.
        let ftpCap = URL(string: "ftp://sim.example.com/cap")!
        XCTAssertEqual(
            opted.capabilityTransportRoute(for: ftpCap), .blocked
        )
    }

    func testDisallowedIpv6Nat64AndTunnelPrefixes() {
        let disallowedHosts = [
            // 64:ff9b::/96 well-known NAT64 with non-public IPv4 (dotted-quad & hex)
            "64:ff9b::127.0.0.1",
            "64:ff9b::7f00:1",
            "64:ff9b::169.254.169.254",
            "64:ff9b::a9fe:a9fe",
            "64:ff9b::10.0.0.1",
            "64:ff9b::a00:1",
            "64:ff9b::172.16.0.1",
            "64:ff9b::ac10:1",
            "64:ff9b::192.168.1.1",
            "64:ff9b::c0a8:101",
            "64:ff9b::100.64.0.1",
            "64:ff9b::6440:1",
            "64:ff9b::0.0.0.0",
            "64:ff9b::",
            // 64:ff9b:1::/48 local-use NAT64 (dotted-quad & hex)
            "64:ff9b:1::10.0.0.1",
            "64:ff9b:1::a00:1",
            "64:ff9b:1::127.0.0.1",
            "64:ff9b:1::7f00:1",
            "64:ff9b:1::8.8.8.8",
            "64:ff9b:1::808:808",
            // ::/96 deprecated IPv4-compatible (dotted-quad & hex)
            "::127.0.0.1",
            "::7f00:1",
            "::169.254.169.254",
            "::a9fe:a9fe",
            "::10.0.0.1",
            "::a00:1",
            "::8.8.8.8",
            "::808:808",
            // ::ffff:0:0:0/96 IPv4-translated (dotted-quad & hex)
            "::ffff:0:127.0.0.1",
            "::ffff:0:7f00:1",
            "::ffff:0:169.254.169.254",
            "::ffff:0:a9fe:a9fe",
            "::ffff:0:10.0.0.1",
            "::ffff:0:a00:1",
            "::ffff:0:8.8.8.8",
            "::ffff:0:808:808",
            // 2002::/16 6to4 (hex & dotted-quad)
            "2002:7f00:0001::",
            "2002:7f00:1::1",
            "2002:c0a8:0101::1",
            "2002:0808:0808::",
            "2002::127.0.0.1",
            // 2001:0000::/32 Teredo (hex & dotted-quad)
            "2001:0000::",
            "2001:0000:4136:e378:8000:63bf:3fff:fdd2",
            "2001:0::1",
            "2001:0::127.0.0.1",
        ]
        for host in disallowedHosts {
            guard let bytes = P.parseIpv6(host) else {
                XCTFail("Expected parseIpv6 to parse \(host)")
                continue
            }
            XCTAssertTrue(P.isDisallowedIpv6(bytes), "Expected \(host) to be disallowed")
            XCTAssertFalse(P.publicOnly.isAllowed(addressBytes: bytes), "Expected \(host) to be blocked under .publicOnly")
        }

        // Public IPv4 targets under 64:ff9b::/96 (iOS NAT64/DNS64) and global unicast IPv6 stay allowed.
        let allowedHosts = [
            "64:ff9b::8.8.8.8",
            "64:ff9b::808:808",
            "64:ff9b::93.184.216.34",
            "64:ff9b::5db8:d822",
            "2606:4700:4700::1111",
            "2001:4860:4860::8888",
        ]
        for host in allowedHosts {
            guard let bytes = P.parseIpv6(host) else {
                XCTFail("Expected parseIpv6 to parse \(host)")
                continue
            }
            XCTAssertFalse(P.isDisallowedIpv6(bytes), "Expected \(host) to be allowed")
            XCTAssertTrue(P.publicOnly.isAllowed(addressBytes: bytes), "Expected \(host) to be allowed under .publicOnly")
        }
    }

    func testIpv6Nat64AndTunnelEnforcementAcrossPolicyCallers() throws {
        let blockedUrls = [
            "https://[64:ff9b::127.0.0.1]/",
            "https://[64:ff9b::7f00:1]/",
            "https://[64:ff9b::169.254.169.254]/",
            "https://[64:ff9b:1::10.0.0.1]/",
            "https://[::127.0.0.1]/",
            "https://[::ffff:0:127.0.0.1]/",
            "https://[2002:7f00:0001::]/",
            "https://[2001:0000:4136:e378:8000:63bf:3fff:fdd2]/",
        ]
        let allowedUrls = [
            "https://[64:ff9b::8.8.8.8]/",
            "https://[64:ff9b::808:808]/",
            "https://[64:ff9b::93.184.216.34]/",
            "https://[2606:4700:4700::1111]/",
        ]

        let delegate = EndpointPolicyRedirectDelegate(policy: .publicOnly)
        let initialRequest = URLRequest(url: URL(string: "https://sim.example.com/start")!)

        for (index, rawUrl) in blockedUrls.enumerated() {
            XCTAssertThrowsError(try P.publicOnly.validateUrl(rawUrl), rawUrl) { error in
                XCTAssertTrue(error is EndpointBlockedError, "Expected EndpointBlockedError for \(rawUrl)")
            }
            XCTAssertNoThrow(try P.allowLocal.validateUrl(rawUrl), "Expected .allowLocal to allow \(rawUrl)")

            let targetUrl = URL(string: rawUrl)!
            let redirectResp = makeHttpResponse(
                url: "https://sim.example.com/start",
                statusCode: 302,
                location: rawUrl
            )
            XCTAssertNil(
                delegate.resolveRedirect(
                    taskIdentifier: 1000 + index,
                    response: redirectResp,
                    originalRequest: initialRequest,
                    newRequest: URLRequest(url: targetUrl)
                ),
                "Expected redirect delegate to block \(rawUrl)"
            )

            let sharedDecision = SharedMediaUrlValidator.validate(
                rawUrl,
                face: nil,
                endpointPolicy: .publicOnly,
                preferences: .default
            )
            XCTAssertFalse(sharedDecision.isAllowed, "Expected SharedMediaUrlValidator to block \(rawUrl)")

            if case .blocked = ParcelStreamUrlValidation.validate(rawUrl, policy: .publicOnly) {
                // expected
            } else {
                XCTFail("Expected ParcelStreamUrlValidation to block \(rawUrl)")
            }

            if case .blocked = ParcelMediaUrlValidation.validate(rawUrl, policy: .publicOnly) {
                // expected
            } else {
                XCTFail("Expected ParcelMediaUrlValidation to block \(rawUrl)")
            }

            let host = targetUrl.host!
            let bytes = P.parseIpv6(host)!
            let pinned = PinnedAddress(bytes: bytes)!
            let pinPolicy = DnsRebindingPinPolicy(endpointPolicy: .publicOnly) { _ in [pinned] }
            XCTAssertThrowsError(try pinPolicy.resolveAndValidate(host: "evil.example"), rawUrl) { error in
                XCTAssertTrue(error is EndpointBlockedError, "Expected DNS pin policy to block \(rawUrl)")
            }
        }

        for (index, rawUrl) in allowedUrls.enumerated() {
            XCTAssertNoThrow(try P.publicOnly.validateUrl(rawUrl), "Expected .publicOnly to allow \(rawUrl)")

            let targetUrl = URL(string: rawUrl)!
            let redirectResp = makeHttpResponse(
                url: "https://sim.example.com/start",
                statusCode: 302,
                location: rawUrl
            )
            XCTAssertNotNil(
                delegate.resolveRedirect(
                    taskIdentifier: 2000 + index,
                    response: redirectResp,
                    originalRequest: initialRequest,
                    newRequest: URLRequest(url: targetUrl)
                ),
                "Expected redirect delegate to allow \(rawUrl)"
            )

            let sharedDecision = SharedMediaUrlValidator.validate(
                rawUrl,
                face: nil,
                endpointPolicy: .publicOnly,
                preferences: .default
            )
            XCTAssertTrue(sharedDecision.isAllowed, "Expected SharedMediaUrlValidator to allow \(rawUrl)")

            if case .allowed = ParcelStreamUrlValidation.validate(rawUrl, policy: .publicOnly) {
                // expected
            } else {
                XCTFail("Expected ParcelStreamUrlValidation to allow \(rawUrl)")
            }

            if case .allowed = ParcelMediaUrlValidation.validate(rawUrl, policy: .publicOnly) {
                // expected
            } else {
                XCTFail("Expected ParcelMediaUrlValidation to allow \(rawUrl)")
            }

            let host = targetUrl.host!
            let bytes = P.parseIpv6(host)!
            let pinned = PinnedAddress(bytes: bytes)!
            let pinPolicy = DnsRebindingPinPolicy(endpointPolicy: .publicOnly) { _ in [pinned] }
            let validated = try pinPolicy.resolveAndValidate(host: "public.example")
            XCTAssertEqual(validated, [pinned], "Expected DNS pin policy to allow \(rawUrl)")
        }
    }
}

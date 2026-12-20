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
        XCTAssertEqual(decision.nextMethod, "GET")
        XCTAssertTrue(decision.dropBody)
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

        // 302 on same-host POST rewrites to GET and drops body + body headers.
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
        XCTAssertEqual(sanitizedPost?.httpMethod, "GET")
        XCTAssertNil(sanitizedPost?.httpBody)
        XCTAssertNil(sanitizedPost?.value(forHTTPHeaderField: "Content-Type"))
        XCTAssertNil(sanitizedPost?.value(forHTTPHeaderField: "Content-Length"))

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
}

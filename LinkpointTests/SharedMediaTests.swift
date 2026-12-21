// Linkpoint for iOS — Unit tests for ObjectMedia LLSD parsing, Shared Media URL
// & domain allowlist validation, GridWebStoreRegistry lifecycle via SharedMediaStore,
// and HudOverlayState / ModalOverlaySurfaces / WorldHudSlotArchitecturePolicy wiring.

import Foundation
import XCTest
#if canImport(WebKit)
    import WebKit
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SharedMediaTests: XCTestCase {
    // MARK: - ObjectMedia LLSD Parsing

    func testEncodeGetRequestContainsVerbAndLowercasedUUID() {
        let objectId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let data = ObjectMediaLlsdCodec.encodeGetRequest(objectId: objectId)
        let xml = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(xml.contains("<key>verb</key><string>GET</string>"))
        XCTAssertTrue(xml.contains("<key>object_id</key><uuid>11111111-2222-3333-4444-555555555555</uuid>"))
    }

    func testParseMultiFaceObjectMediaPreservesFaceIndicesAndFields() throws {
        let objectId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd>
          <map>
            <key>object_media_version</key>
            <string>x-mv:0000000007/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee</string>
            <key>object_media_data</key>
            <array>
              <undef/>
              <map>
                <key>current_url</key><string>https://kiosk.example.com/shop</string>
                <key>home_url</key><string>https://kiosk.example.com/</string>
                <key>auto_play</key><boolean>1</boolean>
                <key>auto_loop</key><boolean>0</boolean>
                <key>width_pixels</key><integer>1024</integer>
                <key>height_pixels</key><integer>768</integer>
                <key>controls</key><integer>0</integer>
                <key>whitelist_enable</key><boolean>1</boolean>
                <key>whitelist</key>
                <array>
                  <string>https://*.example.com/*</string>
                  <string>cdn.example.org</string>
                </array>
              </map>
              <undef/>
              <map>
                <key>current_url</key><string></string>
                <key>home_url</key><string>https://tv.venue.example/live</string>
                <key>auto_play</key><boolean>false</boolean>
                <key>controls</key><integer>1</integer>
                <key>whitelist_enable</key><boolean>0</boolean>
              </map>
            </array>
          </map>
        </llsd>
        """

        let snapshot = try XCTUnwrap(
            ObjectMediaLlsdCodec.parseResponse(
                data: Data(xml.utf8),
                objectId: objectId,
                localId: 42,
                objectName: "Venue Kiosk"
            )
        )
        XCTAssertEqual(snapshot.objectId, objectId)
        XCTAssertEqual(snapshot.localId, 42)
        XCTAssertEqual(snapshot.objectName, "Venue Kiosk")
        XCTAssertEqual(snapshot.version, "x-mv:0000000007/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")
        XCTAssertEqual(snapshot.faces.count, 2)
        XCTAssertTrue(snapshot.hasMedia)

        let face1 = snapshot.faces[0]
        XCTAssertEqual(face1.faceIndex, 1)
        XCTAssertEqual(face1.currentUrl, "https://kiosk.example.com/shop")
        XCTAssertEqual(face1.homeUrl, "https://kiosk.example.com/")
        XCTAssertEqual(face1.effectiveInitialUrl, "https://kiosk.example.com/shop")
        XCTAssertTrue(face1.autoPlay)
        XCTAssertFalse(face1.autoLoop)
        XCTAssertEqual(face1.widthPixels, 1024)
        XCTAssertEqual(face1.heightPixels, 768)
        XCTAssertEqual(face1.controls, .standard)
        XCTAssertTrue(face1.whitelistEnabled)
        XCTAssertEqual(face1.whitelist, ["https://*.example.com/*", "cdn.example.org"])

        let face3 = snapshot.faces[1]
        XCTAssertEqual(face3.faceIndex, 3)
        XCTAssertEqual(face3.effectiveInitialUrl, "https://tv.venue.example/live")
        XCTAssertFalse(face3.autoPlay)
        XCTAssertEqual(face3.controls, .mini)
        XCTAssertFalse(face3.whitelistEnabled)
    }

    func testParseMalformedXmlReturnsNil() {
        let objectId = UUID()
        XCTAssertNil(ObjectMediaLlsdCodec.parseResponse(data: Data(), objectId: objectId))
        XCTAssertNil(ObjectMediaLlsdCodec.parseResponse(data: Data("<not-llsd>".utf8), objectId: objectId))
    }

    // MARK: - Domain Allowlist & URL Security Validation

    func testDomainMatcherSupportsExactSubdomainWildcardLeadingDotAndPaths() throws {
        let shopUrl = try XCTUnwrap(URL(string: "https://shop.example.com/store/item1"))
        let rootUrl = try XCTUnwrap(URL(string: "https://example.com/"))
        let spoofUrl = try XCTUnwrap(URL(string: "https://evil-example.com/store/item1"))

        XCTAssertTrue(SharedMediaDomainMatcher.matches(url: shopUrl, pattern: "shop.example.com"))
        XCTAssertTrue(SharedMediaDomainMatcher.matches(url: shopUrl, pattern: "*.example.com"))
        XCTAssertFalse(SharedMediaDomainMatcher.matches(url: rootUrl, pattern: "*.example.com"))
        XCTAssertTrue(SharedMediaDomainMatcher.matches(url: rootUrl, pattern: ".example.com"))
        XCTAssertTrue(SharedMediaDomainMatcher.matches(url: shopUrl, pattern: ".example.com"))
        XCTAssertFalse(SharedMediaDomainMatcher.matches(url: spoofUrl, pattern: "*.example.com"))
        XCTAssertFalse(SharedMediaDomainMatcher.matches(url: spoofUrl, pattern: ".example.com"))
        XCTAssertTrue(SharedMediaDomainMatcher.matches(url: shopUrl, pattern: "https://*.example.com/store/*"))
        XCTAssertFalse(SharedMediaDomainMatcher.matches(url: shopUrl, pattern: "http://*.example.com/store/*"))
    }

    func testUrlValidatorBlocksDisallowedSchemesCredentialsAndNonPublicHosts() {
        let prefs = SharedMediaPreferences.default

        XCTAssertFalse(
            SharedMediaUrlValidator.validate(
                "javascript:alert(1)",
                face: nil,
                endpointPolicy: .publicOnly,
                preferences: prefs
            ).isAllowed
        )
        XCTAssertFalse(
            SharedMediaUrlValidator.validate(
                "file:///etc/passwd",
                face: nil,
                endpointPolicy: .publicOnly,
                preferences: prefs
            ).isAllowed
        )
        XCTAssertFalse(
            SharedMediaUrlValidator.validate(
                "https://user:secret@example.com/page",
                face: nil,
                endpointPolicy: .publicOnly,
                preferences: prefs
            ).isAllowed
        )
        XCTAssertFalse(
            SharedMediaUrlValidator.validate(
                "http://example.com/insecure",
                face: nil,
                endpointPolicy: .publicOnly,
                preferences: prefs
            ).isAllowed
        )
        XCTAssertFalse(
            SharedMediaUrlValidator.validate(
                "https://127.0.0.1/admin",
                face: nil,
                endpointPolicy: .publicOnly,
                preferences: prefs
            ).isAllowed
        )
        XCTAssertTrue(
            SharedMediaUrlValidator.validate(
                "http://127.0.0.1:9000/kiosk",
                face: nil,
                endpointPolicy: .allowLocal,
                preferences: prefs
            ).isAllowed
        )
        // Remote cleartext HTTP remains blocked even when local grids are allowed
        XCTAssertFalse(
            SharedMediaUrlValidator.validate(
                "http://example.com/remote",
                face: nil,
                endpointPolicy: .allowLocal,
                preferences: prefs
            ).isAllowed
        )
    }

    func testUrlValidatorEnforcesFaceWhitelistAndUserDomainLists() {
        let face = ObjectMediaFace(
            faceIndex: 0,
            currentUrl: "https://shop.example.com/catalog",
            whitelistEnabled: true,
            whitelist: ["https://*.example.com/*"]
        )
        let allowed = SharedMediaUrlValidator.validate(
            "https://shop.example.com/catalog",
            face: face,
            endpointPolicy: .publicOnly,
            preferences: .default
        )
        XCTAssertTrue(allowed.isAllowed)

        let outsideWhitelist = SharedMediaUrlValidator.validate(
            "https://untrusted.org/redirect",
            face: face,
            endpointPolicy: .publicOnly,
            preferences: .default
        )
        XCTAssertFalse(outsideWhitelist.isAllowed)

        // Enabled empty whitelist fails closed
        let emptyWhitelistFace = ObjectMediaFace(
            faceIndex: 0,
            currentUrl: "https://shop.example.com/",
            whitelistEnabled: true,
            whitelist: []
        )
        XCTAssertFalse(
            SharedMediaUrlValidator.validate(
                "https://shop.example.com/",
                face: emptyWhitelistFace,
                endpointPolicy: .publicOnly,
                preferences: .default
            ).isAllowed
        )

        // User blocklist overrides face whitelist
        let blockedPrefs = SharedMediaPreferences(
            enabled: true,
            autoplayEnabled: false,
            allowedDomains: [],
            blockedDomains: ["shop.example.com"]
        )
        XCTAssertFalse(
            SharedMediaUrlValidator.validate(
                "https://shop.example.com/catalog",
                face: face,
                endpointPolicy: .publicOnly,
                preferences: blockedPrefs
            ).isAllowed
        )

        // User allowlist restricts when non-empty
        let allowlistPrefs = SharedMediaPreferences(
            enabled: true,
            autoplayEnabled: false,
            allowedDomains: ["trusted.example.org"],
            blockedDomains: []
        )
        XCTAssertFalse(
            SharedMediaUrlValidator.validate(
                "https://shop.example.com/catalog",
                face: face,
                endpointPolicy: .publicOnly,
                preferences: allowlistPrefs
            ).isAllowed
        )

        // Disabled Shared Media blocks all navigation
        let disabledPrefs = SharedMediaPreferences(enabled: false, autoplayEnabled: false)
        XCTAssertFalse(
            SharedMediaUrlValidator.validate(
                "https://shop.example.com/catalog",
                face: face,
                endpointPolicy: .publicOnly,
                preferences: disabledPrefs
            ).isAllowed
        )
    }

    // MARK: - SharedMediaStore & GridWebStoreRegistry Lifecycle

    @MainActor
    func testSharedMediaStoreDefaultsAndRegistryAttachDetachLifecycle() throws {
        let suiteName = "linkpoint.sharedmedia.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SharedMediaStore(
            defaults: defaults,
            osMajorVersion: 17,
            identifiedStoreAvailable: true
        )
        XCTAssertTrue(store.preferences.enabled)
        XCTAssertFalse(store.preferences.autoplayEnabled)

        let agniActions = store.attach(viewID: "view-1", gridKey: "agni", purpose: .gridContent)
        let agniId = GridWebDataStorePolicy.storeIdentifier(forGridKey: "agni")
        XCTAssertTrue(agniActions.contains(.bindIdentifiedStore(gridKey: "agni", identifier: agniId)))
        XCTAssertEqual(store.liveViewCount(forGridKey: "agni"), 1)

        let osgridActions = store.attach(viewID: "view-2", gridKey: "osgrid", purpose: .gridContent)
        let osgridId = GridWebDataStorePolicy.storeIdentifier(forGridKey: "osgrid")
        XCTAssertNotEqual(agniId, osgridId)
        XCTAssertTrue(osgridActions.contains(.bindIdentifiedStore(gridKey: "osgrid", identifier: osgridId)))

        // Background flushes cookies without clearing storage
        let bgActions = store.handleSceneDidEnterBackground()
        XCTAssertEqual(bgActions, [.flushCookies(gridKey: "agni"), .flushCookies(gridKey: "osgrid")])

        // Memory warning drops only memory cache
        let memActions = store.handleMemoryWarning()
        XCTAssertEqual(memActions, [.dropMemoryCache(gridKey: "agni"), .dropMemoryCache(gridKey: "osgrid")])

        // Clearing a grid with a live view defers store deletion until detach
        let clearActions = store.clearGrid("agni")
        XCTAssertTrue(clearActions.contains(.deferDelete(gridKey: "agni")))
        XCTAssertTrue(store.isPendingDeletion("agni"))

        let detachActions = store.detach(viewID: "view-1")
        XCTAssertEqual(detachActions, [.deleteStore(gridKey: "agni", identifier: agniId)])
        XCTAssertFalse(store.isPendingDeletion("agni"))
        XCTAssertEqual(store.liveViewCount(forGridKey: "agni"), 0)
    }

    @MainActor
    func testPreIos17FailsClosedToNonPersistentStore() throws {
        let suiteName = "linkpoint.sharedmedia.ephemeral.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SharedMediaStore(
            defaults: defaults,
            osMajorVersion: 16,
            identifiedStoreAvailable: false
        )
        let actions = store.attach(viewID: "view-legacy", gridKey: "agni", purpose: .gridContent)
        XCTAssertTrue(actions.contains(.bindNonPersistent(gridKey: "agni")))
    }

    // MARK: - HUD Overlay Dismissal & Blocking Policy

    func testHudOverlayStateSharedMediaDismissalAndMinimapPolicy() {
        var state = HudOverlayState()
        state = state.openPick()
        state = state.setSharedMediaTarget(present: true)

        XCTAssertTrue(state.hasSharedMediaTarget)
        XCTAssertEqual(state.topOverlay, .sharedMedia)

        var surfaces = ModalOverlaySurfaces()
        surfaces.sharedMediaTarget = state.hasSharedMediaTarget
        XCTAssertTrue(surfaces.anyBlocking)

        let expanded = WorldHudSlotArchitecture.anySheetOrPickExpanded(
            camControlsExpanded: false,
            activeToolPresent: false,
            pickPresent: false,
            sharedMediaPresent: state.hasSharedMediaTarget
        )
        XCTAssertTrue(expanded)
        XCTAssertFalse(
            WorldHudSlotArchitecture.showMinimap(
                zenMode: false,
                anySheetOrPickExpanded: expanded
            )
        )

        // First Escape dismisses sharedMedia before selectedPick
        state = state.dismissTopOverlay()
        XCTAssertFalse(state.hasSharedMediaTarget)
        XCTAssertTrue(state.hasSelectedPick)
        XCTAssertEqual(state.topOverlay, .selectedPick)

        // Zen mode resets sharedMedia and all overlays
        state = state.setSharedMediaTarget(present: true).resetForZenMode()
        XCTAssertFalse(state.hasSharedMediaTarget)
        XCTAssertFalse(state.anyTransientOverlayOpen)
    }
}

final class SharedMediaTouchNoticePolicyTests: XCTestCase {
    func testKnownDistanceIsShown() {
        XCTAssertEqual(
            SharedMediaTouchNoticePolicy.notice(maxDistanceMeters: 2.5),
            "Touch is blocked by RLVa beyond 2.5 m."
        )
        XCTAssertEqual(
            SharedMediaTouchNoticePolicy.notice(maxDistanceMeters: 0),
            "Touch is blocked by RLVa beyond 0.0 m."
        )
    }

    func testUnknownDistanceIsNeverZero() {
        let unknown = "Touch is blocked by RLVa at this distance."
        XCTAssertEqual(
            SharedMediaTouchNoticePolicy.notice(maxDistanceMeters: nil),
            unknown
        )
        XCTAssertEqual(
            SharedMediaTouchNoticePolicy.notice(maxDistanceMeters: .nan),
            unknown
        )
        XCTAssertEqual(
            SharedMediaTouchNoticePolicy.notice(maxDistanceMeters: .infinity),
            unknown
        )
        XCTAssertEqual(
            SharedMediaTouchNoticePolicy.notice(maxDistanceMeters: -1),
            unknown
        )
    }

    func testNegativeZeroNormalizes() {
        XCTAssertEqual(
            SharedMediaTouchNoticePolicy.notice(maxDistanceMeters: -0.0),
            "Touch is blocked by RLVa beyond 0.0 m."
        )
    }
}

final class SharedMediaContentRuleListBuilderTests: XCTestCase {
    private struct DecodedRule {
        let urlFilter: String
        let resourceTypes: [String]
        let actionType: String
    }

    private func decodeRules(_ json: String) throws -> [DecodedRule] {
        let data = try XCTUnwrap(json.data(using: .utf8))
        let raw = try JSONSerialization.jsonObject(with: data)
        let array = try XCTUnwrap(raw as? [[String: Any]])
        return try array.map { item in
            let trigger = try XCTUnwrap(item["trigger"] as? [String: Any])
            let action = try XCTUnwrap(item["action"] as? [String: Any])
            let urlFilter = try XCTUnwrap(trigger["url-filter"] as? String)
            let resourceTypes = try XCTUnwrap(trigger["resource-type"] as? [String])
            let actionType = try XCTUnwrap(action["type"] as? String)
            return DecodedRule(
                urlFilter: urlFilter,
                resourceTypes: resourceTypes,
                actionType: actionType
            )
        }
    }

    private func assertWebKitCompatibleRules(_ rules: [DecodedRule]) throws {
        XCTAssertFalse(rules.isEmpty)
        for rule in rules {
            XCTAssertTrue(
                rule.urlFilter.utf8.allSatisfy { $0 < 128 },
                "url-filter must be ASCII-only: \(rule.urlFilter)"
            )
            XCTAssertTrue(
                rule.resourceTypes.contains("raw"),
                "Every rule must cover 'raw' subresources (fetch/XHR/WebSocket)"
            )
            XCTAssertFalse(
                hasUnescapedDisjunctionOrBrace(rule.urlFilter),
                "WebKit Content Blocker regexes must not use unescaped '|' or '{'/'}/': \(rule.urlFilter)"
            )
            XCTAssertFalse(rule.urlFilter.contains("\\d"), "Use [0-9] instead of \\d: \(rule.urlFilter)")
            XCTAssertFalse(rule.urlFilter.contains("\\w"), "Do not use \\w: \(rule.urlFilter)")
            XCTAssertFalse(rule.urlFilter.contains("\\s"), "Do not use \\s: \(rule.urlFilter)")
            XCTAssertFalse(rule.urlFilter.contains("\\b"), "Do not use \\b: \(rule.urlFilter)")
            XCTAssertFalse(rule.urlFilter.contains("(?="), "Lookahead unsupported: \(rule.urlFilter)")
            XCTAssertFalse(rule.urlFilter.contains("(?!"), "Negative lookahead unsupported: \(rule.urlFilter)")
            _ = try NSRegularExpression(pattern: rule.urlFilter, options: [.caseInsensitive])
        }
    }

    private func hasUnescapedDisjunctionOrBrace(_ pattern: String) -> Bool {
        var escaped = false
        for ch in pattern {
            if escaped {
                escaped = false
                continue
            }
            if ch == "\\" {
                escaped = true
                continue
            }
            if ch == "|" || ch == "{" || ch == "}" {
                return true
            }
        }
        return false
    }

    /// Evaluates WebKit Content Blocker `block` / `ignore-previous-rules` rules in order.
    private func isBlocked(url: String, by rules: [DecodedRule]) throws -> Bool {
        let range = NSRange(url.startIndex ..< url.endIndex, in: url)
        var blocked = false
        for rule in rules {
            let regex = try NSRegularExpression(pattern: rule.urlFilter, options: [.caseInsensitive])
            guard regex.firstMatch(in: url, options: [], range: range) != nil else {
                continue
            }
            if rule.actionType == "block" {
                blocked = true
            } else if rule.actionType == "ignore-previous-rules" {
                blocked = false
            }
        }
        return blocked
    }

    func testContentRuleListPublicOnlyBlocksCleartextAndNonPublicTargets() throws {
        let json = SharedMediaContentRuleListBuilder.buildJSON(
            face: nil,
            endpointPolicy: .publicOnly,
            preferences: .default
        )
        let rules = try decodeRules(json)
        try assertWebKitCompatibleRules(rules)

        let blockedUrls = [
            "http://example.com/pixel.png",
            "ws://example.com/socket",
            "https://localhost/api",
            "https://sub.localhost/api",
            "https://printer.local/status",
            "https://127.0.0.1/admin",
            "https://127.255.0.1:8443/internal",
            "https://[::1]/secret",
            "https://[0:0:0:0:0:0:0:1]/secret",
            "https://10.0.0.1/lan",
            "https://172.16.0.1/lan",
            "https://172.31.255.254/lan",
            "https://192.168.1.1/router",
            "https://169.254.169.254/latest/meta-data/",
            "https://[fe80::1]/link-local",
            "https://100.64.0.1/cgnat",
            "https://100.127.255.1/cgnat",
            "https://[fc00::1]/ula",
            "https://[fd12:3456::1]/ula",
            "https://0.0.0.0/unspec",
            "https://[::]/unspec",
            "https://[::ffff:127.0.0.1]/mapped",
            "https://[::ffff:7f00:1]/mapped",
        ]
        for url in blockedUrls {
            XCTAssertTrue(try isBlocked(url: url, by: rules), "Expected .publicOnly to block \(url)")
        }

        let allowedUrls = [
            "https://cdn.example.com/image.png",
            "wss://realtime.example.com/ws",
            "https://172.15.0.1/public",
            "https://172.32.0.1/public",
            "https://100.63.0.1/public",
            "https://100.128.0.1/public",
            "https://localhost.example.com/public",
            "https://127.0.0.1.example.com/public",
        ]
        for url in allowedUrls {
            XCTAssertFalse(try isBlocked(url: url, by: rules), "Expected .publicOnly to allow \(url)")
        }
    }

    func testContentRuleListAllowLocalPermitsLocalTargetsAndBlocksRemoteCleartext() throws {
        let json = SharedMediaContentRuleListBuilder.buildJSON(
            face: nil,
            endpointPolicy: .allowLocal,
            preferences: .default
        )
        let rules = try decodeRules(json)
        try assertWebKitCompatibleRules(rules)

        let allowedUrls = [
            "http://127.0.0.1:9000/kiosk",
            "http://localhost:9000/api",
            "http://192.168.1.50:9000/map",
            "https://127.0.0.1:9443/api",
            "https://cdn.example.com/asset.js",
        ]
        for url in allowedUrls {
            XCTAssertFalse(try isBlocked(url: url, by: rules), "Expected .allowLocal to allow \(url)")
        }

        let blockedUrls = [
            "http://example.com/insecure",
            "ws://example.com/socket",
        ]
        for url in blockedUrls {
            XCTAssertTrue(try isBlocked(url: url, by: rules), "Expected .allowLocal to block remote cleartext \(url)")
        }
    }

    func testContentRuleListEnforcesAllowedDomainsFaceWhitelistAndBlocklistPrecedence() throws {
        let face = ObjectMediaFace(
            faceIndex: 0,
            currentUrl: "https://shop.example.com/store/index.html",
            whitelistEnabled: true,
            whitelist: ["https://*.example.com/store/*", "cdn.example.org"]
        )
        let prefs = SharedMediaPreferences(
            enabled: true,
            autoplayEnabled: false,
            allowedDomains: [],
            blockedDomains: ["blocked.example.com", "cdn.example.org"]
        )
        let json = SharedMediaContentRuleListBuilder.buildJSON(
            face: face,
            endpointPolicy: .publicOnly,
            preferences: prefs
        )
        let rules = try decodeRules(json)
        try assertWebKitCompatibleRules(rules)

        // Default-deny precedes allowlist ignore-previous-rules, and explicit blocklist appears last.
        let firstBlockIndex = try XCTUnwrap(rules.firstIndex { $0.actionType == "block" })
        let firstAllowIndex = try XCTUnwrap(rules.firstIndex { $0.actionType == "ignore-previous-rules" })
        let lastAllowIndex = try XCTUnwrap(rules.lastIndex { $0.actionType == "ignore-previous-rules" })
        let lastBlockIndex = try XCTUnwrap(rules.lastIndex { $0.actionType == "block" })
        XCTAssertLessThan(firstBlockIndex, firstAllowIndex)
        XCTAssertLessThan(lastAllowIndex, lastBlockIndex)

        XCTAssertFalse(try isBlocked(url: "https://shop.example.com/store/app.js", by: rules))
        XCTAssertTrue(try isBlocked(url: "https://shop.example.com/other/app.js", by: rules))
        XCTAssertTrue(try isBlocked(url: "https://untrusted.example.net/tracker.js", by: rules))
        // Explicit blockedDomains always overrides face whitelist.
        XCTAssertTrue(try isBlocked(url: "https://cdn.example.org/script.js", by: rules))
        XCTAssertTrue(try isBlocked(url: "https://blocked.example.com/store/x", by: rules))

        // Wildcard face whitelist must never bypass .publicOnly SSRF blocks.
        let wildcardFace = ObjectMediaFace(
            faceIndex: 0,
            currentUrl: "https://shop.example.com/",
            whitelistEnabled: true,
            whitelist: ["*"]
        )
        let wildcardRules = try decodeRules(
            SharedMediaContentRuleListBuilder.buildJSON(
                face: wildcardFace,
                endpointPolicy: .publicOnly,
                preferences: .default
            )
        )
        XCTAssertTrue(try isBlocked(url: "http://127.0.0.1:8080/probe", by: wildcardRules))
        XCTAssertTrue(try isBlocked(url: "https://169.254.169.254/latest/meta-data/", by: wildcardRules))
        XCTAssertFalse(try isBlocked(url: "https://shop.example.com/app.js", by: wildcardRules))

        // Empty enabled whitelist fails closed.
        let emptyWhitelistFace = ObjectMediaFace(
            faceIndex: 0,
            currentUrl: "https://shop.example.com/",
            whitelistEnabled: true,
            whitelist: []
        )
        let emptyRules = try decodeRules(
            SharedMediaContentRuleListBuilder.buildJSON(
                face: emptyWhitelistFace,
                endpointPolicy: .publicOnly,
                preferences: .default
            )
        )
        XCTAssertTrue(try isBlocked(url: "https://shop.example.com/", by: emptyRules))

        // User allowedDomains restricts hosts and blockedDomains overrides allowedDomains.
        let allowPrefs = SharedMediaPreferences(
            enabled: true,
            autoplayEnabled: false,
            allowedDomains: [".example.com"],
            blockedDomains: ["ads.example.com"]
        )
        let allowRules = try decodeRules(
            SharedMediaContentRuleListBuilder.buildJSON(
                face: nil,
                endpointPolicy: .publicOnly,
                preferences: allowPrefs
            )
        )
        XCTAssertFalse(try isBlocked(url: "https://example.com/app.js", by: allowRules))
        XCTAssertFalse(try isBlocked(url: "https://cdn.example.com/app.js", by: allowRules))
        XCTAssertTrue(try isBlocked(url: "https://ads.example.com/pixel.js", by: allowRules))
        XCTAssertTrue(try isBlocked(url: "https://other.org/app.js", by: allowRules))

        // Disabled Shared Media blocks everything.
        let disabledRules = try decodeRules(
            SharedMediaContentRuleListBuilder.buildJSON(
                face: face,
                endpointPolicy: .allowLocal,
                preferences: SharedMediaPreferences(enabled: false)
            )
        )
        XCTAssertTrue(try isBlocked(url: "https://shop.example.com/store/app.js", by: disabledRules))

        // Rule list identifiers change when policy inputs change.
        let idPublic = SharedMediaContentRuleListBuilder.ruleListIdentifier(
            face: face,
            endpointPolicy: .publicOnly,
            preferences: prefs
        )
        let idLocal = SharedMediaContentRuleListBuilder.ruleListIdentifier(
            face: face,
            endpointPolicy: .allowLocal,
            preferences: prefs
        )
        let idDefaultPrefs = SharedMediaContentRuleListBuilder.ruleListIdentifier(
            face: face,
            endpointPolicy: .publicOnly,
            preferences: .default
        )
        XCTAssertNotEqual(idPublic, idLocal)
        XCTAssertNotEqual(idPublic, idDefaultPrefs)
    }
}

#if canImport(WebKit)
    @MainActor
    final class SharedMediaWebKitContentRuleListTests: XCTestCase {
        private final class NavigationCompletionDelegate: NSObject, WKNavigationDelegate {
            var onFinish: (() -> Void)?

            func webView(_: WKWebView, didFinish _: WKNavigation!) {
                onFinish?()
                onFinish = nil
            }
        }

        private func compileRuleList(
            identifier: String,
            encodedRuleList: String
        ) async throws -> WKContentRuleList {
            try await withCheckedThrowingContinuation { continuation in
                WKContentRuleListStore.default().compileContentRuleList(
                    forIdentifier: identifier,
                    encodedContentRuleList: encodedRuleList
                ) { ruleList, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let ruleList {
                        continuation.resume(returning: ruleList)
                    } else {
                        continuation.resume(
                            throwing: NSError(
                                domain: "SharedMediaWebKitContentRuleListTests",
                                code: 1,
                                userInfo: [NSLocalizedDescriptionKey: "compileContentRuleList returned nil"]
                            )
                        )
                    }
                }
            }
        }

        private func removeRuleList(identifier: String) async {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                WKContentRuleListStore.default().removeContentRuleList(forIdentifier: identifier) { _ in
                    continuation.resume()
                }
            }
        }

        func testWebKitCompilesContentRuleListAndBlocksLocalAndBlockedSubresources() async throws {
            let prefs = SharedMediaPreferences(
                enabled: true,
                autoplayEnabled: false,
                allowedDomains: [],
                blockedDomains: ["blocked.example.test"]
            )
            let json = SharedMediaContentRuleListBuilder.buildJSON(
                face: nil,
                endpointPolicy: .publicOnly,
                preferences: prefs
            )
            let identifier = "linkpoint.sharedmedia.test.\(UUID().uuidString.lowercased())"
            let compiled = try await compileRuleList(identifier: identifier, encodedRuleList: json)
            defer {
                Task { @MainActor in
                    await self.removeRuleList(identifier: identifier)
                }
            }

            // Also verify .allowLocal + allowedDomains + ObjectMediaFace.whitelist compiles cleanly.
            let localFace = ObjectMediaFace(
                faceIndex: 0,
                currentUrl: "http://127.0.0.1:9000/",
                whitelistEnabled: true,
                whitelist: ["127.0.0.1:9000", "https://*.example.com/store/*"]
            )
            let localPrefs = SharedMediaPreferences(
                enabled: true,
                autoplayEnabled: false,
                allowedDomains: ["127.0.0.1:9000", ".example.com"],
                blockedDomains: ["ads.example.com"]
            )
            let localIdentifier = "linkpoint.sharedmedia.test.local.\(UUID().uuidString.lowercased())"
            _ = try await compileRuleList(
                identifier: localIdentifier,
                encodedRuleList: SharedMediaContentRuleListBuilder.buildJSON(
                    face: localFace,
                    endpointPolicy: .allowLocal,
                    preferences: localPrefs
                )
            )
            await removeRuleList(identifier: localIdentifier)

            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = WKWebsiteDataStore.nonPersistent()
            configuration.userContentController.add(compiled)

            let webView = WKWebView(frame: .zero, configuration: configuration)
            let delegate = NavigationCompletionDelegate()
            webView.navigationDelegate = delegate

            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                delegate.onFinish = {
                    continuation.resume()
                }
                webView.loadHTMLString(
                    "<!doctype html><html><body>ok</body></html>",
                    baseURL: URL(string: "https://media.example.com/")
                )
            }

            let loopbackBlocked = try await webView.callAsyncJavaScript(
                """
                try {
                    await fetch('http://127.0.0.1:1/probe');
                    return false;
                } catch (e) {
                    return true;
                }
                """,
                contentWorld: .page
            ) as? Bool
            XCTAssertEqual(loopbackBlocked, true)

            let domainBlocked = try await webView.callAsyncJavaScript(
                """
                try {
                    await fetch('https://blocked.example.test/pixel');
                    return false;
                } catch (e) {
                    return true;
                }
                """,
                contentWorld: .page
            ) as? Bool
            XCTAssertEqual(domainBlocked, true)
        }
    }
#endif

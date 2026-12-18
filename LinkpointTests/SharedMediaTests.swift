// Linkpoint for iOS — Unit tests for ObjectMedia LLSD parsing, Shared Media URL
// & domain allowlist validation, GridWebStoreRegistry lifecycle via SharedMediaStore,
// and HudOverlayState / ModalOverlaySurfaces / WorldHudSlotArchitecturePolicy wiring.

import Foundation
import XCTest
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

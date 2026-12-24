import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SlurlAndMinimapTests: XCTestCase {
    // MARK: - SLurl Parser (Mirror Cycle 74 / docs/SLURL-IOS.md)

    func testMinimapAccessibilityStringsLocalized() {
        // Session 1519: MinimapView's verbatim VoiceOver /
        // summary strings resolve through the catalog.
        let en = Locale(identifier: "en")
        XCTAssertEqual(
            L10n.Shell.Minimap.rotateWaitingHeading.localized(in: en),
            "Waiting for camera heading — showing north-up."
        )
        XCTAssertEqual(
            L10n.Shell.Minimap.leaderTag.localized(in: en), "LEADER"
        )
        XCTAssertEqual(
            L10n.Shell.Minimap.markerDistanceA11y.formatted(
                in: en,
                values: ["distance": "42", "bearing": "90",
                         "direction": "E"]
            ),
            "42 metres away, 90 degrees E"
        )
        XCTAssertEqual(
            L10n.Shell.Minimap.canvasSpanA11y.formatted(
                in: en,
                values: ["span": "256", "orientation": "north-up"]
            ),
            "span 256 metres, north-up"
        )
        XCTAssertEqual(
            L10n.Shell.Minimap.nearestMarkerA11y.formatted(
                in: en, values: ["label": "Ada"]
            ),
            "nearest marker: Ada"
        )
        for key in [L10n.Shell.Minimap.rotateA11y,
                    L10n.Shell.Minimap.rangeRingsA11y,
                    L10n.Shell.Minimap.offMapClampedA11y,
                    L10n.Shell.Minimap.cameraLookingA11y] {
            XCTAssertTrue(L10n.Shell.Minimap.allKeys.contains(key))
            XCTAssertFalse(key.localized(in: en).isEmpty)
        }
    }

    func testMinimapModelLabelsLocalized() {
        // Session 1520: zoom / kind / ring model labels
        // resolve through the catalog.
        let en = Locale(identifier: "en")
        XCTAssertEqual(MinimapZoom.close.localizedLabel(in: en), "CLOSE")
        XCTAssertEqual(MinimapZoom.medium.localizedLabel(in: en), "MEDIUM")
        XCTAssertEqual(MinimapZoom.far.localizedLabel(in: en), "FAR")
        // Session 1551: marker(_:name:) is a local helper inside
        // testMinimapShownamesGate1485, not in scope here; build the
        // markers directly with the same field values.
        XCTAssertEqual(
            MinimapMarker(
                id: "m", name: "Ada", kind: .friend,
                x: 10, y: 10, z: 20,
                distanceMetres: 12.4, bearingDegrees: 90,
                altitudeMark: .none, isLeader: false,
                pingType: nil
            ).localizedKindWord(in: en),
            "FRIEND"
        )
        XCTAssertEqual(
            MinimapMarker(
                id: "m", name: nil, kind: .waypointFlag,
                x: 10, y: 10, z: 20,
                distanceMetres: 12.4, bearingDegrees: 90,
                altitudeMark: .none, isLeader: false,
                pingType: nil
            ).localizedKindWord(in: en),
            "WAYPOINT"
        )
        XCTAssertEqual(
            MinimapRangeRing(label: "Whisper", rangeMetres: 10)
                .localizedLabel(in: en),
            "Whisper"
        )
        XCTAssertEqual(
            MinimapRangeRing(label: "Shout", rangeMetres: 100)
                .localizedLabel(in: en),
            "Shout"
        )
        XCTAssertEqual(
            MinimapRangeRing(label: "Custom", rangeMetres: 42)
                .localizedLabel(in: en),
            "Custom"
        )
        for key in [L10n.Shell.Minimap.zoomClose,
                    L10n.Shell.Minimap.kindYou,
                    L10n.Shell.Minimap.ringChat] {
            XCTAssertTrue(L10n.Shell.Minimap.allKeys.contains(key))
            XCTAssertFalse(key.localized(in: en).isEmpty)
        }
    }

    func testSlurlParseSecondLifeAndLegacySchemes() {
        let dest = SlurlParser.parseUrl("secondlife://Welcome%20Hub/100/200/35")
        XCTAssertEqual(
            dest,
            SlurlDestination(region: "Welcome Hub", x: 100, y: 200, z: 35, gridHost: nil)
        )

        let legacy = SlurlParser.parseUrl("sl://St.%20Martin%27s/64/32/28")
        XCTAssertEqual(
            legacy,
            SlurlDestination(region: "St. Martin's", x: 64, y: 32, z: 28, gridHost: nil)
        )
    }

    func testSlurlParseAppTeleportWorldmapWebAndHop() {
        let appTeleport = SlurlParser.parseUrl("secondlife:///app/teleport/Sandbox%20Cordova/42/88/30")
        XCTAssertEqual(
            appTeleport,
            SlurlDestination(region: "Sandbox Cordova", x: 42, y: 88, z: 30, gridHost: nil)
        )

        let appWorldmap = SlurlParser.parseUrl("secondlife:///app/worldmap/Ahern/10/20/25")
        XCTAssertEqual(
            appWorldmap,
            SlurlDestination(region: "Ahern", x: 10, y: 20, z: 25, gridHost: nil)
        )

        let mapsWeb = SlurlParser.parseUrl("https://maps.secondlife.com/secondlife/Bay%20City%20-%20Morton/128/64/25?title=Bay#frag")
        XCTAssertEqual(
            mapsWeb?.region,
            "Bay City - Morton"
        )
        XCTAssertEqual(mapsWeb?.x, 128)
        XCTAssertEqual(mapsWeb?.y, 64)
        XCTAssertEqual(mapsWeb?.z, 25)
        XCTAssertNil(mapsWeb?.gridHost)

        let agniHost = SlurlParser.parseUrl("secondlife://util.agni.lindenlab.com/secondlife/Ahern/128/128/30")
        XCTAssertEqual(SlurlParser.matchKnownGridKey(agniHost?.gridHost), "agni")
        let aditiHost = SlurlParser.parseUrl("secondlife://util.aditi.lindenlab.com/secondlife/Morris/64/64/25")
        XCTAssertEqual(SlurlParser.matchKnownGridKey(aditiHost?.gridHost), "aditi")

        let hop = SlurlParser.parseUrl("hop://grid.osgrid.org:8002/Wright%20Plaza/128/128/24")
        XCTAssertEqual(
            hop,
            SlurlDestination(
                region: "Wright Plaza",
                x: 128,
                y: 128,
                z: 24,
                gridHost: "grid.osgrid.org:8002"
            )
        )
        XCTAssertEqual(SlurlParser.matchKnownGridKey(hop?.gridHost), "osgrid")
    }

    func testSlurlMatchKnownGridKeyExactSuffixAndSpoofRejections() {
        // Legitimate exact domains and subdomains (including case variations, ports, and trailing DNS root dot).
        XCTAssertEqual(SlurlParser.matchKnownGridKey("osgrid.org"), "osgrid")
        XCTAssertEqual(SlurlParser.matchKnownGridKey("GRID.OSGRID.ORG:8002"), "osgrid")
        XCTAssertEqual(SlurlParser.matchKnownGridKey("grid.osgrid.org."), "osgrid")
        XCTAssertEqual(SlurlParser.matchKnownGridKey("kitely.com"), "kitely")
        XCTAssertEqual(SlurlParser.matchKnownGridKey("grid.kitely.com:8002"), "kitely")
        XCTAssertEqual(SlurlParser.matchKnownGridKey("aditi.lindenlab.com"), "aditi")
        XCTAssertEqual(SlurlParser.matchKnownGridKey("util.aditi.lindenlab.com"), "aditi")
        XCTAssertEqual(SlurlParser.matchKnownGridKey("UTIL.ADITI.LINDENLAB.COM:443"), "aditi")
        XCTAssertEqual(SlurlParser.matchKnownGridKey("util.aditi.lindenlab.com."), "aditi")
        XCTAssertEqual(SlurlParser.matchKnownGridKey("agni.lindenlab.com"), "agni")
        XCTAssertEqual(SlurlParser.matchKnownGridKey("util.agni.lindenlab.com"), "agni")
        XCTAssertEqual(SlurlParser.matchKnownGridKey("secondlife.com"), "agni")
        XCTAssertEqual(SlurlParser.matchKnownGridKey("maps.secondlife.com"), "agni")

        // Spoofed hosts containing known domain substrings must not match.
        XCTAssertNil(SlurlParser.matchKnownGridKey("aditi.lindenlab.com.example.invalid"))
        XCTAssertNil(SlurlParser.matchKnownGridKey("not-aditi.lindenlab.com"))
        XCTAssertNil(SlurlParser.matchKnownGridKey("agni.lindenlab.com.example.invalid"))
        XCTAssertNil(SlurlParser.matchKnownGridKey("not-agni.lindenlab.com"))
        XCTAssertNil(SlurlParser.matchKnownGridKey("fake-secondlife.com"))
        XCTAssertNil(SlurlParser.matchKnownGridKey("secondlife.com.example.invalid"))
        XCTAssertNil(SlurlParser.matchKnownGridKey("osgrid.org.example.invalid"))
        XCTAssertNil(SlurlParser.matchKnownGridKey("not-kitely.com"))

        // End-to-end spoofed SLurl / hop URL checks.
        let spoofedHop = SlurlParser.parseUrl("hop://aditi.lindenlab.com.example.invalid/Ahern/128/128/30")
        XCTAssertEqual(spoofedHop?.gridHost, "aditi.lindenlab.com.example.invalid")
        XCTAssertNil(SlurlParser.matchKnownGridKey(spoofedHop?.gridHost))

        let spoofedViewer = SlurlParser.parseUrl("secondlife://agni.lindenlab.com.example.invalid/secondlife/Ahern/128/128/30")
        XCTAssertEqual(spoofedViewer?.gridHost, "agni.lindenlab.com.example.invalid")
        XCTAssertNil(SlurlParser.matchKnownGridKey(spoofedViewer?.gridHost))

        // Malformed or empty hosts must return nil.
        XCTAssertNil(SlurlParser.matchKnownGridKey(nil))
        XCTAssertNil(SlurlParser.matchKnownGridKey(""))
        XCTAssertNil(SlurlParser.matchKnownGridKey("   "))
        XCTAssertNil(SlurlParser.matchKnownGridKey(":8002"))
        XCTAssertNil(SlurlParser.matchKnownGridKey("."))
        XCTAssertNil(SlurlParser.matchKnownGridKey(".aditi.lindenlab.com"))
        XCTAssertNil(SlurlParser.matchKnownGridKey("foo..aditi.lindenlab.com"))
        XCTAssertNil(SlurlParser.matchKnownGridKey("aditi.lindenlab.com.."))
    }

    func testSlurlStrictVsLenientClampingAndRejections() {
        // Strict parseUrl rejects plain region names; lenient parse accepts them with defaults.
        XCTAssertNil(SlurlParser.parseUrl("Ahern"))
        XCTAssertEqual(
            SlurlParser.parse("Ahern"),
            SlurlDestination(region: "Ahern", x: 128, y: 128, z: 30, gridHost: nil)
        )

        // Coordinate clamping (x/y 0...255, z 0...4095) and float rounding.
        let clamped = SlurlParser.parse("Welcome%20Hub/999/-5/5000")
        XCTAssertEqual(
            clamped,
            SlurlDestination(region: "Welcome Hub", x: 255, y: 0, z: 4095, gridHost: nil)
        )

        let rounded = SlurlParser.parse("Ahern/64.6/31.4/25.5")
        XCTAssertEqual(
            rounded,
            SlurlDestination(region: "Ahern", x: 65, y: 31, z: 26, gridHost: nil)
        )

        // Round-trip start location URI.
        let startUri = "uri:Kitely Welcome Center&128&64&30"
        let parsedStart = SlurlParser.parse(startUri)
        XCTAssertEqual(parsedStart?.toStartLocationUri(), startUri)
        XCTAssertEqual(SlurlParser.parse(parsedStart!.toStartLocationUri()), parsedStart)

        // Malformed / non-location / unsafe inputs must return nil.
        XCTAssertNil(SlurlParser.parseUrl("secondlife:///app/agent/00000000-0000-0000-0000-000000000000/about"))
        XCTAssertNil(SlurlParser.parseUrl("javascript:alert(1)"))
        XCTAssertNil(SlurlParser.parse("Ahern//30"))
        XCTAssertNil(SlurlParser.parse("Bad%2GRegion/128/128/30"))
        XCTAssertNil(SlurlParser.parse("Ahern/10/20/30/40"))

        // Hashable conformance: identical destinations deduplicate; differing gridHost stays distinct even with identical display label.
        let agniAhern = SlurlDestination(region: "Ahern", x: 128, y: 128, z: 30, gridHost: nil)
        let duplicateAhern = SlurlDestination(region: "Ahern", x: 128, y: 128, z: 30, gridHost: nil)
        let osgridAhern = SlurlDestination(region: "Ahern", x: 128, y: 128, z: 30, gridHost: "grid.osgrid.org:8002")
        XCTAssertEqual(agniAhern.toDisplayLabel(), osgridAhern.toDisplayLabel())
        let destSet: Set<SlurlDestination> = [agniAhern, duplicateAhern, osgridAhern]
        XCTAssertEqual(destSet.count, 2)
    }

    // MARK: - Unified SLurl Grid Resolution & Guided Onboarding

    private func makeSlurlTestDefaults(_ suffix: String) -> UserDefaults {
        let suiteName = "SlurlGridResolverTests.\(suffix).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    func testSlurlGridResolverBuiltInPrecedenceAndCustomHostPortMatching() {
        let defaults = makeSlurlTestDefaults("host-port")
        let osgridShadow = CustomGridStore.add(
            label: "Shadow OSgrid",
            loginUrl: "https://grid.osgrid.org:8002/",
            to: defaults
        )!
        let gridPort8002 = CustomGridStore.add(
            label: "MyGrid 8002",
            loginUrl: "https://grid.example.org:8002/",
            to: defaults
        )!
        let gridPort9000 = CustomGridStore.add(
            label: "MyGrid 9000",
            loginUrl: "https://grid.example.org:9000/",
            to: defaults
        )!
        let gridDefaultPort = CustomGridStore.add(
            label: "Default TLS Grid",
            loginUrl: "https://tls.example.org/login",
            to: defaults
        )!

        // Unspecified host resolves as `.unspecified`.
        XCTAssertEqual(SlurlGridResolver.resolve(gridHost: nil, in: defaults), .unspecified)
        XCTAssertEqual(SlurlGridResolver.resolve(gridHost: "   ", in: defaults), .unspecified)

        // Built-in domains take precedence over persisted custom grids.
        XCTAssertNotNil(osgridShadow.key)
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "grid.osgrid.org:8002", in: defaults),
            .builtIn(gridKey: "osgrid")
        )
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "util.aditi.lindenlab.com", in: defaults),
            .builtIn(gridKey: "aditi")
        )

        // Exact host + port match is preferred over host-only match.
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "grid.example.org:9000", in: defaults),
            .custom(gridPort9000)
        )
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "grid.example.org:8002", in: defaults),
            .custom(gridPort8002)
        )

        // Explicit :443 matches an HTTPS custom grid without an explicit port.
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "tls.example.org:443", in: defaults),
            .custom(gridDefaultPort)
        )

        // Host-only fallback matches when no exact port matches.
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "grid.example.org", in: defaults),
            .custom(gridPort8002)
        )
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "grid.example.org:7777", in: defaults),
            .custom(gridPort8002)
        )

        // Unknown host fails closed as `.unrecognized`.
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "unknown.opensim.invalid:8002", in: defaults),
            .unrecognized(host: "unknown.opensim.invalid:8002")
        )
    }

    func testSlurlGridResolverNormalizesCaseTrailingDotsAndIpv6Brackets() {
        let defaults = makeSlurlTestDefaults("normalization")
        let dottedGrid = CustomGridStore.add(
            label: "Dotted Grid",
            loginUrl: "https://GRID.OPENSIM.EXAMPLE.:8002/",
            to: defaults
        )!
        let ipv6Grid8002 = CustomGridStore.add(
            label: "IPv6 Grid 8002",
            loginUrl: "https://[2001:db8::1]:8002/",
            to: defaults
        )!
        let ipv6Grid9000 = CustomGridStore.add(
            label: "IPv6 Grid 9000",
            loginUrl: "https://[2001:DB8::1]:9000/",
            to: defaults
        )!

        // Case and trailing DNS root dot normalization.
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "grid.opensim.example:8002", in: defaults),
            .custom(dottedGrid)
        )
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "GRID.OPENSIM.EXAMPLE.:8002", in: defaults),
            .custom(dottedGrid)
        )
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "grid.opensim.example.", in: defaults),
            .custom(dottedGrid)
        )

        // IPv6 bracket and case normalization with exact port preference and host-only fallback.
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "[2001:DB8::1]:9000", in: defaults),
            .custom(ipv6Grid9000)
        )
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "[2001:db8::1]:8002", in: defaults),
            .custom(ipv6Grid8002)
        )
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "[2001:DB8::1]", in: defaults),
            .custom(ipv6Grid8002)
        )
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "2001:db8::1", in: defaults),
            .custom(ipv6Grid8002)
        )

        // Malformed hosts must never match.
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "grid..opensim.example:8002", in: defaults),
            .unrecognized(host: "grid..opensim.example:8002")
        )
        XCTAssertEqual(
            SlurlGridResolver.resolve(gridHost: "grid.opensim.example..:8002", in: defaults),
            .unrecognized(host: "grid.opensim.example..:8002")
        )
    }

    func testSlurlGridResolverPrefillUsesHttpsAndEditableInputRoundTrips() {
        let hostPrefill = SlurlGridResolver.prefillCustomGrid(forHost: "GRID.NEWOPENSIM.ORG.:8002")
        XCTAssertEqual(
            hostPrefill,
            SlurlCustomGridPrefill(
                label: "grid.newopensim.org",
                loginUrl: "https://grid.newopensim.org:8002/"
            )
        )
        XCTAssertTrue(
            LoginTransportSecurity.validateLoginURL(
                hostPrefill?.loginUrl ?? "",
                gridKey: CustomGridStore.legacyCustomKey,
                allowInsecureHTTP: false
            ).isAllowed
        )

        let ipv6Prefill = SlurlGridResolver.prefillCustomGrid(forHost: "[2001:DB8::42]:8002")
        XCTAssertEqual(
            ipv6Prefill,
            SlurlCustomGridPrefill(
                label: "2001:db8::42",
                loginUrl: "https://[2001:db8::42]:8002/"
            )
        )

        let hopDest = SlurlParser.parseUrl("hop://grid.newopensim.org:8002/Welcome%20Plaza/128/64/25")!
        let editable = SlurlGridResolver.editableInput(for: hopDest)
        XCTAssertEqual(editable, "hop://grid.newopensim.org:8002/Welcome%20Plaza/128/64/25")
        XCTAssertEqual(SlurlParser.parse(editable), hopDest)

        let plainDest = SlurlDestination(region: "Ahern", x: 100, y: 120, z: 30, gridHost: nil)
        XCTAssertEqual(SlurlGridResolver.editableInput(for: plainDest), "Ahern/100/120/30")
    }

    @MainActor
    func testSessionLifecycleStoreExternalSlurlSavedCustomAndFailClosedUnrecognized() {
        let defaults = makeSlurlTestDefaults("lifecycle")
        let savedGrid = CustomGridStore.add(
            label: "Metropolis Grid",
            loginUrl: "https://metro.opensim.example:8002/",
            to: defaults
        )!

        defaults.set("agni", forKey: SessionLifecycleStore.Prefs.gridKey)
        defaults.set("home", forKey: SessionLifecycleStore.Prefs.startLocation)

        let store = SessionLifecycleStore(defaults: defaults)
        XCTAssertEqual(store.lastGridKey, "agni")
        XCTAssertEqual(store.startLocation, "home")

        // 1. Unrecognized hop:// host fails closed: prior gridKey and startLocation stay untouched.
        let unknownHandled = store.handleExternalSlurl(
            "hop://unregistered.opensim.example:8002/Unknown%20Hub/64/96/25"
        )
        XCTAssertTrue(unknownHandled)
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.gridKey), "agni")
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.startLocation), "home")
        XCTAssertEqual(store.lastGridKey, "agni")
        XCTAssertEqual(store.startLocation, "home")
        XCTAssertEqual(
            store.pendingLoginDestination,
            SlurlDestination(
                region: "Unknown Hub",
                x: 64,
                y: 96,
                z: 25,
                gridHost: "unregistered.opensim.example:8002"
            )
        )
        XCTAssertEqual(
            store.pendingLoginGridResolution,
            .unrecognized(host: "unregistered.opensim.example:8002")
        )

        store.consumePendingLoginDestination()
        XCTAssertNil(store.pendingLoginDestination)
        XCTAssertNil(store.pendingLoginGridResolution)

        // 2. Saved custom-grid hop:// persists both the custom grid key and the start location URI.
        let customHandled = store.handleExternalSlurl(
            "hop://METRO.OPENSIM.EXAMPLE.:8002/Welcome%20Plaza/128/64/30"
        )
        XCTAssertTrue(customHandled)
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.gridKey), savedGrid.key)
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.customGridUrl), savedGrid.loginUrl)
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.customGridLabel), savedGrid.label)
        XCTAssertEqual(
            defaults.string(forKey: SessionLifecycleStore.Prefs.startLocation),
            "uri:Welcome Plaza&128&64&30"
        )
        XCTAssertEqual(store.lastGridKey, savedGrid.key)
        XCTAssertEqual(store.startLocation, "uri:Welcome Plaza&128&64&30")
        XCTAssertEqual(store.pendingLoginGridResolution, .custom(savedGrid))

        // 3. Built-in hop:// persists built-in grid key and clears custom grid URL/label.
        let builtInHandled = store.handleExternalSlurl(
            "hop://grid.osgrid.org:8002/Wright%20Plaza/128/128/24"
        )
        XCTAssertTrue(builtInHandled)
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.gridKey), "osgrid")
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.customGridUrl), "")
        XCTAssertEqual(
            defaults.string(forKey: SessionLifecycleStore.Prefs.startLocation),
            "uri:Wright Plaza&128&128&24"
        )
        XCTAssertEqual(store.lastGridKey, "osgrid")
        XCTAssertEqual(store.pendingLoginGridResolution, .builtIn(gridKey: "osgrid"))
    }

    // MARK: - Minimap Geometry & Waypoint Store (U-79 / docs/MINIMAP-IOS.md)

    func testMinimapNorthUpProjectionAndEdgeClamping() {
        // T1: avatar at (128,128), canvas 200 px, span 256 -> marker (192,64) => dx +64, dy -64 => (150, 150).
        let pt = MinimapGeometry.point(offsetDx: 64, offsetDy: -64, spanMetres: 256, canvasSize: 200)
        XCTAssertEqual(pt.x, 150, accuracy: 1e-6)
        XCTAssertEqual(pt.y, 150, accuracy: 1e-6)

        // T3: span 64, marker 100 m east -> clamped at (200, 100); 20 m east -> (162.5, 100) unclamped.
        let clamped = MinimapGeometry.clampedPoint(offsetDx: 100, offsetDy: 0, spanMetres: 64, canvasSize: 200)
        XCTAssertTrue(clamped.clamped)
        XCTAssertEqual(clamped.x, 200, accuracy: 1e-6)
        XCTAssertEqual(clamped.y, 100, accuracy: 1e-6)

        let inside = MinimapGeometry.clampedPoint(offsetDx: 20, offsetDy: 0, spanMetres: 64, canvasSize: 200)
        XCTAssertFalse(inside.clamped)
        XCTAssertEqual(inside.x, 162.5, accuracy: 1e-6)
        XCTAssertEqual(inside.y, 100, accuracy: 1e-6)
    }

    func testMinimapBearingsDirectionWordsAndUnsignedRegionHandles() {
        // T4: (128,128) -> (200,200): distance ~ 101.823 m, bearing 45 deg NE; due-west = 270 deg W.
        let dist = MinimapGeometry.distanceMetres(dx: 72, dy: 72)
        XCTAssertEqual(dist, 101.823376, accuracy: 1e-4)
        let bearing = MinimapGeometry.bearingDegrees(dx: 72, dy: 72)
        XCTAssertEqual(bearing, 45, accuracy: 1e-6)
        XCTAssertEqual(MinimapGeometry.directionWord(bearingDegrees: bearing), "NE")

        let west = MinimapGeometry.bearingDegrees(dx: -50, dy: 0)
        XCTAssertEqual(west, 270, accuracy: 1e-6)
        XCTAssertEqual(MinimapGeometry.directionWord(bearingDegrees: west), "W")

        // Negative bearings must normalize safely without out-of-bounds traps.
        XCTAssertEqual(MinimapGeometry.directionWord(bearingDegrees: -90), "W")
        XCTAssertEqual(MinimapGeometry.directionWord(bearingDegrees: -45), "NW")
        XCTAssertEqual(MinimapGeometry.directionWord(bearingDegrees: -0.1), "N")

        // T6: block (1000, 1000) -> 1099511628032000; also verify high-bit handles (gridX >= 8388608).
        let handle = MinimapGeometry.regionHandle(gridX: 1000, gridY: 1000)
        XCTAssertEqual(handle, 1_099_511_628_032_000)
        let grid = MinimapGeometry.regionGridXY(handle: handle)
        XCTAssertEqual(grid.x, 1000)
        XCTAssertEqual(grid.y, 1000)

        let highBitHandle = Int64(bitPattern: (UInt64(9_000_000 * 256) << 32) | UInt64(1000 * 256))
        let highGrid = MinimapGeometry.regionGridXY(handle: highBitHandle)
        XCTAssertEqual(highGrid.x, 9_000_000)
        XCTAssertEqual(highGrid.y, 1000)
    }

    func testMinimapArrivalAltitudeAndWaypointSerialization() {
        let handle = MinimapGeometry.regionHandle(gridX: 1000, gridY: 1000)
        let wp = MinimapWaypoint(
            regionHandle: handle,
            regionName: "Ahern",
            x: 130,
            y: 131,
            z: 25,
            source: .mapTap,
            sender: nil,
            pingType: nil,
            createdAtMs: 1_700_000_000_000
        )

        // T7: 3.61 m (< 4 m) -> arrived; 5 m -> not arrived.
        XCTAssertTrue(
            MinimapGeometry.hasArrived(
                selfPosition: (x: 128, y: 128, z: 25),
                waypoint: wp,
                currentHandle: handle
            )
        )
        XCTAssertFalse(
            MinimapGeometry.hasArrived(
                selfPosition: (x: 125, y: 131, z: 25),
                waypoint: wp,
                currentHandle: handle
            )
        )

        XCTAssertEqual(MinimapGeometry.altitudeMark(dz: 12), .above)
        XCTAssertEqual(MinimapGeometry.altitudeMark(dz: -15), .below)
        XCTAssertEqual(MinimapGeometry.altitudeMark(dz: 5), .none)

        let serialized = WaypointStore.serialize(wp)
        XCTAssertTrue(serialized.hasPrefix(WaypointStore.formatHeader))
        XCTAssertEqual(WaypointStore.parse(serialized), wp)
    }

    func testWaypointAltitudeBoundsOnParseConstructAndDecode() throws {
        let handle = MinimapGeometry.regionHandle(gridX: 1000, gridY: 1000)
        func fileText(z: String) -> String {
            """
            \(WaypointStore.formatHeader)
            handle=\(handle)
            region=Ahern
            x=130.0
            y=131.0
            z=\(z)
            source=map-tap
            created=1700000000000
            """
        }
        // Corrupt altitudes reject the whole record, like x/y:
        // Double("inf") and Double("nan") parse successfully.
        for bad in ["inf", "-inf", "nan", "1e30", "-1", "4096"] {
            XCTAssertNil(WaypointStore.parse(fileText(z: bad)), "z=\(bad)")
        }
        XCTAssertEqual(WaypointStore.parse(fileText(z: "4095.0"))?.z, 4095)
        XCTAssertEqual(WaypointStore.parse(fileText(z: "25.0"))?.z, 25)

        // Construction normalizes unclamped chat-link / map-tap
        // input instead of carrying it to Int(_:) label traps.
        let extreme = MinimapWaypoint(
            regionHandle: handle,
            regionName: "Ahern",
            x: .infinity,
            y: .nan,
            z: 1e30,
            source: .chatLink,
            sender: nil,
            pingType: nil,
            createdAtMs: 1_700_000_000_000
        )
        XCTAssertEqual(extreme.x, 256)
        XCTAssertEqual(extreme.y, 0)
        XCTAssertEqual(extreme.z, 4095)

        // Decoded waypoints rebuild through the same clamp.
        let json = """
        {"regionHandle":\(handle),"regionName":"Ahern","x":1e30,"y":-5,\
        "z":1e30,"source":"mapTap","createdAtMs":1700000000000}
        """
        let decoded = try JSONDecoder().decode(
            MinimapWaypoint.self, from: Data(json.utf8)
        )
        XCTAssertEqual(decoded.x, 256)
        XCTAssertEqual(decoded.y, 0)
        XCTAssertEqual(decoded.z, 4095)
        XCTAssertNil(decoded.sender)
        XCTAssertNil(decoded.pingType)
    }

    func testMinimapMarkerAndSnapshotEquatable() {
        let handle = MinimapGeometry.regionHandle(gridX: 1000, gridY: 1000)
        let markerA = MinimapMarker(
            id: "00000000-0000-0000-0000-000000000001",
            name: "Alice",
            kind: .friend,
            x: 130, y: 140, z: 25,
            distanceMetres: 12.0,
            bearingDegrees: 45.0,
            altitudeMark: .none,
            isLeader: false,
            pingType: nil
        )
        let markerACopy = markerA
        var markerB = markerA
        markerB.x = 131
        XCTAssertEqual(markerA, markerACopy)
        XCTAssertNotEqual(markerA, markerB)

        let wp = MinimapWaypoint(
            regionHandle: handle,
            regionName: "Ahern",
            x: 130, y: 131, z: 25,
            source: .mapTap,
            sender: nil,
            pingType: nil,
            createdAtMs: 1_700_000_000_000
        )

        let snap1 = MinimapSnapshot(
            regionName: "Ahern",
            regionHandle: handle,
            selfPosition: (x: 128, y: 128, z: 25),
            markers: [markerA],
            waypoint: wp,
            isVectorGrid: false,
            cameraYawRadians: 0.5
        )
        let snap2 = MinimapSnapshot(
            regionName: "Ahern",
            regionHandle: handle,
            selfPosition: (x: 128, y: 128, z: 25),
            markers: [markerACopy],
            waypoint: wp,
            isVectorGrid: false,
            cameraYawRadians: 0.5
        )
        XCTAssertEqual(snap1, snap2)

        var snapMovedSelf = snap1
        snapMovedSelf.selfPosition = (x: 129, y: 128, z: 25)
        XCTAssertNotEqual(snap1, snapMovedSelf)

        var snapNilSelf = snap1
        snapNilSelf.selfPosition = nil
        XCTAssertNotEqual(snap1, snapNilSelf)

        var snapNilSelf2 = snap1
        snapNilSelf2.selfPosition = nil
        XCTAssertEqual(snapNilSelf, snapNilSelf2)

        var snapMovedMarker = snap1
        snapMovedMarker.markers = [markerB]
        XCTAssertNotEqual(snap1, snapMovedMarker)

        var snapYawChanged = snap1
        snapYawChanged.cameraYawRadians = 1.0
        XCTAssertNotEqual(snap1, snapYawChanged)
    }

    func testMinimapParseClampedCoordinate() {
        XCTAssertEqual(MinimapGeometry.parseClampedCoordinate("128"), 128)
        XCTAssertEqual(MinimapGeometry.parseClampedCoordinate("  64.5  "), 64.5)
        XCTAssertEqual(MinimapGeometry.parseClampedCoordinate("0"), 0)
        XCTAssertEqual(MinimapGeometry.parseClampedCoordinate("256"), 256)
        XCTAssertEqual(MinimapGeometry.parseClampedCoordinate("-12.5"), 0)
        XCTAssertEqual(MinimapGeometry.parseClampedCoordinate("300"), 256)
        XCTAssertNil(MinimapGeometry.parseClampedCoordinate(""))
        XCTAssertNil(MinimapGeometry.parseClampedCoordinate("   "))
        XCTAssertNil(MinimapGeometry.parseClampedCoordinate("abc"))
        XCTAssertNil(MinimapGeometry.parseClampedCoordinate("nan"))
        XCTAssertNil(MinimapGeometry.parseClampedCoordinate("inf"))
    }

    func testMinimapRotatedProjectionAndEdgeClamping() {
        // Heading 90° (facing East): a marker 64 m East is straight up; 64 m South is straight right; 64 m North is straight left.
        let eastAhead = MinimapGeometry.point(
            offsetDx: 64, offsetDy: 0, spanMetres: 256, canvasSize: 200, headingDegrees: 90
        )
        XCTAssertEqual(eastAhead.x, 100, accuracy: 1e-6)
        XCTAssertEqual(eastAhead.y, 50, accuracy: 1e-6)

        let southRight = MinimapGeometry.point(
            offsetDx: 0, offsetDy: -64, spanMetres: 256, canvasSize: 200, headingDegrees: 90
        )
        XCTAssertEqual(southRight.x, 150, accuracy: 1e-6)
        XCTAssertEqual(southRight.y, 100, accuracy: 1e-6)

        let northLeft = MinimapGeometry.point(
            offsetDx: 0, offsetDy: 64, spanMetres: 256, canvasSize: 200, headingDegrees: 90
        )
        XCTAssertEqual(northLeft.x, 50, accuracy: 1e-6)
        XCTAssertEqual(northLeft.y, 100, accuracy: 1e-6)

        // Rotated edge clamping: heading 90° (facing East), marker 100 m East clamps to top of edge circle (100, 0).
        let clampedEast = MinimapGeometry.clampedPoint(
            offsetDx: 100, offsetDy: 0, spanMetres: 64, canvasSize: 200, headingDegrees: 90
        )
        XCTAssertTrue(clampedEast.clamped)
        XCTAssertEqual(clampedEast.x, 100, accuracy: 1e-6)
        XCTAssertEqual(clampedEast.y, 0, accuracy: 1e-6)

        // Unclamped marker 20 m East while facing South (180°) appears to the left at (37.5, 100).
        let eastWhenFacingSouth = MinimapGeometry.clampedPoint(
            offsetDx: 20, offsetDy: 0, spanMetres: 64, canvasSize: 200, headingDegrees: 180
        )
        XCTAssertFalse(eastWhenFacingSouth.clamped)
        XCTAssertEqual(eastWhenFacingSouth.x, 37.5, accuracy: 1e-6)
        XCTAssertEqual(eastWhenFacingSouth.y, 100, accuracy: 1e-6)
    }

    func testMinimapInverseTapToRegionCoordinates() {
        let selfPos = (x: 128.0, y: 128.0)

        // North-up round-trip.
        let projectedNorthUp = MinimapGeometry.point(
            offsetDx: 32, offsetDy: -16, spanMetres: 128, canvasSize: 200, headingDegrees: 0
        )
        let invertedNorthUp = MinimapGeometry.regionCoordinates(
            forCanvasPoint: projectedNorthUp,
            selfPosition: selfPos,
            spanMetres: 128,
            canvasSize: 200,
            headingDegrees: 0
        )
        XCTAssertEqual(invertedNorthUp.x, 160, accuracy: 1e-6)
        XCTAssertEqual(invertedNorthUp.y, 112, accuracy: 1e-6)

        // Rotated (heading 90° = facing East): tapping straight up 20 m maps to (148, 128).
        let tappedAheadEast = MinimapGeometry.regionCoordinates(
            forCanvasPoint: (x: 64, y: 44),
            selfPosition: selfPos,
            spanMetres: 128,
            canvasSize: 128,
            headingDegrees: 90
        )
        XCTAssertEqual(tappedAheadEast.x, 148, accuracy: 1e-6)
        XCTAssertEqual(tappedAheadEast.y, 128, accuracy: 1e-6)

        // Arbitrary heading (37°) round-trip.
        let projectedArbitrary = MinimapGeometry.point(
            offsetDx: -25, offsetDy: 40, spanMetres: 128, canvasSize: 256, headingDegrees: 37
        )
        let invertedArbitrary = MinimapGeometry.regionCoordinates(
            forCanvasPoint: projectedArbitrary,
            selfPosition: selfPos,
            spanMetres: 128,
            canvasSize: 256,
            headingDegrees: 37
        )
        XCTAssertEqual(invertedArbitrary.x, 103, accuracy: 1e-5)
        XCTAssertEqual(invertedArbitrary.y, 168, accuracy: 1e-5)

        // Clamping near region boundary (0...256).
        let clampedOutOfBounds = MinimapGeometry.regionCoordinates(
            forCanvasPoint: (x: 200, y: 0),
            selfPosition: (x: 250, y: 250),
            spanMetres: 128,
            canvasSize: 200,
            headingDegrees: 0
        )
        XCTAssertEqual(clampedOutOfBounds.x, 256, accuracy: 1e-6)
        XCTAssertEqual(clampedOutOfBounds.y, 256, accuracy: 1e-6)
    }

    func testMinimapCameraYawDerivationFromCameraState() {
        let identity = CameraQuat(x: 0, y: 0, z: 0, w: 1)

        // Looking North (+y): yaw = 0, bearing = 0°.
        let northCam = CameraStateValue(
            position: CameraVec3(x: 128, y: 128, z: 25),
            rotation: identity,
            focus: CameraVec3(x: 128, y: 138, z: 25),
            fovRadians: 1.047,
            mode: .thirdPerson
        )
        let northYaw = MinimapGeometry.cameraYawRadians(from: northCam)
        XCTAssertNotNil(northYaw)
        XCTAssertEqual(Double(northYaw!), 0, accuracy: 1e-5)
        XCTAssertEqual(MinimapGeometry.cameraBearingDegrees(yawRadians: northYaw!), 0, accuracy: 1e-4)

        // Looking East (+x): yaw = -pi/2, bearing = 90°.
        let eastCam = CameraStateValue(
            position: CameraVec3(x: 128, y: 128, z: 25),
            rotation: identity,
            focus: CameraVec3(x: 138, y: 128, z: 25),
            fovRadians: 1.047,
            mode: .orbit
        )
        let eastYaw = MinimapGeometry.cameraYawRadians(from: eastCam)
        XCTAssertNotNil(eastYaw)
        XCTAssertEqual(Double(eastYaw!), -Double.pi / 2, accuracy: 1e-5)
        XCTAssertEqual(MinimapGeometry.cameraBearingDegrees(yawRadians: eastYaw!), 90, accuracy: 1e-4)

        // Looking West (-x): yaw = +pi/2, bearing = 270°.
        let westCam = CameraStateValue(
            position: CameraVec3(x: 128, y: 128, z: 25),
            rotation: identity,
            focus: CameraVec3(x: 118, y: 128, z: 25),
            fovRadians: 1.047,
            mode: .mouselook
        )
        let westYaw = MinimapGeometry.cameraYawRadians(from: westCam)
        XCTAssertNotNil(westYaw)
        XCTAssertEqual(MinimapGeometry.cameraBearingDegrees(yawRadians: westYaw!), 270, accuracy: 1e-4)

        // Looking straight down (hypot(dx, dy) < 1e-4): returns nil.
        let straightDownCam = CameraStateValue(
            position: CameraVec3(x: 128, y: 128, z: 50),
            rotation: identity,
            focus: CameraVec3(x: 128, y: 128, z: 20),
            fovRadians: 1.047,
            mode: .flycam
        )
        XCTAssertNil(MinimapGeometry.cameraYawRadians(from: straightDownCam))
    }

    func testMinimapShownamesGate1485() {
        func marker(
            _ kind: MinimapMarkerKind, name: String?
        ) -> MinimapMarker {
            MinimapMarker(
                id: "m", name: name, kind: kind,
                x: 10, y: 10, z: 20,
                distanceMetres: 12.4, bearingDegrees: 90,
                altitudeMark: .none, isLeader: false,
                pingType: kind == .pingPin ? "help" : nil
            )
        }
        // Lock off: real names everywhere.
        XCTAssertEqual(
            marker(.other, name: "Ada").displayName(
                hideResidentNames: false
            ), "Ada"
        )
        XCTAssertNil(marker(.other, name: nil).displayName(
            hideResidentNames: false
        ))
        // Lock on: residents and ping senders anonymise,
        // self and waypoint flag keep their labels.
        XCTAssertEqual(
            marker(.other, name: "Ada").displayName(
                hideResidentNames: true
            ), "Resident"
        )
        XCTAssertEqual(
            marker(.friend, name: nil).displayName(
                hideResidentNames: true
            ), "Resident"
        )
        XCTAssertEqual(
            marker(.pingPin, name: "Ada").displayName(
                hideResidentNames: true
            ), "Resident"
        )
        XCTAssertEqual(
            marker(.selfMarker, name: "Me").displayName(
                hideResidentNames: true
            ), "Me"
        )
        XCTAssertEqual(
            marker(.waypointFlag, name: "Flag").displayName(
                hideResidentNames: true
            ), "Flag"
        )
        // Rows carry the gated name, distance/kind intact.
        let row = marker(.other, name: "Ada").textModeRow(
            hideResidentNames: true
        )
        XCTAssertTrue(row?.hasPrefix(
            "Resident — 12 m away · 90° "
        ) == true)
        XCTAssertTrue(row?.hasSuffix("· RESIDENT") == true)
        XCTAssertFalse(row?.contains("Ada") == true)
        XCTAssertTrue(marker(.other, name: "Ada").textModeRow()?
            .hasPrefix("Ada —") == true)
    }

    func testMinimapComposedStringsLocalized1521() {
        let en = Locale(identifier: "en")
        let de = Locale(identifier: "de")
        let handle = MinimapGeometry.regionHandle(gridX: 1000, gridY: 1000)
        let snap = MinimapSnapshot(
            regionName: "Ahern",
            regionHandle: handle,
            selfPosition: (x: 128, y: 128, z: 25),
            markers: [],
            waypoint: MinimapWaypoint(
                regionHandle: handle,
                regionName: nil,
                x: 140, y: 128, z: 25,
                source: .mapTap,
                sender: nil,
                pingType: nil,
                createdAtMs: 1_700_000_000_000
            ),
            isVectorGrid: false
        )
        // English locale renders the shipped English exactly;
        // nil locale (existing tests) is unchanged.
        XCTAssertEqual(
            snap.statusLine(zoom: .medium, hasTiles: true, locale: en),
            "live minimap · span 128 m · north-up"
        )
        XCTAssertEqual(
            snap.waypointRowText(locale: en),
            snap.waypointRowText()
        )
        let deStatus = snap.statusLine(
            zoom: .medium, hasTiles: true, locale: de
        )
        XCTAssertTrue(deStatus.contains("Live-Minikarte"))
        XCTAssertTrue(deStatus.contains("Nord oben"))
        XCTAssertFalse(deStatus.contains("live minimap"))
        let marker = MinimapMarker(
            id: "m", name: "Ada", kind: .other,
            x: 10, y: 10, z: 20,
            distanceMetres: 12.4, bearingDegrees: 90,
            altitudeMark: .none, isLeader: true,
            pingType: nil
        )
        XCTAssertEqual(
            marker.textModeRow(locale: en), marker.textModeRow()
        )
        let deRow = marker.textModeRow(
            hideResidentNames: true, locale: de
        )
        XCTAssertTrue(deRow?.hasPrefix("Bewohner —") == true)
        XCTAssertTrue(deRow?.contains("entfernt") == true)
        XCTAssertTrue(deRow?.contains("BEWOHNER") == true)
        XCTAssertTrue(deRow?.contains("LEITER") == true)
        XCTAssertFalse(deRow?.contains("Ada") == true)
        XCTAssertEqual(
            marker.displayName(hideResidentNames: true, locale: de),
            "Bewohner"
        )
    }

    func testRadarSummaryLocalized1522() {
        let en = Locale(identifier: "en")
        let de = Locale(identifier: "de")
        let friendId = UUID()
        let blockedId = UUID()
        let avatars = [
            RadarAvatar(
                x: 138, y: 128, z: 25, distance: 10, id: friendId
            ),
            RadarAvatar(
                x: 128, y: 148, z: 25, distance: 20, id: blockedId
            ),
        ]
        let selfPos = (x: 128.0, y: 128.0, z: 25.0)
        // English locale renders the shipped English exactly;
        // nil locale (existing tests) is unchanged.
        let enSummary = RadarAccessibility.summarizeRadar(
            avatars: avatars, selfPosition: selfPos,
            friendIds: [friendId], mutedIds: [blockedId],
            locale: en
        )
        XCTAssertEqual(
            enSummary,
            RadarAccessibility.summarizeRadar(
                avatars: avatars, selfPosition: selfPos,
                friendIds: [friendId], mutedIds: [blockedId]
            )
        )
        XCTAssertEqual(
            enSummary,
            "Region radar: 2 avatars nearby, nearest 10 meters "
                + "East, 1 friend, 1 blocked"
        )
        let deSummary = RadarAccessibility.summarizeRadar(
            avatars: avatars, selfPosition: selfPos,
            friendIds: [friendId], mutedIds: [blockedId],
            locale: de
        )
        XCTAssertTrue(deSummary.hasPrefix("Regionsradar:"))
        XCTAssertTrue(deSummary.contains("Osten"))
        XCTAssertTrue(deSummary.contains("1 Freund"))
        XCTAssertTrue(deSummary.contains("1 blockiert"))
        XCTAssertFalse(deSummary.contains("Region radar"))
        XCTAssertEqual(
            RadarAccessibility.summarizeRadar(
                avatars: [], selfPosition: nil, locale: en
            ),
            RadarAccessibility.emptySummary
        )
        XCTAssertEqual(
            RadarAccessibility.compassBearing(
                dx: 0, dy: 1, locale: de
            ),
            "Norden"
        )
        XCTAssertEqual(
            RadarMarkerKind.friend.shapeName(in: de), "Raute"
        )
        XCTAssertEqual(
            RadarMarkerKind.blocked.spokenName(in: de), "Blockiert"
        )
        XCTAssertEqual(
            RadarMarkerKind.resident.shapeName(in: nil), "Circle"
        )
    }

    func testLogoCrystalDescriptionsLocalized1523() {
        let en = Locale(identifier: "en")
        let de = Locale(identifier: "de")
        // English locale renders the shipped English exactly;
        // nil locale (existing callers) is unchanged.
        XCTAssertEqual(
            LinkpointLogoSpec.defaultContentDescription(in: en),
            LinkpointLogoSpec.defaultContentDescription
        )
        XCTAssertEqual(
            LinkpointLogoSpec.defaultFullContentDescription(in: nil),
            "Linkpoint, SecondLife Communicator"
        )
        XCTAssertEqual(
            LinkpointLogoSpec.resolveContentDescription(
                variant: .full,
                contentDescription: LinkpointLogoSpec.defaultContentDescription
            ),
            "Linkpoint, SecondLife Communicator"
        )
        XCTAssertNil(
            LinkpointLogoSpec.resolveContentDescription(
                variant: .full, contentDescription: nil, locale: de
            )
        )
        // German: default upgrades to the localized Full form,
        // the mark variant speaks the localized default, and
        // custom descriptions pass through untouched.
        XCTAssertEqual(
            LinkpointLogoSpec.resolveContentDescription(
                variant: .full,
                contentDescription: LinkpointLogoSpec.defaultContentDescription,
                locale: de
            ),
            "Linkpoint, SecondLife-Communicator"
        )
        XCTAssertEqual(
            LinkpointLogoSpec.resolveContentDescription(
                variant: .mark,
                contentDescription: LinkpointLogoSpec.defaultContentDescription,
                locale: de
            ),
            "Linkpoint-Logo"
        )
        XCTAssertEqual(
            LinkpointLogoSpec.resolveContentDescription(
                variant: .full,
                contentDescription: "Custom label", locale: de
            ),
            "Custom label"
        )
        XCTAssertEqual(
            CrystalLoaderDefaults.defaultContentDescription(in: de),
            "Wird geladen"
        )
        XCTAssertEqual(
            CrystalLoaderDefaults.defaultContentDescription(in: nil),
            "Loading"
        )
        XCTAssertEqual(
            LinkpointCrystalDefaults
                .defaultContentDescription(in: de),
            "Linkpoint-Kristall-Logo"
        )
        XCTAssertEqual(
            TeleportCrystalHeroDefaults
                .defaultContentDescription(in: en),
            "Teleport transition progress"
        )
    }

    func testMinimapDistanceLabelsLocalized1524() {
        let en = Locale(identifier: "en")
        let de = Locale(identifier: "de")
        let ru = Locale(identifier: "ru")
        let ar = Locale(identifier: "ar")
        let zh = Locale(identifier: "zh-Hans")
        // Nil locale (existing callers) keeps shipped English;
        // English and Latin-m locales render the same label.
        XCTAssertEqual(MinimapDistanceLabel.text(metres: 12.6), "13 m")
        XCTAssertEqual(
            MinimapDistanceLabel.text(metres: 12.4, locale: en), "12 m"
        )
        XCTAssertEqual(
            MinimapDistanceLabel.text(metres: 12.4, locale: de), "12 m"
        )
        // Locales whose metre symbol differs speak it.
        XCTAssertEqual(
            MinimapDistanceLabel.text(metres: 12.4, locale: ru),
            "12 \u{043C}"
        )
        XCTAssertEqual(
            MinimapDistanceLabel.text(metres: 12.4, locale: ar),
            "12 \u{0645}"
        )
        XCTAssertEqual(
            MinimapDistanceLabel.text(metres: 12.4, locale: zh),
            "12 \u{7C73}"
        )
        XCTAssertEqual(
            MinimapDistanceLabel.waypointFlagLabel(
                distanceMetres: 12.4, bearingDegrees: 44.6
            ),
            "12 m \u{00B7} 45\u{00B0}"
        )
        XCTAssertEqual(
            MinimapDistanceLabel.waypointFlagLabel(
                distanceMetres: 12.4, bearingDegrees: 44.6,
                locale: ru
            ),
            "12 \u{043C} \u{00B7} 45\u{00B0}"
        )
    }

    func testMinimapStatusLineAndWaypointSlurlDestination() {
        let handle = MinimapGeometry.regionHandle(gridX: 1000, gridY: 1000)
        let otherHandle = MinimapGeometry.regionHandle(gridX: 1001, gridY: 1000)

        let vectorSnap = MinimapSnapshot(
            regionName: "Wright Plaza",
            regionHandle: handle,
            selfPosition: (x: 128, y: 128, z: 25),
            markers: [],
            waypoint: nil,
            isVectorGrid: true
        )
        XCTAssertEqual(
            vectorSnap.statusLine(zoom: .medium),
            "live minimap · span 128 m · north-up · vector grid — no map tiles on this grid"
        )
        XCTAssertEqual(
            vectorSnap.statusLine(zoom: .close, rotated: true),
            "live minimap · span 64 m · rotated · vector grid — no map tiles on this grid"
        )

        let tileSnap = MinimapSnapshot(
            regionName: "Ahern",
            regionHandle: handle,
            selfPosition: (x: 128, y: 128, z: 25),
            markers: [],
            waypoint: nil,
            isVectorGrid: false
        )
        XCTAssertEqual(
            tileSnap.statusLine(zoom: .far, rotated: false),
            "live minimap · span 256 m · north-up · tile image not fetched yet"
        )
        XCTAssertEqual(
            tileSnap.statusLine(zoom: .far, rotated: true),
            "live minimap · span 256 m · rotated · tile image not fetched yet"
        )

        // Same-region waypoint without regionName falls back to current region and clamps coordinates.
        let sameRegionWp = MinimapWaypoint(
            regionHandle: handle,
            regionName: nil,
            x: 256.4,
            y: -2.0,
            z: 5000.0,
            source: .mapTap,
            sender: nil,
            pingType: nil,
            createdAtMs: 1_700_000_000_000
        )
        XCTAssertEqual(
            sameRegionWp.slurlDestination(currentRegionName: "Ahern", currentRegionHandle: handle),
            SlurlDestination(region: "Ahern", x: 255, y: 0, z: 4095)
        )

        // Cross-region waypoint lacking regionName must return nil (never teleport to current region).
        let crossRegionNamelessWp = MinimapWaypoint(
            regionHandle: otherHandle,
            regionName: nil,
            x: 128,
            y: 128,
            z: 30,
            source: .chatLink,
            sender: nil,
            pingType: nil,
            createdAtMs: 1_700_000_000_000
        )
        XCTAssertNil(
            crossRegionNamelessWp.slurlDestination(currentRegionName: "Ahern", currentRegionHandle: handle)
        )
    }

    // MARK: - Live ParcelOverlay (4m grid bitmask, edge extraction, projection & cache)

    func testParcelOverlayBitmaskDecoding() {
        let publicCell = MinimapParcelCellFlags(rawByte: 0x00)
        XCTAssertEqual(publicCell.ownership, .publicLand)
        XCTAssertFalse(publicCell.hasHiddenAvatars)
        XCTAssertFalse(publicCell.hasCollision)
        XCTAssertFalse(publicCell.hasWestLine)
        XCTAssertFalse(publicCell.hasSouthLine)
        XCTAssertFalse(publicCell.isForSaleOrAuction)

        let ownedBorder = MinimapParcelCellFlags(
            rawByte: MinimapParcelOwnership.owned.rawValue
                | MinimapParcelOverlayBitmask.westLine
                | MinimapParcelOverlayBitmask.southLine
        )
        XCTAssertEqual(ownedBorder.ownership, .owned)
        XCTAssertTrue(ownedBorder.hasWestLine)
        XCTAssertTrue(ownedBorder.hasSouthLine)
        XCTAssertFalse(ownedBorder.hasCollision)

        let groupRestricted = MinimapParcelCellFlags(
            rawByte: MinimapParcelOwnership.groupOwned.rawValue
                | MinimapParcelOverlayBitmask.collision
                | MinimapParcelOverlayBitmask.hiddenAvatars
        )
        XCTAssertEqual(groupRestricted.ownership, .groupOwned)
        XCTAssertTrue(groupRestricted.hasCollision)
        XCTAssertTrue(groupRestricted.hasHiddenAvatars)
        XCTAssertFalse(groupRestricted.isForSaleOrAuction)

        let forSaleCell = MinimapParcelCellFlags(
            rawByte: MinimapParcelOwnership.forSale.rawValue | MinimapParcelOverlayBitmask.southLine
        )
        XCTAssertEqual(forSaleCell.ownership, .forSale)
        XCTAssertTrue(forSaleCell.isForSaleOrAuction)
        XCTAssertTrue(forSaleCell.hasSouthLine)

        let auctionCell = MinimapParcelCellFlags(
            rawByte: MinimapParcelOwnership.auction.rawValue | MinimapParcelOverlayBitmask.westLine
        )
        XCTAssertEqual(auctionCell.ownership, .auction)
        XCTAssertTrue(auctionCell.isForSaleOrAuction)
        XCTAssertTrue(auctionCell.hasWestLine)

        let selfCell = MinimapParcelCellFlags(rawByte: MinimapParcelOwnership.selfOwned.rawValue)
        XCTAssertEqual(selfCell.ownership, .selfOwned)
    }

    func testParcelOverlayMultiChunkReassembly() {
        let handle = MinimapGeometry.regionHandle(gridX: 1000, gridY: 1000)
        var chunk0 = [UInt8](repeating: 0, count: MinimapParcelOverlay.standardChunkSize)
        var chunk1 = [UInt8](repeating: 0, count: MinimapParcelOverlay.standardChunkSize)
        var chunk2 = [UInt8](repeating: 0, count: MinimapParcelOverlay.standardChunkSize)
        var chunk3 = [UInt8](repeating: 0, count: MinimapParcelOverlay.standardChunkSize)

        // Row 0, col 3 (in chunk 0): south + west line
        chunk0[3] = MinimapParcelOwnership.owned.rawValue
            | MinimapParcelOverlayBitmask.southLine
            | MinimapParcelOverlayBitmask.westLine
        // Row 16, col 5 (in chunk 1, offset 5): for sale
        chunk1[5] = MinimapParcelOwnership.forSale.rawValue
        // Row 32, col 7 (in chunk 2, offset 7): auction
        chunk2[7] = MinimapParcelOwnership.auction.rawValue
        // Row 48, col 9 (in chunk 3, offset 9): ban-line collision
        chunk3[9] = MinimapParcelOwnership.groupOwned.rawValue | MinimapParcelOverlayBitmask.collision

        // Deliver out of order and include an invalid negative chunk that must be ignored.
        let overlay = MinimapParcelOverlay.reassemble(
            regionHandle: handle,
            chunks: [
                (sequenceId: -1, data: [0xFF]),
                (sequenceId: 3, data: chunk3),
                (sequenceId: 0, data: chunk0),
                (sequenceId: 2, data: chunk2),
                (sequenceId: 1, data: chunk1),
                (sequenceId: 9, data: chunk0),
            ],
            revision: 4
        )
        XCTAssertNotNil(overlay)
        XCTAssertEqual(overlay?.gridWidth, 64)
        XCTAssertEqual(overlay?.gridHeight, 64)
        XCTAssertEqual(overlay?.cells.count, 4096)
        XCTAssertEqual(overlay?.cellFlags(col: 3, row: 0)?.hasSouthLine, true)
        XCTAssertEqual(overlay?.cellFlags(col: 3, row: 0)?.hasWestLine, true)
        XCTAssertEqual(overlay?.cellFlags(col: 5, row: 16)?.ownership, .forSale)
        XCTAssertEqual(overlay?.cellFlags(col: 7, row: 32)?.ownership, .auction)
        XCTAssertEqual(overlay?.cellFlags(col: 9, row: 48)?.hasCollision, true)
        XCTAssertNil(overlay?.cellFlags(col: 64, row: 0))
    }

    func testParcelOverlayEdgeExtractionAndCellRunMerging() {
        let handle = MinimapGeometry.regionHandle(gridX: 1001, gridY: 1002)
        var cells = [UInt8](repeating: 0, count: 64 * 64)

        // Contiguous south border on row 10, cols 4...6 (x = 16...28, y = 40)
        for col in 4 ... 6 {
            cells[10 * 64 + col] |= MinimapParcelOverlayBitmask.southLine
        }
        // Contiguous west border on col 4, rows 10...12 (x = 16, y = 40...52)
        for row in 10 ... 12 {
            cells[row * 64 + 4] |= MinimapParcelOverlayBitmask.westLine
        }
        // Contiguous for-sale cells on row 20, cols 10...11 (x = 40...48, y = 80...84)
        cells[20 * 64 + 10] = MinimapParcelOwnership.forSale.rawValue
        cells[20 * 64 + 11] = MinimapParcelOwnership.forSale.rawValue
        // Auction cell on row 21, col 10 (x = 40...44, y = 84...88)
        cells[21 * 64 + 10] = MinimapParcelOwnership.auction.rawValue
        // Restricted/ban-line cells on row 30, cols 2...3 (x = 8...16, y = 120...124)
        cells[30 * 64 + 2] = MinimapParcelOverlayBitmask.collision
        cells[30 * 64 + 3] = MinimapParcelOverlayBitmask.collision

        let overlay = MinimapParcelOverlay(
            regionHandle: handle,
            gridWidth: 64,
            gridHeight: 64,
            cellSizeMetres: 4.0,
            cells: cells,
            revision: 1
        )
        let geometry = MinimapParcelOverlayGeometry.extract(from: overlay)
        XCTAssertNotNil(geometry)
        XCTAssertEqual(
            geometry?.borderSegments,
            [
                MinimapParcelLineSegment(startX: 16, startY: 40, endX: 28, endY: 40),
                MinimapParcelLineSegment(startX: 16, startY: 40, endX: 16, endY: 52),
            ]
        )
        XCTAssertEqual(
            geometry?.forSaleCells,
            [MinimapParcelCellRect(minX: 40, minY: 80, maxX: 48, maxY: 84)]
        )
        XCTAssertEqual(
            geometry?.auctionCells,
            [MinimapParcelCellRect(minX: 40, minY: 84, maxX: 44, maxY: 88)]
        )
        XCTAssertEqual(
            geometry?.restrictedCells,
            [MinimapParcelCellRect(minX: 8, minY: 120, maxX: 16, maxY: 124)]
        )
    }

    func testParcelOverlayProjectionAcrossZoomLevelsAndRotation() {
        let selfPos = (x: 128.0, y: 128.0)
        let canvasSize = 256.0
        let segment = MinimapParcelLineSegment(startX: 128, startY: 160, endX: 160, endY: 160)

        // North-up across all three zoom levels (CLOSE=64m, MEDIUM=128m, FAR=256m).
        for zoom in [MinimapZoom.close, .medium, .far] {
            let scale = canvasSize / zoom.spanMetres
            let projected = MinimapGeometry.projectSegment(
                segment,
                selfPosition: selfPos,
                spanMetres: zoom.spanMetres,
                canvasSize: canvasSize,
                headingDegrees: 0
            )
            XCTAssertEqual(projected.start.x, 128.0, accuracy: 0.001)
            XCTAssertEqual(projected.start.y, 128.0 - 32.0 * scale, accuracy: 0.001)
            XCTAssertEqual(projected.end.x, 128.0 + 32.0 * scale, accuracy: 0.001)
            XCTAssertEqual(projected.end.y, 128.0 - 32.0 * scale, accuracy: 0.001)
        }

        // Heading 90° East: North (+Y = 32m) rotates to the left (-X on screen),
        // and East (+X = 32m) rotates straight up (-Y on screen).
        let rotatedEast = MinimapGeometry.projectRegionPoint(
            x: 128.0,
            y: 160.0,
            selfPosition: selfPos,
            spanMetres: MinimapZoom.far.spanMetres,
            canvasSize: canvasSize,
            headingDegrees: 90
        )
        XCTAssertEqual(rotatedEast.x, 96.0, accuracy: 0.001)
        XCTAssertEqual(rotatedEast.y, 128.0, accuracy: 0.001)

        // Heading 180° South: North (+Y = 32m) rotates down (+Y on screen).
        let rotatedSouth = MinimapGeometry.projectRegionPoint(
            x: 128.0,
            y: 160.0,
            selfPosition: selfPos,
            spanMetres: MinimapZoom.far.spanMetres,
            canvasSize: canvasSize,
            headingDegrees: 180
        )
        XCTAssertEqual(rotatedSouth.x, 128.0, accuracy: 0.001)
        XCTAssertEqual(rotatedSouth.y, 160.0, accuracy: 0.001)
    }

    func testParcelOverlayCacheRevisionAndRegionInvalidation() {
        let handleA = MinimapGeometry.regionHandle(gridX: 1000, gridY: 1000)
        let handleB = MinimapGeometry.regionHandle(gridX: 1001, gridY: 1000)
        var cellsA = [UInt8](repeating: 0, count: 64 * 64)
        cellsA[0] = MinimapParcelOverlayBitmask.southLine
        var cellsB = [UInt8](repeating: 0, count: 64 * 64)
        cellsB[0] = MinimapParcelOwnership.forSale.rawValue

        let overlayA1 = MinimapParcelOverlay(
            regionHandle: handleA,
            gridWidth: 64,
            gridHeight: 64,
            cellSizeMetres: 4.0,
            cells: cellsA,
            revision: 1
        )
        let overlayA2 = MinimapParcelOverlay(
            regionHandle: handleA,
            gridWidth: 64,
            gridHeight: 64,
            cellSizeMetres: 4.0,
            cells: cellsA,
            revision: 2
        )
        let overlayB1 = MinimapParcelOverlay(
            regionHandle: handleB,
            gridWidth: 64,
            gridHeight: 64,
            cellSizeMetres: 4.0,
            cells: cellsB,
            revision: 1
        )

        let cache = MinimapParcelOverlayCache()
        let first = cache.geometry(for: overlayA1)
        XCTAssertNotNil(first)
        XCTAssertEqual(cache.rebuildCount, 1)

        // Repeated 1-second minimap ticks with the same revision reuse cached geometry.
        let cachedTick = cache.geometry(for: overlayA1)
        XCTAssertEqual(cachedTick, first)
        XCTAssertEqual(cache.rebuildCount, 1)

        // Revision increment rebuilds once.
        let rev2 = cache.geometry(for: overlayA2)
        XCTAssertEqual(rev2?.revision, 2)
        XCTAssertEqual(cache.rebuildCount, 2)

        // Region change invalidates and rebuilds for the new region.
        let regionB = cache.geometry(for: overlayB1)
        XCTAssertEqual(regionB?.regionHandle, handleB)
        XCTAssertEqual(regionB?.forSaleCells.count, 1)
        XCTAssertEqual(cache.rebuildCount, 3)

        // Nil clears cached geometry cleanly.
        XCTAssertNil(cache.geometry(for: nil))
    }

    func testParcelOverlayLocalizationKeys() {
        let en = Locale(identifier: "en")
        XCTAssertEqual(L10n.Shell.Minimap.propertyLines.localized(in: en), "Property lines")
        XCTAssertEqual(L10n.Shell.Minimap.parcelsForSale.localized(in: en), "Parcels for sale")
        XCTAssertEqual(L10n.Shell.Minimap.propertyLinesShownA11y.localized(in: en), "property lines shown")
        XCTAssertEqual(L10n.Shell.Minimap.parcelsForSaleShownA11y.localized(in: en), "parcels for sale shown")
        for key in [
            L10n.Shell.Minimap.propertyLines,
            L10n.Shell.Minimap.propertyLinesA11y,
            L10n.Shell.Minimap.propertyLinesShownA11y,
            L10n.Shell.Minimap.parcelsForSale,
            L10n.Shell.Minimap.parcelsForSaleA11y,
            L10n.Shell.Minimap.parcelsForSaleShownA11y,
        ] {
            XCTAssertTrue(L10n.Shell.Minimap.allKeys.contains(key))
            XCTAssertFalse(key.localized(in: en).isEmpty)
        }
    }

    @MainActor
    func testTeleportStoreParcelOverlayInvalidatesOnRegionChange() {
        let store = TeleportStore()
        let handleA = MinimapGeometry.regionHandle(gridX: 1000, gridY: 1000)
        let handleB = MinimapGeometry.regionHandle(gridX: 1001, gridY: 1000)
        var cells = [UInt8](repeating: 0, count: 64 * 64)
        cells[0] = MinimapParcelOverlayBitmask.southLine | MinimapParcelOwnership.forSale.rawValue
        let overlayA = MinimapParcelOverlay(
            regionHandle: handleA,
            gridWidth: 64,
            gridHeight: 64,
            cellSizeMetres: 4.0,
            cells: cells,
            revision: 1
        )

        store.bindSession(gridKey: "agni", name: "Resident")
        store.applyRegionInfo(
            MinimapRegionInput(
                regionName: "Ahern",
                regionHandle: handleA,
                selfPosition: (x: 128, y: 128, z: 25)
            )
        )
        store.applyParcelOverlay(overlayA)
        XCTAssertEqual(store.minimapSnapshot?.parcelOverlay, overlayA)

        // Crossing into a new region clears stale parcel overlay data immediately.
        store.applyRegionInfo(
            MinimapRegionInput(
                regionName: "Morris",
                regionHandle: handleB,
                selfPosition: (x: 10, y: 128, z: 25)
            )
        )
        XCTAssertNil(store.minimapSnapshot?.parcelOverlay)
    }
}

/// Mirror cycle 935: minimap Privacy Shield gates.
final class MinimapPrivacyShield935Tests: XCTestCase {
    private func decision(
        hideNames: Bool, hideLocation: Bool
    ) -> RlvaUiGateDecision {
        RlvaUiGateDecision(
            inventoryLocked: false,
            worldMapLocked: false,
            hideNames: hideNames,
            hideLocation: hideLocation,
            environmentLocked: false,
            lureAcceptBlocked: false,
            imReceiveBlocked: false,
            imSendBlocked: false
        )
    }

    func testShieldActiveHidesNamesAndLocation() {
        let gated = decision(hideNames: false,
                             hideLocation: false)
            .applyingPrivacyShield(active: true)
        XCTAssertTrue(gated.hideNames)
        XCTAssertTrue(gated.hideLocation)
    }

    func testShieldInactiveRestoresRlvaOnlyGates() {
        let open = decision(hideNames: false,
                            hideLocation: false)
        XCTAssertEqual(
            open.applyingPrivacyShield(active: false), open
        )
        // Shield off never un-hides an RLVa-hidden
        // location or name (Android effectiveHideLocation).
        let rlva = decision(hideNames: true,
                            hideLocation: true)
        XCTAssertEqual(
            rlva.applyingPrivacyShield(active: false), rlva
        )
        XCTAssertEqual(
            rlva.applyingPrivacyShield(active: true), rlva
        )
    }

    func testShieldGateTouchesOnlyNamesAndLocation() {
        let gated = decision(hideNames: false,
                             hideLocation: true)
            .applyingPrivacyShield(active: true)
        XCTAssertFalse(gated.inventoryLocked)
        XCTAssertFalse(gated.worldMapLocked)
        XCTAssertFalse(gated.environmentLocked)
        XCTAssertTrue(gated.emergencyControlsAvailable)
    }
}

final class MapMiniReadoutPolicyTests: XCTestCase {
    private func readout(
        hide: Bool = false
    ) -> MapMiniReadoutPolicy.Readout {
        MapMiniReadoutPolicy.readout(
            regionName: "Ahern",
            agentPosition: (x: 128.5, y: 64.4, z: 22.6),
            headingDegrees: 370,
            compassLabel: "E",
            drawDistanceMeters: 96.5,
            hideLocation: hide,
            labels: (
                region: "Region", position: "Position",
                heading: "Heading", draw: "Draw"),
            locale: Locale(identifier: "en_US"))
    }

    func testCellsVerbatim() {
        let r = readout()
        XCTAssertEqual(
            r.cells.map(\.identifier),
            ["map_mini_region", "map_mini_position",
             "map_mini_heading", "map_mini_draw"])
        XCTAssertEqual(
            r.cells.map(\.label),
            ["REGION", "POSITION", "HEADING", "DRAW"])
        XCTAssertEqual(
            r.cells.map(\.value),
            ["Ahern", "129, 64, 23", "10° E", "97 m"])
        XCTAssertEqual(r.drawMeters, 97)
        XCTAssertEqual(
            MapMiniReadoutPolicy.footerLabelKey,
            "shell.minimap.mini_footer")
    }

    func testRlvaRedactsLocationOnly() {
        let r = readout(hide: true)
        XCTAssertEqual(
            r.cells.map(\.value),
            ["—", "—", "10° E", "97 m"])
    }

    func testUnavailableAndBlank() {
        let r = MapMiniReadoutPolicy.readout(
            regionName: "  ",
            agentPosition: nil,
            headingDegrees: nil,
            compassLabel: " ",
            drawDistanceMeters: .nan,
            hideLocation: false,
            labels: (
                region: "Region", position: "Position",
                heading: "Heading", draw: "Draw"),
            locale: Locale(identifier: "en_US"))
        XCTAssertEqual(
            r.cells.map(\.value), ["—", "—", "—", "0 m"])
        XCTAssertEqual(
            MapMiniReadoutPolicy.headingText(
                headingDegrees: -90, compassLabel: nil),
            "270°")
        XCTAssertEqual(
            MapMiniReadoutPolicy.headingText(
                headingDegrees: 0, compassLabel: " "),
            "0°")
    }
}

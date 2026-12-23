import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CustomGridStoreTests: XCTestCase {
    private func makeTestDefaults(name: String = #function) -> UserDefaults {
        let suiteName = "linkpoint.test.customGrids.\(name)"
        let suite = UserDefaults(suiteName: suiteName)!
        suite.removePersistentDomain(forName: suiteName)
        return suite
    }

    // MARK: - CustomGridStore CRUD & Normalization

    func testUpsertPersistsUniqueCustomKeyAndReloads() {
        let defaults = makeTestDefaults()
        let saved = CustomGridStore.upsert(
            label: "  My OpenSim Grid  ",
            loginUrl: "  HTTPS://Grid.Example.ORG:8002/  ",
            allowInsecureHTTP: false,
            in: defaults
        )
        XCTAssertNotNil(saved)
        guard let saved else { return }
        XCTAssertTrue(CustomGridRecord.isCustomGridKey(saved.key))
        XCTAssertEqual(saved.label, "My OpenSim Grid")
        XCTAssertEqual(saved.loginUrl, "https://grid.example.org:8002/")
        XCTAssertFalse(saved.allowInsecureHTTP)

        let reloaded = CustomGridStore.load(from: defaults)
        XCTAssertEqual(reloaded, [saved])
        XCTAssertEqual(CustomGridStore.record(forKey: saved.key, in: defaults), saved)
    }

    func testUpsertDuplicateNormalizedUrlPreservesExistingKey() {
        let defaults = makeTestDefaults()
        let first = CustomGridStore.upsert(
            label: "Alpha Grid",
            loginUrl: "https://alpha.example.org:8002/",
            allowInsecureHTTP: false,
            in: defaults
        )
        let second = CustomGridStore.upsert(
            label: "Alpha Grid Renamed",
            loginUrl: "HTTPS://ALPHA.EXAMPLE.ORG:8002/",
            allowInsecureHTTP: true,
            in: defaults
        )
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        XCTAssertEqual(first?.key, second?.key)
        XCTAssertEqual(second?.label, "Alpha Grid Renamed")
        XCTAssertEqual(second?.allowInsecureHTTP, true)
        XCTAssertEqual(CustomGridStore.load(from: defaults).count, 1)
    }

    func testRemoveDeletesOnlyTargetCustomGrid() {
        let defaults = makeTestDefaults()
        let g1 = CustomGridStore.upsert(
            label: "Grid One",
            loginUrl: "https://one.example.org:8002/",
            in: defaults
        )!
        let g2 = CustomGridStore.upsert(
            label: "Grid Two",
            loginUrl: "https://two.example.org:8002/",
            in: defaults
        )!

        let remaining = CustomGridStore.remove(key: g1.key, from: defaults)
        XCTAssertEqual(remaining, [g2])
        XCTAssertNil(CustomGridStore.record(forKey: g1.key, in: defaults))
        XCTAssertEqual(CustomGridStore.record(forKey: g2.key, in: defaults), g2)
    }

    func testLoadFailsOpenOnCorruptJsonAndFiltersMalformedRecords() {
        let defaults = makeTestDefaults()
        defaults.set(Data("corrupt-json".utf8), forKey: CustomGridStore.defaultsKey)
        XCTAssertEqual(CustomGridStore.load(from: defaults), [])

        let mixed = Data("""
        [
          {"key":"custom:valid1","label":"Valid Grid","loginUrl":"https://valid.example.org/"},
          {"key":"custom:","label":"Empty Suffix","loginUrl":"https://bad1.example.org/"},
          {"key":"agni","label":"BuiltIn Key","loginUrl":"https://bad2.example.org/"},
          {"key":"custom:blank","label":"   ","loginUrl":"https://bad3.example.org/"},
          {"key":"custom:nourl","label":"No URL","loginUrl":"   "}
        ]
        """.utf8)
        defaults.set(mixed, forKey: CustomGridStore.defaultsKey)

        let loaded = CustomGridStore.load(from: defaults)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].key, "custom:valid1")
        XCTAssertFalse(loaded[0].allowInsecureHTTP)
    }

    // MARK: - Profile Persistence, Legacy Migration & Per-Grid ToS Isolation

    func testSameAvatarOnTwoCustomGridsCreatesDistinctProfilesWithIsolatedTos() {
        let defaults = makeTestDefaults()
        let gridA = CustomGridStore.upsert(
            label: "Grid Alpha",
            loginUrl: "https://alpha.example.org:8002/",
            in: defaults
        )!
        let gridB = CustomGridStore.upsert(
            label: "Grid Beta",
            loginUrl: "https://beta.example.org:8002/",
            in: defaults
        )!
        XCTAssertNotEqual(gridA.key, gridB.key)

        let profileA = LoginProfile.sanitized(
            name: "Jane Resident",
            gridKey: gridA.key,
            customUrl: gridA.loginUrl,
            start: "last",
            lastLoginMs: 100
        )
        let profileB = LoginProfile.sanitized(
            name: "Jane Resident",
            gridKey: gridB.key,
            customUrl: gridB.loginUrl,
            start: "home",
            lastLoginMs: 200
        )

        XCTAssertEqual(profileA.gridKey, gridA.key)
        XCTAssertEqual(profileA.customUrl, gridA.loginUrl)
        XCTAssertEqual(profileB.gridKey, gridB.key)
        XCTAssertEqual(profileB.customUrl, gridB.loginUrl)

        let profiles = upsertLoginProfile(upsertLoginProfile([], profileA), profileB)
        XCTAssertEqual(profiles.count, 2)
        LoginProfileStore.save(profiles, to: defaults)

        let reloaded = LoginProfileStore.load(from: defaults)
        XCTAssertEqual(reloaded.count, 2)
        XCTAssertEqual(reloaded[0].gridKey, gridB.key)
        XCTAssertEqual(reloaded[0].customUrl, gridB.loginUrl)
        XCTAssertEqual(reloaded[1].gridKey, gridA.key)
        XCTAssertEqual(reloaded[1].customUrl, gridA.loginUrl)

        // Per-grid ToS acceptance must remain isolated between the two custom grids.
        TosAcceptance.setAccepted(true, gridKey: gridA.key, defaults: defaults)
        XCTAssertTrue(TosAcceptance.isAccepted(gridKey: gridA.key, defaults: defaults))
        XCTAssertFalse(TosAcceptance.isAccepted(gridKey: gridB.key, defaults: defaults))
    }

    func testLegacyCustomProfileMigratesIntoCustomGridStoreOnLoad() {
        let defaults = makeTestDefaults()
        let legacyJson = Data("""
        [{"name":"Legacy Avatar","gridKey":"custom","customUrl":"https://legacy.opensim.example:8002/","start":"last","lastLoginMs":500}]
        """.utf8)
        defaults.set(legacyJson, forKey: LoginProfileStore.defaultsKey)

        let loaded = LoginProfileStore.load(from: defaults)
        XCTAssertEqual(loaded.count, 1)
        let migrated = loaded[0]
        XCTAssertTrue(CustomGridRecord.isCustomGridKey(migrated.gridKey))
        XCTAssertEqual(migrated.customUrl, "https://legacy.opensim.example:8002/")

        let storedGrid = CustomGridStore.record(forKey: migrated.gridKey, in: defaults)
        XCTAssertNotNil(storedGrid)
        XCTAssertEqual(storedGrid?.loginUrl, "https://legacy.opensim.example:8002/")
        XCTAssertEqual(storedGrid?.label, "legacy.opensim.example")

        let display = CustomGridStore.displayLabel(
            forProfile: migrated,
            builtInLabel: { _ in nil },
            in: defaults
        )
        XCTAssertEqual(display, "legacy.opensim.example")
    }

    // MARK: - Reconnect Fail-Closed Routing

    func testReconnectContextsRetainCustomGridUrlAndHttpConsent() {
        let grace = BackgroundGraceReconnectPolicy.InMemoryReconnectContext(
            gridKey: "custom:grid-1",
            gridLabel: "Legacy HTTP Grid",
            loginUrl: "http://opensim.example.org:8002/",
            allowInsecureHTTP: true,
            avatarName: "Jane Resident",
            startLocation: "last",
            password: "secret"
        )
        XCTAssertEqual(grace.gridKey, "custom:grid-1")
        XCTAssertEqual(grace.gridLabel, "Legacy HTTP Grid")
        XCTAssertEqual(grace.loginUrl, "http://opensim.example.org:8002/")
        XCTAssertTrue(grace.allowInsecureHTTP)

        var retained = BackgroundSessionPolicy.RetainedLogin()
        retained.recordLogin(
            gridKey: "custom:grid-1",
            name: "Jane Resident",
            secret: "secret",
            gridLabel: "Legacy HTTP Grid",
            loginUrl: "http://opensim.example.org:8002/",
            allowInsecureHTTP: true
        )
        XCTAssertEqual(retained.gridLabel, "Legacy HTTP Grid")
        XCTAssertEqual(retained.loginUrl, "http://opensim.example.org:8002/")
        XCTAssertTrue(retained.allowInsecureHTTP)

        retained.clearForLogoutOrAltSwitch()
        XCTAssertEqual(retained.loginUrl, "")
        XCTAssertFalse(retained.allowInsecureHTTP)
    }

    func testResolveReconnectTargetUsesExactCustomUrlAndFailsClosedWhenMissing() {
        let defaults = makeTestDefaults()
        let saved = CustomGridStore.upsert(
            label: "Private OpenSim",
            loginUrl: "http://private.opensim.example:8002/",
            allowInsecureHTTP: true,
            in: defaults
        )!

        // Active session reconnect resolves the exact custom URL and HTTP consent.
        let resolved = CustomGridStore.resolveReconnectTarget(
            gridKey: saved.key,
            retainedLabel: saved.label,
            retainedLoginUrl: saved.loginUrl,
            retainedAllowInsecureHTTP: true,
            builtInLookup: { key in
                key == "agni" ? ("Second Life (Main Grid - Agni)", "https://login.agni.lindenlab.com/cgi-bin/login.cgi") : nil
            },
            in: defaults
        )
        XCTAssertEqual(
            resolved,
            ReconnectGridTarget(
                key: saved.key,
                label: "Private OpenSim",
                loginUrl: "http://private.opensim.example:8002/",
                allowInsecureHTTP: true
            )
        )

        // When the custom grid is deleted and no loginUrl is retained, reconnect MUST fail closed (nil), never Agni.
        CustomGridStore.remove(key: saved.key, from: defaults)
        let failClosed = CustomGridStore.resolveReconnectTarget(
            gridKey: saved.key,
            retainedLabel: "",
            retainedLoginUrl: "",
            retainedAllowInsecureHTTP: false,
            builtInLookup: { key in
                key == "agni" ? ("Second Life (Main Grid - Agni)", "https://login.agni.lindenlab.com/cgi-bin/login.cgi") : nil
            },
            in: defaults
        )
        XCTAssertNil(failClosed)
    }

    // MARK: - Cleartext HTTP Opt-In

    func testRemoteHttpCustomGridBlocksByDefaultAndAllowsAfterPerGridOptIn() {
        let defaults = makeTestDefaults()
        let record = CustomGridStore.upsert(
            label: "Legacy HTTP Grid",
            loginUrl: "http://legacy-grid.example.org:8002/",
            allowInsecureHTTP: false,
            in: defaults
        )!

        let blocked = LoginTransportSecurity.validateLoginURL(
            record.loginUrl,
            gridKey: record.key,
            allowInsecureHTTP: record.allowInsecureHTTP
        )
        if case .rejectInsecureHTTP(let host, _) = blocked {
            XCTAssertEqual(host, "legacy-grid.example.org")
        } else {
            XCTFail("Expected .rejectInsecureHTTP for remote HTTP custom grid without opt-in, got \(blocked)")
        }

        let consented = CustomGridStore.setAllowInsecureHTTP(true, forKey: record.key, in: defaults)
        XCTAssertEqual(consented?.allowInsecureHTTP, true)

        let allowed = LoginTransportSecurity.validateLoginURL(
            record.loginUrl,
            gridKey: record.key,
            allowInsecureHTTP: consented?.allowInsecureHTTP ?? false
        )
        XCTAssertEqual(allowed, .allow)
    }

    // MARK: - Unified Grid Host Resolution & Cross-Grid Handoff

    func testResolveHostMatchesBuiltInDomains() {
        let defaults = makeTestDefaults()
        XCTAssertEqual(GridRegistry.resolveHost("maps.secondlife.com", in: defaults), .builtIn(key: "agni"))
        XCTAssertEqual(GridRegistry.resolveHost("login.aditi.lindenlab.com", in: defaults), .builtIn(key: "aditi"))
        XCTAssertEqual(GridRegistry.resolveHost("hg.osgrid.org:80", in: defaults), .builtIn(key: "osgrid"))
        XCTAssertEqual(GridRegistry.resolveHost("grid.kitely.com:8002", in: defaults), .builtIn(key: "kitely"))
    }

    func testResolveHostExactCustomMatchIsCaseInsensitiveAndStripsTrailingDot() {
        let defaults = makeTestDefaults()
        let saved = CustomGridStore.upsert(
            label: "Wolf Territories",
            loginUrl: "https://grid.wolfterritories.org:8002/",
            in: defaults
        )!

        XCTAssertEqual(
            GridRegistry.resolveHost("GRID.WOLFTERRITORIES.ORG:8002", in: defaults),
            .custom(saved)
        )
        XCTAssertEqual(
            GridRegistry.resolveHost("grid.wolfterritories.org.", in: defaults),
            .custom(saved)
        )
    }

    func testResolveHostSupportsSubdomainMatchesAndPrefersExactMatch() {
        let defaults = makeTestDefaults()
        let rootGrid = CustomGridStore.upsert(
            label: "MyGrid Main",
            loginUrl: "https://login.mygrid.example:8002/",
            in: defaults
        )!

        // Parent domain query matches saved subdomain login URL.
        XCTAssertEqual(
            GridRegistry.resolveHost("mygrid.example:8002", in: defaults),
            .custom(rootGrid)
        )

        // Subdomain query matches saved parent domain login URL.
        let parentSaved = CustomGridStore.upsert(
            label: "Parent Grid",
            loginUrl: "https://opensim.example:8002/",
            in: defaults
        )!
        XCTAssertEqual(
            GridRegistry.resolveHost("hg.opensim.example:8002", in: defaults),
            .custom(parentSaved)
        )

        // Exact host match takes precedence over subdomain match.
        let betaSaved = CustomGridStore.upsert(
            label: "Beta Subdomain Grid",
            loginUrl: "https://beta.opensim.example:8002/",
            in: defaults
        )!
        XCTAssertEqual(
            GridRegistry.resolveHost("beta.opensim.example:8002", in: defaults),
            .custom(betaSaved)
        )
    }

    func testResolveHostRespectsPortQualifiedAuthorities() {
        let defaults = makeTestDefaults()
        let port8002 = CustomGridStore.upsert(
            label: "Alpha 8002",
            loginUrl: "https://alpha.example.org:8002/",
            in: defaults
        )!
        let port9000 = CustomGridStore.upsert(
            label: "Alpha 9000",
            loginUrl: "https://alpha.example.org:9000/",
            in: defaults
        )!

        XCTAssertEqual(
            GridRegistry.resolveHost("alpha.example.org:8002", in: defaults),
            .custom(port8002)
        )
        XCTAssertEqual(
            GridRegistry.resolveHost("alpha.example.org:9000", in: defaults),
            .custom(port9000)
        )
        XCTAssertEqual(
            GridRegistry.resolveHost("alpha.example.org:8003", in: defaults),
            .unknown(host: "alpha.example.org:8003")
        )
        // Unqualified host matches both ports -> ambiguous.
        XCTAssertEqual(
            GridRegistry.resolveHost("alpha.example.org", in: defaults),
            .ambiguous([port8002, port9000])
        )
    }

    func testResolveHostReturnsAmbiguousAndUnknown() {
        let defaults = makeTestDefaults()
        let gridOne = CustomGridStore.upsert(
            label: "Login One",
            loginUrl: "https://login1.sharedgrid.example:8002/",
            in: defaults
        )!
        let gridTwo = CustomGridStore.upsert(
            label: "Login Two",
            loginUrl: "https://login2.sharedgrid.example:8002/",
            in: defaults
        )!

        XCTAssertEqual(
            GridRegistry.resolveHost("sharedgrid.example:8002", in: defaults),
            .ambiguous([gridOne, gridTwo])
        )
        XCTAssertEqual(
            GridRegistry.resolveHost("unregistered.opensim.example:8002", in: defaults),
            .unknown(host: "unregistered.opensim.example:8002")
        )
        XCTAssertEqual(
            GridRegistry.resolveHost("   ", in: defaults),
            .unknown(host: "")
        )
    }

    func testEvaluateSessionTeleportHostFailsClosedOnCrossGridMismatch() {
        let defaults = makeTestDefaults()
        let customA = CustomGridStore.upsert(
            label: "Grid A",
            loginUrl: "https://a.opensim.example:8002/",
            in: defaults
        )!
        let customB = CustomGridStore.upsert(
            label: "Grid B",
            loginUrl: "https://b.opensim.example:8002/",
            in: defaults
        )!

        // Absent gridHost targets the active grid.
        XCTAssertEqual(
            GridRegistry.evaluateSessionTeleportHost(
                nil,
                activeGridKey: "agni",
                activeGridLoginUrl: "",
                in: defaults
            ),
            .sameGrid
        )

        // Same built-in grid passes; different built-in grid fails closed.
        XCTAssertEqual(
            GridRegistry.evaluateSessionTeleportHost(
                "maps.secondlife.com",
                activeGridKey: "agni",
                activeGridLoginUrl: "",
                in: defaults
            ),
            .sameGrid
        )
        XCTAssertEqual(
            GridRegistry.evaluateSessionTeleportHost(
                "hg.osgrid.org:80",
                activeGridKey: "agni",
                activeGridLoginUrl: "",
                in: defaults
            ),
            .crossGrid(resolution: .builtIn(key: "osgrid"))
        )

        // Same custom grid passes; different custom grid fails closed.
        XCTAssertEqual(
            GridRegistry.evaluateSessionTeleportHost(
                "a.opensim.example:8002",
                activeGridKey: customA.key,
                activeGridLoginUrl: customA.loginUrl,
                in: defaults
            ),
            .sameGrid
        )
        XCTAssertEqual(
            GridRegistry.evaluateSessionTeleportHost(
                "b.opensim.example:8002",
                activeGridKey: customA.key,
                activeGridLoginUrl: customA.loginUrl,
                in: defaults
            ),
            .crossGrid(resolution: .custom(customB))
        )

        // Unknown host fails closed when it does not match active loginUrl.
        XCTAssertEqual(
            GridRegistry.evaluateSessionTeleportHost(
                "unknown.opensim.example:8002",
                activeGridKey: customA.key,
                activeGridLoginUrl: customA.loginUrl,
                in: defaults
            ),
            .crossGrid(resolution: .unknown(host: "unknown.opensim.example:8002"))
        )
    }

    @MainActor
    func testSessionLifecycleStoreExternalSlurlSelectsCustomGridAndProtectsUnknownHost() {
        let defaults = makeTestDefaults()
        let saved = CustomGridStore.upsert(
            label: "Discovery Grid",
            loginUrl: "https://grid.discovery.example:8002/",
            in: defaults
        )!

        let store = SessionLifecycleStore(defaults: defaults)
        XCTAssertEqual(store.lastGridKey, "agni")
        XCTAssertEqual(store.startLocation, "last")

        // Saved custom-grid hop:// selects the custom grid and writes startLocation.
        XCTAssertTrue(store.handleExternalSlurl("hop://grid.discovery.example:8002/Welcome%20Plaza/128/128/25"))
        XCTAssertEqual(store.lastGridKey, saved.key)
        XCTAssertEqual(store.lastCustomGridUrl, saved.loginUrl)
        XCTAssertEqual(store.lastCustomGridLabel, saved.label)
        XCTAssertEqual(store.startLocation, "uri:Welcome Plaza&128&128&25")
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.gridKey), saved.key)
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.customGridUrl), saved.loginUrl)
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.startLocation), "uri:Welcome Plaza&128&128&25")
        XCTAssertEqual(store.pendingLoginDestination?.region, "Welcome Plaza")

        // Unregistered custom-grid hop:// must NOT overwrite gridKey or startLocation.
        XCTAssertTrue(store.handleExternalSlurl("hop://unregistered.example:8002/Foreign%20Sim/64/64/30"))
        XCTAssertEqual(store.lastGridKey, saved.key)
        XCTAssertEqual(store.startLocation, "uri:Welcome Plaza&128&128&25")
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.startLocation), "uri:Welcome Plaza&128&128&25")
        XCTAssertEqual(store.pendingLoginDestination?.gridHost, "unregistered.example:8002")
        XCTAssertEqual(store.pendingLoginDestination?.region, "Foreign Sim")

        // Cross-grid handoff destination survives resetForLogout().
        let handoffDest = SlurlDestination(region: "Sandbox", x: 100, y: 100, z: 25, gridHost: "hg.osgrid.org:80")
        store.stageCrossGridLoginDestination(handoffDest)
        store.resetForLogout()
        XCTAssertEqual(store.lastGridKey, "osgrid")
        XCTAssertEqual(store.lastCustomGridUrl, "")
        XCTAssertEqual(store.startLocation, "uri:Sandbox&100&100&25")
        XCTAssertEqual(store.pendingLoginDestination, handoffDest)
    }

    // MARK: - Grid-Scoped buyCurrencyUrl Metadata

    func testCustomGridBuyCurrencyUrlPersistenceAndResolution() throws {
        let defaults = makeTestDefaults()

        // Built-in Agni maps to LindeX; OpenSim / Aditi never fall back to Second Life.
        XCTAssertEqual(
            CustomGridStore.buyCurrencyURL(forGridKey: "agni", in: defaults),
            "https://secondlife.com/my/lindex/buy.php"
        )
        XCTAssertNil(CustomGridStore.buyCurrencyURL(forGridKey: "osgrid", in: defaults))
        XCTAssertNil(CustomGridStore.buyCurrencyURL(forGridKey: "kitely", in: defaults))
        XCTAssertNil(CustomGridStore.buyCurrencyURL(forGridKey: "aditi", in: defaults))

        // Custom grid with explicit HTTPS buyCurrencyUrl persists and resolves.
        let withPortal = CustomGridStore.upsert(
            label: "Portal Grid",
            loginUrl: "https://login.portalgrid.example/",
            buyCurrencyUrl: "  https://portalgrid.example/buy-currency  ",
            in: defaults
        )!
        XCTAssertEqual(withPortal.buyCurrencyUrl, "https://portalgrid.example/buy-currency")
        XCTAssertEqual(
            CustomGridStore.buyCurrencyURL(forGridKey: withPortal.key, in: defaults),
            "https://portalgrid.example/buy-currency"
        )

        // Updating allowInsecureHTTP preserves buyCurrencyUrl.
        let updated = CustomGridStore.setAllowInsecureHTTP(true, forKey: withPortal.key, in: defaults)
        XCTAssertEqual(updated?.buyCurrencyUrl, "https://portalgrid.example/buy-currency")

        // Custom grid without buyCurrencyUrl resolves to nil (never Second Life).
        let withoutPortal = CustomGridStore.upsert(
            label: "Free OpenSim",
            loginUrl: "https://login.freegrid.example/",
            in: defaults
        )!
        XCTAssertNil(withoutPortal.buyCurrencyUrl)
        XCTAssertNil(CustomGridStore.buyCurrencyURL(forGridKey: withoutPortal.key, in: defaults))

        // Legacy persisted JSON without buyCurrencyUrl decodes cleanly as nil.
        let legacyJson = Data("""
        [{"key":"custom:legacy-1","label":"Legacy Grid","loginUrl":"https://legacy.example/","allowInsecureHTTP":false}]
        """.utf8)
        let decoded = try JSONDecoder().decode([CustomGridRecord].self, from: legacyJson)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertNil(decoded[0].buyCurrencyUrl)
        XCTAssertNil(decoded[0].gridNick)
        XCTAssertNil(decoded[0].welcomeUrl)
        XCTAssertNil(decoded[0].registerUrl)
        XCTAssertNil(decoded[0].passwordUrl)
        XCTAssertNil(decoded[0].helpUrl)
        XCTAssertNil(decoded[0].economyUrl)
    }

    // MARK: - OpenSim Gridinfo Metadata & In-Place Editing

    func testInPlaceEditByKeyPreservesKeyTosAcceptanceAndMetadata() {
        let defaults = makeTestDefaults()
        let created = CustomGridStore.upsert(
            label: "Original Grid",
            loginUrl: "https://original.opensim.example:8002/",
            allowInsecureHTTP: false,
            gridNick: "origgrid",
            welcomeUrl: "https://original.opensim.example/welcome",
            registerUrl: "https://original.opensim.example/register",
            passwordUrl: "https://original.opensim.example/password",
            helpUrl: "https://original.opensim.example/help",
            economyUrl: "https://original.opensim.example/economy",
            in: defaults
        )!
        TosAcceptance.setAccepted(true, gridKey: created.key, defaults: defaults)

        // Edit label and loginUrl in place by explicit key without re-specifying metadata.
        let edited = CustomGridStore.upsert(
            label: "Renamed Grid",
            loginUrl: "https://renamed.opensim.example:9000/",
            allowInsecureHTTP: true,
            key: created.key,
            in: defaults
        )!
        XCTAssertEqual(edited.key, created.key)
        XCTAssertEqual(edited.label, "Renamed Grid")
        XCTAssertEqual(edited.loginUrl, "https://renamed.opensim.example:9000/")
        XCTAssertTrue(edited.allowInsecureHTTP)
        XCTAssertEqual(edited.gridNick, "origgrid")
        XCTAssertEqual(edited.welcomeUrl, "https://original.opensim.example/welcome")
        XCTAssertEqual(edited.registerUrl, "https://original.opensim.example/register")
        XCTAssertEqual(edited.passwordUrl, "https://original.opensim.example/password")
        XCTAssertEqual(edited.helpUrl, "https://original.opensim.example/help")
        XCTAssertEqual(edited.economyUrl, "https://original.opensim.example/economy")
        XCTAssertEqual(CustomGridStore.load(from: defaults).count, 1)
        XCTAssertTrue(TosAcceptance.isAccepted(gridKey: edited.key, defaults: defaults))

        // Refresh metadata with preserveExistingMetadata: false replaces fields in place.
        let refreshed = CustomGridStore.upsert(
            label: "Refreshed Grid",
            loginUrl: "https://renamed.opensim.example:9000/",
            allowInsecureHTTP: true,
            gridNick: "refreshed",
            registerUrl: "https://renamed.opensim.example/signup",
            preserveExistingMetadata: false,
            key: created.key,
            in: defaults
        )!
        XCTAssertEqual(refreshed.key, created.key)
        XCTAssertEqual(refreshed.gridNick, "refreshed")
        XCTAssertEqual(refreshed.registerUrl, "https://renamed.opensim.example/signup")
        XCTAssertNil(refreshed.passwordUrl)
        XCTAssertNil(refreshed.welcomeUrl)
        XCTAssertTrue(TosAcceptance.isAccepted(gridKey: refreshed.key, defaults: defaults))
    }

    // s1828: unverified-TLS opt-in persists per grid,
    // defaults strict, survives refresh upserts that do
    // not mention it, and legacy records decode strict.
    func testAllowInsecureTlsPersistsAndDefaultsStrict() {
        let defaults = makeTestDefaults()
        let created = CustomGridStore.upsert(
            label: "Self Signed Grid",
            loginUrl: "https://selfsigned.opensim.example:9000/",
            allowInsecureTls: true,
            in: defaults
        )!
        XCTAssertTrue(created.allowInsecureTls)
        XCTAssertFalse(created.allowInsecureHTTP)
        XCTAssertTrue(
            CustomGridStore.record(
                forKey: created.key, in: defaults
            )!.allowInsecureTls
        )
        // Refresh-style upsert (no TLS argument) preserves it.
        let refreshed = CustomGridStore.upsert(
            label: "Self Signed Grid",
            loginUrl: "https://selfsigned.opensim.example:9000/",
            preserveExistingMetadata: false,
            key: created.key,
            in: defaults
        )!
        XCTAssertTrue(refreshed.allowInsecureTls)
        // Explicit opt-out wins.
        let strict = CustomGridStore.upsert(
            label: "Self Signed Grid",
            loginUrl: "https://selfsigned.opensim.example:9000/",
            allowInsecureTls: false,
            key: created.key,
            in: defaults
        )!
        XCTAssertFalse(strict.allowInsecureTls)
        // Legacy JSON without the key decodes strict.
        let legacy = Data(
            ("\u{5B}{"key":"custom: legacy","
                + ""label":"Legacy","
                + ""loginUrl":"https: // legacy.example/"}"
                + "\u{5D}").utf8
        )
        let decoded = try! JSONDecoder().decode(
            [CustomGridRecord].self, from: legacy
        )
        XCTAssertFalse(decoded[0].allowInsecureTls)
    }
}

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
    }
}

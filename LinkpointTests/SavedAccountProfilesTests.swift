import Foundation
import Security
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 341 — Android a60b1d1c ("feat(viewer): add new UI
/// layout packs and movement preferences"): SavedAccountProfiles
/// (saved accounts on login), re-expressed on the iOS store.
///
/// The Android behaviour pinned here (read from the fetched
/// `SavedAccountProfiles.kt` + `Prefs.kt` + `ViewerHost.kt` at
/// a60b1d1c, not assumed):
/// - Identity is `gridKey|residentName`, trimmed + lowercased
///   (`normalizedIdentity()`); upsert replaces the same
///   identity, removes-then-appends, sorts most-recent-first
///   by `lastLoginMs`, caps at 16.
/// - A blank grid key or blank name never saves; a blank start
///   loads as `last`; a bad timestamp loads as 0; a blank grid
///   label loads as the grid key.
/// - The iOS store keeps its cycle-137 shape (one JSON array in
///   UserDefaults, `linkpoint.loginProfiles`) — Android's pipe
///   codec is SharedPreferences-side only and has no iOS file
///   to be byte-compatible with; the codec's *rules* above are
///   what this file pins, and an independent Python
///   re-implementation of the Kotlin codec (see LANDING-NOTE
///   §6) checks those same rules against the Kotlin source.
/// - NEVER a password: the profile carries name/grid/start/
///   last-login only (the M1 spec §6 rule, same as Android's
///   `SavedAccountProfile` — no credential field exists).

final class SavedAccountProfilesTests: XCTestCase {
    // MARK: - Identity

    func testNormalizedIdentityLowercasesAndTrims() {
        let profile = LoginProfile(
            name: "  First Last ", gridKey: " Agni ", customUrl: "", start: "last"
        )
        XCTAssertEqual(profile.normalizedIdentity(), "agni|first last")
    }

    func testNormalizedIdentityUsesUSLocaleLowercasing() {
        // The Android form lowercases under Locale.US; the
        // Swift form pins en_US explicitly so a device locale
        // can never change the identity (the Turkish-I case).
        let profile = LoginProfile(name: "I", gridKey: "AGNI", customUrl: "", start: "last")
        XCTAssertEqual(profile.normalizedIdentity(), "agni|i")
    }

    // MARK: - Sanitization

    func testSanitizedUnknownGridKeyBecomesAgni() {
        let profile = LoginProfile.sanitized(
            name: "First Last", gridKey: "bogus", customUrl: "", start: "last"
        )
        XCTAssertEqual(profile.gridKey, "agni")
    }

    func testSanitizedKnownGridKeyKept() {
        let profile = LoginProfile.sanitized(
            name: "First Last", gridKey: "osgrid", customUrl: "", start: "last"
        )
        XCTAssertEqual(profile.gridKey, "osgrid")
    }

    func testSanitizedStartLastAndHomeVerbatim() {
        XCTAssertEqual(
            LoginProfile.sanitized(name: "A", gridKey: "agni", customUrl: "", start: "last").start,
            "last"
        )
        XCTAssertEqual(
            LoginProfile.sanitized(name: "A", gridKey: "agni", customUrl: "", start: "home").start,
            "home"
        )
    }

    func testSanitizedStartUriNormalizesToCanonicalForm() {
        // SlurlParser.parse("uri:Ahern&128&128&30") round-trips
        // through toStartLocationUri() verbatim.
        let profile = LoginProfile.sanitized(
            name: "A", gridKey: "agni", customUrl: "", start: "uri:Ahern&128&128&30"
        )
        XCTAssertEqual(profile.start, "uri:Ahern&128&128&30")
    }

    func testSanitizedStartUnparseableUriBecomesLast() {
        XCTAssertEqual(
            LoginProfile.sanitized(name: "A", gridKey: "agni", customUrl: "", start: "uri:%%%").start,
            "last"
        )
        XCTAssertEqual(
            LoginProfile.sanitized(name: "A", gridKey: "agni", customUrl: "", start: "nowhere").start,
            "last"
        )
    }

    func testSanitizedCarriesLastLoginMs() {
        let profile = LoginProfile.sanitized(
            name: "A", gridKey: "agni", customUrl: "", start: "last", lastLoginMs: 1_700_000_000_000
        )
        XCTAssertEqual(profile.lastLoginMs, 1_700_000_000_000)
    }

    func testSanitizedDefaultsLastLoginMsToZero() {
        let profile = LoginProfile.sanitized(
            name: "A", gridKey: "agni", customUrl: "", start: "last"
        )
        XCTAssertEqual(profile.lastLoginMs, 0)
    }

    // MARK: - Upsert / remove (pure functions)

    func testUpsertReplacesSameIdentityCaseInsensitive() {
        let old = LoginProfile.sanitized(
            name: "First Last", gridKey: "agni", customUrl: "", start: "last", lastLoginMs: 100
        )
        let replacement = LoginProfile.sanitized(
            name: "first last", gridKey: "AGNI", customUrl: "", start: "home", lastLoginMs: 200
        )
        let next = upsertLoginProfile([old], replacement)
        XCTAssertEqual(next.count, 1)
        XCTAssertEqual(next[0].start, "home")
        XCTAssertEqual(next[0].lastLoginMs, 200)
    }

    func testUpsertSortsMostRecentFirst() {
        let older = LoginProfile.sanitized(
            name: "Older", gridKey: "agni", customUrl: "", start: "last", lastLoginMs: 100
        )
        let newer = LoginProfile.sanitized(
            name: "Newer", gridKey: "osgrid", customUrl: "", start: "home", lastLoginMs: 300
        )
        let middle = LoginProfile.sanitized(
            name: "Middle", gridKey: "kitely", customUrl: "", start: "last", lastLoginMs: 200
        )
        let next = upsertLoginProfile([older], newer)
        let sorted = upsertLoginProfile(next, middle)
        XCTAssertEqual(sorted.map(\.name), ["Newer", "Middle", "Older"])
    }

    func testUpsertBlankNameIsNoop() {
        let existing = LoginProfile.sanitized(
            name: "First Last", gridKey: "agni", customUrl: "", start: "last", lastLoginMs: 100
        )
        let blank = LoginProfile.sanitized(
            name: "   ", gridKey: "agni", customUrl: "", start: "last", lastLoginMs: 200
        )
        XCTAssertEqual(upsertLoginProfile([existing], blank), [existing])
    }

    func testUpsertNewProfileAppends() {
        let existing = LoginProfile.sanitized(
            name: "First Last", gridKey: "agni", customUrl: "", start: "last", lastLoginMs: 100
        )
        let added = LoginProfile.sanitized(
            name: "Second Person", gridKey: "agni", customUrl: "", start: "home", lastLoginMs: 50
        )
        let next = upsertLoginProfile([existing], added)
        XCTAssertEqual(next.count, 2)
        XCTAssertEqual(next.map(\.name), ["First Last", "Second Person"])
    }

    func testRemoveDeletesOnlyMatchingIdentity() {
        let keep = LoginProfile.sanitized(
            name: "Keep Me", gridKey: "agni", customUrl: "", start: "last", lastLoginMs: 100
        )
        let drop = LoginProfile.sanitized(
            name: "Drop Me", gridKey: "agni", customUrl: "", start: "last", lastLoginMs: 200
        )
        let sameNameOtherGrid = LoginProfile.sanitized(
            name: "Drop Me", gridKey: "osgrid", customUrl: "", start: "last", lastLoginMs: 300
        )
        let next = removeLoginProfile(
            [keep, drop, sameNameOtherGrid], name: "drop me", gridKey: "AGNI"
        )
        XCTAssertEqual(
            next.map { $0.normalizedIdentity() },
            [keep.normalizedIdentity(), sameNameOtherGrid.normalizedIdentity()]
        )
    }

    // MARK: - Store (injected UserDefaults suite)

    private func makeTestDefaults() -> UserDefaults {
        let suite = UserDefaults(suiteName: "linkpoint.test.savedAccounts341")!
        suite.removePersistentDomain(forName: "linkpoint.test.savedAccounts341")
        return suite
    }

    func testStoreRoundTripPreservesProfilesAndRecency() {
        let defaults = makeTestDefaults()
        let profiles = [
            LoginProfile.sanitized(
                name: "Newer", gridKey: "agni", customUrl: "", start: "home", lastLoginMs: 300
            ),
            LoginProfile.sanitized(
                name: "Older", gridKey: "osgrid", customUrl: "", start: "last", lastLoginMs: 100
            ),
        ]
        LoginProfileStore.save(profiles, to: defaults)
        let loaded = LoginProfileStore.load(from: defaults)
        XCTAssertEqual(
            loaded.map { $0.normalizedIdentity() }, profiles.map { $0.normalizedIdentity() }
        )
        XCTAssertEqual(loaded.map(\.lastLoginMs), [300, 100])
        XCTAssertEqual(loaded[0].start, "home")
    }

    func testStoreLoadOldBlobWithoutLastLoginMsDefaultsZero() {
        let defaults = makeTestDefaults()
        let oldJson = Data("""
        [{"name":"First Last","gridKey":"agni","customUrl":"","start":"last"}]
        """.utf8)
        defaults.set(oldJson, forKey: LoginProfileStore.defaultsKey)
        let loaded = LoginProfileStore.load(from: defaults)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].lastLoginMs, 0)
        XCTAssertEqual(loaded[0].name, "First Last")
    }

    func testStoreLoadCorruptBlobIsEmpty() {
        let defaults = makeTestDefaults()
        defaults.set(Data("not json at all".utf8), forKey: LoginProfileStore.defaultsKey)
        XCTAssertEqual(LoginProfileStore.load(from: defaults), [])
    }

    func testStoreLoadDropsBlankNamesAndSorts() {
        let defaults = makeTestDefaults()
        let profiles = [
            LoginProfile(name: "   ", gridKey: "agni", customUrl: "", start: "last", lastLoginMs: 999),
            LoginProfile.sanitized(
                name: "Older", gridKey: "agni", customUrl: "", start: "last", lastLoginMs: 100
            ),
            LoginProfile.sanitized(
                name: "Newer", gridKey: "agni", customUrl: "", start: "last", lastLoginMs: 200
            ),
        ]
        LoginProfileStore.save(profiles, to: defaults)
        let loaded = LoginProfileStore.load(from: defaults)
        XCTAssertEqual(loaded.map(\.name), ["Newer", "Older"])
    }

    func testStoreSaveCapsAtSixteenMostRecent() {
        let defaults = makeTestDefaults()
        let profiles = (0 ..< 17).map { i in
            LoginProfile.sanitized(
                name: "Resident \(i)", gridKey: "agni", customUrl: "", start: "last",
                lastLoginMs: Int64(100 + i)
            )
        }
        LoginProfileStore.save(profiles, to: defaults)
        let loaded = LoginProfileStore.load(from: defaults)
        XCTAssertEqual(loaded.count, 16)
        XCTAssertEqual(loaded.first?.name, "Resident 16")
        XCTAssertEqual(loaded.last?.name, "Resident 1")
        XCTAssertFalse(loaded.contains { $0.name == "Resident 0" })
    }

    func testLoginProfileLabelUnchanged() {
        // The O3 picker label is untouched by this leg — the
        // Android chip label (`name · grid label`) is built in
        // the views, not in the model.
        let profile = LoginProfile.sanitized(
            name: "First Last", gridKey: "agni", customUrl: "", start: "last"
        )
        XCTAssertEqual(profile.label, "First Last (agni)")
    }

    // MARK: - Custom OpenSim Grid Persistence & Resolution

    func testCustomGridProfileRoundTripPreservesUrlAndLabel() {
        let defaults = makeTestDefaults()
        let saved = LoginProfile.sanitized(
            name: "OpenSim Explorer",
            gridKey: "custom",
            customUrl: "  https://grid.example.org:8002/  ",
            customGridLabel: "  Example Grid  ",
            start: "home",
            lastLoginMs: 500
        )
        XCTAssertEqual(saved.gridKey, "custom")
        XCTAssertEqual(saved.customUrl, "https://grid.example.org:8002/")
        XCTAssertEqual(saved.customGridLabel, "Example Grid")

        LoginProfileStore.save([saved], to: defaults)
        let loaded = LoginProfileStore.load(from: defaults)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertTrue(CustomGridRecord.isCustomGridKey(loaded[0].gridKey))
        XCTAssertEqual(loaded[0].customUrl, "https://grid.example.org:8002/")
        XCTAssertEqual(loaded[0].customGridLabel, "Example Grid")
        XCTAssertEqual(loaded[0].start, "home")
        XCTAssertEqual(
            CustomGridStore.record(forKey: loaded[0].gridKey, in: defaults)?.label,
            "Example Grid"
        )
    }

    func testStoreLoadOldCustomProfileWithoutCustomGridLabelDecodesCleanly() {
        let defaults = makeTestDefaults()
        let legacyJson = Data("""
        [{"name":"Legacy Explorer","gridKey":"custom","customUrl":"https://legacy.opensim.example:8002/","start":"last"}]
        """.utf8)
        defaults.set(legacyJson, forKey: LoginProfileStore.defaultsKey)

        let loaded = LoginProfileStore.load(from: defaults)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertTrue(CustomGridRecord.isCustomGridKey(loaded[0].gridKey))
        XCTAssertEqual(loaded[0].customUrl, "https://legacy.opensim.example:8002/")
        XCTAssertEqual(loaded[0].customGridLabel, "")

        let resolved = CustomGridResolver.resolveCustomGrid(
            customUrl: loaded[0].customUrl,
            customLabel: loaded[0].customGridLabel
        )
        XCTAssertEqual(resolved?.key, "custom")
        XCTAssertEqual(resolved?.label, "legacy.opensim.example")
        XCTAssertEqual(resolved?.loginUrl, "https://legacy.opensim.example:8002/")
    }

    func testCustomGridResolverUsesExplicitLabelAndFailsOpenOnBlankUrl() {
        let explicit = CustomGridResolver.resolveCustomGrid(
            customUrl: " https://grid.myworld.org:8002/ ",
            customLabel: " My World "
        )
        XCTAssertEqual(
            explicit,
            ResolvedCustomGrid(
                key: "custom",
                label: "My World",
                loginUrl: "https://grid.myworld.org:8002/"
            )
        )
        XCTAssertNil(CustomGridResolver.resolveCustomGrid(customUrl: "   ", customLabel: "Ignored"))
    }

    @MainActor
    func testSessionLifecycleStorePersistsCustomGridAcrossLoginAndSwitch() {
        let defaults = makeTestDefaults()
        let store = SessionLifecycleStore(defaults: defaults)
        let customKey = CustomGridRecord.makeKey(id: "example-grid")
        store.setRememberName(true)
        store.persistLoginSuccessPrefs(
            gridKey: customKey,
            name: "Custom Resident",
            start: "home",
            customUrl: " https://grid.example.org:8002/ ",
            customGridLabel: " Example OpenSim "
        )

        XCTAssertEqual(store.lastGridKey, customKey)
        XCTAssertEqual(store.lastCustomGridUrl, "https://grid.example.org:8002/")
        XCTAssertEqual(store.lastCustomGridLabel, "Example OpenSim")
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.customGridUrl), "https://grid.example.org:8002/")
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.customGridLabel), "Example OpenSim")
        XCTAssertEqual(store.savedProfiles.first?.gridKey, customKey)
        XCTAssertEqual(store.savedProfiles.first?.customUrl, "https://grid.example.org:8002/")
        XCTAssertEqual(store.savedProfiles.first?.customGridLabel, "Example OpenSim")

        // Switching to a standard grid clears custom grid prefs.
        let agniProfile = LoginProfile.sanitized(
            name: "Main Resident", gridKey: "agni", customUrl: "", start: "last", lastLoginMs: 200
        )
        store.switchToSavedAccount(agniProfile)
        XCTAssertEqual(store.lastGridKey, "agni")
        XCTAssertEqual(store.lastCustomGridUrl, "")
        XCTAssertEqual(store.lastCustomGridLabel, "")

        // Switching back to the custom-grid profile restores customUrl and customGridLabel.
        let customProfile = LoginProfile.sanitized(
            name: "Custom Resident",
            gridKey: customKey,
            customUrl: "https://grid.example.org:8002/",
            customGridLabel: "Example OpenSim",
            start: "home",
            lastLoginMs: 300
        )
        store.switchToSavedAccount(customProfile)
        XCTAssertEqual(store.lastGridKey, customKey)
        XCTAssertEqual(store.lastCustomGridUrl, "https://grid.example.org:8002/")
        XCTAssertEqual(store.lastCustomGridLabel, "Example OpenSim")
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.customGridUrl), "https://grid.example.org:8002/")
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.customGridLabel), "Example OpenSim")
    }

    @MainActor
    func testSwitchToSavedAccountBiometricUnlockAutoSignsInAndRespectsTosAndTransport() async {
        let defaults = makeTestDefaults()
        let backend = MockKeychainBackend()
        let keychain = KeychainStore(backend: backend, logError: { _ in })

        final class StubBiometricEvaluator: BiometricAuthEvaluating {
            var calls = 0
            var outcome: BiometricUnlockOutcome = .cancelled

            func unlockSavedPassword(
                gridKey: String,
                avatarName: String,
                reason: String,
                keychain: KeychainStore
            ) async -> BiometricUnlockOutcome {
                calls += 1
                return outcome
            }
        }

        let biometric = StubBiometricEvaluator()
        let store = SessionLifecycleStore(
            defaults: defaults,
            keychain: keychain,
            biometricEvaluator: biometric
        )

        var autoLoginCapture: (gridKey: String, name: String, password: String, start: String)?
        store.onAltSwitchAutoLoginRequested = { gridKey, _, _, name, password, start, _ in
            autoLoginCapture = (gridKey, name, password, start)
        }

        let alt = LoginProfile.sanitized(
            name: "Alt Resident",
            gridKey: "agni",
            customUrl: "",
            start: "home",
            lastLoginMs: 500
        )

        // 1. No saved password -> immediate fallback without biometric prompt.
        let noPasswordOutcome = await store.switchToSavedAccountAsync(alt)
        XCTAssertEqual(noPasswordOutcome, .fallbackToLogin(reason: .noSavedPassword))
        XCTAssertEqual(biometric.calls, 0)
        XCTAssertNil(autoLoginCapture)

        // 2. Saved password present, but ToS not accepted -> fallback without biometric prompt.
        XCTAssertEqual(store.savePassword("AltSecret!", gridKey: "agni", avatarName: "Alt Resident"), errSecSuccess)
        TosAcceptance.setAccepted(false, gridKey: "agni", defaults: defaults)
        let missingTosOutcome = await store.switchToSavedAccountAsync(alt)
        XCTAssertEqual(missingTosOutcome, .fallbackToLogin(reason: .missingTermsAcceptance))
        XCTAssertEqual(biometric.calls, 0)
        XCTAssertNil(autoLoginCapture)

        // 3. ToS accepted, biometric cancelled -> fallback to pre-filled LoginView.
        TosAcceptance.setAccepted(true, gridKey: "agni", defaults: defaults)
        biometric.outcome = .cancelled
        let cancelledOutcome = await store.switchToSavedAccountAsync(alt)
        XCTAssertEqual(cancelledOutcome, .fallbackToLogin(reason: .biometricCancelled))
        XCTAssertEqual(biometric.calls, 1)
        XCTAssertNil(autoLoginCapture)
        XCTAssertEqual(store.rememberedName, "Alt Resident")
        XCTAssertEqual(store.lastGridKey, "agni")
        XCTAssertEqual(store.startLocation, "home")

        // 4. ToS accepted + biometric succeeds -> triggers auto-sign-in with unlocked password.
        biometric.outcome = .unlocked("AltSecret!")
        let successOutcome = await store.switchToSavedAccountAsync(alt)
        XCTAssertEqual(successOutcome, .autoSignedIn)
        XCTAssertEqual(biometric.calls, 2)
        XCTAssertEqual(autoLoginCapture?.gridKey, "agni")
        XCTAssertEqual(autoLoginCapture?.name, "Alt Resident")
        XCTAssertEqual(autoLoginCapture?.password, "AltSecret!")
        XCTAssertEqual(autoLoginCapture?.start, "home")

        // 5. Custom grid with cleartext HTTP without opt-in -> rejected without biometric prompt.
        let insecureKey = CustomGridRecord.makeKey(id: "insecure-alt")
        let insecureAlt = LoginProfile.sanitized(
            name: "Http Resident",
            gridKey: insecureKey,
            customUrl: "http://grid.example.org:8002/",
            customGridLabel: "Insecure Grid",
            start: "last",
            lastLoginMs: 600
        )
        XCTAssertEqual(store.savePassword("HttpSecret!", gridKey: insecureKey, avatarName: "Http Resident"), errSecSuccess)
        TosAcceptance.setAccepted(true, gridKey: insecureKey, defaults: defaults)
        let transportOutcome = await store.switchToSavedAccountAsync(insecureAlt)
        XCTAssertEqual(transportOutcome, .fallbackToLogin(reason: .transportRejected))
        XCTAssertEqual(biometric.calls, 2)
    }
}

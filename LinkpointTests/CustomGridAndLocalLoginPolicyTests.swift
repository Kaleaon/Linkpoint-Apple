import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CustomGridAndLocalLoginPolicyTests: XCTestCase {
    private func makeTestDefaults(_ suffix: String = #function) -> UserDefaults {
        let suiteName = "linkpoint.test.customGrid.\(suffix.filter { $0.isLetter || $0.isNumber })"
        let suite = UserDefaults(suiteName: suiteName)!
        suite.removePersistentDomain(forName: suiteName)
        return suite
    }

    // MARK: - CustomGridStore persistence & fail-open decoding

    func testCustomGridStoreSavesMultipleGridsAndPersistsAcrossReload() {
        let defaults = makeTestDefaults("multi")

        let first = CustomGridStore.add(
            label: "  My OpenSim One  ",
            loginUrl: "  https://grid1.example.com:8002/  ",
            to: defaults
        )
        let second = CustomGridStore.add(
            label: "My OpenSim Two",
            loginUrl: "https://grid2.example.com:8002/",
            to: defaults
        )

        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        XCTAssertNotEqual(first?.key, second?.key)
        XCTAssertTrue(CustomGridStore.isPersistedCustomKey(first?.key ?? ""))
        XCTAssertTrue(CustomGridStore.isPersistedCustomKey(second?.key ?? ""))

        let loaded = CustomGridStore.load(from: defaults)
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded[0].label, "My OpenSim One")
        XCTAssertEqual(loaded[0].loginUrl, "https://grid1.example.com:8002/")
        XCTAssertEqual(loaded[1].label, "My OpenSim Two")
        XCTAssertEqual(loaded[1].loginUrl, "https://grid2.example.com:8002/")

        XCTAssertEqual(CustomGridStore.grid(forKey: first!.key, in: defaults), loaded[0])
        XCTAssertEqual(CustomGridStore.grid(forKey: second!.key, in: defaults), loaded[1])
    }

    func testCustomGridStoreRemoveDeletesOnlyTargetGrid() {
        let defaults = makeTestDefaults("remove")
        let first = CustomGridStore.add(label: "Grid A", loginUrl: "https://a.example.com/", to: defaults)!
        let second = CustomGridStore.add(label: "Grid B", loginUrl: "https://b.example.com/", to: defaults)!

        let remaining = CustomGridStore.remove(key: first.key, from: defaults)
        XCTAssertEqual(remaining, [second])
        XCTAssertNil(CustomGridStore.grid(forKey: first.key, in: defaults))
        XCTAssertEqual(CustomGridStore.grid(forKey: second.key, in: defaults), second)
    }

    func testCustomGridStoreCorruptDataFailsOpenWithoutCrashing() {
        let defaults = makeTestDefaults("corrupt")
        defaults.set(Data("{not valid json".utf8), forKey: CustomGridStore.defaultsKey)

        XCTAssertEqual(CustomGridStore.load(from: defaults), [])

        let resolved = GridRegistry.resolve(gridKey: "custom:missing", in: defaults)
        XCTAssertEqual(resolved.key, "agni")
        XCTAssertEqual(resolved.origin, .builtIn)
    }

    func testCustomGridStoreRejectsBlankLabelOrUriAndDropsInvalidPersistedEntries() {
        let defaults = makeTestDefaults("invalid")
        XCTAssertNil(CustomGridStore.add(label: "   ", loginUrl: "https://a.example.com/", to: defaults))
        XCTAssertNil(CustomGridStore.add(label: "Grid A", loginUrl: "  ", to: defaults))

        let rawJson = Data("""
        [
            {"key":"local","label":"Spoof Local","loginUrl":"https://evil.example.com/"},
            {"key":"custom:","label":"Empty Suffix","loginUrl":"https://empty.example.com/"},
            {"key":"custom:valid-1","label":"  Valid Grid ","loginUrl":" https://valid.example.com/ "},
            {"key":"custom:valid-1","label":"Duplicate","loginUrl":"https://dup.example.com/"},
            {"key":"custom:blank-url","label":"No URL","loginUrl":"   "}
        ]
        """.utf8)
        defaults.set(rawJson, forKey: CustomGridStore.defaultsKey)

        let loaded = CustomGridStore.load(from: defaults)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].key, "custom:valid-1")
        XCTAssertEqual(loaded[0].label, "Valid Grid")
        XCTAssertEqual(loaded[0].loginUrl, "https://valid.example.com/")
    }

    // MARK: - GridRegistry & GridOrigin

    func testGridRegistryResolvesBuiltInAndCustomGridsWithCorrectOrigin() {
        let defaults = makeTestDefaults("resolve")
        let custom = CustomGridStore.add(
            label: "local",
            loginUrl: "https://local.example.com:8002/",
            to: defaults
        )!

        let resolvedCustom = GridRegistry.resolve(gridKey: custom.key, in: defaults)
        XCTAssertEqual(resolvedCustom.key, custom.key)
        XCTAssertEqual(resolvedCustom.label, "local")
        XCTAssertEqual(resolvedCustom.loginUrl, "https://local.example.com:8002/")
        XCTAssertEqual(resolvedCustom.origin, .custom)

        // Custom grid named "local" never inherits built-in local privileges.
        XCTAssertFalse(LocalSimulatorAutoStartPolicy.isLocalGrid(
            gridKey: resolvedCustom.key,
            origin: resolvedCustom.origin
        ))
        XCTAssertFalse(LocalSimulatorAutoStartPolicy.isPasswordOptional(
            gridKey: resolvedCustom.key,
            origin: resolvedCustom.origin
        ))
        XCTAssertTrue(LocalSimulatorAutoStartPolicy.requiresTermsAcceptance(
            gridKey: resolvedCustom.key,
            origin: resolvedCustom.origin
        ))

        // Spoofed key "local" with non-built-in URL resolves as .custom origin.
        XCTAssertEqual(
            GridRegistry.gridOrigin(forKey: LocalRegion.gridKey, loginUrl: "https://evil.example.com/"),
            .custom
        )

        // Built-in local region resolves with .builtIn origin.
        let resolvedLocal = GridRegistry.resolve(gridKey: LocalRegion.gridKey, in: defaults)
        XCTAssertEqual(resolvedLocal.key, LocalRegion.gridKey)
        XCTAssertEqual(resolvedLocal.origin, .builtIn)
        XCTAssertTrue(LocalSimulatorAutoStartPolicy.isLocalGrid(
            gridKey: resolvedLocal.key,
            origin: resolvedLocal.origin
        ))
    }

    // MARK: - Legacy profile migration & multi-grid profile switching

    func testLegacyCustomProfileMigratesCleanlyOnLoad() {
        let defaults = makeTestDefaults("legacy")
        let legacyJson = Data("""
        [{"name":"OpenSim User","gridKey":"custom","customUrl":"https://opensim.example.org:8002/","start":"home","lastLoginMs":500}]
        """.utf8)
        defaults.set(legacyJson, forKey: LoginProfileStore.defaultsKey)

        let loaded = LoginProfileStore.load(from: defaults)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertTrue(CustomGridStore.isPersistedCustomKey(loaded[0].gridKey))
        XCTAssertEqual(loaded[0].customUrl, "https://opensim.example.org:8002/")
        XCTAssertEqual(loaded[0].start, "home")

        let storedGrid = CustomGridStore.grid(forKey: loaded[0].gridKey, in: defaults)
        XCTAssertNotNil(storedGrid)
        XCTAssertEqual(storedGrid?.loginUrl, "https://opensim.example.org:8002/")
        XCTAssertEqual(storedGrid?.label, "opensim.example.org")

        // Reloading preserves the exact migrated key without duplicating custom grids.
        let reloaded = LoginProfileStore.load(from: defaults)
        XCTAssertEqual(reloaded[0].gridKey, loaded[0].gridKey)
        XCTAssertEqual(CustomGridStore.load(from: defaults).count, 1)
    }

    @MainActor
    func testSessionLifecycleStoreMultiGridProfileSwitchingRestoresCustomGrids() {
        let defaults = makeTestDefaults("switching")
        let gridOne = CustomGridStore.add(label: "Grid One", loginUrl: "https://one.example.com:8002/", to: defaults)!
        let gridTwo = CustomGridStore.add(label: "Grid Two", loginUrl: "https://two.example.com:8002/", to: defaults)!

        let store = SessionLifecycleStore(defaults: defaults)
        store.setRememberName(true)
        store.persistLoginSuccessPrefs(
            gridKey: gridOne.key,
            customUrl: gridOne.loginUrl,
            name: "Alice Resident",
            start: "home"
        )
        store.persistLoginSuccessPrefs(
            gridKey: gridTwo.key,
            customUrl: gridTwo.loginUrl,
            name: "Bob Resident",
            start: "last"
        )

        XCTAssertEqual(store.savedProfiles.count, 2)
        let aliceProfile = store.savedProfiles.first { $0.name == "Alice Resident" }!
        XCTAssertEqual(aliceProfile.gridKey, gridOne.key)
        XCTAssertEqual(aliceProfile.customUrl, gridOne.loginUrl)

        store.switchToSavedAccount(aliceProfile)
        XCTAssertEqual(store.lastGridKey, gridOne.key)
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.gridKey), gridOne.key)
        XCTAssertEqual(defaults.string(forKey: SessionLifecycleStore.Prefs.customGridUrl), gridOne.loginUrl)

        let resolved = GridRegistry.resolve(
            gridKey: defaults.string(forKey: SessionLifecycleStore.Prefs.gridKey) ?? "agni",
            fallbackCustomUrl: defaults.string(forKey: SessionLifecycleStore.Prefs.customGridUrl),
            in: defaults
        )
        XCTAssertEqual(resolved.key, gridOne.key)
        XCTAssertEqual(resolved.loginUrl, gridOne.loginUrl)
        XCTAssertEqual(resolved.origin, .custom)
    }

    // MARK: - InMemoryReconnectContext custom grid & local policy

    func testInMemoryReconnectContextPreservesCustomGridAndLocalPasswordlessPolicy() {
        let customContext = BackgroundGraceReconnectPolicy.InMemoryReconnectContext(
            gridKey: "custom:abc-123",
            gridLabel: "My OpenSim",
            loginUrl: "https://opensim.example.com:8002/",
            gridOrigin: .custom,
            avatarName: "Jane Resident",
            startLocation: "last",
            password: nil
        )
        XCTAssertEqual(customContext.gridKey, "custom:abc-123")
        XCTAssertEqual(customContext.gridLabel, "My OpenSim")
        XCTAssertEqual(customContext.loginUrl, "https://opensim.example.com:8002/")
        XCTAssertEqual(customContext.gridOrigin, .custom)
        XCTAssertTrue(customContext.needsPasswordToReconnect)

        var localContext: BackgroundGraceReconnectPolicy.InMemoryReconnectContext? =
            BackgroundGraceReconnectPolicy.InMemoryReconnectContext(
                gridKey: LocalRegion.gridKey,
                gridLabel: LocalRegion.gridLabel,
                loginUrl: LocalRegion.localLoginURL,
                gridOrigin: .builtIn,
                avatarName: "Local Visitor",
                startLocation: "last",
                password: ""
            )
        XCTAssertFalse(localContext?.hasPassword ?? true)
        XCTAssertFalse(localContext?.needsPasswordToReconnect ?? true)

        let failure = BackgroundGraceReconnectPolicy.handleReconnectFailure(
            code: "login_failed",
            mfaRequired: false,
            message: "Local simulator starting",
            context: &localContext
        )
        XCTAssertFalse(failure.needsPassword)
    }

    // MARK: - LocalSimulatorAutoStartPolicy wiring in LoginFormValidator, LoginGatingPolicy & SessionLoginGate

    func testLoginFormValidatorAllowsPasswordlessNoTosOnlyOnBuiltInLocalGrid() {
        let localInput = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Local Visitor",
            password: "",
            tosAccepted: false,
            customStartMode: false,
            customStartInput: "",
            selectedDestination: nil,
            gridKey: LocalRegion.gridKey,
            gridOrigin: .builtIn
        )
        XCTAssertTrue(LoginFormValidator.canSubmit(localInput))
        XCTAssertNil(LoginFormValidator.blockingReason(for: localInput))

        let customLocalNamedInput = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Local Visitor",
            password: "",
            tosAccepted: false,
            customStartMode: false,
            customStartInput: "",
            selectedDestination: nil,
            gridKey: LocalRegion.gridKey,
            gridOrigin: .custom
        )
        XCTAssertFalse(LoginFormValidator.canSubmit(customLocalNamedInput))
        XCTAssertEqual(LoginFormValidator.blockingReason(for: customLocalNamedInput), .emptyPassword)

        let customWithPasswordNoTos = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Local Visitor",
            password: "secret",
            tosAccepted: false,
            customStartMode: false,
            customStartInput: "",
            selectedDestination: nil,
            gridKey: "custom:uuid-1",
            gridOrigin: .custom
        )
        XCTAssertFalse(LoginFormValidator.canSubmit(customWithPasswordNoTos))
        XCTAssertEqual(LoginFormValidator.blockingReason(for: customWithPasswordNoTos), .tosNotAccepted)
    }

    func testLoginGatingPolicyDisabledReasonRespectsLocalGridOrigin() {
        XCTAssertTrue(LoginGatingPolicy.canSubmit(
            working: false,
            name: "Local Visitor",
            password: "",
            tosAccepted: false,
            gridKey: LocalRegion.gridKey,
            origin: .builtIn
        ))
        XCTAssertNil(LoginGatingPolicy.disabledReason(
            working: false,
            name: "Local Visitor",
            password: "",
            tosAccepted: false,
            gridKey: LocalRegion.gridKey,
            origin: .builtIn
        ))
        XCTAssertEqual(
            LoginGatingPolicy.disabledReason(
                working: false,
                name: "   ",
                password: "",
                tosAccepted: false,
                gridKey: LocalRegion.gridKey,
                origin: .builtIn
            ),
            "Enter your avatar name to log in."
        )

        // Custom grid keeps strict password and ToS gating copy.
        XCTAssertFalse(LoginGatingPolicy.canSubmit(
            working: false,
            name: "Local Visitor",
            password: "",
            tosAccepted: false,
            gridKey: LocalRegion.gridKey,
            origin: .custom
        ))
        XCTAssertEqual(
            LoginGatingPolicy.disabledReason(
                working: false,
                name: "Local Visitor",
                password: "",
                tosAccepted: false,
                gridKey: LocalRegion.gridKey,
                origin: .custom
            ),
            "Enter your password and accept the Terms of Service to log in."
        )
    }

    func testSessionLoginGateLoginAndReconnectEnforceOriginRules() {
        // Built-in local grid passes login & reconnect with empty password and unaccepted ToS.
        XCTAssertEqual(
            SessionLoginGate.validateLogin(
                gridKey: LocalRegion.gridKey,
                gridLabel: LocalRegion.gridLabel,
                loginUrl: LocalRegion.localLoginURL,
                origin: .builtIn,
                password: "",
                tosAccepted: false
            ),
            .allow
        )
        XCTAssertEqual(
            SessionLoginGate.validateReconnect(
                gridKey: LocalRegion.gridKey,
                gridLabel: LocalRegion.gridLabel,
                origin: .builtIn,
                providedPassword: nil,
                retainedPassword: nil,
                tosAccepted: false
            ),
            .allow(effectivePassword: "")
        )

        // External grid rejects missing password and unaccepted ToS.
        if case .reject = SessionLoginGate.validateLogin(
            gridKey: "agni",
            gridLabel: "Second Life (Main Grid - Agni)",
            loginUrl: "https://login.agni.lindenlab.com/cgi-bin/login.cgi",
            origin: .builtIn,
            password: "",
            tosAccepted: true
        ) {
            // Expected rejection
        } else {
            XCTFail("Expected empty password rejection for Agni")
        }

        if case .reject = SessionLoginGate.validateLogin(
            gridKey: "agni",
            gridLabel: "Second Life (Main Grid - Agni)",
            loginUrl: "https://login.agni.lindenlab.com/cgi-bin/login.cgi",
            origin: .builtIn,
            password: "secret",
            tosAccepted: false
        ) {
            // Expected rejection
        } else {
            XCTFail("Expected ToS rejection for Agni")
        }

        // Custom grid rejects insecure HTTP and missing password / ToS even if key == "local".
        if case .reject = SessionLoginGate.validateLogin(
            gridKey: LocalRegion.gridKey,
            gridLabel: "local",
            loginUrl: "http://192.168.1.50:8002/",
            origin: .custom,
            password: "secret",
            tosAccepted: true
        ) {
            // Expected rejection (private LAN HTTP bypass is built-in LocalRegion only)
        } else {
            XCTFail("Expected insecure HTTP rejection for custom grid")
        }

        XCTAssertEqual(
            SessionLoginGate.validateReconnect(
                gridKey: "custom:123",
                gridLabel: "My OpenSim",
                origin: .custom,
                providedPassword: nil,
                retainedPassword: nil,
                tosAccepted: true
            ),
            .needsPassword
        )
        XCTAssertEqual(
            SessionLoginGate.validateReconnect(
                gridKey: "custom:123",
                gridLabel: "My OpenSim",
                origin: .custom,
                providedPassword: "secret",
                retainedPassword: nil,
                tosAccepted: true
            ),
            .allow(effectivePassword: "secret")
        )
    }
}

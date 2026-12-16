// Mirror cycle 619 — XCTest mirror of Android PR #619
// (merge 377ad177) login-draft/language-a11y contract,
// translated to the iOS policy. Not executed here: no
// Xcode on this VM — UNVERIFIED-ON-APPLE, Appetize owed
// (G-619-2).

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LoginDraftRestorePolicyTests: XCTestCase {
    private typealias Policy = LoginDraftRestorePolicy

    private let alice = LoginDraftAccountKey(
        gridKey: "agni", avatarName: "Alice Resident"
    )

    func testDraftMatchesOnlySameAccount() {
        let draft = Policy.syncedDraft(
            accountKey: alice, password: "secret",
            passwordVisible: true, passwordEditedManually: true,
            unlockedAccountKey: alice, now: 100
        )
        XCTAssertNotNil(draft)
        XCTAssertTrue(draft!.matchesAccount(alice))
        XCTAssertFalse(draft!.matchesAccount(LoginDraftAccountKey(
            gridKey: "agni", avatarName: "Bob Resident"
        )))
        XCTAssertFalse(draft!.matchesAccount(LoginDraftAccountKey(
            gridKey: "osgrid", avatarName: "Alice Resident"
        )))
        // SL names are case-insensitive; grid keys exact.
        XCTAssertTrue(draft!.matchesAccount(LoginDraftAccountKey(
            gridKey: "agni", avatarName: "alice resident"
        )))
        XCTAssertFalse(draft!.matchesAccount(LoginDraftAccountKey(
            gridKey: "AGNI", avatarName: "Alice Resident"
        )))
    }

    func testEmptyKeyNeverMatches() {
        let empty = LoginDraftAccountKey(gridKey: "", avatarName: "")
        XCTAssertFalse(empty.matches(empty))
        XCTAssertNil(Policy.currentDraft(
            Policy.syncedDraft(
                accountKey: empty, password: "secret",
                passwordVisible: false,
                passwordEditedManually: true,
                unlockedAccountKey: nil, now: 0
            ),
            accountKey: empty, now: 0
        ))
    }

    func testEmptyDraftStoresNothing() {
        XCTAssertNil(Policy.syncedDraft(
            accountKey: alice, password: "",
            passwordVisible: false, passwordEditedManually: false,
            unlockedAccountKey: nil, now: 0
        ))
    }

    func testAutofilledPasswordIsNotRestorable() {
        // Defect fix: Android restores a merely autofilled
        // saved password from plaintext process memory.
        XCTAssertNil(Policy.syncedDraft(
            accountKey: alice, password: "saved-secret",
            passwordVisible: false, passwordEditedManually: false,
            unlockedAccountKey: alice, now: 0
        ))
    }

    func testUnlockedMarkerAloneIsNotRestorable() {
        XCTAssertNil(Policy.syncedDraft(
            accountKey: alice, password: "",
            passwordVisible: false, passwordEditedManually: false,
            unlockedAccountKey: alice, now: 0
        ))
    }

    func testRestorePlanRestoresManualPasswordOnly() {
        let draft = Policy.syncedDraft(
            accountKey: alice, password: "typed",
            passwordVisible: true, passwordEditedManually: true,
            unlockedAccountKey: alice, now: 100
        )
        let plan = Policy.restorePlan(
            draft: draft, accountKey: alice,
            hasSavedPassword: true, biometricGateEnabled: true,
            now: 200
        )
        XCTAssertEqual(plan?.password, "typed")
        XCTAssertEqual(plan?.passwordVisible, true)
        XCTAssertEqual(plan?.passwordEditedManually, true)
        // The biometric unlock never carries over.
        XCTAssertNil(plan?.unlockedAccountKey)
        XCTAssertEqual(plan?.requiresFreshBiometricPrompt, false)
    }

    func testRestorePlanVisibilityWithoutPassword() {
        let draft = Policy.syncedDraft(
            accountKey: alice, password: "",
            passwordVisible: true, passwordEditedManually: false,
            unlockedAccountKey: nil, now: 0
        )
        let plan = Policy.restorePlan(
            draft: draft, accountKey: alice,
            hasSavedPassword: true, biometricGateEnabled: true,
            now: 10
        )
        XCTAssertEqual(plan?.password, "")
        XCTAssertEqual(plan?.passwordVisible, false)
        XCTAssertEqual(plan?.requiresFreshBiometricPrompt, true)
    }

    func testExpiredDraftRestoresNothing() {
        let draft = Policy.syncedDraft(
            accountKey: alice, password: "typed",
            passwordVisible: false, passwordEditedManually: true,
            unlockedAccountKey: nil, now: 0
        )
        XCTAssertNotNil(Policy.currentDraft(
            draft, accountKey: alice,
            now: Policy.defaultLifetimeSeconds - 1
        ))
        XCTAssertNil(Policy.currentDraft(
            draft, accountKey: alice,
            now: Policy.defaultLifetimeSeconds
        ))
        XCTAssertNil(Policy.restorePlan(
            draft: draft, accountKey: alice,
            hasSavedPassword: false, biometricGateEnabled: false,
            now: Policy.defaultLifetimeSeconds + 1
        ))
    }

    func testClearEvents() {
        for event in [
            Policy.ClearEvent.loginSucceeded,
            .accountChanged, .savedPasswordsCleared,
            .sceneBackgrounded, .draftExpired,
        ] {
            XCTAssertTrue(Policy.shouldClear(on: event))
        }
    }

    func testAccountChangeDetection() {
        XCTAssertFalse(Policy.isAccountChange(
            previous: nil, current: alice
        ))
        XCTAssertFalse(Policy.isAccountChange(
            previous: alice, current: alice
        ))
        XCTAssertTrue(Policy.isAccountChange(
            previous: alice,
            current: LoginDraftAccountKey(
                gridKey: "agni", avatarName: "Bob Resident"
            )
        ))
    }

    func testRestoredDestinationCustomInput() {
        let outcome = Policy.resolveRestoredDestination(
            customStartMode: true,
            customStartInput: "Ahern/128/128/30", start: "last"
        )
        guard case .destination(let dest) = outcome else {
            return XCTFail("expected destination, got \(outcome)")
        }
        XCTAssertEqual(dest.region, "Ahern")
        XCTAssertEqual(dest.x, 128)
        XCTAssertEqual(dest.y, 128)
        XCTAssertEqual(dest.z, 30)
    }

    func testRestoredDestinationUriStart() {
        let outcome = Policy.resolveRestoredDestination(
            customStartMode: false, customStartInput: "",
            start: "uri:Morris&64&96&25"
        )
        guard case .destination(let dest) = outcome else {
            return XCTFail("expected destination, got \(outcome)")
        }
        XCTAssertEqual(dest.region, "Morris")
        XCTAssertEqual(dest.x, 64)
        XCTAssertEqual(dest.y, 96)
        XCTAssertEqual(dest.z, 25)
    }

    func testRestoredDestinationNoneAndInvalid() {
        XCTAssertEqual(
            Policy.resolveRestoredDestination(
                customStartMode: false, customStartInput: "",
                start: "last"
            ),
            .none
        )
        // Custom mode wins over a uri: start; blank custom
        // input is "not typed yet", not an error.
        XCTAssertEqual(
            Policy.resolveRestoredDestination(
                customStartMode: true, customStartInput: "  ",
                start: "uri:Ahern&128&128&30"
            ),
            .none
        )
        XCTAssertEqual(
            Policy.resolveRestoredDestination(
                customStartMode: true,
                customStartInput: "javascript:alert",
                start: "last"
            ),
            .invalidCustomInput
        )
    }

    func testLanguageButtonPlanNamesActiveLanguage() {
        let plan = Policy.languageButtonPlan(
            selectedTag: "fr", systemTag: "en"
        )
        XCTAssertEqual(
            plan.accessibilityIdentifier, "login_language_button"
        )
        XCTAssertEqual(plan.labelKey, "shell.login.language_cd")
        XCTAssertEqual(plan.labelArgument, "Français")
        XCTAssertEqual(plan.pillCode, "FR")
        XCTAssertEqual(plan.minTouchTargetPt, 44)
    }

    func testSystemDefaultLabelsReactToSystemTag() {
        // Same selection (system default), different system
        // tag: label argument, pill code and subtitle all
        // re-resolve — nothing cached at first build.
        let english = Policy.languageButtonPlan(
            selectedTag: "", systemTag: "en"
        )
        let japanese = Policy.languageButtonPlan(
            selectedTag: "", systemTag: "ja"
        )
        XCTAssertEqual(english.labelArgument, "English")
        XCTAssertEqual(japanese.labelArgument, "日本語")
        XCTAssertEqual(english.pillCode, "EN")
        XCTAssertEqual(japanese.pillCode, "JA")
        XCTAssertEqual(
            Policy.systemDefaultSubtitle(
                systemTag: "ja", systemDisplayName: "Japanese"
            ),
            "日本語"
        )
    }

    @MainActor
    func testSessionLifecycleStoreSyncsRestoresAndClearsDraftInMemoryOnly() {
        let suiteName = "linkpoint.test.loginDraft.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let backend = MockKeychainBackend()
        let keychain = KeychainStore(backend: backend, logError: { _ in })

        var now: TimeInterval = 1_000
        let store = SessionLifecycleStore(defaults: defaults, keychain: keychain)
        store.nowProvider = { now }

        store.syncLoginDraft(
            gridKey: "agni",
            avatarName: "Alice Resident",
            password: "typed-secret-value",
            passwordVisible: true,
            passwordEditedManually: true,
            unlockedAccountKey: alice,
            customStartMode: true,
            customStartInput: "Ahern/128/128/30",
            start: "uri:Ahern&128&128&30"
        )

        // Plaintext password must never enter UserDefaults.
        let persistedValues = defaults.dictionaryRepresentation().values.compactMap { $0 as? String }
        XCTAssertFalse(persistedValues.contains { $0.contains("typed-secret-value") })

        let plan = store.restoreLoginDraftPlan(gridKey: "agni", avatarName: "alice resident")
        XCTAssertEqual(plan?.password, "typed-secret-value")
        XCTAssertEqual(plan?.passwordVisible, true)
        XCTAssertEqual(plan?.passwordEditedManually, true)
        XCTAssertNil(plan?.unlockedAccountKey)

        let customStart = store.currentLoginDraftCustomStart()
        XCTAssertEqual(customStart?.customStartMode, true)
        XCTAssertEqual(customStart?.customStartInput, "Ahern/128/128/30")
        if case .destination(let dest) = store.resolveRestoredLoginDestination(
            customStartMode: true,
            customStartInput: customStart?.customStartInput ?? "",
            start: customStart?.start ?? "last"
        ) {
            XCTAssertEqual(dest.region, "Ahern")
        } else {
            XCTFail("Expected restored custom destination")
        }

        // Backgrounding clears the draft immediately.
        store.scenePhaseChanged(.background)
        XCTAssertNil(store.restoreLoginDraftPlan(gridKey: "agni", avatarName: "Alice Resident"))
        XCTAssertNil(store.currentLoginDraftCustomStart())

        // Re-sync and verify 10-minute expiry clears the draft.
        store.syncLoginDraft(
            gridKey: "agni",
            avatarName: "Alice Resident",
            password: "expiring-password",
            passwordVisible: false,
            passwordEditedManually: true
        )
        now += Policy.defaultLifetimeSeconds + 1
        XCTAssertNil(store.restoreLoginDraftPlan(gridKey: "agni", avatarName: "Alice Resident"))

        // Re-sync and verify clearSavedPassword clears the draft.
        store.syncLoginDraft(
            gridKey: "agni",
            avatarName: "Alice Resident",
            password: "cleared-password",
            passwordVisible: false,
            passwordEditedManually: true
        )
        _ = store.clearSavedPassword(gridKey: "agni", avatarName: "Alice Resident")
        XCTAssertNil(store.restoreLoginDraftPlan(gridKey: "agni", avatarName: "Alice Resident"))
    }
}

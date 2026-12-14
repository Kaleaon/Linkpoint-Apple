// Mirror cycle 619 — iOS translation of Android PR #619
// (merge 377ad177, head d1953d9d) "Preserve login draft
// state across recreation and add language button
// accessibility", at contract/policy level in iOS
// parameters: single-window SwiftUI scene, scenePhase
// lifecycle, VoiceOver, iOS sandbox — no Android shell
// code copied.
//
// Contract mirrored:
// - A process-local, in-memory-only login form draft
//   (accountKey, password, passwordVisible,
//   passwordEditedManually, unlockedAccountKey) held by
//   the session host beside the login UI state, so a
//   plaintext password never enters saved state
//   (Android savedInstanceState/Prefs; here UserDefaults,
//   @SceneStorage/@AppStorage, state restoration, or a
//   plaintext Keychain item) yet survives view/scene
//   recreation such as a runtime language change.
// - Restore only when the draft's accountKey matches the
//   current "$gridKey|$name"; an empty key never matches.
// - The host draft is cleared after a successful
//   session connect, on account change, and when saved
//   passwords are cleared; syncing an empty draft stores
//   nothing (hasRestorableState gate).
// - selectedDest restoration resolves from the custom
//   start input in custom mode, else from a "uri:" start
//   location, else nil — a custom SLurl/region start no
//   longer resets to nil (and a spurious custom-start
//   error) across recreation.
// - The login language button carries a localised
//   accessibility label naming the active language
//   ("Language: %1$s", shell_login_language_cd), and
//   system-default language labels re-resolve when the
//   system locale changes (Android LocalConfiguration;
//   here the SwiftUI locale environment /
//   Locale.current — labels are a pure function of the
//   current system tag, never cached at first build).
//
// Credited, not duplicated: LoginView already keeps the
// password in @State only ("Passwords are never stored",
// SecureField, no saved-password store — K-U64-4) and
// already seeds customStartMode/customStartInput/
// selectedDest from a stored "uri:" start in init
// (cycle 74); AppLanguagePillPolicy (cycle 568) already
// pins the pill's login_language_button identifier, 44pt
// target, accessibility label key + active autonym value
// and pure resolveActive/pillCode/
// systemDefaultNativeName functions of the system tag;
// SlurlParser.parse is the shared destination parser.
//
// Origin defects NOT copied (docs/MIRROR-CYCLE-619.md):
// - Android's draft has no lifetime bound: the plaintext
//   password (and a restored biometric-unlocked state)
//   survives failed logins and indefinite backgrounding
//   until success/account-change. Here the draft carries
//   an expiry (default 10 minutes from last sync) and is
//   cleared when the scene backgrounds.
// - Android restores unlockedAccountKey across
//   recreation, so the biometric gate stays satisfied
//   without a fresh prompt while the saved password sits
//   in plaintext memory. Here an unlocked marker alone
//   never restores a password and never satisfies a
//   biometric gate after recreation; only a manually
//   edited password restores, and a saved-password
//   unlock must re-prompt.
// - Android syncs even an autofilled saved password into
//   the draft (passwordEditedManually == false but
//   password non-empty is "restorable"), duplicating a
//   Keystore secret into plain process memory. Here a
//   non-manually-edited password is not draft-restorable.
// - Android's "$gridKey|$name" key is ambiguous if a
//   grid key or name contained "|" and is case-sensitive
//   on the avatar name. Here the key is a structured
//   pair, compared with the name case-insensitively
//   (SL names are case-insensitive) and the grid key
//   exactly.
// - Android's resolveRestoredDestination collapses an
//   unparseable custom input to nil, indistinguishable
//   from "no destination". Here the outcome is typed so
//   the UI can show the custom-start error only for
//   genuinely invalid input.

import Foundation

/// Structured identity of the account a draft belongs
/// to: grid key (exact) + avatar name (case-insensitive,
/// whitespace-trimmed). Replaces Android's interpolated
/// "$gridKey|$name" string key.
struct LoginDraftAccountKey: Equatable {
    let gridKey: String
    let avatarName: String

    init(gridKey: String, avatarName: String) {
        self.gridKey = gridKey
        self.avatarName = avatarName
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// An empty grid key or empty name identifies no
    /// account and never matches (Android: empty
    /// accountKey never matches, including itself).
    var isValid: Bool { !gridKey.isEmpty && !avatarName.isEmpty }

    func matches(_ other: LoginDraftAccountKey) -> Bool {
        isValid && other.isValid
            && gridKey == other.gridKey
            && avatarName.lowercased() == other.avatarName.lowercased()
    }
}

/// In-memory-only login form draft. Deliberately not
/// Codable and never written to UserDefaults, scene
/// storage, state restoration or Keychain: the plaintext
/// password exists only in process memory, bounded by
/// `expiresAt`, and dies with the process.
struct LoginFormDraft: Equatable {
    let accountKey: LoginDraftAccountKey
    let password: String
    let passwordVisible: Bool
    let passwordEditedManually: Bool
    let unlockedAccountKey: LoginDraftAccountKey?
    /// Seconds since 1970 after which the draft must be
    /// treated as absent (defect fix: Android has none).
    let expiresAt: TimeInterval

    func isExpired(now: TimeInterval) -> Bool { now >= expiresAt }

    func matchesAccount(_ current: LoginDraftAccountKey) -> Bool {
        accountKey.matches(current)
    }

    /// Whether syncing this draft is worth storing.
    /// Unlike Android, a merely autofilled (not manually
    /// edited) password does not make the draft
    /// restorable, and an unlocked marker on its own is
    /// not restorable state either.
    var hasRestorableState: Bool {
        (passwordEditedManually && !password.isEmpty)
            || passwordVisible
    }
}

enum LoginDraftRestorePolicy {
    /// Default draft lifetime from last sync: long enough
    /// for a language change / scene recreation, short
    /// enough that a forgotten plaintext password does
    /// not linger for the process lifetime.
    static let defaultLifetimeSeconds: TimeInterval = 600

    /// What the login form should seed from a draft.
    struct RestorePlan: Equatable {
        let password: String
        let passwordVisible: Bool
        let passwordEditedManually: Bool
        /// Always nil after recreation: a biometric
        /// unlock never carries over (defect fix). The
        /// field exists so callers seed state from one
        /// plan instead of special-casing.
        let unlockedAccountKey: LoginDraftAccountKey?
        /// True when a saved-password biometric gate must
        /// prompt afresh before any saved password fills.
        let requiresFreshBiometricPrompt: Bool
    }

    /// Host-side store semantics (Android ViewerHost's
    /// @Volatile loginFormDraft + current/update/clear),
    /// as pure transitions over an optional draft.
    static func syncedDraft(
        accountKey: LoginDraftAccountKey,
        password: String,
        passwordVisible: Bool,
        passwordEditedManually: Bool,
        unlockedAccountKey: LoginDraftAccountKey?,
        now: TimeInterval,
        lifetimeSeconds: TimeInterval = defaultLifetimeSeconds
    ) -> LoginFormDraft? {
        let draft = LoginFormDraft(
            accountKey: accountKey,
            password: password,
            passwordVisible: passwordVisible,
            passwordEditedManually: passwordEditedManually,
            unlockedAccountKey: unlockedAccountKey,
            expiresAt: now + max(0, lifetimeSeconds)
        )
        return draft.hasRestorableState ? draft : nil
    }

    /// The draft for `accountKey`, or nil when absent,
    /// for another account, or expired. An expired draft
    /// is reported as absent; the caller clears it.
    static func currentDraft(
        _ draft: LoginFormDraft?,
        accountKey: LoginDraftAccountKey,
        now: TimeInterval
    ) -> LoginFormDraft? {
        guard let draft, draft.matchesAccount(accountKey),
              !draft.isExpired(now: now)
        else { return nil }
        return draft
    }

    /// Seed plan for a recreated login form. With no
    /// usable draft the caller falls back to its normal
    /// seeding (saved-password gate / empty password).
    /// With a draft, only a manually edited password
    /// restores; visibility restores with it, and the
    /// unlocked marker never does.
    static func restorePlan(
        draft: LoginFormDraft?,
        accountKey: LoginDraftAccountKey,
        hasSavedPassword: Bool,
        biometricGateEnabled: Bool,
        now: TimeInterval
    ) -> RestorePlan? {
        guard let usable = currentDraft(
            draft, accountKey: accountKey, now: now
        ) else { return nil }
        let restoredPassword = usable.passwordEditedManually
            ? usable.password : ""
        return RestorePlan(
            password: restoredPassword,
            passwordVisible: usable.passwordVisible
                && !restoredPassword.isEmpty,
            passwordEditedManually: usable.passwordEditedManually
                && !restoredPassword.isEmpty,
            unlockedAccountKey: nil,
            requiresFreshBiometricPrompt: biometricGateEnabled
                && hasSavedPassword
                && restoredPassword.isEmpty
        )
    }

    /// Events that must clear the host draft. Mirrors
    /// Android's clear-after-connect, clear-on-account-
    /// change and clear-on-clearing-saved-passwords, plus
    /// the iOS scene-background bound.
    enum ClearEvent: Equatable {
        case loginSucceeded
        case accountChanged
        case savedPasswordsCleared
        case sceneBackgrounded
        case draftExpired
    }

    static func shouldClear(on event: ClearEvent) -> Bool {
        switch event {
        case .loginSucceeded, .accountChanged,
             .savedPasswordsCleared, .sceneBackgrounded,
             .draftExpired:
            return true
        }
    }

    /// Account-change detection for the sync effect: the
    /// first sync after seeding (no previous key) is not
    /// a change and must not clear the just-restored
    /// draft; a later key that does not match the
    /// previous one is.
    static func isAccountChange(
        previous: LoginDraftAccountKey?,
        current: LoginDraftAccountKey
    ) -> Bool {
        guard let previous else { return false }
        return !previous.matches(current)
    }

    // MARK: Start destination restoration

    /// Typed outcome of destination restoration, where
    /// Android returns a bare nullable destination.
    enum RestoredDestination: Equatable {
        case destination(SlurlDestination)
        /// No custom/uri start: login uses the stored
        /// start choice (last/home/...) as-is.
        case none
        /// Custom mode with non-blank input that does not
        /// parse: the custom-start error belongs here,
        /// and only here.
        case invalidCustomInput
    }

    /// Android resolveRestoredDestination, typed: custom
    /// mode parses the custom input (even when the stored
    /// start is a uri:), a "uri:" start parses itself,
    /// anything else restores no destination. Blank
    /// custom input is `.none`, not an error — the user
    /// has not typed a destination yet.
    static func resolveRestoredDestination(
        customStartMode: Bool,
        customStartInput: String,
        start: String
    ) -> RestoredDestination {
        if customStartMode {
            let trimmed = customStartInput
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return .none }
            if let dest = SlurlParser.parse(customStartInput) {
                return .destination(dest)
            }
            return .invalidCustomInput
        }
        if start.lowercased().hasPrefix("uri:") {
            if let dest = SlurlParser.parse(start) {
                return .destination(dest)
            }
            return .invalidCustomInput
        }
        return .none
    }

    // MARK: Language button accessibility + reactivity

    /// Localisation key for the login language button's
    /// VoiceOver label, mirroring Android
    /// shell_login_language_cd ("Language: %1$s"). The
    /// format argument is the active language's autonym.
    static let languageButtonLabelKey = "shell.login.language_cd"

    struct LanguageButtonPlan: Equatable {
        let accessibilityIdentifier: String
        let labelKey: String
        /// Active language autonym, resolved from the
        /// selected tag against the *current* system tag.
        let labelArgument: String
        let pillCode: String
        let minTouchTargetPt: Double
    }

    /// Pure function of (selectedTag, systemTag): when
    /// the system locale changes and the view re-renders
    /// with the new tag, the label, pill code and
    /// system-default subtitle all re-resolve — nothing
    /// is cached from first build (Android's
    /// LocalConfiguration.current contract; iOS reads
    /// the locale environment / Locale.current at render
    /// time and passes its tag in).
    static func languageButtonPlan(
        selectedTag: String, systemTag: String
    ) -> LanguageButtonPlan {
        let pill = AppLanguagePillPolicy.pillPlan(
            selectedTag: selectedTag, systemTag: systemTag
        )
        return LanguageButtonPlan(
            accessibilityIdentifier: pill.accessibilityIdentifier,
            labelKey: languageButtonLabelKey,
            labelArgument: pill.accessibilityValue,
            pillCode: pill.code,
            minTouchTargetPt: pill.minTouchTargetPt
        )
    }

    /// System-default row subtitle for the picker,
    /// re-resolved per current system tag (credited to
    /// AppLanguagePillPolicy; pinned here as part of the
    /// #619 reactivity contract).
    static func systemDefaultSubtitle(
        systemTag: String, systemDisplayName: String
    ) -> String {
        AppLanguagePillPolicy.systemDefaultNativeName(
            systemTag: systemTag,
            systemDisplayName: systemDisplayName
        )
    }
}

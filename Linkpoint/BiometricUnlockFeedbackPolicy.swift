import Foundation

/// Structured UI and VoiceOver feedback for a `BiometricUnlockOutcome`.
struct BiometricUnlockFeedback: Equatable {
    /// Localized message key rendered inline and announced to VoiceOver.
    let messageKey: L10nKey
    /// VoiceOver live-region priority (`.assertive` for errors/unavailability, `.polite` for cancellation).
    let announcementPriority: LinkpointAnnouncementPriority
    /// Visual banner tone paired with the announcement priority.
    let bannerRole: AccessibleStatusBannerRole
    /// Whether the user can retry biometric unlock immediately (transient failure or cancellation).
    let canRetry: Bool
    /// Whether the saved password is missing from Keychain and the unlock button should be hidden.
    let shouldClearSavedPasswordAvailability: Bool
    /// Whether focus should move to the manual password field so the user can type their password.
    let shouldFocusPasswordField: Bool
}

/// User or lifecycle events that invalidate a previously shown biometric unlock feedback message.
enum BiometricUnlockFeedbackResetEvent: Equatable {
    case manualPasswordEdit
    case accountOrGridChanged
    case clearedSavedPassword
    case unlockStarted
    case loginOrReconnectSubmitted
}

/// Generation + in-flight guard for one saved-password unlock
/// attempt at a time (Android `BiometricUnlockAttemptGuard`,
/// e0eab023, mirror cycle 727). `begin` returns nil while a
/// prompt is already in flight, so a double-tap cannot launch
/// a second Face ID / Touch ID prompt; `complete` accepts a
/// callback only for the current generation and only while
/// the form still shows the attempt's account, so a stale
/// prompt can never write another account's password or
/// feedback. Value type, main-actor confined by its owner.
struct BiometricUnlockAttemptGuard: Equatable {
    private var generation = 0
    private var inFlightKey: String?

    mutating func begin(accountKey: String) -> Int? {
        guard inFlightKey == nil else { return nil }
        inFlightKey = accountKey
        generation += 1
        return generation
    }

    mutating func complete(
        attempt: Int,
        currentAccountKey: String
    ) -> Bool {
        guard attempt == generation else { return false }
        let accepted = inFlightKey == currentAccountKey
        inFlightKey = nil
        return accepted
    }
}

/// Shared policy mapping every `BiometricUnlockOutcome` case to localized inline feedback,
/// VoiceOver announcement priority, retry eligibility, and manual password-focus behavior
/// across both `LoginView` and `ReconnectRecoveryBannerView`.
enum BiometricUnlockFeedbackPolicy {
    /// Selecting a saved profile populates form fields and refreshes saved-password controls
    /// without automatically triggering biometric unlock or submitting login.
    static let autoUnlockOnProfileSelection = false

    /// Maps a `BiometricUnlockOutcome` to user-facing feedback, or `nil` when unlock succeeded.
    static func feedback(for outcome: BiometricUnlockOutcome) -> BiometricUnlockFeedback? {
        switch outcome {
        case .unlocked:
            return nil
        case .notFound:
            return BiometricUnlockFeedback(
                messageKey: L10n.Shell.Login.biometricUnlockNotFound,
                announcementPriority: .assertive,
                bannerRole: .error,
                canRetry: false,
                shouldClearSavedPasswordAvailability: true,
                shouldFocusPasswordField: true
            )
        case .cancelled:
            return BiometricUnlockFeedback(
                messageKey: L10n.Shell.Login.biometricUnlockCancelled,
                announcementPriority: .polite,
                bannerRole: .status,
                canRetry: true,
                shouldClearSavedPasswordAvailability: false,
                shouldFocusPasswordField: true
            )
        case .unavailable:
            return BiometricUnlockFeedback(
                messageKey: L10n.Shell.Login.biometricUnlockUnavailable,
                announcementPriority: .assertive,
                bannerRole: .error,
                canRetry: false,
                shouldClearSavedPasswordAvailability: false,
                shouldFocusPasswordField: true
            )
        case .failed(let reason):
            return BiometricUnlockFeedback(
                messageKey: messageKey(for: reason),
                announcementPriority: .assertive,
                bannerRole: .error,
                canRetry: true,
                shouldClearSavedPasswordAvailability: false,
                shouldFocusPasswordField: true
            )
        }
    }

    /// Localized message per failure category (session
    /// 1489): lockout and mismatch get their own wording
    /// instead of collapsing into the generic failure;
    /// every category stays retryable because retrying a
    /// lockout presents the device-passcode fallback.
    static func messageKey(
        for reason: BiometricUnlockFailureReason
    ) -> L10nKey {
        switch reason {
        case .lockout:
            return L10n.Shell.Login.biometricUnlockLockout
        case .mismatch:
            return L10n.Shell.Login.biometricUnlockMismatch
        case .generic:
            return L10n.Shell.Login.biometricUnlockFailed
        }
    }

    /// Restores feedback persisted across scene/process
    /// recreation from its message-key raw value (Android
    /// `feedbackForMessageName`, 9924e50a, mirror cycle
    /// 728). Unknown or absent values restore to no
    /// feedback rather than guessing a message.
    static func feedback(
        forMessageKeyRawValue rawValue: String?
    ) -> BiometricUnlockFeedback? {
        guard let rawValue else { return nil }
        let outcomes: [BiometricUnlockOutcome] = [
            .notFound, .cancelled, .unavailable,
            .failed(.lockout), .failed(.mismatch),
            .failed(.generic),
        ]
        return outcomes.lazy
            .compactMap { feedback(for: $0) }
            .first { $0.messageKey.rawValue == rawValue }
    }

    /// Next announce-once token for genuinely new
    /// feedback: monotonic and never 0 (0 means "no
    /// feedback yet"), so a repeat of the identical
    /// failure still re-announces, while a banner
    /// restored with its old token does not.
    static func nextAnnouncementToken(current: Int) -> Int {
        current == Int.max || current < 0 ? 1 : current + 1
    }

    /// True only for feedback created in this scene
    /// instance: a token equal to the one restored at
    /// first appearance was already announced before
    /// recreation and must not re-announce.
    static func shouldAnnounce(
        token: Int, restoredToken: Int
    ) -> Bool {
        token != 0 && token != restoredToken
    }

    /// Clears stale biometric unlock feedback when the user edits the password,
    /// switches accounts/grids, clears saved credentials, or starts a new unlock/login attempt.
    static func reduce(
        current: BiometricUnlockFeedback?,
        event: BiometricUnlockFeedbackResetEvent
    ) -> BiometricUnlockFeedback? {
        switch event {
        case .manualPasswordEdit,
             .accountOrGridChanged,
             .clearedSavedPassword,
             .unlockStarted,
             .loginOrReconnectSubmitted:
            return nil
        }
    }
}

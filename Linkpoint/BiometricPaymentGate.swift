import Foundation
import SwiftUI
#if canImport(LocalAuthentication)
    import LocalAuthentication
#endif

// MARK: - Biometric payment gate, iOS (mirror cycle 709, G-708-1)

//
// Android 10b9dccd gated Linden payment dismissal during
// biometric authentication: canDismiss=!authenticating, blocked
// feedback instead of silence, Back/Cancel disabled while the
// prompt is up, and a generation guard so a success arriving
// after dismissal or from a superseded prompt never transmits.
// The gate decision itself is Android BiometricGatePolicy:
// opt-in enabled flag, L$ threshold (default 100, clamped
// 0...100000, 0 gates every payment), capability check, and a
// clean fallback (transmit without prompting) when no biometric
// or device credential is enrolled, so an unenrolled device is
// never dead-ended.
//
// iOS parameters, never an Android/macOS copy:
// - Face ID / Touch ID with device-passcode fallback via
//   LocalAuthentication `.deviceOwnerAuthentication`, the same
//   policy the saved-password unlock already evaluates
//   (KeychainStore); NSFaceIDUsageDescription is already in
//   Info.plist. No new entitlement: LocalAuthentication needs
//   none, and the single-window sheet stays the host.
// - Touch sheet dismissal: while the prompt is up the commerce
//   confirmation locks (canDismiss false, swipe already locked
//   on the confirm step, Escape routes to blocked feedback per
//   cycle 708, Close/Back/Confirm disabled).
// - The enabled flag defaults off (opt-in); session 1449 adds
//   the Settings toggle + threshold picker that write the
//   preference store below, so behaviour is unchanged until
//   the user turns it on.

/// Device capability for biometric or passcode confirmation.
enum BiometricPaymentCapability: Equatable {
    case available
    case noneEnrolled
    case noHardware
    case unavailable

    var isAvailable: Bool {
        self == .available
    }
}

/// Pure decision before invoking the system prompt.
enum BiometricPaymentGateDecision: Equatable {
    /// Gate disabled or threshold not reached.
    case allowDirectly
    /// Gate active and the device can authenticate.
    case requirePrompt
    /// Gate active but nothing is enrolled. Payment callers
    /// fall back cleanly instead of dead-ending the payment;
    /// saved-credential callers must fail closed (see
    /// `blocksCredentialRelease`) so removing Face ID / Touch
    /// ID and the passcode never silently downgrades the
    /// unlock gate (Android e0eab023, mirror cycle 727).
    case fallbackUnavailable(BiometricPaymentCapability)

    /// Payment semantics: only `requirePrompt` waits.
    var shouldProceedWithoutPrompt: Bool {
        self != .requirePrompt
    }

    /// Saved-credential semantics: a stored password must not
    /// be released without a successful prompt, so both
    /// `requirePrompt` and `fallbackUnavailable` block. Only
    /// `allowDirectly` (gate disabled / nothing stored)
    /// releases.
    var blocksCredentialRelease: Bool {
        self != .allowDirectly
    }
}

/// Result delivered by `BiometricPaymentGate.authenticate`.
enum BiometricPaymentAuthResult: Equatable {
    case succeeded
    case cancelled
    case failed(String)
    case notAvailable(BiometricPaymentCapability)
}

/// Pure rules for the L$ payment biometric gate, mirroring
/// Android `BiometricGatePolicy.evaluatePaymentGate`.
enum BiometricPaymentGatePolicy {
    static let defaultThresholdLinden = 100
    static let minThresholdLinden = 0
    static let maxThresholdLinden = 100_000
    static let thresholdPresetsLinden = [0, 50, 100, 250, 500, 1000]

    static func clampThreshold(_ value: Int) -> Int {
        min(max(value, minThresholdLinden), maxThresholdLinden)
    }

    /// Picker options for a stored threshold: the presets, plus
    /// the stored value itself when it is not a preset, so a
    /// threshold written by another build never renders as
    /// "nothing selected" or gets silently snapped.
    static func thresholdOptions(current: Int) -> [Int] {
        Array(Set(thresholdPresetsLinden + [clampThreshold(current)]))
            .sorted()
    }

    /// A threshold of 0 gates every payment when enabled;
    /// amounts below the threshold proceed directly.
    static func evaluate(
        enabled: Bool,
        amountLinden: Int,
        thresholdLinden: Int,
        capability: BiometricPaymentCapability
    ) -> BiometricPaymentGateDecision {
        guard enabled else { return .allowDirectly }
        guard amountLinden >= clampThreshold(thresholdLinden) else {
            return .allowDirectly
        }
        guard capability.isAvailable else {
            return .fallbackUnavailable(capability)
        }
        return .requirePrompt
    }

    /// Saved-account unlock gate, mirroring Android
    /// `BiometricGatePolicy.evaluateSavedAccountGate`. The
    /// decision value is shared with the payment gate; the
    /// caller distinction is `blocksCredentialRelease`:
    /// unavailable authentication fails closed for a saved
    /// credential while payments keep their clean fallback.
    /// The live evaluator already returns `.unavailable`
    /// without reading the Keychain when the device cannot
    /// evaluate `.deviceOwnerAuthentication`; this pins the
    /// contract so no future release site can treat
    /// `fallbackUnavailable` as permission.
    static func evaluateSavedAccount(
        enabled: Bool,
        hasSavedCredential: Bool,
        capability: BiometricPaymentCapability
    ) -> BiometricPaymentGateDecision {
        guard enabled, hasSavedCredential else {
            return .allowDirectly
        }
        guard capability.isAvailable else {
            return .fallbackUnavailable(capability)
        }
        return .requirePrompt
    }

    /// Prompt-launch failure message (Android db35c43c):
    /// a system message wins verbatim; a missing or blank
    /// one falls back to the localized launch-failure
    /// string instead of an empty banner (or hardcoded
    /// English) in the payment sheet.
    static func failureMessage(
        systemMessage: String?,
        launchFailedFallback: String
    ) -> String {
        if let systemMessage,
           !systemMessage.trimmingCharacters(
               in: .whitespacesAndNewlines
           ).isEmpty {
            return systemMessage
        }
        return launchFailedFallback
    }
}

/// Generation guard for one payment sheet's biometric prompt
/// (Android `BiometricPaymentAttemptGuard`): a callback may
/// transmit only while its attempt is still the latest and the
/// sheet has not been dismissed or disposed, so closing the
/// sheet can never leave a payment to fire behind the user's
/// back. Value type held in view state; main-actor confined by
/// the sheet that owns it.
struct BiometricPaymentAttemptGuard: Equatable {
    private var generation = 0
    private var invalidated = false

    mutating func begin() -> Int {
        generation += 1
        return generation
    }

    mutating func invalidate() {
        invalidated = true
        generation += 1
    }

    func isCurrent(_ attempt: Int) -> Bool {
        !invalidated && attempt == generation
    }
}

/// Persisted gate preference. Defaults off (opt-in, matching
/// Android's enabled flag) with the Android default threshold;
/// `BiometricPaymentSettingsView` writes these keys.
struct BiometricPaymentGatePreference: Equatable {
    static let enabledKey = "biometricPaymentConfirmEnabled"
    static let thresholdKey = "biometricPaymentThresholdLinden"

    var enabled: Bool
    var thresholdLinden: Int

    static func load(
        defaults: UserDefaults = .standard
    ) -> BiometricPaymentGatePreference {
        BiometricPaymentGatePreference(
            enabled: defaults.bool(forKey: enabledKey),
            thresholdLinden: BiometricPaymentGatePolicy.clampThreshold(
                defaults.object(forKey: thresholdKey) as? Int
                    ?? BiometricPaymentGatePolicy.defaultThresholdLinden
            )
        )
    }

    /// Session 1448: the writer half of the seam, for the
    /// settings toggle + threshold picker. The threshold is
    /// clamped on write as well as on read, so a picker can
    /// never persist an out-of-range value the gate would
    /// silently reinterpret.
    func save(defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: Self.enabledKey)
        defaults.set(
            BiometricPaymentGatePolicy.clampThreshold(thresholdLinden),
            forKey: Self.thresholdKey
        )
    }
}

/// `LocalAuthentication` host: capability probe plus one
/// `.deviceOwnerAuthentication` prompt (Face ID / Touch ID,
/// passcode fallback), mirroring the saved-password evaluator
/// in KeychainStore.
enum BiometricPaymentGate {
    static func capability() -> BiometricPaymentCapability {
        #if canImport(LocalAuthentication)
            let context = LAContext()
            var error: NSError?
            if context.canEvaluatePolicy(
                .deviceOwnerAuthentication,
                error: &error
            ) {
                return .available
            }
            switch (error as? LAError)?.code {
            case .biometryNotEnrolled, .passcodeNotSet:
                return .noneEnrolled
            case .biometryNotAvailable:
                return .noHardware
            default:
                return .unavailable
            }
        #else
            return .unavailable
        #endif
    }

    static func authenticate(
        reason: String,
        locale: Locale = .current
    ) async -> BiometricPaymentAuthResult {
        let current = capability()
        guard current.isAvailable else {
            return .notAvailable(current)
        }
        #if canImport(LocalAuthentication)
            let context = LAContext()
            do {
                let authenticated = try await context.evaluatePolicy(
                    .deviceOwnerAuthentication,
                    localizedReason: reason
                )
                return authenticated ? .succeeded : .cancelled
            } catch let error as LAError {
                switch error.code {
                case .userCancel, .appCancel, .systemCancel, .userFallback:
                    return .cancelled
                case .biometryNotAvailable, .biometryNotEnrolled,
                     .passcodeNotSet:
                    return .notAvailable(capability())
                default:
                    return .failed(
                        BiometricPaymentGatePolicy.failureMessage(
                            systemMessage: error.localizedDescription,
                            launchFailedFallback: L10n.Shell.Payment
                                .biometricLaunchFailed
                                .localized(in: locale)
                        )
                    )
                }
            } catch {
                return .failed(
                    BiometricPaymentGatePolicy.failureMessage(
                        systemMessage: error.localizedDescription,
                        launchFailedFallback: L10n.Shell.Payment
                            .biometricLaunchFailed
                            .localized(in: locale)
                    )
                )
            }
        #else
            return .notAvailable(.unavailable)
        #endif
    }
}

// MARK: - Settings surface (session 1449)

/// Settings -> Payment security: the opt-in toggle and L$
/// threshold picker for the gate above. Every change saves
/// immediately through `BiometricPaymentGatePreference.save`
/// (threshold clamped on write); there is no draft to lose on
/// swipe-down. When the device cannot authenticate, the note
/// says so honestly and the gate's clean fallback applies --
/// payments are never blocked by an unenrolled device.
struct BiometricPaymentSettingsView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var preference = BiometricPaymentGatePreference.load()

    var body: some View {
        content
            .linkpointSheetChrome(
                title: L10n.Shell.Payment.biometricConfirmTitle,
                embeddedInNavigationStack: embeddedInNavigationStack
            )
    }

    private var content: some View {
        Form {
            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.Payment.biometricConfirmTitle
                        .localized(in: locale),
                    isOn: Binding(
                        get: { preference.enabled },
                        set: { enabled in
                            preference.enabled = enabled
                            preference.save()
                        }
                    ),
                    summary: L10n.Shell.Payment.biometricConfirmSummary
                        .localized(in: locale),
                    accessibilityIdentifier: "settings_biometric_payment_toggle"
                )
                if !BiometricPaymentGate.capability().isAvailable {
                    Text(L10n.Shell.Payment.biometricUnavailableNote.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                ForEach(
                    BiometricPaymentGatePolicy.thresholdOptions(
                        current: preference.thresholdLinden
                    ),
                    id: \.self
                ) { amount in
                    AccessibleRadioRow(
                        title: thresholdTitle(amount),
                        isSelected: preference.thresholdLinden == amount,
                        onSelect: {
                            preference.thresholdLinden = amount
                            preference.save()
                        },
                        enabled: preference.enabled
                    )
                    .accessibilityIdentifier(
                        "settings_biometric_threshold_\(amount)"
                    )
                }
            } header: {
                Text(L10n.Shell.Payment.biometricThresholdTitle.key)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
    }

    private func thresholdTitle(_ amount: Int) -> String {
        if amount == 0 {
            return L10n.Shell.Payment.biometricThresholdEvery
                .localized(in: locale)
        }
        return L10n.Shell.Payment.biometricThresholdAmount.formatted(
            in: locale,
            ["amount": "\(amount)"]
        )
    }
}

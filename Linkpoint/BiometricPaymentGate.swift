import Foundation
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
// - The enabled flag defaults off and no settings toggle exists
//   yet, so behaviour is unchanged until that toggle lands; the
//   preference store below is the seam it will write.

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
    /// Gate active but nothing is enrolled; the caller falls
    /// back cleanly instead of dead-ending the payment.
    case fallbackUnavailable(BiometricPaymentCapability)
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
/// the settings toggle that writes these keys is still owed.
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
        reason: String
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
                    return .failed(error.localizedDescription)
                }
            } catch {
                return .failed(error.localizedDescription)
            }
        #else
            return .notAvailable(.unavailable)
        #endif
    }
}

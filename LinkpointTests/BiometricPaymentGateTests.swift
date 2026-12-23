import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 709 (G-708-1): Android BiometricGatePolicy +
/// BiometricPaymentAttemptGuard vectors in iOS parameters.
final class BiometricPaymentGateTests: XCTestCase {
    func testDisabledGateAllowsDirectly() {
        XCTAssertEqual(
            BiometricPaymentGatePolicy.evaluate(
                enabled: false,
                amountLinden: 10_000,
                thresholdLinden: 0,
                capability: .available
            ),
            .allowDirectly
        )
    }

    func testBelowThresholdAllowsDirectly() {
        XCTAssertEqual(
            BiometricPaymentGatePolicy.evaluate(
                enabled: true,
                amountLinden: 99,
                thresholdLinden: 100,
                capability: .available
            ),
            .allowDirectly
        )
    }

    func testAtThresholdRequiresPrompt() {
        XCTAssertEqual(
            BiometricPaymentGatePolicy.evaluate(
                enabled: true,
                amountLinden: 100,
                thresholdLinden: 100,
                capability: .available
            ),
            .requirePrompt
        )
    }

    func testZeroThresholdGatesEveryPayment() {
        XCTAssertEqual(
            BiometricPaymentGatePolicy.evaluate(
                enabled: true,
                amountLinden: 1,
                thresholdLinden: 0,
                capability: .available
            ),
            .requirePrompt
        )
    }

    func testUnenrolledFallsBackInsteadOfDeadEnding() {
        XCTAssertEqual(
            BiometricPaymentGatePolicy.evaluate(
                enabled: true,
                amountLinden: 500,
                thresholdLinden: 100,
                capability: .noneEnrolled
            ),
            .fallbackUnavailable(.noneEnrolled)
        )
        XCTAssertEqual(
            BiometricPaymentGatePolicy.evaluate(
                enabled: true,
                amountLinden: 500,
                thresholdLinden: 100,
                capability: .noHardware
            ),
            .fallbackUnavailable(.noHardware)
        )
    }

    func testThresholdClampsToAndroidBounds() {
        XCTAssertEqual(BiometricPaymentGatePolicy.clampThreshold(-5), 0)
        XCTAssertEqual(
            BiometricPaymentGatePolicy.clampThreshold(999_999),
            100_000
        )
        XCTAssertEqual(BiometricPaymentGatePolicy.clampThreshold(250), 250)
        XCTAssertEqual(
            BiometricPaymentGatePolicy.thresholdPresetsLinden,
            [0, 50, 100, 250, 500, 1000]
        )
    }

    func testAttemptGuardDropsSupersededAndPostDismissalCallbacks() {
        var guardState = BiometricPaymentAttemptGuard()
        let first = guardState.begin()
        XCTAssertTrue(guardState.isCurrent(first))

        // A newer prompt supersedes the earlier attempt.
        let second = guardState.begin()
        XCTAssertFalse(guardState.isCurrent(first))
        XCTAssertTrue(guardState.isCurrent(second))

        // Dismissal/disposal invalidates the in-flight attempt
        // for good: a late success must never transmit.
        guardState.invalidate()
        XCTAssertFalse(guardState.isCurrent(second))
        XCTAssertFalse(guardState.isCurrent(guardState.begin()))
    }

    func testThresholdOptionsKeepPresetsAndStoredValue() {
        XCTAssertEqual(
            BiometricPaymentGatePolicy.thresholdOptions(current: 100),
            [0, 50, 100, 250, 500, 1000]
        )
        // A stored non-preset threshold stays selectable instead
        // of rendering as nothing selected.
        XCTAssertEqual(
            BiometricPaymentGatePolicy.thresholdOptions(current: 75),
            [0, 50, 75, 100, 250, 500, 1000]
        )
        XCTAssertEqual(
            BiometricPaymentGatePolicy.thresholdOptions(current: 999_999),
            [0, 50, 100, 250, 500, 1000, 100_000]
        )
    }

    func testSavedAccountGateFailsClosedWhenUnavailable() {
        // Mirror cycle 727 (Android e0eab023): unavailable
        // authentication blocks saved-credential release even
        // though the same decision lets a payment proceed
        // without a prompt.
        for capability in [
            BiometricPaymentCapability.noneEnrolled,
            .noHardware,
            .unavailable,
        ] {
            let decision = BiometricPaymentGatePolicy
                .evaluateSavedAccount(
                    enabled: true,
                    hasSavedCredential: true,
                    capability: capability
                )
            XCTAssertEqual(decision, .fallbackUnavailable(capability))
            XCTAssertTrue(decision.shouldProceedWithoutPrompt)
            XCTAssertTrue(decision.blocksCredentialRelease)
        }
        let prompt = BiometricPaymentGatePolicy.evaluateSavedAccount(
            enabled: true,
            hasSavedCredential: true,
            capability: .available
        )
        XCTAssertEqual(prompt, .requirePrompt)
        XCTAssertFalse(prompt.shouldProceedWithoutPrompt)
        XCTAssertTrue(prompt.blocksCredentialRelease)
        // Only a disabled gate or nothing stored releases.
        for decision in [
            BiometricPaymentGatePolicy.evaluateSavedAccount(
                enabled: false,
                hasSavedCredential: true,
                capability: .noneEnrolled
            ),
            BiometricPaymentGatePolicy.evaluateSavedAccount(
                enabled: true,
                hasSavedCredential: false,
                capability: .noneEnrolled
            ),
        ] {
            XCTAssertEqual(decision, .allowDirectly)
            XCTAssertFalse(decision.blocksCredentialRelease)
        }
    }

    func testPreferenceSaveLoadRoundtripClampsThreshold() {
        let suite = "BiometricPaymentGateTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        // Unwritten keys keep the opt-in-off defaults.
        let initial = BiometricPaymentGatePreference.load(defaults: defaults)
        XCTAssertFalse(initial.enabled)
        XCTAssertEqual(
            initial.thresholdLinden,
            BiometricPaymentGatePolicy.defaultThresholdLinden
        )

        BiometricPaymentGatePreference(enabled: true, thresholdLinden: 250)
            .save(defaults: defaults)
        let saved = BiometricPaymentGatePreference.load(defaults: defaults)
        XCTAssertTrue(saved.enabled)
        XCTAssertEqual(saved.thresholdLinden, 250)

        // Out-of-range writes clamp instead of persisting raw.
        BiometricPaymentGatePreference(enabled: true, thresholdLinden: 999_999)
            .save(defaults: defaults)
        XCTAssertEqual(
            BiometricPaymentGatePreference.load(defaults: defaults)
                .thresholdLinden,
            BiometricPaymentGatePolicy.maxThresholdLinden
        )
    }
}

final class BiometricLaunchFailureMessageTests: XCTestCase {
    private let fallback = "Unable to launch biometric prompt."

    func testSystemMessageWinsVerbatim() {
        XCTAssertEqual(
            BiometricPaymentGatePolicy.failureMessage(
                systemMessage: "Biometry is locked out.",
                launchFailedFallback: fallback
            ),
            "Biometry is locked out."
        )
        XCTAssertEqual(
            BiometricPaymentGatePolicy.failureMessage(
                systemMessage: "  spaced  ",
                launchFailedFallback: fallback
            ),
            "  spaced  "
        )
    }

    func testMissingOrBlankSystemMessageUsesFallback() {
        for system in [nil, "", "   ", "\n\t "] as [String?] {
            XCTAssertEqual(
                BiometricPaymentGatePolicy.failureMessage(
                    systemMessage: system,
                    launchFailedFallback: fallback
                ),
                fallback
            )
        }
    }

    func testLaunchFailedKeyIsTyped() {
        XCTAssertEqual(
            L10n.Shell.Payment.biometricLaunchFailed.rawValue,
            "shell_biometric_launch_failed"
        )
        XCTAssertTrue(
            L10n.Shell.Payment.allKeys.contains(
                L10n.Shell.Payment.biometricLaunchFailed
            )
        )
    }
}

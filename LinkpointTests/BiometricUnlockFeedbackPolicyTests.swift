import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BiometricUnlockFeedbackPolicyTests: XCTestCase {
    private static let supportedLocales = [
        "en", "es", "fr", "de", "it", "pt-BR", "ru", "ja", "ko", "zh-Hans", "ar",
    ]

    func testUnlockedOutcomeProducesNoFeedback() {
        XCTAssertNil(BiometricUnlockFeedbackPolicy.feedback(for: .unlocked("secret-password")))
    }

    func testNotFoundFeedbackIsAssertiveClearsAvailabilityAndFocusesPassword() {
        let feedback = BiometricUnlockFeedbackPolicy.feedback(for: .notFound)
        XCTAssertEqual(
            feedback,
            BiometricUnlockFeedback(
                messageKey: L10n.Shell.Login.biometricUnlockNotFound,
                announcementPriority: .assertive,
                bannerRole: .error,
                canRetry: false,
                shouldClearSavedPasswordAvailability: true,
                shouldFocusPasswordField: true
            )
        )
        XCTAssertEqual(feedback?.bannerRole.priority, feedback?.announcementPriority)
    }

    func testCancelledFeedbackIsPoliteRetryableAndFocusesPassword() {
        let feedback = BiometricUnlockFeedbackPolicy.feedback(for: .cancelled)
        XCTAssertEqual(
            feedback,
            BiometricUnlockFeedback(
                messageKey: L10n.Shell.Login.biometricUnlockCancelled,
                announcementPriority: .polite,
                bannerRole: .status,
                canRetry: true,
                shouldClearSavedPasswordAvailability: false,
                shouldFocusPasswordField: true
            )
        )
        XCTAssertEqual(feedback?.bannerRole.priority, feedback?.announcementPriority)
    }

    func testUnavailableFeedbackIsAssertiveNonRetryableAndFocusesPassword() {
        let feedback = BiometricUnlockFeedbackPolicy.feedback(for: .unavailable)
        XCTAssertEqual(
            feedback,
            BiometricUnlockFeedback(
                messageKey: L10n.Shell.Login.biometricUnlockUnavailable,
                announcementPriority: .assertive,
                bannerRole: .error,
                canRetry: false,
                shouldClearSavedPasswordAvailability: false,
                shouldFocusPasswordField: true
            )
        )
        XCTAssertEqual(feedback?.bannerRole.priority, feedback?.announcementPriority)
    }

    func testFailedFeedbackIsAssertiveRetryableAndFocusesPassword() {
        let feedback = BiometricUnlockFeedbackPolicy.feedback(for: .failed(.generic))
        XCTAssertEqual(
            feedback,
            BiometricUnlockFeedback(
                messageKey: L10n.Shell.Login.biometricUnlockFailed,
                announcementPriority: .assertive,
                bannerRole: .error,
                canRetry: true,
                shouldClearSavedPasswordAvailability: false,
                shouldFocusPasswordField: true
            )
        )
        XCTAssertEqual(feedback?.bannerRole.priority, feedback?.announcementPriority)
    }

    func testLockoutAndMismatchFeedbackUseOwnKeys() {
        // Session 1489 (Android 3c2d6b85 categories, iOS
        // terms): lockout/mismatch wording is distinct from
        // the generic failure and from each other, stays
        // assertive/retryable, and restores from its key.
        let lockout = BiometricUnlockFeedbackPolicy.feedback(
            for: .failed(.lockout)
        )
        XCTAssertEqual(
            lockout?.messageKey,
            L10n.Shell.Login.biometricUnlockLockout
        )
        let mismatch = BiometricUnlockFeedbackPolicy.feedback(
            for: .failed(.mismatch)
        )
        XCTAssertEqual(
            mismatch?.messageKey,
            L10n.Shell.Login.biometricUnlockMismatch
        )
        for feedback in [lockout, mismatch] {
            XCTAssertEqual(feedback?.announcementPriority, .assertive)
            XCTAssertEqual(feedback?.bannerRole, .error)
            XCTAssertEqual(feedback?.canRetry, true)
            XCTAssertEqual(
                feedback?.shouldClearSavedPasswordAvailability,
                false
            )
            XCTAssertEqual(feedback?.shouldFocusPasswordField, true)
            XCTAssertEqual(
                BiometricUnlockFeedbackPolicy.feedback(
                    forMessageKeyRawValue: feedback?.messageKey.rawValue
                ),
                feedback
            )
        }
    }

    func testAllFailureOutcomesProduceDistinctKeys() {
        let outcomes: [BiometricUnlockOutcome] = [.notFound, .cancelled, .unavailable, .failed(.lockout), .failed(.mismatch), .failed(.generic)]
        let keys = outcomes.compactMap { BiometricUnlockFeedbackPolicy.feedback(for: $0)?.messageKey }
        XCTAssertEqual(keys.count, outcomes.count)
        XCTAssertEqual(Set(keys).count, outcomes.count)
    }

    func testResetEventsClearStaleFeedback() {
        let initial = BiometricUnlockFeedbackPolicy.feedback(for: .failed(.generic))
        XCTAssertNotNil(initial)

        let events: [BiometricUnlockFeedbackResetEvent] = [
            .manualPasswordEdit,
            .accountOrGridChanged,
            .clearedSavedPassword,
            .unlockStarted,
            .loginOrReconnectSubmitted,
        ]
        for event in events {
            XCTAssertNil(
                BiometricUnlockFeedbackPolicy.reduce(current: initial, event: event),
                "Expected event \(event) to clear stale biometric unlock feedback"
            )
            XCTAssertNil(
                BiometricUnlockFeedbackPolicy.reduce(current: nil, event: event),
                "Expected event \(event) to keep nil feedback nil"
            )
        }
    }

    func testAttemptGuardRejectsDoubleLaunchAndStaleCallbacks() {
        // Mirror cycle 727 (Android e0eab023 vectors).
        var guardState = BiometricUnlockAttemptGuard()
        let first = guardState.begin(accountKey: "agni|alice resident")
        XCTAssertNotNil(first)
        XCTAssertNil(
            guardState.begin(accountKey: "agni|alice resident")
        )
        XCTAssertFalse(
            guardState.complete(
                attempt: first!,
                currentAccountKey: "agni|bob resident"
            )
        )
        let second = guardState.begin(accountKey: "agni|bob resident")
        XCTAssertNotNil(second)
        XCTAssertNotEqual(second, first)
        XCTAssertFalse(
            guardState.complete(
                attempt: first!,
                currentAccountKey: "agni|bob resident"
            )
        )
        XCTAssertTrue(
            guardState.complete(
                attempt: second!,
                currentAccountKey: "agni|bob resident"
            )
        )
    }

    func testFeedbackRestoresFromPersistedMessageKey() {
        // Mirror cycle 728 (Android 9924e50a vectors).
        let outcomes: [BiometricUnlockOutcome] = [
            .notFound, .cancelled, .unavailable, .failed(.lockout), .failed(.mismatch), .failed(.generic),
        ]
        for outcome in outcomes {
            let feedback = BiometricUnlockFeedbackPolicy
                .feedback(for: outcome)
            let restored = BiometricUnlockFeedbackPolicy
                .feedback(
                    forMessageKeyRawValue: feedback?.messageKey.rawValue
                )
            XCTAssertEqual(restored, feedback)
        }
        XCTAssertNil(
            BiometricUnlockFeedbackPolicy
                .feedback(forMessageKeyRawValue: nil)
        )
        XCTAssertNil(
            BiometricUnlockFeedbackPolicy
                .feedback(forMessageKeyRawValue: "NOPE")
        )
    }

    func testAnnouncementTokenIsMonotonicAndNeverZero() {
        XCTAssertEqual(
            BiometricUnlockFeedbackPolicy
                .nextAnnouncementToken(current: 0), 1
        )
        XCTAssertEqual(
            BiometricUnlockFeedbackPolicy
                .nextAnnouncementToken(current: 1), 2
        )
        XCTAssertEqual(
            BiometricUnlockFeedbackPolicy
                .nextAnnouncementToken(current: Int.max), 1
        )
        XCTAssertEqual(
            BiometricUnlockFeedbackPolicy
                .nextAnnouncementToken(current: -5), 1
        )
    }

    func testRestoredFeedbackDoesNotReannounceButNewFailureDoes() {
        XCTAssertTrue(
            BiometricUnlockFeedbackPolicy
                .shouldAnnounce(token: 1, restoredToken: 0)
        )
        XCTAssertFalse(
            BiometricUnlockFeedbackPolicy
                .shouldAnnounce(token: 1, restoredToken: 1)
        )
        let repeatToken = BiometricUnlockFeedbackPolicy
            .nextAnnouncementToken(current: 1)
        XCTAssertTrue(
            BiometricUnlockFeedbackPolicy
                .shouldAnnounce(token: repeatToken, restoredToken: 1)
        )
        XCTAssertFalse(
            BiometricUnlockFeedbackPolicy
                .shouldAnnounce(token: 0, restoredToken: 0)
        )
    }

    func testProfileSelectionNeverAutoUnlocks() {
        XCTAssertFalse(BiometricUnlockFeedbackPolicy.autoUnlockOnProfileSelection)
    }

    func testAllFeedbackKeysExistInL10nAndCatalogAcrossSupportedLocales() throws {
        let keys = [
            L10n.Shell.Login.biometricUnlockCancelled,
            L10n.Shell.Login.biometricUnlockFailed,
            L10n.Shell.Login.biometricUnlockNotFound,
            L10n.Shell.Login.biometricUnlockUnavailable,
        ]
        for key in keys {
            XCTAssertTrue(
                L10n.Shell.Login.allKeys.contains(key),
                "Expected \(key.rawValue) in L10n.Shell.Login.allKeys"
            )
        }

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogURL = repoRoot.appendingPathComponent("Linkpoint/Localizable.xcstrings")
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            throw XCTSkip("Localizable.xcstrings not accessible via #filePath in this test environment")
        }

        let data = try Data(contentsOf: catalogURL)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: Any])

        for key in keys {
            let entry = try XCTUnwrap(
                strings[key.rawValue] as? [String: Any],
                "Missing catalog entry for \(key.rawValue)"
            )
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any])
            for locale in Self.supportedLocales {
                let locEntry = try XCTUnwrap(
                    localizations[locale] as? [String: Any],
                    "Missing locale '\(locale)' for \(key.rawValue)"
                )
                let unit = try XCTUnwrap(locEntry["stringUnit"] as? [String: Any])
                let value = try XCTUnwrap(unit["value"] as? String)
                XCTAssertFalse(
                    value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "Empty translation for \(key.rawValue) [\(locale)]"
                )
            }
        }
    }

    func testLoginViewAndReconnectBannerWiringContracts() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let loginViewURL = repoRoot.appendingPathComponent("Linkpoint/LoginView.swift")
        let appURL = repoRoot.appendingPathComponent("Linkpoint/LinkpointApp.swift")
        guard FileManager.default.fileExists(atPath: loginViewURL.path),
              FileManager.default.fileExists(atPath: appURL.path) else {
            throw XCTSkip("Source files not accessible via #filePath in this test environment")
        }

        let loginSource = try String(contentsOf: loginViewURL, encoding: .utf8)
        let appSource = try String(contentsOf: appURL, encoding: .utf8)

        // Both views route biometric unlock outcomes through the shared policy.
        XCTAssertTrue(loginSource.contains("BiometricUnlockFeedbackPolicy.feedback(for: outcome)"))
        XCTAssertTrue(appSource.contains("BiometricUnlockFeedbackPolicy.feedback(for: outcome)"))
        XCTAssertTrue(loginSource.contains("login_biometric_unlock_feedback"))
        XCTAssertTrue(appSource.contains("reconnect_biometric_unlock_feedback"))

        // Selecting a saved profile in LoginView.applyProfile(_:) must never auto-trigger unlock.
        let applyProfileMarker = "private func applyProfile(_ profile: LoginProfile?) {"
        let saveProfileMarker = "private func saveProfileFromForm()"
        let startRange = try XCTUnwrap(loginSource.range(of: applyProfileMarker))
        let endRange = try XCTUnwrap(loginSource.range(of: saveProfileMarker))
        let applyProfileBody = String(loginSource[startRange.lowerBound ..< endRange.lowerBound])
        XCTAssertFalse(
            applyProfileBody.contains("unlockSavedPasswordAndSignIn()"),
            "LoginView.applyProfile(_:) must not automatically invoke unlockSavedPasswordAndSignIn()"
        )
    }
}

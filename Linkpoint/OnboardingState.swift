// Linkpoint for iOS — First-run welcome and 3D controls overlay state & gating policies.
//
// Pure-Swift persistence and decision helpers (LinkpointCore-safe) so both
// the iOS app target and SwiftPM unit tests can verify onboarding gating,
// UserDefaults persistence, and Zen/snapshot suppression rules.

import Foundation

/// Persists completion state for the first-run pre-login welcome sheet and
/// the first-entry 3D world controls coach-mark overlay.
enum OnboardingPreferences {
    static let firstRunWelcomeCompletedKey = "linkpoint.onboarding.first_run_welcome_completed"
    static let worldControlsOverlayCompletedKey = "linkpoint.onboarding.world_controls_overlay_completed"

    static func hasCompletedFirstRunWelcome(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: firstRunWelcomeCompletedKey)
    }

    static func markFirstRunWelcomeCompleted(in defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: firstRunWelcomeCompletedKey)
    }

    static func resetFirstRunWelcome(in defaults: UserDefaults = .standard) {
        defaults.set(false, forKey: firstRunWelcomeCompletedKey)
    }

    static func hasCompletedWorldControlsOverlay(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: worldControlsOverlayCompletedKey)
    }

    static func markWorldControlsOverlayCompleted(in defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: worldControlsOverlayCompletedKey)
    }

    static func resetWorldControlsOverlay(in defaults: UserDefaults = .standard) {
        defaults.set(false, forKey: worldControlsOverlayCompletedKey)
    }
}

/// Pure gating rules for when the first-run welcome sheet should be enqueued
/// into `LaunchModalCoordinator` or cancelled to avoid blocking higher-priority
/// flows such as external SLurl handoffs or auto-reconnect sessions.
enum FirstRunWelcomeGatePolicy {
    static func shouldEnqueueWelcome(
        hasSavedProfiles: Bool,
        isAutoReconnecting: Bool,
        hasActiveShellSession: Bool,
        hasPendingLoginDestination: Bool,
        isLoginWorking: Bool,
        isExternalOverlayOpen: Bool,
        hasCompletedWelcome: Bool
    ) -> Bool {
        guard !hasCompletedWelcome else { return false }
        guard !hasSavedProfiles else { return false }
        guard !isAutoReconnecting else { return false }
        guard !hasActiveShellSession else { return false }
        guard !hasPendingLoginDestination else { return false }
        guard !isLoginWorking else { return false }
        guard !isExternalOverlayOpen else { return false }
        return true
    }

    static func shouldCancelWelcome(
        isAutoReconnecting: Bool,
        hasActiveShellSession: Bool,
        hasPendingLoginDestination: Bool,
        isLoginWorking: Bool
    ) -> Bool {
        isAutoReconnecting || hasActiveShellSession || hasPendingLoginDestination || isLoginWorking
    }
}

/// Pure visibility rules for the first-entry 3D controls coach-mark overlay
/// inside `WorldViewportHostView`.
enum WorldControlsOverlayPolicy {
    static func shouldShowOverlay(
        hasCompletedOverlay: Bool,
        zenMode: Bool,
        suppressHudForSnapshotCapture: Bool,
        isDismissedForSession: Bool
    ) -> Bool {
        guard !hasCompletedOverlay else { return false }
        guard !isDismissedForSession else { return false }
        guard !zenMode else { return false }
        guard !suppressHudForSnapshotCapture else { return false }
        return true
    }
}

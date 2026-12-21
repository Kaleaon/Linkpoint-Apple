// Mirror cycle 646 (iOS): non-modal session-recovery banner.
//
// Rendered in the root safeAreaInset over the mounted connected
// shell — never a sheet/alert, never steals focus: no
// @FocusState, announcements post politely through the existing
// live-region modifier. Retry/Dismiss are 44 pt touch targets
// (SessionRecoveryPolicy645.minTouchTargetPt); Retry appears
// only when the controller's canRetry is true. App-only SwiftUI
// (excluded from LinkpointCore in Package.swift; the decision
// logic lives in SessionRecoveryLive646 and is unit-tested).
// UNVERIFIED-ON-APPLE: no Xcode on this VM.

import SwiftUI

struct SessionRecoveryBannerView646: View {
    let controller: SessionRecoveryLiveController646
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    private var minTouchTarget: CGFloat {
        CGFloat(SessionRecoveryPolicy645.minTouchTargetPt)
    }

    private var statusText: String {
        switch controller.phase {
        case .reconnecting:
            if controller.waitingReason == .offline {
                return L10n.Session.recoveryWaitingNetwork
                    .localized(in: locale)
            }
            if controller.waitingReason == .background {
                return L10n.Session.recoveryWaitingBackground
                    .localized(in: locale)
            }
            return String(
                format: L10n.Session.recoveryReconnecting
                    .localized(in: locale),
                controller.attempt, controller.maxRetries
            )
        case .failed:
            if controller.waitingReason == .offline {
                return L10n.Session.recoveryWaitingNetwork
                    .localized(in: locale)
            }
            if controller.waitingReason == .background {
                return L10n.Session.recoveryWaitingBackground
                    .localized(in: locale)
            }
            return L10n.Session.recoveryFailed.localized(in: locale)
        case .recovered:
            return L10n.Session.recoveryRecovered.localized(in: locale)
        case .detecting, nil:
            return L10n.Session.recoveryReconnecting
                .localized(in: locale)
        }
    }

    /// Announce-once: the controller only publishes a new
    /// announcement on a transition; re-renders repeat the same
    /// string and the live-region modifier suppresses duplicates.
    private var announcementText: String? {
        controller.announcement == nil ? nil : statusText
    }

    var body: some View {
        if controller.isVisible {
            HStack(spacing: 12) {
                if controller.phase == .reconnecting ||
                    controller.isWaiting {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityHidden(true)
                } else if controller.phase == .recovered {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(theme.statusChromeColor(.positive, colourblindPreset: colourblindPreset, highContrast: highContrast))
                } else {
                    Image(systemName: "wifi.exclamationmark")
                        .foregroundStyle(theme.statusChromeColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
                }

                Text(verbatim: statusText)
                    .linkpointFont(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("session_recovery_status")

                if controller.showsRetryButton {
                    Button {
                        controller.requestRetry()
                    } label: {
                        Text(L10n.Session.recoveryRetry.key)
                            .frame(minHeight: minTouchTarget)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("session_recovery_retry")
                }

                if controller.phase == .recovered {
                    Button {
                        controller.dismissRecovered()
                    } label: {
                        Text(L10n.Session.recoveryDismiss.key)
                            .frame(minHeight: minTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("session_recovery_dismiss")
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(
                theme.translucentSurfaceStyle(.regularMaterial, reduceTransparency: reduceTransparency)
            )
            .overlay(alignment: .bottom) {
                Divider()
            }
            .accessibilityIdentifier("session_recovery_banner")
            .linkpointPoliteStatus(announcementText)
        }
    }
}

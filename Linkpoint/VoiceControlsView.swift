// Linkpoint — shared WebRTC voice push-to-talk control (`VoicePushToTalkControl`).
//
// Mounted by `VoiceMixerView` so hold-to-talk uses a single implementation
// backed by `VoiceStore`.

import SwiftUI

/// Shared hold-to-talk control backed by `VoiceStore.setPushToTalk(_:)`.
/// Automatically disabled when listen-only mode or moderator mute is active,
/// and maintains at least a 44 pt touch target with accessibility identifier
/// `voice_ptt_button`.
struct VoicePushToTalkControl: View {
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointHighContrast) private var highContrast
    var fullWidth: Bool = false

    private var isDisabled: Bool {
        voiceStore.voiceListenOnly || voiceStore.selfModeratorMuted
    }

    private var effectiveHighContrast: Bool {
        highContrast || theme.highContrast
    }

    private var activeBackgroundRGB: LinkpointRGB {
        AccessibilityCueColors.resolvedRGB(
            for: .speaking,
            preset: colourblindPreset,
            fallback: theme.scheme.primary,
            against: theme.scheme.surface,
            highContrast: effectiveHighContrast
        )
    }

    private var activeForegroundColor: Color {
        ColorContrast.bestOnColor(
            container: activeBackgroundRGB,
            preferred: .white,
            alternate: .black,
            minRatio: effectiveHighContrast ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText
        ).color
    }

    var body: some View {
        Text(voiceStore.isPushToTalkActive ? "Talking (release to mute)" : "Hold to talk")
            .linkpointFont(16, weight: .medium)
            .padding(.horizontal, 16)
            .frame(
                minWidth: fullWidth ? nil : 140,
                maxWidth: fullWidth ? .infinity : nil,
                minHeight: 44
            )
            .background(
                voiceStore.isPushToTalkActive ? activeBackgroundRGB.color : theme.scheme.surfaceVariant.color,
                in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
            )
            .foregroundStyle(voiceStore.isPushToTalkActive ? activeForegroundColor : theme.scheme.onSurface.color)
            .opacity(isDisabled ? 0.5 : 1.0)
            .accessibleHoldOrToggleAction(
                isActive: voiceStore.isPushToTalkActive,
                isDisabled: isDisabled,
                label: L10n.Shell.Ui.pushToTalk.localized(in: locale),
                activeValue: "Active",
                inactiveValue: "Inactive",
                hint: "Double-tap or tap to toggle transmitting, or touch and hold to talk.",
                activeAnnouncement: "Push to talk active",
                inactiveAnnouncement: "Push to talk inactive",
                focusShape: RoundedRectangle(cornerRadius: theme.layout.cornerMedium),
                onActiveChanged: { active in
                    voiceStore.setPushToTalk(active)
                }
            )
            .accessibilityIdentifier("voice_ptt_button")
    }
}

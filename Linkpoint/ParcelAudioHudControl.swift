// Linkpoint for iOS — Shared top-level parcel audio stop/play HUD control.
//
// Backed by `ParcelAudioPlayerController` and `VoiceStore` from the root
// SwiftUI environment. Reuses `WorldCockpitChip` (normal HUD & connected
// shell chrome) and `ThemedHudIconButton` (compact Zen mode beside
// `WorldZenToggle`), each with a >= 48 pt minimum touch target, localized
// accessibility labels, dynamic playing/stopped state values, and a stable
// accessibility identifier to satisfy WCAG 2.2 SC 1.4.2 (G170 / G171).

import SwiftUI

struct ParcelAudioHudControl: View {
    enum Style {
        case chip
        case icon
    }

    var style: Style
    var activeStreamOnly: Bool = false

    @Environment(ParcelAudioPlayerController.self) private var parcelAudioPlayer
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    private var presentation: ParcelAudioHudControlPresentation {
        ParcelAudioHudControlPolicy.presentation(
            playbackState: parcelAudioPlayer.playbackState,
            hasValidatedStream: parcelAudioPlayer.validatedStreamUrl != nil,
            isParcelMuted: parcelAudioPlayer.isParcelMuted,
            mainMuted: voiceStore.soundAudioSettings.mainMuted,
            activeStreamOnly: activeStreamOnly
        )
    }

    private var chipLabel: String {
        presentation.isActive
            ? L10n.Shell.Sound.hudAudioStopChip.localized(in: locale)
            : L10n.Shell.Sound.hudAudioPlayChip.localized(in: locale)
    }

    private var accessibilityLabelText: String {
        presentation.isActive
            ? L10n.Shell.Sound.hudAudioStopAccessibility.localized(in: locale)
            : L10n.Shell.Sound.hudAudioPlayAccessibility.localized(in: locale)
    }

    private var accessibilityValueText: String {
        if !presentation.isActive {
            return L10n.Shell.Sound.hudAudioStateStopped.localized(in: locale)
        }
        if presentation.isEffectivelyMuted {
            return L10n.Shell.Sound.muted.localized(in: locale)
        }
        if presentation.isConnecting {
            return L10n.Shell.Sound.streamStatusConnecting.localized(in: locale)
        }
        return L10n.Shell.Sound.streamStatusPlaying.localized(in: locale)
    }

    private func toggleParcelAudio() {
        let nextEnabled = presentation.nextStreamEnabled
        if voiceStore.soundAudioSettings.parcelStreamEnabled != nextEnabled {
            voiceStore.setParcelStreamEnabled(nextEnabled)
        }
        if nextEnabled {
            if !parcelAudioPlayer.playbackState.isPlayingOrLoading {
                parcelAudioPlayer.play()
            }
        } else if parcelAudioPlayer.isStreamEnabled || parcelAudioPlayer.playbackState.isPlayingOrLoading {
            parcelAudioPlayer.pause()
        }
    }

    var body: some View {
        let current = presentation
        if current.isVisible {
            switch style {
            case .chip:
                WorldCockpitChip(
                    label: chipLabel,
                    systemImage: current.systemImage,
                    active: current.isActive,
                    accessibilityId: ParcelAudioHudControlPolicy.accessibilityIdentifier,
                    accessibilityValue: accessibilityValueText,
                    onTap: toggleParcelAudio
                )
                .frame(minHeight: CGFloat(ParcelAudioHudControlPolicy.minTouchTargetPt))
                .accessibilityLabel(accessibilityLabelText)
                .tint(theme.scheme.primary.color)
            case .icon:
                ThemedHudIconButton(
                    systemImage: current.systemImage,
                    accessibilityLabel: accessibilityLabelText,
                    accessibilityId: ParcelAudioHudControlPolicy.accessibilityIdentifier,
                    accessibilityValue: accessibilityValueText,
                    active: current.isActive,
                    selected: current.isActive,
                    iconSize: 20,
                    minSize: CGFloat(ParcelAudioHudControlPolicy.minTouchTargetPt),
                    onTap: toggleParcelAudio
                )
                .tint(theme.scheme.primary.color)
            }
        }
    }
}

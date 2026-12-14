// Linkpoint for iOS — shared WebRTC voice call & push-to-talk controls.
//
// Mounted by `SessionShellHost`, `ConnectedView`, and `VoiceMixerView` so
// spatial join/leave, single-source reactive mute, and hold-to-talk share one
// implementation backed by `VoiceStore` and `VoiceParityCoordinator`.

import SwiftUI

/// Shared hold-to-talk control backed by `VoiceStore.setPushToTalk(_:)`.
/// Automatically disabled when listen-only mode or moderator mute is active,
/// and maintains at least a 44 pt touch target with accessibility identifier
/// `voice_ptt_button`.
struct VoicePushToTalkControl: View {
    @Environment(VoiceStore.self) private var voiceStore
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
                RoundedRectangle(cornerRadius: 10)
                    .fill(voiceStore.isPushToTalkActive ? activeBackgroundRGB.color : theme.scheme.surfaceVariant.color)
            )
            .foregroundStyle(voiceStore.isPushToTalkActive ? activeForegroundColor : theme.scheme.onSurface.color)
            .opacity(isDisabled ? 0.5 : 1.0)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !isDisabled && !voiceStore.isPushToTalkActive {
                            voiceStore.setPushToTalk(true)
                        }
                    }
                    .onEnded { _ in
                        if voiceStore.isPushToTalkActive {
                            voiceStore.setPushToTalk(false)
                        }
                    }
            )
            .onDisappear {
                if voiceStore.isPushToTalkActive {
                    voiceStore.setPushToTalk(false)
                }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Push to talk")
            .accessibilityValue(voiceStore.isPushToTalkActive ? "Active" : "Inactive")
            .accessibilityIdentifier("voice_ptt_button")
    }
}

/// Shared voice session controls: optional status line, join/leave spatial
/// voice, reactive microphone mute toggle, and hold-to-talk control.
struct VoiceCallControlsView: View {
    @Environment(VoiceStore.self) private var voiceStore
    var showStatusLine: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showStatusLine {
                Text(voiceStore.voiceSessionState.statusText)
                    .linkpointFont(13)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("voice_call_status_text")
            }
            if voiceStore.voiceListenOnly && voiceStore.voiceSessionState.isActive {
                Text(LocalizedStringKey("shell.connected.voice_listen_only"))
                    .linkpointFont(12)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("voice_listen_only_text")
            }
            if voiceStore.voiceAudioInterrupted {
                Text(LocalizedStringKey("shell.connected.voice_interrupted"))
                    .linkpointFont(12)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if voiceStore.voiceSessionState.isActive {
                    Button(LocalizedStringKey("shell.connected.voice_leave")) {
                        voiceStore.leaveVoice()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("voice_leave_button")
                } else {
                    Button(LocalizedStringKey("shell.connected.voice_join")) {
                        voiceStore.joinSpatialVoice()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!voiceStore.voiceAvailability.permitsJoin)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("voice_join_button")
                }
                Button(
                    LocalizedStringKey(
                        voiceStore.microphoneMuted
                            ? "shell.connected.voice_unmute_mic"
                            : "shell.connected.voice_mute_mic"
                    )
                ) {
                    voiceStore.toggleMicrophoneMute()
                }
                .buttonStyle(.bordered)
                .disabled(voiceStore.voiceListenOnly)
                .frame(minHeight: 44)
                .accessibilityIdentifier("voice_mute_button")
            }
            VoicePushToTalkControl()
        }
    }
}

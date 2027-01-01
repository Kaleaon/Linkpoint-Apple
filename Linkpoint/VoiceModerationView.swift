// Linkpoint for iOS — voice moderation UI (U-62, mirror cycle 18).
//
// The iOS translation of the Windows `voice-moderation-menu-spec.md`
// (Session 172) into iOS parameters: touch input, single-window
// phone/tablet form factor, safe areas/notch. The menu hangs off a
// Nearby-voice participant list — on iOS that list lives in this
// sheet, not in a Conversations floater: the iOS shell has no CHAT ·
// 2010 floater yet, so the sheet IS the host until the chat surface
// lands (follow-up: move this list into CHAT · 2010 LOCAL mode when
// it exists). The menu rules are the spec's, unchanged:
//
// - D-VMM-3 — hidden when not a moderator, never disabled: the
//   "Moderation options" submenu is present only when the local
//   user IS a moderator right now. Otherwise it is absent from the
//   context menu entirely — not greyed out. (Whether the official
//   viewer hides or disables is a G1 implementation pin.)
// - D-VMM-4 — no toggle: all four items always offered. The
//   `participants[].muted` flag conflates moderator mute with the
//   personal-mute echo (K3) and sticky mute-all has no readback
//   (O-B8.12-3), so no item shows a toggle state.
// - D-VMM-5 — moderator actions ONLY in the submenu. Personal mute
//   ("Mute for me only") is a separate row button, never inside
//   "Moderation options" — the two wire paths (cap POST vs SLData
//   `"m"` frame) must not be conflated at the moment the user
//   must know which one they are doing.
// - D-VMM-6 — enablement fresh at every menu open: the bridge
//   re-reads `moderationContext()` + `isNearbyChatModerator` when the
//   view appears and after every moderation action — never cached
//   at login, never cached per session.
// - D-VMM-7 — every action reports, never silently: the status
//   line at the bottom of the sheet carries the success line or
//   the failure reason for the last action.
// - D-VMM-8 — same-region only: rows exist only for current-region
//   voice participants; no menu item can address an avatar in
//   another region.
//
// The trust-rank badge in the menu header (`<name> — <rank>`) is
// display-only: the rank gates nothing and confers no moderation
// power (F355.8). The nameplate badge is the follow-up (O-VMM-6).
//
// The voice-processing settings section lives in this sheet too
// (spec §8: the Settings · 4030 section — the iOS shell has no
// unified Settings screen yet, so the section lives here the same
// way the LOD section lives in its own sheet). The three values are
// stored per account in the core's v1 file and applied at join and
// on update; the APM itself is the engine's (U-32's half — Apple
// VoiceProcessingIO), so the UI promises no per-knob control.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): no Xcode, macOS SDK or iOS simulator
// exists on the Linux VM where this was written. The `contextMenu`
// + `Menu` shapes, the `Toggle` / `Stepper` bindings and the
// bridge call shapes are TODO(first-Xcode-build) pins.

import SwiftUI

/// The voice moderation sheet: Nearby-voice participant list +
/// moderation menu + self-mute banner + voice-processing settings.
/// Presented from ConnectedView ("Voice moderation").
struct VoiceModerationView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme

    private var isPushToTalkDisabled: Bool {
        voiceStore.voiceListenOnly || voiceStore.selfModeratorMuted
    }

    var body: some View {
        content
            .linkpointSheetChrome(
                title: L10n.Shell.Connected.voiceModeration,
                embeddedInNavigationStack: embeddedInNavigationStack,
                showsDismissButton: false
            )
    }

    private var content: some View {
        List {
            // Self-mute banner (VoiceEvent.SelfModeratorMuted):
            // a moderator muted / unmuted the LOCAL user. The
            // core already cut the microphone on mute; it never
            // re-enables it on unmute — the user presses
            // push-to-talk again. The banner carries NO moderator
            // name (O-B8.12-7 — the event carries only the bool).
            if let notice = voiceStore.selfModeratorMutedNotice {
                Section {
                    HStack(alignment: .top) {
                        // s2135: ThemedInline
                        // adoption; voice-
                        // moderation self-mute
                        // notice -> .warning
                        // assertive, override
                        // kept, no bottom
                        // action, incumbent
                        // .callout explicit,
                        // notice + Dismiss
                        // sibling kept; no
                        // banner identifier
                        // existed. 2 sites
                        // remain in file.
                        let voiceModerationSelfMutePlan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .warning,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: notice,
                            tone: voiceModerationSelfMutePlan.tone,
                            announcementOverride:
                                voiceModerationSelfMutePlan
                                .announcementOverride,
                            font: .callout
                        )
                        Spacer()
                        Button(L10n.Common.dismiss.key) {
                            voiceStore.dismissSelfModeratorMuteNotice()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .linkpointTouchTarget()
                    }
                }
            }

            Section {
                Text(voiceStore.voiceSessionState.statusText)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                if let failure = voiceStore.voiceFailureMessage, !failure.isEmpty {
                    // s2136: ThemedInline
                    // adoption; voice
                    // failure message ->
                    // .error assertive, no
                    // override, no bottom
                    // action, incumbent
                    // .footnote explicit,
                    // failure guard kept;
                    // no banner identifier
                    // existed. 1 site
                    // remains in file.
                    let voiceModerationFailurePlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: failure,
                        tone: voiceModerationFailurePlan.tone,
                        announcementOverride:
                            voiceModerationFailurePlan
                            .announcementOverride,
                        font: .footnote
                    )
                }
                HStack(spacing: 12) {
                    if voiceStore.voiceSessionState.isActive {
                        Button(L10n.Shell.Ui.leaveVoice.key) {
                            voiceStore.leaveVoice()
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("voice_sheet_leave_button")
                    } else {
                        Button(L10n.Shell.Ui.joinSpatialVoice.key) {
                            voiceStore.joinSpatialVoice()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!voiceStore.voiceAvailability.permitsJoin)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("voice_sheet_join_button")
                    }
                    Button(voiceStore.microphoneMuted ? "Unmute mic" : "Mute mic") {
                        voiceStore.toggleMicrophoneMute()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("voice_sheet_mute_button")
                }
                Text(voiceStore.isPushToTalkActive ? "Talking (tap or release to mute)" : "Hold or tap to talk")
                    .linkpointFont(16, weight: .medium)
                    .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .background(
                        voiceStore.isPushToTalkActive ? Color.accentColor : Color.secondary.opacity(0.18),
                        in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                    )
                    .foregroundStyle(voiceStore.isPushToTalkActive ? theme.scheme.onPrimary.color : Color.primary)
                    .opacity(isPushToTalkDisabled ? 0.5 : 1.0)
                    .accessibleHoldOrToggleAction(
                        isActive: voiceStore.isPushToTalkActive,
                        isDisabled: isPushToTalkDisabled,
                        label: "Push to talk",
                        activeValue: "Active",
                        inactiveValue: "Inactive",
                        hint: "Double-tap or tap to toggle transmitting, or touch and hold to talk.",
                        activeAnnouncement: "Push to talk active",
                        inactiveAnnouncement: "Push to talk inactive",
                        onActiveChanged: { active in
                            voiceStore.setPushToTalk(active)
                        }
                    )
                    .accessibilityIdentifier("voice_sheet_ptt_button")
            } header: {
                Text(LocalizedStringKey("voice.moderation.spatial_voice"))
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                if voiceStore.voiceParticipants.isEmpty {
                    Text(L10n.Shell.Voice.noOneIsInVoice.key)
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                    Text(
                        voiceStore.voiceSessionState.isConnected
                            ? "Connected to spatial voice — nearby speakers appear here as they join."
                            : "Join spatial voice above to connect and talk with nearby avatars."
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                } else {
                    ForEach(voiceStore.voiceParticipants) { row in
                        VoiceParticipantRowView(row: row)
                    }
                }
            } header: {
                Text(L10n.Shell.Voice.nearbyVoice.key)
                    .accessibilityAddTraits(.isHeader)
            }

            // Voice-processing settings (U-62, the "AI noise
            // suppression" half): echo cancellation / AGC /
            // noise suppression 0..4, viewer defaults 1/1/4.
            // Stored per account, applied at join and on update.
            // The APM itself is the engine's (U-32) — these
            // controls set the stored values, they do not run DSP.
            VoiceProcessingSectionView(
                footerText: "Viewer defaults: on, on, Very High. The audio processing itself is the voice engine's (Apple VoiceProcessingIO) — these settings are stored per account and applied when voice joins and when they change."
            )

            // Status line (D-VMM-7): the last moderation
            // action's report — success or failure reason.
            if let status = voiceStore.voiceModerationStatus {
                Section {
                    // c1193: ThemedInline
                    // adoption; moderation
                    // status -> .status
                    // neutral polite, no
                    // override, no bottom
                    // action, incumbent
                    // .callout explicit,
                    // status Section kept;
                    // no banner identifier
                    // existed. Last census
                    // site in file.
                    let voiceModerationStatusPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .status,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: status,
                        tone: voiceModerationStatusPlan.tone,
                        announcementOverride:
                            voiceModerationStatusPlan
                            .announcementOverride,
                        font: .callout
                    )
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(L10n.Shell.Connected.voiceModeration.key)
        .toolbar {
            if !embeddedInNavigationStack {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Shell.Common.done.key) { dismiss() }
                }
            }
        }
        .onAppear {
            // D-VMM-6: enablement is evaluated fresh at every
            // menu open — re-read the context and the
            // participant list now that the sheet is on screen
            // (group powers may have populated since login).
            voiceStore.refreshModerationContext()
        }
    }
}

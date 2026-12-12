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

    var body: some View {
        if embeddedInNavigationStack {
            content
        } else {
            NavigationStack {
                content
            }
        }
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
                            AccessibleStatusBanner(notice, role: .warning, font: .callout)
                            Spacer()
                            Button(L10n.Common.dismiss.key) {
                                voiceStore.dismissSelfModeratorMuteNotice()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }

                Section {
                    Text(voiceStore.voiceSessionState.statusText)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                    if let failure = voiceStore.voiceFailureMessage, !failure.isEmpty {
                        Text(failure)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.red)
                    }
                    HStack(spacing: 12) {
                        if voiceStore.voiceSessionState.isActive {
                            Button("Leave voice") {
                                voiceStore.leaveVoice()
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("voice_sheet_leave_button")
                        } else {
                            Button("Join spatial voice") {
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
                    Text(voiceStore.isPushToTalkActive ? "Talking (release to mute)" : "Hold to talk")
                        .linkpointFont(16, weight: .medium)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(voiceStore.isPushToTalkActive ? Color.accentColor : Color.secondary.opacity(0.18))
                        )
                        .foregroundStyle(voiceStore.isPushToTalkActive ? Color.white : Color.primary)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { _ in
                                    if !voiceStore.isPushToTalkActive {
                                        voiceStore.setPushToTalk(true)
                                    }
                                }
                                .onEnded { _ in
                                    voiceStore.setPushToTalk(false)
                                }
                        )
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("Push to talk")
                        .accessibilityValue(voiceStore.isPushToTalkActive ? "Active" : "Inactive")
                        .accessibilityIdentifier("voice_sheet_ptt_button")
                } header: {
                    Text("Spatial voice")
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
                Section {
                    // Mirror cycle 90 (PR #12): the trunk's voice
                    // switches are ThemedSwitchRow — one merged
                    // Role.Switch stop, >= 48dp. The iOS rows are
                    // the native-Toggle equivalent (44pt floor,
                    // combined label + value).
                    AccessibleSwitchRow(title: "Echo cancellation", isOn: Binding(
                        get: { voiceStore.voiceProcessingSettings.echoCancellation },
                        set: { voiceStore.setEchoCancellation($0) }
                    ))
                    AccessibleSwitchRow(title: "Automatic gain control", isOn: Binding(
                        get: { voiceStore.voiceProcessingSettings.automaticGainControl },
                        set: { voiceStore.setAutomaticGainControl($0) }
                    ))
                    AccessibleLabeledSlider(
                        label: "Noise suppression",
                        value: Binding<Float>(
                            get: { Float(voiceStore.voiceProcessingSettings.noiseSuppressionLevel) },
                            set: { voiceStore.setNoiseSuppressionLevel(Int($0.rounded())) }
                        ),
                        range: Float(VoiceProcessingSettingsValue.nsNone)...Float(VoiceProcessingSettingsValue.nsVeryHigh),
                        unit: .integer,
                        step: 1,
                        formattedValueOverride: voiceStore.voiceProcessingSettings.noiseSuppressionName
                    )
                    Text(L10n.Shell.Voice.viewerDefaultsOnOnVery.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(L10n.Shell.Voice.voiceProcessing.key)
                        .accessibilityAddTraits(.isHeader)
                }

                // Status line (D-VMM-7): the last moderation
                // action's report — success or failure reason.
                if let status = voiceStore.voiceModerationStatus {
                    Section {
                        AccessibleStatusBanner(status, role: .status, font: .callout)
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .linkpointPoliteStatus(voiceStore.voiceModerationStatus)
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

/// One Nearby-voice participant row: name, speaking indicator,
/// level meter readout, the "muted" tag (unattributed — K3), the
/// personal-mute button (separate affordance, D-VMM-5), and the
/// moderation context menu (hidden when not a moderator, D-VMM-3).
private struct VoiceParticipantRowView: View {
    @Environment(VoiceStore.self) private var voiceStore
    let row: VoiceParticipantRow

    /// The row's trust rank for the menu header — display-only.
    /// `ageDays` is nil until a profile fetch lands (follow-up):
    /// unknown age never promotes above Visitor on its own.
    private var rankLabel: String {
        voiceStore.trustRankLabel(for: row.id)
    }

    @ViewBuilder
    private var moderationMenuItems: some View {
        Text("\(row.displayName) — \(rankLabel)")
        Button(L10n.Shell.Voice.muteVoice.key) {
            voiceStore.moderateMute(agentId: row.id, displayName: row.displayName)
        }
        Button(L10n.Shell.Voice.unmuteVoice.key) {
            voiceStore.moderateUnmute(agentId: row.id, displayName: row.displayName)
        }
        Divider()
        Button(L10n.Shell.Voice.muteAllVoices.key) {
            voiceStore.moderateMuteAll()
        }
        Button(L10n.Shell.Voice.unmuteAllVoices.key) {
            voiceStore.moderateUnmuteAll()
        }
    }

    var body: some View {
        AccessibleActionRow {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.displayName)
                        .linkpointFont(.body)
                    HStack(spacing: 8) {
                        if let speaking = row.speakingText {
                            Text(speaking)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text("Level \(row.levelPercent)%")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        if let muted = row.mutedTag {
                            Text(muted)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                // Personal mute (D-VMM-5): separate row buttons, never
                // inside "Moderation options". They send the SLData `"m"`
                // frame (local only) via `setPeerMuted` — they are NOT
                // moderator actions and share no label with one. They
                // are plain buttons, not a toggle: the `muted` flag
                // conflates moderator mute with the personal-mute echo
                // (K3), so no on/off state can be read back honestly —
                // both directions are always offered, the D-VMM-4
                // no-toggle rule applied to the personal affordance.
                Button(L10n.Shell.Voice.muteForMeOnly.key) {
                    voiceStore.setPeerMuted(agentId: row.id, muted: true)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                Button(L10n.Shell.Voice.unmuteForMe.key) {
                    voiceStore.setPeerMuted(agentId: row.id, muted: false)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                // Visible moderation menu (D-VMM-3, D-VMM-4, D-VMM-5):
                // present ONLY when the local user is a moderator right
                // now, never disabled/greyed out when absent, offering
                // all four moderator verbs without toggle state.
                if voiceStore.isVoiceModerator {
                    Menu {
                        moderationMenuItems
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .frame(
                                minWidth: AccessibleControlsDefaults.minControlRowHeight,
                                minHeight: AccessibleControlsDefaults.minControlRowHeight
                            )
                    }
                    .accessibilityLabel("Moderation options")
                    .accessibilityHint("Opens moderator voice controls for \(row.displayName) and the room.")
                }
            }
        }
        // The moderation context menu (long-press on iOS): the
        // "Moderation options" submenu is present ONLY when the
        // local user is a moderator right now (D-VMM-3) — otherwise
        // the row has no context menu at all. All four verbs are
        // always offered when shown (D-VMM-4); the header names the
        // avatar and its trust rank (display-only).
        .contextMenu {
            if voiceStore.isVoiceModerator {
                Menu(L10n.Shell.Voice.moderationOptions.key) {
                    moderationMenuItems
                }
            }
        }
    }
}

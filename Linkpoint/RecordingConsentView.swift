// Linkpoint for iOS — recording-consent Privacy sheet (U-67, mirror cycle 22).
//
// The Settings PRIVACY surface for the recording-consent flag
// (spec §2): the "Don't include me in other people's recordings"
// toggle + the scope line, in its own sheet — there is no unified
// Settings screen in the iOS shell yet (session 361 F361.10), so
// this section lives as its own sheet, the same pattern as Camera
// / Text Mode / LOD / Voice moderation. The toggle is the second
// door of the same setting (the first door is the recorder UI's
// Privacy row — see `RecorderPrivacyRow` below).
//
// Behaviour (spec §2.2, T1–T5/T17):
// - Toggle OFF (default) ⇔ stored `recording_consent` true; ON ⇔
//   false. The polarity mapping lives in `RecordingConsent` —
//   this view never inverts anything itself.
// - Flipping the toggle writes the per-account file immediately
//   and pushes the session flag through the bridge seam; with no
//   live session the file is written and the push waits for the
//   next login (the value is pushed once, always, even when it
//   is the default `true`).
// - The file survives logout; the session flag is cleared with
//   the session and re-pushed at the next login.
// - The push-state line is honest about the seam: until B8.17
//   lands, the core has no session flag to set, and the line says
//   so instead of pretending the flag is live.

import SwiftUI

/// The Privacy sheet: the U-67 toggle + scope line + push state.
/// Reached from the connected view's Privacy button (post-login —
/// the per-account file needs the logged-in account binding).
struct RecordingConsentView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    var body: some View {
        content
            .linkpointSheetChrome(
                title: L10n.Shell.Connected.privacy,
                embeddedInNavigationStack: embeddedInNavigationStack,
                showsDismissButton: false
            )
            .destructiveConfirmation($pendingDestructiveAction)
    }

    private var content: some View {
        Form {
            Section(L10n.Shell.Connected.privacy.key) {
                AccessibleSwitchRow(
                    title: L10n.Shell.Recording.donTIncludeMeIn.localized(in: locale),
                    isOn: Binding(
                        get: { voiceStore.recordingConsentOptOut },
                        set: { voiceStore.setRecordingConsentOptOut($0) }
                    ),
                    summary: RecordingConsent.scopeLine
                )
            }

            Section {
                Text(pushStateText)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section(L10n.Shell.Login.loginDestinationsSection.key) {
                AccessibleSwitchRow(
                    title: L10n.Shell.Login.showLoginDestinationsToggle.localized(in: locale),
                    isOn: Binding(
                        get: { voiceStore.showLoginDestinationsAtLogin },
                        set: { voiceStore.setShowLoginDestinationsAtLogin($0) }
                    ),
                    summary: "Display cached favorite landmarks and recently visited regions in the Start at menu on the login screen."
                )
                .accessibilityIdentifier("privacy_show_login_destinations_toggle")

                Button(L10n.Shell.Login.clearDestinationHistory.key, role: .destructive) {
                    pendingDestructiveAction = PendingDestructiveAction.fromPolicy(.clearLoginDestinationHistory) {
                        voiceStore.clearLoginDestinationHistory()
                    }
                }
                .disabled(!voiceStore.hasLoginDestinationHistory)
                .accessibilityIdentifier("privacy_clear_login_destinations")

                if let clearedNotice = voiceStore.loginDestinationsClearedNotice {
                    Text(clearedNotice)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear {
            voiceStore.loadLoginDestinationPrivacy()
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(L10n.Shell.Connected.privacy.key)
        .toolbar {
            if !embeddedInNavigationStack {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Shell.Common.done.key) { dismiss() }
                }
            }
        }
    }

    /// The push-state line: what happened to the stored value.
    /// Honest about the seam — the core call lands with B8.17,
    /// and until then the line says the flag is stored, not live.
    private var pushStateText: String {
        switch voiceStore.recordingConsentPush {
        case .pushed:
            return "Saved for this account and sent to the session."
        case .pendingBase:
            return "Saved for this account. Your preference will be sent automatically at login once session sync is supported — until then, this stored choice is preserved."
        case .noSession:
            return "Saved for this account. There is no session right now — the stored value is pushed at the next login."
        }
    }
}

/// The recorder UI's Privacy row (spec §4, M3): the opted-out
/// count pill + the verbatim honest-limit sentence. This is the
/// second door of the same setting — the recording panel shows
/// the same toggle as Settings, one store, two doors.
///
/// NOT mounted anywhere yet, deliberately (D-U67-10): the count
/// is shown only while a recorder is armed or running, and in M2
/// there is no recorder (Director recording is M3, built-in
/// capture is U-73). The Director recording panel (U-66) and the
/// U-73 capture UI host this row when they exist. A count with no
/// recorder would be a number about nothing.
///
/// The count covers only the flags the base knows (D-U67-11): on
/// SL/OpenSim today that is the self row, so the pill can only
/// ever show 0 or 1 — the row does not apologise for this; the
/// sentence beside it states the limit. Voice is untouched: the
/// flag never covers voice, never mutes voice (T9).
struct RecorderPrivacyRow: View {
    /// The opted-out count over the nearby snapshot — rows with
    /// `recording_consent == false` only; absent rows never count.
    let optedOutCount: Int

    var body: some View {
        HStack {
            Text(RecordingConsent.countLabel(optedOutCount: optedOutCount))
                .linkpointFont(.callout)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.secondary.opacity(0.2))
                .clipShape(Capsule())
            Text(RecordingConsent.honestLimitSentence)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityLabel("\(RecordingConsent.countLabel(optedOutCount: optedOutCount)). \(RecordingConsent.honestLimitSentence)")
    }
}

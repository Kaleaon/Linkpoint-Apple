// Linkpoint for iOS — the script-dialog sheet (llDialog / llTextBox).
//
// The SwiftUI mirror of the Android trunk's `ScriptDialogCard`
// (Kaleaon/Linkpoint-Android remote main da6e1b062,
// `InfoScreens.kt`): the oldest unanswered script dialog, one at a
// time, in arrival order; answering or ignoring it shows the next.
// The card lives as a sheet over ConnectedView (the teleport-progress
// sheet's binding idiom) — never a floating window: iOS is a
// single-window phone/tablet form factor, and a sheet respects the
// safe areas (notch / Dynamic Island / Home indicator) where a
// floating dialog would not.
//
// LAYOUT (the trunk's card, translated to iOS parameters):
// - Title: the object name ("—" when blank — never invented).
// - Owner line when known ("Owner: …"); the base offer does not
//   carry the owner name (O-SD-2), so the line is absent then —
//   never a guessed name.
// - The message text, when non-blank.
// - Button dialogs: the labels in WIRE order, three to a row like
//   the official viewer's grid, tappable at phone size. A tap
//   answers with that button; the bridge removes the dialog only
//   once the base verb has sent the reply.
// - Text boxes: a single-line text field ("Your reply") + Submit.
//   Submit is disabled while the field is empty (empty text is not
//   an answer). The typed text goes back as the marker button's
//   label — but the base has no text-box reply verb yet (O-SD-1),
//   so today Submit validates, builds the reply, and reports the
//   pending state in the footnote below the field; the dialog stays
//   queued and the user can retry once the verb lands. The footnote
//   says so plainly — the view never claims the text was sent.
// - Ignore dismisses silently (nothing is sent; the script's listen
//   times out). A swipe-dismiss does the same.
// - A refusal (bad index, overlong text) is shown as a footnote and
//   the dialog stays — the user can correct and retry, never loses
//   the dialog to a failed tap.
//
// The view owns no queue and sends nothing itself: every tap goes
// through the bridge, and the bridge owns the queue. The view reads
// `bridge.scriptDialogs.first` — the oldest unanswered dialog —
// and nothing else.

import SwiftUI

/// A targeted or oldest unanswered script dialog (llDialog), or text box
/// (llTextBox) when the dialog asks for typed text.
struct ScriptDialogView: View {
    var targetDialogId: String?
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(SocialChatStore.self) private var socialChatStore
    @State private var text = ""
    @State private var notice: String?
    @State private var noticeIsError = false

    private var activeDialog: ScriptDialog? {
        NotificationCenterPolicy.resolveTargetDialog(
            in: socialChatStore.scriptDialogs,
            targetId: targetDialogId,
            id: \.id
        )
    }

    var body: some View {
        if let dialog = activeDialog {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !dialog.ownerName.isEmpty {
                        Text(AppLocalization.string("script.debit.owner_value", locale: locale, placeholders: ["name": dialog.ownerName]))
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if !dialog.message.isEmpty {
                        Text(dialog.message)
                            .linkpointFont(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if dialog.isTextBox {
                        let byteState = CheckedChipFlowErrorPolicy.textBoxByteState(
                            text: text,
                            maxBytes: ScriptDialog.maxReplyBytes
                        )
                        TextField(L10n.Shell.ScriptDialog.yourReply.key, text: $text)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .frame(minHeight: CGFloat(CheckedChipFlowErrorPolicy.minTouchTarget))
                            .accessibilityLabel(L10n.Shell.ScriptDialog.yourReply.key)
                            .accessibilityValue(byteState.counterText)
                            .accessibilityHint(
                                byteState.isOverLimit
                                    ? "Reply exceeds \(byteState.maxBytes) UTF-8 bytes"
                                    : (noticeIsError ? (notice ?? "") : "")
                            )
                        HStack(spacing: 8) {
                            if let errorKey = byteState.errorMessageKey {
                                HStack(spacing: 4) {
                                    Image(systemName: ThemedTextFieldErrorPolicy.errorIconSystemName)
                                        .foregroundStyle(theme.scheme.error.color)
                                        .accessibilityHidden(true)
                                    Text(
                                        AppLocalization.string(
                                            errorKey,
                                            locale: locale,
                                            placeholders: ["maxBytes": "\(byteState.maxBytes)"]
                                        )
                                    )
                                    .linkpointFont(.caption)
                                    .foregroundStyle(theme.scheme.error.color)
                                }
                                .accessibilityIdentifier("script_dialog_textbox_error")
                            }
                            Spacer(minLength: 0)
                            Text(byteState.counterText)
                                .linkpointMonospacedFont(.caption)
                                .foregroundStyle(byteState.isOverLimit ? theme.scheme.error.color : Color.secondary)
                                .accessibilityIdentifier("script_dialog_byte_counter")
                        }
                        Button(L10n.Shell.Common.submit.key) {
                            submitText(dialog: dialog)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .frame(minHeight: CGFloat(CheckedChipFlowErrorPolicy.minTouchTarget))
                        .disabled(!byteState.canSubmit)
                        .accessibilityHint(L10n.Shell.Ui.sendsYourTypedReplyToThe.key)
                    } else {
                        // Buttons in wire order, three to a row like
                        // the official viewer's grid. The tap answers
                        // by wire-order INDEX, not by label — two
                        // buttons may share a label, and the sim
                        // hears the index.
                        ForEach(buttonRows(dialog: dialog), id: \.first?.0) { row in
                            HStack(spacing: 8) {
                                ForEach(row, id: \.0) { pair in
                                    Button(pair.1.isEmpty ? "—" : pair.1) {
                                        answerButton(dialog: dialog, index: pair.0)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.large)
                                    .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                                    .accessibilityLabel(pair.1.isEmpty ? "Blank option \(pair.0 + 1)" : pair.1)
                                }
                            }
                        }
                    }
                    if let notice {
                        // Session 2078: ThemedInline
                        // adoption, script-dialog notice
                        // (only incumbent banner in this
                        // file). The dynamic error/status
                        // role maps through the adoption
                        // plan (status -> neutral polite,
                        // error assertive), no bottom
                        // action; the incumbent default
                        // font .footnote is passed
                        // explicitly so the host default
                        // .subheadline does not grow it.
                        // Answer/ignore siblings kept.
                        let plan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: noticeIsError
                                    ? .error : .status,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: notice,
                            tone: plan.tone,
                            announcementOverride:
                                plan.announcementOverride,
                            font: .footnote
                        )
                    }
                }
                .padding()
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Divider()
                    Button(L10n.Shell.Common.ignore.key, role: .cancel) {
                        socialChatStore.dismissScriptDialog(dialog)
                        reset()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityHint(L10n.Shell.Ui.dismissesThisScriptDialogWithoutSending.key)
                    .padding()
                }
                .background(theme.translucentBarStyle(reduceTransparency: reduceTransparency))
            }
            .linkpointFont(.body)
            .linkpointSheetChrome(
                verbatimTitle: dialog.displayObjectName,
                showsDismissButton: false
            )
            .linkpointPoliteStatus(dialogAnnouncement(for: dialog))
            .onChange(of: dialog.id) { _, _ in reset() }
        }
    }

    private func dialogAnnouncement(for dialog: ScriptDialog) -> String {
        let sender = dialog.displayObjectName == "—" ? "unknown object" : dialog.displayObjectName
        if dialog.message.isEmpty {
            return "Script dialog from \(sender)"
        }
        return "Script dialog from \(sender): \(dialog.message)"
    }

    /// Wire-order (index, label) pairs, three to a row.
    private func buttonRows(dialog: ScriptDialog) -> [[(Int, String)]] {
        let indexed = dialog.buttons.enumerated().map { ($0.offset, $0.element) }
        return indexed.chunked(into: 3)
    }

    private func answerButton(dialog: ScriptDialog, index: Int) {
        switch socialChatStore.answerScriptDialog(dialog, buttonIndex: index) {
        case .sent:
            reset()
        case .pendingCoreVerb:
            noticeIsError = false
            notice = "The reply is ready, but the core has no text-box reply verb yet — it sends once that lands. The dialog stays queued."
        case .refused(let reason):
            noticeIsError = true
            notice = reason
        }
    }

    private func submitText(dialog: ScriptDialog) {
        switch socialChatStore.answerScriptDialogText(dialog, text: text) {
        case .sent:
            reset()
        case .pendingCoreVerb:
            noticeIsError = false
            notice = "Your reply is ready — it sends once the core's text-box reply verb lands. The dialog stays queued."
        case .refused(let reason):
            noticeIsError = true
            notice = reason
        }
    }

    private func reset() {
        text = ""
        notice = nil
        noticeIsError = false
    }
}

private extension Array {
    /// Consecutive chunks of `size` (the button grid rows).
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0, !isEmpty else { return [] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}

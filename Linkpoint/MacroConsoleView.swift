// Linkpoint for iOS — the `/lua` console (U-59, design §14).
//
// The SwiftUI half of the shell-side remainder: a sheet over the
// connected view where the user runs macro scripts, watches `print`
// output and errors (with line numbers), sees which `on chat` /
// `on im` callbacks are registered, and edits the macro settings
// (command prefix, LSL opt-in, step budget, script name).
//
// What the console is NOT: it is a plain text editor plus Run —
// there are no variables, conditionals, or loops in the v1 DSL, so
// the console offers no repeat/loop/branch affordance and no
// unattended-botting affordance. A run is always the user's own
// explicit tap; nothing here schedules or re-runs a script on its
// own. Every macro action routes through the same enforcement point
// as the equivalent manual action (U-42 duty, §15 R-07), gated by
// `RlvaMacroGatePolicy` against live `CommerceInventoryStore.rlvaRestrictions`.
//
// iOS parameters honoured:
// - Touch-first: the Run button is a large full-width target; the
//   keyboard gets an explicit Done button (no keyboard-shortcut
//   assumptions — there is no Ctrl+Alt+L on a phone); toggles and
//   steppers are finger-sized.
// - Single-window sheet: the console is a `.sheet` over the one
//   window, with medium/large detents; it lays out inside the safe
//   area (notch / Dynamic Island / Home indicator).
// - Lifecycle: a run lives in the session scope. If iOS suspends
//   the app mid-run (a `wait` in flight), the run pauses with it —
//   the console never claims background execution.
// - The LSL opt-in toggle carries its warning in the same row:
//   another resident's object must not be able to drive the viewer
//   without the user knowing exactly what they turned on.

import SwiftUI

/// The `/lua` console sheet. Presented from ConnectedView; needs a
/// live session for runs, but the script text and settings load even
/// before one exists (the console can edit while disconnected — it
/// just cannot run until login).
struct MacroConsoleView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    @State private var scriptText: String = ""
    @State private var commandLine: String = ""
    @State private var outputLines: [String] = []
    @State private var callbacks: [MacroCallbackSummary] = []
    @State private var isRunning = false
    @State private var scriptLoaded = false
    @State private var saveNote: String = ""
    @State private var saveFailed = false
    @State private var lastRunStatus: String?
    @State private var lastRunError: String?
    @State private var settings: MacroPreferences = .default

    var body: some View {
        Group {
            if embeddedInNavigationStack {
                consoleContent
                    .linkpointSheetChrome(
                        title: L10n.Shell.Macro.consoleTitle,
                        embeddedInNavigationStack: true,
                        showsDismissButton: false
                    )
            } else {
                consoleContent
                    .linkpointSheetChrome(
                        title: L10n.Shell.Macro.consoleTitle,
                        embeddedInNavigationStack: false,
                        showsDismissButton: false
                    )
                    .presentationDetents([.medium, .large])
            }
        }
        .onAppear {
            settings = socialChatStore.macroPreferences
            loadScript()
            refreshCallbacks()
            // A script that ran at login leaves its result in the
            // bridge; show it once, then it is consumed (a second
            // opening never shows the same run twice).
            if let loginRun = socialChatStore.consumeAutomationScriptResult() {
                outputLines.append(L10n.Shell.Macro.ranAtLoginBanner.localized(in: locale))
                appendSummary(loginRun)
            }
        }
    }

    private var consoleContent: some View {
        Form {
            Section {
                TextEditor(text: $scriptText)
                    .linkpointFont(.body, design: .monospaced)
                    .frame(minHeight: 180)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel(L10n.Shell.Macro.automationScriptEditorA11y.key)
                    // Bevel per-field adoption
                    // (mirror c1276): the macro
                    // console script editor
                    // takes the s2066 text-field
                    // bevel host (sunken,
                    // rimless), applied on the
                    // editor control, section
                    // header outside. One
                    // hundred ninety-third
                    // per-field adoption site,
                    // twenty-sixth plain-field
                    // census gap after the
                    // labeled census completed
                    // at 144 opt-in call sites
                    // (s2257 login custom-start
                    // twenty-fifth; AO rename,
                    // Graphics preset-name and
                    // inventory alert fields
                    // deferred, system alert
                    // chrome; crash share editor
                    // is macOS fallback; chat
                    // local input already
                    // adopted past census
                    // window). No disabled gate
                    // on this editor, so enabled
                    // is true; theme env already
                    // present on MacroConsole-
                    // View. The s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // overlay decorative and
                    // hit-test-transparent,
                    // binding, font, frame,
                    // capitalization,
                    // autocorrection and
                    // accessibility untouched.
                    .textFieldWellBevelHost(
                        enabled: true,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
                HStack {
                    Button(L10n.Shell.Macro.saveScript.key) {
                        saveScript()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    Spacer()
                    if !saveNote.isEmpty {
                        // Mirror cycle 1153: ThemedInline
                        // adoption, macro save-note banner
                        // (only incumbent banner in this
                        // file). The dynamic error/status
                        // role maps through the adoption
                        // plan (status -> neutral polite,
                        // error assertive), font .caption
                        // preserved, no bottom action;
                        // save/run sibling buttons kept.
                        let plan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: saveFailed
                                    ? .error : .status,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: saveNote,
                            tone: plan.tone,
                            announcementOverride:
                                plan.announcementOverride,
                            font: .caption
                        )
                    }
                }
                Button {
                    runScript()
                } label: {
                    Text(isRunning ? L10n.Shell.Macro.runningEllipsis.key : L10n.Shell.Macro.runScript.key)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .disabled(isRunning || scriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if isRunning {
                    AccessibleLoadingRow(L10n.Shell.Macro.runningScriptEllipsis.localized(in: locale), font: .caption)
                }
                Text(L10n.Shell.Macro.runsOnceAsTheAutomation.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L10n.Shell.Macro.automationScriptHeader.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                HStack {
                    TextField(L10n.Shell.Macro.commandPlaceholder.key, text: $commandLine)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityLabel(L10n.Shell.Macro.singleMacroCommandA11y.key)
                        // Bevel per-field adoption
                        // (rotation 2027-01-01): the
                        // macro command-line field
                        // takes the s2066 text-field
                        // bevel host (sunken,
                        // rimless), applied on the
                        // field control, run button
                        // and section header outside.
                        // One hundred ninety-fourth
                        // per-field adoption site,
                        // twenty-seventh plain-field
                        // census gap after the
                        // labeled census completed
                        // at 144 opt-in call sites
                        // (mirror c1276 macro script
                        // editor twenty-sixth). No
                        // disabled gate on this
                        // field, so enabled is true;
                        // theme env already present
                        // on MacroConsoleView. The
                        // s2063 gate keeps non-
                        // skeuomorph packs unchanged
                        // (host nil on shipped packs,
                        // G-544-1); overlay decorative
                        // and hit-test-transparent,
                        // binding, capitalization,
                        // autocorrection, frame and
                        // accessibility untouched.
                        .textFieldWellBevelHost(
                            enabled: true,
                            isRectangular: theme.layout.cornerSmall == 0,
                            cornerSmallPt: theme.layout.cornerSmall)
                    Button(L10n.Shell.Macro.run.key) {
                        runCommandLine()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityLabel(L10n.Shell.Macro.runSingleCommandA11y.key)
                    .disabled(isRunning || commandLine.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityHint(L10n.Shell.Macro.runSingleCommandHint.key)
                }
                Text(L10n.Shell.Macro.oneCommandDescription.formatted(in: locale, values: ["prefix": settings.commandPrefix]))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L10n.Shell.Macro.oneCommandHeader.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                if outputLines.isEmpty {
                    Text(L10n.Shell.Macro.nothingRunYetPrintLines.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(outputLines.indices, id: \.self) { index in
                        Text(outputLines[index])
                            .linkpointFont(.body, design: .monospaced)
                            .textSelection(.enabled)
                    }
                }
                if !outputLines.isEmpty {
                    Button(L10n.Shell.Macro.clearOutput.key, role: .destructive) {
                        outputLines = []
                        lastRunStatus = nil
                        lastRunError = nil
                    }
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                }
            } header: {
                Text(L10n.Shell.Macro.outputHeader.key)
                    .accessibilityAddTraits(.isHeader)
            }
            .linkpointPoliteStatus(lastRunStatus)
            .linkpointAssertiveAlert(lastRunError)

            Section {
                if callbacks.isEmpty {
                    Text(L10n.Shell.Macro.noOnChatOnIm.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(callbacks) { callback in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.Shell.Macro.callbackRuleLine.formatted(in: locale, values: [
                                "kind": callback.kind,
                                "from": callback.fromText,
                                "command": callback.commandWord,
                            ]))
                            .linkpointFont(.body)
                            Text(L10n.Shell.Macro.registeredBy.formatted(in: locale, values: ["source": callback.sourceText]))
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Button(L10n.Shell.Common.refresh.key) {
                    refreshCallbacks()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityLabel(L10n.Shell.Macro.refreshCallbacksA11y.key)
                .accessibilityHint(L10n.Shell.Macro.refreshCallbacksHint.key)
            } header: {
                Text(L10n.Shell.Macro.callbacksHeader.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                // Bevel per-field adoption
                // (s2209): the macro command
                // prefix well takes the
                // s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on
                // the field control,
                // caption label outside
                // the overlay, per field
                // not to the section body.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding and
                // autocapitalization /
                // autocorrection untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Macro.commandPrefix.key,
                    text: $settings.commandPrefix,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                // Bevel per-field adoption
                // (mirror c1242): the macro
                // script file name well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on
                // the field control,
                // caption label outside
                // the overlay, per field
                // not to the section body.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding and
                // autocapitalization /
                // autocorrection untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Macro.scriptFileName.key,
                    text: $settings.automationScriptName,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                Stepper(
                    L10n.Shell.Macro.maxStepsPerRun.formatted(in: locale, values: ["count": "\(settings.maxStepsPerRun)"]),
                    value: $settings.maxStepsPerRun,
                    in: MacroPreferences.maxStepsRange
                )
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                AccessibleSwitchRow(
                    title: L10n.Shell.Macro.allowLslCommandsTitle.formatted(in: locale, values: ["prefix": settings.lslCommandPrefix]),
                    isOn: $settings.acceptLslCommands,
                    summary: settings.acceptLslCommands
                        ? L10n.Shell.Macro.allowLslCommandsOnSummary.formatted(in: locale, values: ["prefix": settings.lslCommandPrefix])
                        : L10n.Shell.Macro.offIsTheSafeDefault.localized(in: locale)
                )
                // Bevel per-field adoption
                // (s2210): the macro LSL
                // prefix well takes the
                // s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on
                // the field control,
                // caption label outside
                // the overlay, per field
                // not to the section body.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding and
                // autocapitalization /
                // autocorrection untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Macro.lslPrefix.key,
                    text: $settings.lslCommandPrefix,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                Button(L10n.Shell.Macro.saveSettings.key) {
                    socialChatStore.updateMacroPreferences(settings.clamped())
                    settings = socialChatStore.macroPreferences
                }
                .buttonStyle(.bordered)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                let rlvaSnapshot = WorldViewportActionCoordinator.rlvaAuditSnapshot(
                    from: commerceInventoryStore.rlvaRestrictions
                )
                Text(
                    rlvaSnapshot.enabled
                        ? L10n.Shell.Macro.enforcementRlvaActive.formatted(
                            in: locale,
                            values: ["count": "\(rlvaSnapshot.totalRestrictionCount)"]
                        )
                        : L10n.Shell.Macro.enforcementRlvaDisabled.localized(in: locale)
                )
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("macro_console_rlva_enforcement_status")
                Text(L10n.Shell.Macro.settingsFileCoreFormat.formatted(in: locale, values: ["text": settings.coreFormatText]))
                    .linkpointFont(.caption, design: .monospaced)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } header: {
                Text(L10n.Shell.Macro.settingsHeader.key)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(L10n.Shell.Macro.consoleTitle.key)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !embeddedInNavigationStack {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.close.key) { dismiss() }
                }
            }
            ToolbarItem(placement: .keyboard) {
                Button(L10n.Shell.Common.done.key) { dismissKeyboard() }
            }
        }
    }

    // MARK: - Script file

    private func loadScript() {
        guard !scriptLoaded else { return }
        scriptLoaded = true
        if let saved = socialChatStore.loadAutomationScriptText() {
            scriptText = saved
        } else {
            scriptText = MacroScriptStore.starterScript
            saveFailed = false
            saveNote = L10n.Shell.Macro.noSavedScriptNote.localized(in: locale)
        }
    }

    private func saveScript() {
        if socialChatStore.saveAutomationScriptText(scriptText) {
            saveFailed = false
            saveNote = L10n.Shell.Macro.savedNote.localized(in: locale)
        } else {
            saveFailed = true
            saveNote = L10n.Shell.Macro.saveFailedNote.localized(in: locale)
        }
    }

    // MARK: - Runs

    private func runScript() {
        guard !isRunning else { return }
        isRunning = true
        outputLines.append(L10n.Shell.Macro.runningScriptBanner.formatted(in: locale, values: ["name": settings.automationScriptName]))
        socialChatStore.runAutomationScriptText(scriptText) { summary in
            appendSummary(summary)
            refreshCallbacks()
            isRunning = false
        }
    }

    private func runCommandLine() {
        guard !isRunning else { return }
        isRunning = true
        let line = commandLine
        outputLines.append("› \(line)")
        socialChatStore.runConsoleCommand(line: line) { summary in
            appendSummary(summary)
            refreshCallbacks()
            isRunning = false
        }
        commandLine = ""
    }

    /// One run's result, in the order the core reports it: the
    /// `print` log first, then the outcome line, then the error (if
    /// any) with its line number — the order a user debugging a
    /// script needs.
    private func appendSummary(_ summary: MacroRunSummary) {
        for line in summary.logLines {
            outputLines.append(line)
        }
        outputLines.append(L10n.Shell.Macro.summaryBanner.formatted(in: locale, values: [
            "outcome": summary.outcomeText,
            "steps": "\(summary.stepsUsed)",
        ]))
        if let error = summary.errorText {
            let formattedError = L10n.Shell.Macro.errorFormat.formatted(in: locale, values: ["error": error])
            outputLines.append(formattedError)
            lastRunError = formattedError
            lastRunStatus = nil
        } else {
            lastRunStatus = L10n.Shell.Macro.summaryStatus.formatted(in: locale, values: [
                "outcome": summary.outcomeText,
                "steps": "\(summary.stepsUsed)",
            ])
            lastRunError = nil
        }
    }

    private func refreshCallbacks() {
        callbacks = socialChatStore.registeredMacroCallbacks()
    }

    private func dismissKeyboard() {
        PlatformBridge.resignFirstResponder()
    }
}

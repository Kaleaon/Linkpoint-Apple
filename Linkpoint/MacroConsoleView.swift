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
// as the equivalent manual action (U-42 duty, §15 R-07) — and no
// real RLVa gate exists yet (the core default is AllowAll), so the
// settings section says so in plain words instead of presenting
// enforcement as real.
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
import UIKit

/// The `/lua` console sheet. Presented from ConnectedView; needs a
/// live session for runs, but the script text and settings load even
/// before one exists (the console can edit while disconnected — it
/// just cannot run until login).
struct MacroConsoleView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.dismiss) private var dismiss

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
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $scriptText)
                        .linkpointFont(.body, design: .monospaced)
                        .frame(minHeight: 180)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Automation script editor")
                    HStack {
                        Button("Save script") {
                            saveScript()
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        Spacer()
                        if !saveNote.isEmpty {
                            AccessibleStatusBanner(
                                saveNote,
                                role: saveFailed ? .error : .status,
                                font: .caption
                            )
                        }
                    }
                    Button {
                        runScript()
                    } label: {
                        Text(isRunning ? "Running…" : "Run script")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .disabled(isRunning || scriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if isRunning {
                        AccessibleLoadingRow("Running script…", font: .caption)
                    }
                    Text("Runs once, as the automation-script file (LOCAL_FILE). The script also runs once at login when a file is saved.")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Automation script")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    HStack {
                        TextField("/lua say \"Hello\"", text: $commandLine)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityLabel("Single macro command")
                        Button("Run") {
                            runCommandLine()
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityLabel("Run single command")
                        .disabled(isRunning || commandLine.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityHint("Runs the entered macro command")
                    }
                    Text("One `/lua …` line — the core strips the \(settings.commandPrefix) prefix when present. One command, or one `on` registration.")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("One command")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    if outputLines.isEmpty {
                        Text("Nothing run yet. `print` lines, the outcome, and errors with line numbers appear here.")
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
                        Button("Clear output", role: .destructive) {
                            outputLines = []
                            lastRunStatus = nil
                            lastRunError = nil
                        }
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    }
                } header: {
                    Text("Output")
                        .accessibilityAddTraits(.isHeader)
                }
                .linkpointPoliteStatus(lastRunStatus)
                .linkpointAssertiveAlert(lastRunError)

                Section {
                    if callbacks.isEmpty {
                        Text("No `on chat` / `on im` callbacks registered. Register one from a script or a command line — the core fires it for inbound chat/IM only (never outbound, SYSTEM, or history rows).")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(callbacks) { callback in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("on \(callback.kind) \(callback.fromText) → \(callback.commandWord)")
                                    .linkpointFont(.body)
                                Text("Registered by \(callback.sourceText)")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    Button("Refresh") {
                        refreshCallbacks()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityLabel("Refresh callbacks")
                    .accessibilityHint("Refreshes the list of registered callbacks")
                } header: {
                    Text("Callbacks")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    TextField("Command prefix", text: $settings.commandPrefix)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityLabel("Command prefix")
                    TextField("Script file name", text: $settings.automationScriptName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityLabel("Script file name")
                    Stepper("Max steps per run: \(settings.maxStepsPerRun)", value: $settings.maxStepsPerRun, in: MacroPreferences.maxStepsRange)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    AccessibleSwitchRow(
                        title: "Allow in-world objects to run \(settings.lslCommandPrefix) commands (LSL)",
                        isOn: $settings.acceptLslCommands,
                        summary: settings.acceptLslCommands
                            ? "ON: an object that says \(settings.lslCommandPrefix) … to you can drive this viewer. Keep the LSL prefix private — it is the password. Turn this off when you do not need it."
                            : "OFF is the safe default: another resident's object cannot drive your viewer. LSL lines are refused while this is off."
                    )
                    TextField("LSL prefix", text: $settings.lslCommandPrefix)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityLabel("LSL command prefix")
                    Button("Save settings") {
                        socialChatStore.updateMacroPreferences(settings.clamped())
                        settings = socialChatStore.macroPreferences
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    Text("Enforcement: no RLVa gate exists yet — macros run with AllowAll until U-42 lands. Every macro action still goes through the same enforcement point as the equivalent manual action, so the gate will apply automatically when it exists.")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    Text("Settings file (core format): \(settings.coreFormatText)")
                        .linkpointFont(.caption, design: .monospaced)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } header: {
                    Text("Settings")
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("/lua console")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .keyboard) {
                    Button("Done") { dismissKeyboard() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            settings = socialChatStore.macroPreferences
            loadScript()
            refreshCallbacks()
            // A script that ran at login leaves its result in the
            // bridge; show it once, then it is consumed (a second
            // opening never shows the same run twice).
            if let loginRun = socialChatStore.consumeAutomationScriptResult() {
                outputLines.append("— automation script ran at login —")
                appendSummary(loginRun)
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
            saveNote = "No saved script yet — showing the starter."
        }
    }

    private func saveScript() {
        if socialChatStore.saveAutomationScriptText(scriptText) {
            saveFailed = false
            saveNote = "Saved."
        } else {
            saveFailed = true
            saveNote = "Save failed — not logged in, or storage unavailable."
        }
    }

    // MARK: - Runs

    private func runScript() {
        guard !isRunning else { return }
        isRunning = true
        outputLines.append("— running automation script (\(settings.automationScriptName)) —")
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
        outputLines.append("— \(summary.outcomeText) (\(summary.stepsUsed) steps) —")
        if let error = summary.errorText {
            outputLines.append("Error: \(error)")
            lastRunError = "Error: \(error)"
            lastRunStatus = nil
        } else {
            lastRunStatus = "\(summary.outcomeText) (\(summary.stepsUsed) steps)"
            lastRunError = nil
        }
    }

    private func refreshCallbacks() {
        callbacks = socialChatStore.registeredMacroCallbacks()
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
        )
    }
}

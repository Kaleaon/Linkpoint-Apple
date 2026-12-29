// LSLEditorSheetView.swift — Native SwiftUI LSL script editor sheet
// supporting both Inventory scripts and rezzed object-contained scripts,
// modeled after NotecardEditorView and gated on SimulatorConnectionGatePolicy
// for Surface.lslEditor.

import SwiftUI

struct LSLEditorSheetView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(ScriptDebugStore.self) private var scriptDebugStore
    @Environment(SessionModalCoordinator.self) private var modalCoordinator: SessionModalCoordinator?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    let target: LSLEditorTarget
    let onDismiss: () -> Void

    @State private var initialSource: String = ""
    @State private var sourceText: String = ""
    @State private var loading = true
    @State private var loadError: String?
    @State private var reloadNonce = 0

    @State private var isRunning = true
    @State private var isMono = true
    @State private var compiling = false
    @State private var controlBusy = false
    @State private var compileLogLines: [String] = []
    @State private var compileLogIsError = false
    @State private var statusBanner: String?
    @State private var confirmDiscardChanges = false

    @State private var cursorPosition: LSLCursorPosition = .start
    @State private var cursorCommand: LSLCursorCommand?
    @State private var showFindBar = false
    @State private var findQuery: String = ""
    @State private var replaceQuery: String = ""
    @State private var isCaseSensitive = false
    @State private var activeMatchIndex: Int?
    @State private var showGoToLine = false
    @State private var goToLineInput: String = ""

    private var connectionState: SimulatorConnectionGatePolicy.ConnectionState {
        LSLEditorRules.connectionState(from: lifecycleStore.state)
    }

    private var sceneActivity: SimulatorConnectionGatePolicy.SceneActivity {
        LSLEditorRules.sceneActivity(
            isForegroundActive: lifecycleStore.isSceneForegroundActive && scenePhase == .active
        )
    }

    private var connectionBanner: SimulatorConnectionGatePolicy.Banner? {
        SimulatorConnectionGatePolicy.banner(state: connectionState, scene: sceneActivity)
    }

    private var capabilities: LinkpointBaseCapabilities {
        commerceInventoryStore.baseCapabilities
    }

    private var isDirty: Bool {
        LSLEditorRules.isDirty(source: sourceText, initialSource: initialSource)
    }

    private var canEditText: Bool {
        LSLEditorRules.canEditLocalText(
            isModifiable: target.isModifiable,
            loading: loading,
            connectionState: connectionState,
            scene: sceneActivity
        )
    }

    private var canSaveCompile: Bool {
        LSLEditorRules.canSaveAndCompile(
            isModifiable: target.isModifiable,
            loading: loading,
            compiling: compiling,
            capabilityAvailable: capabilities.scriptCompile,
            connectionState: connectionState,
            scene: sceneActivity
        )
    }

    private var canToggleRunning: Bool {
        LSLEditorRules.canToggleRunning(
            isObjectScript: target.isObjectScript,
            isModifiable: target.isModifiable,
            loading: loading,
            busy: compiling || controlBusy,
            capabilityAvailable: capabilities.scriptControl,
            connectionState: connectionState,
            scene: sceneActivity
        )
    }

    private var canToggleMono: Bool {
        LSLEditorRules.canToggleMono(
            isModifiable: target.isModifiable,
            loading: loading,
            busy: compiling || controlBusy,
            capabilityAvailable: capabilities.scriptCompile,
            connectionState: connectionState,
            scene: sceneActivity
        )
    }

    private var canReset: Bool {
        LSLEditorRules.canResetScript(
            isObjectScript: target.isObjectScript,
            isModifiable: target.isModifiable,
            loading: loading,
            busy: compiling || controlBusy,
            capabilityAvailable: capabilities.scriptControl,
            connectionState: connectionState,
            scene: sceneActivity
        )
    }

    private var canClose: Bool {
        LSLEditorRules.canCloseSheet(
            compiling: compiling,
            connectionState: connectionState,
            scene: sceneActivity
        )
    }

    private var capabilityNotice: String? {
        LSLEditorRules.capabilityNotice(
            isObjectScript: target.isObjectScript,
            supportsScriptCompile: capabilities.scriptCompile,
            supportsScriptControl: capabilities.scriptControl
        )
    }

    private var mutatingDisabledHint: String? {
        SimulatorConnectionGatePolicy.disabledHint(
            kind: .simulatorMutating,
            state: connectionState,
            scene: sceneActivity
        )
    }

    private var canUseEditorNavigation: Bool {
        !loading && loadError == nil
    }

    private var compileErrorLines: Set<Int> {
        compileLogIsError ? LSLEditorRules.errorLineNumbers(from: compileLogLines) : []
    }

    private var currentSearchMatches: [NSRange] {
        guard showFindBar, !findQuery.isEmpty else { return [] }
        return LSLEditorRules.findMatches(
            query: findQuery,
            in: sourceText,
            caseSensitive: isCaseSensitive
        )
    }

    private var effectiveActiveMatchIndex: Int? {
        let count = currentSearchMatches.count
        guard count > 0 else { return nil }
        if let idx = activeMatchIndex, idx >= 0, idx < count {
            return idx
        }
        return 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerSubtitle

            if let banner = connectionBanner {
                noticeBanner(
                    banner.fallbackText,
                    tint: theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast)
                )
                .accessibilityIdentifier("lsl_editor_connection_banner")
            }

            if !target.isModifiable {
                noticeBanner(
                    "Read-only script: you do not have modify permission to edit, compile, or reset this script.",
                    tint: .secondary
                )
                .accessibilityIdentifier("lsl_editor_readonly_banner")
            } else if let capabilityNotice {
                noticeBanner(capabilityNotice, tint: .secondary)
                    .accessibilityIdentifier("lsl_editor_capability_banner")
            }

            if showFindBar, canUseEditorNavigation {
                findAndReplaceBar
            }

            if showGoToLine, canUseEditorNavigation {
                goToLineBar
            }

            editorBody

            footerStatusBar

            controlsBar

            if let statusBanner {
                Text(statusBanner)
                    .linkpointFont(.footnote)
                    .foregroundStyle(Color.accentColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .linkpointPoliteStatus(statusBanner)
                    .accessibilityIdentifier("lsl_editor_status_message")
            }

            if !compileLogLines.isEmpty {
                compileOutputSection
            }
        }
        .padding()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.close.key) {
                    guard canClose else { return }
                    if LSLEditorRules.shouldConfirmDiscard(
                        source: sourceText,
                        initialSource: initialSource
                    ) {
                        confirmDiscardChanges = true
                    } else {
                        onDismiss()
                    }
                }
                .frame(minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt))
                .disabled(!canClose)
                .accessibilityIdentifier("lsl_editor_close_button")
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: target.scriptName,
            showsDismissButton: false
        )
        .accessibilityIdentifier("lsl_editor_sheet")
        .interactiveDismissDisabled(
            LSLEditorRules.shouldPreventInteractiveDismiss(
                source: sourceText,
                initialSource: initialSource,
                compiling: compiling
            )
        )
        .linkpointSheetCanDismiss(
            !LSLEditorRules.shouldPreventInteractiveDismiss(
                source: sourceText,
                initialSource: initialSource,
                compiling: compiling
            )
        )
        .confirmationDialog(
            L10n.Shell.Ui.discardUnsavedChanges.key,
            isPresented: $confirmDiscardChanges,
            titleVisibility: .visible
        ) {
            Button(L10n.Shell.ShapeStudio.discardChanges.key, role: .destructive) {
                onDismiss()
            }
            Button(L10n.Shell.Ui.keepEditing.key, role: .cancel) {}
        } message: {
            Text(L10n.Shell.Ui.lslDiscardChangesMessage.key)
        }
        .task(id: "\(target.id)-\(reloadNonce)") {
            await loadScriptSource()
        }
        .onChange(of: findQuery) { _, _ in
            syncActiveMatchAfterQueryChange()
        }
        .onChange(of: isCaseSensitive) { _, _ in
            syncActiveMatchAfterQueryChange()
        }
    }

    private var headerSubtitle: some View {
        HStack(spacing: 8) {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(target.containerLabel)
                    .linkpointFont(.subheadline)
                    .lineLimit(1)
                Text(target.permissionSummary)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                showFindBar.toggle()
                if showFindBar {
                    syncActiveMatchAfterQueryChange()
                }
            } label: {
                Label(L10n.Shell.Ui.lslFind.key, systemImage: "magnifyingglass")
                    .labelStyle(.iconOnly)
                    .frame(
                        minWidth: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt),
                        minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt)
                    )
            }
            .buttonStyle(.bordered)
            .disabled(!canUseEditorNavigation)
            .accessibilityLabel(L10n.Shell.Ui.lslFind.key)
            .accessibilityIdentifier("lsl_editor_find_toggle_button")
        }
    }

    private func noticeBanner(_ text: String, tint: Color) -> some View {
        Text(text)
            .linkpointFont(.footnote)
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .linkpointPoliteStatus(text)
    }

    @ViewBuilder
    private var editorBody: some View {
        if loading {
            VStack(spacing: 12) {
                AccessibleLoadingRow("Loading script source…")
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
        } else if let loadError {
            VStack(alignment: .leading, spacing: 10) {
                Text(loadError)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                    .linkpointPoliteStatus(loadError)
                Button(L10n.Common.retry.key) {
                    reloadNonce += 1
                }
                .buttonStyle(.bordered)
                .frame(minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt))
                .accessibilityIdentifier("lsl_editor_retry_button")
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 180, alignment: .leading)
        } else {
            LSLCodeTextView(
                text: $sourceText,
                cursorPosition: $cursorPosition,
                isEditable: canEditText,
                theme: theme,
                errorLines: compileErrorLines,
                searchMatches: currentSearchMatches,
                activeMatchIndex: effectiveActiveMatchIndex,
                cursorCommand: cursorCommand
            )
            .frame(minHeight: 180, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(.separator, lineWidth: 1)
            }
            .accessibilityIdentifier("lsl_editor_source_input")
        }
    }

    private var findAndReplaceBar: some View {
        let matches = currentSearchMatches
        let activeIdx = effectiveActiveMatchIndex
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                // Bevel per-field adoption
                // (mirror cycle 1239): the
                // LSL editor find well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the find bar. The
                // s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding, prompt,
                // identifier and rounded-
                // border style untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Ui.lslFind.key,
                    text: $findQuery,
                    prompt: L10n.Shell.Ui.lslFindPlaceholder.key,
                    accessibilityIdentifier: "lsl_editor_find_input",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .textFieldStyle(.roundedBorder)
                #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()

                Button {
                    isCaseSensitive.toggle()
                } label: {
                    Image(systemName: "textformat")
                        .frame(
                            minWidth: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt),
                            minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt)
                        )
                }
                .buttonStyle(.bordered)
                .tint(isCaseSensitive ? Color.accentColor : .secondary)
                .accessibilityLabel(L10n.Shell.Ui.lslCaseSensitive.key)
                .accessibilityAddTraits(isCaseSensitive ? .isSelected : [])
                .accessibilityIdentifier("lsl_editor_case_sensitive_button")

                Button {
                    stepSearchMatch(forward: false)
                } label: {
                    Image(systemName: "chevron.up")
                        .frame(
                            minWidth: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt),
                            minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt)
                        )
                }
                .buttonStyle(.bordered)
                .disabled(matches.isEmpty)
                .accessibilityLabel(L10n.Shell.Ui.lslPreviousMatch.key)
                .accessibilityIdentifier("lsl_editor_prev_match_button")

                Button {
                    stepSearchMatch(forward: true)
                } label: {
                    Image(systemName: "chevron.down")
                        .frame(
                            minWidth: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt),
                            minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt)
                        )
                }
                .buttonStyle(.bordered)
                .disabled(matches.isEmpty)
                .accessibilityLabel(L10n.Shell.Ui.lslNextMatch.key)
                .accessibilityIdentifier("lsl_editor_next_match_button")
            }

            if !findQuery.isEmpty {
                Group {
                    if let activeIdx, !matches.isEmpty {
                        Text(
                            L10n.Shell.Ui.lslMatchCounter.formatted(
                                in: locale,
                                [
                                    "current": "\(activeIdx + 1)",
                                    "total": "\(matches.count)",
                                ]
                            )
                        )
                    } else {
                        Text(L10n.Shell.Ui.lslNoMatches.key)
                    }
                }
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("lsl_editor_match_counter")
            }

            HStack(alignment: .bottom, spacing: 8) {
                // Bevel per-field adoption
                // (session 2205): the LSL
                // editor replace well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled forwarded
                // from canEditText matching
                // .disabled(!canEditText)),
                // host on the field
                // control, caption label
                // outside the overlay, per
                // field not to the find
                // bar. The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding, prompt,
                // identifier, rounded-
                // border style and
                // disabled gate untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Ui.replace.key,
                    text: $replaceQuery,
                    prompt: L10n.Shell.Ui.lslReplacePlaceholder.key,
                    accessibilityIdentifier: "lsl_editor_replace_input",
                    bevelEnabled: canEditText,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .textFieldStyle(.roundedBorder)
                #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()
                    .disabled(!canEditText)

                Button(L10n.Shell.Ui.replace.key) {
                    handleReplaceCurrentMatch()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt))
                .disabled(!canEditText || matches.isEmpty)
                .accessibilityIdentifier("lsl_editor_replace_button")

                Button(L10n.Shell.Ui.lslReplaceAll.key) {
                    handleReplaceAllMatches()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt))
                .disabled(!canEditText || matches.isEmpty)
                .accessibilityIdentifier("lsl_editor_replace_all_button")
            }
        }
        .padding(10)
        .background(
            theme.scheme.surfaceContainerLow.color,
            in: RoundedRectangle(cornerRadius: 8)
        )
        .accessibilityIdentifier("lsl_editor_find_bar")
    }

    private var goToLineBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            // Bevel per-field adoption
            // (session 2206): the LSL
            // editor go-to-line well
            // takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true, no
            // disabled gate on the
            // field itself), host on
            // the field control,
            // caption label outside
            // the overlay, per field
            // not to the go-to-line
            // bar. The s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is
            // decorative and
            // hit-test-transparent,
            // label, binding, prompt,
            // identifier, rounded-
            // border style, keyboard
            // type and submit handler
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Ui.lslLineNumber.key,
                text: $goToLineInput,
                prompt: L10n.Shell.Ui.lslLineNumber.key,
                accessibilityIdentifier: "lsl_editor_goto_line_input",
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .textFieldStyle(.roundedBorder)
            #if canImport(UIKit)
                .keyboardType(.numberPad)
            #endif
                .onSubmit {
                    handleGoToLineSubmit()
                }

            Button(L10n.Shell.Ui.lslGo.key) {
                handleGoToLineSubmit()
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt))
            .disabled(Int(goToLineInput.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
            .accessibilityIdentifier("lsl_editor_goto_line_submit_button")

            Button(L10n.Common.close.key) {
                showGoToLine = false
            }
            .buttonStyle(.bordered)
            .frame(minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt))
            .accessibilityIdentifier("lsl_editor_goto_line_close_button")
        }
        .padding(10)
        .background(
            theme.scheme.surfaceContainerLow.color,
            in: RoundedRectangle(cornerRadius: 8)
        )
        .accessibilityIdentifier("lsl_editor_goto_line_bar")
    }

    private var footerStatusBar: some View {
        HStack(spacing: 10) {
            Text(
                L10n.Shell.Ui.lslCursorPosition.formatted(
                    in: locale,
                    [
                        "line": "\(cursorPosition.line)",
                        "column": "\(cursorPosition.column)",
                    ]
                )
            )
            .linkpointMonospacedFont(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("lsl_editor_cursor_position")

            Button(L10n.Shell.Ui.lslGoToLine.key) {
                goToLineInput = "\(cursorPosition.line)"
                showGoToLine.toggle()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt))
            .disabled(!canUseEditorNavigation)
            .accessibilityIdentifier("lsl_editor_goto_line_button")

            Text(
                L10n.Shell.Ui.lslByteCountUtf8.formatted(
                    in: locale,
                    ["count": "\(LSLEditorRules.byteCount(sourceText))"]
                )
            )
            .linkpointFont(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("lsl_editor_byte_count")

            Spacer()

            if isDirty {
                Text(L10n.Shell.Ui.unsavedChanges.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("lsl_editor_dirty_badge")
            }
        }
    }

    private var controlsBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                if target.isObjectScript {
                    AccessibleInlineToggle(
                        title: L10n.Shell.Ui.lslRunning.localized(in: locale),
                        isOn: Binding(
                            get: { isRunning },
                            set: { newValue in
                                handleToggleRunning(newValue)
                            }
                        ),
                        accessibilityLabel: L10n.Shell.Ui.lslRunning.localized(in: locale),
                        enabled: canToggleRunning,
                        accessibilityHint: mutatingDisabledHint,
                        accessibilityIdentifier: "lsl_editor_running_toggle"
                    )
                    .linkpointFont(.subheadline)
                }

                AccessibleInlineToggle(
                    title: L10n.Shell.Ui.lslMono.localized(in: locale),
                    isOn: Binding(
                        get: { isMono },
                        set: { newValue in
                            handleToggleMono(newValue)
                        }
                    ),
                    accessibilityLabel: L10n.Shell.Ui.lslMono.localized(in: locale),
                    enabled: canToggleMono,
                    accessibilityHint: mutatingDisabledHint,
                    accessibilityIdentifier: "lsl_editor_mono_toggle"
                )
                .linkpointFont(.subheadline)
            }

            HStack(spacing: 10) {
                if target.isObjectScript {
                    Button {
                        handleResetScript()
                    } label: {
                        Label(L10n.Shell.Common.reset.key, systemImage: "arrow.counterclockwise")
                            .frame(maxWidth: .infinity, minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt))
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canReset)
                    .accessibilityHint(mutatingDisabledHint ?? "")
                    .accessibilityIdentifier("lsl_editor_reset_button")
                }

                Button {
                    handleSaveAndCompile()
                } label: {
                    HStack(spacing: 6) {
                        if compiling {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityHidden(true)
                        }
                        Text(compiling ? "Compiling…" : "Save & Compile")
                    }
                    .frame(maxWidth: .infinity, minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt))
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSaveCompile)
                .accessibilityHint(mutatingDisabledHint ?? "")
                .accessibilityIdentifier("lsl_editor_save_compile_button")

                if target.isObjectScript {
                    Button {
                        scriptDebugStore.focusObject(
                            id: target.objectId,
                            fallbackName: target.containerLabel
                        )
                        onDismiss()
                        modalCoordinator?.present(.tool(.scriptDebugConsole))
                    } label: {
                        Label(
                            L10n.Shell.ScriptDebug.openFromEditor.key,
                            systemImage: "ladybug"
                        )
                        .frame(minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt))
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("lsl_editor_open_script_debug_button")
                }
            }
        }
    }

    private var compileOutputSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.Shell.Ui.compilerOutput.key)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(compileLogLines.enumerated()), id: \.offset) { index, line in
                        let diagnostic = LSLEditorRules.parseCompileDiagnostic(line)
                        if let location = diagnostic.location {
                            Button {
                                jumpTo(line: location.line, column: location.column)
                            } label: {
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "arrow.turn.down.right")
                                        .foregroundStyle(
                                            compileLogIsError ? theme.scheme.error.color : Color.accentColor
                                        )
                                    Text(line)
                                        .linkpointMonospacedFont(.caption)
                                        .foregroundStyle(
                                            compileLogIsError ? theme.scheme.error.color : .primary
                                        )
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(
                                    maxWidth: .infinity,
                                    minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt),
                                    alignment: .leading
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("lsl_editor_compile_diagnostic_\(index)")
                        } else {
                            Text(line)
                                .linkpointMonospacedFont(.caption)
                                .foregroundStyle(compileLogIsError ? theme.scheme.error.color : .primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 110)
            .background(
                (compileLogIsError ? theme.scheme.error.color : Color.secondary).opacity(0.1),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .linkpointPoliteStatus(compileLogLines.joined(separator: " "))
            .accessibilityIdentifier("lsl_editor_compile_log")
        }
    }

    private func jumpTo(line: Int, column: Int = 1) {
        let offset = LSLEditorRules.utf16Offset(line: line, column: column, in: sourceText)
        cursorPosition = LSLEditorRules.cursorPosition(atUTF16Offset: offset, in: sourceText)
        cursorCommand = LSLCursorCommand(utf16Offset: offset)
    }

    private func handleGoToLineSubmit() {
        let trimmed = goToLineInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let lineNumber = Int(trimmed) else { return }
        jumpTo(line: lineNumber, column: 1)
        showGoToLine = false
    }

    private func syncActiveMatchAfterQueryChange() {
        let matches = currentSearchMatches
        guard !matches.isEmpty else {
            activeMatchIndex = nil
            return
        }
        activeMatchIndex = 0
        selectMatch(at: 0, in: matches)
    }

    private func stepSearchMatch(forward: Bool) {
        let matches = currentSearchMatches
        guard let nextIndex = LSLEditorRules.nextMatchIndex(
            current: effectiveActiveMatchIndex,
            count: matches.count,
            forward: forward
        ) else {
            activeMatchIndex = nil
            return
        }
        activeMatchIndex = nextIndex
        selectMatch(at: nextIndex, in: matches)
    }

    private func selectMatch(at index: Int, in matches: [NSRange]) {
        guard index >= 0, index < matches.count else { return }
        let range = matches[index]
        cursorPosition = LSLEditorRules.cursorPosition(atUTF16Offset: range.location, in: sourceText)
        cursorCommand = LSLCursorCommand(utf16Range: range)
    }

    private func handleReplaceCurrentMatch() {
        guard canEditText else { return }
        let matches = currentSearchMatches
        guard let idx = effectiveActiveMatchIndex, idx < matches.count else { return }
        let targetRange = matches[idx]
        guard let replaced = LSLEditorRules.replaceMatch(
            at: targetRange,
            with: replaceQuery,
            in: sourceText
        ) else { return }
        sourceText = replaced.updatedSource
        let updatedMatches = LSLEditorRules.findMatches(
            query: findQuery,
            in: replaced.updatedSource,
            caseSensitive: isCaseSensitive
        )
        if updatedMatches.isEmpty {
            activeMatchIndex = nil
            cursorCommand = LSLCursorCommand(utf16Range: replaced.insertedRange)
        } else {
            let nextIdx = min(idx, updatedMatches.count - 1)
            activeMatchIndex = nextIdx
            selectMatch(at: nextIdx, in: updatedMatches)
        }
    }

    private func handleReplaceAllMatches() {
        guard canEditText else { return }
        let result = LSLEditorRules.replaceAll(
            query: findQuery,
            with: replaceQuery,
            in: sourceText,
            caseSensitive: isCaseSensitive
        )
        guard result.count > 0 else { return }
        sourceText = result.updatedSource
        activeMatchIndex = nil
    }

    @MainActor
    private func loadScriptSource() async {
        loading = true
        loadError = nil
        do {
            let fetched = try await commerceInventoryStore.fetchScriptSource(target: target)
            initialSource = fetched
            sourceText = fetched
            if case .objectScript(let localId, _, let item, _) = target,
               let runningState = await commerceInventoryStore.requestScriptRunning(
                   localId: localId,
                   itemId: item.itemId
               ) {
                isRunning = runningState
            }
        } catch {
            loadError = error.localizedDescription
        }
        loading = false
    }

    private func handleToggleRunning(_ newValue: Bool) {
        guard case .objectScript(let localId, _, let item, _) = target else { return }
        let outcome = SimulatorConnectionGatePolicy.run(
            state: { connectionState },
            scene: sceneActivity,
            onRefused: { _ in
                statusBanner = connectionBanner?.fallbackText ?? "Not connected to simulator."
            },
            action: {}
        )
        guard outcome.didDispatch else { return }
        controlBusy = true
        statusBanner = nil
        Task { @MainActor in
            let confirmed = await commerceInventoryStore.setScriptRunning(
                localId: localId,
                itemId: item.itemId,
                running: newValue
            )
            controlBusy = false
            if confirmed {
                isRunning = newValue
                statusBanner = newValue ? "Script is now running." : "Script paused."
            } else {
                statusBanner = "Could not update script running state."
            }
        }
    }

    private func handleToggleMono(_ newValue: Bool) {
        let outcome = SimulatorConnectionGatePolicy.runApplyingLocalMutation(
            state: { connectionState },
            scene: sceneActivity,
            onRefused: { _ in
                statusBanner = connectionBanner?.fallbackText ?? "Not connected to simulator."
            },
            action: {},
            applyLocal: {
                isMono = newValue
                statusBanner = newValue
                    ? "Target set to Mono. Tap Save & Compile to apply."
                    : "Target set to LSO. Tap Save & Compile to apply."
            }
        )
        _ = outcome
    }

    private func handleResetScript() {
        guard case .objectScript(let localId, _, let item, _) = target else { return }
        let outcome = SimulatorConnectionGatePolicy.run(
            state: { connectionState },
            scene: sceneActivity,
            onRefused: { _ in
                statusBanner = connectionBanner?.fallbackText ?? "Not connected to simulator."
            },
            action: {}
        )
        guard outcome.didDispatch else { return }
        controlBusy = true
        statusBanner = nil
        Task { @MainActor in
            let ok = await commerceInventoryStore.resetScript(
                localId: localId,
                itemId: item.itemId
            )
            controlBusy = false
            statusBanner = ok
                ? "Reset \"\(target.scriptName)\"."
                : "Could not reset \"\(target.scriptName)\"."
        }
    }

    private func handleSaveAndCompile() {
        let outcome = SimulatorConnectionGatePolicy.run(
            state: { connectionState },
            scene: sceneActivity,
            onRefused: { _ in
                statusBanner = connectionBanner?.fallbackText ?? "Not connected to simulator."
            },
            action: {}
        )
        guard outcome.didDispatch else { return }
        compiling = true
        statusBanner = nil
        let submittedSource = sourceText
        let requestedRunning = isRunning
        let requestedMono = isMono
        Task { @MainActor in
            let result = await commerceInventoryStore.saveAndCompileScript(
                target: target,
                source: submittedSource,
                running: requestedRunning,
                mono: requestedMono
            )
            compiling = false
            switch result {
            case .succeeded(let lines, let confirmedRunning, let confirmedMono):
                initialSource = submittedSource
                isRunning = confirmedRunning
                isMono = confirmedMono
                compileLogIsError = false
                compileLogLines = lines.isEmpty ? ["Compile successful."] : lines
                statusBanner = "Saved and compiled \"\(target.scriptName)\"."
            case .compileErrors(let lines):
                compileLogIsError = true
                compileLogLines = lines.isEmpty ? ["Script compilation failed."] : lines
                statusBanner = "Compile failed. Review compiler output below."
            case .unavailable(let reason), .failed(let reason):
                compileLogIsError = true
                compileLogLines = [reason]
                statusBanner = reason
            }
        }
    }
}

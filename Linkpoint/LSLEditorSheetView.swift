// LSLEditorSheetView.swift — Native SwiftUI LSL script editor sheet
// supporting both Inventory scripts and rezzed object-contained scripts,
// modeled after NotecardEditorView and gated on SimulatorConnectionGatePolicy
// for Surface.lslEditor.

import SwiftUI

struct LSLEditorSheetView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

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

    @State private var cursorPosition = LSLCursorPosition(line: 1, column: 1)
    @State private var showFindReplace = false
    @State private var findQuery = ""
    @State private var replaceQuery = ""
    @State private var findCaseSensitive = false
    @State private var activeMatchIndex: Int?
    @State private var editorCommand: LSLCodeEditorCommand?
    @State private var editorCommandNonce = 0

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

    private var searchMatches: [LSLUTF16Range] {
        guard showFindReplace, !findQuery.isEmpty else { return [] }
        return LSLSearchEngine.findMatches(
            in: sourceText,
            query: findQuery,
            caseSensitive: findCaseSensitive
        )
    }

    private var resolvedActiveMatchIndex: Int? {
        guard !searchMatches.isEmpty else { return nil }
        if let activeMatchIndex, activeMatchIndex >= 0, activeMatchIndex < searchMatches.count {
            return activeMatchIndex
        }
        return 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerSubtitle

            if let banner = connectionBanner {
                noticeBanner(banner.fallbackText, tint: .orange)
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

            if showFindReplace && !loading && loadError == nil {
                findReplaceBar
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
            reconcileActiveMatchSelection(selectInEditor: true)
        }
        .onChange(of: findCaseSensitive) { _, _ in
            reconcileActiveMatchSelection(selectInEditor: true)
        }
        .onChange(of: sourceText) { _, _ in
            reconcileActiveMatchSelection(selectInEditor: false)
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
                showFindReplace.toggle()
                if showFindReplace {
                    reconcileActiveMatchSelection(selectInEditor: !findQuery.isEmpty)
                }
            } label: {
                Image(systemName: "magnifyingglass")
                    .frame(
                        minWidth: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt),
                        minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt)
                    )
            }
            .buttonStyle(.bordered)
            .disabled(loading || loadError != nil)
            .accessibilityLabel(L10n.Shell.Ui.lslFindAndReplace.localized(in: locale))
            .accessibilityIdentifier("lsl_editor_find_toggle_button")
        }
    }

    private var findReplaceBar: some View {
        let matches = searchMatches
        let currentIndex = resolvedActiveMatchIndex
        let hasMatches = !matches.isEmpty
        let canReplace = canEditText && hasMatches
        let minTouch = CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField(
                    L10n.Shell.Ui.lslFindPlaceholder.key,
                    text: $findQuery
                )
                .linkpointMonospacedFont(.footnote)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("lsl_editor_find_input")

                Button {
                    findCaseSensitive.toggle()
                } label: {
                    Image(systemName: "textformat")
                        .linkpointFont(.caption, weight: findCaseSensitive ? .bold : .regular)
                        .frame(minWidth: minTouch, minHeight: minTouch)
                }
                .buttonStyle(.bordered)
                .tint(findCaseSensitive ? theme.scheme.primary.color : theme.scheme.outline.color)
                .accessibilityLabel(L10n.Shell.Ui.lslMatchCase.localized(in: locale))
                .accessibilityAddTraits(findCaseSensitive ? .isSelected : [])
                .accessibilityIdentifier("lsl_editor_find_case_toggle")

                Text(LSLSearchEngine.matchSummary(currentIndex: currentIndex, totalCount: matches.count))
                    .linkpointFont(.caption, monospacedDigit: true)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 34, alignment: .trailing)
                    .accessibilityIdentifier("lsl_editor_find_match_count")

                Button {
                    stepToMatch(forward: false)
                } label: {
                    Image(systemName: "chevron.up")
                        .frame(minWidth: minTouch, minHeight: minTouch)
                }
                .buttonStyle(.bordered)
                .disabled(!hasMatches)
                .accessibilityLabel(L10n.Shell.Ui.lslPreviousMatch.localized(in: locale))
                .accessibilityIdentifier("lsl_editor_find_previous_button")

                Button {
                    stepToMatch(forward: true)
                } label: {
                    Image(systemName: "chevron.down")
                        .frame(minWidth: minTouch, minHeight: minTouch)
                }
                .buttonStyle(.bordered)
                .disabled(!hasMatches)
                .accessibilityLabel(L10n.Shell.Ui.lslNextMatch.localized(in: locale))
                .accessibilityIdentifier("lsl_editor_find_next_button")
            }

            HStack(spacing: 6) {
                TextField(
                    L10n.Shell.Ui.lslReplacePlaceholder.key,
                    text: $replaceQuery
                )
                .linkpointMonospacedFont(.footnote)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(!canEditText)
                .accessibilityIdentifier("lsl_editor_replace_input")

                Button(L10n.Shell.Ui.replace.key) {
                    replaceCurrentMatch()
                }
                .linkpointFont(.caption)
                .buttonStyle(.bordered)
                .frame(minHeight: minTouch)
                .disabled(!canReplace)
                .accessibilityIdentifier("lsl_editor_replace_button")

                Button(L10n.Shell.Ui.lslReplaceAll.key) {
                    replaceAllMatches()
                }
                .linkpointFont(.caption)
                .buttonStyle(.bordered)
                .frame(minHeight: minTouch)
                .disabled(!canReplace)
                .accessibilityIdentifier("lsl_editor_replace_all_button")
            }
        }
        .padding(8)
        .background(
            theme.scheme.surfaceContainerLow.color,
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
        }
        .accessibilityIdentifier("lsl_editor_find_replace_bar")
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
                    .foregroundStyle(.red)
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
            LSLCodeEditorView(
                text: $sourceText,
                cursorPosition: $cursorPosition,
                isEditable: canEditText,
                searchMatches: searchMatches,
                activeMatchIndex: resolvedActiveMatchIndex,
                command: editorCommand
            )
            .frame(minHeight: 180, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(.separator, lineWidth: 1)
            }
        }
    }

    private var footerStatusBar: some View {
        HStack(spacing: 12) {
            Text(
                L10n.Shell.Ui.lslCursorPosition.formatted(
                    in: locale,
                    [
                        "line": "\(cursorPosition.line)",
                        "col": "\(cursorPosition.column)",
                    ]
                )
            )
            .linkpointFont(.caption, monospacedDigit: true)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("lsl_editor_cursor_position")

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
                        }
                        Text(compiling ? "Compiling…" : "Save & Compile")
                    }
                    .frame(maxWidth: .infinity, minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt))
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSaveCompile)
                .accessibilityHint(mutatingDisabledHint ?? "")
                .accessibilityIdentifier("lsl_editor_save_compile_button")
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
                    ForEach(Array(compileLogLines.enumerated()), id: \.offset) { idx, line in
                        if let parsed = LSLEditorRules.parseCompileErrorLine(line) {
                            Button {
                                jumpToError(parsed)
                            } label: {
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "arrow.turn.down.right")
                                        .linkpointFont(.caption2)
                                        .foregroundStyle(theme.scheme.error.color)
                                        .padding(.top, 2)
                                    Text(line)
                                        .linkpointMonospacedFont(.caption)
                                        .foregroundStyle(theme.scheme.error.color)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(.vertical, 4)
                                .padding(.horizontal, 6)
                                .frame(
                                    minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt),
                                    alignment: .leading
                                )
                                .background(
                                    theme.scheme.error.color.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(
                                L10n.Shell.Ui.lslJumpToErrorLine.formatted(
                                    in: locale,
                                    [
                                        "line": "\(parsed.line)",
                                        "col": "\(parsed.column)",
                                    ]
                                )
                            )
                            .accessibilityIdentifier("lsl_editor_compile_error_row_\(idx)")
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

    @MainActor
    private func loadScriptSource() async {
        loading = true
        loadError = nil
        do {
            let fetched = try await commerceInventoryStore.fetchScriptSource(target: target)
            initialSource = fetched
            sourceText = fetched
            if case .objectScript(let localId, _, let item) = target,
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
        guard case .objectScript(let localId, _, let item) = target else { return }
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
        guard case .objectScript(let localId, _, let item) = target else { return }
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

    private func dispatchEditorCommand(_ action: LSLCodeEditorCommand.Action) {
        editorCommandNonce += 1
        editorCommand = LSLCodeEditorCommand(nonce: editorCommandNonce, action: action)
    }

    private func jumpToError(_ error: LSLCompileErrorCoordinate) {
        cursorPosition = error.cursorPosition
        dispatchEditorCommand(.jumpTo(line: error.line, column: error.column, highlightLine: true))
    }

    private func reconcileActiveMatchSelection(selectInEditor: Bool) {
        let matches = searchMatches
        guard !matches.isEmpty else {
            activeMatchIndex = nil
            return
        }
        let nextIndex: Int
        if let activeMatchIndex, activeMatchIndex >= 0, activeMatchIndex < matches.count {
            nextIndex = activeMatchIndex
        } else {
            nextIndex = 0
        }
        activeMatchIndex = nextIndex
        if selectInEditor {
            dispatchEditorCommand(.selectRange(matches[nextIndex]))
        }
    }

    private func stepToMatch(forward: Bool) {
        let matches = searchMatches
        let nextIndex = forward
            ? LSLSearchEngine.nextMatchIndex(current: resolvedActiveMatchIndex, matchCount: matches.count)
            : LSLSearchEngine.previousMatchIndex(current: resolvedActiveMatchIndex, matchCount: matches.count)
        guard let nextIndex else { return }
        activeMatchIndex = nextIndex
        dispatchEditorCommand(.selectRange(matches[nextIndex]))
    }

    private func replaceCurrentMatch() {
        guard canEditText else { return }
        let matches = searchMatches
        guard let index = resolvedActiveMatchIndex, index < matches.count else { return }
        dispatchEditorCommand(.replaceRange(matches[index], with: replaceQuery))
    }

    private func replaceAllMatches() {
        guard canEditText, !findQuery.isEmpty else { return }
        dispatchEditorCommand(
            .replaceAll(
                query: findQuery,
                replacement: replaceQuery,
                caseSensitive: findCaseSensitive
            )
        )
    }
}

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

    var body: some View {
        NavigationStack {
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
            .navigationTitle(target.scriptName)
            .navigationBarTitleDisplayMode(.inline)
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
            TextEditor(text: $sourceText)
                .linkpointMonospacedFont(.callout)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(minHeight: 180, maxHeight: .infinity)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(.separator, lineWidth: 1)
                }
                .disabled(!canEditText)
                .accessibilityIdentifier("lsl_editor_source_input")
        }
    }

    private var footerStatusBar: some View {
        HStack {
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
                    ForEach(Array(compileLogLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .linkpointMonospacedFont(.caption)
                            .foregroundStyle(compileLogIsError ? .red : .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 110)
            .background(
                (compileLogIsError ? Color.red : Color.secondary).opacity(0.1),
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
}

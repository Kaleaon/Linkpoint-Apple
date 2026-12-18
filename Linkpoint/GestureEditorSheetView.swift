// Linkpoint for Apple — Native SwiftUI Gesture Editor sheet.
//
// Supports creating new gestures, editing existing gestures (name, chat trigger,
// replacement text, activation on save, and ordered Animation/Sound/Chat/Wait
// steps), inspecting read-only Library or no-modify gestures, picking Animation
// (20) and Sound (1) assets via `InventoryAssetPickerSheetView`, and local
// step-by-step previewing.

import SwiftUI

/// Identifies which step row is currently picking an Animation (20) or Sound (1)
/// asset from `InventoryAssetPickerSheetView`.
private struct GestureStepPickerRequest: Identifiable, Equatable {
    let id = UUID()
    let stepId: UUID
    let assetType: Int
    let title: String
}

/// Native SwiftUI gesture editor sheet for iOS, macOS, and visionOS.
struct GestureEditorSheetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore

    let target: GestureEditorTarget
    let onSaved: (() -> Void)?
    let onDismiss: (() -> Void)?

    @State private var draft = GestureEditorDraft()
    @State private var initialDraft = GestureEditorDraft()
    @State private var loading = false
    @State private var saving = false
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var pickerRequest: GestureStepPickerRequest?
    @State private var previewTask: Task<Void, Never>?
    @State private var isPreviewing = false
    @State private var previewStartedAnimIds: [UUID] = []
    @State private var confirmDiscardChanges = false
    @State private var waitTextByStepId: [UUID: String] = [:]

    init(
        target: GestureEditorTarget,
        onSaved: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.target = target
        self.onSaved = onSaved
        self.onDismiss = onDismiss
    }

    init(
        item: InventoryItemInfo,
        initialDocument _: GestureAsset? = nil,
        onSaved: (() -> Void)? = nil
    ) {
        self.target = .edit(item: item)
        self.onSaved = onSaved
        self.onDismiss = nil
    }

    private var isCreate: Bool {
        if case .create = target { return true }
        return false
    }

    private var editingItem: InventoryItemInfo? {
        if case .edit(let item) = target { return item }
        return nil
    }

    private var readOnlyReason: GestureReadOnlyReason? {
        guard let item = editingItem else { return nil }
        return GestureEditorLogic.readOnlyReason(
            for: item,
            in: commerceInventoryStore.inventorySnapshot
        )
    }

    private var isReadOnly: Bool {
        readOnlyReason != nil
    }

    private var isDirty: Bool {
        GestureEditorLogic.isDirty(draft: draft, initialDraft: initialDraft)
    }

    private var canSave: Bool {
        GestureEditorLogic.canSave(
            draft: draft,
            initialDraft: initialDraft,
            isCreate: isCreate,
            isSaving: saving,
            isLoading: loading,
            isReadOnly: isReadOnly
        )
    }

    private var sheetTitleKey: L10nKey {
        if isCreate { return L10n.Shell.Gestures.editorTitleCreate }
        if isReadOnly { return L10n.Shell.Gestures.editorTitleInspect }
        return L10n.Shell.Gestures.editorTitleEdit
    }

    var body: some View {
        List {
            if let readOnlyReason {
                Section {
                    AccessibleStatusBanner(
                        readOnlyBannerText(for: readOnlyReason),
                        role: .warning,
                        font: .footnote
                    )
                    .accessibilityIdentifier("gesture_editor_readonly_banner")
                }
            }

            if socialChatStore.textModePreferences.noAssetFetch, !isCreate {
                Section {
                    AccessibleStatusBanner(
                        L10n.Shell.Gestures.noAssetFetchEditorNotice.localized(in: locale),
                        role: .warning,
                        font: .footnote
                    )
                    .accessibilityIdentifier("gesture_editor_no_asset_fetch_banner")
                }
            }

            if loading {
                Section {
                    AccessibleLoadingRow(
                        L10n.Shell.Gestures.loadingGesture.localized(in: locale),
                        font: .footnote
                    )
                }
            }

            if saving {
                Section {
                    AccessibleLoadingRow(
                        L10n.Shell.Gestures.savingGesture.localized(in: locale),
                        font: .footnote
                    )
                }
            }

            detailsSection
            stepsSection
            actionsSection

            if let statusMessage {
                Section {
                    AccessibleStatusBanner(
                        statusMessage,
                        role: statusIsError ? .error : .status,
                        font: .footnote
                    )
                    .accessibilityIdentifier("gesture_editor_status_banner")
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) {
                    requestClose()
                }
                .disabled(saving)
                .accessibilityIdentifier("gesture_editor_cancel_button")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Common.save.key) {
                    Task { await saveGesture() }
                }
                .disabled(!canSave)
                .accessibilityIdentifier("gesture_editor_save_button")
            }
        }
        .confirmationDialog(
            L10n.Shell.Gestures.unsavedChangesTitle.key,
            isPresented: $confirmDiscardChanges,
            titleVisibility: .visible
        ) {
            Button(L10n.Shell.Gestures.discardChanges.key, role: .destructive) {
                closeSheet()
            }
            Button(L10n.Shell.Gestures.keepEditing.key, role: .cancel) {}
        }
        .sheet(item: $pickerRequest) { request in
            InventoryAssetPickerSheetView(
                assetType: request.assetType,
                title: request.title,
                onSelect: { assetId, itemName in
                    applyPickedAsset(
                        stepId: request.stepId,
                        assetType: request.assetType,
                        assetId: assetId,
                        itemName: itemName
                    )
                    pickerRequest = nil
                },
                onDismiss: {
                    pickerRequest = nil
                }
            )
        }
        .task(id: target.id) {
            await loadInitialState()
        }
        .onDisappear {
            stopPreview()
        }
        .linkpointSheetChrome(title: sheetTitleKey, showsDismissButton: false)
    }

    // MARK: - Sections

    private var detailsSection: some View {
        Section(L10n.Shell.Gestures.detailsSection.key) {
            AccessibleLabeledTextField(
                L10n.Shell.Gestures.nameLabel.key,
                text: $draft.name,
                prompt: L10n.Shell.Gestures.namePlaceholder.key,
                accessibilityIdentifier: "gesture_editor_name_field"
            )
            .disabled(isReadOnly || saving)

            AccessibleLabeledTextField(
                L10n.Shell.Gestures.triggerLabel.key,
                text: $draft.trigger,
                prompt: L10n.Shell.Gestures.triggerPlaceholder.key,
                accessibilityIdentifier: "gesture_editor_trigger_field"
            )
            .disabled(isReadOnly || saving)

            AccessibleLabeledTextField(
                L10n.Shell.Gestures.replaceWithLabel.key,
                text: $draft.replaceWith,
                prompt: L10n.Shell.Gestures.replaceWithPlaceholder.key,
                accessibilityIdentifier: "gesture_editor_replace_field"
            )
            .disabled(isReadOnly || saving)

            AccessibleSwitchRow(
                title: L10n.Shell.Gestures.activeOnSave.localized(in: locale),
                isOn: $draft.activateOnSave,
                summary: L10n.Shell.Gestures.activeOnSaveSummary.localized(in: locale),
                enabled: !isReadOnly && !saving,
                accessibilityIdentifier: "gesture_editor_active_switch"
            )
        }
    }

    private var stepsSection: some View {
        Section {
            if draft.steps.isEmpty {
                Text(L10n.Shell.Gestures.noStepsYet.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(draft.steps.enumerated()), id: \.element.id) { index, editableStep in
                    stepRow(editableStep: editableStep, index: index)
                }
                .onMove { source, destination in
                    guard !isReadOnly, !saving else { return }
                    draft.moveSteps(fromOffsets: source, toOffset: destination)
                }
            }

            if !isReadOnly {
                addStepControls
            }
        } header: {
            Text(
                L10n.Shell.Gestures.stepsSection.formatted(
                    in: locale,
                    [
                        "count": "\(draft.steps.count)",
                        "max": "\(GestureAssetCodec.maxSteps)",
                    ]
                )
            )
            .linkpointFont(.caption)
        }
    }

    @ViewBuilder
    private var addStepControls: some View {
        if !draft.canAddStep {
            Text(L10n.Shell.Gestures.stepLimitReached.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        } else {
            Menu {
                Button {
                    appendStep(.animation(name: "", assetId: GestureAssetCodec.nullUuid, stop: false))
                } label: {
                    Label(L10n.Shell.Gestures.stepAnimation.key, systemImage: "figure.walk")
                }
                Button {
                    appendStep(.sound(name: "", assetId: GestureAssetCodec.nullUuid, flags: 0))
                } label: {
                    Label(L10n.Shell.Gestures.stepSound.key, systemImage: "speaker.wave.2")
                }
                Button {
                    appendStep(.chat(text: "", flags: 0))
                } label: {
                    Label(L10n.Shell.Gestures.stepChat.key, systemImage: "text.bubble")
                }
                Button {
                    appendStep(.wait(seconds: 1.0, waitForTime: true, waitForAnimations: false))
                } label: {
                    Label(L10n.Shell.Gestures.stepWait.key, systemImage: "clock")
                }
            } label: {
                Label(L10n.Shell.Gestures.addStep.key, systemImage: "plus.circle")
                    .linkpointTouchTarget()
            }
            .disabled(saving)
            .accessibilityIdentifier("gesture_editor_add_step_menu")
        }
    }

    private var actionsSection: some View {
        Section {
            HStack(spacing: 12) {
                Button {
                    if isPreviewing {
                        stopPreview()
                    } else {
                        startPreview()
                    }
                } label: {
                    Label(
                        isPreviewing
                            ? L10n.Shell.Gestures.stopPreview.key
                            : L10n.Shell.Gestures.preview.key,
                        systemImage: isPreviewing ? "stop.fill" : "play.circle"
                    )
                }
                .buttonStyle(.bordered)
                .linkpointTouchTarget()
                .disabled(loading || saving || draft.steps.isEmpty)
                .accessibilityIdentifier("gesture_editor_preview_button")

                if let item = editingItem {
                    Button {
                        let played = commerceInventoryStore.playGesture(itemId: item.id.uuidString)
                        statusIsError = !played
                        statusMessage = played
                            ? "Playing gesture “\(item.name)”."
                            : "Could not play “\(item.name)” — the asset fetch did not start (text mode may be on, or the region has not answered the ViewerAsset capability yet)."
                    } label: {
                        Label(L10n.Shell.Common.play.key, systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .linkpointTouchTarget()
                    .disabled(loading || saving)
                    .accessibilityIdentifier("gesture_editor_play_button")
                }
            }
        }
    }

    // MARK: - Step Row

    @ViewBuilder
    private func stepRow(editableStep: EditableGestureStep, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(stepTitleKey(for: editableStep.step).key, systemImage: stepSystemImage(for: editableStep.step))
                    .linkpointFont(.subheadline)
                Spacer()
                if !isReadOnly {
                    Button {
                        draft.moveStepUp(id: editableStep.id)
                    } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(.borderless)
                    .linkpointTouchTarget()
                    .disabled(index == 0 || saving)
                    .accessibilityLabel(
                        L10n.Shell.Gestures.moveStepUpA11y.formatted(in: locale, ["index": "\(index + 1)"])
                    )
                    .accessibilityIdentifier("gesture_step_up_\(index)")

                    Button {
                        draft.moveStepDown(id: editableStep.id)
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(.borderless)
                    .linkpointTouchTarget()
                    .disabled(index + 1 >= draft.steps.count || saving)
                    .accessibilityLabel(
                        L10n.Shell.Gestures.moveStepDownA11y.formatted(in: locale, ["index": "\(index + 1)"])
                    )
                    .accessibilityIdentifier("gesture_step_down_\(index)")

                    Button(role: .destructive) {
                        draft.removeStep(id: editableStep.id)
                        waitTextByStepId.removeValue(forKey: editableStep.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .linkpointTouchTarget()
                    .disabled(saving)
                    .accessibilityLabel(
                        L10n.Shell.Gestures.deleteStepA11y.formatted(in: locale, ["index": "\(index + 1)"])
                    )
                    .accessibilityIdentifier("gesture_step_delete_\(index)")
                }
            }

            stepDetailControls(editableStep: editableStep, index: index)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func stepDetailControls(editableStep: EditableGestureStep, index: Int) -> some View {
        switch editableStep.step {
        case .animation(let name, let assetId, let stop):
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        name.isEmpty
                            ? L10n.Shell.Gestures.noAssetSelected.localized(in: locale)
                            : name
                    )
                    .linkpointFont(.body)
                    if assetId != GestureAssetCodec.nullUuid {
                        Text(assetId.uuidString.lowercased())
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if !isReadOnly {
                    Button(L10n.Shell.Gestures.pickAnimation.key) {
                        pickerRequest = GestureStepPickerRequest(
                            stepId: editableStep.id,
                            assetType: InventoryAssetPickerLogic.assetAnimation,
                            title: L10n.Shell.Gestures.pickAnimation.localized(in: locale)
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                    .disabled(saving)
                    .accessibilityIdentifier("gesture_step_pick_anim_\(index)")
                }
            }
            AccessibleSwitchRow(
                title: L10n.Shell.Gestures.animationStopLabel.localized(in: locale),
                isOn: Binding(
                    get: { stop },
                    set: { newStop in
                        draft.updateStep(
                            id: editableStep.id,
                            with: .animation(name: name, assetId: assetId, stop: newStop)
                        )
                    }
                ),
                enabled: !isReadOnly && !saving,
                accessibilityIdentifier: "gesture_step_anim_stop_\(index)"
            )

        case .sound(let name, let assetId, _):
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        name.isEmpty
                            ? L10n.Shell.Gestures.noAssetSelected.localized(in: locale)
                            : name
                    )
                    .linkpointFont(.body)
                    if assetId != GestureAssetCodec.nullUuid {
                        Text(assetId.uuidString.lowercased())
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if !isReadOnly {
                    Button(L10n.Shell.Gestures.pickSound.key) {
                        pickerRequest = GestureStepPickerRequest(
                            stepId: editableStep.id,
                            assetType: InventoryAssetPickerLogic.assetSound,
                            title: L10n.Shell.Gestures.pickSound.localized(in: locale)
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                    .disabled(saving)
                    .accessibilityIdentifier("gesture_step_pick_sound_\(index)")
                }
            }

        case .chat(let text, let flags):
            AccessibleLabeledTextField(
                L10n.Shell.Gestures.chatTextLabel.key,
                text: Binding(
                    get: { text },
                    set: { newText in
                        draft.updateStep(id: editableStep.id, with: .chat(text: newText, flags: flags))
                    }
                ),
                prompt: L10n.Shell.Gestures.chatTextPlaceholder.key,
                accessibilityIdentifier: "gesture_step_chat_\(index)"
            )
            .disabled(isReadOnly || saving)

        case .wait(let waitSeconds, let waitForTime, let waitForAnimations):
            AccessibleLabeledTextField(
                L10n.Shell.Gestures.waitSecondsLabel.key,
                text: Binding(
                    get: { waitTextByStepId[editableStep.id] ?? formatWaitSeconds(waitSeconds) },
                    set: { raw in
                        waitTextByStepId[editableStep.id] = raw
                        let parsed = Double(raw.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
                        let clamped = GestureAssetCodec.clampWaitSeconds(parsed)
                        draft.updateStep(
                            id: editableStep.id,
                            with: .wait(
                                seconds: clamped,
                                waitForTime: waitForTime,
                                waitForAnimations: waitForAnimations
                            )
                        )
                    }
                ),
                prompt: "1.0",
                accessibilityIdentifier: "gesture_step_wait_seconds_\(index)"
            )
            .disabled(isReadOnly || saving)

            AccessibleSwitchRow(
                title: L10n.Shell.Gestures.waitForTimeLabel.localized(in: locale),
                isOn: Binding(
                    get: { waitForTime },
                    set: { newVal in
                        draft.updateStep(
                            id: editableStep.id,
                            with: .wait(
                                seconds: waitSeconds,
                                waitForTime: newVal,
                                waitForAnimations: waitForAnimations
                            )
                        )
                    }
                ),
                enabled: !isReadOnly && !saving,
                accessibilityIdentifier: "gesture_step_wait_time_\(index)"
            )

            AccessibleSwitchRow(
                title: L10n.Shell.Gestures.waitForAnimationsLabel.localized(in: locale),
                isOn: Binding(
                    get: { waitForAnimations },
                    set: { newVal in
                        draft.updateStep(
                            id: editableStep.id,
                            with: .wait(
                                seconds: waitSeconds,
                                waitForTime: waitForTime,
                                waitForAnimations: newVal
                            )
                        )
                    }
                ),
                enabled: !isReadOnly && !saving,
                accessibilityIdentifier: "gesture_step_wait_anims_\(index)"
            )
        }
    }

    // MARK: - Helpers

    private func readOnlyBannerText(for reason: GestureReadOnlyReason) -> String {
        switch reason {
        case .libraryItem:
            return L10n.Shell.Gestures.readOnlyLibraryBanner.localized(in: locale)
        case .noModifyPermission:
            return L10n.Shell.Gestures.readOnlyNoModifyBanner.localized(in: locale)
        }
    }

    private func stepTitleKey(for step: GestureStepKind) -> L10nKey {
        switch step {
        case .animation: return L10n.Shell.Gestures.stepAnimation
        case .sound: return L10n.Shell.Gestures.stepSound
        case .chat: return L10n.Shell.Gestures.stepChat
        case .wait: return L10n.Shell.Gestures.stepWait
        }
    }

    private func stepSystemImage(for step: GestureStepKind) -> String {
        switch step {
        case .animation: return "figure.walk"
        case .sound: return "speaker.wave.2"
        case .chat: return "text.bubble"
        case .wait: return "clock"
        }
    }

    private func formatWaitSeconds(_ seconds: Double) -> String {
        String(format: "%.1f", GestureAssetCodec.clampWaitSeconds(seconds))
    }

    private func appendStep(_ step: GestureStepKind) {
        if draft.appendStep(step),
           let added = draft.steps.last,
           case .wait(let waitSeconds, _, _) = step {
            waitTextByStepId[added.id] = formatWaitSeconds(waitSeconds)
        }
    }

    private func applyPickedAsset(
        stepId: UUID,
        assetType: Int,
        assetId: UUID,
        itemName: String
    ) {
        guard let existing = draft.steps.first(where: { $0.id == stepId }) else { return }
        switch existing.step {
        case .animation(_, _, let stop) where assetType == InventoryAssetPickerLogic.assetAnimation:
            draft.updateStep(id: stepId, with: .animation(name: itemName, assetId: assetId, stop: stop))
        case .sound(_, _, let flags) where assetType == InventoryAssetPickerLogic.assetSound:
            draft.updateStep(id: stepId, with: .sound(name: itemName, assetId: assetId, flags: flags))
        default:
            break
        }
    }

    private func loadInitialState() async {
        statusMessage = nil
        statusIsError = false
        switch target {
        case .create:
            let fresh = GestureEditorDraft(
                name: L10n.Shell.Gestures.newGesture.localized(in: locale),
                activateOnSave: false
            )
            draft = fresh
            initialDraft = fresh
            waitTextByStepId = [:]
            loading = false

        case .edit(let item):
            let active = commerceInventoryStore.isGestureActive(itemId: item.id)
            let baseline = GestureEditorDraft(
                name: item.name,
                description: item.description,
                asset: GestureAsset(),
                activateOnSave: active
            )
            draft = baseline
            initialDraft = baseline
            waitTextByStepId = [:]

            guard let assetId = item.assetId, assetId != InventoryStreaming.nullUuid else {
                loading = false
                return
            }
            if socialChatStore.textModePreferences.noAssetFetch {
                loading = false
                return
            }
            loading = true
            do {
                let decoded = try await commerceInventoryStore.fetchGestureAsset(
                    assetId: assetId,
                    noAssetFetch: socialChatStore.textModePreferences.noAssetFetch
                )
                let loadedDraft = GestureEditorDraft(
                    name: item.name,
                    description: item.description,
                    asset: decoded,
                    activateOnSave: active
                )
                draft = loadedDraft
                initialDraft = loadedDraft
                waitTextByStepId = Dictionary(
                    uniqueKeysWithValues: loadedDraft.steps.compactMap { entry in
                        guard case .wait(let secs, _, _) = entry.step else { return nil }
                        return (entry.id, formatWaitSeconds(secs))
                    }
                )
            } catch {
                statusIsError = true
                statusMessage = error.localizedDescription
            }
            loading = false
        }
    }

    private func saveGesture() async {
        guard canSave else { return }
        saving = true
        statusMessage = nil
        statusIsError = false
        let asset = draft.toGestureAsset()
        do {
            switch target {
            case .create(let folderId):
                _ = try await commerceInventoryStore.createGesture(
                    folderId: folderId,
                    name: draft.name,
                    asset: asset,
                    description: draft.description,
                    activate: draft.activateOnSave
                )
            case .edit(let item):
                _ = try await commerceInventoryStore.saveGestureAsset(
                    item: item,
                    asset: asset,
                    newName: draft.name,
                    active: draft.activateOnSave
                )
            }
            saving = false
            onSaved?()
            closeSheet()
        } catch {
            saving = false
            statusIsError = true
            statusMessage = error.localizedDescription
        }
    }

    private func startPreview() {
        stopPreview()
        let steps = draft.steps.map(\.step)
        guard !steps.isEmpty else { return }
        isPreviewing = true
        statusIsError = false
        statusMessage = L10n.Shell.Gestures.previewingStatus.localized(in: locale)

        previewTask = Task { @MainActor in
            for step in steps {
                if Task.isCancelled { break }
                switch step {
                case .animation(_, let assetId, let stop):
                    guard assetId != GestureAssetCodec.nullUuid else { continue }
                    if stop {
                        commerceInventoryStore.stopAnimation(id: assetId.uuidString.lowercased())
                        previewStartedAnimIds.removeAll { $0 == assetId }
                    } else {
                        commerceInventoryStore.startAnimation(id: assetId.uuidString.lowercased())
                        if !previewStartedAnimIds.contains(assetId) {
                            previewStartedAnimIds.append(assetId)
                        }
                    }
                case .sound(_, let assetId, _):
                    guard assetId != GestureAssetCodec.nullUuid else { continue }
                    commerceInventoryStore.triggerSoundPreview(assetId: assetId)
                case .chat(let text, _):
                    let clean = GestureAssetCodec.sanitizeSingleLine(text)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        statusMessage = L10n.Shell.Gestures.previewChatLine.formatted(in: locale, ["text": clean])
                    }
                case .wait(let waitSeconds, let waitForTime, _):
                    let clamped = GestureAssetCodec.clampWaitSeconds(waitSeconds)
                    if waitForTime, clamped > 0 {
                        let nanos = UInt64(clamped * 1_000_000_000)
                        try? await Task.sleep(nanoseconds: nanos)
                    }
                }
            }
            if !Task.isCancelled {
                isPreviewing = false
                statusMessage = L10n.Shell.Gestures.previewCompleted.localized(in: locale)
            }
        }
    }

    private func stopPreview() {
        previewTask?.cancel()
        previewTask = nil
        for animId in previewStartedAnimIds {
            commerceInventoryStore.stopAnimation(id: animId.uuidString.lowercased())
        }
        previewStartedAnimIds.removeAll()
        isPreviewing = false
    }

    private func requestClose() {
        if isDirty, !isReadOnly {
            confirmDiscardChanges = true
        } else {
            closeSheet()
        }
    }

    private func closeSheet() {
        stopPreview()
        if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }
}

// Linkpoint for iOS — Full Gestures Manager and Basic Gesture Editor.
//
// Surfaces search, Active-only filtering, active status badges, chat trigger
// and replacement previews, one-tap Activate/Deactivate controls, Play, New
// Gesture creation (`NewFileAgentInventory`), and modifiable Gesture editing
// (`UpdateGestureAgentInventory`) with read-only inspection for non-modifiable
// gestures.

import SwiftUI

private enum GestureEditorPresentation: Identifiable {
    case create
    case edit(TextModeGesture)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let gesture): return gesture.id
        }
    }
}

/// The Gestures manager sheet: searchable, filterable list of loaded inventory
/// gestures with active status badges, chat triggers, activation toggles, Play,
/// New Gesture creation, and Edit/Inspect actions.
struct GesturesView: View {
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore

    @State private var gestures: [TextModeGesture] = []
    @State private var searchQuery = ""
    @State private var filter: GestureListFilter = .all
    @State private var status: String?
    @State private var statusIsError = false
    @State private var togglingGestureId: UUID?
    @State private var editorPresentation: GestureEditorPresentation?

    private var filteredGestures: [TextModeGesture] {
        GestureManagerLogic.filter(gestures, searchQuery: searchQuery, filter: filter)
    }

    var body: some View {
        List {
            if socialChatStore.textModePreferences.noAssetFetch {
                AccessibleStatusBanner(
                    L10n.Shell.Gestures.gesturePlayNeedsTheAsset.localized(in: locale),
                    role: .warning,
                    font: .footnote
                )
            }

            if let status {
                AccessibleStatusBanner(
                    status,
                    role: statusIsError ? .error : .status,
                    font: .footnote
                )
            }

            Section {
                Picker(L10n.Shell.Gestures.filterLabel.key, selection: $filter) {
                    Text(L10n.Shell.Gestures.filterAll.key)
                        .tag(GestureListFilter.all)
                    Text(L10n.Shell.Gestures.filterActive.key)
                        .tag(GestureListFilter.activeOnly)
                }
                .pickerStyle(.segmented)
                .accessibilityLabel(L10n.Shell.Gestures.filterLabel.localized(in: locale))
            }

            Section {
                if gestures.isEmpty {
                    Text(L10n.Shell.Gestures.noGesturesInTheLoaded.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else if filteredGestures.isEmpty {
                    Text(L10n.Shell.Gestures.noMatchingGestures.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredGestures) { gesture in
                        gestureRow(gesture)
                    }
                }
            }
        }
        .searchable(
            text: $searchQuery,
            prompt: Text(L10n.Shell.Gestures.searchPrompt.key)
        )
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(L10n.Shell.Common.refresh.key) {
                    refreshGestures(refreshTriggers: true)
                }
                .accessibilityLabel(L10n.Shell.Ui.refreshGestures.key)
            }
            ToolbarItem(placement: .primaryAction) {
                Button(L10n.Shell.Gestures.newGesture.key) {
                    editorPresentation = .create
                }
                .accessibilityLabel(L10n.Shell.Gestures.newGesture.localized(in: locale))
            }
        }
        .onAppear {
            refreshGestures(refreshTriggers: true)
        }
        .onChange(of: commerceInventoryStore.activeGestureIds) { _, _ in
            reloadGestureSnapshot()
        }
        .onChange(of: commerceInventoryStore.inventorySnapshot) { _, _ in
            reloadGestureSnapshot()
        }
        .onChange(of: socialChatStore.gestureTriggers) { _, _ in
            reloadGestureSnapshot()
        }
        .sheet(item: $editorPresentation) { presentation in
            GestureEditorSheet(
                presentation: presentation,
                onSaved: { message in
                    statusIsError = false
                    status = message
                    refreshGestures(refreshTriggers: true)
                }
            )
        }
        .linkpointSheetChrome(title: L10n.Shell.Connected.gestures)
    }

    @ViewBuilder
    private func gestureRow(_ gesture: TextModeGesture) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text(gesture.name)
                    .linkpointFont(.body)
                if gesture.isActive {
                    AccessibleStatusBadge(
                        label: L10n.Shell.Common.active.localized(in: locale),
                        tone: .positive
                    )
                }
                Spacer(minLength: 8)
            }

            if !gesture.trigger.isEmpty || !gesture.replaceText.isEmpty {
                HStack(spacing: 6) {
                    if !gesture.trigger.isEmpty {
                        Text(gesture.trigger)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !gesture.replaceText.isEmpty {
                        Text("→ \(gesture.replaceText)")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            HStack(spacing: 8) {
                Button(
                    gesture.isActive
                        ? L10n.Shell.Gestures.deactivate.key
                        : L10n.Shell.Gestures.activate.key
                ) {
                    toggleActive(gesture)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .linkpointTouchTarget()
                .disabled(gesture.itemId == nil || togglingGestureId == gesture.itemId)
                .accessibilityLabel(
                    gesture.isActive
                        ? L10n.Shell.Gestures.deactivateGestureA11y.formatted(in: locale, ["v1": gesture.name])
                        : L10n.Shell.Gestures.activateGestureA11y.formatted(in: locale, ["v1": gesture.name])
                )

                Button(L10n.Shell.Common.play.key) {
                    let played = commerceInventoryStore.playGesture(itemId: gesture.id)
                    statusIsError = !played
                    status = played
                        ? "Playing gesture “\(gesture.name)”."
                        : "Could not play “\(gesture.name)” — the asset fetch did not start (text mode may be on, or the region has not answered the ViewerAsset capability yet)."
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .linkpointTouchTarget()
                .accessibilityLabel(L10n.Shell.Ui.playGesture.formatted(in: locale, ["v1": "\(gesture.name)"]))

                Button(
                    gesture.canOwnerModify
                        ? L10n.Shell.Common.edit.key
                        : L10n.Common.view.key
                ) {
                    editorPresentation = .edit(gesture)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .linkpointTouchTarget()
                .accessibilityLabel(
                    gesture.canOwnerModify
                        ? L10n.Shell.Gestures.editGestureA11y.formatted(in: locale, ["v1": gesture.name])
                        : L10n.Shell.Gestures.inspectGestureA11y.formatted(in: locale, ["v1": gesture.name])
                )
            }
        }
        .padding(.vertical, 2)
    }

    private func reloadGestureSnapshot() {
        gestures = commerceInventoryStore.gestures(triggers: socialChatStore.gestureTriggers)
    }

    private func refreshGestures(refreshTriggers: Bool) {
        if refreshTriggers && !socialChatStore.textModePreferences.noAssetFetch {
            commerceInventoryStore.refreshGestureTriggers()
        }
        reloadGestureSnapshot()
    }

    private func toggleActive(_ gesture: TextModeGesture) {
        guard let itemId = gesture.itemId else { return }
        let targetActive = !gesture.isActive
        togglingGestureId = itemId
        commerceInventoryStore.setGestureActive(itemId: itemId, active: targetActive) { error in
            togglingGestureId = nil
            if let error {
                statusIsError = true
                status = error.localizedDescription
                return
            }
            if !targetActive {
                socialChatStore.upsertGestureTrigger(
                    itemId: itemId,
                    trigger: "",
                    replaceWith: "",
                    active: false
                )
            }
            statusIsError = false
            status = targetActive
                ? "Activated gesture “\(gesture.name)”."
                : "Deactivated gesture “\(gesture.name)”."
            reloadGestureSnapshot()
        }
    }
}

// MARK: - Gesture Editor Sheet

private struct GestureEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore

    let presentation: GestureEditorPresentation
    let onSaved: (String) -> Void

    @State private var name = ""
    @State private var trigger = ""
    @State private var replaceText = ""
    @State private var isActive = true
    @State private var steps: [GestureStep] = []
    @State private var keyCode = 0
    @State private var keyMask: UInt32 = 0
    @State private var isLoading = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var previewStatus: String?
    @State private var previewIsError = false
    @State private var didLoadInitial = false

    private var isCreate: Bool {
        if case .create = presentation { return true }
        return false
    }

    private var editingGesture: TextModeGesture? {
        if case .edit(let gesture) = presentation { return gesture }
        return nil
    }

    private var canOwnerModify: Bool {
        editingGesture?.canOwnerModify ?? true
    }

    private var isEditable: Bool {
        isCreate || canOwnerModify
    }

    private var hasRequiredSaveCapability: Bool {
        if isCreate {
            return commerceInventoryStore.hasUploadCapability
        }
        return commerceInventoryStore.hasUpdateGestureCapability
    }

    private var canSave: Bool {
        GestureManagerLogic.canSave(
            isCreate: isCreate,
            name: name,
            canOwnerModify: canOwnerModify,
            isSaving: isSaving,
            isLoading: isLoading,
            hasRequiredCapability: hasRequiredSaveCapability
        )
    }

    private var sheetTitle: L10nKey {
        if isCreate {
            return L10n.Shell.Gestures.newGesture
        }
        return canOwnerModify
            ? L10n.Shell.Gestures.editGestureTitle
            : L10n.Shell.Gestures.inspectGestureTitle
    }

    var body: some View {
        List {
            bannersSection
            detailsSection
            stepsSection
            if let editingGesture {
                Section {
                    Button(L10n.Shell.Gestures.preview.key) {
                        let played = commerceInventoryStore.playGesture(itemId: editingGesture.id)
                        previewIsError = !played
                        previewStatus = played
                            ? "Playing gesture “\(editingGesture.name)”."
                            : "Could not play “\(editingGesture.name)” — the asset fetch did not start (text mode may be on, or the region has not answered the ViewerAsset capability yet)."
                    }
                    .buttonStyle(.bordered)
                    .linkpointTouchTarget()
                    .accessibilityLabel(L10n.Shell.Ui.playGesture.formatted(in: locale, ["v1": editingGesture.name]))

                    if let previewStatus {
                        AccessibleStatusBanner(
                            previewStatus,
                            role: previewIsError ? .error : .status,
                            font: .footnote
                        )
                    }
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(
                    isSaving
                        ? L10n.Shell.Gestures.savingGesture.key
                        : L10n.Common.save.key
                ) {
                    Task { await saveGesture() }
                }
                .disabled(!canSave)
            }
        }
        .task {
            await loadInitialContentIfNeeded()
        }
        .linkpointSheetChrome(
            title: sheetTitle,
            dismissLabel: L10n.Common.cancel,
            dismissPlacement: .cancellationAction
        )
    }

    @ViewBuilder
    private var bannersSection: some View {
        if !isCreate && !canOwnerModify {
            AccessibleStatusBanner(
                L10n.Shell.Gestures.readOnlyNotice.localized(in: locale),
                role: .status,
                font: .footnote
            )
        }
        if isCreate && !commerceInventoryStore.hasUploadCapability {
            AccessibleStatusBanner(
                L10n.Shell.Gestures.missingCreateCapNotice.localized(in: locale),
                role: .warning,
                font: .footnote
            )
        }
        if !isCreate && canOwnerModify && !commerceInventoryStore.hasUpdateGestureCapability {
            AccessibleStatusBanner(
                L10n.Shell.Gestures.missingUpdateCapNotice.localized(in: locale),
                role: .warning,
                font: .footnote
            )
        }
        if !isCreate && socialChatStore.textModePreferences.noAssetFetch {
            AccessibleStatusBanner(
                L10n.Shell.Gestures.noAssetFetchLoadNotice.localized(in: locale),
                role: .warning,
                font: .footnote
            )
        } else if !isCreate && commerceInventoryStore.viewerAssetCapUrl == nil {
            AccessibleStatusBanner(
                L10n.Shell.Gestures.missingViewerAssetNotice.localized(in: locale),
                role: .warning,
                font: .footnote
            )
        }
        if let errorMessage {
            AccessibleStatusBanner(errorMessage, role: .error, font: .footnote)
        }
    }

    private var detailsSection: some View {
        Section {
            TextField(
                L10n.Shell.Gestures.gestureNamePlaceholder.key,
                text: $name
            )
            .disabled(!isCreate)
            .accessibilityLabel(L10n.Shell.Common.name.localized(in: locale))

            TextField(
                L10n.Shell.Gestures.triggerPlaceholder.key,
                text: $trigger
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .disabled(!isEditable)
            .accessibilityLabel(L10n.Shell.Gestures.triggerLabel.localized(in: locale))

            TextField(
                L10n.Shell.Gestures.replacePlaceholder.key,
                text: $replaceText
            )
            .disabled(!isEditable)
            .accessibilityLabel(L10n.Shell.Gestures.replaceLabel.localized(in: locale))

            AccessibleSwitchRow(
                title: L10n.Shell.Gestures.activeToggleLabel.localized(in: locale),
                isOn: $isActive,
                summary: L10n.Shell.Gestures.activeToggleSummary.localized(in: locale),
                enabled: isEditable
            )
        } header: {
            Text(L10n.Shell.Gestures.detailsSection.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var stepsSection: some View {
        Section {
            if isLoading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(L10n.Shell.Gestures.loadingGesture.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if steps.isEmpty {
                Text(L10n.Shell.Gestures.noStepsMessage.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, _ in
                    stepRow(at: index)
                }
                .onDelete { offsets in
                    guard isEditable else { return }
                    steps.remove(atOffsets: offsets)
                }
                .onMove { source, destination in
                    guard isEditable else { return }
                    steps.move(fromOffsets: source, toOffset: destination)
                }
            }

            if isEditable {
                Menu(L10n.Shell.Gestures.addStep.key) {
                    Button(L10n.Shell.Gestures.stepChat.key) {
                        steps.append(.defaultChat())
                    }
                    Button(L10n.Shell.Gestures.stepAnimation.key) {
                        steps.append(.defaultAnimation())
                    }
                    Button(L10n.Shell.Gestures.stepSound.key) {
                        steps.append(.defaultSound())
                    }
                    Button(L10n.Shell.Gestures.stepWait.key) {
                        steps.append(.defaultWait())
                    }
                }
                .linkpointTouchTarget()
            }
        } header: {
            Text(L10n.Shell.Gestures.stepsSection.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder
    private func stepRow(at index: Int) -> some View {
        if steps.indices.contains(index) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(stepTitle(for: steps[index].kind))
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if isEditable {
                        Button {
                            GestureManagerLogic.moveStep(in: &steps, fromIndex: index, toIndex: index - 1)
                        } label: {
                            Image(systemName: "arrow.up")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .linkpointTouchTarget()
                        .disabled(index == 0)
                        .accessibilityLabel(L10n.Shell.Gestures.moveStepUpA11y.localized(in: locale))

                        Button {
                            GestureManagerLogic.moveStep(in: &steps, fromIndex: index, toIndex: index + 1)
                        } label: {
                            Image(systemName: "arrow.down")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .linkpointTouchTarget()
                        .disabled(index >= steps.count - 1)
                        .accessibilityLabel(L10n.Shell.Gestures.moveStepDownA11y.localized(in: locale))

                        Button(role: .destructive) {
                            steps.remove(at: index)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .linkpointTouchTarget()
                        .accessibilityLabel(L10n.Shell.Gestures.deleteStepA11y.localized(in: locale))
                    }
                }

                stepControls(at: index)
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func stepControls(at index: Int) -> some View {
        switch steps[index].kind {
        case .chat(let text, let flags):
            TextField(
                L10n.Shell.Gestures.stepChatPlaceholder.key,
                text: Binding(
                    get: { text },
                    set: { newValue in
                        guard steps.indices.contains(index) else { return }
                        steps[index].kind = .chat(text: newValue, flags: flags)
                    }
                )
            )
            .disabled(!isEditable)

        case .animation(let animName, let assetId, let isStop):
            TextField(
                L10n.Shell.Gestures.stepAnimationName.key,
                text: Binding(
                    get: { animName },
                    set: { newValue in
                        guard steps.indices.contains(index) else { return }
                        steps[index].kind = .animation(name: newValue, assetId: assetId, isStop: isStop)
                    }
                )
            )
            .disabled(!isEditable)

            TextField(
                L10n.Shell.Gestures.stepAssetId.key,
                text: Binding(
                    get: { assetId == GestureStep.nullUuid ? "" : assetId.uuidString.lowercased() },
                    set: { newValue in
                        guard steps.indices.contains(index) else { return }
                        let parsed = UUID(uuidString: newValue.trimmingCharacters(in: .whitespacesAndNewlines)) ?? GestureStep.nullUuid
                        steps[index].kind = .animation(name: animName, assetId: parsed, isStop: isStop)
                    }
                )
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .disabled(!isEditable)

            AccessibleSwitchRow(
                title: L10n.Shell.Gestures.stepAnimationStop.localized(in: locale),
                isOn: Binding(
                    get: { isStop },
                    set: { newValue in
                        guard steps.indices.contains(index) else { return }
                        steps[index].kind = .animation(name: animName, assetId: assetId, isStop: newValue)
                    }
                ),
                enabled: isEditable
            )

        case .sound(let soundName, let assetId, let flags):
            TextField(
                L10n.Shell.Gestures.stepSoundName.key,
                text: Binding(
                    get: { soundName },
                    set: { newValue in
                        guard steps.indices.contains(index) else { return }
                        steps[index].kind = .sound(name: newValue, assetId: assetId, flags: flags)
                    }
                )
            )
            .disabled(!isEditable)

            TextField(
                L10n.Shell.Gestures.stepAssetId.key,
                text: Binding(
                    get: { assetId == GestureStep.nullUuid ? "" : assetId.uuidString.lowercased() },
                    set: { newValue in
                        guard steps.indices.contains(index) else { return }
                        let parsed = UUID(uuidString: newValue.trimmingCharacters(in: .whitespacesAndNewlines)) ?? GestureStep.nullUuid
                        steps[index].kind = .sound(name: soundName, assetId: parsed, flags: flags)
                    }
                )
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .disabled(!isEditable)

        case .wait(let seconds, let waitForAnimations):
            let formattedSeconds = String(format: "%.1f", seconds)
            Stepper(
                value: Binding(
                    get: { seconds },
                    set: { newValue in
                        guard steps.indices.contains(index) else { return }
                        steps[index].kind = .wait(seconds: newValue, waitForAnimations: waitForAnimations)
                    }
                ),
                in: 0.0 ... 60.0,
                step: 0.5
            ) {
                Text(L10n.Shell.Gestures.stepWaitSeconds.formatted(in: locale, ["v1": formattedSeconds]))
                    .linkpointFont(.body)
            }
            .disabled(!isEditable)

            AccessibleSwitchRow(
                title: L10n.Shell.Gestures.stepWaitForAnims.localized(in: locale),
                isOn: Binding(
                    get: { waitForAnimations },
                    set: { newValue in
                        guard steps.indices.contains(index) else { return }
                        steps[index].kind = .wait(seconds: seconds, waitForAnimations: newValue)
                    }
                ),
                enabled: isEditable
            )
        }
    }

    private func stepTitle(for kind: GestureStepKind) -> String {
        switch kind {
        case .chat: return L10n.Shell.Gestures.stepChat.localized(in: locale)
        case .animation: return L10n.Shell.Gestures.stepAnimation.localized(in: locale)
        case .sound: return L10n.Shell.Gestures.stepSound.localized(in: locale)
        case .wait: return L10n.Shell.Gestures.stepWait.localized(in: locale)
        }
    }

    private func loadInitialContentIfNeeded() async {
        guard !didLoadInitial else { return }
        didLoadInitial = true

        guard let editingGesture else {
            steps = [.defaultChat()]
            return
        }

        name = editingGesture.name
        trigger = editingGesture.trigger
        replaceText = editingGesture.replaceText
        isActive = editingGesture.isActive

        guard !socialChatStore.textModePreferences.noAssetFetch else { return }
        guard let assetId = editingGesture.assetId else { return }
        guard commerceInventoryStore.viewerAssetCapUrl != nil else { return }

        isLoading = true
        defer { isLoading = false }
        do {
            let document = try await commerceInventoryStore.fetchGestureDocument(assetId: assetId)
            keyCode = document.key
            keyMask = document.mask
            trigger = document.trigger
            replaceText = document.replaceText
            steps = document.steps
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveGesture() async {
        guard canSave else { return }
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }

        let document = GestureAssetDocument(
            key: keyCode,
            mask: keyMask,
            trigger: trigger.trimmingCharacters(in: .whitespacesAndNewlines),
            replaceText: replaceText.trimmingCharacters(in: .whitespacesAndNewlines),
            steps: steps
        )

        do {
            switch presentation {
            case .create:
                let cleanedName = GestureManagerLogic.sanitizedGestureName(name)
                let createdItemId = try await commerceInventoryStore.createGesture(
                    name: cleanedName,
                    document: document,
                    activate: isActive
                )
                if let createdItemId {
                    socialChatStore.upsertGestureTrigger(
                        itemId: createdItemId,
                        trigger: document.trigger,
                        replaceWith: document.replaceText,
                        active: isActive
                    )
                }
                onSaved("Created gesture “\(cleanedName)”.")
                dismiss()

            case .edit(let gesture):
                guard let itemId = gesture.itemId,
                      let item = commerceInventoryStore.inventoryItem(id: itemId) else {
                    errorMessage = InventoryBridgeError.noSession.localizedDescription
                    return
                }
                try await commerceInventoryStore.saveGesture(
                    item: item,
                    document: document,
                    active: isActive
                )
                socialChatStore.upsertGestureTrigger(
                    itemId: item.id,
                    trigger: document.trigger,
                    replaceWith: document.replaceText,
                    active: isActive
                )
                onSaved("Saved gesture “\(item.name)”.")
                dismiss()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

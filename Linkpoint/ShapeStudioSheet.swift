// Linkpoint for iOS — Unified 17-Wearable Appearance Studio sheet and shared SSA sync banner.
//
// Touch-first SwiftUI sheet driven by `UnifiedShapeEditorPolicy`,
// `WearableCodecPolicy`, `AvatarTextureSlotRegistryPolicy`,
// `BodyShapeEditorPolicy`, `SsaShapeSaveBakePolicy`, and
// `ShapeSliderCatalog` (all 17 wearable slots, sex-filtered sliders,
// 11 standard color tints, 5 alpha mask visibility toggles, 34 texture
// slots, 44 pt minimum touch targets, VoiceOver labels, unsaved-change
// prompts, safe load-failure recovery, and Save / Save-As flows).
// Excluded from SwiftPM `LinkpointCore` (references
// `CommerceInventoryStore` environment and iOS-only
// `navigationBarTitleDisplayMode`); compiled in the Xcode iOS target.

import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
    import UIKit
#endif

// MARK: - Shared SSA Appearance Sync Status Banner

struct SsaAppearanceSyncBannerView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var indicatorSettled: Bool = false

    let state: SsaAppearanceSyncState
    let onRetry: () -> Void
    let onSaveAsNew: () -> Void
    let onDismiss: () -> Void

    private var action: SsaShapeSaveBakePolicy.BannerAction {
        SsaShapeSaveBakePolicy.bannerAction(for: state)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                statusIcon
                Text(statusMessage)
                    .linkpointFont(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("ssa_sync_banner_message")
            }
            .frame(minHeight: CGFloat(SsaShapeSaveBakePolicy.minTouchTargetPt))

            if action != .none || !state.isActive {
                actionRow
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ssa_sync_status_banner")
        .linkpointPoliteStatus(statusMessage)
        .task(id: state.isActive) {
            indicatorSettled = false
            guard state.isActive, !reduceMotion else { return }
            try? await Task.sleep(
                for: .seconds(
                    BodyShapeEditorPolicy.boundedSyncIndicatorSeconds
                )
            )
            if !Task.isCancelled {
                indicatorSettled = true
            }
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch state {
        case .uploading, .baking:
            // Bounded beside the interactive slider list: spin
            // for one short cycle, then settle static (at once
            // under Reduce Motion); text carries the status.
            if BodyShapeEditorPolicy.syncIndicatorPhase(
                syncActive: state.isActive,
                elapsedSeconds: indicatorSettled ? .infinity : 0,
                reduceMotion: reduceMotion
            ) == .settled {
                Image(systemName: "hourglass")
                    .accessibilityHidden(true)
            } else {
                ProgressView()
                    .accessibilityHidden(true)
            }
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(theme.extra.ok.color)
                .accessibilityHidden(true)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(theme.extra.warn.color)
                .accessibilityHidden(true)
        case .idle:
            EmptyView()
        }
    }

    private var statusMessage: String {
        switch state {
        case .idle:
            return ""
        case .uploading(let message),
             .baking(let message),
             .succeeded(let message),
             .failed(let message, _, _):
            return message
        }
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            if action == .retry || action == .retryAndSaveAsNew {
                Button(L10n.Common.retry.key) {
                    onRetry()
                }
                .buttonStyle(.borderedProminent)
                .frame(minWidth: CGFloat(SsaShapeSaveBakePolicy.minTouchTargetPt),
                       minHeight: CGFloat(SsaShapeSaveBakePolicy.minTouchTargetPt))
                .accessibilityLabel(L10n.Shell.ShapeStudio.retryAppearanceSyncA11y.key)
                .accessibilityIdentifier("ssa_sync_retry_button")
            }

            if action == .saveAsNew || action == .retryAndSaveAsNew {
                Button(L10n.Shell.ShapeStudio.saveAsNew.key) {
                    onSaveAsNew()
                }
                .buttonStyle(.borderedProminent)
                .frame(minWidth: CGFloat(SsaShapeSaveBakePolicy.minTouchTargetPt),
                       minHeight: CGFloat(SsaShapeSaveBakePolicy.minTouchTargetPt))
                .accessibilityLabel(L10n.Shell.ShapeStudio.saveAsNewShapeA11y.key)
                .accessibilityIdentifier("ssa_sync_save_as_new_button")
            }

            Spacer(minLength: 0)

            if !state.isActive {
                Button(L10n.Common.dismiss.key) {
                    onDismiss()
                }
                .buttonStyle(.bordered)
                .frame(minWidth: CGFloat(SsaShapeSaveBakePolicy.minTouchTargetPt),
                       minHeight: CGFloat(SsaShapeSaveBakePolicy.minTouchTargetPt))
                .accessibilityLabel(L10n.Shell.ShapeStudio.dismissAppearanceStatusA11y.key)
                .accessibilityIdentifier("ssa_sync_dismiss_button")
            }
        }
    }
}

// MARK: - Unified Wearable Studio Helpers

private struct PickingTextureSlot: Identifiable {
    let entry: WearableTextureSlotEntry
    var id: Int { entry.teIndex }
}

private struct WearableEditorHistorySnapshot: Equatable {
    let slotCode: Int
    let visualParams: [UInt8]
    let draftWearable: CanonicalWearable?
}

/// Session 1809: FileDocument wrapper for the
/// shape-XML export (.fileExporter, contentType .xml),
/// mirroring SettingsBackupJSONDocument's shape.
struct ShapeXmlExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.xml] }

    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let contents =
            configuration.file.regularFileContents
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = contents
    }

    func fileWrapper(
        configuration: WriteConfiguration
    ) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - Unified Shape & Wearable Studio Sheet

struct ShapeStudioSheet: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(ClientAoSessionAdapter.self) private var clientAoAdapter
    @Environment(ClientAoStore.self) private var clientAoStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase

    let initialSlot: WearableResolutionPolicy.Slot
    let initialOpenSaveAs: Bool

    @State private var activeSlot: WearableResolutionPolicy.Slot
    @State private var selectedCategoryIndex: Int = 0
    @State private var editorState = UnifiedShapeEditorState()
    @State private var editorRevision = RevisionCounter()
    @State private var previewHover = PreviewHover()
    @State private var pickingTexture: PickingTextureSlot?

    @State private var pendingLeaveAction: PendingShapeLeaveAction?
    @State private var showingUnsavedPrompt: Bool = false
    @State private var showingSaveAsAlert: Bool = false
    @State private var saveAsNameDraft: String = ""
    @State private var saveAsDescriptionDraft: String = ""
    @State private var saveSwitchGuard = WearableSaveSwitchGuard()
    @State private var editHistory = EditHistoryStack<WearableEditorHistorySnapshot>()
    @State private var isRestoringHistory: Bool = false
    @State private var startedPoseStandInShapeStudio: Bool = false
    @State private var showingXmlImporter: Bool = false
    @State private var xmlImportPreview: ShapeImportDiffPreview?
    @State private var xmlImportError: String?
    @State private var showingXmlExporter: Bool = false
    @State private var xmlExportDocument =
        ShapeXmlExportDocument()
    @State private var xmlExportFilename: String =
        "my_shape.xml"
    @State private var xmlExportError: String?

    private let categories: [String] = BodyShapeEditorPolicy.shapeCategories

    init(
        initialSlot: WearableResolutionPolicy.Slot = .shape,
        initialOpenSaveAs: Bool = false
    ) {
        self.initialSlot = initialSlot
        self.initialOpenSaveAs = initialOpenSaveAs
        self._activeSlot = State(initialValue: initialSlot)
    }

    private var wornSlots: [WearableResolutionPolicy.Slot] {
        let deduped = UnifiedShapeEditorPolicy.dedupeWornEntries(
            commerceInventoryStore.wearablesController.wornSorted.map { entry in
                WornWearableEntry(
                    itemId: entry.itemId.uuidString.lowercased(),
                    slotCode: entry.slot.code,
                    slotLabel: entry.slot.label,
                    itemName: entry.name
                )
            }
        )
        var slots: [WearableResolutionPolicy.Slot] = []
        for item in deduped {
            if let code = item.slotCode,
               let slot = WearableResolutionPolicy.Slot.fromCode(code),
               !slots.contains(slot) {
                slots.append(slot)
            }
        }
        if slots.isEmpty {
            return [activeSlot]
        }
        if slots.contains(activeSlot) {
            return slots
        }
        return [activeSlot] + slots
    }

    private var selectedCategory: String {
        guard categories.indices.contains(selectedCategoryIndex) else {
            return categories.first ?? "Body"
        }
        return categories[selectedCategoryIndex]
    }

    private var currentParams: [UInt8] {
        editorState.params.isEmpty
            ? ShapeSliderCatalog.neutralVisualParams()
            : editorState.params
    }

    private var isMaleAvatar: Bool {
        if let hydratedMale = editorState.isMale {
            return hydratedMale
        }
        guard currentParams.indices.contains(UnifiedShapeEditorPolicy.idxMale) else {
            return false
        }
        return UnifiedShapeEditorPolicy.isMaleAvatar(params: currentParams)
    }

    private var visibleSliderGroups: [(category: String, sliders: [SexTaggedSlider])] {
        UnifiedShapeEditorPolicy.visibleGroupedSliders(
            slotCode: activeSlot.code,
            category: selectedCategory,
            query: "",
            isMale: isMaleAvatar,
            in: ShapeSliderCatalog.allSexTaggedSliders
        )
    }

    private var hasVisibleSliders: Bool {
        !UnifiedShapeEditorPolicy.visibleSliders(
            slotCode: activeSlot.code,
            category: selectedCategory,
            query: "",
            isMale: isMaleAvatar,
            in: ShapeSliderCatalog.allSexTaggedSliders
        ).isEmpty
    }

    private var activeSlotSpecs: [WearableSliderSpec] {
        UnifiedShapeEditorPolicy.filterForSex(
            ShapeSliderCatalog.allSexTaggedSliders.filter {
                $0.wearable.wearableTypeCode == activeSlot.code
            },
            isMale: isMaleAvatar
        ).map(\.wearable)
    }

    private var activeTintSpec: ShapeSliderCatalog.WearableTintSpec? {
        ShapeSliderCatalog.tintSpec(forSlotCode: activeSlot.code)
    }

    private var activeTextureSlots: [WearableTextureSlotEntry] {
        ShapeSliderCatalog.textureSlots(for: activeSlot)
    }

    private var activeWornEntry: WearableResolutionPolicy.Worn? {
        commerceInventoryStore.wornWearableEntry(for: activeSlot)
    }

    private var activeSlotLabel: String {
        activeSlot.labelKey.localized(in: locale)
    }

    private var activeWearableName: String? {
        commerceInventoryStore.wornWearableInventoryItem(for: activeSlot)?.name
            ?? activeWornEntry?.name
            ?? editorState.activeWearable(slotCode: activeSlot.code)?.name
    }

    private var activeLoadState: WearableLoadState? {
        editorState.loadState(slotCode: activeSlot.code)
    }

    private var isLoadingAsset: Bool {
        if case .loading = activeLoadState { return true }
        return false
    }

    private var isActiveSlotLoadFailed: Bool {
        if case .loadFailed = activeLoadState { return true }
        return false
    }

    private var loadFailureRecovery: (showBanner: Bool, retry: Bool, saveAsCopy: Bool) {
        UnifiedShapeEditorPolicy.loadFailureRecovery(loadState: activeLoadState)
    }

    private var canModifyActiveWearable: Bool {
        let inventoryModifiable = commerceInventoryStore.canModifyWornWearable(slot: activeSlot)
        let assetModifiable = editorState.activeWearable(slotCode: activeSlot.code)?
            .permissions.isModifiable ?? true
        return inventoryModifiable
            && assetModifiable
            && !commerceInventoryStore.rlvaBlocksWearableEdit(slot: activeSlot)
    }

    private var syncState: SsaAppearanceSyncState {
        commerceInventoryStore.appearanceSyncState
    }

    private var isActiveSlotDirty: Bool {
        editorState.dirtySlots.contains(activeSlot.code)
    }

    private var hasUnsavedChanges: Bool {
        editorState.hasAnyDirty
    }

    private var controlsEnabled: Bool {
        SsaShapeSaveBakePolicy.saveControlsEnabled(
            state: syncState,
            connected: commerceInventoryStore.isConnected
        )
    }

    private var canSaveInPlace: Bool {
        UnifiedShapeEditorPolicy.canSaveInPlace(
            loadState: activeLoadState,
            slotDirty: isActiveSlotDirty,
            canModify: canModifyActiveWearable,
            hasRequiredCap: controlsEnabled,
            saving: saveSwitchGuard.isSaving,
            syncActive: syncState.isActive
        )
    }

    private var highlightSaveAs: Bool {
        loadFailureRecovery.showBanner
            || BodyShapeEditorPolicy.shouldHighlightSaveAs(
                canModifyWornShape: canModifyActiveWearable,
                hasUnsavedChanges: isActiveSlotDirty
            )
    }

    private var navigationTitleText: String {
        if let name = activeWearableName, !name.isEmpty {
            return name
        }
        return activeSlot.code == UnifiedShapeEditorPolicy.shapeTypeCode
            ? L10n.Shell.ShapeStudio.title.localized(in: locale)
            : activeSlotLabel
    }

    var body: some View {
        VStack(spacing: 0) {
            if wornSlots.count > 1 {
                wearableSlotChipBar
                Divider()
            }
            if activeSlot.code == UnifiedShapeEditorPolicy.shapeTypeCode {
                categoryChipBar
                Divider()
            }
            editorListContent
            Divider()
            bottomActionBar
        }
        .linkpointScreenSurface()
        .navigationTitle(navigationTitleText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(L10n.Shell.Common.done.key) {
                    requestClose()
                }
                .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                       minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                .accessibilityLabel(L10n.Shell.ShapeStudio.closeShapeStudioA11y.key)
                .accessibilityIdentifier("shape_studio_done_button")
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    togglePoseStand()
                } label: {
                    Image(systemName: "figure.arms.open")
                        .foregroundStyle(
                            clientAoAdapter.runtime.poseStandActive
                                ? theme.accent.color
                                : .primary
                        )
                        .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                               minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                }
                .disabled(!commerceInventoryStore.isConnected)
                .accessibilityLabel(L10n.Shell.AvatarHealth.poseStand.key)
                .accessibilityIdentifier("shape_studio_pose_stand_button")

                Button {
                    performUndo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                               minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                }
                .disabled(!editHistory.canUndo || syncState.isActive || saveSwitchGuard.isSaving)
                .accessibilityLabel(L10n.Shell.Director.undo.key)
                .accessibilityValue("\(editHistory.undoCount) steps available")
                .accessibilityIdentifier("shape_studio_undo_button")

                Button {
                    performRedo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                               minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                }
                .disabled(!editHistory.canRedo || syncState.isActive || saveSwitchGuard.isSaving)
                .accessibilityLabel(L10n.Shell.Director.redo.key)
                .accessibilityValue("\(editHistory.redoCount) steps available")
                .accessibilityIdentifier("shape_studio_redo_button")

                Button(L10n.Shell.ShapeStudio.reset.key) {
                    requestResetToNeutral()
                }
                .disabled(syncState.isActive || saveSwitchGuard.isSaving)
                .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                       minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                .accessibilityLabel(L10n.Shell.ShapeStudio.resetSlidersA11y.key)
                .accessibilityIdentifier("shape_studio_reset_button")

                // Mirror cycle 951: shape-XML import entry;
                // c952 labels resolve via the s1729 catalog
                // keys (Android "Import XML"/"Export XML").
                // Shape slot only, since apply writes the
                // active slot's draft.
                Menu {
                    Button {
                        showingXmlImporter = true
                    } label: {
                        Label(L10n.Shell.Outfits.appearanceXmlImport.key,
                              systemImage: "square.and.arrow.down")
                    }
                    .disabled(activeSlot.code
                        != UnifiedShapeEditorPolicy.shapeTypeCode
                        || syncState.isActive
                        || saveSwitchGuard.isSaving)
                    .accessibilityIdentifier(
                        "shape_studio_import_xml_button"
                    )
                    Button {
                        prepareXmlExport()
                    } label: {
                        Label(L10n.Shell.Outfits.appearanceXmlExport.key,
                              systemImage:
                              "square.and.arrow.up")
                    }
                    .disabled(activeSlot.code
                        != UnifiedShapeEditorPolicy.shapeTypeCode
                        || syncState.isActive
                        || saveSwitchGuard.isSaving)
                    .accessibilityIdentifier(
                        "shape_studio_export_xml_button"
                    )
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                               minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                }
                .accessibilityLabel(L10n.Shell.ShapeStudio.shapeXmlMenuA11y.key)
                .accessibilityIdentifier("shape_studio_xml_menu")
            }
        }
        .task {
            if !editorState.hydrated {
                let neutral = ShapeSliderCatalog.neutralVisualParams()
                editorRevision.bumpIfChanged(true)
                editorState.onAppearanceUpdate(
                    revision: editorRevision.value,
                    incomingParams: neutral
                )
                previewHover = PreviewHover(
                    x: 0,
                    y: 0,
                    z: UnifiedShapeEditorPolicy.hoverHeightZ(params: neutral)
                )
            }
            await loadWornWearableAsset(slot: activeSlot, forceReload: false)
            if initialOpenSaveAs {
                openSaveAsPrompt()
            }
        }
        .task(id: activeSlot) {
            await loadWornWearableAsset(slot: activeSlot, forceReload: false)
        }
        .onAppear {
            clientAoAdapter.onBodyShapeStudioOpened(
                profile: clientAoStore.profile
            )
        }
        .onDisappear {
            commerceInventoryStore.clearLiveShapePreview()
            clientAoAdapter.onBodyShapeStudioClosed(
                profile: clientAoStore.profile
            )
            if startedPoseStandInShapeStudio, clientAoAdapter.runtime.poseStandActive {
                clientAoAdapter.stopPoseStand(profile: clientAoStore.profile)
            }
            startedPoseStandInShapeStudio = false
        }
        .onChange(of: syncState) { _, newState in
            var guardState = saveSwitchGuard
            guardState.setSyncActive(newState.isActive)
            saveSwitchGuard = guardState
            let mapped = mapSyncState(newState)
            editorState.onSyncStateChanged(mapped)
            if mapped == .succeeded {
                editorRevision.observeCompletion(editorRevision.value + 1)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                pendingLeaveAction = BodyShapeEditorPolicy.pendingLeaveOutcome(
                    pending: pendingLeaveAction,
                    saveSucceeded: false
                )
                showingUnsavedPrompt = false
            }
        }
        .confirmationDialog(
            L10n.Shell.ShapeStudio.unsavedChangesTitle.key,
            isPresented: $showingUnsavedPrompt,
            titleVisibility: .visible
        ) {
            if canSaveInPlace {
                Button(L10n.Shell.ShapeStudio.saveAndContinue.key) {
                    Task { await saveInPlaceAndResolvePendingLeave() }
                }
            }
            Button(L10n.Shell.ShapeStudio.discardChanges.key, role: .destructive) {
                applyPendingLeaveAction()
            }
            Button(L10n.Common.cancel.key, role: .cancel) {
                pendingLeaveAction = nil
            }
        } message: {
            Text(L10n.Shell.ShapeStudio.unsavedChangesMessage.key)
        }
        .sheet(isPresented: $showingSaveAsAlert) {
            saveShapeAsSheet
        }
        .sheet(item: $pickingTexture) { selection in
            InventoryAssetPickerSheetView(
                assetType: InventoryAssetPickerLogic.assetTexture,
                title: L10n.Shell.ShapeStudio.pickTextureTitle.formatted(
                    in: locale,
                    values: ["slot": selection.entry.label]
                ),
                onSelect: { assetId, _ in
                    applyPickedTexture(
                        teIndex: selection.entry.teIndex,
                        textureId: assetId.uuidString.lowercased()
                    )
                    pickingTexture = nil
                },
                onDismiss: {
                    pickingTexture = nil
                }
            )
            .environment(commerceInventoryStore)
            .linkpointScreenSurface()
            .presentationDetents([.medium, .large])
        }
        .fileImporter(
            isPresented: $showingXmlImporter,
            allowedContentTypes: [.xml],
            allowsMultipleSelection: false
        ) { result in
            handleXmlImportSelection(result)
        }
        .fileExporter(
            isPresented: $showingXmlExporter,
            document: xmlExportDocument,
            contentType: .xml,
            defaultFilename: xmlExportFilename
        ) { result in
            switch result {
            case .success:
                xmlExportError = nil
            case .failure(let error):
                // s1996: save-panel cancel leaves any
                // prior export error untouched.
                guard DocumentPickerFailurePolicy
                    .shouldSurfaceError(
                        for: DocumentPickerFailurePolicy
                            .outcome(for: error)
                    )
                else { break }
                xmlExportError = AppearanceXmlLabels
                    .exportFailed(
                        reason: error.localizedDescription,
                        resolved: xmlLabelResolved
                    )
            }
        }
        .sheet(isPresented: Binding(
            get: { xmlImportPreview != nil },
            set: { if !$0 { xmlImportPreview = nil } }
        )) {
            if let preview = xmlImportPreview {
                ShapeXmlImportPreviewSheet(
                    preview: preview,
                    sliders: xmlImportSliders,
                    onDismiss: { xmlImportPreview = nil },
                    onApply: { selected in
                        applyXmlImport(
                            preview: preview,
                            selectedCategories: selected
                        )
                    }
                )
                .presentationDetents([.medium, .large])
            }
        }
        .alert(
            L10n.Shell.Outfits.appearanceXmlImport.key,
            isPresented: Binding(
                get: { xmlImportError != nil },
                set: { if !$0 { xmlImportError = nil } }
            )
        ) {
            Button(L10n.Common.cancel.key, role: .cancel) {
                xmlImportError = nil
            }
        } message: {
            Text(xmlImportError ?? "")
        }
        .alert(
            L10n.Shell.Outfits.appearanceXmlExport.key,
            isPresented: Binding(
                get: { xmlExportError != nil },
                set: { if !$0 { xmlExportError = nil } }
            )
        ) {
            Button(L10n.Common.cancel.key, role: .cancel) {
                xmlExportError = nil
            }
        } message: {
            Text(xmlExportError ?? "")
        }
        .interactiveDismissDisabled(
            BodyShapeEditorPolicy.interactiveDismissDisabled(
                syncActive: syncState.isActive,
                hasUnsavedChanges: hasUnsavedChanges
            )
        )
        .accessibilityIdentifier("shape_studio_sheet")
        .linkpointSheetChrome(
            verbatimTitle: navigationTitleText,
            showsDismissButton: false
        )
        .linkpointSheetCanDismiss(
            !BodyShapeEditorPolicy.interactiveDismissDisabled(
                syncActive: syncState.isActive,
                hasUnsavedChanges: hasUnsavedChanges
            )
        )
    }

    // MARK: - Subviews

    private var wearableSlotChipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(wornSlots, id: \.code) { slot in
                    let isSelected = slot == activeSlot
                    let isDirty = editorState.dirtySlots.contains(slot.code)
                    wearableSlotChipButton(slot: slot, isSelected: isSelected, isDirty: isDirty)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .accessibilityIdentifier("shape_studio_slot_bar")
    }

    @ViewBuilder
    private func wearableSlotChipButton(
        slot: WearableResolutionPolicy.Slot,
        isSelected: Bool,
        isDirty: Bool
    ) -> some View {
        let label = slot.labelKey.localized(in: locale)
        let title = isDirty ? "\(label) •" : label
        let a11yLabel = L10n.Shell.ShapeStudio.wearableSlotA11y.formatted(
            in: locale,
            values: ["slot": label]
        )
        if isSelected {
            Button(title) {
                activeSlot = slot
            }
            .buttonStyle(.borderedProminent)
            .disabled(!saveSwitchGuard.canSwitchLayer || syncState.isActive)
            .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                   minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
            .accessibilityLabel(a11yLabel)
            .accessibilityAddTraits(.isSelected)
            .accessibilityIdentifier("shape_studio_slot_\(slot.code)")
        } else {
            Button(title) {
                activeSlot = slot
            }
            .buttonStyle(.bordered)
            .disabled(!saveSwitchGuard.canSwitchLayer || syncState.isActive)
            .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                   minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
            .accessibilityLabel(a11yLabel)
            .accessibilityIdentifier("shape_studio_slot_\(slot.code)")
        }
    }

    private var saveShapeAsSheet: some View {
        Form {
            Section {
                // Bevel per-field
                // adoption (s2230): the
                // shape studio save-as
                // name well takes the
                // s2157
                // AccessibleLabeledTextField
                // opt-in (sunken,
                // rimless, bevelEnabled
                // true, no disabled gate
                // on the field itself),
                // host on the field
                // control, caption label
                // outside the overlay,
                // per field not to the
                // form body. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding and
                // identifier untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.ShapeStudio.shapeNamePlaceholder.key,
                    text: $saveAsNameDraft,
                    accessibilityIdentifier: "shape_studio_save_as_name_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                // Bevel per-field
                // adoption (c1258): the
                // shape studio save-as
                // description well takes
                // the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken,
                // rimless, bevelEnabled
                // true, no disabled gate
                // on the field itself),
                // host on the field
                // control, caption label
                // outside the overlay,
                // per field not to the
                // form body. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding and
                // identifier untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.ShapeStudio.descriptionOptionalPlaceholder.key,
                    text: $saveAsDescriptionDraft,
                    accessibilityIdentifier: "shape_studio_save_as_description_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
            } footer: {
                Text(L10n.Shell.ShapeStudio.saveAsMessage.key)
                    .linkpointFont(.footnote)
            }
        }
        .linkpointFormSurface()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key, role: .cancel) {
                    showingSaveAsAlert = false
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Shell.ShapeStudio.saveCopy.key) {
                    let rawName = saveAsNameDraft
                    let rawDesc = saveAsDescriptionDraft
                    showingSaveAsAlert = false
                    Task { await performSaveAs(rawName: rawName, rawDescription: rawDesc) }
                }
                .disabled(BodyShapeEditorPolicy.sanitizeSaveAsName(saveAsNameDraft) == nil)
            }
        }
        .linkpointSheetChrome(
            title: L10n.Shell.ShapeStudio.saveShapeAsTitle,
            showsDismissButton: false
        )
        .presentationDetents([.medium])
    }

    private var categoryChipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(categories.enumerated()), id: \.offset) { index, category in
                    let isSelected = index == selectedCategoryIndex
                    categoryChipButton(category: category, index: index, isSelected: isSelected)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .accessibilityIdentifier("shape_studio_category_bar")
    }

    /// Localized chip/header label; the category key itself
    /// stays the stable English id (Android shapeCategoryLabel,
    /// unknown -> raw category). Touch sheet, environment locale.
    private func categoryLabel(_ category: String) -> String {
        let key: L10nKey?
        switch category {
        case "Body": key = L10n.Shell.ShapeStudio.categoryBody
        case "Chin": key = L10n.Shell.ShapeStudio.categoryChin
        case "Ears": key = L10n.Shell.ShapeStudio.categoryEars
        case "Eyes": key = L10n.Shell.ShapeStudio.categoryEyes
        case "Head": key = L10n.Shell.ShapeStudio.categoryHead
        case "Legs": key = L10n.Shell.ShapeStudio.categoryLegs
        case "Mouth": key = L10n.Shell.ShapeStudio.categoryMouth
        case "Nose": key = L10n.Shell.ShapeStudio.categoryNose
        case "Torso": key = L10n.Shell.ShapeStudio.categoryTorso
        default: key = nil
        }
        return key?.localized(in: locale) ?? category
    }

    @ViewBuilder
    private func categoryChipButton(category: String, index: Int, isSelected: Bool) -> some View {
        if isSelected {
            Button(categoryLabel(category)) {
                selectedCategoryIndex = index
            }
            .buttonStyle(.borderedProminent)
            .disabled(!saveSwitchGuard.canSwitchLayer)
            .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                   minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
            .accessibilityLabel(L10n.Shell.ShapeStudio.categorySlidersA11y.formatted(in: locale, values: ["category": categoryLabel(category)]))
            .accessibilityAddTraits(.isSelected)
            .accessibilityIdentifier("shape_studio_cat_\(category.lowercased())")
        } else {
            Button(categoryLabel(category)) {
                selectedCategoryIndex = index
            }
            .buttonStyle(.bordered)
            .disabled(!saveSwitchGuard.canSwitchLayer)
            .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                   minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
            .accessibilityLabel(L10n.Shell.ShapeStudio.categorySlidersA11y.formatted(in: locale, values: ["category": categoryLabel(category)]))
            .accessibilityIdentifier("shape_studio_cat_\(category.lowercased())")
        }
    }

    private var editorListContent: some View {
        let interactive = !syncState.isActive && saveSwitchGuard.canSwitchLayer
        return List {
            if syncState != .idle {
                Section {
                    SsaAppearanceSyncBannerView(
                        state: syncState,
                        onRetry: {
                            Task { await commerceInventoryStore.retryLastAppearanceSync() }
                        },
                        onSaveAsNew: {
                            openSaveAsPrompt()
                        },
                        onDismiss: {
                            commerceInventoryStore.clearAppearanceSyncStatus()
                        }
                    )
                }
            }

            if loadFailureRecovery.showBanner {
                Section {
                    loadFailureBannerView
                }
            }

            if !canModifyActiveWearable {
                Section {
                    Label {
                        Text(L10n.Shell.ShapeStudio.noModifyBanner.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(Color.secondary)
                    } icon: {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(theme.extra.warn.color)
                    }
                    .frame(minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                    .accessibilityIdentifier("shape_studio_nomodify_banner")
                }
            }

            if isLoadingAsset {
                Section {
                    AccessibleLoadingRow(
                        L10n.Shell.ShapeStudio.loadingWearable.formatted(
                            in: locale,
                            values: ["slot": activeSlotLabel]
                        ),
                        font: .subheadline
                    )
                    .frame(minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                }
            }

            if let tintSpec = activeTintSpec {
                colorTintSection(spec: tintSpec, enabled: interactive)
            }

            if activeSlot == .alpha && !activeTextureSlots.isEmpty {
                alphaMaskSection(slots: activeTextureSlots, enabled: interactive)
            } else if !activeTextureSlots.isEmpty {
                texturesSection(slots: activeTextureSlots, enabled: interactive)
            }

            if hasVisibleSliders {
                ForEach(visibleSliderGroups, id: \.category) { group in
                    Section {
                        ForEach(group.sliders, id: \.spec.id) { tagged in
                            ShapeSliderRow(
                                spec: tagged.spec,
                                value: sliderBinding(for: tagged.spec),
                                enabled: interactive
                            )
                        }
                    } header: {
                        Text("\(categoryLabel(group.category)) (\(group.sliders.count))")
                    }
                }
            }
        }
        .linkpointFormSurface()
    }

    private var loadFailureBannerView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(L10n.Shell.ShapeStudio.loadFailedBanner.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(Color.secondary)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(theme.extra.warn.color)
            }
            .frame(minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))

            HStack(spacing: 10) {
                if loadFailureRecovery.retry {
                    Button(L10n.Common.retry.key) {
                        Task { await loadWornWearableAsset(slot: activeSlot, forceReload: true) }
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                           minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                    .accessibilityIdentifier("shape_studio_load_retry_button")
                }
                if loadFailureRecovery.saveAsCopy {
                    Button(L10n.Shell.ShapeStudio.saveCopy.key) {
                        openSaveAsPrompt()
                    }
                    .buttonStyle(.bordered)
                    .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                           minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                    .accessibilityIdentifier("shape_studio_load_save_copy_button")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shape_studio_load_failed_banner")
    }

    private func colorTintSection(
        spec: ShapeSliderCatalog.WearableTintSpec,
        enabled: Bool
    ) -> some View {
        Section {
            HStack(spacing: 12) {
                ColorPicker(
                    L10n.Shell.ShapeStudio.colorTintHeader.localized(in: locale),
                    selection: tintColorBinding(for: spec),
                    supportsOpacity: false
                )
                .disabled(!enabled)
                .frame(minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                .accessibilityLabel(
                    L10n.Shell.ShapeStudio.tintColorA11y.formatted(
                        in: locale,
                        values: ["slot": activeSlotLabel]
                    )
                )
                .accessibilityIdentifier("shape_studio_tint_picker_\(spec.slotCode)")

                Button(L10n.Shell.ShapeStudio.resetTint.key) {
                    applyTintRGB(.white, spec: spec)
                }
                .buttonStyle(.bordered)
                .disabled(!enabled)
                .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                       minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                .accessibilityIdentifier("shape_studio_reset_tint_\(spec.slotCode)")
            }
        } header: {
            Text(L10n.Shell.ShapeStudio.colorTintHeader.key)
        }
    }

    private func alphaMaskSection(
        slots: [WearableTextureSlotEntry],
        enabled: Bool
    ) -> some View {
        Section {
            ForEach(slots, id: \.teIndex) { entry in
                VStack(alignment: .leading, spacing: 6) {
                    AccessibleSwitchRow(
                        title: entry.label,
                        isOn: alphaHideBinding(for: entry),
                        summary: textureStatusLabel(for: entry),
                        enabled: enabled,
                        accessibilityLabelOverride: L10n.Shell.ShapeStudio.hideAlphaRegion.formatted(
                            in: locale,
                            values: ["region": entry.label]
                        ),
                        accessibilityIdentifier: "shape_studio_alpha_toggle_\(entry.teIndex)"
                    )
                    HStack(spacing: 8) {
                        Button(L10n.Shell.ShapeStudio.pickTexture.key) {
                            pickingTexture = PickingTextureSlot(entry: entry)
                        }
                        .buttonStyle(.bordered)
                        .disabled(!enabled)
                        .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                               minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                        .accessibilityIdentifier("shape_studio_pick_texture_\(entry.teIndex)")

                        Spacer(minLength: 0)
                    }
                }
            }
        } header: {
            Text(L10n.Shell.ShapeStudio.alphaMaskHeader.key)
        }
    }

    private func texturesSection(
        slots: [WearableTextureSlotEntry],
        enabled: Bool
    ) -> some View {
        Section {
            ForEach(slots, id: \.teIndex) { entry in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.label)
                            .linkpointFont(.body)
                        Text(textureStatusLabel(for: entry))
                            .linkpointFont(.caption)
                            .foregroundStyle(Color.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if hasCustomTexture(for: entry) {
                        Button(L10n.Shell.ShapeStudio.clearTexture.key) {
                            applyPickedTexture(
                                teIndex: entry.teIndex,
                                textureId: WearableCodecPolicy.nullUUID
                            )
                        }
                        .buttonStyle(.bordered)
                        .disabled(!enabled)
                        .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                               minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                        .accessibilityIdentifier("shape_studio_clear_texture_\(entry.teIndex)")
                    }

                    Button(L10n.Shell.ShapeStudio.pickTexture.key) {
                        pickingTexture = PickingTextureSlot(entry: entry)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!enabled)
                    .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                           minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                    .accessibilityIdentifier("shape_studio_pick_texture_\(entry.teIndex)")
                }
                .frame(minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
            }
        } header: {
            Text("\(L10n.Shell.ShapeStudio.texturesHeader.localized(in: locale)) (\(slots.count))")
        }
    }

    private var bottomActionBar: some View {
        HStack(spacing: 12) {
            Button {
                Task { await performSaveInPlace() }
            } label: {
                Text(L10n.Common.save.key)
                    .frame(maxWidth: .infinity, minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canSaveInPlace)
            .accessibilityLabel(L10n.Shell.ShapeStudio.saveChangesA11y.key)
            .accessibilityIdentifier("shape_studio_save_button")

            saveAsButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var saveAsButton: some View {
        if highlightSaveAs {
            Button {
                openSaveAsPrompt()
            } label: {
                Text(L10n.Shell.ShapeStudio.saveAsEllipsis.key)
                    .frame(maxWidth: .infinity, minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
            }
            .buttonStyle(.borderedProminent)
            .disabled(!controlsEnabled || saveSwitchGuard.isSaving)
            .accessibilityLabel(L10n.Shell.ShapeStudio.saveAsCopyA11y.key)
            .accessibilityIdentifier("shape_studio_save_as_button")
        } else {
            Button {
                openSaveAsPrompt()
            } label: {
                Text(L10n.Shell.ShapeStudio.saveAsEllipsis.key)
                    .frame(maxWidth: .infinity, minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
            }
            .buttonStyle(.bordered)
            .disabled(!controlsEnabled || saveSwitchGuard.isSaving)
            .accessibilityLabel(L10n.Shell.ShapeStudio.saveAsCopyA11y.key)
            .accessibilityIdentifier("shape_studio_save_as_button")
        }
    }

    // MARK: - Bindings & Helpers

    private func draftOrScaffoldWearable(for slot: WearableResolutionPolicy.Slot) -> CanonicalWearable {
        if let existing = editorState.activeWearable(slotCode: slot.code) {
            return existing
        }
        return CanonicalWearable(
            name: activeWearableName ?? slot.label,
            typeCode: slot.code
        )
    }

    private func currentTextureId(for entry: WearableTextureSlotEntry) -> String? {
        ShapeSliderCatalog.effectiveTextureId(
            teIndex: entry.teIndex,
            draft: editorState.draftWearables[activeSlot.code],
            saved: editorState.savedWearables[activeSlot.code]
        )
    }

    private func hasCustomTexture(for entry: WearableTextureSlotEntry) -> Bool {
        guard let raw = currentTextureId(for: entry)?.lowercased(), !raw.isEmpty else {
            return false
        }
        return raw != WearableCodecPolicy.nullUUID
            && raw != AvatarTextureSlotRegistryPolicy.defaultAssetId
            && raw != AvatarTextureSlotRegistryPolicy.invisibleAssetId
    }

    private func textureStatusLabel(for entry: WearableTextureSlotEntry) -> String {
        guard let raw = currentTextureId(for: entry)?.lowercased(), !raw.isEmpty else {
            return L10n.Shell.ShapeStudio.textureStatusDefault.localized(in: locale)
        }
        if raw == AvatarTextureSlotRegistryPolicy.invisibleAssetId {
            return L10n.Shell.ShapeStudio.textureStatusInvisible.localized(in: locale)
        }
        if raw == WearableCodecPolicy.nullUUID || raw == AvatarTextureSlotRegistryPolicy.defaultAssetId {
            return L10n.Shell.ShapeStudio.textureStatusDefault.localized(in: locale)
        }
        let shortId = String(raw.prefix(8))
        return L10n.Shell.ShapeStudio.textureStatusCustom.formatted(
            in: locale,
            values: ["id": shortId]
        )
    }

    private func sliderBinding(for spec: ShapeSliderSpec) -> Binding<Float> {
        Binding<Float>(
            get: {
                if let active = editorState.activeWearable(slotCode: activeSlot.code),
                   active.parameterValue(spec.resolvedWearableParamId) != nil {
                    return Float(active.readSliderNormalized(spec))
                }
                return Float(BodyShapeEditorPolicy.readSlider(visualParams: currentParams, spec: spec))
            },
            set: { newValue in
                let beforeParams = currentParams
                let beforeDraft = editorState.activeWearable(slotCode: activeSlot.code)
                var nextParams = WearableCodecPolicy.ensureStandardParamArray(beforeParams)
                if nextParams.indices.contains(spec.paramIndex) {
                    nextParams[spec.paramIndex] = ShapeSliderCatalog.normalizedToByte(Double(newValue))
                }
                previewHover = UnifiedShapeEditorPolicy.resolvePreviewHover(
                    edited: spec,
                    params: nextParams,
                    previous: previewHover
                )
                if spec.paramIndex != UnifiedShapeEditorPolicy.idxHover,
                   spec.id != UnifiedShapeEditorPolicy.paramIdHover,
                   beforeParams.indices.contains(UnifiedShapeEditorPolicy.idxHover),
                   nextParams.indices.contains(UnifiedShapeEditorPolicy.idxHover) {
                    nextParams[UnifiedShapeEditorPolicy.idxHover] = beforeParams[UnifiedShapeEditorPolicy.idxHover]
                }
                let nextDraft = draftOrScaffoldWearable(for: activeSlot)
                    .withSliderNormalized(spec, Double(newValue))
                recordAndApplyEdit(
                    beforeParams: beforeParams,
                    beforeDraft: beforeDraft,
                    nextParams: nextParams,
                    nextDraft: nextDraft
                )
            }
        )
    }

    private func tintColorBinding(for spec: ShapeSliderCatalog.WearableTintSpec) -> Binding<Color> {
        Binding<Color>(
            get: {
                let rgb = spec.readRGB(
                    from: editorState.activeWearable(slotCode: activeSlot.code),
                    visualParams: currentParams
                )
                return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
            },
            set: { newColor in
                let rgb = extractRGB(from: newColor)
                applyTintRGB(rgb, spec: spec)
            }
        )
    }

    private func extractRGB(from color: Color) -> ShapeSliderCatalog.WearableTintRGB {
        #if canImport(UIKit)
            var red: CGFloat = 1
            var green: CGFloat = 1
            var blue: CGFloat = 1
            var alpha: CGFloat = 1
            if UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
                return ShapeSliderCatalog.WearableTintRGB(
                    red: Double(red),
                    green: Double(green),
                    blue: Double(blue)
                )
            }
        #endif
        return .white
    }

    private func applyTintRGB(
        _ rgb: ShapeSliderCatalog.WearableTintRGB,
        spec: ShapeSliderCatalog.WearableTintSpec
    ) {
        let beforeParams = currentParams
        let beforeDraft = editorState.activeWearable(slotCode: activeSlot.code)
        let nextParams = spec.applyRGBToVisualParams(rgb, base: beforeParams)
        let nextDraft = spec.applyRGB(rgb, to: draftOrScaffoldWearable(for: activeSlot))
        recordAndApplyEdit(
            beforeParams: beforeParams,
            beforeDraft: beforeDraft,
            nextParams: nextParams,
            nextDraft: nextDraft
        )
    }

    private func alphaHideBinding(for entry: WearableTextureSlotEntry) -> Binding<Bool> {
        Binding<Bool>(
            get: {
                guard let wearable = editorState.activeWearable(slotCode: activeSlot.code) else {
                    return false
                }
                return ShapeSliderCatalog.isAlphaRegionHidden(
                    wearable: wearable,
                    teIndex: entry.teIndex
                )
            },
            set: { hidden in
                let beforeParams = currentParams
                let beforeDraft = editorState.activeWearable(slotCode: activeSlot.code)
                let nextDraft = ShapeSliderCatalog.withAlphaRegionHidden(
                    wearable: draftOrScaffoldWearable(for: activeSlot),
                    teIndex: entry.teIndex,
                    hidden: hidden
                )
                recordAndApplyEdit(
                    beforeParams: beforeParams,
                    beforeDraft: beforeDraft,
                    nextParams: beforeParams,
                    nextDraft: nextDraft
                )
            }
        )
    }

    private func applyPickedTexture(teIndex: Int, textureId: String) {
        let beforeParams = currentParams
        let beforeDraft = editorState.activeWearable(slotCode: activeSlot.code)
        let nextDraft = draftOrScaffoldWearable(for: activeSlot)
            .withTexture(teIndex, textureId)
        recordAndApplyEdit(
            beforeParams: beforeParams,
            beforeDraft: beforeDraft,
            nextParams: beforeParams,
            nextDraft: nextDraft
        )
    }

    private func recordAndApplyEdit(
        beforeParams: [UInt8],
        beforeDraft: CanonicalWearable?,
        nextParams: [UInt8],
        nextDraft: CanonicalWearable
    ) {
        let beforeSnap = WearableEditorHistorySnapshot(
            slotCode: activeSlot.code,
            visualParams: beforeParams,
            draftWearable: beforeDraft
        )
        let afterSnap = WearableEditorHistorySnapshot(
            slotCode: activeSlot.code,
            visualParams: nextParams,
            draftWearable: nextDraft
        )
        editorState.onWearableEdited(
            slotCode: activeSlot.code,
            draft: nextDraft,
            nextParams: nextParams
        )
        if !isRestoringHistory {
            editHistory.recordTransition(before: beforeSnap, after: afterSnap)
        }
        if UnifiedShapeEditorPolicy.canApplyPreview(hasPreviousAppearance: editorState.hydrated) {
            commerceInventoryStore.updateLiveShapePreview(visualParams: nextParams)
        }
    }

    // MARK: - XML Shape Import (c951)

    /// c952: catalog resolver for shape-XML labels, bound
    /// to the sheet locale (keys x11 since s1729; blank or
    /// raw-key values still degrade to English floors in
    /// AppearanceXmlLabels). The c949 preview sheet
    /// resolves the same way (c953).
    private func xmlLabelResolved(_ key: String) -> String {
        LocalizedStrings.resolve(
            L10nKey(rawValue: key), locale: locale
        )
    }

    /// Canonical shape table with sex tags populated from
    /// the catalog's sexTaggedShapeSliders, so codec /
    /// preview / filter sex rules are live (canonicalSliders
    /// alone carries sex == nil, which made them inert).
    private var xmlImportSliders: [ShapeSliderSpec] {
        ShapeSliderCatalog.sexTaggedShapeSliders.map { tagged in
            var spec = tagged.spec
            switch tagged.sex {
            case .male: spec.sex = "male"
            case .female: spec.sex = "female"
            case .unisex: spec.sex = nil
            }
            return spec
        }
    }

    /// Session 1809: snapshot the current draft at tap
    /// time (Android generates at write time; the
    /// exporter is modal over this sheet, so params
    /// cannot change between tap and write). Archetype
    /// name is the worn shape's name, filename follows
    /// Android defaultExportFileName.
    private func prepareXmlExport() {
        let name = activeWearableName
            ?? ShapeXmlCodec.defaultArchetypeName
        xmlExportDocument = ShapeXmlExportDocument(
            data: Data(ShapeXmlCodec.exportXml(
                visualParams: currentParams,
                sliders: xmlImportSliders,
                archetypeName: name
            ).utf8)
        )
        xmlExportFilename = BodyShapeEditorPolicy
            .defaultExportFileName(activeWearableName)
        xmlExportError = nil
        showingXmlExporter = true
    }

    private func handleXmlImportSelection(
        _ result: Result<[URL], Error>
    ) {
        switch result {
        case .failure(let error):
            guard DocumentPickerFailurePolicy
                .shouldSurfaceError(
                    for: DocumentPickerFailurePolicy
                        .outcome(for: error)
                )
            else { return }
            xmlImportError = AppearanceXmlLabels.errorText(
                .readFailed(reason: error.localizedDescription),
                resolved: xmlLabelResolved
            )
        case .success(let urls):
            guard let url = urls.first else { return }
            let didAccess =
                url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                if let size = try url.resourceValues(
                       forKeys: [.fileSizeKey]
                   ).fileSize,
                   size > ShapeXmlCodec.maxImportBytes {
                    xmlImportError = AppearanceXmlLabels
                        .errorText(.tooLarge, resolved: xmlLabelResolved)
                    return
                }
                let data = try Data(contentsOf: url)
                switch ShapeXmlCodec.importXml(
                    data, sliders: xmlImportSliders
                ) {
                case .failure(let error):
                    xmlImportError = AppearanceXmlLabels
                        .errorText(
                            Self.xmlImportLabelError(error),
                            resolved: xmlLabelResolved
                        )
                case .success(let ok):
                    xmlImportPreview = BodyShapeEditorPolicy
                        .buildImportDiffPreview(
                            fileName: url.lastPathComponent,
                            archetypeName: ok.archetypeName,
                            currentParams: currentParams,
                            importedParams: ok.parameters,
                            sliders: xmlImportSliders,
                            skippedNonShapeCount: ok.skippedNonShapeCount,
                            wornShapeModifiable: canModifyActiveWearable
                        )
                }
            } catch {
                xmlImportError = AppearanceXmlLabels.errorText(
                    .readFailed(
                        reason: error.localizedDescription
                    ),
                    resolved: xmlLabelResolved
                )
            }
        }
    }

    private static func xmlImportLabelError(
        _ error: ShapeXmlImportError
    ) -> AppearanceXmlImportError {
        switch error {
        case .emptyInput: return .emptyInput
        case .tooLarge: return .tooLarge
        case .malformed: return .malformed
        case .unsupportedVersion: return .unsupportedVersion
        case .invalidSchema: return .invalidSchema
        case .emptyParams: return .emptyParams
        }
    }

    private func applyXmlImport(
        preview: ShapeImportDiffPreview,
        selectedCategories: Set<String>
    ) {
        let sliders = xmlImportSliders
        let filtered = BodyShapeEditorPolicy
            .filterImportedParamsByCategories(
                preview: preview.sexPreview,
                selectedCategories: selectedCategories,
                sliders: sliders
            )
        xmlImportPreview = nil
        guard !filtered.isEmpty else { return }
        let beforeParams = currentParams
        let beforeDraft = editorState.activeWearable(
            slotCode: activeSlot.code
        )
        let nextParams = BodyShapeEditorPolicy
            .applyingImportedParams(
                filtered, sliders: sliders, to: beforeParams
            )
        var nextDraft = draftOrScaffoldWearable(for: activeSlot)
        for spec in sliders {
            guard let value = filtered[spec.id] else { continue }
            nextDraft = nextDraft.withSliderNormalized(
                spec,
                BodyShapeEditorPolicy
                    .wearableFloatToNormalized(
                        spec: spec, value: value
                    )
            )
        }
        previewHover = PreviewHover(
            x: previewHover.x, y: previewHover.y,
            z: UnifiedShapeEditorPolicy.hoverHeightZ(
                params: nextParams
            )
        )
        recordAndApplyEdit(
            beforeParams: beforeParams,
            beforeDraft: beforeDraft,
            nextParams: nextParams,
            nextDraft: nextDraft
        )
    }

    // MARK: - Loading & Lifecycle

    private func loadWornWearableAsset(
        slot: WearableResolutionPolicy.Slot,
        forceReload: Bool
    ) async {
        if !forceReload, case .loaded = editorState.loadState(slotCode: slot.code) {
            return
        }
        guard let worn = commerceInventoryStore.wornWearableEntry(for: slot),
              worn.assetId != WearablesController.nullUUID else {
            return
        }
        editorState.onWearableLoading(slotCode: slot.code)

        let canonical = await commerceInventoryStore.fetchWornWearableAsset(
            slot: slot,
            assetId: worn.assetId
        )
        if Task.isCancelled {
            return
        }

        if let canonical {
            var syncedParams = canonical.applyToVisualParams(
                base: currentParams,
                specs: ShapeSliderCatalog.allWearableSliderSpecs
            )
            if let tintSpec = ShapeSliderCatalog.tintSpec(forSlotCode: slot.code) {
                let rgb = tintSpec.readRGB(from: canonical, visualParams: syncedParams)
                syncedParams = tintSpec.applyRGBToVisualParams(rgb, base: syncedParams)
            }
            editorState.onWearableLoaded(
                slotCode: slot.code,
                wearable: canonical,
                syncedParams: syncedParams
            )
            previewHover = UnifiedShapeEditorPolicy.resolvePreviewHover(
                edited: nil,
                params: syncedParams,
                previous: previewHover
            )
            editHistory.clear()
            editHistory.push(
                WearableEditorHistorySnapshot(
                    slotCode: slot.code,
                    visualParams: syncedParams,
                    draftWearable: canonical
                )
            )
            if UnifiedShapeEditorPolicy.canApplyPreview(hasPreviousAppearance: editorState.hydrated) {
                commerceInventoryStore.updateLiveShapePreview(visualParams: syncedParams)
            }
        } else {
            editorState.onWearableLoadFailed(slotCode: slot.code, reason: nil)
        }
    }

    private func mapSyncState(_ state: SsaAppearanceSyncState) -> ShapeSyncState {
        switch state {
        case .idle:
            return .idle
        case .uploading:
            return .uploading
        case .baking:
            return .baking
        case .succeeded:
            return .succeeded
        case .failed(let message, _, _):
            return .failed(message: message)
        }
    }

    private func openSaveAsPrompt() {
        saveAsNameDraft = BodyShapeEditorPolicy.defaultSaveAsName(activeWearableName ?? activeSlotLabel)
        saveAsDescriptionDraft = ""
        showingSaveAsAlert = true
    }

    private func requestClose() {
        switch BodyShapeEditorPolicy.closeDecision(
            syncActive: syncState.isActive,
            hasUnsavedChanges: hasUnsavedChanges
        ) {
        case .blockedBySync:
            break
        case .promptDiscard:
            pendingLeaveAction = .switchTab(targetTab: 0)
            showingUnsavedPrompt = true
        case .close:
            dismiss()
        }
    }

    private func requestResetToNeutral() {
        if isActiveSlotDirty {
            pendingLeaveAction = .resetNeutral
            showingUnsavedPrompt = true
        } else {
            resetActiveSlotToNeutral()
        }
    }

    private func resetActiveSlotToNeutral() {
        let beforeParams = currentParams
        let beforeDraft = editorState.activeWearable(slotCode: activeSlot.code)
        var nextParams = WearableCodecPolicy.ensureStandardParamArray(beforeParams)
        var nextDraft = draftOrScaffoldWearable(for: activeSlot)
        for entry in activeSlotSpecs {
            let neutral = entry.spec.defaultNormalized
            if nextParams.indices.contains(entry.spec.paramIndex) {
                nextParams[entry.spec.paramIndex] = ShapeSliderCatalog.normalizedToByte(neutral)
            }
            nextDraft = nextDraft.withSliderNormalized(entry.spec, neutral)
        }
        if let tintSpec = activeTintSpec {
            nextParams = tintSpec.applyRGBToVisualParams(.white, base: nextParams)
            nextDraft = tintSpec.applyRGB(.white, to: nextDraft)
        }
        previewHover = UnifiedShapeEditorPolicy.resolvePreviewHover(
            edited: nil,
            params: nextParams,
            previous: previewHover
        )
        recordAndApplyEdit(
            beforeParams: beforeParams,
            beforeDraft: beforeDraft,
            nextParams: nextParams,
            nextDraft: nextDraft
        )
    }

    private func performUndo() {
        guard let restored = editHistory.undo() else { return }
        restoreHistorySnapshot(restored)
    }

    private func performRedo() {
        guard let restored = editHistory.redo() else { return }
        restoreHistorySnapshot(restored)
    }

    private func restoreHistorySnapshot(_ snapshot: WearableEditorHistorySnapshot) {
        isRestoringHistory = true
        if let restoredSlot = WearableResolutionPolicy.Slot.fromCode(snapshot.slotCode) {
            activeSlot = restoredSlot
        }
        editorState.onWearableEdited(
            slotCode: snapshot.slotCode,
            draft: snapshot.draftWearable,
            nextParams: snapshot.visualParams
        )
        isRestoringHistory = false
        if UnifiedShapeEditorPolicy.canApplyPreview(hasPreviousAppearance: editorState.hydrated) {
            commerceInventoryStore.updateLiveShapePreview(visualParams: snapshot.visualParams)
        }
    }

    private func applyPendingLeaveAction() {
        let action = pendingLeaveAction
        pendingLeaveAction = nil
        switch action {
        case .resetNeutral:
            if let baseline = editorState.baselineParams {
                editorState.onWearableDiscarded(
                    slotCode: activeSlot.code,
                    restoredParams: baseline
                )
            }
            resetActiveSlotToNeutral()
        case .switchTab:
            if let baseline = editorState.baselineParams {
                editorState.onWearableDiscarded(
                    slotCode: activeSlot.code,
                    restoredParams: baseline
                )
            }
            commerceInventoryStore.clearLiveShapePreview()
            dismiss()
        case .none:
            break
        }
    }

    private func beginGuardedSave(
        operation: WearableSaveOperation,
        displayName: String
    ) -> WearableSaveSnapshot? {
        var guardState = saveSwitchGuard
        let snapshot = guardState.beginSave(
            operation: operation,
            slot: activeSlot.code,
            itemID: activeWornEntry?.itemId.uuidString,
            displayName: displayName,
            visualParams: currentParams
        )
        saveSwitchGuard = guardState
        return snapshot
    }

    private func finishGuardedSave(
        _ snapshot: WearableSaveSnapshot
    ) -> WearableSaveSnapshot? {
        var guardState = saveSwitchGuard
        let finished = guardState.finishSave(generation: snapshot.generation)
        saveSwitchGuard = guardState
        return finished
    }

    private func collectEditedParameters(
        visualParams: [UInt8],
        wearable: CanonicalWearable?
    ) -> [Int: Double] {
        var result = ShapeSliderCatalog.wearableParameters(
            from: visualParams,
            sliders: activeSlotSpecs.map(\.spec)
        )
        if let wearable {
            for param in wearable.parameters {
                result[param.id] = Double(param.value)
            }
        }
        if let tintSpec = activeTintSpec {
            let rgb = tintSpec.readRGB(from: wearable, visualParams: visualParams)
            result[tintSpec.redParamId] = rgb.red
            result[tintSpec.greenParamId] = rgb.green
            result[tintSpec.blueParamId] = rgb.blue
        }
        return result
    }

    private func collectEditedTextures(
        wearable: CanonicalWearable?
    ) -> [Int: String] {
        guard let wearable else { return [:] }
        var result: [Int: String] = [:]
        for tex in wearable.textures {
            result[tex.teIndex] = tex.textureId
        }
        return result
    }

    @discardableResult
    private func performSaveInPlace() async -> Bool {
        let slot = activeSlot
        guard let snapshot = beginGuardedSave(
            operation: .saveInPlace,
            displayName: activeWearableName ?? slot.label
        ) else { return false }
        let draft = editorState.activeWearable(slotCode: slot.code)
        let editedParams = collectEditedParameters(
            visualParams: snapshot.visualParams,
            wearable: draft
        )
        let editedTextures = collectEditedTextures(wearable: draft)
        editorState.onSyncStarted()
        let outcome = await commerceInventoryStore.saveEditedWearable(
            slot: slot,
            editedParams: editedParams,
            editedTextures: editedTextures,
            saveAsNew: false,
            existingWearable: draft,
            existingFetchFailed: isActiveSlotLoadFailed
        )
        _ = finishGuardedSave(snapshot)
        if case .success = outcome.result {
            editorState.onWearableSaved(
                slotCode: slot.code,
                saved: outcome.savedWearable ?? draft
            )
            return true
        }
        return false
    }

    private func saveInPlaceAndResolvePendingLeave() async {
        let succeeded = await performSaveInPlace()
        let resolved = BodyShapeEditorPolicy.pendingLeaveOutcome(
            pending: pendingLeaveAction,
            saveSucceeded: succeeded
        )
        pendingLeaveAction = resolved
        if resolved != nil {
            applyPendingLeaveAction()
        }
    }

    private func performSaveAs(rawName: String, rawDescription: String) async {
        let slot = activeSlot
        let fallbackName = "Custom \(slot.label)"
        let sanitizedName = BodyShapeEditorPolicy.sanitizeSaveAsName(rawName) ?? fallbackName
        let sanitizedDesc = BodyShapeEditorPolicy.sanitizeSaveAsDescription(rawDescription)
        guard let snapshot = beginGuardedSave(
            operation: .saveAsCopy,
            displayName: sanitizedName
        ) else { return }
        let draft = editorState.activeWearable(slotCode: slot.code)
        let editedParams = collectEditedParameters(
            visualParams: snapshot.visualParams,
            wearable: draft
        )
        let editedTextures = collectEditedTextures(wearable: draft)
        editorState.onSyncStarted()
        let outcome = await commerceInventoryStore.saveEditedWearable(
            slot: slot,
            editedParams: editedParams,
            editedTextures: editedTextures,
            saveAsNew: true,
            newName: sanitizedName,
            newDescription: sanitizedDesc.isEmpty ? nil : sanitizedDesc,
            existingWearable: draft,
            existingFetchFailed: isActiveSlotLoadFailed
        )
        _ = finishGuardedSave(snapshot)
        if case .success = outcome.result {
            editorState.onWearableSaved(
                slotCode: slot.code,
                saved: outcome.savedWearable ?? draft
            )
        }
    }

    private func togglePoseStand() {
        guard commerceInventoryStore.isConnected else { return }
        if clientAoAdapter.runtime.poseStandActive {
            clientAoAdapter.stopPoseStand(profile: clientAoStore.profile)
            startedPoseStandInShapeStudio = false
        } else if clientAoAdapter.startPoseStand() {
            startedPoseStandInShapeStudio = true
        }
    }
}

private struct ShapeSliderRow: View {
    let spec: ShapeSliderSpec
    @Binding var value: Float
    let enabled: Bool

    var body: some View {
        AccessibleLabeledSlider(
            label: spec.label,
            value: $value,
            range: 0 ... 1,
            unit: .percent,
            enabled: enabled
        )
        .accessibilityIdentifier("shape_studio_slider_\(spec.id)")
    }
}

// MARK: - XML Shape Import Preview Sheet (c949)

struct ShapeXmlImportPreviewSheet: View {
    let preview: ShapeImportDiffPreview
    let sliders: [ShapeSliderSpec]
    let onDismiss: () -> Void
    let onApply: (Set<String>) -> Void

    @Environment(\.locale) private var locale

    /// c953: catalog resolver for preview-sheet labels,
    /// bound to the sheet locale like the parent sheet
    /// (c952); blank/raw-key catalog values still degrade
    /// to English floors in AppearanceXmlLabels. Was
    /// identity resolution, so x11 translations never
    /// reached the preview title/banners/counts/footer.
    private func labelResolved(_ key: String) -> String {
        LocalizedStrings.resolve(
            L10nKey(rawValue: key), locale: locale
        )
    }

    @State private var selectedCategories: Set<String>
    @State private var expandedCategories: Set<String>

    init(
        preview: ShapeImportDiffPreview,
        sliders: [ShapeSliderSpec],
        onDismiss: @escaping () -> Void,
        onApply: @escaping (Set<String>) -> Void
    ) {
        self.preview = preview
        self.sliders = sliders
        self.onDismiss = onDismiss
        self.onApply = onApply
        let defaults = ShapeXmlImportSheetPolicy
            .defaultCategories(preview)
        _selectedCategories = State(initialValue: defaults)
        _expandedCategories = State(initialValue: defaults)
    }

    private var effective: [(category: String,
                             diffs: [ShapeImportSliderDiff])] {
        BodyShapeEditorPolicy.effectiveChangedByCategory(
            preview: preview.sexPreview,
            selectedCategories: selectedCategories,
            sliders: sliders
        )
    }

    private var selectedCount: Int {
        ShapeXmlImportSheetPolicy.selectedChangedCount(
            effective: effective,
            selectedCategories: selectedCategories
        )
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(preview.fileName)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(AppearanceXmlLabels.counts(
                        changed: preview.totalChangedCount,
                        unchanged: preview.unchangedCount,
                        locale: locale,
                        resolved: labelResolved
                    ))
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier(
                    "shape_import_preview_file_card"
                )
            }
            if ShapeXmlImportSheetPolicy
                .showsNoModifyBanner(preview) {
                banner(
                    AppearanceXmlLabels.noModifyNotice(
                        resolved: labelResolved
                    ),
                    icon: "info.circle",
                    identifier: "shape_import_preview_no_modify_banner"
                )
            }
            switch ShapeXmlImportSheetPolicy.sexBanner(
                preview: preview,
                selectedCategories: selectedCategories,
                sliders: sliders
            ) {
            case .none:
                EmptyView()
            case .toMale:
                banner(
                    AppearanceXmlLabels.sexChangeNotice(
                        toMale: true, resolved: labelResolved
                    ),
                    icon: "exclamationmark.triangle",
                    identifier: "shape_import_preview_sex_change_banner"
                )
            case .toFemale:
                banner(
                    AppearanceXmlLabels.sexChangeNotice(
                        toMale: false, resolved: labelResolved
                    ),
                    icon: "exclamationmark.triangle",
                    identifier: "shape_import_preview_sex_change_banner"
                )
            }
            if effective.isEmpty {
                Text(AppearanceXmlLabels.noChanges(
                    resolved: labelResolved
                ))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier(
                    "shape_import_preview_no_changes"
                )
            }
            ForEach(effective, id: \.category) { entry in
                categorySection(entry)
            }
        }
        .accessibilityIdentifier("shape_import_preview_sheet")
        .safeAreaInset(edge: .bottom) { footer }
        .linkpointSheetChrome(
            verbatimTitle: AppearanceXmlLabels.previewTitle(
                resolved: labelResolved
            ),
            showsDismissButton: false
        )
    }

    private func banner(
        _ text: String, icon: String, identifier: String
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .accessibilityHidden(true)
            Text(text).linkpointFont(.footnote)
        }
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private func categorySection(
        _ entry: (category: String,
                  diffs: [ShapeImportSliderDiff])
    ) -> some View {
        let category = entry.category
        let expanded = expandedCategories.contains(category)
        let categoryTitle = AppearanceXmlLabels.categoryHeader(
            category: category,
            changed: entry.diffs.count,
            locale: locale,
            resolved: labelResolved
        ) ?? category
        Section {
            HStack(spacing: 8) {
                AccessibleInlineToggle(
                    title: categoryTitle,
                    isOn: selectionBinding(category),
                    accessibilityLabel: categoryTitle,
                    accessibilityIdentifier: "shape_import_cat_checkbox_\(category)"
                )
                Button {
                    if expanded {
                        expandedCategories.remove(category)
                    } else {
                        expandedCategories.insert(category)
                    }
                } label: {
                    Image(systemName: expanded
                        ? "chevron.up" : "chevron.down")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(
                    AppearanceXmlLabels.disclosureLabel(
                        category: category,
                        expanded: expanded,
                        resolved: labelResolved
                    ) ?? category
                )
                .accessibilityIdentifier(
                    "shape_import_cat_toggle_\(category)"
                )
            }
            if expanded {
                ForEach(entry.diffs, id: \.spec.id) { diff in
                    HStack(spacing: 8) {
                        Text(diff.spec.label)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 0)
                        Text("\(diff.beforeText) \u{2192} "
                            + "\(diff.afterText)")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier(
                        "shape_import_diff_row_\(diff.spec.id)"
                    )
                }
            }
        }
    }

    private func selectionBinding(
        _ category: String
    ) -> Binding<Bool> {
        Binding(
            get: { selectedCategories.contains(category) },
            set: { checked in
                if checked {
                    selectedCategories.insert(category)
                } else {
                    selectedCategories.remove(category)
                }
            }
        )
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button(L10n.Common.cancel.key, role: .cancel) {
                onDismiss()
            }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityIdentifier("shape_import_preview_cancel")
            Button(AppearanceXmlLabels.applyButton(
                changed: selectedCount,
                locale: locale,
                resolved: labelResolved
            )) {
                onApply(selectedCategories)
            }
            .buttonStyle(.borderedProminent)
            .frame(maxWidth: .infinity, minHeight: 44)
            .disabled(!ShapeXmlImportSheetPolicy
                .applyEnabled(selectedChangedCount: selectedCount))
            .accessibilityIdentifier("shape_import_preview_apply")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .accessibilityIdentifier("shape_import_preview_footer")
    }
}

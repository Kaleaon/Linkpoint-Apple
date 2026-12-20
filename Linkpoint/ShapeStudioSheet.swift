// Linkpoint for iOS — Body Shape Studio sheet and shared SSA sync banner.
//
// Touch-first SwiftUI sheet driven by `BodyShapeEditorPolicy`,
// `SsaShapeSaveBakePolicy`, and `ShapeSliderCatalog` (9 categories,
// 83 sliders, 44 pt minimum touch targets, VoiceOver labels, unsaved-change
// prompts, and Save / Save-As flows). Excluded from SwiftPM `LinkpointCore`
// (references `CommerceInventoryStore` environment and iOS-only
// `navigationBarTitleDisplayMode`); compiled in the Xcode iOS target.

import SwiftUI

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

// MARK: - Shape Studio Sheet

struct ShapeStudioSheet: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(ClientAoSessionAdapter.self) private var clientAoAdapter
    @Environment(ClientAoStore.self) private var clientAoStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase

    let initialOpenSaveAs: Bool

    @State private var selectedCategoryIndex: Int = 0
    @State private var visualParams: [UInt8] = ShapeSliderCatalog.neutralVisualParams()
    @State private var savedBaseline: [UInt8] = ShapeSliderCatalog.neutralVisualParams()
    @State private var parsedExistingAsset: SsaParsedWearableAsset?
    @State private var existingFetchFailed: Bool = false
    @State private var isLoadingAsset: Bool = false

    @State private var pendingLeaveAction: PendingShapeLeaveAction?
    @State private var showingUnsavedPrompt: Bool = false
    @State private var showingSaveAsAlert: Bool = false
    @State private var saveAsNameDraft: String = ""
    @State private var saveAsDescriptionDraft: String = ""
    @State private var saveSwitchGuard = WearableSaveSwitchGuard()
    @State private var editHistory = EditHistoryStack<[UInt8]>()
    @State private var isRestoringHistory: Bool = false
    @State private var unifiedState = UnifiedShapeEditorState()
    @State private var previewHover = PreviewHover()
    @State private var searchQuery: String = ""
    @State private var startedPoseStandInShapeStudio: Bool = false

    private let sliders: [ShapeSliderSpec] = ShapeSliderCatalog.canonicalSliders
    private let categories: [String] = BodyShapeEditorPolicy.shapeCategories

    private var sexTaggedSliders: [SexTaggedSlider] {
        sliders.map {
            SexTaggedSlider(
                wearable: WearableSliderSpec(
                    spec: $0,
                    wearableTypeCode: UnifiedShapeEditorPolicy.shapeTypeCode
                ),
                sex: .unisex
            )
        }
    }

    init(initialOpenSaveAs: Bool = false) {
        self.initialOpenSaveAs = initialOpenSaveAs
    }

    private var selectedCategory: String {
        guard categories.indices.contains(selectedCategoryIndex) else {
            return categories.first ?? "Body"
        }
        return categories[selectedCategoryIndex]
    }

    private var categorySliders: [ShapeSliderSpec] {
        let baseCategorySliders = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? BodyShapeEditorPolicy.slidersForCategory(selectedCategory).map {
                SexTaggedSlider(
                    wearable: WearableSliderSpec(
                        spec: $0,
                        wearableTypeCode: UnifiedShapeEditorPolicy.shapeTypeCode
                    ),
                    sex: .unisex
                )
            }
            : sexTaggedSliders
        let isMale = unifiedState.isMale ?? UnifiedShapeEditorPolicy.isMaleAvatar(params: visualParams)
        let sexFiltered = UnifiedShapeEditorPolicy.filterForSex(baseCategorySliders, isMale: isMale)
        return UnifiedShapeEditorPolicy.visibleSliders(
            slotCode: UnifiedShapeEditorPolicy.shapeTypeCode,
            category: selectedCategory,
            query: searchQuery,
            isMale: isMale,
            in: sexFiltered
        ).map(\.spec)
    }

    private var groupedVisibleSliders: [(category: String, sliders: [SexTaggedSlider])] {
        let isMale = unifiedState.isMale ?? UnifiedShapeEditorPolicy.isMaleAvatar(params: visualParams)
        return UnifiedShapeEditorPolicy.visibleGroupedSliders(
            slotCode: UnifiedShapeEditorPolicy.shapeTypeCode,
            category: selectedCategory,
            query: searchQuery,
            isMale: isMale,
            in: sexTaggedSliders
        )
    }

    private var currentHoverHeightMeters: Double {
        let _ = (
            UnifiedShapeEditorPolicy.idxMale,
            UnifiedShapeEditorPolicy.idxHover,
            UnifiedShapeEditorPolicy.paramIdHover
        )
        return UnifiedShapeEditorPolicy.hoverHeightZ(params: visualParams)
    }

    private func canApplyLiveShapePreview(hasPreviousAppearance: Bool) -> Bool {
        UnifiedShapeEditorPolicy.canApplyPreview(hasPreviousAppearance: hasPreviousAppearance)
    }

    private func resolveHiddenClassicSlots(
        overridePresent: Bool,
        overrideTexture: String?,
        materialTexture: String?,
        slotsForTexture: (String) -> Set<Int>
    ) -> Set<Int> {
        let baseColor = UnifiedShapeEditorPolicy.resolveBaseColorTexture(
            overridePresent: overridePresent,
            overrideTexture: overrideTexture,
            materialTexture: materialTexture
        )
        return UnifiedShapeEditorPolicy.hiddenClassicSlots(
            faceTextures: [baseColor],
            slotsForTexture: slotsForTexture
        )
    }

    private func deduplicatedWornEntries(_ entries: [WornWearableEntry]) -> [WornWearableEntry] {
        UnifiedShapeEditorPolicy.dedupeWornEntries(entries)
    }

    private func applyAuthoritativeAppearanceRevision(_ revision: Int64, params: [UInt8]) {
        unifiedState.onAppearanceUpdate(revision: revision, incomingParams: params)
    }

    private func discardCurrentSlotDraft() {
        unifiedState.onWearableDiscarded(
            slotCode: UnifiedShapeEditorPolicy.shapeTypeCode,
            restoredParams: savedBaseline
        )
    }

    private func markShapeSyncStarted() {
        unifiedState.onSyncStarted()
    }

    private var wornShape: WearableResolutionPolicy.Worn? {
        commerceInventoryStore.wornShapeEntry()
    }

    private var wornShapeName: String? {
        commerceInventoryStore.wornShapeInventoryItem()?.name ?? wornShape?.name
    }

    private var canModifyWornShape: Bool {
        commerceInventoryStore.canModifyWornShape
    }

    private var syncState: SsaAppearanceSyncState {
        commerceInventoryStore.appearanceSyncState
    }

    private var hasUnsavedChanges: Bool {
        BodyShapeEditorPolicy.hasUnsavedChanges(
            current: visualParams,
            savedBaseline: savedBaseline,
            sliders: sliders
        )
    }

    private var controlsEnabled: Bool {
        SsaShapeSaveBakePolicy.saveControlsEnabled(
            state: syncState,
            connected: commerceInventoryStore.isConnected
        )
    }

    private var shapeLoadState: WearableLoadState? {
        unifiedState.loadState(slotCode: UnifiedShapeEditorPolicy.shapeTypeCode)
    }

    private var loadFailureRecovery: (showBanner: Bool, retry: Bool, saveAsCopy: Bool) {
        UnifiedShapeEditorPolicy.loadFailureRecovery(loadState: shapeLoadState)
    }

    private var canSaveInPlace: Bool {
        controlsEnabled && UnifiedShapeEditorPolicy.canSaveInPlace(
            loadState: shapeLoadState,
            slotDirty: hasUnsavedChanges,
            canModify: canModifyWornShape,
            hasRequiredCap: commerceInventoryStore.isConnected,
            saving: saveSwitchGuard.isSaving,
            syncActive: syncState.isActive
        )
    }

    private var highlightSaveAs: Bool {
        BodyShapeEditorPolicy.shouldHighlightSaveAs(
            canModifyWornShape: canModifyWornShape,
            hasUnsavedChanges: hasUnsavedChanges
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            categoryChipBar
            Divider()
            sliderListContent
            Divider()
            bottomActionBar
        }
        .linkpointScreenSurface()
        .navigationTitle(wornShapeName ?? L10n.Shell.ShapeStudio.title.localized(in: locale))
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
            }
        }
        .task {
            await loadWornShapeAsset()
            if initialOpenSaveAs {
                openSaveAsPrompt()
            }
        }
        .onDisappear {
            commerceInventoryStore.clearLiveShapePreview()
            if startedPoseStandInShapeStudio, clientAoAdapter.runtime.poseStandActive {
                clientAoAdapter.stopPoseStand(profile: clientAoStore.profile)
            }
            startedPoseStandInShapeStudio = false
        }
        .onChange(of: syncState) { _, newState in
            var guardState = saveSwitchGuard
            guardState.setSyncActive(newState.isActive)
            saveSwitchGuard = guardState
            let mappedSync: ShapeSyncState
            switch newState {
            case .idle: mappedSync = .idle
            case .uploading: mappedSync = .uploading
            case .baking: mappedSync = .baking
            case .succeeded: mappedSync = .succeeded
            case .failed(let message, _, _): mappedSync = .failed(message: message)
            }
            unifiedState.onSyncStateChanged(mappedSync)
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
        .interactiveDismissDisabled(
            BodyShapeEditorPolicy.interactiveDismissDisabled(
                syncActive: syncState.isActive,
                hasUnsavedChanges: hasUnsavedChanges
            )
        )
        .accessibilityIdentifier("shape_studio_sheet")
        .linkpointSheetChrome(
            verbatimTitle: wornShapeName ?? L10n.Shell.ShapeStudio.title.localized(in: locale),
            showsDismissButton: false
        )
    }

    // MARK: - Subviews

    private var saveShapeAsSheet: some View {
        Form {
            Section {
                AccessibleLabeledTextField(
                    L10n.Shell.ShapeStudio.shapeNamePlaceholder.key,
                    text: $saveAsNameDraft,
                    accessibilityIdentifier: "shape_studio_save_as_name_field"
                )
                AccessibleLabeledTextField(
                    L10n.Shell.ShapeStudio.descriptionOptionalPlaceholder.key,
                    text: $saveAsDescriptionDraft,
                    accessibilityIdentifier: "shape_studio_save_as_description_field"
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

    private var sliderListContent: some View {
        List {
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

            if !canModifyWornShape {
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
                        L10n.Shell.ShapeStudio.loadingWornShape.localized(in: locale),
                        font: .subheadline
                    )
                    .frame(minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                }
            }

            if loadFailureRecovery.showBanner {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Label {
                            Text(L10n.Shell.ShapeStudio.saveAsMessage.key)
                                .linkpointFont(.caption)
                                .foregroundStyle(Color.secondary)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(theme.extra.warn.color)
                        }
                        HStack(spacing: 10) {
                            if loadFailureRecovery.retry {
                                Button(L10n.Common.retry.key) {
                                    Task { await loadWornShapeAsset() }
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
                    .accessibilityIdentifier("shape_studio_load_failure_banner")
                }
            }

            Section {
                ForEach(categorySliders, id: \.id) { spec in
                    ShapeSliderRow(
                        spec: spec,
                        value: sliderBinding(for: spec),
                        enabled: !syncState.isActive && saveSwitchGuard.canSwitchLayer
                    )
                }
            } header: {
                Text("\(categoryLabel(selectedCategory)) (\(categorySliders.count))")
            }
        }
        .linkpointFormSurface()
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

    // MARK: - Bindings & Actions

    private func sliderBinding(for spec: ShapeSliderSpec) -> Binding<Float> {
        Binding<Float>(
            get: {
                Float(BodyShapeEditorPolicy.readSlider(visualParams: visualParams, spec: spec))
            },
            set: { newValue in
                guard visualParams.indices.contains(spec.paramIndex) else { return }
                let before = visualParams
                visualParams[spec.paramIndex] = ShapeSliderCatalog.normalizedToByte(Double(newValue))
                if !isRestoringHistory {
                    editHistory.recordTransition(before: before, after: visualParams)
                }
                unifiedState.onWearableEdited(
                    slotCode: UnifiedShapeEditorPolicy.shapeTypeCode,
                    draft: unifiedState.activeWearable(
                        slotCode: UnifiedShapeEditorPolicy.shapeTypeCode
                    ),
                    nextParams: visualParams
                )
                previewHover = UnifiedShapeEditorPolicy.resolvePreviewHover(
                    edited: spec,
                    params: visualParams,
                    previous: previewHover
                )
                commerceInventoryStore.updateLiveShapePreview(visualParams: visualParams)
            }
        )
    }

    private func loadWornShapeAsset() async {
        guard let worn = wornShape,
              worn.assetId != WearablesController.nullUUID else {
            return
        }
        isLoadingAsset = true
        unifiedState.onWearableLoading(slotCode: UnifiedShapeEditorPolicy.shapeTypeCode)
        defer { isLoadingAsset = false }

        if let parsed = await commerceInventoryStore.fetchWornShapeAsset(assetId: worn.assetId) {
            parsedExistingAsset = parsed
            existingFetchFailed = false
            let loadedBytes = ShapeSliderCatalog.visualParams(from: parsed, sliders: sliders)
            visualParams = loadedBytes
            savedBaseline = loadedBytes
            let loadedWearable = CanonicalWearable(
                name: wornShapeName ?? "",
                typeCode: UnifiedShapeEditorPolicy.shapeTypeCode
            )
            unifiedState.onWearableLoaded(
                slotCode: UnifiedShapeEditorPolicy.shapeTypeCode,
                wearable: loadedWearable,
                syncedParams: loadedBytes
            )
            previewHover = UnifiedShapeEditorPolicy.resolvePreviewHover(
                edited: nil,
                params: loadedBytes,
                previous: previewHover
            )
            editHistory.clear()
            editHistory.push(loadedBytes)
            commerceInventoryStore.updateLiveShapePreview(visualParams: loadedBytes)
        } else {
            existingFetchFailed = true
            unifiedState.onWearableLoadFailed(
                slotCode: UnifiedShapeEditorPolicy.shapeTypeCode
            )
        }
    }

    private func openSaveAsPrompt() {
        saveAsNameDraft = BodyShapeEditorPolicy.defaultSaveAsName(wornShapeName)
        saveAsDescriptionDraft = ""
        showingSaveAsAlert = true
    }

    private func requestClose() {
        // Live state at tap time (syncState/hasUnsavedChanges
        // are computed from current store/@State), and no
        // close at all while an upload/bake is in flight.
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
        if hasUnsavedChanges {
            pendingLeaveAction = .resetNeutral
            showingUnsavedPrompt = true
        } else {
            let before = visualParams
            visualParams = ShapeSliderCatalog.neutralVisualParams(sliders: sliders)
            editHistory.recordTransition(before: before, after: visualParams)
            commerceInventoryStore.updateLiveShapePreview(visualParams: visualParams)
        }
    }

    private func performUndo() {
        guard let restored = editHistory.undo() else { return }
        isRestoringHistory = true
        visualParams = restored
        isRestoringHistory = false
        commerceInventoryStore.updateLiveShapePreview(visualParams: restored)
    }

    private func performRedo() {
        guard let restored = editHistory.redo() else { return }
        isRestoringHistory = true
        visualParams = restored
        isRestoringHistory = false
        commerceInventoryStore.updateLiveShapePreview(visualParams: restored)
    }

    private func applyPendingLeaveAction() {
        let action = pendingLeaveAction
        pendingLeaveAction = nil
        switch action {
        case .resetNeutral:
            let before = visualParams
            visualParams = ShapeSliderCatalog.neutralVisualParams(sliders: sliders)
            editHistory.recordTransition(before: before, after: visualParams)
            commerceInventoryStore.updateLiveShapePreview(visualParams: visualParams)
        case .switchTab:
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
            slot: 0,
            itemID: nil,
            displayName: displayName,
            visualParams: visualParams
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

    @discardableResult
    private func performSaveInPlace() async -> Bool {
        guard let snapshot = beginGuardedSave(
            operation: .saveInPlace,
            displayName: wornShapeName ?? "Shape"
        ) else { return false }
        let editedParams = ShapeSliderCatalog.wearableParameters(
            from: snapshot.visualParams,
            sliders: sliders
        )
        let outcome = await commerceInventoryStore.saveEditedShape(
            editedParams: editedParams,
            saveAsNew: false,
            existingAsset: parsedExistingAsset,
            existingFetchFailed: existingFetchFailed
        )
        let finished = finishGuardedSave(snapshot)
        if case .success = outcome.result, let finished {
            savedBaseline = finished.visualParams
            unifiedState.onWearableSaved(
                slotCode: UnifiedShapeEditorPolicy.shapeTypeCode,
                saved: unifiedState.activeWearable(
                    slotCode: UnifiedShapeEditorPolicy.shapeTypeCode
                )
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
        let sanitizedName = BodyShapeEditorPolicy.sanitizeSaveAsName(rawName) ?? "Custom Shape"
        let sanitizedDesc = BodyShapeEditorPolicy.sanitizeSaveAsDescription(rawDescription)
        guard let snapshot = beginGuardedSave(
            operation: .saveAsCopy,
            displayName: sanitizedName
        ) else { return }
        let editedParams = ShapeSliderCatalog.wearableParameters(
            from: snapshot.visualParams,
            sliders: sliders
        )
        let outcome = await commerceInventoryStore.saveEditedShape(
            editedParams: editedParams,
            saveAsNew: true,
            newShapeName: sanitizedName,
            newShapeDescription: sanitizedDesc.isEmpty ? nil : sanitizedDesc,
            existingAsset: parsedExistingAsset,
            existingFetchFailed: existingFetchFailed
        )
        let finished = finishGuardedSave(snapshot)
        if case .success = outcome.result, let finished {
            savedBaseline = finished.visualParams
            existingFetchFailed = false
            unifiedState.onWearableSaved(
                slotCode: UnifiedShapeEditorPolicy.shapeTypeCode,
                saved: CanonicalWearable(
                    name: sanitizedName,
                    description: sanitizedDesc,
                    typeCode: UnifiedShapeEditorPolicy.shapeTypeCode
                )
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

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
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch state {
        case .uploading, .baking:
            ProgressView()
                .accessibilityLabel("Syncing appearance")
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.green)
                .accessibilityHidden(true)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.orange)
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
                Button("Retry") {
                    onRetry()
                }
                .buttonStyle(.borderedProminent)
                .frame(minWidth: CGFloat(SsaShapeSaveBakePolicy.minTouchTargetPt),
                       minHeight: CGFloat(SsaShapeSaveBakePolicy.minTouchTargetPt))
                .accessibilityLabel("Retry appearance sync")
                .accessibilityIdentifier("ssa_sync_retry_button")
            }

            if action == .saveAsNew || action == .retryAndSaveAsNew {
                Button("Save as New") {
                    onSaveAsNew()
                }
                .buttonStyle(.borderedProminent)
                .frame(minWidth: CGFloat(SsaShapeSaveBakePolicy.minTouchTargetPt),
                       minHeight: CGFloat(SsaShapeSaveBakePolicy.minTouchTargetPt))
                .accessibilityLabel("Save as New Shape")
                .accessibilityIdentifier("ssa_sync_save_as_new_button")
            }

            Spacer(minLength: 0)

            if !state.isActive {
                Button("Dismiss") {
                    onDismiss()
                }
                .buttonStyle(.bordered)
                .frame(minWidth: CGFloat(SsaShapeSaveBakePolicy.minTouchTargetPt),
                       minHeight: CGFloat(SsaShapeSaveBakePolicy.minTouchTargetPt))
                .accessibilityLabel("Dismiss appearance status")
                .accessibilityIdentifier("ssa_sync_dismiss_button")
            }
        }
    }
}

// MARK: - Shape Studio Sheet

struct ShapeStudioSheet: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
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

    private let sliders: [ShapeSliderSpec] = ShapeSliderCatalog.canonicalSliders
    private let categories: [String] = BodyShapeEditorPolicy.shapeCategories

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
        BodyShapeEditorPolicy.slidersForCategory(selectedCategory, in: sliders)
    }

    private var wornShape: WearableResolutionPolicy.Worn? {
        commerceInventoryStore.wornShapeEntry()
    }

    private var wornShapeName: String? {
        commerceInventoryStore.wornShapeInventoryItem()?.name ?? wornShape?.name
    }

    private var canonicalVisualParams: [UInt8] {
        WearableCodecPolicy.ensureStandardParamArray(visualParams)
    }

    private var estimatedAvatarSize: AppearanceAvatarSize {
        AppearanceWire148Policy.estimateAvatarSize(visualParams: canonicalVisualParams)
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

    private var canSaveInPlace: Bool {
        controlsEnabled && BodyShapeEditorPolicy.canSaveInPlace(
            hasUnsavedChanges: hasUnsavedChanges,
            canModifyWornShape: canModifyWornShape,
            saving: syncState.isActive
        )
    }

    private var highlightSaveAs: Bool {
        BodyShapeEditorPolicy.shouldHighlightSaveAs(
            canModifyWornShape: canModifyWornShape,
            hasUnsavedChanges: hasUnsavedChanges
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                categoryChipBar
                Divider()
                sliderListContent
                Divider()
                bottomActionBar
            }
            .linkpointScreenSurface()
            .navigationTitle(wornShapeName ?? "Shape Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") {
                        requestClose()
                    }
                    .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                           minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                    .accessibilityLabel("Close Shape Studio")
                    .accessibilityIdentifier("shape_studio_done_button")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reset") {
                        requestResetToNeutral()
                    }
                    .disabled(syncState.isActive)
                    .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                           minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                    .accessibilityLabel("Reset shape sliders to neutral")
                    .accessibilityIdentifier("shape_studio_reset_button")
                }
            }
            .task {
                await loadWornShapeAsset()
                if initialOpenSaveAs {
                    openSaveAsPrompt()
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
                "Unsaved Shape Changes",
                isPresented: $showingUnsavedPrompt,
                titleVisibility: .visible
            ) {
                if canSaveInPlace {
                    Button("Save & Continue") {
                        Task { await saveInPlaceAndResolvePendingLeave() }
                    }
                }
                Button("Discard Changes", role: .destructive) {
                    applyPendingLeaveAction()
                }
                Button("Cancel", role: .cancel) {
                    pendingLeaveAction = nil
                }
            } message: {
                Text("You have unsaved body shape edits. Save them to the grid or discard your changes?")
            }
            .sheet(isPresented: $showingSaveAsAlert) {
                saveShapeAsSheet
            }
            .interactiveDismissDisabled(hasUnsavedChanges)
            .accessibilityIdentifier("shape_studio_sheet")
        }
    }

    // MARK: - Subviews

    private var saveShapeAsSheet: some View {
        NavigationStack {
            Form {
                Section {
                    AccessibleLabeledTextField(
                        "Shape name",
                        text: $saveAsNameDraft,
                        accessibilityIdentifier: "shape_studio_save_as_name_field"
                    )
                    AccessibleLabeledTextField(
                        "Description (optional)",
                        text: $saveAsDescriptionDraft,
                        accessibilityIdentifier: "shape_studio_save_as_description_field"
                    )
                } footer: {
                    Text("Creates a new Body Part wearable in your Body Parts folder, links it to your Current Outfit, and requests an SSA bake.")
                        .linkpointFont(.footnote)
                }
            }
            .linkpointFormSurface()
            .navigationTitle("Save Shape As")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        showingSaveAsAlert = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save Copy") {
                        let rawName = saveAsNameDraft
                        let rawDesc = saveAsDescriptionDraft
                        showingSaveAsAlert = false
                        Task { await performSaveAs(rawName: rawName, rawDescription: rawDesc) }
                    }
                    .disabled(BodyShapeEditorPolicy.sanitizeSaveAsName(saveAsNameDraft) == nil)
                }
            }
        }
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

    @ViewBuilder
    private func categoryChipButton(category: String, index: Int, isSelected: Bool) -> some View {
        if isSelected {
            Button(category) {
                selectedCategoryIndex = index
            }
            .buttonStyle(.borderedProminent)
            .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                   minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
            .accessibilityLabel("\(category) sliders")
            .accessibilityAddTraits(.isSelected)
            .accessibilityIdentifier("shape_studio_cat_\(category.lowercased())")
        } else {
            Button(category) {
                selectedCategoryIndex = index
            }
            .buttonStyle(.bordered)
            .frame(minWidth: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt),
                   minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
            .accessibilityLabel("\(category) sliders")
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
                        Text("This worn shape is no-modify or permissions are unloaded. Use Save As to create an editable copy.")
                            .linkpointFont(.caption)
                            .foregroundStyle(Color.secondary)
                    } icon: {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(Color.orange)
                    }
                    .frame(minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                    .accessibilityIdentifier("shape_studio_nomodify_banner")
                }
            }

            if isLoadingAsset {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading worn Shape asset\u{2026}")
                            .linkpointFont(.subheadline)
                            .foregroundStyle(Color.secondary)
                    }
                    .frame(minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
                }
            }

            Section(header: Text("\(selectedCategory) (\(categorySliders.count))")) {
                ForEach(categorySliders, id: \.id) { spec in
                    ShapeSliderRow(
                        spec: spec,
                        value: sliderBinding(for: spec),
                        enabled: !syncState.isActive
                    )
                }
            }
        }
        .linkpointFormSurface()
    }

    private var bottomActionBar: some View {
        HStack(spacing: 12) {
            Button {
                Task { await performSaveInPlace() }
            } label: {
                Text("Save")
                    .frame(maxWidth: .infinity, minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canSaveInPlace)
            .accessibilityLabel("Save changes to worn shape")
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
                Text("Save As\u{2026}")
                    .frame(maxWidth: .infinity, minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
            }
            .buttonStyle(.borderedProminent)
            .disabled(!controlsEnabled)
            .accessibilityLabel("Save shape as a new copy")
            .accessibilityIdentifier("shape_studio_save_as_button")
        } else {
            Button {
                openSaveAsPrompt()
            } label: {
                Text("Save As\u{2026}")
                    .frame(maxWidth: .infinity, minHeight: CGFloat(BodyShapeEditorPolicy.minTouchTargetPt))
            }
            .buttonStyle(.bordered)
            .disabled(!controlsEnabled)
            .accessibilityLabel("Save shape as a new copy")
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
                visualParams[spec.paramIndex] = ShapeSliderCatalog.normalizedToByte(Double(newValue))
            }
        )
    }

    private func loadWornShapeAsset() async {
        guard let worn = wornShape,
              worn.assetId != WearablesController.nullUUID else {
            return
        }
        isLoadingAsset = true
        defer { isLoadingAsset = false }

        if let parsed = await commerceInventoryStore.fetchWornShapeAsset(assetId: worn.assetId) {
            parsedExistingAsset = parsed
            existingFetchFailed = false
            let loadedBytes = ShapeSliderCatalog.visualParams(from: parsed, sliders: sliders)
            visualParams = loadedBytes
            savedBaseline = loadedBytes
        } else {
            existingFetchFailed = true
        }
    }

    private func openSaveAsPrompt() {
        saveAsNameDraft = BodyShapeEditorPolicy.defaultSaveAsName(wornShapeName)
        saveAsDescriptionDraft = ""
        showingSaveAsAlert = true
    }

    private func requestClose() {
        if BodyShapeEditorPolicy.shouldPromptOnTabSwitch(
            currentTab: 1,
            targetTab: 0,
            bodyShapeTabIndex: 1,
            hasUnsavedChanges: hasUnsavedChanges
        ) {
            pendingLeaveAction = .switchTab(targetTab: 0)
            showingUnsavedPrompt = true
        } else {
            dismiss()
        }
    }

    private func requestResetToNeutral() {
        if hasUnsavedChanges {
            pendingLeaveAction = .resetNeutral
            showingUnsavedPrompt = true
        } else {
            visualParams = ShapeSliderCatalog.neutralVisualParams(sliders: sliders)
        }
    }

    private func applyPendingLeaveAction() {
        let action = pendingLeaveAction
        pendingLeaveAction = nil
        switch action {
        case .resetNeutral:
            visualParams = ShapeSliderCatalog.neutralVisualParams(sliders: sliders)
        case .switchTab:
            dismiss()
        case .none:
            break
        }
    }

    @discardableResult
    private func performSaveInPlace() async -> Bool {
        let editedParams = ShapeSliderCatalog.wearableParameters(
            from: visualParams,
            sliders: sliders
        )
        let outcome = await commerceInventoryStore.saveEditedShape(
            editedParams: editedParams,
            saveAsNew: false,
            existingAsset: parsedExistingAsset,
            existingFetchFailed: existingFetchFailed
        )
        if case .success = outcome.result {
            savedBaseline = visualParams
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
        let editedParams = ShapeSliderCatalog.wearableParameters(
            from: visualParams,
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
        if case .success = outcome.result {
            savedBaseline = visualParams
            existingFetchFailed = false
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

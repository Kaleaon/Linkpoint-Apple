// Linkpoint for iOS — Native SwiftUI Build Studio Inspector Sheet.
//
// Brings parity with Linkpoint-Android PR #306 using native Apple idioms:
// - Legacy Texture & PBR Material tabs with valid face selector chips (`0..<faceCount`)
// - Inline `Browse` button opening `InventoryAssetPickerSheetView`
// - Selected asset chip + collapsible `Manual UUID` entry
// - Strict UUID validation blocking malformed Legacy texture submissions
// - PBR Base Material + 4 PBR texture slot rows (picking a base material unlocks PBR overrides)
// - Transactional batch PBR commits with optimistic update & snapshot rollback on failure
// - Typed success/error status banner (`BuildStudioStatus`)

import SwiftUI

/// Identifiable target descriptor for presenting `BuildStudioSheetView` from the world viewport.
struct BuildStudioTarget: Identifiable, Equatable {
    let localId: Int64
    let objectId: UUID?
    let label: String
    let initialFaceIndex: Int
    let faceCount: Int
    let initialTextureEntry: TextureEntry?
    let initialMaterialIds: [UUID]

    var id: String { "\(localId)-\(initialFaceIndex)" }

    init(
        localId: Int64,
        objectId: UUID? = nil,
        label: String,
        initialFaceIndex: Int = -1,
        faceCount: Int = BuildStudioTextureLogic.defaultMaxFaces,
        initialTextureEntry: TextureEntry? = nil,
        initialMaterialIds: [UUID] = []
    ) {
        self.localId = localId
        self.objectId = objectId
        self.label = label
        self.initialFaceIndex = initialFaceIndex
        self.faceCount = max(faceCount, 1)
        self.initialTextureEntry = initialTextureEntry
        self.initialMaterialIds = initialMaterialIds
    }

    static func == (lhs: BuildStudioTarget, rhs: BuildStudioTarget) -> Bool {
        lhs.localId == rhs.localId
            && lhs.objectId == rhs.objectId
            && lhs.label == rhs.label
            && lhs.initialFaceIndex == rhs.initialFaceIndex
            && lhs.faceCount == rhs.faceCount
            && lhs.initialMaterialIds == rhs.initialMaterialIds
    }
}

/// Active inventory picker request inside `BuildStudioSheetView`.
private struct BuildStudioAssetPickerRequest: Identifiable {
    let id = UUID()
    let assetType: Int
    let title: String
    let onPicked: (_ assetId: UUID, _ itemName: String) -> Void
}

/// Typed error/success status banner for Build Studio.
struct BuildStudioStatusBanner: View {
    let status: BuildStudioStatus

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: status.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(status.isError ? Color.red : Color.accentColor)
                .accessibilityHidden(true)

            Text(status.message)
                .linkpointFont(.footnote)
                .foregroundStyle(status.isError ? Color.red : Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .linkpointPoliteStatus(status.message)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            status.isError ? Color.red.opacity(0.12) : Color.accentColor.opacity(0.14),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(
                    status.isError ? Color.red.opacity(0.35) : Color.accentColor.opacity(0.35),
                    lineWidth: 1
                )
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(status.isError ? "build_status_error" : "build_status_success")
    }
}

/// Immutable editable snapshot for 50-step undo/redo in `BuildStudioSheetView`.
private struct BuildStudioEditSnapshot: Equatable {
    let legacyTextureUuidText: String
    let repeatU: String
    let repeatV: String
    let offsetU: Float
    let offsetV: Float
    let rotationDegrees: Float
    let glow: Float
    let fullbright: Bool
    let baseMaterialUuidText: String
}

/// Native SwiftUI Build Studio inspector sheet for Legacy Texture & glTF PBR Material editing.
struct BuildStudioSheetView: View {
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    let target: BuildStudioTarget
    var onApplyLegacyTexture: ((_ localId: Int64, _ faceIndex: Int, _ textureEntry: TextureEntry) -> Bool)?
    var onCommitPbrBatch: ((_ objectId: UUID?, _ sides: [Int], _ nextState: BuildStudioPbrEditorState) async throws -> Bool)?

    @State private var selectedMode: BuildStudioTextureMode = .legacy
    @State private var selectedFaceIndex: Int
    @State private var status: BuildStudioStatus?
    @State private var activeAssetPicker: BuildStudioAssetPickerRequest?

    // Legacy Texture state
    @State private var legacyTextureUuidText: String
    @State private var pickedLegacyTextureName: String?
    @State private var showLegacyManualUuid = false
    @State private var legacyTextureUuidError: String?
    @State private var repeatU: String
    @State private var repeatV: String
    @State private var offsetU: Float
    @State private var offsetV: Float
    @State private var rotationDegrees: Float
    @State private var glow: Float
    @State private var fullbright: Bool

    // PBR Material state
    @State private var pbrEditorState: BuildStudioPbrEditorState
    @State private var baseMaterialUuidText: String
    @State private var pickedBaseMaterialName: String?
    @State private var showBaseManualUuid = false
    @State private var baseMaterialUuidError: String?
    @State private var pbrCommitInFlight = false
    @State private var pbrSlotNames: [PbrTextureSlot: String] = [:]
    @State private var expandedPbrSlotManualUuid: Set<PbrTextureSlot> = []
    @State private var pbrSlotManualUuidDrafts: [PbrTextureSlot: String] = [:]
    @State private var pbrSlotErrors: [PbrTextureSlot: String] = [:]
    @State private var editHistory = EditHistoryStack<BuildStudioEditSnapshot>()
    @State private var isRestoringHistory = false

    init(
        target: BuildStudioTarget,
        onApplyLegacyTexture: ((_ localId: Int64, _ faceIndex: Int, _ textureEntry: TextureEntry) -> Bool)? = nil,
        onCommitPbrBatch: ((_ objectId: UUID?, _ sides: [Int], _ nextState: BuildStudioPbrEditorState) async throws -> Bool)? = nil
    ) {
        self.target = target
        self.onApplyLegacyTexture = onApplyLegacyTexture
        self.onCommitPbrBatch = onCommitPbrBatch

        let clampedInitialFace = target.initialFaceIndex >= target.faceCount ? -1 : target.initialFaceIndex
        _selectedFaceIndex = State(initialValue: clampedInitialFace)

        let baseTextureEntry = target.initialTextureEntry ?? Self.defaultTextureEntry()
        let initialFace = clampedInitialFace < 0
            ? baseTextureEntry.defaultFace
            : baseTextureEntry.face(clampedInitialFace)

        _legacyTextureUuidText = State(initialValue: initialFace.textureId.uuidString.lowercased())
        _repeatU = State(initialValue: String(format: "%.2f", initialFace.repeatU))
        _repeatV = State(initialValue: String(format: "%.2f", initialFace.repeatV))
        _offsetU = State(initialValue: initialFace.offsetU)
        _offsetV = State(initialValue: initialFace.offsetV)
        _rotationDegrees = State(initialValue: BuildStudioTextureLogic.radiansToDegrees(initialFace.rotation))
        _glow = State(initialValue: initialFace.glow)
        _fullbright = State(initialValue: initialFace.fullbright)

        let inspectionFace = BuildStudioTextureLogic.resolveInspectionFaceIndex(
            faceIndex: clampedInitialFace,
            materialIds: target.initialMaterialIds,
            faceCount: target.faceCount
        )
        let initialBaseMaterial = BuildStudioTextureLogic.resolveFaceMaterialId(
            materialIds: target.initialMaterialIds,
            faceIndex: inspectionFace
        )
        _pbrEditorState = State(initialValue: BuildStudioPbrEditorState(baseMaterialId: initialBaseMaterial))
        _baseMaterialUuidText = State(initialValue: initialBaseMaterial?.uuidString.lowercased() ?? "")
    }

    private var minTouchTarget: CGFloat {
        CGFloat(BuildStudioAssetPickerPolicy.minTouchTarget)
    }

    private var resolvedFaceCount: Int {
        max(target.faceCount, 1)
    }

    private var snapshot: InventorySnapshot {
        commerceInventoryStore.inventorySnapshot
    }

    private var hasModifyMaterialCapability: Bool {
        BuildStudioTextureLogic.hasModifyMaterialCapability(commerceInventoryStore.capabilities)
    }

    private var pbrControlsEnabled: Bool {
        BuildStudioTextureLogic.canCommitPbrEdit(
            state: pbrEditorState,
            hasModifyCapability: hasModifyMaterialCapability,
            commitInFlight: pbrCommitInFlight
        )
    }

    private var currentEditSnapshot: BuildStudioEditSnapshot {
        BuildStudioEditSnapshot(
            legacyTextureUuidText: legacyTextureUuidText,
            repeatU: repeatU,
            repeatV: repeatV,
            offsetU: offsetU,
            offsetV: offsetV,
            rotationDegrees: rotationDegrees,
            glow: glow,
            fullbright: fullbright,
            baseMaterialUuidText: baseMaterialUuidText
        )
    }

    private func recordCurrentSnapshot() {
        guard !isRestoringHistory else { return }
        editHistory.push(currentEditSnapshot)
    }

    private func applyEditSnapshot(_ snapshot: BuildStudioEditSnapshot) {
        isRestoringHistory = true
        legacyTextureUuidText = snapshot.legacyTextureUuidText
        repeatU = snapshot.repeatU
        repeatV = snapshot.repeatV
        offsetU = snapshot.offsetU
        offsetV = snapshot.offsetV
        rotationDegrees = snapshot.rotationDegrees
        glow = snapshot.glow
        fullbright = snapshot.fullbright
        baseMaterialUuidText = snapshot.baseMaterialUuidText
        isRestoringHistory = false
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                faceSelectorSection

                Picker(L10n.Shell.Ui.textureMode.key, selection: $selectedMode) {
                    ForEach(BuildStudioTextureMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("build_texture_mode_picker")

                switch selectedMode {
                case .legacy:
                    legacyTextureSection
                case .pbr:
                    pbrMaterialSection
                }

                if let status {
                    BuildStudioStatusBanner(status: status)
                }
            }
            .padding(16)
        }
        .linkpointSheetChrome(
            title: "Build Studio · \(target.label)",
            dismissLabel: "Done",
            dismissPlacement: .confirmationAction
        )
        .toolbar {
            ToolbarItemGroup(placement: .cancellationAction) {
                Button {
                    if let restored = editHistory.undo() {
                        applyEditSnapshot(restored)
                    }
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                }
                .disabled(!editHistory.canUndo)
                .accessibilityLabel("Undo")
                .accessibilityValue("\(editHistory.undoCount) steps available")
                .accessibilityIdentifier("build_studio_undo_button")

                Button {
                    if let restored = editHistory.redo() {
                        applyEditSnapshot(restored)
                    }
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                }
                .disabled(!editHistory.canRedo)
                .accessibilityLabel("Redo")
                .accessibilityValue("\(editHistory.redoCount) steps available")
                .accessibilityIdentifier("build_studio_redo_button")
            }
        }
        .linkpointScreenSurface()
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("build_studio_sheet")
        .onAppear {
            if editHistory.isEmpty {
                editHistory.push(currentEditSnapshot)
            }
        }
        .onChange(of: currentEditSnapshot) { _, _ in
            recordCurrentSnapshot()
        }
        .onChange(of: selectedFaceIndex) { _, newFace in
            syncFieldsForSelectedFace(newFace)
            editHistory.clear()
            editHistory.push(currentEditSnapshot)
        }
        .sheet(item: $activeAssetPicker) { request in
            InventoryAssetPickerSheetView(
                assetType: request.assetType,
                title: request.title,
                onSelect: { assetId, itemName in
                    request.onPicked(assetId, itemName)
                },
                onDismiss: {
                    activeAssetPicker = nil
                }
            )
            .environment(commerceInventoryStore)
        }
    }

    // MARK: - Target Face Selector

    private var faceSelectorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(LocalizedStringKey("build.pbr.target_face"))
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)
                Spacer(minLength: 0)
                Text(BuildStudioTextureLogic.formatTargetFaceLabel(
                    faceIndex: selectedFaceIndex,
                    faceCount: resolvedFaceCount
                ))
                .linkpointFont(.caption)
                .foregroundStyle(Color.accentColor)
                .accessibilityIdentifier("build_target_face_summary")
            }

            WrappingFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                faceChip(
                    label: "All Faces",
                    voiceOverLabel: "All Faces, \(resolvedFaceCount) \(resolvedFaceCount == 1 ? "face" : "faces")",
                    isSelected: selectedFaceIndex < 0,
                    identifier: "build_face_all"
                ) {
                    selectedFaceIndex = -1
                }

                ForEach(0 ..< resolvedFaceCount, id: \.self) { face in
                    faceChip(
                        label: "F\(face)",
                        voiceOverLabel: "Face \(face)",
                        isSelected: selectedFaceIndex == face,
                        identifier: "build_face_\(face)"
                    ) {
                        selectedFaceIndex = face
                    }
                }
            }
        }
    }

    private func faceChip(
        label: String,
        voiceOverLabel: String,
        isSelected: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(label)
                .linkpointFont(.subheadline)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .padding(.horizontal, 12)
                .frame(
                    minWidth: minTouchTarget,
                    minHeight: minTouchTarget
                )
                .background(
                    isSelected ? Color.accentColor : Color.primary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 10)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(voiceOverLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Legacy Texture Tab

    private var legacyTextureSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            assetSelectorCard(
                icon: "photo",
                displayName: resolvedLegacyTextureDisplayName,
                uuidText: $legacyTextureUuidText,
                manualExpanded: $showLegacyManualUuid,
                errorText: legacyTextureUuidError,
                cardIdentifier: "build_legacy_texture_card",
                nameIdentifier: "build_legacy_tex_name",
                browseIdentifier: "build_legacy_tex_browse",
                toggleIdentifier: "build_legacy_manual_uuid_toggle",
                fieldIdentifier: "build_legacy_tex_uuid",
                fieldLabel: "Texture UUID",
                onUuidEdited: {
                    pickedLegacyTextureName = nil
                    legacyTextureUuidError = nil
                },
                onBrowse: {
                    activeAssetPicker = BuildStudioAssetPickerRequest(
                        assetType: InventoryAssetPickerLogic.assetTexture,
                        title: "Select Texture",
                        onPicked: { assetId, itemName in
                            legacyTextureUuidText = assetId.uuidString.lowercased()
                            pickedLegacyTextureName = itemName
                            legacyTextureUuidError = nil
                        }
                    )
                }
            )

            HStack(alignment: .bottom, spacing: 8) {
                AccessibleLabeledTextField(
                    "Repeat U",
                    text: $repeatU,
                    prompt: "1.00",
                    accessibilityIdentifier: "build_legacy_repeat_u"
                )
                .textFieldStyle(.roundedBorder)
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #endif

                AccessibleLabeledTextField(
                    "Repeat V",
                    text: $repeatV,
                    prompt: "1.00",
                    accessibilityIdentifier: "build_legacy_repeat_v"
                )
                .textFieldStyle(.roundedBorder)
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #endif

                Button(L10n.Shell.Ui.blank.key) {
                    legacyTextureUuidText = TextureEntry.blankId.uuidString.lowercased()
                    pickedLegacyTextureName = "Blank Texture"
                    legacyTextureUuidError = nil
                }
                .buttonStyle(.bordered)
                .frame(minHeight: minTouchTarget)
                .accessibilityIdentifier("build_legacy_blank_button")
            }

            sliderRow(title: "Offset U", value: $offsetU, range: -1 ... 1, format: "%.2f")
            sliderRow(title: "Offset V", value: $offsetV, range: -1 ... 1, format: "%.2f")
            sliderRow(title: "Rotation", value: $rotationDegrees, range: 0 ... 360, format: "%.0f°")
            sliderRow(title: "Glow", value: $glow, range: 0 ... 1, format: "%.2f")

            AccessibleSwitchRow(
                title: L10n.Shell.Ui.fullbright.localized(in: locale),
                isOn: $fullbright,
                accessibilityIdentifier: "build_legacy_fullbright"
            )

            Button {
                applyLegacyTexture()
            } label: {
                Text(LocalizedStringKey("world_build_studio_apply_texture_color"))
                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("build_apply_texture")
        }
    }

    private var resolvedLegacyTextureDisplayName: String {
        if let pickedLegacyTextureName, !pickedLegacyTextureName.isEmpty {
            return pickedLegacyTextureName
        }
        if let resolved = InventoryAssetPickerLogic.resolveDisplayName(
            in: snapshot,
            assetId: BuildStudioTextureLogic.parseRequiredUuid(legacyTextureUuidText)
        ) {
            return resolved
        }
        let trimmed = legacyTextureUuidText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "No asset selected" : "Custom UUID"
    }

    private func applyLegacyTexture() {
        switch BuildStudioTextureLogic.validateLegacyTextureUuid(legacyTextureUuidText) {
        case .failure(let errorStatus):
            legacyTextureUuidError = BuildStudioTextureLogic.invalidUuidGuidance
            showLegacyManualUuid = true
            status = errorStatus
            return
        case .success(let parsedUuid):
            legacyTextureUuidError = nil
            let baseEntry = target.initialTextureEntry ?? Self.defaultTextureEntry()
            let currentFace = selectedFaceIndex < 0
                ? baseEntry.defaultFace
                : baseEntry.face(selectedFaceIndex)

            let updatedFace = FaceAppearance(
                textureId: parsedUuid,
                color: currentFace.color,
                repeatU: Float(repeatU) ?? currentFace.repeatU,
                repeatV: Float(repeatV) ?? currentFace.repeatV,
                glow: glow,
                offsetU: offsetU,
                offsetV: offsetV,
                rotation: BuildStudioTextureLogic.degreesToRadians(rotationDegrees),
                fullbright: fullbright,
                bump: currentFace.bump,
                shiny: currentFace.shiny,
                hasMedia: currentFace.hasMedia,
                texGen: currentFace.texGen
            )

            let updatedEntry: TextureEntry
            if selectedFaceIndex < 0 {
                updatedEntry = TextureEntry(defaultFace: updatedFace, faces: [:])
            } else {
                var faces: [Int: FaceAppearance] = [:]
                for existing in baseEntry.explicitFaces {
                    faces[existing] = baseEntry.face(existing)
                }
                faces[selectedFaceIndex] = updatedFace
                updatedEntry = TextureEntry(defaultFace: baseEntry.defaultFace, faces: faces)
            }

            let dispatched: Bool
            if let onApplyLegacyTexture {
                dispatched = onApplyLegacyTexture(target.localId, selectedFaceIndex, updatedEntry)
            } else {
                dispatched = commerceInventoryStore.applyLegacyObjectTexture(
                    localId: target.localId,
                    faceIndex: selectedFaceIndex,
                    textureEntry: updatedEntry
                )
            }

            if dispatched {
                status = BuildStudioStatus(message: "Updated texture & appearance", isError: false)
            } else {
                status = BuildStudioStatus(
                    message: "Legacy texture update requires an active simulator session.",
                    isError: true
                )
            }
        }
    }

    // MARK: - PBR Material Tab

    private var pbrMaterialSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(LocalizedStringKey("build.pbr.section_title"))
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)
                Spacer(minLength: 0)
                Text(pbrEditorState.faceState.label)
                    .linkpointFont(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                    .accessibilityIdentifier("build_pbr_state_badge")
            }

            if !hasModifyMaterialCapability {
                BuildStudioStatusBanner(
                    status: BuildStudioStatus(
                        message: BuildStudioTextureLogic.capabilityUnavailableMessage,
                        isError: true
                    )
                )
            }

            // Base Material picker card
            VStack(alignment: .leading, spacing: 8) {
                assetSelectorCard(
                    icon: "square.3.layers.3d",
                    displayName: resolvedBaseMaterialDisplayName,
                    uuidText: $baseMaterialUuidText,
                    manualExpanded: $showBaseManualUuid,
                    errorText: baseMaterialUuidError,
                    cardIdentifier: "build_pbr_base_card",
                    nameIdentifier: "build_pbr_base_name",
                    browseIdentifier: "build_pbr_base_browse",
                    toggleIdentifier: "build_pbr_base_manual_uuid_toggle",
                    fieldIdentifier: "build_pbr_base_uuid",
                    fieldLabel: "Base Material UUID",
                    onUuidEdited: {
                        pickedBaseMaterialName = nil
                        baseMaterialUuidError = nil
                    },
                    onBrowse: {
                        activeAssetPicker = BuildStudioAssetPickerRequest(
                            assetType: InventoryAssetPickerLogic.assetMaterial,
                            title: "Select PBR Material",
                            onPicked: { assetId, itemName in
                                baseMaterialUuidText = assetId.uuidString.lowercased()
                                pickedBaseMaterialName = itemName
                                baseMaterialUuidError = nil
                                // Picking a base material immediately applies & unlocks PBR overrides.
                                commitPbrEdit(.setBaseMaterial(assetId))
                            }
                        )
                    }
                )

                if showBaseManualUuid {
                    Button {
                        guard let parsed = BuildStudioTextureLogic.parseRequiredUuid(baseMaterialUuidText) else {
                            baseMaterialUuidError = BuildStudioTextureLogic.invalidUuidGuidance
                            status = BuildStudioStatus(
                                message: "Invalid Base Material UUID. \(BuildStudioTextureLogic.invalidUuidGuidance)",
                                isError: true
                            )
                            return
                        }
                        baseMaterialUuidError = nil
                        commitPbrEdit(.setBaseMaterial(parsed))
                    } label: {
                        Text(LocalizedStringKey("build.pbr.apply_base_material"))
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!hasModifyMaterialCapability || pbrCommitInFlight)
                    .accessibilityIdentifier("build_pbr_apply_base")
                }
            }

            if !pbrEditorState.hasBaseMaterial {
                Text(LocalizedStringKey("build.pbr.select_base_hint"))
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("build_pbr_apply_base_prompt")
            }

            // PBR scalar overrides
            VStack(alignment: .leading, spacing: 10) {
                pbrSliderRow(
                    title: "Metallic",
                    value: Binding(
                        get: { pbrEditorState.metallicFactor },
                        set: { pbrEditorState.metallicFactor = $0 }
                    ),
                    onCommit: { commitPbrEdit(.setMetallic(pbrEditorState.metallicFactor)) },
                    identifier: "build_pbr_metallic_slider"
                )
                pbrSliderRow(
                    title: "Roughness",
                    value: Binding(
                        get: { pbrEditorState.roughnessFactor },
                        set: { pbrEditorState.roughnessFactor = $0 }
                    ),
                    onCommit: { commitPbrEdit(.setRoughness(pbrEditorState.roughnessFactor)) },
                    identifier: "build_pbr_roughness_slider"
                )
                pbrSliderRow(
                    title: "Alpha",
                    value: Binding(
                        get: { pbrEditorState.alpha },
                        set: { pbrEditorState.alpha = $0 }
                    ),
                    onCommit: { commitPbrEdit(.setAlpha(pbrEditorState.alpha)) },
                    identifier: "build_pbr_alpha_slider"
                )
            }
            .disabled(!pbrControlsEnabled)
            .opacity(pbrControlsEnabled ? 1.0 : 0.55)

            // 4 PBR Texture Slot rows
            VStack(alignment: .leading, spacing: 10) {
                Text(LocalizedStringKey("build.pbr.texture_slots"))
                    .linkpointFont(.headline)
                    .linkpointHeading(.h3)

                ForEach(PbrTextureSlot.allCases) { slot in
                    pbrTextureSlotRow(for: slot)
                }
            }
            .disabled(!pbrControlsEnabled)
            .opacity(pbrControlsEnabled ? 1.0 : 0.55)
        }
    }

    private var resolvedBaseMaterialDisplayName: String {
        if let pickedBaseMaterialName, !pickedBaseMaterialName.isEmpty {
            return pickedBaseMaterialName
        }
        if let resolved = InventoryAssetPickerLogic.resolveDisplayName(
            in: snapshot,
            assetId: pbrEditorState.baseMaterialId ?? BuildStudioTextureLogic.parseRequiredUuid(baseMaterialUuidText)
        ) {
            return resolved
        }
        let trimmed = baseMaterialUuidText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "No base material" : "Custom UUID"
    }

    private func pbrTextureSlotRow(for slot: PbrTextureSlot) -> some View {
        let currentAssetId = pbrEditorState.textureId(for: slot)
        let displayName = pbrSlotNames[slot]
            ?? InventoryAssetPickerLogic.resolveDisplayName(in: snapshot, assetId: currentAssetId)
            ?? (currentAssetId == nil ? "None" : "Custom UUID")
        let isExpanded = expandedPbrSlotManualUuid.contains(slot)
        let draftBinding = Binding<String>(
            get: { pbrSlotManualUuidDrafts[slot] ?? currentAssetId?.uuidString.lowercased() ?? "" },
            set: {
                pbrSlotManualUuidDrafts[slot] = $0
                pbrSlotErrors[slot] = nil
            }
        )

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: slot.systemImage)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(slot.label)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.primary)
                    Text(displayName)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("\(slot.accessibilityIdentifier)_name")
                }

                Spacer(minLength: 0)

                if currentAssetId != nil {
                    Button {
                        pbrSlotNames[slot] = nil
                        pbrSlotManualUuidDrafts[slot] = ""
                        commitPbrEdit(.setTexture(slot: slot, assetId: nil))
                    } label: {
                        Image(systemName: "trash")
                            .frame(
                                minWidth: minTouchTarget,
                                minHeight: minTouchTarget
                            )
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.Ui.clearTexture.formatted(in: locale, ["v1": "\(slot.label)"]))
                    .accessibilityIdentifier("\(slot.accessibilityIdentifier)_clear")
                }

                Button(L10n.Shell.Ui.browse.key) {
                    activeAssetPicker = BuildStudioAssetPickerRequest(
                        assetType: InventoryAssetPickerLogic.assetTexture,
                        title: "Select \(slot.label) Texture",
                        onPicked: { assetId, itemName in
                            pbrSlotNames[slot] = itemName
                            pbrSlotManualUuidDrafts[slot] = assetId.uuidString.lowercased()
                            pbrSlotErrors[slot] = nil
                            commitPbrEdit(.setTexture(slot: slot, assetId: assetId))
                        }
                    )
                }
                .buttonStyle(.bordered)
                .frame(minHeight: minTouchTarget)
                .accessibilityLabel(L10n.Shell.Ui.browseTexture.formatted(in: locale, ["v1": "\(slot.label)"]))
                .accessibilityIdentifier("\(slot.accessibilityIdentifier)_browse")
            }

            Button {
                if isExpanded {
                    expandedPbrSlotManualUuid.remove(slot)
                } else {
                    expandedPbrSlotManualUuid.insert(slot)
                }
            } label: {
                Label(
                    isExpanded ? "Hide UUID" : "Manual UUID",
                    systemImage: isExpanded ? "chevron.up" : "chevron.down"
                )
                .linkpointFont(.caption)
                .linkpointTouchTarget()
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
            .accessibilityIdentifier("\(slot.accessibilityIdentifier)_manual_toggle")

            if isExpanded || pbrSlotErrors[slot] != nil {
                HStack(alignment: .bottom, spacing: 8) {
                    AccessibleLabeledTextField(
                        "\(slot.label) Texture UUID",
                        text: draftBinding,
                        accessibilityIdentifier: "\(slot.accessibilityIdentifier)_uuid"
                    )
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled(true)
                    #if os(iOS)
                        .textInputAutocapitalization(.never)
                    #endif

                    Button(L10n.Shell.Ao.set.key) {
                        let raw = draftBinding.wrappedValue
                        guard let parsed = BuildStudioTextureLogic.parseRequiredUuid(raw) else {
                            pbrSlotErrors[slot] = BuildStudioTextureLogic.invalidUuidGuidance
                            status = BuildStudioStatus(
                                message: "Invalid \(slot.label) UUID. \(BuildStudioTextureLogic.invalidUuidGuidance)",
                                isError: true
                            )
                            return
                        }
                        pbrSlotNames[slot] = nil
                        pbrSlotErrors[slot] = nil
                        commitPbrEdit(.setTexture(slot: slot, assetId: parsed))
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: minTouchTarget)
                    .accessibilityIdentifier("\(slot.accessibilityIdentifier)_apply")
                }

                if let slotError = pbrSlotErrors[slot] {
                    Text(slotError)
                        .linkpointFont(.caption)
                        .foregroundStyle(Color.red)
                }
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier(slot.accessibilityIdentifier)
    }

    private func commitPbrEdit(_ edit: BuildStudioPbrEdit) {
        let faceIndex = selectedFaceIndex
        let faceCount = resolvedFaceCount
        let hasCap = hasModifyMaterialCapability
        let alreadyInFlight = pbrCommitInFlight

        Task { @MainActor in
            if !alreadyInFlight {
                pbrCommitInFlight = true
            }
            defer {
                if !alreadyInFlight {
                    pbrCommitInFlight = false
                }
            }

            let result = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
                currentState: pbrEditorState,
                edit: edit,
                faceIndex: faceIndex,
                faceCount: faceCount,
                hasModifyCapability: hasCap,
                commitInFlight: alreadyInFlight,
                onOptimisticUpdate: { optimisticState in
                    pbrEditorState = optimisticState
                },
                commitBatch: { sides, nextState in
                    if let onCommitPbrBatch {
                        return try await onCommitPbrBatch(target.objectId, sides, nextState)
                    }
                    return try await commerceInventoryStore.commitPbrMaterialBatch(
                        objectId: target.objectId,
                        localId: target.localId,
                        sides: sides,
                        nextState: nextState
                    )
                }
            )
            pbrEditorState = result.state
            status = result.status
        }
    }

    // MARK: - Shared Reusable Subviews

    private func assetSelectorCard(
        icon: String,
        displayName: String,
        uuidText: Binding<String>,
        manualExpanded: Binding<Bool>,
        errorText: String?,
        cardIdentifier: String,
        nameIdentifier: String,
        browseIdentifier: String,
        toggleIdentifier: String,
        fieldIdentifier: String,
        fieldLabel: String,
        onUuidEdited: @escaping () -> Void,
        onBrowse: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(displayName)
                        .linkpointFont(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                        .accessibilityIdentifier(nameIdentifier)

                    Button {
                        manualExpanded.wrappedValue.toggle()
                    } label: {
                        Label(
                            manualExpanded.wrappedValue ? "Hide UUID" : "Manual UUID",
                            systemImage: manualExpanded.wrappedValue ? "chevron.up" : "chevron.down"
                        )
                        .linkpointFont(.caption)
                        .linkpointTouchTarget()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier(toggleIdentifier)
                }

                Spacer(minLength: 0)

                Button(L10n.Shell.Ui.browse.key, action: onBrowse)
                    .buttonStyle(.bordered)
                    .frame(minHeight: minTouchTarget)
                    .accessibilityIdentifier(browseIdentifier)
            }

            if manualExpanded.wrappedValue || errorText != nil {
                AccessibleLabeledTextField(
                    fieldLabel,
                    text: Binding(
                        get: { uuidText.wrappedValue },
                        set: {
                            uuidText.wrappedValue = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                            onUuidEdited()
                        }
                    ),
                    accessibilityIdentifier: fieldIdentifier
                )
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled(true)
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif

                let errorDecision = ThemedTextFieldErrorPolicy.decide(
                    isError: errorText != nil,
                    errorMessage: errorText,
                    hasCallerSupportingText: false
                )
                if let resolvedError = errorDecision.defaultSupportingText {
                    HStack(spacing: 4) {
                        if errorDecision.showsErrorIcon {
                            Image(systemName: ThemedTextFieldErrorPolicy.errorIconSystemName)
                                .foregroundStyle(Color.red)
                                .accessibilityHidden(true)
                        }
                        Text(resolvedError)
                            .linkpointFont(.caption)
                            .foregroundStyle(Color.red)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(errorDecision.accessibilityErrorValue ?? resolvedError)
                    .accessibilityIdentifier("\(fieldIdentifier)_error")
                }
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier(cardIdentifier)
    }

    private func sliderRow(
        title: String,
        value: Binding<Float>,
        range: ClosedRange<Float>,
        format: String
    ) -> some View {
        AccessibleLabeledSlider(
            label: title,
            value: value,
            range: range,
            formatValue: { String(format: format, $0) }
        )
    }

    private func pbrSliderRow(
        title: String,
        value: Binding<Float>,
        onCommit: @escaping () -> Void,
        identifier: String
    ) -> some View {
        AccessibleLabeledSlider(
            label: title,
            value: value,
            range: 0 ... 1,
            accessibilityIdentifier: identifier,
            onEditingChanged: { editing in
                if !editing {
                    onCommit()
                }
            },
            formatValue: { AccessibleControlsDefaults.formatDecimal(Double($0), places: 2) }
        )
    }

    private func syncFieldsForSelectedFace(_ faceIndex: Int) {
        let baseEntry = target.initialTextureEntry ?? Self.defaultTextureEntry()
        let face = faceIndex < 0 ? baseEntry.defaultFace : baseEntry.face(faceIndex)
        legacyTextureUuidText = face.textureId.uuidString.lowercased()
        pickedLegacyTextureName = nil
        legacyTextureUuidError = nil
        repeatU = String(format: "%.2f", face.repeatU)
        repeatV = String(format: "%.2f", face.repeatV)
        offsetU = face.offsetU
        offsetV = face.offsetV
        rotationDegrees = BuildStudioTextureLogic.radiansToDegrees(face.rotation)
        glow = face.glow
        fullbright = face.fullbright

        let inspectionFace = BuildStudioTextureLogic.resolveInspectionFaceIndex(
            faceIndex: faceIndex,
            materialIds: target.initialMaterialIds,
            faceCount: resolvedFaceCount
        )
        let baseId = BuildStudioTextureLogic.resolveFaceMaterialId(
            materialIds: target.initialMaterialIds,
            faceIndex: inspectionFace
        )
        pbrEditorState = BuildStudioPbrEditorState(baseMaterialId: baseId)
        baseMaterialUuidText = baseId?.uuidString.lowercased() ?? ""
        pickedBaseMaterialName = nil
        baseMaterialUuidError = nil
    }

    private static func defaultTextureEntry() -> TextureEntry {
        TextureEntry(
            defaultFace: FaceAppearance(
                textureId: TextureEntry.blankId,
                color: [1, 1, 1, 1],
                repeatU: 1,
                repeatV: 1,
                glow: 0,
                offsetU: 0,
                offsetV: 0,
                rotation: 0,
                fullbright: false,
                bump: 0,
                shiny: 0,
                hasMedia: false,
                texGen: 0
            )
        )
    }
}

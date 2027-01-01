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
import UniformTypeIdentifiers

/// Identifiable target descriptor for presenting `BuildStudioSheetView` from the world viewport.
struct BuildStudioTarget: Identifiable, Equatable {
    let localId: Int64
    let objectId: UUID?
    let label: String
    let initialFaceIndex: Int
    let faceCount: Int
    let initialTextureEntry: TextureEntry?
    let initialMaterialIds: [UUID]
    let initialTab: BuildStudioTab
    let initialTransform: BuildStudioObjectTransform
    let initialFlags: BuildStudioObjectFlags
    let initialShape: BuildStudioPrimShapeDraft
    let initialFeatures: BuildStudioFeaturesDraft
    let selectedLocalIds: [Int64]
    let editLinked: Bool
    let linksetParts: [WorldLinksetPart]
    let permissions: BuildStudioPermissions
    let initialGeneral: BuildStudioGeneralDraft?
    let coordinateSpace: BuildStudioCoordinateSpace
    let attachmentPointName: String?

    var isAttachmentMode: Bool { coordinateSpace == .attachmentLocal }

    var id: String { "\(localId)-\(initialFaceIndex)-\(initialTab.rawValue)-\(coordinateSpace.rawValue)" }

    init(
        localId: Int64,
        objectId: UUID? = nil,
        label: String,
        initialFaceIndex: Int = -1,
        faceCount: Int = BuildStudioTextureLogic.defaultMaxFaces,
        initialTextureEntry: TextureEntry? = nil,
        initialMaterialIds: [UUID] = [],
        initialTab: BuildStudioTab? = nil,
        initialTransform: BuildStudioObjectTransform = BuildStudioObjectTransform(),
        initialFlags: BuildStudioObjectFlags = BuildStudioObjectFlags(),
        initialShape: BuildStudioPrimShapeDraft = BuildStudioPrimShapeDraft(),
        initialFeatures: BuildStudioFeaturesDraft = BuildStudioFeaturesDraft(),
        selectedLocalIds: [Int64] = [],
        editLinked: Bool = false,
        linksetParts: [WorldLinksetPart] = [],
        permissions: BuildStudioPermissions = BuildStudioPermissions(),
        initialGeneral: BuildStudioGeneralDraft? = nil,
        coordinateSpace: BuildStudioCoordinateSpace? = nil,
        attachmentPointName: String? = nil
    ) {
        let resolvedSpace = coordinateSpace ?? initialTransform.coordinateSpace
        self.localId = localId
        self.objectId = objectId
        self.label = label
        self.initialFaceIndex = initialFaceIndex
        self.faceCount = max(faceCount, 1)
        self.initialTextureEntry = initialTextureEntry
        self.initialMaterialIds = initialMaterialIds
        self.initialTab = initialTab ?? (localId > 0 ? .texture : .create)
        self.initialTransform = BuildStudioObjectTransform(
            position: initialTransform.position,
            rotationDegrees: initialTransform.rotationDegrees,
            scale: initialTransform.scale,
            coordinateSpace: resolvedSpace
        )
        self.initialFlags = initialFlags
        self.initialShape = initialShape
        self.initialFeatures = initialFeatures.clamped()
        self.selectedLocalIds = selectedLocalIds.isEmpty && localId > 0 ? [localId] : selectedLocalIds
        self.editLinked = editLinked
        self.linksetParts = linksetParts
        self.permissions = permissions
        self.initialGeneral = initialGeneral
        self.coordinateSpace = resolvedSpace
        self.attachmentPointName = attachmentPointName
    }

    static func == (lhs: BuildStudioTarget, rhs: BuildStudioTarget) -> Bool {
        lhs.localId == rhs.localId
            && lhs.objectId == rhs.objectId
            && lhs.label == rhs.label
            && lhs.initialFaceIndex == rhs.initialFaceIndex
            && lhs.faceCount == rhs.faceCount
            && lhs.initialMaterialIds == rhs.initialMaterialIds
            && lhs.initialTab == rhs.initialTab
            && lhs.initialFeatures == rhs.initialFeatures
            && lhs.selectedLocalIds == rhs.selectedLocalIds
            && lhs.editLinked == rhs.editLinked
            && lhs.linksetParts == rhs.linksetParts
            && lhs.coordinateSpace == rhs.coordinateSpace
            && lhs.attachmentPointName == rhs.attachmentPointName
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
    @Environment(\.linkpointTheme) private var theme
    let status: BuildStudioStatus

    var body: some View {
        HStack(spacing: theme.spacing(.regular)) {
            Image(systemName: status.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(status.isError ? theme.scheme.error.color : Color.accentColor)
                .accessibilityHidden(true)

            Text(status.message)
                .linkpointFont(.footnote)
                .foregroundStyle(status.isError ? theme.scheme.error.color : Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .linkpointPoliteStatus(status.message)
        }
        .linkpointPadding(.horizontal, .regular)
        .linkpointPadding(.vertical, .regular)
        .background(
            status.isError ? theme.scheme.error.color.opacity(0.12) : Color.accentColor.opacity(0.14),
            in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
        )
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                .stroke(
                    status.isError ? theme.scheme.error.color.opacity(0.35) : Color.accentColor.opacity(0.35),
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
    let legacyFaceColor: BuildStudioLegacyFaceColor
    let repeatU: String
    let repeatV: String
    let offsetU: Float
    let offsetV: Float
    let rotationDegrees: Float
    let glow: Float
    let fullbright: Bool
    let texGenRaw: Int
    let shiny: BuildStudioLegacyShiny
    let bumpRaw: Int
    let baseMaterialUuidText: String
}

/// Reusable Grid & Ruler Options popover view shared by the 3D gizmo toolbar and Build Studio.
struct BuildStudioGridOptionsView: View {
    @Environment(\.locale) private var locale

    @Binding var snap: WorldGizmoSnapConfig
    let selectedLocalId: Int64?

    private var minTouchTarget: CGFloat {
        CGFloat(BuildStudioAssetPickerPolicy.minTouchTarget)
    }

    private func rulerModeTitle(_ mode: WorldGizmoRulerMode) -> String {
        switch mode {
        case .world: return L10n.Shell.BuildStudio.rulerWorld.localized(in: locale)
        case .local: return L10n.Shell.BuildStudio.rulerLocal.localized(in: locale)
        case .reference: return L10n.Shell.BuildStudio.rulerReference.localized(in: locale)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(L10n.Shell.BuildStudio.gridOptions.key)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)

                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.Shell.BuildStudio.rulerMode.key)
                        .linkpointFont(.caption, weight: .semibold)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 6) {
                        ForEach(WorldGizmoRulerMode.allCases) { mode in
                            let selected = snap.rulerMode == mode
                            Button {
                                snap.rulerMode = mode
                            } label: {
                                Text(rulerModeTitle(mode))
                                    .linkpointFont(.caption, weight: .semibold)
                                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                            }
                            .buttonStyle(.bordered)
                            .tint(selected ? Color.accentColor : .secondary)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("world_gizmo_ruler_\(mode.rawValue)")
                        }
                    }
                }

                if snap.rulerMode == .reference {
                    VStack(alignment: .leading, spacing: 8) {
                        if let refId = snap.referenceLocalId, refId > 0 {
                            Text(
                                L10n.Shell.BuildStudio.referenceObjectValue.formatted(
                                    in: locale,
                                    values: ["id": "\(refId)"]
                                )
                            )
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        } else {
                            Text(L10n.Shell.BuildStudio.referenceObjectNone.key)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 8) {
                            Button {
                                if let selectedLocalId, selectedLocalId > 0 {
                                    snap.referenceLocalId = selectedLocalId
                                }
                            } label: {
                                Text(L10n.Shell.BuildStudio.useSelectedAsReference.key)
                                    .linkpointFont(.caption, weight: .semibold)
                                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                            }
                            .buttonStyle(.bordered)
                            .disabled((selectedLocalId ?? 0) <= 0)
                            .accessibilityIdentifier("world_gizmo_set_reference")

                            if snap.referenceLocalId != nil {
                                Button {
                                    snap.referenceLocalId = nil
                                } label: {
                                    Text(L10n.Shell.BuildStudio.clearReference.key)
                                        .linkpointFont(.caption, weight: .semibold)
                                        .frame(minHeight: minTouchTarget)
                                }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("world_gizmo_clear_reference")
                            }
                        }
                    }
                }

                Divider()

                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.snapToGrid.localized(in: locale),
                    isOn: $snap.enabled,
                    accessibilityIdentifier: "world_gizmo_grid_snap_enabled"
                )

                AccessibleLabeledSlider(
                    label: L10n.Shell.BuildStudio.gridResolution.localized(in: locale),
                    value: $snap.gridStepMeters,
                    range: WorldGizmoSnapConfig.minGridStepMeters ... WorldGizmoSnapConfig.maxGridStepMeters,
                    step: 0.01,
                    accessibilityIdentifier: "world_gizmo_grid_step_slider",
                    formatValue: { String(format: "%.2f m", $0) }
                )

                AccessibleLabeledSlider(
                    label: L10n.Shell.BuildStudio.rotationStep.localized(in: locale),
                    value: $snap.angleStepDegrees,
                    range: WorldGizmoSnapConfig.minAngleStepDegrees ... WorldGizmoSnapConfig.maxAngleStepDegrees,
                    step: 1.0,
                    accessibilityIdentifier: "world_gizmo_angle_step_slider",
                    formatValue: { String(format: "%.2f°", $0) }
                )

                AccessibleLabeledSlider(
                    label: L10n.Shell.BuildStudio.scaleStep.localized(in: locale),
                    value: $snap.scaleStepMeters,
                    range: WorldGizmoSnapConfig.minScaleStepMeters ... WorldGizmoSnapConfig.maxScaleStepMeters,
                    step: 0.01,
                    accessibilityIdentifier: "world_gizmo_scale_step_slider",
                    formatValue: { String(format: "%.2f m", $0) }
                )

                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.subUnitSnapping.localized(in: locale),
                    isOn: $snap.subUnitSnapping,
                    accessibilityIdentifier: "world_gizmo_subunit_snap_toggle"
                )

                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.absoluteWorldGrid.localized(in: locale),
                    isOn: $snap.absoluteWorldGrid,
                    enabled: snap.rulerMode == .world,
                    accessibilityIdentifier: "world_gizmo_absolute_world_grid_toggle"
                )

                Button {
                    let refId = snap.referenceLocalId
                    var defaults = WorldGizmoSnapConfig()
                    defaults.referenceLocalId = refId
                    snap = defaults
                } label: {
                    Text(L10n.Shell.BuildStudio.resetGridDefaults.key)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("world_gizmo_reset_grid_defaults")
            }
            .linkpointPadding(.relaxed)
        }
        .frame(minWidth: 300, idealWidth: 340, maxHeight: 540)
        .accessibilityIdentifier("world_gizmo_grid_options_popover")
    }
}

/// Native SwiftUI Build Studio inspector sheet for Legacy Texture & glTF PBR Material editing.
/// Session 1816: studio-plan wizard placement in Build
/// Studio. The entry lives only on the Create tab (the
/// Build surface the c933 root policy gates on) and only
/// when a caller supplies coordinator closures -- no iOS
/// rez session exists yet, so with no closures the entry
/// is absent rather than approximated. Presentation still
/// requires connected + Create tab, via the root policy.
enum BuildStudioWizardPlacementPolicy {
    static func showsEntry(
        hasClosures: Bool,
        selectedTab: BuildStudioTab
    ) -> Bool {
        hasClosures && selectedTab == .create
    }

    static func canPresent(
        isConnected: Bool,
        selectedTab: BuildStudioTab
    ) -> Bool {
        RezStudioPlanWizardRootPolicy.canPresent(
            isConnected: isConnected,
            isBuildSurfaceActive: selectedTab == .create
        )
    }
}

struct BuildStudioSheetView: View {
    @Environment(\.self) private var environment
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    let target: BuildStudioTarget
    var onApplyLegacyTexture: ((_ localId: Int64, _ faceIndex: Int, _ textureEntry: TextureEntry) -> Bool)?
    var onCommitPbrBatch: ((_ objectId: UUID?, _ sides: [Int], _ nextState: BuildStudioPbrEditorState) async throws -> Bool)?
    var onRequestTapToRez: ((_ preset: PrimCreationPreset) -> Void)?
    var onObjectTransformCommitted: ((_ localId: Int64, _ transform: BuildStudioObjectTransform) -> Void)?
    var onSelectLinkedPart: ((_ localId: Int64) -> Void)?
    var onApplyGeneralUpdate: (
        (_ localId: Int64, _ objectId: UUID?, _ update: BuildStudioValidatedGeneralUpdate) async
            -> (dispatched: Bool, refreshedDraft: BuildStudioGeneralDraft?)
    )?
    var onUpdateGizmoSnap: ((WorldGizmoSnapConfig) -> Void)?
    var onAlignSelection: (
        (_ axis: WorldGizmoAxis, _ operation: WorldGizmoAlignOperation)
            -> (status: BuildStudioStatus, updatedPrimaryTransform: BuildStudioObjectTransform?)
    )?
    /// s1816: studio-plan wizard coordinator closures
    /// (s1802). Nil (every current call site) hides the
    /// wizard entry; the quote closure is replaced with
    /// the live commerce-store seam at placement, so a
    /// supplier only owns preflight / rez / cancel.
    var wizardClosures: RezStudioPlanWizardClosures?
    var oxpBackupClosures: OxpBackupUiClosures?

    @State private var selectedTab: BuildStudioTab
    @State private var workingState: BuildStudioWorkingState
    @State private var selectedMode: BuildStudioTextureMode = .legacy
    @State private var selectedFaceIndex: Int
    @State private var status: BuildStudioStatus?
    @State private var activeAssetPicker: BuildStudioAssetPickerRequest?
    @State private var showLocalTexturePicker = false
    @State private var showMediaSettingsSheet = false
    @State private var mediaFetchInFlight = false
    @State private var promotedLocalTexture: LocalTextureEntry?
    @State private var pendingDestructiveAction: PendingDestructiveAction?
    @State private var showingOxpExportSheet = false
    @State private var showingOxpFileImporter = false
    @State private var showingOxpImportSheet = false
    @State private var pendingOxpImportData: Data?

    // Create tab state
    @State private var selectedCreatePreset: PrimCreationPreset = .box

    // General tab state
    @State private var generalDraft: BuildStudioGeneralDraft
    @State private var salePriceText: String
    @State private var generalPermissions: BuildStudioPermissions
    @State private var generalApplyInFlight = false

    // Object tab state
    @State private var posXText: String
    @State private var posYText: String
    @State private var posZText: String
    @State private var rotXText: String
    @State private var rotYText: String
    @State private var rotZText: String
    @State private var scaleXText: String
    @State private var scaleYText: String
    @State private var scaleZText: String
    @State private var copiedTransform: BuildStudioObjectTransform?
    @State private var objectFlags: BuildStudioObjectFlags
    @State private var editLinked: Bool
    @State private var gizmoSnap: WorldGizmoSnapConfig
    @State private var showingGridOptionsPopover = false

    // Shape tab state
    @State private var shapeDraft: BuildStudioPrimShapeDraft

    // Features tab state
    @State private var featuresDraft: BuildStudioFeaturesDraft
    @State private var lightProjectionUuidText: String
    @State private var pickedLightProjectionName: String?
    @State private var showLightProjectionManualUuid = false
    @State private var lightProjectionUuidError: String?

    // Content tab state
    @State private var contentItems: [ShoppingTaskItem] = []
    @State private var contentRefreshToken = 0

    // Legacy Texture state
    @State private var legacyTextureUuidText: String
    @State private var legacyFaceColor: BuildStudioLegacyFaceColor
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
    @State private var texGenRaw: Int
    @State private var shiny: BuildStudioLegacyShiny
    @State private var bumpRaw: Int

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
        onCommitPbrBatch: ((_ objectId: UUID?, _ sides: [Int], _ nextState: BuildStudioPbrEditorState) async throws -> Bool)? = nil,
        onRequestTapToRez: ((_ preset: PrimCreationPreset) -> Void)? = nil,
        onObjectTransformCommitted: ((_ localId: Int64, _ transform: BuildStudioObjectTransform) -> Void)? = nil,
        onSelectLinkedPart: ((_ localId: Int64) -> Void)? = nil,
        onApplyGeneralUpdate: (
            (_ localId: Int64, _ objectId: UUID?, _ update: BuildStudioValidatedGeneralUpdate) async
                -> (dispatched: Bool, refreshedDraft: BuildStudioGeneralDraft?)
        )? = nil,
        initialGizmoSnap: WorldGizmoSnapConfig? = nil,
        onUpdateGizmoSnap: ((WorldGizmoSnapConfig) -> Void)? = nil,
        onAlignSelection: (
            (_ axis: WorldGizmoAxis, _ operation: WorldGizmoAlignOperation)
                -> (status: BuildStudioStatus, updatedPrimaryTransform: BuildStudioObjectTransform?)
        )? = nil,
        wizardClosures: RezStudioPlanWizardClosures? = nil,
        oxpBackupClosures: OxpBackupUiClosures? = nil
    ) {
        self.target = target
        self.wizardClosures = wizardClosures
        self.oxpBackupClosures = oxpBackupClosures
        self.onApplyLegacyTexture = onApplyLegacyTexture
        self.onCommitPbrBatch = onCommitPbrBatch
        self.onRequestTapToRez = onRequestTapToRez
        self.onObjectTransformCommitted = onObjectTransformCommitted
        self.onSelectLinkedPart = onSelectLinkedPart
        self.onApplyGeneralUpdate = onApplyGeneralUpdate
        self.onUpdateGizmoSnap = onUpdateGizmoSnap
        self.onAlignSelection = onAlignSelection

        _selectedTab = State(initialValue: target.initialTab)
        let resolvedGeneral = target.initialGeneral ?? BuildStudioGeneralDraft(name: target.label)
        _generalDraft = State(initialValue: resolvedGeneral)
        _salePriceText = State(initialValue: "\(resolvedGeneral.salePrice)")
        _generalPermissions = State(initialValue: target.permissions)
        _posXText = State(initialValue: String(format: "%.3f", target.initialTransform.position.x))
        _posYText = State(initialValue: String(format: "%.3f", target.initialTransform.position.y))
        _posZText = State(initialValue: String(format: "%.3f", target.initialTransform.position.z))
        _rotXText = State(initialValue: String(format: "%.1f", target.initialTransform.rotationDegrees.x))
        _rotYText = State(initialValue: String(format: "%.1f", target.initialTransform.rotationDegrees.y))
        _rotZText = State(initialValue: String(format: "%.1f", target.initialTransform.rotationDegrees.z))
        _scaleXText = State(initialValue: String(format: "%.3f", target.initialTransform.scale.x))
        _scaleYText = State(initialValue: String(format: "%.3f", target.initialTransform.scale.y))
        _scaleZText = State(initialValue: String(format: "%.3f", target.initialTransform.scale.z))
        _objectFlags = State(initialValue: target.initialFlags)
        _editLinked = State(initialValue: target.editLinked)
        _gizmoSnap = State(initialValue: initialGizmoSnap ?? WorldGizmoSnapConfig.loadPersisted())
        _shapeDraft = State(initialValue: target.initialShape)
        _featuresDraft = State(initialValue: target.initialFeatures)
        _lightProjectionUuidText = State(
            initialValue: target.initialFeatures.lightImage.texture?.uuidString.lowercased() ?? ""
        )

        let initialWorkingState = BuildStudioWorkingState(
            initialTextureEntry: target.initialTextureEntry,
            initialMaterialIds: target.initialMaterialIds,
            faceCount: target.faceCount
        )
        _workingState = State(initialValue: initialWorkingState)

        let clampedInitialFace = target.initialFaceIndex >= target.faceCount ? -1 : target.initialFaceIndex
        _selectedFaceIndex = State(initialValue: clampedInitialFace)

        let initialFace = initialWorkingState.legacyFace(for: clampedInitialFace)

        _legacyTextureUuidText = State(initialValue: initialFace.textureId.uuidString.lowercased())
        _legacyFaceColor = State(initialValue: BuildStudioLegacyFaceColor(rgba: initialFace.color))
        _repeatU = State(initialValue: String(format: "%.2f", initialFace.repeatU))
        _repeatV = State(initialValue: String(format: "%.2f", initialFace.repeatV))
        _offsetU = State(initialValue: initialFace.offsetU)
        _offsetV = State(initialValue: initialFace.offsetV)
        _rotationDegrees = State(initialValue: BuildStudioTextureLogic.radiansToDegrees(initialFace.rotation))
        _glow = State(initialValue: initialFace.glow)
        _fullbright = State(initialValue: initialFace.fullbright)
        _texGenRaw = State(initialValue: BuildStudioTexGenMode.clampWire(initialFace.texGen))
        _shiny = State(initialValue: BuildStudioLegacyShiny.fromWire(initialFace.shiny))
        _bumpRaw = State(initialValue: BuildStudioLegacyBump.clampWire(initialFace.bump))

        let initialPbrState = initialWorkingState.pbrState(for: clampedInitialFace)
        _pbrEditorState = State(initialValue: initialPbrState)
        _baseMaterialUuidText = State(initialValue: initialPbrState.baseMaterialId?.uuidString.lowercased() ?? "")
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
            legacyFaceColor: legacyFaceColor,
            repeatU: repeatU,
            repeatV: repeatV,
            offsetU: offsetU,
            offsetV: offsetV,
            rotationDegrees: rotationDegrees,
            glow: glow,
            fullbright: fullbright,
            texGenRaw: texGenRaw,
            shiny: shiny,
            bumpRaw: bumpRaw,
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
        legacyFaceColor = snapshot.legacyFaceColor
        repeatU = snapshot.repeatU
        repeatV = snapshot.repeatV
        offsetU = snapshot.offsetU
        offsetV = snapshot.offsetV
        rotationDegrees = snapshot.rotationDegrees
        glow = snapshot.glow
        fullbright = snapshot.fullbright
        texGenRaw = snapshot.texGenRaw
        shiny = snapshot.shiny
        bumpRaw = snapshot.bumpRaw
        baseMaterialUuidText = snapshot.baseMaterialUuidText
        isRestoringHistory = false
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing(.comfortable)) {
                buildStudioTabBar

                switch selectedTab {
                case .create:
                    createTabSection
                case .general:
                    generalTabSection
                case .object:
                    objectTabSection
                case .shape:
                    shapeTabSection
                case .features:
                    featuresTabSection
                case .texture:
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

                    mediaSettingsCardSection
                case .content:
                    contentTabSection
                }

                if let status {
                    BuildStudioStatusBanner(status: status)
                }
            }
            .linkpointPadding(.relaxed)
        }
        .linkpointSheetChrome(
            verbatimTitle: L10n.Shell.Typed.Sheet.buildStudioTitle.formatted(in: locale, ["target": target.label]),
            dismissLabel: L10n.Shell.Common.done,
            dismissPlacement: .confirmationAction
        )
        .toolbar {
            ToolbarItemGroup(placement: .cancellationAction) {
                Button {
                    if let restored = editHistory.undo() {
                        applyEditSnapshot(restored)
                    }
                } label: {
                    Image(systemName: LinkpointIcons.Action.undo.systemName)
                        .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                }
                .disabled(!editHistory.canUndo)
                .accessibilityLabel(L10n.Shell.Director.undo.key)
                .accessibilityValue("\(editHistory.undoCount) steps available")
                .accessibilityIdentifier("build_studio_undo_button")

                Button {
                    if let restored = editHistory.redo() {
                        applyEditSnapshot(restored)
                    }
                } label: {
                    Image(systemName: LinkpointIcons.Action.redo.systemName)
                        .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                }
                .disabled(!editHistory.canRedo)
                .accessibilityLabel(L10n.Shell.Director.redo.key)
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
            if target.localId > 0 {
                refreshContentItems()
                hydrateGeneralDraftFromStore()
                prefetchObjectMediaIfNeeded()
            }
        }
        .onChange(of: selectedTab) { _, newTab in
            if newTab == .texture {
                prefetchObjectMediaIfNeeded()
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
        .sheet(isPresented: $showLocalTexturePicker) {
            LocalTexturePickerSheetView(
                onSelectTexture: { entry in
                    applyLocalTexturePreview(entry)
                },
                onPromoteToUpload: { entry in
                    showLocalTexturePicker = false
                    promotedLocalTexture = entry
                }
            )
            .environment(commerceInventoryStore)
        }
        .sheet(isPresented: $showingOxpExportSheet) {
            OxpExportSheetView(
                closures: resolvedOxpBackupClosures(),
                onDismiss: { showingOxpExportSheet = false },
                onCompleted: { exportStatus in
                    status = exportStatus
                }
            )
        }
        .sheet(isPresented: $showingOxpImportSheet) {
            if let importData = pendingOxpImportData {
                OxpImportSheetView(
                    archiveData: importData,
                    closures: resolvedOxpBackupClosures(),
                    onDismiss: {
                        showingOxpImportSheet = false
                        pendingOxpImportData = nil
                    },
                    onCompleted: { importStatus in
                        status = importStatus
                    }
                )
            }
        }
        .fileImporter(
            isPresented: $showingOxpFileImporter,
            allowedContentTypes: [.oxpArchive, .zip, .data],
            allowsMultipleSelection: false
        ) { result in
            handleOxpFileImportResult(result)
        }
        .sheet(isPresented: $showMediaSettingsSheet) {
            MediaSettingsSheetView(
                objectId: target.objectId,
                faceIndex: mediaTargetFaceIndex,
                permissions: generalPermissions,
                existingFace: activeFaceMedia,
                isLoadingInitial: mediaFetchInFlight,
                onSaveFace: { face in
                    await saveObjectMediaFace(face)
                },
                onRemoveFace: { faceIdx in
                    await removeObjectMediaFace(at: faceIdx)
                }
            )
            .environment(commerceInventoryStore)
        }
        .sheet(item: $promotedLocalTexture) { localEntry in
            AssetUploadView(
                initialFolderId: nil,
                initialKind: .image,
                prequeuedFiles: [(localEntry.pngBytes, "\(localEntry.displayName).png")],
                onUploadCompleted: { receipts in
                    if let first = receipts.first {
                        handlePromotedLocalTextureUploaded(
                            localEntry: localEntry,
                            serverAssetId: first.assetId
                        )
                    }
                    promotedLocalTexture = nil
                }
            )
            .environment(commerceInventoryStore)
        }
        .destructiveConfirmation($pendingDestructiveAction)
    }

    // MARK: - Target Face Selector

    private var faceSelectorSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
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
                .foregroundStyle(isSelected ? theme.scheme.onPrimary.color : Color.primary)
                .linkpointPadding(.horizontal, .regular)
                .frame(
                    minWidth: minTouchTarget,
                    minHeight: minTouchTarget
                )
                .background(
                    isSelected ? Color.accentColor : Color.primary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(voiceOverLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Legacy Texture Tab

    private var legacyTextureSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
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

            localTextureSection

            HStack(alignment: .bottom, spacing: theme.spacing(.cozy)) {
                // Bevel per-field adoption
                // (session s2171): the build
                // legacy texture Repeat U
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled true; no disabled
                // gate on the field), host
                // on the field control
                // inside the min-height
                // frame, caption label
                // outside the overlay, per
                // field not to the form.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // repeat binding, prompt,
                // decimal-pad keyboard and
                // Repeat V sibling
                // untouched.
                AccessibleLabeledTextField(
                    "Repeat U",
                    text: $repeatU,
                    prompt: "1.00",
                    accessibilityIdentifier: "build_legacy_repeat_u",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .textFieldStyle(.roundedBorder)
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #endif

                // Bevel per-field adoption
                // (session s2172): the build
                // legacy texture Repeat V
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled true; no disabled
                // gate on the field), host
                // on the field control
                // inside the min-height
                // frame, caption label
                // outside the overlay, per
                // field not to the form.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // repeat binding, prompt,
                // decimal-pad keyboard and
                // Repeat U sibling
                // untouched.
                AccessibleLabeledTextField(
                    "Repeat V",
                    text: $repeatV,
                    prompt: "1.00",
                    accessibilityIdentifier: "build_legacy_repeat_v",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .textFieldStyle(.roundedBorder)
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #endif

                Button(L10n.Shell.Ui.blank.key) {
                    legacyTextureUuidText = TextureEntry.blankId.uuidString.lowercased()
                    pickedLegacyTextureName =
                        BuildStudioSaleAndStatusLabels
                            .localized(in: locale)
                            .blankTextureName
                    legacyTextureUuidError = nil
                }
                .buttonStyle(.bordered)
                .frame(minHeight: minTouchTarget)
                .accessibilityIdentifier("build_legacy_blank_button")
            }

            ColorPicker(
                L10n.Shell.BuildStudio.faceColorTint.key,
                selection: legacyTintColorBinding,
                supportsOpacity: false
            )
            .frame(minHeight: minTouchTarget)
            .accessibilityIdentifier("build_legacy_color_picker")

            AccessibleLabeledSlider(
                label: L10n.Shell.BuildStudio.transparency.localized(in: locale),
                value: $legacyFaceColor.transparencyPercent,
                range: 0 ... 100,
                accessibilityIdentifier: "build_legacy_transparency",
                formatValue: { String(format: "%.0f%%", $0) }
            )

            sliderRow(title: "Offset U", value: $offsetU, range: -1 ... 1, format: "%.2f")
            sliderRow(title: "Offset V", value: $offsetV, range: -1 ... 1, format: "%.2f")
            sliderRow(title: "Rotation", value: $rotationDegrees, range: 0 ... 360, format: "%.0f°")
            sliderRow(title: "Glow", value: $glow, range: 0 ... 1, format: "%.2f")

            AccessibleSwitchRow(
                title: L10n.Shell.Ui.fullbright.localized(in: locale),
                isOn: $fullbright,
                accessibilityIdentifier: "build_legacy_fullbright"
            )

            VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                Text(L10n.Shell.BuildStudio.mapping.key)
                    .linkpointFont(.subheadline, weight: .semibold)
                    .foregroundStyle(.secondary)
                Picker(L10n.Shell.BuildStudio.mapping.key, selection: texGenPickerBinding) {
                    ForEach(BuildStudioTexGenMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("build_legacy_texgen_picker")
            }

            Picker(L10n.Shell.BuildStudio.shininess.key, selection: $shiny) {
                ForEach(BuildStudioLegacyShiny.allCases) { level in
                    Text(level.label).tag(level)
                }
            }
            .pickerStyle(.menu)
            .frame(minHeight: minTouchTarget)
            .accessibilityIdentifier("build_legacy_shiny_picker")

            Picker(L10n.Shell.BuildStudio.bumpiness.key, selection: bumpPickerBinding) {
                ForEach(BuildStudioLegacyBump.allCases) { preset in
                    Text(preset.label).tag(preset)
                }
            }
            .pickerStyle(.menu)
            .frame(minHeight: minTouchTarget)
            .accessibilityIdentifier("build_legacy_bump_picker")

            HStack(spacing: theme.spacing(.cozy)) {
                Button(L10n.Shell.Common.copy.key) {
                    copyLegacyTextureParameters()
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                .accessibilityIdentifier("build_legacy_copy_texture")

                Button(L10n.Shell.BuildStudio.paste.key) {
                    pasteLegacyTextureParameters()
                }
                .buttonStyle(.bordered)
                .disabled(commerceInventoryStore.copiedLegacyTexture == nil)
                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                .accessibilityIdentifier("build_legacy_paste_texture")
            }

            Button {
                refreshLegacyTexture()
            } label: {
                Label(L10n.World.actionTextureRefresh.key, systemImage: LinkpointIcons.Action.refresh.systemName)
                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(L10n.World.actionTextureRefresh.key)
            .accessibilityIdentifier("build_legacy_refresh_texture")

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

    private var activeLocalTextureBinding: LocalTextureFaceBinding? {
        _ = commerceInventoryStore.localTextureRevision
        return commerceInventoryStore.localTextureRegistry.bindingForFace(
            localId: target.localId,
            faceIndex: selectedFaceIndex
        )
    }

    private var activeLocalTextureEntry: LocalTextureEntry? {
        guard let binding = activeLocalTextureBinding else { return nil }
        return commerceInventoryStore.localTextureRegistry.entry(for: binding.localTextureId)
    }

    private var localTextureSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            HStack {
                Text(L10n.Shell.LocalCapture.localTextureSectionTitle.key)
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                Spacer(minLength: 0)
                if activeLocalTextureBinding != nil {
                    Text(L10n.Shell.LocalCapture.localTextureActiveBadge.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(theme.scheme.onPrimary.color)
                        .linkpointPadding(.horizontal, .cozy)
                        .linkpointPadding(.vertical, .micro)
                        .background(Color.accentColor, in: Capsule())
                        .accessibilityIdentifier("build_local_texture_active_badge")
                }
            }
            Text(L10n.Shell.LocalCapture.localTextureSectionHint.key)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: theme.spacing(.cozy)) {
                Button(L10n.Shell.LocalCapture.localTextureApplyBtn.key) {
                    showLocalTexturePicker = true
                }
                .buttonStyle(.bordered)
                .frame(minHeight: minTouchTarget)
                .accessibilityIdentifier("build_local_texture_apply_btn")

                if activeLocalTextureBinding != nil {
                    Button(L10n.Shell.LocalCapture.localTextureRevertBtn.key) {
                        revertLocalTexturePreview()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: minTouchTarget)
                    .accessibilityIdentifier("build_local_texture_revert_btn")
                }

                if let entry = activeLocalTextureEntry, !entry.pngBytes.isEmpty {
                    Button(L10n.Shell.LocalCapture.localTextureUploadBtn.key) {
                        promotedLocalTexture = entry
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: minTouchTarget)
                    .accessibilityIdentifier("build_local_texture_upload_btn")
                }
            }
        }
        .linkpointPadding(.regular)
        .linkpointCardSurface(.medium)
        .accessibilityIdentifier("build_local_texture_section")
    }

    private func applyLocalTexturePreview(_ entry: LocalTextureEntry) {
        let currentFace = workingState.legacyFace(for: selectedFaceIndex)
        let originalServerId = BuildStudioTextureLogic.parseRequiredUuid(legacyTextureUuidText)
            ?? currentFace.textureId
        let applied = commerceInventoryStore.applyLocalTextureToFace(
            localId: target.localId,
            faceIndex: selectedFaceIndex,
            localTextureId: entry.id,
            originalServerTextureId: originalServerId
        )
        if applied {
            pickedLegacyTextureName = entry.displayName
            status = BuildStudioStatus(
                message: L10n.Shell.LocalCapture.localTextureAppliedStatus.localized(in: locale),
                isError: false
            )
        }
    }

    private func revertLocalTexturePreview() {
        if let restoredServerId = commerceInventoryStore.revertLocalTextureFace(
            localId: target.localId,
            faceIndex: selectedFaceIndex
        ) {
            legacyTextureUuidText = restoredServerId.uuidString.lowercased()
            pickedLegacyTextureName = nil
            status = BuildStudioStatus(
                message: L10n.Shell.LocalCapture.localTextureRevertedStatus.localized(in: locale),
                isError: false
            )
        }
    }

    private func handlePromotedLocalTextureUploaded(
        localEntry: LocalTextureEntry,
        serverAssetId: UUID
    ) {
        let promotions = commerceInventoryStore.promoteLocalTexture(
            localEntry.id,
            toServerAssetId: serverAssetId
        )
        legacyTextureUuidText = serverAssetId.uuidString.lowercased()
        pickedLegacyTextureName = localEntry.displayName
        // Session 1840: one dispatch carrying every bound
        // face on this prim (see updatedTextureEntry
        // forPromotions). Only claim promotion when that
        // dispatch actually went out and a bound face on
        // this prim was in it; a trimmed entry (s1839), a
        // missing session, or promotions only on other
        // prims leave the apply status as the honest
        // result.
        let dispatched = applyLegacyTexture(promotions: promotions)
        // Session 1842: promotions bound to other prims
        // dispatch their own entries (skipped, never
        // fabricated, when no current entry is supplied).
        let otherDispatched = dispatchOtherPrimPromotions(promotions)
        // Mirror cycle 977 + session 1845: claim
        // promotion only when every bound prim
        // dispatched (target + all bound other prims);
        // a partial or empty dispatch now surfaces its
        // shortfall in the banner instead of staying
        // silent behind the apply status. Nothing bound
        // leaves the honest apply status untouched.
        let dispatchStatus = BuildStudioWorkingState
            .promotionDispatchStatus(
                promotions: promotions,
                targetLocalId: target.localId,
                targetDispatched: dispatched,
                otherDispatchedCount: otherDispatched
            )
        if dispatchStatus.shouldClaimPromoted {
            status = BuildStudioStatus(
                message: L10n.Shell.LocalCapture.localTexturePromotedStatus.localized(in: locale),
                isError: false
            )
        } else if let shortfall = dispatchStatus
            .shortfallMessage {
            status = BuildStudioStatus(
                message: shortfall,
                isError: true
            )
        }
    }

    /// Session 1842: dispatches one `ObjectImage` entry
    /// per other prim a promotion is bound to. Returns
    /// how many actually went out; a prim with no
    /// supplied current entry is skipped (see
    /// `otherPrimPromotionEntries`), and a missing
    /// session dispatches nothing.
    private func dispatchOtherPrimPromotions(
        _ promotions: [LocalTextureFacePromotion]
    ) -> Int {
        let entries = BuildStudioWorkingState
            .otherPrimPromotionEntries(
                promotions: promotions,
                excludingLocalId: target.localId,
                currentEntry: {
                    commerceInventoryStore
                        .textureEntryForObject(localId: $0)
                }
            )
        var dispatched = 0
        for item in entries {
            let wentOut: Bool
            if let onApplyLegacyTexture {
                wentOut = onApplyLegacyTexture(
                    item.localId, -1, item.entry
                )
            } else {
                wentOut = commerceInventoryStore
                    .applyLegacyObjectTexture(
                        localId: item.localId,
                        faceIndex: -1,
                        textureEntry: item.entry
                    )
            }
            if wentOut { dispatched += 1 }
        }
        return dispatched
    }

    private var texGenPickerBinding: Binding<BuildStudioTexGenMode> {
        Binding(
            get: { BuildStudioTexGenMode.fromWire(texGenRaw) },
            set: { newMode in
                texGenRaw = newMode.rawValue
            }
        )
    }

    private var bumpPickerBinding: Binding<BuildStudioLegacyBump> {
        Binding(
            get: { BuildStudioLegacyBump.fromWire(bumpRaw) },
            set: { newBump in
                bumpRaw = newBump.rawValue
            }
        )
    }

    private func copyLegacyTextureParameters() {
        switch BuildStudioTextureLogic.validateLegacyTextureUuid(legacyTextureUuidText) {
        case .failure(let errorStatus):
            legacyTextureUuidError = BuildStudioTextureLogic.invalidUuidGuidance
            showLegacyManualUuid = true
            status = errorStatus
        case .success(let parsedUuid):
            legacyTextureUuidError = nil
            let currentFace = workingState.legacyFace(for: selectedFaceIndex)
            commerceInventoryStore.copiedLegacyTexture = BuildStudioLegacyTextureClipboard(
                textureId: parsedUuid,
                color: legacyFaceColor,
                repeatU: Float(repeatU) ?? currentFace.repeatU,
                repeatV: Float(repeatV) ?? currentFace.repeatV,
                offsetU: offsetU,
                offsetV: offsetV,
                rotationDegrees: rotationDegrees,
                glow: glow,
                fullbright: fullbright,
                bump: bumpRaw,
                shiny: shiny.rawValue,
                texGen: texGenRaw
            )
            status = BuildStudioStatus(message: "Copied texture parameters.", isError: false)
        }
    }

    private func pasteLegacyTextureParameters() {
        guard let copied = commerceInventoryStore.copiedLegacyTexture else { return }
        legacyTextureUuidText = copied.textureId.uuidString.lowercased()
        pickedLegacyTextureName = nil
        legacyTextureUuidError = nil
        legacyFaceColor = copied.color
        repeatU = String(format: "%.2f", copied.repeatU)
        repeatV = String(format: "%.2f", copied.repeatV)
        offsetU = copied.offsetU
        offsetV = copied.offsetV
        rotationDegrees = copied.rotationDegrees
        glow = copied.glow
        fullbright = copied.fullbright
        bumpRaw = copied.bump
        shiny = BuildStudioLegacyShiny.fromWire(copied.shiny)
        texGenRaw = copied.texGen
        status = BuildStudioStatus(message: "Pasted texture parameters. Tap Apply to save.", isError: false)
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

    private var legacyTintColorBinding: Binding<Color> {
        Binding(
            get: {
                Color(
                    red: Double(legacyFaceColor.red),
                    green: Double(legacyFaceColor.green),
                    blue: Double(legacyFaceColor.blue)
                )
            },
            set: { newColor in
                let resolved = newColor.resolve(in: environment)
                legacyFaceColor = BuildStudioLegacyFaceColor(
                    red: resolved.red,
                    green: resolved.green,
                    blue: resolved.blue,
                    alpha: legacyFaceColor.alpha
                )
            }
        )
    }

    private func refreshLegacyTexture() {
        var candidateIds = Set<UUID>()
        if selectedFaceIndex >= 0 {
            let trimmed = legacyTextureUuidText.trimmingCharacters(in: .whitespacesAndNewlines)
            if let parsed = UUID(uuidString: trimmed) {
                candidateIds.insert(parsed)
            }
            if let engineIds = commerceInventoryStore.onCollectPrimTextureIds?(target.localId, selectedFaceIndex) {
                candidateIds.formUnion(engineIds)
            }
            candidateIds.formUnion(
                WorldTextureRefreshCollector.collectTextureEntryIds(
                    workingState.textureEntry,
                    faceIndex: selectedFaceIndex
                )
            )
        } else {
            if let engineIds = commerceInventoryStore.onCollectPrimTextureIds?(target.localId, nil) {
                candidateIds.formUnion(engineIds)
            }
            candidateIds.formUnion(
                WorldTextureRefreshCollector.collectTextureEntryIds(
                    workingState.textureEntry,
                    faceIndex: -1
                )
            )
        }

        let labels = TextureRefreshLabels.localized(in: locale)
        switch commerceInventoryStore.refreshTextures(candidateIds) {
        case .refreshed(let count):
            status = BuildStudioStatus(
                message: labels.status(count: count, locale: locale),
                isError: false
            )
        case .noTextures:
            status = BuildStudioStatus(
                message: labels.noTextures,
                isError: false
            )
        case .assetFetchDisabled:
            status = BuildStudioStatus(
                message: ViewerAssetTextureError.assetFetchDisabled.errorDescription
                    ?? labels.noTextures,
                isError: true
            )
        }
    }

    @discardableResult
    private func applyLegacyTexture(
        promotions: [LocalTextureFacePromotion] = []
    ) -> Bool {
        switch BuildStudioTextureLogic.validateLegacyTextureUuid(legacyTextureUuidText) {
        case .failure(let errorStatus):
            legacyTextureUuidError = BuildStudioTextureLogic.invalidUuidGuidance
            showLegacyManualUuid = true
            status = errorStatus
            return false
        case .success(let parsedUuid):
            legacyTextureUuidError = nil
            let currentFace = workingState.legacyFace(for: selectedFaceIndex)

            let updatedFace = FaceAppearance(
                textureId: parsedUuid,
                color: legacyFaceColor.rgbaArray,
                repeatU: Float(repeatU) ?? currentFace.repeatU,
                repeatV: Float(repeatV) ?? currentFace.repeatV,
                glow: glow,
                offsetU: offsetU,
                offsetV: offsetV,
                rotation: BuildStudioTextureLogic.degreesToRadians(rotationDegrees),
                fullbright: fullbright,
                bump: BuildStudioLegacyBump.clampWire(bumpRaw),
                shiny: shiny.rawValue,
                hasMedia: currentFace.hasMedia,
                texGen: BuildStudioTexGenMode.clampWire(texGenRaw)
            )

            let updatedEntry = promotions.isEmpty
                ? workingState.updatedTextureEntry(
                    for: selectedFaceIndex,
                    face: updatedFace
                )
                : workingState.updatedTextureEntry(
                    forPromotions: promotions,
                    targetLocalId: target.localId,
                    selectedFaceIndex: selectedFaceIndex,
                    selectedFace: updatedFace
                )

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

            workingState.recordLegacyCommit(updatedEntry, dispatched: dispatched)
            if dispatched {
                status = BuildStudioStatus(message: "Updated texture & appearance", isError: false)
            } else {
                status = BuildStudioStatus(
                    message: "Legacy texture update requires an active simulator session.",
                    isError: true
                )
            }
            return dispatched
        }
    }

    // MARK: - Shared Media (ObjectMedia)

    private var mediaTargetFaceIndex: Int {
        selectedFaceIndex >= 0 ? selectedFaceIndex : 0
    }

    private var cachedObjectMedia: ObjectMediaSnapshot? {
        guard let objectId = target.objectId else { return nil }
        return commerceInventoryStore.objectMedia(for: objectId)
    }

    private var activeFaceMedia: ObjectMediaFace? {
        cachedObjectMedia?.face(at: mediaTargetFaceIndex)
    }

    private var faceHasConfiguredMedia: Bool {
        activeFaceMedia?.hasNavigableUrl == true
            || workingState.legacyFace(for: mediaTargetFaceIndex).hasMedia
    }

    private var mediaSettingsCardSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            HStack {
                Text(L10n.Shell.MediaSettings.sectionTitle.key)
                    .linkpointFont(.subheadline, weight: .semibold)
                Spacer(minLength: 0)
                if faceHasConfiguredMedia {
                    Text(L10n.Shell.MediaSettings.activeBadge.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(theme.scheme.onPrimary.color)
                        .linkpointPadding(.horizontal, .cozy)
                        .linkpointPadding(.vertical, .micro)
                        .background(Color.accentColor, in: Capsule())
                        .accessibilityIdentifier("build_media_active_badge")
                }
            }

            if mediaFetchInFlight {
                HStack(spacing: theme.spacing(.compact)) {
                    ProgressView()
                    Text(L10n.Shell.MediaSettings.loadingStatus.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if let url = activeFaceMedia?.effectiveInitialUrl, !url.isEmpty {
                Text(url)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityIdentifier("build_media_status_summary")
            } else {
                Text(
                    L10n.Shell.MediaSettings.noMediaFace.formatted(
                        in: locale,
                        ["face": "\(mediaTargetFaceIndex)"]
                    )
                )
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("build_media_status_summary")
            }

            Button {
                openMediaSettings()
            } label: {
                Text(L10n.Shell.MediaSettings.openAction.key)
                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
            }
            .buttonStyle(.bordered)
            .disabled(mediaFetchInFlight)
            .accessibilityIdentifier("build_open_media_settings")
        }
        .linkpointPadding(.regular)
        .background(
            Color.primary.opacity(0.05),
            in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
        )
    }

    private func prefetchObjectMediaIfNeeded() {
        guard let objectId = target.objectId,
              commerceInventoryStore.objectMedia(for: objectId) == nil,
              !mediaFetchInFlight else {
            return
        }
        mediaFetchInFlight = true
        Task {
            _ = await commerceInventoryStore.fetchObjectMedia(
                objectId: objectId,
                localId: target.localId,
                objectName: target.label
            )
            mediaFetchInFlight = false
        }
    }

    private func openMediaSettings() {
        guard let objectId = target.objectId else {
            showMediaSettingsSheet = true
            return
        }
        mediaFetchInFlight = true
        Task {
            _ = await commerceInventoryStore.fetchObjectMedia(
                objectId: objectId,
                localId: target.localId,
                objectName: target.label,
                forceRefresh: true
            )
            mediaFetchInFlight = false
            showMediaSettingsSheet = true
        }
    }

    private func syncFaceHasMedia(faceIndex: Int, hasMedia: Bool) -> Bool {
        let currentFace = workingState.legacyFace(for: faceIndex)
        let updatedFace = FaceAppearance(
            textureId: currentFace.textureId,
            color: currentFace.color,
            repeatU: currentFace.repeatU,
            repeatV: currentFace.repeatV,
            glow: currentFace.glow,
            offsetU: currentFace.offsetU,
            offsetV: currentFace.offsetV,
            rotation: currentFace.rotation,
            fullbright: currentFace.fullbright,
            bump: currentFace.bump,
            shiny: currentFace.shiny,
            hasMedia: hasMedia,
            texGen: currentFace.texGen
        )
        let updatedEntry = workingState.updatedTextureEntry(for: faceIndex, face: updatedFace)
        let dispatched: Bool
        if let onApplyLegacyTexture {
            dispatched = onApplyLegacyTexture(target.localId, faceIndex, updatedEntry)
        } else {
            dispatched = commerceInventoryStore.applyLegacyObjectTexture(
                localId: target.localId,
                faceIndex: faceIndex,
                textureEntry: updatedEntry
            )
        }
        workingState.recordLegacyCommit(updatedEntry, dispatched: dispatched)
        return dispatched
    }

    private func saveObjectMediaFace(_ face: ObjectMediaFace) async -> BuildStudioStatus {
        guard commerceInventoryStore.hasActiveSession else {
            let err = BuildStudioStatus(
                message: L10n.Shell.MediaSettings.readonlyNoSession.localized(in: locale),
                isError: true
            )
            status = err
            return err
        }
        guard let objectId = target.objectId else {
            let err = BuildStudioStatus(
                message: L10n.Shell.MediaSettings.readonlyNoObjectId.localized(in: locale),
                isError: true
            )
            status = err
            return err
        }
        if let denial = generalPermissions.modifyDenialStatus() {
            status = denial
            return denial
        }

        let previousSnapshot = commerceInventoryStore.objectMedia(for: objectId)
        let baseSnapshot = previousSnapshot ?? ObjectMediaSnapshot(
            objectId: objectId,
            localId: target.localId,
            objectName: target.label,
            faces: []
        )
        let nextFaces = baseSnapshot.updatingFace(face).faces

        let updateResult = await commerceInventoryStore.updateObjectMedia(
            objectId: objectId,
            localId: target.localId,
            objectName: target.label,
            faces: nextFaces,
            faceCount: resolvedFaceCount,
            commitCache: false
        )

        switch updateResult {
        case .failure(let error):
            commerceInventoryStore.restoreObjectMediaCache(for: objectId, snapshot: previousSnapshot)
            let err = BuildStudioStatus(message: error.message, isError: true)
            status = err
            return err
        case .success(let updatedSnapshot):
            let synced = syncFaceHasMedia(faceIndex: face.faceIndex, hasMedia: true)
            guard synced else {
                commerceInventoryStore.restoreObjectMediaCache(for: objectId, snapshot: previousSnapshot)
                let err = BuildStudioStatus(
                    message: L10n.Shell.MediaSettings.textureSyncFailed.localized(in: locale),
                    isError: true
                )
                status = err
                return err
            }
            commerceInventoryStore.applyObjectMedia(updatedSnapshot)
            let ok = BuildStudioStatus(
                message: L10n.Shell.MediaSettings.savedBanner.formatted(
                    in: locale,
                    ["face": "\(face.faceIndex)"]
                ),
                isError: false
            )
            status = ok
            return ok
        }
    }

    private func removeObjectMediaFace(at faceIndex: Int) async -> BuildStudioStatus {
        guard commerceInventoryStore.hasActiveSession else {
            let err = BuildStudioStatus(
                message: L10n.Shell.MediaSettings.readonlyNoSession.localized(in: locale),
                isError: true
            )
            status = err
            return err
        }
        guard let objectId = target.objectId else {
            let err = BuildStudioStatus(
                message: L10n.Shell.MediaSettings.readonlyNoObjectId.localized(in: locale),
                isError: true
            )
            status = err
            return err
        }
        if let denial = generalPermissions.modifyDenialStatus() {
            status = denial
            return denial
        }

        let previousSnapshot = commerceInventoryStore.objectMedia(for: objectId)
        let baseSnapshot = previousSnapshot ?? ObjectMediaSnapshot(
            objectId: objectId,
            localId: target.localId,
            objectName: target.label,
            faces: []
        )
        let nextFaces = baseSnapshot.removingFace(at: faceIndex).faces

        let updateResult = await commerceInventoryStore.updateObjectMedia(
            objectId: objectId,
            localId: target.localId,
            objectName: target.label,
            faces: nextFaces,
            faceCount: resolvedFaceCount,
            commitCache: false
        )

        switch updateResult {
        case .failure(let error):
            commerceInventoryStore.restoreObjectMediaCache(for: objectId, snapshot: previousSnapshot)
            let err = BuildStudioStatus(message: error.message, isError: true)
            status = err
            return err
        case .success(let updatedSnapshot):
            let synced = syncFaceHasMedia(faceIndex: faceIndex, hasMedia: false)
            guard synced else {
                commerceInventoryStore.restoreObjectMediaCache(for: objectId, snapshot: previousSnapshot)
                let err = BuildStudioStatus(
                    message: L10n.Shell.MediaSettings.textureSyncFailed.localized(in: locale),
                    isError: true
                )
                status = err
                return err
            }
            commerceInventoryStore.applyObjectMedia(updatedSnapshot)
            let ok = BuildStudioStatus(
                message: L10n.Shell.MediaSettings.removedBanner.formatted(
                    in: locale,
                    ["face": "\(faceIndex)"]
                ),
                isError: false
            )
            status = ok
            return ok
        }
    }

    // MARK: - PBR Material Tab

    private var pbrMaterialSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            HStack {
                Text(LocalizedStringKey("build.pbr.section_title"))
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)
                Spacer(minLength: 0)
                Text(pbrEditorState.faceState.label)
                    .linkpointFont(.caption)
                    .linkpointPadding(.horizontal, .cozy)
                    .linkpointPadding(.vertical, .micro)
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
            VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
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
                    .linkpointPadding(.regular)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                    .accessibilityIdentifier("build_pbr_apply_base_prompt")
            }

            // PBR scalar overrides
            VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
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
            VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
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

        return VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            HStack(spacing: theme.spacing(.cozy)) {
                Image(systemName: slot.systemImage)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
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
                        Image(systemName: LinkpointIcons.Action.deleteOutline.systemName)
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
                        title: L10n.Shell.Typed.BuildStudio.selectTexture.formatted(in: locale, ["slot": slot.label]),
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
                    (isExpanded ? L10n.Shell.Typed.BuildStudio.hideUuid : L10n.Shell.Typed.BuildStudio.manualUuid).key,
                    systemImage: isExpanded ? "chevron.up" : "chevron.down"
                )
                .linkpointFont(.caption)
                .linkpointTouchTarget()
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
            .accessibilityIdentifier("\(slot.accessibilityIdentifier)_manual_toggle")

            if isExpanded || pbrSlotErrors[slot] != nil {
                HStack(alignment: .bottom, spacing: theme.spacing(.cozy)) {
                    // Bevel per-field adoption
                    // (session s2174): the PBR
                    // texture slot manual UUID
                    // well takes the s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled forwarded
                    // from the pbrControlsEnabled
                    // section gate), host on
                    // the field control inside
                    // the min-height frame,
                    // caption label outside the
                    // overlay, per field not to
                    // the form. The s2063 gate
                    // keeps non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is decorative
                    // and hit-test-transparent,
                    // draft binding, Set apply,
                    // errors and siblings
                    // untouched.
                    AccessibleLabeledTextField(
                        L10n.Shell.Typed.BuildStudio.textureUuid.formatted(in: locale, ["slot": slot.label]),
                        text: draftBinding,
                        accessibilityIdentifier: "\(slot.accessibilityIdentifier)_uuid",
                        bevelEnabled: pbrControlsEnabled,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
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
                                message: L10n.Shell.Typed.BuildStudio.invalidUuid.formatted(
                                    in: locale,
                                    ["slot": slot.label, "guidance": BuildStudioTextureLogic.invalidUuidGuidance]
                                ),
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
                        .foregroundStyle(theme.scheme.error.color)
                }
            }
        }
        .linkpointPadding(.regular)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
        .accessibilityIdentifier(slot.accessibilityIdentifier)
    }

    private func commitPbrEdit(_ edit: BuildStudioPbrEdit) {
        let faceIndex = selectedFaceIndex
        let faceCount = resolvedFaceCount
        let hasCap = hasModifyMaterialCapability
        let alreadyInFlight = pbrCommitInFlight
        let plannedFaces = BuildStudioTextureLogic.resolveTargetFaces(
            faceIndex: faceIndex,
            faceCount: faceCount
        )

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
                    if workingState.shouldApplyPbrResultToActiveEditor(
                        selectedFaceIndex: selectedFaceIndex,
                        targetFaces: plannedFaces
                    ) {
                        pbrEditorState = optimisticState
                    }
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
            workingState.recordPbrCommit(result)
            if workingState.shouldApplyPbrResultToActiveEditor(
                selectedFaceIndex: selectedFaceIndex,
                targetFaces: result.targetFaces
            ) {
                pbrEditorState = result.state
                baseMaterialUuidText = result.state.baseMaterialId?.uuidString.lowercased() ?? ""
            }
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
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            HStack(spacing: theme.spacing(.regular)) {
                Image(systemName: icon)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                    Text(displayName)
                        .linkpointFont(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .linkpointPadding(.horizontal, .cozy)
                        .linkpointPadding(.vertical, .micro)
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
                // Bevel per-field adoption
                // (mirror c1221): the shared
                // asset-selector manual UUID
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field), host on the field
                // control inside the
                // min-height frame, caption
                // label outside the overlay,
                // per field not to the card.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // uuid binding, trim,
                // onUuidEdited, error row
                // and siblings untouched.
                AccessibleLabeledTextField(
                    fieldLabel,
                    text: Binding(
                        get: { uuidText.wrappedValue },
                        set: {
                            uuidText.wrappedValue = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                            onUuidEdited()
                        }
                    ),
                    accessibilityIdentifier: fieldIdentifier,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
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
                    HStack(spacing: theme.spacing(.micro)) {
                        if errorDecision.showsErrorIcon {
                            Image(systemName: ThemedTextFieldErrorPolicy.errorIconSystemName)
                                .foregroundStyle(theme.scheme.error.color)
                                .accessibilityHidden(true)
                        }
                        Text(resolvedError)
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.scheme.error.color)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(errorDecision.accessibilityErrorValue ?? resolvedError)
                    .accessibilityIdentifier("\(fieldIdentifier)_error")
                }
            }
        }
        .linkpointPadding(.regular)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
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
        let face = workingState.legacyFace(for: faceIndex)
        legacyTextureUuidText = face.textureId.uuidString.lowercased()
        legacyFaceColor = BuildStudioLegacyFaceColor(rgba: face.color)
        pickedLegacyTextureName = nil
        legacyTextureUuidError = nil
        repeatU = String(format: "%.2f", face.repeatU)
        repeatV = String(format: "%.2f", face.repeatV)
        offsetU = face.offsetU
        offsetV = face.offsetV
        rotationDegrees = BuildStudioTextureLogic.radiansToDegrees(face.rotation)
        glow = face.glow
        fullbright = face.fullbright
        texGenRaw = BuildStudioTexGenMode.clampWire(face.texGen)
        shiny = BuildStudioLegacyShiny.fromWire(face.shiny)
        bumpRaw = BuildStudioLegacyBump.clampWire(face.bump)

        let syncedPbrState = workingState.pbrState(for: faceIndex)
        pbrEditorState = syncedPbrState
        baseMaterialUuidText = syncedPbrState.baseMaterialId?.uuidString.lowercased() ?? ""
        pickedBaseMaterialName = nil
        baseMaterialUuidError = nil
        pbrSlotNames = [:]
        pbrSlotManualUuidDrafts = [:]
        pbrSlotErrors = [:]
    }

    // MARK: - Build Studio Tab Bar

    private var buildStudioTabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: theme.spacing(.cozy)) {
                ForEach(BuildStudioTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        selectedTab = tab
                        if tab == .content && target.localId > 0 {
                            refreshContentItems()
                        } else if tab == .general && target.localId > 0 {
                            hydrateGeneralDraftFromStore()
                        }
                    } label: {
                        Label(tab.label, systemImage: tab.systemImage)
                            .linkpointFont(.caption, weight: .semibold)
                            .linkpointPadding(.horizontal, .regular)
                            .frame(minHeight: minTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .tint(isSelected ? Color.accentColor : .secondary)
                    .accessibilityLabel(
                        L10n.Shell.BuildStudio.tabA11y.formatted(in: locale, values: ["tab": tab.label])
                    )
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("build_studio_tab_\(tab.rawValue)")
                }
            }
        }
        .accessibilityIdentifier("build_studio_tab_bar")
    }

    // MARK: - Create Tab

    private var createTabSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            Text(L10n.Shell.BuildStudio.createPrim.key)
                .linkpointFont(.headline)
                .linkpointHeading(.h2)

            if let denial = target.permissions.createDenialStatus() {
                BuildStudioStatusBanner(status: denial)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 96), spacing: 8)],
                spacing: 8
            ) {
                ForEach(PrimCreationPreset.allCases) { preset in
                    let isSelected = selectedCreatePreset == preset
                    Button {
                        selectedCreatePreset = preset
                    } label: {
                        VStack(spacing: theme.spacing(.micro)) {
                            Image(systemName: preset.systemImage)
                                .linkpointFont(.body)
                            Text(preset.label)
                                .linkpointFont(.caption, weight: .semibold)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.bordered)
                    .tint(isSelected ? Color.accentColor : .secondary)
                    .accessibilityLabel(
                        L10n.Shell.BuildStudio.primShapeA11y.formatted(in: locale, values: ["shape": preset.label])
                    )
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("build_create_preset_\(preset.rawValue)")
                }
            }

            HStack(spacing: theme.spacing(.regular)) {
                Button {
                    rezSelectedPresetInFront()
                } label: {
                    Label(L10n.Shell.BuildStudio.rezHere.key, systemImage: "plus.cube.fill")
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!target.permissions.parcelAllowsBuild)
                .accessibilityIdentifier("build_create_rez_here")

                if let onRequestTapToRez {
                    Button {
                        onRequestTapToRez(selectedCreatePreset)
                    } label: {
                        Label(L10n.Shell.BuildStudio.tapGround.key, systemImage: "hand.tap")
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!target.permissions.parcelAllowsBuild)
                    .accessibilityIdentifier("build_create_tap_ground")
                }
            }

            // s1816: studio-plan wizard entry (c933 root
            // view + s1802 closures), Create tab only.
            // Quote is the live commerce-store seam;
            // preflight / rez / cancel stay supplier-owned.
            // Status lines land in this sheet's banner.
            if BuildStudioWizardPlacementPolicy.showsEntry(
                hasClosures: wizardClosures != nil,
                selectedTab: selectedTab
            ), let wizardClosures {
                Divider()

                RezStudioPlanWizardClosures(
                    preflightForPlan: wizardClosures.preflightForPlan,
                    onQuote: { plan in
                        try await commerceInventoryStore
                            .quoteStudioPlanLocalTextures(
                                plan: plan
                            )
                    },
                    onRez: wizardClosures.onRez,
                    onCancelRez: wizardClosures.onCancelRez
                ).rootView(
                    isConnected: commerceInventoryStore.isConnected,
                    isBuildSurfaceActive: selectedTab == .create
                ) { message, isError in
                    status = BuildStudioStatus(
                        message: message, isError: isError
                    )
                }
            }
        }
    }

    private func rezSelectedPresetInFront() {
        if let denial = target.permissions.createDenialStatus() {
            status = denial
            return
        }
        let pos = target.initialTransform.position
        let accepted = commerceInventoryStore.createPrim(
            preset: selectedCreatePreset,
            at: pos,
            scale: selectedCreatePreset.defaultScale
        )
        status = accepted
            ? BuildStudioStatus(message: "Rezzed \(selectedCreatePreset.label).", isError: false)
            : BuildStudioStatus(
                message: "Could not rez \(selectedCreatePreset.label). Ensure session supports prim creation.",
                isError: true
            )
    }

    // MARK: - General Tab

    private var generalTabSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            if target.localId <= 0 {
                noObjectSelectedCard
            } else {
                let effectivePermissions = resolvedGeneralPermissions
                let editDenial = effectivePermissions.generalEditDenialStatus()
                let canEdit = editDenial == nil && !generalApplyInFlight

                Text(L10n.Shell.BuildStudio.generalProperties.key)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)

                if let editDenial {
                    BuildStudioStatusBanner(status: editDenial)
                }

                // Bevel per-field adoption
                // (session s2175): the
                // BuildStudio general object
                // name well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled forwarded
                // from the canEdit gate),
                // host on the field control
                // inside the min-height
                // frame, caption label
                // outside the overlay, per
                // field not to the card.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // name binding, prompt,
                // disabled gate and
                // description sibling
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.BuildStudio.objectName.localized(in: locale),
                    text: $generalDraft.name,
                    prompt: L10n.Shell.BuildStudio.objectNamePrompt.localized(in: locale),
                    accessibilityIdentifier: "build_general_name",
                    bevelEnabled: canEdit,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .textFieldStyle(.roundedBorder)
                .disabled(!canEdit)

                // Bevel per-field adoption
                // (session s2176): the
                // BuildStudio general object
                // description well takes
                // the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled forwarded
                // from the canEdit gate),
                // host on the field control
                // inside the min-height
                // frame, caption label
                // outside the overlay, per
                // field not to the card.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // description binding,
                // prompt, disabled gate and
                // name sibling untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.BuildStudio.objectDescription.localized(in: locale),
                    text: $generalDraft.descriptionText,
                    prompt: L10n.Shell.BuildStudio.objectDescriptionPrompt.localized(in: locale),
                    accessibilityIdentifier: "build_general_description",
                    bevelEnabled: canEdit,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .textFieldStyle(.roundedBorder)
                .disabled(!canEdit)

                Divider()

                Text(L10n.Shell.BuildStudio.permissionsSection.key)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)

                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.shareWithGroup.localized(in: locale),
                    isOn: $generalDraft.shareWithGroup,
                    accessibilityIdentifier: "build_general_share_group"
                )
                .disabled(!canEdit)

                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.everyoneMove.localized(in: locale),
                    isOn: $generalDraft.everyoneMove,
                    accessibilityIdentifier: "build_general_everyone_move"
                )
                .disabled(!canEdit)

                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.everyoneCopy.localized(in: locale),
                    isOn: $generalDraft.everyoneCopy,
                    accessibilityIdentifier: "build_general_everyone_copy"
                )
                .disabled(!canEdit)

                Text(L10n.Shell.Upload.nextOwnerPermissions.key)
                    .linkpointFont(.subheadline, weight: .semibold)
                    .foregroundStyle(.secondary)

                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.nextOwnerModify.localized(in: locale),
                    isOn: $generalDraft.nextOwnerModify,
                    accessibilityIdentifier: "build_general_next_modify"
                )
                .disabled(!canEdit)

                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.nextOwnerCopy.localized(in: locale),
                    isOn: $generalDraft.nextOwnerCopy,
                    accessibilityIdentifier: "build_general_next_copy"
                )
                .disabled(!canEdit)

                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.nextOwnerTransfer.localized(in: locale),
                    isOn: $generalDraft.nextOwnerTransfer,
                    accessibilityIdentifier: "build_general_next_transfer"
                )
                .disabled(!canEdit)

                Divider()

                Text(L10n.Shell.BuildStudio.saleAndClickAction.key)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)

                AccessibleSwitchRow(
                    title: L10n.Shell.Docked.forSale.localized(in: locale),
                    isOn: $generalDraft.forSale,
                    accessibilityIdentifier: "build_general_for_sale"
                )
                .disabled(!canEdit)

                if generalDraft.forSale {
                    Picker(L10n.Shell.BuildStudio.saleType.key, selection: $generalDraft.saleType) {
                        ForEach(BuildStudioSaleType.forSaleOptions) { option in
                            Text(
                                BuildStudioSaleAndStatusLabels
                                    .localized(in: locale)
                                    .saleLabel(for: option)
                            ).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(!canEdit)
                    .accessibilityIdentifier("build_general_sale_type")

                    // Bevel per-field adoption
                    // (mirror cycle 1222): the
                    // BuildStudio general sale
                    // price well takes the
                    // s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled forwarded
                    // from the canEdit gate),
                    // host on the field control
                    // inside the min-height
                    // frame, caption label
                    // outside the overlay, per
                    // field not to the card.
                    // The s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is decorative
                    // and hit-test-transparent,
                    // sale price binding,
                    // prompt, disabled gate,
                    // number-pad keyboard and
                    // description sibling
                    // untouched.
                    AccessibleLabeledTextField(
                        L10n.Shell.BuildStudio.salePrice.localized(in: locale),
                        text: $salePriceText,
                        prompt: "0",
                        accessibilityIdentifier: "build_general_sale_price",
                        bevelEnabled: canEdit,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .textFieldStyle(.roundedBorder)
                    .disabled(!canEdit)
                    #if os(iOS)
                        .keyboardType(.numberPad)
                    #endif
                }

                Picker(L10n.Shell.BuildStudio.clickAction.key, selection: $generalDraft.clickAction) {
                    ForEach(BuildStudioClickAction.allCases) { action in
                        Text(action.label).tag(action)
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: minTouchTarget)
                .disabled(!canEdit)
                .accessibilityIdentifier("build_general_click_action")

                Button {
                    applyGeneralProperties()
                } label: {
                    Text(L10n.Shell.BuildStudio.applyGeneral.key)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canEdit)
                .accessibilityIdentifier("build_general_apply")
            }
        }
    }

    private var resolvedGeneralPermissions: BuildStudioPermissions {
        var perms = generalPermissions
        perms.isLocked = objectFlags.locked
        return perms
    }

    private func hydrateGeneralDraftFromStore() {
        if let objectId = target.objectId,
           let cachedSale = commerceInventoryStore.objectPropertiesById[objectId] {
            applyGeneralMetadata(cachedSale)
            return
        }
        if let cachedWorld = commerceInventoryStore.objectPropertiesByLocalId[target.localId] {
            applyGeneralWorldMetadata(cachedWorld)
            return
        }
        guard target.initialGeneral == nil else { return }
        Task { @MainActor in
            if let objectId = target.objectId,
               let fetched = await commerceInventoryStore.requestObjectProperties(objectId: objectId) {
                applyGeneralMetadata(fetched)
            } else if let inspected = await commerceInventoryStore.inspectObject(localId: target.localId) {
                applyGeneralWorldMetadata(inspected)
            }
        }
    }

    private func applyGeneralMetadata(_ metadata: ObjectSaleMetadata) {
        let draft = BuildStudioGeneralDraft(from: metadata)
        generalDraft = draft
        salePriceText = "\(draft.salePrice)"
        updatePermissionsFromMetadata(
            ownerId: metadata.ownerId,
            ownerMask: metadata.ownerMask
        )
    }

    private func applyGeneralWorldMetadata(_ metadata: WorldObjectMetadata) {
        let draft = BuildStudioGeneralDraft(from: metadata)
        generalDraft = draft
        salePriceText = "\(draft.salePrice)"
        updatePermissionsFromMetadata(
            ownerId: metadata.ownerId,
            ownerMask: metadata.ownerMask
        )
    }

    private func updatePermissionsFromMetadata(ownerId: UUID?, ownerMask: Int64) {
        var updated = generalPermissions
        if let selfId = commerceInventoryStore.selfId,
           let ownerId = ObjectPropertiesMapper.normalizedUUID(ownerId) {
            updated.isOwner = (ownerId == selfId)
        }
        if ownerMask != 0 {
            updated.ownerMask = ownerMask
            updated.canModify = (ownerMask & BuildStudioPermissionMask.modify) != 0
            updated.canCopy = (ownerMask & BuildStudioPermissionMask.copy) != 0
            updated.canTransfer = (ownerMask & BuildStudioPermissionMask.transfer) != 0
        }
        generalPermissions = updated
    }

    private func applyGeneralProperties() {
        let validation = BuildStudioGeneralValidator.validate(
            draft: generalDraft,
            permissions: resolvedGeneralPermissions,
            rawSalePriceText: generalDraft.forSale ? salePriceText : nil
        )
        switch validation {
        case .failure(let errorStatus):
            status = errorStatus
        case .success(let validated):
            generalDraft.name = validated.name
            generalDraft.descriptionText = validated.descriptionText
            generalDraft.salePrice = validated.salePrice
            salePriceText = "\(validated.salePrice)"
            generalApplyInFlight = true
            Task { @MainActor in
                defer { generalApplyInFlight = false }
                if let onApplyGeneralUpdate {
                    let outcome = await onApplyGeneralUpdate(target.localId, target.objectId, validated)
                    if outcome.dispatched {
                        if let refreshed = outcome.refreshedDraft {
                            generalDraft = refreshed
                            salePriceText = "\(refreshed.salePrice)"
                        }
                        status = BuildStudioStatus(
                            message: "Updated General object properties.",
                            isError: false
                        )
                    } else {
                        status = BuildStudioStatus(
                            message: "Could not apply General object properties.",
                            isError: true
                        )
                    }
                    return
                }
                let result = await commerceInventoryStore.applyObjectGeneralProperties(
                    localId: target.localId,
                    objectId: target.objectId,
                    update: validated
                )
                if result.dispatched {
                    if let refreshedSale = result.refreshedSaleMetadata {
                        applyGeneralMetadata(refreshedSale)
                    } else if let refreshedWorld = result.refreshedWorldMetadata {
                        applyGeneralWorldMetadata(refreshedWorld)
                    }
                    status = BuildStudioStatus(
                        message: "Updated General object properties.",
                        isError: false
                    )
                } else {
                    status = BuildStudioStatus(
                        message: "Could not apply General object properties. Ensure an active simulator session.",
                        isError: true
                    )
                }
            }
        }
    }

    // MARK: - Object Tab

    private var objectTabSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            if target.localId <= 0 {
                noObjectSelectedCard
            } else {
                Text(L10n.Shell.BuildStudio.transform.key)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)

                if target.isAttachmentMode {
                    HStack(spacing: theme.spacing(.cozy)) {
                        Image(systemName: LinkpointIcons.Comms.attach.systemName)
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                        Text(target.attachmentPointName ?? L10n.Shell.Outfits.attachment.localized(in: locale))
                            .linkpointFont(.footnote, weight: .semibold)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityIdentifier("build_obj_attachment_point_badge")
                }

                vectorTripleRow(
                    title: target.isAttachmentMode ? "Offset (m)" : "Position (m)",
                    xText: $posXText,
                    yText: $posYText,
                    zText: $posZText,
                    prefix: "build_obj_pos"
                )
                vectorTripleRow(
                    title: "Rotation (deg)",
                    xText: $rotXText,
                    yText: $rotYText,
                    zText: $rotZText,
                    prefix: "build_obj_rot"
                )
                vectorTripleRow(
                    title: "Scale (m)",
                    xText: $scaleXText,
                    yText: $scaleYText,
                    zText: $scaleZText,
                    prefix: "build_obj_scale"
                )

                HStack(spacing: theme.spacing(.cozy)) {
                    Button(L10n.Shell.Common.copy.key) {
                        copiedTransform = draftTransform()
                        status = BuildStudioStatus(message: "Copied transform.", isError: false)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: minTouchTarget)
                    .accessibilityIdentifier("build_obj_copy_transform")

                    Button(L10n.Shell.BuildStudio.paste.key) {
                        if let copied = copiedTransform {
                            applyTransformFields(copied)
                            status = BuildStudioStatus(message: "Pasted transform.", isError: false)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(copiedTransform == nil)
                    .frame(minHeight: minTouchTarget)
                    .accessibilityIdentifier("build_obj_paste_transform")

                    Button {
                        commitObjectTransform()
                    } label: {
                        Text(L10n.Shell.BuildStudio.applyTransform.key)
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("build_obj_apply_transform")
                }

                Divider()

                Text(L10n.Shell.BuildStudio.propertiesAndFlags.key)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)

                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.editLinkedParts.localized(in: locale),
                    isOn: $editLinked,
                    accessibilityIdentifier: "build_obj_edit_linked"
                )
                if editLinked && target.linksetParts.count > 1 {
                    let currentPart = target.linksetParts.first(where: { $0.localId == target.localId })
                        ?? target.linksetParts[0]
                    VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                        HStack(spacing: theme.spacing(.cozy)) {
                            Button {
                                if let previous = WorldBuildSelectionState.stepLinkedPart(
                                    in: target.linksetParts,
                                    currentLocalId: target.localId,
                                    delta: -1
                                ) {
                                    onSelectLinkedPart?(previous.localId)
                                }
                            } label: {
                                Label(L10n.Shell.BuildStudio.previousPart.key, systemImage: LinkpointIcons.Nav.chevronLeft.systemName)
                                    .linkpointFont(.caption, weight: .semibold)
                                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                            }
                            .buttonStyle(.bordered)
                            .disabled(onSelectLinkedPart == nil)
                            .accessibilityIdentifier("build_obj_prev_part")

                            Text(
                                L10n.Shell.BuildStudio.linkedPartCounter.formatted(
                                    in: locale,
                                    values: [
                                        "index": "\(currentPart.linkNumber)",
                                        "total": "\(target.linksetParts.count)",
                                    ]
                                )
                            )
                            .linkpointFont(.caption, weight: .semibold)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .frame(minWidth: 72)
                            .accessibilityIdentifier("build_obj_part_counter")

                            Button {
                                if let next = WorldBuildSelectionState.stepLinkedPart(
                                    in: target.linksetParts,
                                    currentLocalId: target.localId,
                                    delta: 1
                                ) {
                                    onSelectLinkedPart?(next.localId)
                                }
                            } label: {
                                Label(L10n.Shell.BuildStudio.nextPart.key, systemImage: LinkpointIcons.Nav.chevronRight.systemName)
                                    .linkpointFont(.caption, weight: .semibold)
                                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                            }
                            .buttonStyle(.bordered)
                            .disabled(onSelectLinkedPart == nil)
                            .accessibilityIdentifier("build_obj_next_part")
                        }

                        Menu {
                            ForEach(target.linksetParts) { part in
                                let rootSuffix = part.isRoot
                                    ? " (\(L10n.Shell.BuildStudio.linkedPartRoot.localized(in: locale)))"
                                    : ""
                                Button {
                                    onSelectLinkedPart?(part.localId)
                                } label: {
                                    if part.localId == target.localId {
                                        Label(
                                            "#\(part.linkNumber) \(part.name)\(rootSuffix)",
                                            systemImage: LinkpointIcons.Status.confirm.systemName
                                        )
                                    } else {
                                        Text("#\(part.linkNumber) \(part.name)\(rootSuffix)")
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: theme.spacing(.cozy)) {
                                Image(systemName: "list.bullet.indent")
                                    .accessibilityHidden(true)
                                Text(L10n.Shell.BuildStudio.linkedPartPicker.key)
                                    .linkpointFont(.subheadline, weight: .medium)
                                Spacer(minLength: 4)
                                Text("#\(currentPart.linkNumber) \(currentPart.name)")
                                    .linkpointFont(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                            .linkpointPadding(.horizontal, .regular)
                        }
                        .buttonStyle(.bordered)
                        .disabled(onSelectLinkedPart == nil)
                        .accessibilityIdentifier("build_obj_part_picker")
                    }
                }
                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.locked.localized(in: locale),
                    isOn: $objectFlags.locked,
                    accessibilityIdentifier: "build_obj_flag_locked"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.physical.localized(in: locale),
                    isOn: $objectFlags.physical,
                    accessibilityIdentifier: "build_obj_flag_physical"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.temporary.localized(in: locale),
                    isOn: $objectFlags.temporary,
                    accessibilityIdentifier: "build_obj_flag_temporary"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.phantom.localized(in: locale),
                    isOn: $objectFlags.phantom,
                    accessibilityIdentifier: "build_obj_flag_phantom"
                )

                Button {
                    let accepted = commerceInventoryStore.updateObjectFlags(
                        localId: target.localId,
                        flags: objectFlags
                    )
                    status = accepted
                        ? BuildStudioStatus(message: "Updated object flags.", isError: false)
                        : BuildStudioStatus(message: "Could not update object flags.", isError: true)
                } label: {
                    Text(L10n.Shell.BuildStudio.applyFlags.key)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("build_obj_apply_flags")

                if !target.isAttachmentMode {
                    Divider()

                    alignAndRulerSection

                    Divider()

                    Text(L10n.Shell.BuildStudio.objectVerbs.key)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 120), spacing: 8)],
                        spacing: 8
                    ) {
                        Button {
                            performDuplicate()
                        } label: {
                            Label(L10n.Shell.BuildStudio.duplicate.key, systemImage: "plus.square.on.square")
                                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("build_obj_duplicate")

                        Button {
                            performLink()
                        } label: {
                            Label(
                                L10n.Shell.BuildStudio.linkCount.formatted(
                                    in: locale,
                                    values: ["count": "\(target.selectedLocalIds.count)"]
                                ),
                                systemImage: LinkpointIcons.Action.linkSlurl.systemName
                            )
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                        }
                        .buttonStyle(.bordered)
                        .disabled(target.selectedLocalIds.count < 2 || editLinked)
                        .accessibilityIdentifier("build_obj_link")

                        Button(role: .destructive) {
                            let count = target.selectedLocalIds.isEmpty ? 1 : target.selectedLocalIds.count
                            pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
                                .unlinkSelectedPrims,
                                name: target.label,
                                count: count
                            ) {
                                performUnlink()
                            }
                        } label: {
                            Label(L10n.Shell.BuildStudio.unlink.key, systemImage: LinkpointIcons.Action.unlink.systemName)
                                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("build_obj_unlink")

                        Button {
                            performDeRez(.take)
                        } label: {
                            Label(L10n.Shell.BuildStudio.take.key, systemImage: "tray.and.arrow.down")
                                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("build_obj_take")

                        Button {
                            performDeRez(.takeCopy)
                        } label: {
                            Label(L10n.Shell.BuildStudio.takeCopy.key, systemImage: "doc.on.doc")
                                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("build_obj_take_copy")
                    }

                    Divider()

                    Text(L10n.Shell.BuildStudio.oxpBackupSection.key)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 140), spacing: 8)],
                        spacing: 8
                    ) {
                        Button {
                            showingOxpExportSheet = true
                        } label: {
                            Label(
                                L10n.Shell.BuildStudio.oxpExportAction.key,
                                systemImage: LinkpointIcons.Action.share.systemName
                            )
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("build_obj_export_oxp")

                        Button {
                            showingOxpFileImporter = true
                        } label: {
                            Label(
                                L10n.Shell.BuildStudio.oxpImportAction.key,
                                systemImage: LinkpointIcons.Action.save.systemName
                            )
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("build_obj_import_oxp")
                    }
                }
            }
        }
    }

    private var alignAndRulerSection: some View {
        let canAlignSelection = target.selectedLocalIds.count >= 2 && !target.isAttachmentMode
        let snapBinding = Binding<WorldGizmoSnapConfig>(
            get: { gizmoSnap },
            set: { updated in
                let clamped = updated.clamped()
                gizmoSnap = clamped
                clamped.savePersisted()
                onUpdateGizmoSnap?(clamped)
            }
        )

        return VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            Text(L10n.Shell.BuildStudio.alignObjects.key)
                .linkpointFont(.headline)
                .linkpointHeading(.h2)

            if !canAlignSelection {
                Text(L10n.Shell.BuildStudio.alignSelectTwoHint.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }

            ForEach(WorldGizmoAxis.allCases) { axis in
                let axisTitle = axisLabel(axis)
                HStack(spacing: theme.spacing(.compact)) {
                    Text(axisTitle)
                        .linkpointFont(.caption, weight: .bold)
                        .frame(width: 22, alignment: .leading)

                    ForEach(WorldGizmoAlignOperation.allCases) { op in
                        let opLabel = alignOperationTitle(op)
                        Button {
                            performAlign(axis: axis, operation: op)
                        } label: {
                            Text(opLabel)
                                .linkpointFont(.caption, weight: .semibold)
                                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                        }
                        .buttonStyle(.bordered)
                        .disabled(!canAlignSelection)
                        .accessibilityLabel(
                            L10n.Shell.BuildStudio.alignAxisA11y.formatted(
                                in: locale,
                                values: [
                                    "axis": axisTitle,
                                    "operation": opLabel,
                                ]
                            )
                        )
                        .accessibilityIdentifier("build_obj_align_\(axis.rawValue)_\(op.rawValue)")
                    }
                }
            }

            Divider()

            Text(L10n.Shell.BuildStudio.rulerAndGrid.key)
                .linkpointFont(.headline)
                .linkpointHeading(.h2)

            HStack(spacing: theme.spacing(.compact)) {
                ForEach(WorldGizmoRulerMode.allCases) { mode in
                    let selected = gizmoSnap.rulerMode == mode
                    Button {
                        var next = gizmoSnap
                        next.rulerMode = mode
                        snapBinding.wrappedValue = next
                    } label: {
                        Text(rulerModeTitle(mode))
                            .linkpointFont(.caption, weight: .semibold)
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .tint(selected ? Color.accentColor : .secondary)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("build_obj_ruler_\(mode.rawValue)")
                }
            }

            AccessibleSwitchRow(
                title: L10n.Shell.BuildStudio.snapToGrid.localized(in: locale),
                isOn: Binding(
                    get: { gizmoSnap.enabled },
                    set: { enabled in
                        var next = gizmoSnap
                        next.enabled = enabled
                        snapBinding.wrappedValue = next
                    }
                ),
                accessibilityIdentifier: "build_obj_grid_snap_toggle"
            )

            Button {
                showingGridOptionsPopover = true
            } label: {
                Label(L10n.Shell.BuildStudio.gridOptions.key, systemImage: LinkpointIcons.System.slidersHorizontal.systemName)
                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(L10n.Shell.BuildStudio.gridOptionsA11y.key)
            .accessibilityIdentifier("build_obj_grid_options")
            .popover(isPresented: $showingGridOptionsPopover) {
                BuildStudioGridOptionsView(
                    snap: snapBinding,
                    selectedLocalId: target.localId
                )
            }
            .popoverCloseAudio(
                isPresented: showingGridOptionsPopover
            )
        }
    }

    private func axisLabel(_ axis: WorldGizmoAxis) -> String {
        switch axis {
        case .x: return "X"
        case .y: return "Y"
        case .z: return "Z"
        }
    }

    private func alignOperationTitle(_ operation: WorldGizmoAlignOperation) -> String {
        switch operation {
        case .min: return L10n.Shell.BuildStudio.alignMin.localized(in: locale)
        case .center: return L10n.Shell.BuildStudio.alignCenter.localized(in: locale)
        case .max: return L10n.Shell.BuildStudio.alignMax.localized(in: locale)
        case .pack: return L10n.Shell.BuildStudio.alignPack.localized(in: locale)
        }
    }

    private func rulerModeTitle(_ mode: WorldGizmoRulerMode) -> String {
        switch mode {
        case .world: return L10n.Shell.BuildStudio.rulerWorld.localized(in: locale)
        case .local: return L10n.Shell.BuildStudio.rulerLocal.localized(in: locale)
        case .reference: return L10n.Shell.BuildStudio.rulerReference.localized(in: locale)
        }
    }

    private func performAlign(axis: WorldGizmoAxis, operation: WorldGizmoAlignOperation) {
        guard target.selectedLocalIds.count >= 2, !target.isAttachmentMode else { return }
        if let onAlignSelection {
            let outcome = onAlignSelection(axis, operation)
            status = outcome.status
            if let updated = outcome.updatedPrimaryTransform {
                applyTransformFields(updated)
            }
        } else {
            status = BuildStudioStatus(message: "Alignment requires an active 3D viewport.", isError: true)
        }
    }

    private func vectorTripleRow(
        title: String,
        xText: Binding<String>,
        yText: Binding<String>,
        zText: Binding<String>,
        prefix: String
    ) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
            Text(title)
                .linkpointFont(.caption, weight: .semibold)
                .foregroundStyle(.secondary)
            HStack(spacing: theme.spacing(.cozy)) {
                // Bevel per-field adoption
                // (session s2177): the
                // BuildStudio vector triple
                // X well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, the
                // row carries no disabled
                // gate), host on the field
                // control inside the
                // min-height frame, caption
                // label outside the
                // overlay, per field not
                // to the card. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // X binding, identifier,
                // rounded-border style and
                // Y/Z siblings untouched.
                AccessibleLabeledTextField(
                    "X", text: xText,
                    accessibilityIdentifier: "\(prefix)_x",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall)
                    .textFieldStyle(.roundedBorder)
                // Bevel per-field adoption
                // (mirror c1223): the
                // BuildStudio vector triple
                // Y well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, the
                // row carries no disabled
                // gate), host on the field
                // control inside the
                // min-height frame, caption
                // label outside the
                // overlay, per field not
                // to the card. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // Y binding, identifier,
                // rounded-border style and
                // X/Z siblings untouched.
                AccessibleLabeledTextField(
                    "Y", text: yText,
                    accessibilityIdentifier: "\(prefix)_y",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall)
                    .textFieldStyle(.roundedBorder)
                // Bevel per-field adoption
                // (session s2178): the
                // BuildStudio vector triple
                // Z well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, the
                // row carries no disabled
                // gate), host on the field
                // control inside the
                // min-height frame, caption
                // label outside the
                // overlay, per field not
                // to the card. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // Z binding, identifier,
                // rounded-border style and
                // X/Y siblings untouched.
                // This completes the
                // labeled fields in
                // BuildStudioSheetView.
                AccessibleLabeledTextField(
                    "Z", text: zText,
                    accessibilityIdentifier: "\(prefix)_z",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private func parseFiniteFloat(_ text: String, fallback: Float) -> Float? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return fallback.isFinite ? fallback : nil
        }
        guard let parsed = Float(trimmed), parsed.isFinite else { return nil }
        return parsed
    }

    private func validatedDraftTransform() -> BuildStudioObjectTransform? {
        guard let px = parseFiniteFloat(posXText, fallback: target.initialTransform.position.x),
              let py = parseFiniteFloat(posYText, fallback: target.initialTransform.position.y),
              let pz = parseFiniteFloat(posZText, fallback: target.initialTransform.position.z),
              let rx = parseFiniteFloat(rotXText, fallback: target.initialTransform.rotationDegrees.x),
              let ry = parseFiniteFloat(rotYText, fallback: target.initialTransform.rotationDegrees.y),
              let rz = parseFiniteFloat(rotZText, fallback: target.initialTransform.rotationDegrees.z),
              let sx = parseFiniteFloat(scaleXText, fallback: target.initialTransform.scale.x),
              let sy = parseFiniteFloat(scaleYText, fallback: target.initialTransform.scale.y),
              let sz = parseFiniteFloat(scaleZText, fallback: target.initialTransform.scale.z) else {
            return nil
        }
        let transform = BuildStudioObjectTransform(
            position: SIMD3<Float>(px, py, pz),
            rotationDegrees: SIMD3<Float>(rx, ry, rz),
            scale: SIMD3<Float>(sx, sy, sz),
            coordinateSpace: target.coordinateSpace
        )
        return transform.hasFiniteComponents ? transform : nil
    }

    private func draftTransform() -> BuildStudioObjectTransform {
        validatedDraftTransform() ?? BuildStudioObjectTransform(
            position: target.initialTransform.position,
            rotationDegrees: target.initialTransform.rotationDegrees,
            scale: target.initialTransform.scale,
            coordinateSpace: target.coordinateSpace
        )
    }

    private func applyTransformFields(_ transform: BuildStudioObjectTransform) {
        posXText = String(format: "%.3f", transform.position.x)
        posYText = String(format: "%.3f", transform.position.y)
        posZText = String(format: "%.3f", transform.position.z)
        rotXText = String(format: "%.1f", transform.rotationDegrees.x)
        rotYText = String(format: "%.1f", transform.rotationDegrees.y)
        rotZText = String(format: "%.1f", transform.rotationDegrees.z)
        scaleXText = String(format: "%.3f", transform.scale.x)
        scaleYText = String(format: "%.3f", transform.scale.y)
        scaleZText = String(format: "%.3f", transform.scale.z)
    }

    private func commitObjectTransform() {
        var effectivePerms = target.permissions
        effectivePerms.isLocked = objectFlags.locked
        if let denial = effectivePerms.modifyDenialStatus() {
            status = denial
            return
        }
        guard let transform = validatedDraftTransform() else {
            status = BuildStudioStatus(message: "Enter valid finite numeric transform values.", isError: true)
            return
        }
        applyTransformFields(transform)
        let accepted = commerceInventoryStore.updateObjectTransform(
            localId: target.localId,
            transform: transform,
            isLinkedChild: editLinked
        )
        if accepted {
            onObjectTransformCommitted?(target.localId, transform)
            status = BuildStudioStatus(message: "Applied transform to \(target.label).", isError: false)
        } else {
            status = BuildStudioStatus(message: "Simulator rejected transform update.", isError: true)
        }
    }

    private func performDuplicate() {
        if let denial = target.permissions.copyDenialStatus() {
            status = denial
            return
        }
        let ids = target.selectedLocalIds.isEmpty ? [target.localId] : target.selectedLocalIds
        let accepted = commerceInventoryStore.duplicateObjects(localIds: ids)
        status = accepted
            ? BuildStudioStatus(message: "Duplicated \(ids.count) object(s).", isError: false)
            : BuildStudioStatus(message: "Could not duplicate selection.", isError: true)
    }

    private func performLink() {
        guard target.selectedLocalIds.count >= 2 else { return }
        let accepted = commerceInventoryStore.linkObjects(localIds: target.selectedLocalIds)
        status = accepted
            ? BuildStudioStatus(message: "Linked \(target.selectedLocalIds.count) objects.", isError: false)
            : BuildStudioStatus(message: "Could not link objects.", isError: true)
    }

    private func resolvedOxpBackupClosures() -> OxpBackupUiClosures {
        if let oxpBackupClosures {
            return oxpBackupClosures
        }
        let anchor = target.initialTransform.position
        return OxpBackupLiveAdapter.makeClosures(
            target: target,
            store: commerceInventoryStore,
            selfId: commerceInventoryStore.selfId,
            policyMode: .secondLife,
            regionName: "",
            gridName: "",
            authorName: "",
            anchorPosition: {
                OxpVec3(x: Double(anchor.x), y: Double(anchor.y), z: Double(anchor.z))
            },
            scenePrimsProvider: { [] }
        )
    }

    private func handleOxpFileImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            status = BuildStudioStatus(
                message: "Could not open .oxp file: \(error.localizedDescription)",
                isError: true
            )
        case .success(let urls):
            guard let url = urls.first else { return }
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let values = try url.resourceValues(forKeys: [.fileSizeKey])
                if let fileSize = values.fileSize, Int64(fileSize) > OxpArchiveLimits.maxArchiveBytes {
                    status = BuildStudioStatus(
                        message: OxpArchiveError.archiveTooLarge(
                            actual: Int64(fileSize),
                            max: OxpArchiveLimits.maxArchiveBytes
                        ).userFacingDescription,
                        isError: true
                    )
                    return
                }
                let data = try Data(contentsOf: url)
                pendingOxpImportData = data
                showingOxpImportSheet = true
            } catch {
                status = BuildStudioStatus(
                    message: "Could not read .oxp file: \(error.localizedDescription)",
                    isError: true
                )
            }
        }
    }

    private func performUnlink() {
        let ids = target.selectedLocalIds.isEmpty ? [target.localId] : target.selectedLocalIds
        let accepted = commerceInventoryStore.delinkObjects(localIds: ids)
        status = accepted
            ? BuildStudioStatus(message: "Unlinked selection.", isError: false)
            : BuildStudioStatus(message: "Could not unlink selection.", isError: true)
    }

    private func performDeRez(_ action: BuildStudioDeRezAction) {
        if let denial = target.permissions.takeDenialStatus(action: action) {
            status = denial
            return
        }
        let ids = target.selectedLocalIds.isEmpty ? [target.localId] : target.selectedLocalIds
        let accepted = commerceInventoryStore.deRezObjects(localIds: ids, action: action)
        status = accepted
            ? BuildStudioStatus(message: "\(action.label) sent for \(ids.count) object(s).", isError: false)
            : BuildStudioStatus(message: "Could not \(action.label.lowercased()) object.", isError: true)
    }

    // MARK: - Shape Tab

    private var primTypeBinding: Binding<BuildStudioPrimType?> {
        Binding(
            get: { shapeDraft.primType },
            set: { newType in
                guard let newType else { return }
                shapeDraft.applyPrimType(newType)
            }
        )
    }

    private var hollowShapeBinding: Binding<BuildStudioHollowShape> {
        Binding(
            get: { shapeDraft.hollowShape },
            set: { shapeDraft.applyHollowShape($0) }
        )
    }

    private var shapeTabSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            if target.localId <= 0 {
                noObjectSelectedCard
            } else {
                Text(L10n.Shell.BuildStudio.primShapeParameters.key)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)

                Picker(L10n.Shell.BuildStudio.buildingBlockType.key, selection: primTypeBinding) {
                    if shapeDraft.primType == nil {
                        Text(L10n.Shell.BuildStudio.customPrimType.key)
                            .tag(BuildStudioPrimType?.none)
                    }
                    ForEach(BuildStudioPrimType.allCases) { primType in
                        Text(primType.label).tag(Optional(primType))
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: minTouchTarget)
                .accessibilityIdentifier("build_shape_prim_type")

                if shapeDraft.usesLinearSliceSemantics {
                    sliderRow(title: "Path Cut Begin", value: $shapeDraft.profileBegin, range: 0 ... 0.98, format: "%.2f")
                    sliderRow(title: "Path Cut End", value: $shapeDraft.profileEnd, range: 0.02 ... 1.0, format: "%.2f")
                } else {
                    sliderRow(title: "Path Cut Begin", value: $shapeDraft.pathBegin, range: 0 ... 0.98, format: "%.2f")
                    sliderRow(title: "Path Cut End", value: $shapeDraft.pathEnd, range: 0.02 ... 1.0, format: "%.2f")
                }

                sliderRow(title: "Hollow", value: $shapeDraft.profileHollow, range: 0 ... 0.95, format: "%.2f")

                Picker(L10n.Shell.BuildStudio.hollowShape.key, selection: hollowShapeBinding) {
                    ForEach(BuildStudioHollowShape.allCases) { shape in
                        Text(shape.label).tag(shape)
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: minTouchTarget)
                .accessibilityIdentifier("build_shape_hollow_shape")

                sliderRow(title: "Twist Begin (°)", value: $shapeDraft.twistBeginDegrees, range: -180 ... 180, format: "%.0f°")
                sliderRow(title: "Twist End (°)", value: $shapeDraft.twistEndDegrees, range: -180 ... 180, format: "%.0f°")

                if shapeDraft.supportsHoleSize {
                    sliderRow(title: "Hole Size X", value: $shapeDraft.holeSizeX, range: 0.05 ... 1.0, format: "%.2f")
                    sliderRow(title: "Hole Size Y", value: $shapeDraft.holeSizeY, range: 0.05 ... 0.50, format: "%.2f")
                }

                if shapeDraft.supportsTaper {
                    sliderRow(title: "Taper X", value: $shapeDraft.taperX, range: -1 ... 1, format: "%.2f")
                    sliderRow(title: "Taper Y", value: $shapeDraft.taperY, range: -1 ... 1, format: "%.2f")
                }

                if shapeDraft.supportsTopShear {
                    sliderRow(title: "Top Shear X", value: $shapeDraft.shearX, range: -0.5 ... 0.5, format: "%.2f")
                    sliderRow(title: "Top Shear Y", value: $shapeDraft.shearY, range: -0.5 ... 0.5, format: "%.2f")
                }

                if shapeDraft.usesLinearSliceSemantics {
                    sliderRow(title: shapeDraft.secondaryCutBeginTitle, value: $shapeDraft.pathBegin, range: 0 ... 0.98, format: "%.2f")
                    sliderRow(title: shapeDraft.secondaryCutEndTitle, value: $shapeDraft.pathEnd, range: 0.02 ... 1.0, format: "%.2f")
                } else {
                    sliderRow(title: shapeDraft.secondaryCutBeginTitle, value: $shapeDraft.profileBegin, range: 0 ... 0.98, format: "%.2f")
                    sliderRow(title: shapeDraft.secondaryCutEndTitle, value: $shapeDraft.profileEnd, range: 0.02 ... 1.0, format: "%.2f")
                }

                if shapeDraft.supportsRevolutions {
                    sliderRow(title: "Revolutions", value: $shapeDraft.revolutions, range: 1 ... 4, format: "%.2f")
                }

                if shapeDraft.supportsRadiusOffset {
                    sliderRow(title: "Radius Offset", value: $shapeDraft.radiusOffset, range: -1 ... 1, format: "%.2f")
                }

                if shapeDraft.supportsSkew {
                    sliderRow(title: "Skew", value: $shapeDraft.skew, range: -0.95 ... 0.95, format: "%.2f")
                }

                Button {
                    let clamped = shapeDraft.clamped()
                    shapeDraft = clamped
                    let accepted = commerceInventoryStore.updateObjectShape(
                        localId: target.localId,
                        shape: clamped
                    )
                    status = accepted
                        ? BuildStudioStatus(message: "Applied prim shape parameters.", isError: false)
                        : BuildStudioStatus(message: "Could not apply prim shape.", isError: true)
                } label: {
                    Text(L10n.Shell.BuildStudio.applyShape.key)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("build_shape_apply")
            }
        }
    }

    // MARK: - Features Tab

    private var featuresTabSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            if target.localId <= 0 {
                noObjectSelectedCard
            } else {
                let modifyDenial = resolvedGeneralPermissions.modifyDenialStatus()
                let canEdit = modifyDenial == nil

                Text(L10n.Shell.BuildStudio.featuresTitle.key)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)

                if let modifyDenial {
                    BuildStudioStatusBanner(status: modifyDenial)
                }

                // Copy / Paste Features actions
                HStack(spacing: theme.spacing(.cozy)) {
                    Button {
                        copyFeatures()
                    } label: {
                        Label(L10n.Shell.BuildStudio.copyFeatures.key, systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("build_features_copy")

                    Button {
                        pasteFeatures()
                    } label: {
                        Label(L10n.Shell.BuildStudio.pasteFeatures.key, systemImage: "doc.on.clipboard")
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canEdit || commerceInventoryStore.copiedFeaturesDraft == nil)
                    .accessibilityIdentifier("build_features_paste")
                }

                Divider()

                // Animated Mesh
                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.animatedMesh.localized(in: locale),
                    isOn: $featuresDraft.animatedMesh,
                    accessibilityIdentifier: "build_features_animated_mesh"
                )
                .disabled(!canEdit)

                Divider()

                // Flexible Path
                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.flexiblePath.localized(in: locale),
                    isOn: $featuresDraft.flexibleEnabled,
                    accessibilityIdentifier: "build_features_flexible_enabled"
                )
                .disabled(!canEdit)

                if featuresDraft.flexibleEnabled {
                    featuresFlexibleControls(canEdit: canEdit)
                }

                Divider()

                // Point Light & Projection
                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.pointLight.localized(in: locale),
                    isOn: lightEnabledBinding,
                    accessibilityIdentifier: "build_features_light_enabled"
                )
                .disabled(!canEdit)

                if featuresDraft.lightEnabled {
                    featuresLightControls(canEdit: canEdit)
                }

                Divider()

                // Reflection Probe
                AccessibleSwitchRow(
                    title: L10n.Shell.BuildStudio.reflectionProbe.localized(in: locale),
                    isOn: $featuresDraft.reflectionProbeEnabled,
                    accessibilityIdentifier: "build_features_reflection_probe_enabled"
                )
                .disabled(!canEdit)

                if featuresDraft.reflectionProbeEnabled {
                    featuresReflectionProbeControls(canEdit: canEdit)
                }

                Divider()

                // Physics Shape Type & Properties
                Text(L10n.Shell.BuildStudio.physicsProperties.key)
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)

                Picker(L10n.Shell.BuildStudio.physicsShapeType.key, selection: $featuresDraft.physics.shapeType) {
                    ForEach(BuildStudioPhysicsShapeType.allCases) { shapeType in
                        Text(shapeType.label).tag(shapeType)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: minTouchTarget)
                .disabled(!canEdit)
                .accessibilityIdentifier("build_features_physics_shape")

                AccessibleLabeledSlider(
                    label: L10n.Shell.BuildStudio.gravity.localized(in: locale),
                    value: $featuresDraft.physics.gravityMultiplier,
                    range: BuildStudioPhysicsProperties.minGravityMultiplier ... BuildStudioPhysicsProperties.maxGravityMultiplier,
                    accessibilityIdentifier: "build_features_physics_gravity",
                    formatValue: { String(format: "%.2f", $0) }
                )
                .disabled(!canEdit)

                AccessibleLabeledSlider(
                    label: L10n.Shell.BuildStudio.friction.localized(in: locale),
                    value: $featuresDraft.physics.friction,
                    range: BuildStudioPhysicsProperties.minFriction ... BuildStudioPhysicsProperties.maxFriction,
                    accessibilityIdentifier: "build_features_physics_friction",
                    formatValue: { String(format: "%.2f", $0) }
                )
                .disabled(!canEdit)

                AccessibleLabeledSlider(
                    label: L10n.Shell.BuildStudio.density.localized(in: locale),
                    value: $featuresDraft.physics.density,
                    range: BuildStudioPhysicsProperties.minDensity ... BuildStudioPhysicsProperties.maxDensity,
                    accessibilityIdentifier: "build_features_physics_density",
                    formatValue: { String(format: "%.0f", $0) }
                )
                .disabled(!canEdit)

                AccessibleLabeledSlider(
                    label: L10n.Shell.BuildStudio.restitution.localized(in: locale),
                    value: $featuresDraft.physics.restitution,
                    range: BuildStudioPhysicsProperties.minRestitution ... BuildStudioPhysicsProperties.maxRestitution,
                    accessibilityIdentifier: "build_features_physics_restitution",
                    formatValue: { String(format: "%.2f", $0) }
                )
                .disabled(!canEdit)

                Divider()

                // Physical Material
                Picker(L10n.Shell.BuildStudio.physicalMaterial.key, selection: $featuresDraft.physicalMaterial) {
                    ForEach(BuildStudioPhysicalMaterial.allCases) { material in
                        Text(material.label).tag(material)
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: minTouchTarget)
                .disabled(!canEdit)
                .accessibilityIdentifier("build_features_physical_material")

                Button {
                    applyFeatures()
                } label: {
                    Text(L10n.Shell.BuildStudio.applyFeatures.key)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canEdit)
                .accessibilityIdentifier("build_features_apply")
            }
        }
    }

    @ViewBuilder
    private func featuresFlexibleControls(canEdit: Bool) -> some View {
        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.softness.localized(in: locale),
            value: flexibleSoftnessBinding,
            range: Float(FlexibleParams.minSoftness) ... Float(FlexibleParams.maxSoftness),
            accessibilityIdentifier: "build_features_flex_softness",
            formatValue: { String(format: "%.0f", $0) }
        )
        .disabled(!canEdit)

        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.gravity.localized(in: locale),
            value: $featuresDraft.flexible.gravity,
            range: FlexibleParams.minGravity ... FlexibleParams.maxGravity,
            accessibilityIdentifier: "build_features_flex_gravity",
            formatValue: { String(format: "%.1f", $0) }
        )
        .disabled(!canEdit)

        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.drag.localized(in: locale),
            value: $featuresDraft.flexible.drag,
            range: FlexibleParams.minDrag ... FlexibleParams.maxDrag,
            accessibilityIdentifier: "build_features_flex_drag",
            formatValue: { String(format: "%.1f", $0) }
        )
        .disabled(!canEdit)

        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.wind.localized(in: locale),
            value: $featuresDraft.flexible.wind,
            range: FlexibleParams.minWind ... FlexibleParams.maxWind,
            accessibilityIdentifier: "build_features_flex_wind",
            formatValue: { String(format: "%.1f", $0) }
        )
        .disabled(!canEdit)

        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.tension.localized(in: locale),
            value: $featuresDraft.flexible.tension,
            range: FlexibleParams.minTension ... FlexibleParams.maxTension,
            accessibilityIdentifier: "build_features_flex_tension",
            formatValue: { String(format: "%.1f", $0) }
        )
        .disabled(!canEdit)

        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.forceX.localized(in: locale),
            value: $featuresDraft.flexible.force.x,
            range: FlexibleParams.minForce ... FlexibleParams.maxForce,
            accessibilityIdentifier: "build_features_flex_force_x",
            formatValue: { String(format: "%.2f", $0) }
        )
        .disabled(!canEdit)

        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.forceY.localized(in: locale),
            value: $featuresDraft.flexible.force.y,
            range: FlexibleParams.minForce ... FlexibleParams.maxForce,
            accessibilityIdentifier: "build_features_flex_force_y",
            formatValue: { String(format: "%.2f", $0) }
        )
        .disabled(!canEdit)

        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.forceZ.localized(in: locale),
            value: $featuresDraft.flexible.force.z,
            range: FlexibleParams.minForce ... FlexibleParams.maxForce,
            accessibilityIdentifier: "build_features_flex_force_z",
            formatValue: { String(format: "%.2f", $0) }
        )
        .disabled(!canEdit)
    }

    @ViewBuilder
    private func featuresLightControls(canEdit: Bool) -> some View {
        ColorPicker(
            L10n.Shell.BuildStudio.lightColor.key,
            selection: lightColorBinding,
            supportsOpacity: false
        )
        .frame(minHeight: minTouchTarget)
        .disabled(!canEdit)
        .accessibilityIdentifier("build_features_light_color")

        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.intensity.localized(in: locale),
            value: lightIntensityBinding,
            range: 0 ... 1,
            accessibilityIdentifier: "build_features_light_intensity",
            formatValue: { String(format: "%.2f", $0) }
        )
        .disabled(!canEdit)

        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.radius.localized(in: locale),
            value: lightRadiusBinding,
            range: lightMinRadius ... lightMaxRadius,
            accessibilityIdentifier: "build_features_light_radius",
            formatValue: { String(format: "%.2f m", $0) }
        )
        .disabled(!canEdit)

        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.falloff.localized(in: locale),
            value: lightFalloffBinding,
            range: lightMinFalloff ... lightMaxFalloff,
            accessibilityIdentifier: "build_features_light_falloff",
            formatValue: { String(format: "%.2f", $0) }
        )
        .disabled(!canEdit)

        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.cutoff.localized(in: locale),
            value: lightCutoffBinding,
            range: lightMinCutoff ... lightMaxCutoff,
            accessibilityIdentifier: "build_features_light_cutoff",
            formatValue: { String(format: "%.0f°", $0) }
        )
        .disabled(!canEdit)

        assetSelectorCard(
            icon: "flashlight.on.fill",
            displayName: resolvedLightProjectionDisplayName,
            uuidText: $lightProjectionUuidText,
            manualExpanded: $showLightProjectionManualUuid,
            errorText: lightProjectionUuidError,
            cardIdentifier: "build_features_light_projection_card",
            nameIdentifier: "build_features_light_projection_name",
            browseIdentifier: "build_features_light_projection_browse",
            toggleIdentifier: "build_features_light_projection_manual_toggle",
            fieldIdentifier: "build_features_light_projection_uuid",
            fieldLabel: "Projection Texture UUID",
            onUuidEdited: {
                pickedLightProjectionName = nil
                lightProjectionUuidError = nil
                syncLightProjectionFromText()
            },
            onBrowse: {
                activeAssetPicker = BuildStudioAssetPickerRequest(
                    assetType: InventoryAssetPickerLogic.assetTexture,
                    title: "Select Projection Texture",
                    onPicked: { assetId, itemName in
                        lightProjectionUuidText = assetId.uuidString.lowercased()
                        pickedLightProjectionName = itemName
                        lightProjectionUuidError = nil
                        featuresDraft.lightImage = LightImageParams(
                            texture: assetId,
                            fov: featuresDraft.lightImage.fov,
                            focus: featuresDraft.lightImage.focus,
                            ambiance: featuresDraft.lightImage.ambiance
                        )
                    }
                )
            }
        )
        .disabled(!canEdit)

        if featuresDraft.lightImage.isSpotlight {
            Button(L10n.Shell.BuildStudio.clearProjection.key) {
                lightProjectionUuidText = ""
                pickedLightProjectionName = nil
                lightProjectionUuidError = nil
                featuresDraft.lightImage = LightImageParams(
                    texture: nil,
                    fov: featuresDraft.lightImage.fov,
                    focus: featuresDraft.lightImage.focus,
                    ambiance: featuresDraft.lightImage.ambiance
                )
            }
            .buttonStyle(.bordered)
            .frame(minHeight: minTouchTarget)
            .disabled(!canEdit)
            .accessibilityIdentifier("build_features_light_projection_clear")

            AccessibleLabeledSlider(
                label: L10n.Shell.BuildStudio.fov.localized(in: locale),
                value: lightFovBinding,
                range: BuildStudioFeaturesDraft.minLightImageFov ... BuildStudioFeaturesDraft.maxLightImageFov,
                accessibilityIdentifier: "build_features_light_fov",
                formatValue: { String(format: "%.2f", $0) }
            )
            .disabled(!canEdit)

            AccessibleLabeledSlider(
                label: L10n.Shell.BuildStudio.focus.localized(in: locale),
                value: lightFocusBinding,
                range: BuildStudioFeaturesDraft.minLightImageFocus ... BuildStudioFeaturesDraft.maxLightImageFocus,
                accessibilityIdentifier: "build_features_light_focus",
                formatValue: { String(format: "%.1f", $0) }
            )
            .disabled(!canEdit)

            AccessibleLabeledSlider(
                label: L10n.Shell.BuildStudio.ambiance.localized(in: locale),
                value: lightAmbianceBinding,
                range: BuildStudioFeaturesDraft.minLightImageAmbiance ... BuildStudioFeaturesDraft.maxLightImageAmbiance,
                accessibilityIdentifier: "build_features_light_ambiance",
                formatValue: { String(format: "%.2f", $0) }
            )
            .disabled(!canEdit)
        }
    }

    @ViewBuilder
    private func featuresReflectionProbeControls(canEdit: Bool) -> some View {
        Picker(L10n.Shell.BuildStudio.probeVolumeType.key, selection: $featuresDraft.reflectionProbe.volumeType) {
            ForEach(BuildStudioReflectionProbeVolumeType.allCases) { volume in
                Text(volume.label).tag(volume)
            }
        }
        .pickerStyle(.segmented)
        .frame(minHeight: minTouchTarget)
        .disabled(!canEdit)
        .accessibilityIdentifier("build_features_probe_volume")

        AccessibleSwitchRow(
            title: L10n.Shell.BuildStudio.probeDynamic.localized(in: locale),
            isOn: $featuresDraft.reflectionProbe.isDynamic,
            accessibilityIdentifier: "build_features_probe_dynamic"
        )
        .disabled(!canEdit)

        AccessibleSwitchRow(
            title: L10n.Shell.BuildStudio.probeMirror.localized(in: locale),
            isOn: $featuresDraft.reflectionProbe.isMirror,
            accessibilityIdentifier: "build_features_probe_mirror"
        )
        .disabled(!canEdit)

        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.ambiance.localized(in: locale),
            value: $featuresDraft.reflectionProbe.ambiance,
            range: ReflectionProbeParams.minAmbiance ... ReflectionProbeParams.maxAmbiance,
            accessibilityIdentifier: "build_features_probe_ambiance",
            formatValue: { String(format: "%.1f", $0) }
        )
        .disabled(!canEdit)

        AccessibleLabeledSlider(
            label: L10n.Shell.BuildStudio.clipDistance.localized(in: locale),
            value: $featuresDraft.reflectionProbe.clipDistance,
            range: ReflectionProbeParams.minClipDistance ... ReflectionProbeParams.maxClipDistance,
            accessibilityIdentifier: "build_features_probe_clip_distance",
            formatValue: { String(format: "%.1f m", $0) }
        )
        .disabled(!canEdit)
    }

    private var lightEnabledBinding: Binding<Bool> {
        Binding(
            get: { featuresDraft.lightEnabled },
            set: { enabled in
                if enabled && !featuresDraft.lightEnabled && !target.initialFeatures.lightEnabled {
                    featuresDraft.light = .buildFloaterDefaults
                }
                featuresDraft.lightEnabled = enabled
            }
        )
    }

    private var flexibleSoftnessBinding: Binding<Float> {
        Binding(
            get: { Float(featuresDraft.flexible.softness) },
            set: { newValue in
                let rounded = Int(newValue.rounded())
                featuresDraft.flexible.softness = min(max(rounded, FlexibleParams.minSoftness), FlexibleParams.maxSoftness)
            }
        )
    }

    private var lightColorBinding: Binding<Color> {
        Binding(
            get: {
                Color(
                    red: featuresDraft.light.colorR,
                    green: featuresDraft.light.colorG,
                    blue: featuresDraft.light.colorB
                )
            },
            set: { newColor in
                let resolved = newColor.resolve(in: environment)
                featuresDraft.light = BuildStudioFeaturesDraft.clampLight(LightParams(
                    colorR: Double(resolved.red),
                    colorG: Double(resolved.green),
                    colorB: Double(resolved.blue),
                    intensity: featuresDraft.light.intensity,
                    radius: featuresDraft.light.radius,
                    falloff: featuresDraft.light.falloff,
                    cutoff: featuresDraft.light.cutoff
                ))
            }
        )
    }

    private var lightIntensityBinding: Binding<Double> {
        Binding(
            get: { featuresDraft.light.intensity },
            set: { value in
                featuresDraft.light = BuildStudioFeaturesDraft.clampLight(LightParams(
                    colorR: featuresDraft.light.colorR,
                    colorG: featuresDraft.light.colorG,
                    colorB: featuresDraft.light.colorB,
                    intensity: value,
                    radius: featuresDraft.light.radius,
                    falloff: featuresDraft.light.falloff,
                    cutoff: featuresDraft.light.cutoff
                ))
            }
        )
    }

    private var lightRadiusBinding: Binding<Double> {
        Binding(
            get: { featuresDraft.light.radius },
            set: { value in
                featuresDraft.light = BuildStudioFeaturesDraft.clampLight(LightParams(
                    colorR: featuresDraft.light.colorR,
                    colorG: featuresDraft.light.colorG,
                    colorB: featuresDraft.light.colorB,
                    intensity: featuresDraft.light.intensity,
                    radius: value,
                    falloff: featuresDraft.light.falloff,
                    cutoff: featuresDraft.light.cutoff
                ))
            }
        )
    }

    private var lightFalloffBinding: Binding<Double> {
        Binding(
            get: { featuresDraft.light.falloff },
            set: { value in
                featuresDraft.light = BuildStudioFeaturesDraft.clampLight(LightParams(
                    colorR: featuresDraft.light.colorR,
                    colorG: featuresDraft.light.colorG,
                    colorB: featuresDraft.light.colorB,
                    intensity: featuresDraft.light.intensity,
                    radius: featuresDraft.light.radius,
                    falloff: value,
                    cutoff: featuresDraft.light.cutoff
                ))
            }
        )
    }

    private var lightCutoffBinding: Binding<Double> {
        Binding(
            get: { featuresDraft.light.cutoff },
            set: { value in
                featuresDraft.light = BuildStudioFeaturesDraft.clampLight(LightParams(
                    colorR: featuresDraft.light.colorR,
                    colorG: featuresDraft.light.colorG,
                    colorB: featuresDraft.light.colorB,
                    intensity: featuresDraft.light.intensity,
                    radius: featuresDraft.light.radius,
                    falloff: featuresDraft.light.falloff,
                    cutoff: value
                ))
            }
        )
    }

    private var lightFovBinding: Binding<Double> {
        Binding(
            get: { featuresDraft.lightImage.fov },
            set: { value in
                featuresDraft.lightImage = BuildStudioFeaturesDraft.clampLightImage(LightImageParams(
                    texture: featuresDraft.lightImage.texture,
                    fov: value,
                    focus: featuresDraft.lightImage.focus,
                    ambiance: featuresDraft.lightImage.ambiance
                ))
            }
        )
    }

    private var lightFocusBinding: Binding<Double> {
        Binding(
            get: { featuresDraft.lightImage.focus },
            set: { value in
                featuresDraft.lightImage = BuildStudioFeaturesDraft.clampLightImage(LightImageParams(
                    texture: featuresDraft.lightImage.texture,
                    fov: featuresDraft.lightImage.fov,
                    focus: value,
                    ambiance: featuresDraft.lightImage.ambiance
                ))
            }
        )
    }

    private var lightAmbianceBinding: Binding<Double> {
        Binding(
            get: { featuresDraft.lightImage.ambiance },
            set: { value in
                featuresDraft.lightImage = BuildStudioFeaturesDraft.clampLightImage(LightImageParams(
                    texture: featuresDraft.lightImage.texture,
                    fov: featuresDraft.lightImage.fov,
                    focus: featuresDraft.lightImage.focus,
                    ambiance: value
                ))
            }
        )
    }

    private var resolvedLightProjectionDisplayName: String {
        if let pickedLightProjectionName, !pickedLightProjectionName.isEmpty {
            return pickedLightProjectionName
        }
        if let uuid = featuresDraft.lightImage.texture {
            return InventoryAssetPickerLogic.resolveDisplayName(
                for: uuid,
                assetType: InventoryAssetPickerLogic.assetTexture,
                in: snapshot
            )
        }
        return "None"
    }

    private func syncLightProjectionFromText() {
        let trimmed = lightProjectionUuidText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            featuresDraft.lightImage = LightImageParams(
                texture: nil,
                fov: featuresDraft.lightImage.fov,
                focus: featuresDraft.lightImage.focus,
                ambiance: featuresDraft.lightImage.ambiance
            )
            return
        }
        guard let parsed = UUID(uuidString: trimmed) else {
            lightProjectionUuidError = BuildStudioTextureLogic.invalidUuidGuidance
            return
        }
        featuresDraft.lightImage = LightImageParams(
            texture: parsed,
            fov: featuresDraft.lightImage.fov,
            focus: featuresDraft.lightImage.focus,
            ambiance: featuresDraft.lightImage.ambiance
        )
    }

    private func copyFeatures() {
        commerceInventoryStore.copiedFeaturesDraft = featuresDraft.clamped()
        status = BuildStudioStatus(message: "Copied object features.", isError: false)
    }

    private func pasteFeatures() {
        if let denial = resolvedGeneralPermissions.modifyDenialStatus() {
            status = denial
            return
        }
        guard let copied = commerceInventoryStore.copiedFeaturesDraft else { return }
        let clamped = copied.clamped()
        featuresDraft = clamped
        lightProjectionUuidText = clamped.lightImage.texture?.uuidString.lowercased() ?? ""
        pickedLightProjectionName = nil
        lightProjectionUuidError = nil
        status = BuildStudioStatus(message: "Pasted object features.", isError: false)
    }

    private func applyFeatures() {
        if let denial = resolvedGeneralPermissions.modifyDenialStatus() {
            status = denial
            return
        }
        let trimmedProjection = lightProjectionUuidText.trimmingCharacters(in: .whitespacesAndNewlines)
        if featuresDraft.lightEnabled && !trimmedProjection.isEmpty && UUID(uuidString: trimmedProjection) == nil {
            lightProjectionUuidError = BuildStudioTextureLogic.invalidUuidGuidance
            showLightProjectionManualUuid = true
            status = BuildStudioStatus(message: BuildStudioTextureLogic.invalidUuidGuidance, isError: true)
            return
        }
        let clamped = featuresDraft.clamped()
        featuresDraft = clamped
        let accepted = commerceInventoryStore.applyObjectFeatures(
            localId: target.localId,
            flags: objectFlags,
            draft: clamped
        )
        status = accepted
            ? BuildStudioStatus(message: "Applied object features.", isError: false)
            : BuildStudioStatus(message: "Could not apply object features.", isError: true)
    }

    // MARK: - Content Tab

    private var contentTabSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            if target.localId <= 0 {
                noObjectSelectedCard
            } else {
                HStack {
                    Text(L10n.Shell.BuildStudio.objectContents.key)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                    Spacer()
                    Button(L10n.Shell.Common.refresh.key) {
                        refreshContentItems()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: minTouchTarget)
                    .accessibilityIdentifier("build_content_refresh")
                }

                ObjectContentsWorkspaceView(
                    localId: target.localId,
                    objectId: target.objectId,
                    objectTitle: target.label,
                    canModifyObject: target.permissions.canModify,
                    objectLocked: objectFlags.locked || target.permissions.isLocked,
                    showsCopyAndWear: true,
                    showsInlineStatusMessage: false,
                    emptyStateMessage: L10n.Shell.BuildStudio.noContentsLoaded.localized(in: locale),
                    refreshToken: contentRefreshToken,
                    onItemsLoaded: { loaded in
                        contentItems = loaded
                    },
                    onStatusChanged: { message, isError in
                        status = BuildStudioStatus(message: message, isError: isError)
                    }
                )

                let contentGate = ContentsActionsPolicy.CapabilitiesGate.evaluate(
                    hasActiveSession: commerceInventoryStore.hasActiveSession,
                    canModifyObject: target.permissions.canModify,
                    objectLocked: objectFlags.locked || target.permissions.isLocked,
                    capabilities: commerceInventoryStore.baseCapabilities
                )

                HStack(spacing: theme.spacing(.cozy)) {
                    Button {
                        copyAllContentsToInventory()
                    } label: {
                        Label(L10n.Shell.BuildStudio.copyToInventory.key, systemImage: "tray.and.arrow.down")
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!contentGate.canCopy)
                    .accessibilityIdentifier("build_content_copy_all")

                    Button {
                        performDeRez(.take)
                    } label: {
                        Label(L10n.Shell.BuildStudio.take.key, systemImage: LinkpointIcons.Action.downloadFromTop.systemName)
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("build_content_take")
                }
            }
        }
    }

    private func refreshContentItems() {
        guard target.localId > 0 else {
            contentItems = []
            return
        }
        contentRefreshToken += 1
    }

    private func copyAllContentsToInventory() {
        let caps = commerceInventoryStore.baseCapabilities
        guard commerceInventoryStore.hasActiveSession else {
            status = BuildStudioStatus(
                message: "Connect to a simulator session to copy object contents.",
                isError: true
            )
            return
        }
        guard caps.taskInventoryCopy || caps.taskInventory else {
            status = BuildStudioStatus(
                message: "Copying object contents to Inventory is not available in this build yet.",
                isError: true
            )
            return
        }
        if let rootId = commerceInventoryStore.inventorySnapshot.rootId, !contentItems.isEmpty {
            let itemIds = contentItems.map(\.itemId)
            Task { @MainActor in
                let copied = await commerceInventoryStore.copyTaskInventory(
                    localId: target.localId,
                    destinationFolderId: rootId,
                    itemIds: itemIds
                )
                status = copied
                    ? BuildStudioStatus(
                        message: "Copied \(itemIds.count) \(itemIds.count == 1 ? "item" : "items") to Inventory.",
                        isError: false
                    )
                    : BuildStudioStatus(
                        message: "Could not copy contents from \(target.label).",
                        isError: true
                    )
            }
            return
        }
        switch commerceInventoryStore.copyTaskInventoryToInventory(localId: target.localId) {
        case .succeeded(let message):
            status = BuildStudioStatus(message: message, isError: false)
        case .pendingBase(let message), .failed(let message):
            status = BuildStudioStatus(message: message, isError: true)
        case .noSession:
            status = BuildStudioStatus(message: "Not connected to grid.", isError: true)
        }
    }

    private var noObjectSelectedCard: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            Text(L10n.Shell.BuildStudio.noObjectSelected.key)
                .linkpointFont(.headline)
                .linkpointHeading(.h2)
            Text(L10n.Shell.BuildStudio.noObjectSelectedHint.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            Button(L10n.Shell.BuildStudio.goToCreateTab.key) {
                selectedTab = .create
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: minTouchTarget)
            .accessibilityIdentifier("build_go_to_create_tab")
        }
        .linkpointPadding(.regular)
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
    }
}

/// Build Studio multi-select status, sale-type chips, and
/// blank texture name (Android 1436e802; catalog x11 s1687).
/// Per-field degradation as in MicRecorderLabels.
struct BuildStudioSaleAndStatusLabels {
    var blankTextureName = "Blank Texture"
    var multiSelectOn =
        "Multi-select on: tap prims in viewport (last tapped is root)"
    var multiSelectOff = "Multi-select off"
    var saleNone = "Not for sale"
    var saleOriginal = "Original"
    var saleCopy = "Copy"
    var saleContents = "Contents"

    static let english = BuildStudioSaleAndStatusLabels()

    static func localized(in locale: Locale)
        -> BuildStudioSaleAndStatusLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> BuildStudioSaleAndStatusLabels {
        typealias K = L10n.Shell.BuildStudio
        return BuildStudioSaleAndStatusLabels(
            blankTextureName: plain(
                localized(K.blankTextureName),
                key: K.blankTextureName
            ) ?? english.blankTextureName,
            multiSelectOn: plain(
                localized(K.statusMultiSelectOn),
                key: K.statusMultiSelectOn
            ) ?? english.multiSelectOn,
            multiSelectOff: plain(
                localized(K.statusMultiSelectOff),
                key: K.statusMultiSelectOff
            ) ?? english.multiSelectOff,
            saleNone: plain(
                localized(K.saleNone), key: K.saleNone
            ) ?? english.saleNone,
            saleOriginal: plain(
                localized(K.saleOriginal), key: K.saleOriginal
            ) ?? english.saleOriginal,
            saleCopy: plain(
                localized(K.saleCopy), key: K.saleCopy
            ) ?? english.saleCopy,
            saleContents: plain(
                localized(K.saleContents), key: K.saleContents
            ) ?? english.saleContents
        )
    }

    func multiSelectStatus(enabled: Bool) -> String {
        enabled ? multiSelectOn : multiSelectOff
    }

    func saleLabel(for saleType: BuildStudioSaleType) -> String {
        switch saleType {
        case .notForSale: return saleNone
        case .original: return saleOriginal
        case .copy: return saleCopy
        case .contents: return saleContents
        }
    }

    private static func plain(
        _ value: String, key: L10nKey
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}

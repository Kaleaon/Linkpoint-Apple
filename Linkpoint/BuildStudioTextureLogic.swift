// Linkpoint for iOS — Pure-Swift Build Studio texture/PBR logic & Inventory Asset Picker logic.
//
// Brings parity with Linkpoint-Android PR #306 ("Add Build Studio inventory asset picker and
// transactional batch PBR commits") using native Apple/Swift idioms:
// - Face count resolution (prim/mesh/sculpt, DEFAULT_MAX_FACES = 8), face targeting, labels
// - Strict UUID validation for Legacy texture & PBR base material inputs
// - Transactional batch PBR commit helper with optimistic update & snapshot rollback
// - InventoryAssetPickerLogic (Texture/Material filtering, default folder lookup, AT_LINK
//   resolution, loaded-inventory search, cycle-safe breadcrumbs, and display names)

import Foundation

/// Editing mode in Build Studio's Texture/Material inspector.
enum BuildStudioTextureMode: String, CaseIterable, Identifiable, Equatable, Sendable {
    case legacy
    case pbr

    var id: String { rawValue }

    var label: String {
        switch self {
        case .legacy: return "Legacy Texture"
        case .pbr: return "PBR Material"
        }
    }
}

/// The four editable glTF PBR texture slots exposed in Build Studio.
enum PbrTextureSlot: String, CaseIterable, Identifiable, Equatable, Sendable {
    case baseColor
    case normal
    case metallicRoughness
    case emissive

    var id: String { rawValue }

    var label: String {
        switch self {
        case .baseColor: return "Base Color"
        case .normal: return "Normal Map"
        case .metallicRoughness: return "Metallic-Roughness"
        case .emissive: return "Emissive"
        }
    }

    var systemImage: String {
        switch self {
        case .baseColor: return "paintpalette"
        case .normal: return "square.stack.3d.up"
        case .metallicRoughness: return "sparkles"
        case .emissive: return "sun.max"
        }
    }

    var textureSlot: TextureSlot {
        switch self {
        case .baseColor: return .baseColor
        case .normal: return .normal
        case .metallicRoughness: return .metallicRoughness
        case .emissive: return .emissive
        }
    }

    var accessibilityIdentifier: String {
        "build_pbr_slot_\(rawValue)"
    }
}

/// High-level PBR material state on the inspected face.
enum BuildStudioPbrFaceState: Equatable, Sendable {
    case noMaterial
    case baseOnly
    case override

    var label: String {
        switch self {
        case .noMaterial: return "No Material"
        case .baseOnly: return "Base Material"
        case .override: return "PBR Override"
        }
    }
}

/// Immutable snapshot of the PBR material editor state for transactional updates and rollback.
struct BuildStudioPbrEditorState: Equatable, Sendable {
    var baseMaterialId: UUID?
    var metallicFactor: Float
    var roughnessFactor: Float
    var alpha: Float
    var baseColorTextureId: UUID?
    var normalTextureId: UUID?
    var metallicRoughnessTextureId: UUID?
    var emissiveTextureId: UUID?
    var hasOverrides: Bool

    init(
        baseMaterialId: UUID? = nil,
        metallicFactor: Float = 0.0,
        roughnessFactor: Float = 0.5,
        alpha: Float = 1.0,
        baseColorTextureId: UUID? = nil,
        normalTextureId: UUID? = nil,
        metallicRoughnessTextureId: UUID? = nil,
        emissiveTextureId: UUID? = nil,
        hasOverrides: Bool = false
    ) {
        let sanitizedBase = baseMaterialId == BuildStudioAssetPickerPolicy.nilUuid ? nil : baseMaterialId
        self.baseMaterialId = sanitizedBase
        self.metallicFactor = Self.clampUnit(metallicFactor)
        self.roughnessFactor = Self.clampUnit(roughnessFactor)
        self.alpha = Self.clampUnit(alpha)
        self.baseColorTextureId = baseColorTextureId == BuildStudioAssetPickerPolicy.nilUuid ? nil : baseColorTextureId
        self.normalTextureId = normalTextureId == BuildStudioAssetPickerPolicy.nilUuid ? nil : normalTextureId
        self.metallicRoughnessTextureId = metallicRoughnessTextureId == BuildStudioAssetPickerPolicy.nilUuid ? nil : metallicRoughnessTextureId
        self.emissiveTextureId = emissiveTextureId == BuildStudioAssetPickerPolicy.nilUuid ? nil : emissiveTextureId
        self.hasOverrides = sanitizedBase != nil && hasOverrides
    }

    /// True when a valid non-NIL base material is assigned, unlocking PBR override controls.
    var hasBaseMaterial: Bool {
        guard let baseMaterialId else { return false }
        return baseMaterialId != BuildStudioAssetPickerPolicy.nilUuid
    }

    var faceState: BuildStudioPbrFaceState {
        if !hasBaseMaterial { return .noMaterial }
        return hasOverrides ? .override : .baseOnly
    }

    func textureId(for slot: PbrTextureSlot) -> UUID? {
        switch slot {
        case .baseColor: return baseColorTextureId
        case .normal: return normalTextureId
        case .metallicRoughness: return metallicRoughnessTextureId
        case .emissive: return emissiveTextureId
        }
    }

    func updatingTexture(_ assetId: UUID?, for slot: PbrTextureSlot) -> BuildStudioPbrEditorState {
        let sanitized = assetId == BuildStudioAssetPickerPolicy.nilUuid ? nil : assetId
        var copy = self
        switch slot {
        case .baseColor: copy.baseColorTextureId = sanitized
        case .normal: copy.normalTextureId = sanitized
        case .metallicRoughness: copy.metallicRoughnessTextureId = sanitized
        case .emissive: copy.emissiveTextureId = sanitized
        }
        copy.hasOverrides = copy.hasBaseMaterial
        return copy
    }

    private static func clampUnit(_ value: Float) -> Float {
        guard value.isFinite else { return 0.0 }
        return min(max(value, 0.0), 1.0)
    }
}

/// Atomic PBR material edit dispatched through Build Studio's transactional commit pipeline.
enum BuildStudioPbrEdit: Equatable, Sendable {
    case setBaseMaterial(UUID)
    case setMetallic(Float)
    case setRoughness(Float)
    case setAlpha(Float)
    case setTexture(slot: PbrTextureSlot, assetId: UUID?)
    case clearOverrides
}

/// Reason a PBR commit cannot proceed.
enum BuildStudioPbrCommitBlockReason: Equatable, Sendable {
    case noBaseMaterial
    case missingCapability
    case commitInFlight
}

/// Result of preparing a PBR edit before sending a batched simulator request.
enum BuildStudioPbrCommitPlan: Equatable, Sendable {
    case blocked(BuildStudioPbrCommitBlockReason)
    case ready(nextState: BuildStudioPbrEditorState, targetFaces: [Int])
}

/// Outcome of a transactional batched PBR commit.
struct BuildStudioPbrTransactionResult: Equatable {
    let state: BuildStudioPbrEditorState
    let status: BuildStudioStatus
    let committed: Bool
    let targetFaces: [Int]
}

/// Pure-Swift multi-face working state for a Build Studio editing session.
///
/// Accumulates confirmed Legacy `TextureEntry` edits and committed per-face glTF PBR
/// material states/IDs so switching faces or applying sequential edits never reverts
/// to the opening snapshot.
struct BuildStudioWorkingState: Equatable {
    let faceCount: Int
    private(set) var textureEntry: TextureEntry
    private(set) var materialIds: [UUID]
    private(set) var pbrStatesByFace: [Int: BuildStudioPbrEditorState]

    init(
        initialTextureEntry: TextureEntry? = nil,
        initialMaterialIds: [UUID] = [],
        faceCount: Int = BuildStudioTextureLogic.defaultMaxFaces
    ) {
        self.faceCount = max(faceCount, 1)
        self.textureEntry = initialTextureEntry ?? Self.defaultTextureEntry()
        self.materialIds = initialMaterialIds
        self.pbrStatesByFace = [:]
    }

    static func defaultTextureEntry() -> TextureEntry {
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

    /// Returns the working Legacy `FaceAppearance` for `faceIndex` (`< 0` selects `defaultFace`).
    func legacyFace(for faceIndex: Int) -> FaceAppearance {
        faceIndex < 0 ? textureEntry.defaultFace : textureEntry.face(faceIndex)
    }

    /// Builds the next `TextureEntry` by applying `face` to `faceIndex` on top of the current
    /// working `textureEntry`. Selecting All Faces (`faceIndex < 0`) updates `defaultFace` and
    /// clears prior per-face Legacy overrides; selecting a single face preserves other explicit faces.
    func updatedTextureEntry(for faceIndex: Int, face: FaceAppearance) -> TextureEntry {
        if faceIndex < 0 {
            return TextureEntry(defaultFace: face, faces: [:])
        }
        var faces: [Int: FaceAppearance] = [:]
        for existing in textureEntry.explicitFaces {
            faces[existing] = textureEntry.face(existing)
        }
        faces[faceIndex] = face
        return TextureEntry(defaultFace: textureEntry.defaultFace, faces: faces)
    }

    /// Persists a Legacy `TextureEntry` into working state only when simulator dispatch succeeded.
    mutating func recordLegacyCommit(_ updatedEntry: TextureEntry, dispatched: Bool) {
        guard dispatched else { return }
        textureEntry = updatedEntry
    }

    /// Resolves the face index to inspect for PBR state using the current working `materialIds`.
    func inspectionFaceIndex(for faceIndex: Int) -> Int {
        BuildStudioTextureLogic.resolveInspectionFaceIndex(
            faceIndex: faceIndex,
            materialIds: materialIds,
            faceCount: faceCount
        )
    }

    /// Returns the working PBR editor state for `faceIndex`, preferring committed per-face state
    /// over the raw `materialIds` list.
    func pbrState(for faceIndex: Int) -> BuildStudioPbrEditorState {
        let inspectionFace = inspectionFaceIndex(for: faceIndex)
        if let committed = pbrStatesByFace[inspectionFace] {
            return committed
        }
        let baseId = BuildStudioTextureLogic.resolveFaceMaterialId(
            materialIds: materialIds,
            faceIndex: inspectionFace
        )
        return BuildStudioPbrEditorState(baseMaterialId: baseId)
    }

    /// Persists a committed PBR transaction result for every face in `result.targetFaces`
    /// and updates the working `materialIds` array. No-op when `result.committed` is false.
    mutating func recordPbrCommit(_ result: BuildStudioPbrTransactionResult) {
        guard result.committed else { return }
        let materialId = result.state.baseMaterialId ?? BuildStudioTextureLogic.nilUuid
        for face in result.targetFaces where face >= 0 && face < faceCount {
            pbrStatesByFace[face] = result.state
            if face >= materialIds.count {
                materialIds.append(
                    contentsOf: repeatElement(
                        BuildStudioTextureLogic.nilUuid,
                        count: face - materialIds.count + 1
                    )
                )
            }
            materialIds[face] = materialId
        }
    }

    /// Returns true when the currently selected face inspects one of the commit's `targetFaces`,
    /// guarding async PBR commit completion and rollback against mid-flight face switches.
    func shouldApplyPbrResultToActiveEditor(
        selectedFaceIndex: Int,
        targetFaces: [Int]
    ) -> Bool {
        guard !targetFaces.isEmpty else { return false }
        let activeInspectionFace = inspectionFaceIndex(for: selectedFaceIndex)
        return targetFaces.contains(activeInspectionFace)
    }

    static func == (lhs: BuildStudioWorkingState, rhs: BuildStudioWorkingState) -> Bool {
        guard lhs.faceCount == rhs.faceCount,
              lhs.materialIds == rhs.materialIds,
              lhs.pbrStatesByFace == rhs.pbrStatesByFace,
              lhs.textureEntry.defaultFace == rhs.textureEntry.defaultFace,
              lhs.textureEntry.explicitFaces == rhs.textureEntry.explicitFaces else {
            return false
        }
        for faceIndex in lhs.textureEntry.explicitFaces
            where lhs.textureEntry.face(faceIndex) != rhs.textureEntry.face(faceIndex) {
            return false
        }
        return true
    }
}

// MARK: - BuildStudioTextureLogic

/// Pure-Swift, unit-testable Build Studio texture & transactional PBR commit logic.
enum BuildStudioTextureLogic {
    static let defaultMaxFaces: Int = BuildStudioAssetPickerPolicy.defaultMaxFaces
    static let modifyMaterialParamsCap: String = BuildStudioAssetPickerPolicy.modifyMaterialParamsCap
    static let nilUuid: UUID = BuildStudioAssetPickerPolicy.nilUuid
    static let invalidUuidGuidance = "Enter a valid UUID (e.g. 5748decc-f629-461c-9a36-a35a221fe21f)."
    static let capabilityUnavailableMessage = "ModifyMaterialParams capability is unavailable in this region."

    /// Resolves the valid face count for a prim, sculpt, or mesh object.
    static func resolvedFaceCount(
        meshFaceCount: Int? = nil,
        sculptKind: BuildStudioAssetPickerPolicy.SculptKind = .none,
        materialIdCount: Int = 0,
        explicitFaces: [Int] = [],
        primFaceCount: Int = defaultMaxFaces
    ) -> Int {
        BuildStudioAssetPickerPolicy.resolvedFaceCount(
            meshFaceCount: meshFaceCount,
            sculptKind: sculptKind,
            materialIdCount: materialIdCount,
            explicitFaces: explicitFaces,
            primFaceCount: primFaceCount
        )
    }

    /// Expands `All Faces` (`faceIndex < 0`) into `0..<faceCount` or clamps a specific face index.
    static func resolveTargetFaces(
        faceIndex: Int,
        faceCount: Int = defaultMaxFaces
    ) -> [Int] {
        BuildStudioAssetPickerPolicy.resolveTargetFaces(
            faceIndex: faceIndex,
            faceCount: faceCount
        )
    }

    /// Resolves which face index to inspect when `All Faces` is selected: prefers the first
    /// face within `0..<faceCount` that has a non-NIL material UUID, otherwise `0`.
    static func resolveInspectionFaceIndex(
        faceIndex: Int,
        materialIds: [UUID],
        faceCount: Int = defaultMaxFaces
    ) -> Int {
        BuildStudioAssetPickerPolicy.resolveInspectionFaceIndex(
            faceIndex: faceIndex,
            materialIds: materialIds,
            faceCount: faceCount
        )
    }

    /// Returns the face's assigned base material UUID, or `nil` if absent or NIL UUID.
    static func resolveFaceMaterialId(
        materialIds: [UUID],
        faceIndex: Int
    ) -> UUID? {
        guard materialIds.indices.contains(faceIndex) else { return nil }
        let id = materialIds[faceIndex]
        return id == nilUuid ? nil : id
    }

    /// Formats a human-readable target face label (`All Faces (6 faces)` or `Face F2`).
    static func formatTargetFaceLabel(
        faceIndex: Int,
        faceCount: Int? = nil
    ) -> String {
        BuildStudioAssetPickerPolicy.formatTargetFaceLabel(
            faceIndex: faceIndex,
            faceCount: faceCount
        )
    }

    /// Strict UUID parser for Legacy Texture & PBR Base Material inputs.
    /// Rejects blank strings and malformed/non-canonical UUIDs.
    static func parseRequiredUuid(_ input: String) -> UUID? {
        BuildStudioAssetPickerPolicy.parseRequiredUuid(input)
    }

    /// Validates a Legacy texture UUID input and returns either the parsed UUID or a typed error status.
    static func validateLegacyTextureUuid(_ input: String) -> Result<UUID, BuildStudioStatus> {
        guard let uuid = parseRequiredUuid(input) else {
            return .failure(BuildStudioStatus(
                message: "Invalid Texture UUID. \(invalidUuidGuidance)",
                isError: true
            ))
        }
        return .success(uuid)
    }

    /// True when the region advertises a non-empty `ModifyMaterialParams` capability URL.
    static func hasModifyMaterialCapability(_ capabilities: [String: String]) -> Bool {
        guard let url = capabilities[modifyMaterialParamsCap] else { return false }
        return !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// True when PBR override controls should be enabled for the current editor state.
    static func canCommitPbrEdit(
        state: BuildStudioPbrEditorState,
        hasModifyCapability: Bool,
        commitInFlight: Bool
    ) -> Bool {
        state.hasBaseMaterial && hasModifyCapability && !commitInFlight
    }

    /// Applies an atomic edit to produce the next immutable editor state.
    static func applyEdit(
        _ edit: BuildStudioPbrEdit,
        to state: BuildStudioPbrEditorState
    ) -> BuildStudioPbrEditorState {
        switch edit {
        case .setBaseMaterial(let uuid):
            return BuildStudioPbrEditorState(
                baseMaterialId: uuid,
                metallicFactor: state.metallicFactor,
                roughnessFactor: state.roughnessFactor,
                alpha: state.alpha,
                baseColorTextureId: state.baseColorTextureId,
                normalTextureId: state.normalTextureId,
                metallicRoughnessTextureId: state.metallicRoughnessTextureId,
                emissiveTextureId: state.emissiveTextureId,
                hasOverrides: false
            )
        case .setMetallic(let value):
            var next = state
            next.metallicFactor = min(max(value.isFinite ? value : 0, 0), 1)
            next.hasOverrides = next.hasBaseMaterial
            return next
        case .setRoughness(let value):
            var next = state
            next.roughnessFactor = min(max(value.isFinite ? value : 0, 0), 1)
            next.hasOverrides = next.hasBaseMaterial
            return next
        case .setAlpha(let value):
            var next = state
            next.alpha = min(max(value.isFinite ? value : 1, 0), 1)
            next.hasOverrides = next.hasBaseMaterial
            return next
        case .setTexture(let slot, let assetId):
            return state.updatingTexture(assetId, for: slot)
        case .clearOverrides:
            return BuildStudioPbrEditorState(
                baseMaterialId: state.baseMaterialId,
                metallicFactor: 0.0,
                roughnessFactor: 0.5,
                alpha: 1.0,
                baseColorTextureId: nil,
                normalTextureId: nil,
                metallicRoughnessTextureId: nil,
                emissiveTextureId: nil,
                hasOverrides: false
            )
        }
    }

    /// Validates preconditions and computes the target face list + next state for a PBR edit.
    static func preparePbrCommit(
        state: BuildStudioPbrEditorState,
        edit: BuildStudioPbrEdit,
        faceIndex: Int,
        faceCount: Int = defaultMaxFaces,
        hasModifyCapability: Bool,
        commitInFlight: Bool
    ) -> BuildStudioPbrCommitPlan {
        if commitInFlight {
            return .blocked(.commitInFlight)
        }
        if !hasModifyCapability {
            return .blocked(.missingCapability)
        }
        let isApplyingBase: Bool
        if case .setBaseMaterial(let id) = edit, id != nilUuid {
            isApplyingBase = true
        } else {
            isApplyingBase = false
        }
        if !isApplyingBase && !state.hasBaseMaterial {
            return .blocked(.noBaseMaterial)
        }
        let targetFaces = resolveTargetFaces(faceIndex: faceIndex, faceCount: faceCount)
        let nextState = applyEdit(edit, to: state)
        return .ready(nextState: nextState, targetFaces: targetFaces)
    }

    /// Keeps `nextState` when the simulator confirmed the commit, otherwise restores `previousState`.
    static func resolvePbrCommitOutcome<State>(
        previousState: State,
        nextState: State,
        succeeded: Bool
    ) -> State {
        BuildStudioAssetPickerPolicy.resolvePbrCommitOutcome(
            previousState: previousState,
            nextState: nextState,
            succeeded: succeeded
        )
    }

    /// Serializes a `BuildStudioPbrEditorState` with active overrides into a
    /// compact glTF 2.0 JSON string for `ModifyMaterialParams`. Returns `""`
    /// (the Second Life clear-overrides form) when `state.hasOverrides` is false.
    static func buildPbrOverrideGltfJson(from state: BuildStudioPbrEditorState) -> String {
        guard state.hasOverrides else { return "" }
        var images: [[String: String]] = []
        var textures: [[String: Int]] = []

        func registerTexture(_ id: UUID?) -> [String: Int]? {
            guard let id, id != nilUuid else { return nil }
            let index = images.count
            images.append(["uri": id.uuidString.lowercased()])
            textures.append(["source": index])
            return ["index": index]
        }

        var pbr: [String: Any] = [
            "baseColorFactor": [1.0, 1.0, 1.0, Double(state.alpha)],
            "metallicFactor": Double(state.metallicFactor),
            "roughnessFactor": Double(state.roughnessFactor),
        ]
        if let baseColorTex = registerTexture(state.baseColorTextureId) {
            pbr["baseColorTexture"] = baseColorTex
        }
        if let mrTex = registerTexture(state.metallicRoughnessTextureId) {
            pbr["metallicRoughnessTexture"] = mrTex
        }

        var material: [String: Any] = ["pbrMetallicRoughness": pbr]
        if let normalTex = registerTexture(state.normalTextureId) {
            material["normalTexture"] = normalTex
        }
        if let emissiveTex = registerTexture(state.emissiveTextureId) {
            material["emissiveTexture"] = emissiveTex
            material["emissiveFactor"] = [1.0, 1.0, 1.0]
        }
        if state.alpha < 0.999 {
            material["alphaMode"] = "BLEND"
        }

        var root: [String: Any] = [
            "asset": ["version": "2.0"],
            "materials": [material],
        ]
        if !images.isEmpty {
            root["images"] = images
            root["textures"] = textures
        }

        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else {
            return ""
        }
        return json
    }

    /// Executes a transactional batched multi-face PBR commit:
    /// 1. Validates capability, base material presence, and in-flight status.
    /// 2. Snapshots `currentState` prior to optimistic update.
    /// 3. Emits the optimistic state via `onOptimisticUpdate`.
    /// 4. Invokes `commitBatch` once with all deduplicated valid target faces.
    /// 5. Restores the snapshot via `onOptimisticUpdate` on failure or thrown error.
    static func executeTransactionalBatchPbrCommit(
        currentState: BuildStudioPbrEditorState,
        edit: BuildStudioPbrEdit,
        faceIndex: Int,
        faceCount: Int = defaultMaxFaces,
        hasModifyCapability: Bool,
        commitInFlight: Bool,
        onOptimisticUpdate: (BuildStudioPbrEditorState) -> Void = { _ in },
        commitBatch: (_ sides: [Int], _ nextState: BuildStudioPbrEditorState) async throws -> Bool
    ) async -> BuildStudioPbrTransactionResult {
        let plan = preparePbrCommit(
            state: currentState,
            edit: edit,
            faceIndex: faceIndex,
            faceCount: faceCount,
            hasModifyCapability: hasModifyCapability,
            commitInFlight: commitInFlight
        )
        switch plan {
        case .blocked(let reason):
            let message: String
            switch reason {
            case .missingCapability:
                message = capabilityUnavailableMessage
            case .noBaseMaterial:
                message = "Apply a PBR base material before editing overrides."
            case .commitInFlight:
                message = "A material update is already in progress."
            }
            return BuildStudioPbrTransactionResult(
                state: currentState,
                status: BuildStudioStatus(message: message, isError: true),
                committed: false,
                targetFaces: []
            )
        case .ready(let nextState, let rawFaces):
            let validSides = BuildStudioAssetPickerPolicy.validBatchSides(rawFaces)
            let targetLabel = formatTargetFaceLabel(faceIndex: faceIndex, faceCount: faceCount)
            guard !validSides.isEmpty else {
                return BuildStudioPbrTransactionResult(
                    state: currentState,
                    status: BuildStudioStatus(message: "No valid target faces for \(targetLabel).", isError: true),
                    committed: false,
                    targetFaces: []
                )
            }

            let previousState = currentState
            onOptimisticUpdate(nextState)

            let succeeded: Bool
            do {
                succeeded = try await commitBatch(validSides, nextState)
            } catch {
                succeeded = false
            }

            let finalState = resolvePbrCommitOutcome(
                previousState: previousState,
                nextState: nextState,
                succeeded: succeeded
            )
            if !succeeded {
                onOptimisticUpdate(previousState)
                return BuildStudioPbrTransactionResult(
                    state: finalState,
                    status: BuildStudioStatus(
                        message: "Commit failed for \(targetLabel). Reverted to last saved values.",
                        isError: true
                    ),
                    committed: false,
                    targetFaces: validSides
                )
            }

            let successMessage: String
            if case .setBaseMaterial = edit {
                successMessage = "Applied base material to \(targetLabel)"
            } else {
                successMessage = "Committed PBR override to \(targetLabel)"
            }
            return BuildStudioPbrTransactionResult(
                state: finalState,
                status: BuildStudioStatus(message: successMessage, isError: false),
                committed: true,
                targetFaces: validSides
            )
        }
    }

    /// Converts radians (e.g. `FaceAppearance.rotation`) to degrees in `[0, 360)`.
    static func radiansToDegrees(_ radians: Float) -> Float {
        guard radians.isFinite else { return 0 }
        let raw = (radians * 180.0 / Float.pi).truncatingRemainder(dividingBy: 360.0)
        return raw < 0 ? raw + 360.0 : raw
    }

    /// Converts degrees to radians.
    static func degreesToRadians(_ degrees: Float) -> Float {
        guard degrees.isFinite else { return 0 }
        return degrees * Float.pi / 180.0
    }
}

// MARK: - InventoryAssetPickerLogic

/// Pure-Swift, unit-testable logic for the reusable Inventory Asset Picker sheet.
enum InventoryAssetPickerLogic {
    typealias FilterMode = BuildStudioAssetPickerPolicy.PickerFilterMode

    static let assetTexture: Int = BuildStudioAssetPickerPolicy.assetTexture // 0
    static let assetMaterial: Int = BuildStudioAssetPickerPolicy.assetMaterial // 57
    static let assetLink: Int = BuildStudioAssetPickerPolicy.assetLink // 24

    /// Picks the default folder for `assetType` (Textures `0` / Materials `57`), else root.
    static func defaultFolderId(
        in snapshot: InventorySnapshot,
        assetType: Int
    ) -> UUID? {
        BuildStudioAssetPickerPolicy.defaultFolderId(in: snapshot, assetType: assetType)
    }

    /// Picks the default folder for `filterMode`.
    static func defaultFolderId(
        in snapshot: InventorySnapshot,
        filterMode: FilterMode
    ) -> UUID? {
        BuildStudioAssetPickerPolicy.defaultFolderId(in: snapshot, filterMode: filterMode)
    }

    /// Resolves the real asset UUID for `item`, unwrapping loaded `AT_LINK` items.
    static func resolveAssetId(
        in snapshot: InventorySnapshot,
        item: InventoryItemInfo
    ) -> UUID? {
        BuildStudioAssetPickerPolicy.resolvePickerAssetId(in: snapshot, item: item)
    }

    /// Resolves the eligible `InventoryItemInfo` for a notice attachment selection,
    /// unwrapping loaded `AT_LINK` items and validating copy+transfer permissions.
    static func resolveNoticeAttachmentItem(
        in snapshot: InventorySnapshot,
        item: InventoryItemInfo
    ) -> InventoryItemInfo? {
        GroupNoticeAttachmentEligibility.resolveEligibleItem(in: snapshot, item: item)
    }

    /// Filters folders and matching items for `currentFolderId`, or searches across all loaded
    /// items by name/description when `query` is non-empty.
    static func filterEntries(
        in snapshot: InventorySnapshot,
        currentFolderId: UUID,
        assetType: Int,
        query: String
    ) -> InventoryVisibleEntries {
        BuildStudioAssetPickerPolicy.filterPickerEntries(
            in: snapshot,
            currentFolderId: currentFolderId,
            assetType: assetType,
            query: query
        )
    }

    /// Generalized entry filter supporting single-type Build Studio assets and
    /// copy+transfer group notice attachments.
    static func filterEntries(
        in snapshot: InventorySnapshot,
        currentFolderId: UUID,
        filterMode: FilterMode,
        query: String
    ) -> InventoryVisibleEntries {
        BuildStudioAssetPickerPolicy.filterPickerEntries(
            in: snapshot,
            currentFolderId: currentFolderId,
            filterMode: filterMode,
            query: query
        )
    }

    /// Resolves a human-readable display name for `assetId` from loaded inventory (or "Blank Texture").
    static func resolveDisplayName(
        in snapshot: InventorySnapshot,
        assetId: UUID?
    ) -> String? {
        BuildStudioAssetPickerPolicy.resolveAssetDisplayName(in: snapshot, assetId: assetId)
    }

    /// Returns the cycle-safe breadcrumb trail from root down to `folderId`.
    static func breadcrumbPath(
        in snapshot: InventorySnapshot,
        folderId: UUID
    ) -> [InventoryFolderInfo] {
        BuildStudioAssetPickerPolicy.breadcrumbPath(in: snapshot, folderId: folderId)
    }

    /// Formats the breadcrumb path as `"My Inventory / Textures"` (falling back to `"Inventory"`).
    static func formattedBreadcrumbText(
        in snapshot: InventorySnapshot,
        folderId: UUID
    ) -> String {
        let path = breadcrumbPath(in: snapshot, folderId: folderId)
        let joined = path
            .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Folder" : $0.name }
            .joined(separator: " / ")
        return joined.isEmpty ? "Inventory" : joined
    }

    /// Returns the parent folder UUID if `folderId` is not the inventory root.
    static func parentFolderId(
        in snapshot: InventorySnapshot,
        folderId: UUID
    ) -> UUID? {
        guard folderId != snapshot.rootId else { return nil }
        return snapshot.folders[folderId]?.parentId
    }

    /// Human-readable asset type label for VoiceOver and picker subtitles.
    static func assetTypeLabel(for assetType: Int) -> String {
        switch assetType {
        case assetTexture: return "Texture"
        case assetMaterial: return "PBR Material"
        default: return "Asset"
        }
    }
}

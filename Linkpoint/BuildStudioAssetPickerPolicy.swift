// Mirror cycle 475 (iOS): Android PR #306 merge 4fba852f
// "Add Build Studio inventory asset picker and transactional
// batch PBR commits" (8f +1501/-175), translated to iOS
// parameters: touch, single-window phone/tablet, safe areas,
// strict lifecycle. iOS has no Build Studio sheet yet, so this
// bounded chunk is the pure policy layer the sheet will drive:
// resolved face counts, face targeting/inspection, strict UUID
// parsing, typed status, transactional PBR commit outcome,
// single-POST batch planning, and the inventory asset picker
// (default folder, link unwrapping, type filter, loaded search,
// breadcrumbs, display names) over the existing
// InventorySnapshot. Remainder (catch-up): the SwiftUI picker
// sheet itself (48 pt targets, safe-area insets), Build Studio
// host wiring, and the live ModifyMaterialParams session send.
//
// Credited prior iOS work, not duplicated: InventorySnapshot /
// InventoryVisibleEntries / resolveLinkedItem (Inventory.swift,
// cycle 473 tabs/sharing), TextureEntry.blankId, PrimVolume
// face geometry (PrimVolumeTests).
//
// Android defects deliberately NOT copied:
//  - partial batch queue still flushed (queuedAny) -> the plan
//    requires every valid side queued before the single flush.
//  - defaultFolderIdForAssetType used map firstOrNull
//    (nondeterministic with duplicate typeDefault) -> sorted
//    deterministic pick.
//  - UUID.fromString accepts non-canonical short forms ->
//    Foundation UUID(uuidString:) canonical-only.
//  - brittle source-string tests -> behaviour tests only.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

/// Typed status banner state (Android BuildStudioStatus):
/// distinguishes error vs success styling.
struct BuildStudioStatus: Equatable, Error, Sendable {
    let message: String
    var isError: Bool = false
}

enum BuildStudioAssetPickerPolicy {
    static let assetTexture = 0 // AT_TEXTURE
    static let assetNotecard = 7 // AT_NOTECARD
    static let assetAnimation = 20 // AT_ANIMATION
    static let assetMaterial = 57 // AT_MATERIAL
    static let assetLink = 24 // AT_LINK
    static let defaultMaxFaces = 8 // SimObject.DEFAULT_MAX_FACES
    /// Picker rows / controls (Android 48 dp; above 44 pt HIG).
    static let minTouchTarget: Double = 48
    static let modifyMaterialParamsCap = "ModifyMaterialParams"
    static let nilUuid = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// Sentinel material ids name no base material (Android
    /// 3735bf31 offline-resolver guard): null/blank/
    /// invisible/default-avatar/BoM (default-avatar added
    /// session 1906, Android 890fdbc), the peekBaseMaterial
    /// refusal set.
    static func isSentinelMaterialId(_ id: UUID) -> Bool {
        AvatarTextureSlots.isSentinelMaterialId(id)
    }

    enum SculptKind: Equatable, Sendable {
        case none
        case sculpt
        case mesh
    }

    // MARK: - Async offline asset resolver (mirror cycle 1015)

    /// BoM/invisible/default-avatar sentinels (and null)
    /// name no material, mesh, or sculpt map (Android
    /// BuildStudioAsyncAssetResolver.isSentinelAssetId,
    /// 3735bf31; default-avatar added session 1906,
    /// Android 890fdbc). Blank is deliberately NOT in
    /// this set: Android refuses blank only as a base
    /// material, so a blank mesh/sculpt id is still
    /// collected below.
    static func isSentinelAssetId(_ id: UUID) -> Bool {
        id == AvatarTextureSlots.nullId
            || AvatarTextureSlots.isInvisibleTexture(id)
            || id == AvatarTextureSlots.imgDefaultAvatar
            || AvatarTextureSlots.isBomSentinel(id)
    }

    /// One object as the async resolver sees it (Android
    /// SimObject projection): avatars and non-prims never
    /// contribute pending assets.
    struct AsyncResolverObject: Equatable, Sendable {
        var isAvatar: Bool = false
        var isPrim: Bool = true
        var materialIds: [UUID] = []
        var sculptKind: SculptKind = .none
        var sculptAssetId: UUID? = nil
    }

    /// Pending ids needing off-main-thread resolution, in
    /// first-seen order (Android PendingBuildStudioAssets).
    struct PendingAsyncAssets: Equatable, Sendable {
        var materialIds: [UUID] = []
        var meshIds: [UUID] = []
        var sculptIds: [UUID] = []
        var isEmpty: Bool {
            materialIds.isEmpty && meshIds.isEmpty
                && sculptIds.isEmpty
        }
    }

    /// Resolved/attempted tracking (Android resolver maps +
    /// attempted sets). The host owns the decoded values;
    /// this state only decides what is still pending. No
    /// persistent negative caching: clearMisses re-arms
    /// failed/absent ids when scene or project changes.
    struct AsyncResolverState: Equatable, Sendable {
        var resolvedMaterialIds: Set<UUID> = []
        var resolvedMeshIds: Set<UUID> = []
        var resolvedSculptIds: Set<UUID> = []
        var attemptedMaterialIds: Set<UUID> = []
        var attemptedMeshIds: Set<UUID> = []
        var attemptedSculptIds: Set<UUID> = []

        mutating func markAttempted(_ pending: PendingAsyncAssets) {
            attemptedMaterialIds.formUnion(pending.materialIds)
            attemptedMeshIds.formUnion(pending.meshIds)
            attemptedSculptIds.formUnion(pending.sculptIds)
        }

        mutating func clearMisses() {
            attemptedMaterialIds = []
            attemptedMeshIds = []
            attemptedSculptIds = []
        }

        mutating func clearAll() {
            resolvedMaterialIds = []
            resolvedMeshIds = []
            resolvedSculptIds = []
            clearMisses()
        }
    }

    /// Background batch outcome (Android
    /// BuildStudioResolvedAssetsSummary): the host hops
    /// back to the main actor only when anyResolved.
    struct ResolvedAssetsSummary: Equatable, Sendable {
        var materialsResolved: Int = 0
        var meshesResolved: Int = 0
        var sculptsResolved: Int = 0
        var anyResolved: Bool {
            materialsResolved > 0 || meshesResolved > 0
                || sculptsResolved > 0
        }
    }

    /// Pure in-memory base-material lookup: project-bundled
    /// materials win over resolved grid-cache entries, and
    /// sentinel/blank ids return nil WITHOUT consulting
    /// the project provider (Android peekBaseMaterial).
    /// Never performs disk I/O.
    static func peekBaseMaterial<Value>(
        _ id: UUID,
        project: (UUID) -> Value?,
        resolved: [UUID: Value]
    ) -> Value? {
        if isSentinelMaterialId(id) { return nil }
        if let bundled = project(id) { return bundled }
        return resolved[id]
    }

    /// Pure in-memory mesh lookup (Android peekMesh):
    /// sentinel ids are refused, blank is kept.
    static func peekMesh<Value>(
        _ id: UUID,
        resolved: [UUID: Value]
    ) -> Value? {
        isSentinelAssetId(id) ? nil : resolved[id]
    }

    /// Pure in-memory sculpt lookup (Android peekSculpt):
    /// sentinel ids are refused, blank is kept.
    static func peekSculpt<Value>(
        _ id: UUID,
        resolved: [UUID: Value]
    ) -> Value? {
        isSentinelAssetId(id) ? nil : resolved[id]
    }

    /// Collect pending material/mesh/sculpt ids (Android
    /// collectPendingAssets): avatars and non-prims are
    /// skipped, sentinel/blank materials and sentinel
    /// mesh/sculpt ids are never queued, project-bundled
    /// materials are already resident, and resolved or
    /// already-attempted ids are not re-queued. Order is
    /// first-seen, duplicates collapsed.
    static func collectPendingAsyncAssets(
        objects: [AsyncResolverObject],
        state: AsyncResolverState,
        projectMaterialAvailable: (UUID) -> Bool = { _ in false }
    ) -> PendingAsyncAssets {
        var pending = PendingAsyncAssets()
        var seenMaterials: Set<UUID> = []
        var seenMeshes: Set<UUID> = []
        var seenSculpts: Set<UUID> = []
        for object in objects {
            if object.isAvatar || !object.isPrim { continue }
            for materialId in object.materialIds {
                if isSentinelMaterialId(materialId) { continue }
                if projectMaterialAvailable(materialId) { continue }
                if state.resolvedMaterialIds.contains(materialId)
                    || state.attemptedMaterialIds.contains(materialId)
                { continue }
                if seenMaterials.insert(materialId).inserted {
                    pending.materialIds.append(materialId)
                }
            }
            guard let assetId = object.sculptAssetId,
                !isSentinelAssetId(assetId)
            else { continue }
            switch object.sculptKind {
            case .mesh:
                if !state.resolvedMeshIds.contains(assetId)
                    && !state.attemptedMeshIds.contains(assetId)
                    && seenMeshes.insert(assetId).inserted
                {
                    pending.meshIds.append(assetId)
                }
            case .sculpt:
                if !state.resolvedSculptIds.contains(assetId)
                    && !state.attemptedSculptIds.contains(assetId)
                    && seenSculpts.insert(assetId).inserted
                {
                    pending.sculptIds.append(assetId)
                }
            case .none:
                break
            }
        }
        return pending
    }

    /// Claim the pending batch for one background
    /// resolution pass (Android scheduleResolution):
    /// nil when nothing is pending (no task launched);
    /// otherwise the ids are marked attempted BEFORE the
    /// host launches its off-main-actor work, so a second
    /// claim cannot double-queue them. The host resolves
    /// project bytes first, then grid cache, and reports
    /// a ResolvedAssetsSummary on the main actor only
    /// when anyResolved.
    static func claimPendingAsyncAssets(
        objects: [AsyncResolverObject],
        state: inout AsyncResolverState,
        projectMaterialAvailable: (UUID) -> Bool = { _ in false }
    ) -> PendingAsyncAssets? {
        let pending = collectPendingAsyncAssets(
            objects: objects,
            state: state,
            projectMaterialAvailable: projectMaterialAvailable
        )
        if pending.isEmpty { return nil }
        state.markAttempted(pending)
        return pending
    }

    /// Android SimObject.resolvedFaceCount: decoded mesh count
    /// wins when positive; sculpt is 1 face; mesh without
    /// geometry infers from material ids / explicit texture
    /// faces, else 8; parametric prims use PrimVolume's count.
    static func resolvedFaceCount(
        meshFaceCount: Int? = nil,
        sculptKind: SculptKind = .none,
        materialIdCount: Int = 0,
        explicitFaces: [Int] = [],
        primFaceCount: Int = defaultMaxFaces
    ) -> Int {
        if let meshFaceCount, meshFaceCount > 0 { return meshFaceCount }
        switch sculptKind {
        case .sculpt:
            return 1
        case .mesh:
            let explicitMax = (explicitFaces.max() ?? -1) + 1
            let inferred = max(materialIdCount, explicitMax)
            return inferred > 0 ? inferred : defaultMaxFaces
        case .none:
            return max(primFaceCount, 1)
        }
    }

    /// Face selection expansion bounded by the resolved count:
    /// negative = all faces; otherwise clamped into range.
    static func resolveTargetFaces(
        faceIndex: Int,
        faceCount: Int = defaultMaxFaces
    ) -> [Int] {
        let count = max(faceCount, 1)
        return faceIndex < 0
            ? Array(0 ..< count)
            : [min(max(faceIndex, 0), count - 1)]
    }

    /// Face to inspect for PBR state: explicit index clamped;
    /// "All Faces" prefers the first assigned material,
    /// skipping null/blank/invisible/BoM sentinels
    /// (Android 3735bf31: sentinels name no material).
    static func resolveInspectionFaceIndex(
        faceIndex: Int,
        materialIds: [UUID],
        faceCount: Int = defaultMaxFaces
    ) -> Int {
        let count = max(faceCount, 1)
        if faceIndex >= 0 { return min(faceIndex, count - 1) }
        let firstAssigned = materialIds.firstIndex {
            !isSentinelMaterialId($0)
        } ?? -1
        return (0 ..< count).contains(firstAssigned) ? firstAssigned : 0
    }

    static func formatTargetFaceLabel(
        faceIndex: Int,
        faceCount: Int? = nil
    ) -> String {
        if faceIndex >= 0 { return "Face F\(faceIndex)" }
        if let faceCount, faceCount > 0 {
            return "All Faces (\(faceCount) \(faceCount == 1 ? "face" : "faces"))"
        }
        return "All Faces"
    }

    /// Strict required-UUID parse (Legacy Texture / Base
    /// Material): blank or malformed blocks the apply.
    /// Mirror cycle 1018 (Android efdff931): a nil UUID or
    /// BoM sentinel typed/pasted as a direct texture id is
    /// not a fetchable asset, so it blocks the apply like a
    /// malformed id instead of being saved outbound. Blank
    /// and invisible ids stay real (Android parseOptionalUuid
    /// keeps both; blank is a genuine texture).
    static func parseRequiredUuid(_ input: String) -> UUID? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        guard let parsed = UUID(uuidString: trimmed),
            parsed != nilUuid,
            !AvatarTextureSlots.isBomSentinel(parsed)
        else { return nil }
        return parsed
    }

    /// Transactional optimistic-commit outcome: keep the next
    /// editor state only when the simulator confirmed.
    static func resolvePbrCommitOutcome<State>(
        previousState: State,
        nextState: State,
        succeeded: Bool
    ) -> State {
        succeeded ? nextState : previousState
    }

    // MARK: - Transactional batch PBR commit planning

    enum BatchDecision: Equatable {
        case blockedInFlight
        case noValidSides
        /// Some valid side failed to queue: do not flush a
        /// partial batch (Android flushed queuedAny).
        case queueIncomplete(validSides: [Int], queuedCount: Int)
        /// Exactly one ModifyMaterialParams POST for these sides.
        case flushOnce(validSides: [Int])
    }

    /// Distinct non-negative sides, order preserved (Android
    /// commitFacesMaterialEdit filtering).
    static func validBatchSides(_ sides: [Int]) -> [Int] {
        var seen = Set<Int>()
        return sides.filter { $0 >= 0 && seen.insert($0).inserted }
    }

    static func batchDecision(
        inFlight: Bool,
        sides: [Int],
        queuedCount: Int
    ) -> BatchDecision {
        if inFlight { return .blockedInFlight }
        let valid = validBatchSides(sides)
        if valid.isEmpty { return .noValidSides }
        if queuedCount < valid.count {
            return .queueIncomplete(validSides: valid, queuedCount: queuedCount)
        }
        return .flushOnce(validSides: valid)
    }

    // MARK: - Inventory asset picker

    /// Filter mode for the reusable `InventoryAssetPickerSheetView`.
    enum PickerFilterMode: Equatable, Hashable, Sendable {
        /// Build Studio mode: matches a single Second Life asset type (e.g. Texture `0`, Material `57`).
        case assetType(Int)
        /// Group notice attachment mode: matches any copyable, transferable attachable inventory item.
        case noticeAttachment
        /// Notecard attachment mode: matches the 14 embeddable asset types with unrestricted next-owner permissions.
        case notecardAttachment
    }

    /// Initial folder for a picker filter mode: system folder matching `assetType`,
    /// or inventory root for multi-type attachments.
    static func defaultFolderId(
        in snapshot: InventorySnapshot,
        filterMode: PickerFilterMode
    ) -> UUID? {
        switch filterMode {
        case .assetType(let assetType):
            return defaultFolderId(in: snapshot, assetType: assetType)
        case .noticeAttachment, .notecardAttachment:
            return snapshot.rootId
        }
    }

    /// Initial folder for an asset type: the system folder with
    /// matching typeDefault (0 Textures, 57 Materials), else
    /// root. Deterministic when duplicates exist.
    static func defaultFolderId(
        in snapshot: InventorySnapshot,
        assetType: Int
    ) -> UUID? {
        let matches = snapshot.folders.values
            .filter { $0.typeDefault == assetType }
            .sorted { ($0.name.lowercased(), $0.id.uuidString)
                < ($1.name.lowercased(), $1.id.uuidString)
            }
        return matches.first?.id ?? snapshot.rootId
    }

    /// Real asset UUID for an item, unwrapping loaded AT_LINK
    /// items; nil for unresolved links / NIL asset ids /
    /// BoM sentinel asset ids (Android 6fcd3031; blank
    /// and invisible ids are kept, as on Android).
    static func resolvePickerAssetId(
        in snapshot: InventorySnapshot,
        item: InventoryItemInfo
    ) -> UUID? {
        let resolved = snapshot.resolveLinkedItem(item)
        if resolved.assetType == assetLink { return nil }
        guard let assetId = resolved.assetId, assetId != nilUuid,
              !AvatarTextureSlots.isBomSentinel(assetId)
        else { return nil }
        return assetId
    }

    private static func matchesAsset(
        in snapshot: InventorySnapshot,
        item: InventoryItemInfo,
        assetType: Int
    ) -> Bool {
        let resolved = snapshot.resolveLinkedItem(item)
        if resolved.assetType != assetType { return false }
        return resolvePickerAssetId(in: snapshot, item: item) != nil
    }

    private static func matchesFilterMode(
        in snapshot: InventorySnapshot,
        item: InventoryItemInfo,
        filterMode: PickerFilterMode
    ) -> Bool {
        switch filterMode {
        case .assetType(let assetType):
            return matchesAsset(in: snapshot, item: item, assetType: assetType)
        case .noticeAttachment:
            return GroupNoticeAttachmentEligibility.resolveEligibleItem(
                in: snapshot,
                item: item
            ) != nil
        case .notecardAttachment:
            return NotecardEmbeddedItemsPolicy.resolveEligibleAttachment(
                in: snapshot,
                item: item
            ) != nil
        }
    }

    /// Picker entries: blank query = child folders + matching
    /// items in the current folder; non-blank = search across
    /// all loaded items by name/description. Sorted by name.
    static func filterPickerEntries(
        in snapshot: InventorySnapshot,
        currentFolderId: UUID,
        assetType: Int,
        query: String
    ) -> InventoryVisibleEntries {
        filterPickerEntries(
            in: snapshot,
            currentFolderId: currentFolderId,
            filterMode: .assetType(assetType),
            query: query
        )
    }

    /// Generalized picker entries filter supporting both single-type Build Studio
    /// assets and copy+transfer group notice attachments.
    static func filterPickerEntries(
        in snapshot: InventorySnapshot,
        currentFolderId: UUID,
        filterMode: PickerFilterMode,
        query: String
    ) -> InventoryVisibleEntries {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            let items = (snapshot.items[currentFolderId] ?? [])
                .filter { matchesFilterMode(in: snapshot, item: $0, filterMode: filterMode) }
                .sorted { $0.name.lowercased() < $1.name.lowercased() }
            return InventoryVisibleEntries(
                isGlobalSearch: false,
                folders: snapshot.children(of: currentFolderId),
                items: items
            )
        }
        let needle = trimmed.lowercased()
        let items = snapshot.items.values.flatMap { $0 }
            .filter { matchesFilterMode(in: snapshot, item: $0, filterMode: filterMode) }
            .filter {
                $0.name.lowercased().contains(needle)
                    || $0.description.lowercased().contains(needle)
            }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
        return InventoryVisibleEntries(
            isGlobalSearch: true, folders: [], items: items
        )
    }

    /// Loaded item name for a resolved asset id; Blank Texture
    /// is named without an inventory lookup.
    static func resolveAssetDisplayName(
        in snapshot: InventorySnapshot,
        assetId: UUID?
    ) -> String? {
        guard let assetId, assetId != nilUuid,
              !AvatarTextureSlots.isBomSentinel(assetId)
        else { return nil }
        if assetId == TextureEntry.blankId { return "Blank Texture" }
        for list in snapshot.items.values {
            for item in list
                where resolvePickerAssetId(in: snapshot, item: item) == assetId {
                let resolved = snapshot.resolveLinkedItem(item)
                return resolved.name.isEmpty ? nil : resolved.name
            }
        }
        return nil
    }

    /// Cycle-safe breadcrumb path from root down to a folder.
    static func breadcrumbPath(
        in snapshot: InventorySnapshot,
        folderId: UUID
    ) -> [InventoryFolderInfo] {
        var path: [InventoryFolderInfo] = []
        var visited = Set<UUID>()
        var current: UUID? = folderId
        while let id = current, visited.insert(id).inserted {
            guard let folder = snapshot.folders[id] else { break }
            path.append(folder)
            current = folder.parentId
        }
        return path.reversed()
    }
}

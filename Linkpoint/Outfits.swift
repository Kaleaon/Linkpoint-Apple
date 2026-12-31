// Linkpoint for iOS — avatar outfits & worn wearables presentation model.
//
// Pure-Swift data structures and presentation rules for `OutfitsView`.
// Kept free of UIKit and `linkpoint_base` imports so `Package.swift`
// compiles and unit-tests it directly on macOS as part of `LinkpointCore`.

import Foundation

/// One worn avatar wearable bridged from `ViewerSession.wornWearables`
/// (`AgentWearablesUpdate`, Low 382).
struct WornWearableInfo: Identifiable, Equatable, Hashable {
    /// Wearable slot code (`WT_SHAPE = 0` .. `WT_UNIVERSAL = 16`).
    let slotCode: Int
    /// Human-readable slot name (e.g., "Shape", "Shirt", "Tattoo").
    let slotLabel: String
    let itemId: UUID
    let assetId: UUID?
    let name: String
    let isBodyPart: Bool
    /// Mandatory body parts (Shape=0, Skin=1, Hair=2, Eyes=3) cannot be
    /// taken off without wearing a replacement.
    let isMandatoryBodyPart: Bool

    var id: Int { slotCode }

    /// Display name for the row, falling back to the slot label when the
    /// inventory item has not yet been fetched.
    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? slotLabel : trimmed
    }

    /// Whether the user may take off this wearable directly.
    var canTakeOff: Bool { !isMandatoryBodyPart }
}

/// One worn attachment derived from the Current Outfit Folder (`FT_CURRENT_OUTFIT = 46`).
struct OutfitAttachmentInfo: Identifiable, Equatable, Hashable {
    /// Deduplication key (target asset/item UUID when available, else the COF item UUID).
    let id: UUID
    /// Inventory item UUID passed to `SessionBridge.detachInventoryItem(itemId:)`.
    let itemId: UUID
    let name: String
    let assetType: Int
}

/// Pure, testable rules for grouping worn wearables, listing COF attachments,
/// locating saved outfits under My Outfits, and enforcing mandatory body-part
/// removal guards.
enum OutfitsPresentationLogic {
    /// `FT_CURRENT_OUTFIT` (`Current Outfit` system folder).
    static let currentOutfitFolderType = 46
    /// `FT_OUTFIT` (a saved outfit folder under My Outfits;
    /// Android 1aa7509a, mirror cycle 795). Library outfit
    /// copies create their personal destination with this
    /// type, never the generic folder type.
    static let outfitFolderType = 47
    /// `FT_MY_OUTFITS` (`My Outfits` system folder).
    static let myOutfitsFolderType = 48
    /// `AT_OBJECT` / `AT_MESH` attachment asset types.
    static let assetObject = 6
    static let assetMesh = 49
    /// `AT_LINK` inventory link asset type.
    static let assetLink = 24
    /// Mandatory body-part slot codes: Shape (0), Skin (1), Hair (2), Eyes (3).
    static let mandatoryBodyPartCodes: Set<Int> = [0, 1, 2, 3]

    /// True when [slotCode] is one of the four mandatory body-part slots.
    static func isMandatoryBodyPart(slotCode: Int) -> Bool {
        mandatoryBodyPartCodes.contains(slotCode)
    }

    /// Explanation shown when a user cannot remove a mandatory body part.
    static func mandatoryRemovalMessage(for wearable: WornWearableInfo) -> String {
        "\(wearable.slotLabel) is a required body part. Wear another \(wearable.slotLabel.lowercased()) to replace it."
    }

    /// Body parts sorted in canonical slot order (Shape, Skin, Hair, Eyes).
    static func bodyParts(from worn: [WornWearableInfo]) -> [WornWearableInfo] {
        worn
            .filter { $0.isBodyPart }
            .sorted { $0.slotCode < $1.slotCode }
    }

    /// Non-body-part clothing and Bakes-on-Mesh layers sorted in slot order.
    static func clothingAndLayers(from worn: [WornWearableInfo]) -> [WornWearableInfo] {
        worn
            .filter { !$0.isBodyPart }
            .sorted { $0.slotCode < $1.slotCode }
    }

    /// Locates the Current Outfit Folder (`typeDefault == 46`).
    static func currentOutfitFolderId(in snapshot: InventorySnapshot) -> UUID? {
        snapshot.folders.values
            .first(where: { $0.typeDefault == currentOutfitFolderType })?
            .id
    }

    /// Locates the My Outfits folder (`typeDefault == 48`).
    static func myOutfitsFolderId(in snapshot: InventorySnapshot) -> UUID? {
        snapshot.folders.values
            .first(where: { $0.typeDefault == myOutfitsFolderType })?
            .id
    }

    /// True when [folder] is a typed saved-outfit folder
    /// (`FT_OUTFIT`, 47). Legacy untyped folders under My
    /// Outfits still list in `savedOutfits` below; this only
    /// identifies the typed kind, it does not filter them out.
    static func isOutfitFolder(_ folder: InventoryFolderInfo) -> Bool {
        folder.typeDefault == outfitFolderType
    }

    /// Saved outfit folders directly under My Outfits, sorted case-insensitively.
    static func savedOutfits(in snapshot: InventorySnapshot) -> [InventoryFolderInfo] {
        guard let outfitsRoot = myOutfitsFolderId(in: snapshot) else { return [] }
        return snapshot.children(of: outfitsRoot)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Deduplicated attachments currently linked in the Current Outfit Folder.
    /// Includes `AT_OBJECT` (6), `AT_MESH` (49), and `AT_LINK` (24) entries whose
    /// resolved target is an object or mesh.
    static func wornAttachments(in snapshot: InventorySnapshot) -> [OutfitAttachmentInfo] {
        guard let cofId = currentOutfitFolderId(in: snapshot),
              let cofItems = snapshot.items[cofId] else {
            return []
        }

        // Index all known inventory items so COF links can resolve their target assetType.
        var byId: [UUID: InventoryItemInfo] = [:]
        for list in snapshot.items.values {
            for item in list {
                byId[item.id] = item
            }
        }

        var seenKeys: Set<UUID> = []
        var result: [OutfitAttachmentInfo] = []

        for entry in cofItems {
            let resolved: InventoryItemInfo
            if entry.assetType == assetLink, let targetId = entry.assetId, let target = byId[targetId] {
                resolved = target
            } else {
                resolved = entry
            }

            guard resolved.assetType == assetObject || resolved.assetType == assetMesh else {
                continue
            }

            let dedupKey = resolved.id
            guard seenKeys.insert(dedupKey).inserted else { continue }

            result.append(OutfitAttachmentInfo(
                id: dedupKey,
                itemId: resolved.id,
                name: resolved.name.isEmpty ? entry.name : resolved.name,
                assetType: resolved.assetType
            ))
        }

        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Total count of currently worn items (wearables + deduplicated COF attachments).
    static func currentlyWornTotal(
        wornWearables: [WornWearableInfo],
        attachments: [OutfitAttachmentInfo]
    ) -> Int {
        wornWearables.count + attachments.count
    }

    /// True when `query` is blank or matches at least one non-empty value in `fields`
    /// using a case-insensitive substring comparison.
    static func matchesSearchQuery(_ query: String, fields: [String]) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return fields.contains { field in
            !field.isEmpty && field.localizedCaseInsensitiveContains(trimmed)
        }
    }

    /// Filters worn wearables by display name or slot label.
    static func filterWornWearables(
        _ wearables: [WornWearableInfo],
        query: String
    ) -> [WornWearableInfo] {
        wearables.filter { wearable in
            matchesSearchQuery(query, fields: [wearable.displayName, wearable.slotLabel])
        }
    }

    /// Filters worn attachments by item name.
    static func filterWornAttachments(
        _ attachments: [OutfitAttachmentInfo],
        query: String
    ) -> [OutfitAttachmentInfo] {
        attachments.filter { attachment in
            matchesSearchQuery(query, fields: [attachment.name])
        }
    }
}

/// Android 8477cc33: currently-worn wearable subtitle
/// (`outfits_worn_required_body_part` / `outfits_worn_layer`).
/// Mirrors Android's when: required body part wins, else
/// a multi-layer slot shows its 1-based layer, else the
/// bare slot label. The iOS worn row carries no layer
/// index yet (slot + Required chip + note), so this is
/// the seam that row binds when layers land; per-field
/// English degradation, English byte-identical.
enum WornWearableSubtitleLabels {
    static func subtitle(
        slotLabel: String,
        isRequiredBodyPart: Bool,
        layerCount: Int,
        layerIndex: Int,
        requiredTemplate: String,
        layerTemplate: String
    ) -> String {
        if isRequiredBodyPart {
            return fill(
                requiredTemplate,
                key: "outfits_worn_required_body_part",
                slotLabel: slotLabel,
                fallback: "\(slotLabel) \u{00B7} "
                    + "Required body part"
            )
        }
        if layerCount > 1 && layerIndex >= 0 {
            let filled = fill(
                layerTemplate,
                key: "outfits_worn_layer",
                slotLabel: slotLabel,
                fallback: "\(slotLabel) \u{00B7} "
                    + "Layer \(layerIndex + 1)"
            )
            return filled.replacingOccurrences(
                of: "%2$lld", with: "\(layerIndex + 1)"
            )
        }
        return slotLabel
    }

    static func subtitle(
        slotLabel: String,
        isRequiredBodyPart: Bool,
        layerCount: Int,
        layerIndex: Int,
        locale: Locale
    ) -> String {
        subtitle(
            slotLabel: slotLabel,
            isRequiredBodyPart: isRequiredBodyPart,
            layerCount: layerCount,
            layerIndex: layerIndex,
            requiredTemplate: L10n.Shell.Outfits
                .wornRequiredBodyPart.localized(in: locale),
            layerTemplate: L10n.Shell.Outfits
                .wornLayer.localized(in: locale)
        )
    }

    private static func fill(
        _ template: String, key: String,
        slotLabel: String, fallback: String
    ) -> String {
        let trimmed = template.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != key,
              trimmed.contains("%1$@") else {
            return fallback
        }
        return trimmed.replacingOccurrences(
            of: "%1$@", with: slotLabel
        )
    }
}

// Mirror cycle 1042: Try-on revert per-item attachment
// points (Android 822a9aaf). Before it, revert restored
// every attachment with attachmentPt = ATTACHMENT_ADD_FLAG
// (0x80) alone, so the simulator re-attached each item at
// its default point instead of the point it wore in the
// pre-try-on snapshot. Android now sanitizes the snapshot
// point (coerceAtLeast(0) and 0x7F -- the add flag bit is
// never part of a point id), threads a per-item map keyed
// by BOTH link target id and item id into the batch rez,
// resolves target-first then item then 0, and ORs the
// sanitized point with the add flag. The RLVa gate and
// blocked-slot reporting consume the same sanitized point;
// the worn-attachment fallback is recorded only for
// point > 0, keyed by link target. iOS has no try-on
// session seam yet, so this is the pure policy half: the
// session bridge supplies snapshot/current sets and owns
// gate + transmit. Touch/single-window shell parameters
// do not change the wire values. UNVERIFIED-ON-APPLE.

enum TryOnRevertAttachmentPolicy {
    /// Android `Messages.ATTACHMENT_ADD_FLAG`.
    static let attachmentAddFlag = 0x80

    /// One pre-try-on snapshot attachment.
    struct SnapshotEntry: Equatable {
        let itemId: UUID
        let targetId: UUID
        let pointId: Int
        /// Temporary-on-rez attachments are never part of
        /// the baseline outfit (Android 695110a2): the
        /// snapshot capture filters them and the restore
        /// plan drops any that slip through.
        let isTemporaryOnRez: Bool

        init(
            itemId: UUID,
            targetId: UUID,
            pointId: Int,
            isTemporaryOnRez: Bool = false
        ) {
            self.itemId = itemId
            self.targetId = targetId
            self.pointId = pointId
            self.isTemporaryOnRez = isTemporaryOnRez
        }
    }

    /// One attachment the revert will restore.
    struct RestoreEntry: Equatable {
        let itemId: UUID
        let targetId: UUID
        /// Sanitized point id (never carries the add flag).
        let pointId: Int
    }

    struct RestorePlan: Equatable {
        let entries: [RestoreEntry]
        /// Sanitized point by item id AND link target id
        /// (Android `attachmentPointByItemId`).
        let pointByItemId: [UUID: Int]
        /// (targetId, pointId) fallback records, point > 0
        /// only (Android `wornAttachmentTracker`).
        let fallbackRecords: [(targetId: UUID, pointId: Int)]

        static func == (lhs: RestorePlan,
                        rhs: RestorePlan) -> Bool {
            lhs.entries == rhs.entries
                && lhs.pointByItemId == rhs.pointByItemId
                && lhs.fallbackRecords.count
                    == rhs.fallbackRecords.count
                && zip(lhs.fallbackRecords,
                       rhs.fallbackRecords).allSatisfy {
                    $0.targetId == $1.targetId
                        && $0.pointId == $1.pointId
                }
        }
    }

    /// Android `pointId.coerceAtLeast(0) and 0x7F`.
    static func sanitizedPointId(_ raw: Int) -> Int {
        max(raw, 0) & 0x7F
    }

    /// Wire `attachmentPt` for one batch-rez item:
    /// target-keyed point wins, then item-keyed, then 0;
    /// sanitized, OR-ed with the add flag.
    static func attachmentPoint(
        pointByItemId: [UUID: Int],
        targetId: UUID,
        itemId: UUID
    ) -> Int {
        let resolved = pointByItemId[targetId]
            ?? pointByItemId[itemId] ?? 0
        return sanitizedPointId(resolved) | attachmentAddFlag
    }

    /// Android `isMovedAttachmentPoint` (695110a2): both
    /// points sanitized, both known (> 0), and different.
    /// An unknown point on either side is never a move.
    static func isMovedAttachmentPoint(
        baselinePointId: Int,
        currentPointId: Int
    ) -> Bool {
        let baseline = sanitizedPointId(baselinePointId)
        let current = sanitizedPointId(currentPointId)
        return baseline > 0 && current > 0 && current != baseline
    }

    /// Snapshot attachments not currently worn -- plus
    /// worn ones that moved to a different point, which
    /// Android treats as removed from the baseline and
    /// force-rezzes at the baseline point (695110a2) --
    /// in snapshot order, with the per-item point map
    /// and fallback records Android builds before
    /// transmit. Temporary-on-rez snapshot entries and
    /// nil-UUID identities never restore. The caller
    /// still runs its attach gate per entry (on the
    /// sanitized point) and drops blocked ones.
    /// `currentPointByItemId` is keyed by item id; an
    /// item worn at an unknown point keeps the old
    /// skip-worn behaviour.
    static func restorePlan(
        snapshot: [SnapshotEntry],
        currentAttachmentIds: Set<UUID>,
        currentPointByItemId: [UUID: Int] = [:]
    ) -> RestorePlan {
        let nilUUID = UUID(
            uuid: (0, 0, 0, 0, 0, 0, 0, 0,
                   0, 0, 0, 0, 0, 0, 0, 0))
        var entries: [RestoreEntry] = []
        var pointByItemId: [UUID: Int] = [:]
        var fallback: [(targetId: UUID, pointId: Int)] = []
        for snap in snapshot
        where !snap.isTemporaryOnRez
            && snap.itemId != nilUUID
            && snap.targetId != nilUUID
            && (!currentAttachmentIds.contains(snap.itemId)
                || isMovedAttachmentPoint(
                    baselinePointId: snap.pointId,
                    currentPointId: currentPointByItemId[snap.itemId] ?? 0)) {
            let pt = sanitizedPointId(snap.pointId)
            entries.append(RestoreEntry(
                itemId: snap.itemId,
                targetId: snap.targetId, pointId: pt))
            pointByItemId[snap.targetId] = pt
            if snap.itemId != snap.targetId {
                pointByItemId[snap.itemId] = pt
            }
            if pt > 0 {
                fallback.append((snap.targetId, pt))
            }
        }
        return RestorePlan(
            entries: entries, pointByItemId: pointByItemId,
            fallbackRecords: fallback)
    }

    /// One currently worn attachment during a try-on
    /// revert (Android `curRec`): raw point id plus the
    /// label the blocked-slot report shows verbatim.
    struct CurrentEntry: Equatable {
        let itemId: UUID
        let pointId: Int
        let pointLabel: String
    }

    /// Android `TryOnBlockedSlot`: label, gate reason, and
    /// the point the block is attributed to.
    struct BlockedSlot: Equatable {
        let slotLabel: String
        let reason: String
        let pointId: Int
    }

    struct DetachGatePlan: Equatable {
        let blockedSlots: [BlockedSlot]
        /// Items whose detach gate passed, in current
        /// order; the host runs its attach gate / detach
        /// transmit for these next.
        let proceedItemIds: [UUID]
    }

    /// Android 0f2c8812 try-on revert ordering: the detach
    /// gate runs FIRST for every current attachment the
    /// revert would remove -- added try-on items and
    /// baseline items moved to a different point -- so a
    /// detach-blocked item reports the CURRENT point as
    /// its blocked slot, never the baseline point the
    /// attach gate would attribute it to, and never
    /// reaches the attach gate at all. Unmoved baseline
    /// items are skipped without consulting the gate.
    /// `detachBlockReason` is the host RLVa gate: it
    /// receives the item and the SANITIZED current point
    /// (host maps it to the canonical point name, empty
    /// when unknown, as Android `orEmpty()`) and returns
    /// the block reason, or nil to allow. Presentation-
    /// free for the single-window touch shell: the sheet
    /// host renders `blockedSlots` verbatim.
    static func detachGatePlan(
        current: [CurrentEntry],
        baselinePointByItemId: [UUID: Int],
        detachBlockReason: (UUID, Int) -> String?
    ) -> DetachGatePlan {
        var blocked: [BlockedSlot] = []
        var proceed: [UUID] = []
        for entry in current {
            if let baseline = baselinePointByItemId[entry.itemId],
               !isMovedAttachmentPoint(
                   baselinePointId: baseline,
                   currentPointId: entry.pointId) {
                continue
            }
            let sanitizedCurrent = sanitizedPointId(entry.pointId)
            if let reason = detachBlockReason(
                entry.itemId, sanitizedCurrent) {
                blocked.append(BlockedSlot(
                    slotLabel: entry.pointLabel,
                    reason: reason,
                    pointId: sanitizedCurrent))
            } else {
                proceed.append(entry.itemId)
            }
        }
        return DetachGatePlan(
            blockedSlots: blocked, proceedItemIds: proceed)
    }
}

// MARK: - Crowd Diet attachment labels (session 1991)

// Android 425aa110 finishes localizing Crowd Diet: an
// unnamed attachment with no point label keeps a BLANK
// stored name (no baked English "Attachment"), the
// generic label is resolved at display time, the RLVa
// detach-restricted reason is a string resource, and a
// disconnected restore reports the typed
// TryOnRevertFailureReason with no English failure
// message. iOS had no Crowd Diet seam (code search:
// docs only). This lands the pure label/reason policy
// beside TryOnBlockedSlot; host wiring (planner,
// Avatar Health shed rows, blocked notice, xcstrings)
// is owed. UNVERIFIED-ON-APPLE.

/// Crowd Diet stored/display attachment labels and the
/// RLVa detach-restricted reason (Android 425aa110).
enum CrowdDietAttachmentLabelPolicy {
    static let genericKey = "enum.attachment_point.generic"
    static let genericEnglish = "Attachment"
    static let rlvaDetachKey =
        "crowd_diet.rlva_detach_restricted"
    static let rlvaDetachEnglish =
        "Detaching is restricted by RLVa"

    private static func isBlank(_ value: String?) -> Bool {
        guard let value else { return true }
        return value.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty
    }

    /// Blank / raw-key / control-char localized results
    /// degrade to the Android English fallback verbatim.
    private static func localized(
        key: String, english: String,
        localize: (String, String) -> String
    ) -> String {
        let trimmed = localize(key, english)
            .trimmingCharacters(
                in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != key,
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return english }
        return trimmed
    }

    /// Android planner candidate name: a non-blank script
    /// name wins only while the attachment display name
    /// is blank; else the non-blank display name; else
    /// the point label, which may itself be blank. The
    /// generic "Attachment" is never baked in here.
    static func storedName(
        displayName: String?, scriptName: String?,
        pointLabel: String
    ) -> String {
        if isBlank(displayName), !isBlank(scriptName),
           let scriptName {
            return scriptName
        }
        if !isBlank(displayName), let displayName {
            return displayName
        }
        return pointLabel
    }

    /// Android candidate point label: the formatted point
    /// label, else the matched script entry's label
    /// verbatim (empty when there is none).
    static func storedPointLabel(
        pointLabel: String, scriptPointLabel: String?
    ) -> String {
        isBlank(pointLabel)
            ? (scriptPointLabel ?? "") : pointLabel
    }

    /// Display-time generic label (Avatar Health shed
    /// row): a blank stored name shows the localized
    /// generic attachment label; anything else verbatim.
    static func displayName(
        name: String,
        localize: (String, String) -> String
    ) -> String {
        guard isBlank(name) else { return name }
        return localized(
            key: genericKey, english: genericEnglish,
            localize: localize)
    }

    /// Locked-slot reason: a host RLVa block reason
    /// passes through verbatim (Android `?:` only
    /// replaces nil, so even a blank reason is kept --
    /// hosts must not feed one); nil resolves the
    /// localized detach-restricted string.
    static func rlvaDetachReason(
        blockReason: String?,
        localize: (String, String) -> String
    ) -> String {
        if let blockReason { return blockReason }
        return localized(
            key: rlvaDetachKey, english: rlvaDetachEnglish,
            localize: localize)
    }

    /// Android `lockedSlotsFrom`: slot label is the point
    /// label, else the (possibly blank) candidate name;
    /// a non-positive point id is unattributed (0 here,
    /// nil on Android).
    static func lockedSlot(
        pointLabel: String, name: String,
        rlvaBlockReason: String?, pointId: Int,
        localize: (String, String) -> String
    ) -> TryOnRevertAttachmentPolicy.BlockedSlot {
        TryOnRevertAttachmentPolicy.BlockedSlot(
            slotLabel: isBlank(pointLabel)
                ? name : pointLabel,
            reason: rlvaDetachReason(
                blockReason: rlvaBlockReason,
                localize: localize),
            pointId: pointId > 0 ? pointId : 0)
    }

    /// Blocked-notice slot label precedence (Android
    /// `formatBlockedNotice`): host-resolved wearable
    /// label, then point label, then a non-blank slot
    /// label verbatim, else the localized generic.
    /// Blank host labels fall through, never display.
    static func blockedSlotDisplayLabel(
        wearableLabel: String?, pointLabel: String?,
        slotLabel: String,
        localize: (String, String) -> String
    ) -> String {
        if !isBlank(wearableLabel), let wearableLabel {
            return wearableLabel
        }
        if !isBlank(pointLabel), let pointLabel {
            return pointLabel
        }
        if !isBlank(slotLabel) { return slotLabel }
        return localized(
            key: genericKey, english: genericEnglish,
            localize: localize)
    }
}

/// Typed try-on revert failure (Android
/// TryOnRevertFailureReason). A disconnected Crowd Diet
/// restore carries `.notConnected` and NO English
/// failure message; the notice resolves from the type.
enum TryOnRevertFailureReason: Equatable, Sendable {
    case notConnected
    case cofSyncFailed

    var localizationKey: String {
        switch self {
        case .notConnected:
            return "crowd_diet.notice.not_connected"
        case .cofSyncFailed:
            return "try_on.notice.revert_cof_sync_failed"
        }
    }

    /// Android fallbackText verbatim.
    var englishFallback: String {
        switch self {
        case .notConnected:
            return "Connect to Second Life before "
                + "using Crowd Diet."
        case .cofSyncFailed:
            return "Failed to update Current Outfit "
                + "folder while reverting try-on changes."
        }
    }

    func message(
        localize: (String, String) -> String
    ) -> String {
        let trimmed = localize(
            localizationKey, englishFallback
        ).trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != localizationKey,
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return englishFallback }
        return trimmed
    }

    /// Android `formatFailureNotice`: the typed reason
    /// wins, else a non-blank caller message verbatim,
    /// else the generic outfit-action-failed string.
    static func failureNotice(
        reason: TryOnRevertFailureReason?,
        message: String?,
        localize: (String, String) -> String
    ) -> String {
        if let reason {
            return reason.message(localize: localize)
        }
        if let message,
           !message.trimmingCharacters(
               in: .whitespacesAndNewlines
           ).isEmpty {
            return message
        }
        let key = "outfits.action_failed"
        let english = "Outfit action failed."
        let trimmed = localize(key, english)
            .trimmingCharacters(
                in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != key,
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return english }
        return trimmed
    }
}

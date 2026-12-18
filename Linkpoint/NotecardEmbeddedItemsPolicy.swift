import Foundation

// Mirror cycle 593 (iOS): LLEmbeddedItems preservation
// contract for notecard editing/saving.
//
// Origin: Android PR #806 (merge e3f55cdc, head
// fc6f945b) "Preserve LLEmbeddedItems blocks when
// encoding and saving notecards" (7 files):
// - NotecardParser.parse returns ParsedNotecard
//   (bodyText, embeddedItemsBlock, embeddedItemCount);
//   the raw block is captured verbatim by raw-byte line
//   scan (block opens at braceDepth 1, count read at
//   depth 2, nested braces tracked, inner count and
//   Text length lines are decoys), CRLF and multi-byte
//   UTF-8 names preserved byte-exact.
// - encodeLindenNotecard(body, block) writes a supplied
//   non-empty block verbatim (newline appended if
//   missing) instead of the hardcoded count 0 block.
// - fetchNotecard / fetchNotecardByAssetId carry the
//   parsed block; fetchNotecardText stays body-only.
// - saveNotecardText resolves: supplied block, else
//   load existing asset (cache/ViewerAsset) and reuse
//   its block, failing closed if it cannot load;
//   create passes preserveExistingEmbeddedItems=false.
// - Editor Edit mode carries block+count through reader
//   and inventory paths and shows "Contains N embedded
//   item(s) - preserved on save." when count > 0.
//
// iOS audit at ccf5545d: the shell NotecardParser in
// Inventory.swift (BC-1 copy) was extract-only with a
// count-0 encoder; fetchNotecardText is body-only and
// the CommerceInventoryStore save fallback encodes via
// NotecardEncoder (count 0) - editing a notecard with
// embedded items would strip them on iOS too. This
// cycle extends that parser in place (parse +
// ParsedNotecard + encode overload; no second codec)
// and pins the save/editor decisions here. Credited,
// not duplicated: NotecardFetchSession ephemeral
// session (capability URL + payload never persisted),
// NotecardEditorRules, InventoryCapabilityUploadClient.
//
// Defects not copied:
// - Android treats a supplied EMPTY block as count 0
//   (silent strip); here empty supplied falls through
//   to load-existing / fail-closed like nil.
// - Android encodes any non-empty supplied bytes
//   verbatim without validation; here a block must
//   validate (prefix, balanced braces ending at the
//   closing brace, count line) or the save fails
//   closed - never a count-0 fallback.
// - Android coerces negative/unparseable count to 0,
//   hiding the notice while items are preserved; here
//   a present block with unknown count still shows the
//   generic preserved notice.
// - Android drops a captured block when no Text length
//   follows; here parse reports the section present so
//   save can fail closed instead of stripping unknown
//   embedded content. A block captured from another
//   card never attaches (item-id binding).
//
// iOS parameters (translation, not copy): touch,
// single-window, safe areas, strict lifecycle. The
// editor is a sheet; the preserved notice is static
// text inside the safe area, read by VoiceOver, scaling
// with Dynamic Type, never a touch target that blocks
// the 44pt Save/Cancel controls. Block bytes live in
// memory only, bound to the item id - never written to
// UserDefaults or disk (capability-URL hygiene). A save
// requested while the scene is not active is deferred
// to activation; nothing uploads from the background.
// No entitlement is claimed; same vectors govern
// iosArm64 / iosSimulatorArm64. UNVERIFIED-ON-APPLE.

/// Structured representation of a single item inside a Linden text version 2
/// `LLEmbeddedItems` block. Retains item/asset IDs, types, description, and
/// permission masks so embedded items can be opened, copied to inventory, or
/// re-serialized when attachments are added or removed.
struct NotecardEmbeddedItem: Identifiable, Equatable, Hashable, Sendable {
    var extCharIndex: Int
    var itemId: UUID
    var parentId: UUID
    var assetId: UUID?
    var shadowId: UUID?
    var name: String
    var description: String
    var assetType: Int
    var assetTypeToken: String
    var invType: Int
    var invTypeToken: String
    var flags: UInt32
    var baseMask: UInt32
    var ownerMask: UInt32
    var groupMask: UInt32
    var everyoneMask: UInt32
    var nextOwnerMask: UInt32
    var creatorId: UUID
    var ownerId: UUID
    var lastOwnerId: UUID
    var groupId: UUID
    var saleType: Int
    var salePrice: Int
    var creationDate: Int32

    var id: String {
        "\(extCharIndex)-\(itemId.uuidString)"
    }

    init(
        extCharIndex: Int = 0,
        itemId: UUID = InventoryStreaming.nullUuid,
        parentId: UUID = InventoryStreaming.nullUuid,
        assetId: UUID? = nil,
        shadowId: UUID? = nil,
        name: String,
        description: String = "",
        assetType: Int = -1,
        assetTypeToken: String? = nil,
        invType: Int = -1,
        invTypeToken: String? = nil,
        flags: UInt32 = 0,
        baseMask: UInt32 = InventoryPermissions.permAll,
        ownerMask: UInt32 = InventoryPermissions.permAll,
        groupMask: UInt32 = 0,
        everyoneMask: UInt32 = 0,
        nextOwnerMask: UInt32 = InventoryPermissions.permAll,
        creatorId: UUID = InventoryStreaming.nullUuid,
        ownerId: UUID = InventoryStreaming.nullUuid,
        lastOwnerId: UUID = InventoryStreaming.nullUuid,
        groupId: UUID = InventoryStreaming.nullUuid,
        saleType: Int = 0,
        salePrice: Int = 0,
        creationDate: Int32 = 0
    ) {
        self.extCharIndex = extCharIndex
        self.itemId = itemId
        self.parentId = parentId
        self.assetId = assetId
        self.shadowId = shadowId
        self.name = name
        self.description = description
        self.assetType = assetType
        self.assetTypeToken = assetTypeToken
            ?? NotecardEmbeddedItemsPolicy.assetTypeToken(for: assetType)
        self.invType = invType
        self.invTypeToken = invTypeToken
            ?? NotecardEmbeddedItemsPolicy.invTypeToken(for: invType, assetType: assetType)
        self.flags = flags
        self.baseMask = baseMask
        self.ownerMask = ownerMask
        self.groupMask = groupMask
        self.everyoneMask = everyoneMask
        self.nextOwnerMask = nextOwnerMask
        self.creatorId = creatorId
        self.ownerId = ownerId
        self.lastOwnerId = lastOwnerId
        self.groupId = groupId
        self.saleType = saleType
        self.salePrice = salePrice
        self.creationDate = creationDate
    }

    init(from item: InventoryItemInfo, extCharIndex: Int = 0) {
        self.init(
            extCharIndex: extCharIndex,
            itemId: item.id,
            parentId: item.parentId,
            assetId: item.assetId,
            shadowId: nil,
            name: item.name,
            description: item.description,
            assetType: item.assetType,
            assetTypeToken: NotecardEmbeddedItemsPolicy.assetTypeToken(for: item.assetType),
            invType: item.invType,
            invTypeToken: NotecardEmbeddedItemsPolicy.invTypeToken(
                for: item.invType,
                assetType: item.assetType
            ),
            flags: UInt32(bitPattern: Int32(truncatingIfNeeded: item.flags)),
            baseMask: item.baseMask,
            ownerMask: item.ownerMask,
            groupMask: item.groupMask,
            everyoneMask: item.everyoneMask,
            nextOwnerMask: item.nextOwnerMask,
            creatorId: item.creatorId,
            ownerId: item.ownerId,
            lastOwnerId: item.lastOwnerId,
            groupId: item.groupId,
            saleType: item.saleType,
            salePrice: item.salePrice,
            creationDate: item.creationDate
        )
    }

    func toInventoryItemInfo(
        parentId fallbackParentId: UUID = InventoryStreaming.nullUuid
    ) -> InventoryItemInfo {
        InventoryItemInfo(
            id: itemId,
            parentId: parentId == InventoryStreaming.nullUuid ? fallbackParentId : parentId,
            name: name,
            assetType: assetType,
            description: description,
            assetId: assetId,
            invType: invType >= 0 ? invType : 0,
            flags: Int(Int32(bitPattern: flags)),
            creatorId: creatorId,
            ownerId: ownerId,
            lastOwnerId: lastOwnerId,
            groupId: groupId,
            groupOwned: false,
            baseMask: baseMask,
            ownerMask: ownerMask,
            groupMask: groupMask,
            everyoneMask: everyoneMask,
            nextOwnerMask: nextOwnerMask,
            saleType: saleType,
            salePrice: salePrice,
            creationDate: creationDate
        )
    }
}

enum NotecardEmbeddedItemsPolicy {
    static let minimumTouchTarget: Double = 44
    static let noticeAccessibilityIdentifier =
        "notecard_editor_embedded_items_notice"
    static let blockPersistedToDisk = false
    static let loadFailureMessage =
        "Could not load existing notecard before saving "
            + "to preserve embedded items"

    /// Allowed asset types for notecard attachments, matching Firestorm
    /// `LLViewerTextEditor::handleDragAndDrop`.
    static let attachableAssetTypes: Set<Int> = [
        InventoryActionLogic.assetTexture,
        InventoryActionLogic.assetSound,
        InventoryActionLogic.assetCallingCard,
        InventoryActionLogic.assetLandmark,
        InventoryActionLogic.assetClothing,
        InventoryActionLogic.assetObject,
        InventoryActionLogic.assetNotecard,
        InventoryActionLogic.assetScript,
        InventoryActionLogic.assetBodyPart,
        InventoryActionLogic.assetAnimation,
        InventoryActionLogic.assetGesture,
        InventoryActionLogic.assetMesh,
        InventoryActionLogic.assetSettings,
        InventoryActionLogic.assetMaterial,
    ]

    enum EmbeddedOpenAction: Equatable, Sendable {
        case previewTexture
        case teleportLandmark
        case openNotecard
        case copyToInventory
    }

    enum AttachEligibility: Equatable, Sendable {
        case eligible
        case ineligible(reason: String)

        var isEligible: Bool {
            if case .eligible = self { return true }
            return false
        }

        var reason: String? {
            if case .ineligible(let reason) = self { return reason }
            return nil
        }
    }

    struct EditContext: Equatable, Sendable {
        var itemId: String
        var embeddedItemsBlock: [UInt8]?
        var embeddedItemCount: Int
        var embeddedSectionPresent: Bool
        var embeddedItems: [NotecardEmbeddedItem]
        var attachmentsModified: Bool

        init(
            itemId: String,
            parsed: NotecardParser.ParsedNotecard
        ) {
            self.itemId = itemId
            embeddedItemsBlock = parsed.embeddedItemsBlock
            embeddedItemCount = parsed.embeddedItemCount
            embeddedSectionPresent = parsed.embeddedSectionPresent
            if !parsed.embeddedItems.isEmpty {
                embeddedItems = parsed.embeddedItems
            } else {
                embeddedItems = NotecardEmbeddedItemsPolicy.embeddedItems(
                    from: parsed.embeddedItemsBlock
                )
            }
            attachmentsModified = false
        }

        init(
            itemId: String,
            embeddedItemsBlock: [UInt8]?,
            embeddedItemCount: Int,
            embeddedSectionPresent: Bool,
            embeddedItems: [NotecardEmbeddedItem],
            attachmentsModified: Bool
        ) {
            self.itemId = itemId
            self.embeddedItemsBlock = embeddedItemsBlock
            self.embeddedItemCount = embeddedItemCount
            self.embeddedSectionPresent = embeddedSectionPresent
            self.embeddedItems = embeddedItems
            self.attachmentsModified = attachmentsModified
        }

        func applies(toItemId other: String) -> Bool {
            itemId == other
        }

        /// Returns a copy with updated embedded items serialized into a fresh
        /// `LLEmbeddedItems` block, marking attachments modified.
        func withUpdatedAttachments(_ items: [NotecardEmbeddedItem]) -> EditContext {
            let reindexed = items.enumerated().map { index, item -> NotecardEmbeddedItem in
                var copy = item
                copy.extCharIndex = index
                return copy
            }
            let encoded = NotecardParser.encodeEmbeddedItemsBlock(reindexed)
            return EditContext(
                itemId: itemId,
                embeddedItemsBlock: encoded,
                embeddedItemCount: reindexed.count,
                embeddedSectionPresent: true,
                embeddedItems: reindexed,
                attachmentsModified: true
            )
        }
    }

    static func notice(
        embeddedItemCount: Int, hasEmbeddedBlock: Bool
    ) -> String? {
        if embeddedItemCount == 1 {
            return "Contains 1 embedded item \u{2014} preserved on save."
        }
        if embeddedItemCount > 1 {
            return "Contains \(embeddedItemCount) embedded items "
                + "\u{2014} preserved on save."
        }
        if hasEmbeddedBlock {
            return "Contains embedded items \u{2014} preserved on save."
        }
        return nil
    }

    static func openAction(forAssetType assetType: Int) -> EmbeddedOpenAction {
        switch assetType {
        case InventoryActionLogic.assetTexture:
            return .previewTexture
        case InventoryActionLogic.assetLandmark:
            return .teleportLandmark
        case InventoryActionLogic.assetNotecard:
            return .openNotecard
        default:
            return .copyToInventory
        }
    }

    static func iconName(forAssetType assetType: Int) -> String {
        switch assetType {
        case InventoryActionLogic.assetTexture: return "photo"
        case InventoryActionLogic.assetSound: return "speaker.wave.2"
        case InventoryActionLogic.assetCallingCard: return "person.crop.square"
        case InventoryActionLogic.assetLandmark: return "mappin.and.ellipse"
        case InventoryActionLogic.assetClothing: return "tshirt"
        case InventoryActionLogic.assetObject: return "cube"
        case InventoryActionLogic.assetNotecard: return "doc.text"
        case InventoryActionLogic.assetScript: return "chevron.left.forwardslash.chevron.right"
        case InventoryActionLogic.assetBodyPart: return "figure.stand"
        case InventoryActionLogic.assetAnimation: return "figure.walk"
        case InventoryActionLogic.assetGesture: return "hand.wave"
        case InventoryActionLogic.assetMesh: return "cube.transparent"
        case InventoryActionLogic.assetSettings: return "sun.max"
        case InventoryActionLogic.assetMaterial: return "paintpalette"
        default: return "doc"
        }
    }

    /// Validates whether `item` can be attached to an editable notecard,
    /// matching Firestorm `LLViewerTextEditor::handleDragAndDrop`
    /// (`PERM_ITEM_UNRESTRICTED` = Modify | Copy | Transfer on next-owner mask).
    static func attachEligibility(for item: InventoryItemInfo) -> AttachEligibility {
        if item.isLink {
            return .ineligible(
                reason: "Cannot attach \"\(item.name)\": inventory links cannot be embedded in a notecard. Attach the original item instead."
            )
        }
        guard attachableAssetTypes.contains(item.assetType) else {
            return .ineligible(
                reason: "Cannot attach \"\(item.name)\": \(InventoryActionLogic.assetTypeLabel(item.assetType)) items cannot be embedded in a notecard."
            )
        }
        let effectiveNextOwner = item.nextOwnerMask & item.ownerMask
        if (effectiveNextOwner & InventoryPermissions.permCMT) != InventoryPermissions.permCMT {
            var missing: [String] = []
            if effectiveNextOwner & InventoryPermissions.permModify == 0 {
                missing.append("Modify")
            }
            if effectiveNextOwner & InventoryPermissions.permCopy == 0 {
                missing.append("Copy")
            }
            if effectiveNextOwner & InventoryPermissions.permTransfer == 0 {
                missing.append("Transfer")
            }
            return .ineligible(
                reason: "Cannot attach \"\(item.name)\": next-owner permissions must include Modify, Copy, and Transfer (missing \(missing.joined(separator: ", ")))."
            )
        }
        return .eligible
    }

    static func assetTypeCode(for token: String) -> Int {
        let lower = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let numeric = Int(lower) { return numeric }
        switch lower {
        case "texture", "texture_tga": return InventoryActionLogic.assetTexture
        case "sound", "sound_wav": return InventoryActionLogic.assetSound
        case "callcard": return InventoryActionLogic.assetCallingCard
        case "landmark": return InventoryActionLogic.assetLandmark
        case "clothing": return InventoryActionLogic.assetClothing
        case "object": return InventoryActionLogic.assetObject
        case "notecard": return InventoryActionLogic.assetNotecard
        case "lsltext", "script": return InventoryActionLogic.assetScript
        case "bodypart": return InventoryActionLogic.assetBodyPart
        case "animatn", "animation": return InventoryActionLogic.assetAnimation
        case "gesture": return InventoryActionLogic.assetGesture
        case "mesh": return InventoryActionLogic.assetMesh
        case "settings": return InventoryActionLogic.assetSettings
        case "material": return InventoryActionLogic.assetMaterial
        default: return -1
        }
    }

    static func assetTypeToken(for code: Int) -> String {
        switch code {
        case InventoryActionLogic.assetTexture: return "texture"
        case InventoryActionLogic.assetSound: return "sound"
        case InventoryActionLogic.assetCallingCard: return "callcard"
        case InventoryActionLogic.assetLandmark: return "landmark"
        case InventoryActionLogic.assetClothing: return "clothing"
        case InventoryActionLogic.assetObject: return "object"
        case InventoryActionLogic.assetNotecard: return "notecard"
        case InventoryActionLogic.assetScript: return "lsltext"
        case InventoryActionLogic.assetBodyPart: return "bodypart"
        case InventoryActionLogic.assetAnimation: return "animatn"
        case InventoryActionLogic.assetGesture: return "gesture"
        case InventoryActionLogic.assetMesh: return "mesh"
        case InventoryActionLogic.assetSettings: return "settings"
        case InventoryActionLogic.assetMaterial: return "material"
        default: return "none"
        }
    }

    static func invTypeCode(for token: String) -> Int {
        let lower = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let numeric = Int(lower) { return numeric }
        switch lower {
        case "texture": return 0
        case "sound": return 1
        case "callcard": return 2
        case "landmark": return 3
        case "object": return 6
        case "notecard": return 7
        case "script", "lsltext": return 10
        case "snapshot": return 15
        case "attach": return 17
        case "wearable": return 18
        case "animation", "animatn": return 19
        case "gesture": return 20
        case "mesh": return 22
        case "settings": return 25
        case "material": return 26
        default: return -1
        }
    }

    static func invTypeToken(for code: Int, assetType: Int) -> String {
        switch code {
        case 0: return assetType == InventoryActionLogic.assetTexture ? "texture" : defaultInvTypeToken(forAssetType: assetType)
        case 1: return "sound"
        case 2: return "callcard"
        case 3: return "landmark"
        case 6: return "object"
        case 7: return "notecard"
        case 10: return "script"
        case 15: return "snapshot"
        case 17: return "attach"
        case 18: return "wearable"
        case 19: return "animation"
        case 20: return "gesture"
        case 22: return "mesh"
        case 25: return "settings"
        case 26: return "material"
        default: return defaultInvTypeToken(forAssetType: assetType)
        }
    }

    private static func defaultInvTypeToken(forAssetType assetType: Int) -> String {
        switch assetType {
        case InventoryActionLogic.assetTexture: return "texture"
        case InventoryActionLogic.assetSound: return "sound"
        case InventoryActionLogic.assetCallingCard: return "callcard"
        case InventoryActionLogic.assetLandmark: return "landmark"
        case InventoryActionLogic.assetClothing, InventoryActionLogic.assetBodyPart: return "wearable"
        case InventoryActionLogic.assetObject: return "object"
        case InventoryActionLogic.assetNotecard: return "notecard"
        case InventoryActionLogic.assetScript: return "script"
        case InventoryActionLogic.assetAnimation: return "animation"
        case InventoryActionLogic.assetGesture: return "gesture"
        case InventoryActionLogic.assetMesh: return "mesh"
        case InventoryActionLogic.assetSettings: return "settings"
        case InventoryActionLogic.assetMaterial: return "material"
        default: return "object"
        }
    }

    static func saleTypeCode(for token: String) -> Int {
        let lower = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let numeric = Int(lower) { return numeric }
        switch lower {
        case "not": return 0
        case "orig": return 1
        case "copy": return 2
        case "cntn": return 3
        default: return 0
        }
    }

    static func saleTypeToken(for code: Int) -> String {
        switch code {
        case 1: return "orig"
        case 2: return "copy"
        case 3: return "cntn"
        default: return "not"
        }
    }

    private struct EmbeddedItemBuilder {
        var extCharIndex: Int
        var itemId = InventoryStreaming.nullUuid
        var parentId = InventoryStreaming.nullUuid
        var assetId: UUID?
        var shadowId: UUID?
        var name = ""
        var description = ""
        var assetType = -1
        var assetTypeToken: String?
        var invType = -1
        var invTypeToken: String?
        var flags: UInt32 = 0
        var baseMask: UInt32 = InventoryPermissions.permAll
        var ownerMask: UInt32 = InventoryPermissions.permAll
        var groupMask: UInt32 = 0
        var everyoneMask: UInt32 = 0
        var nextOwnerMask: UInt32 = InventoryPermissions.permAll
        var creatorId = InventoryStreaming.nullUuid
        var ownerId = InventoryStreaming.nullUuid
        var lastOwnerId = InventoryStreaming.nullUuid
        var groupId = InventoryStreaming.nullUuid
        var saleType = 0
        var salePrice = 0
        var creationDate: Int32 = 0
        var hasContent = false

        func build() -> NotecardEmbeddedItem {
            NotecardEmbeddedItem(
                extCharIndex: extCharIndex,
                itemId: itemId,
                parentId: parentId,
                assetId: assetId,
                shadowId: shadowId,
                name: name,
                description: description,
                assetType: assetType,
                assetTypeToken: assetTypeToken,
                invType: invType,
                invTypeToken: invTypeToken,
                flags: flags,
                baseMask: baseMask,
                ownerMask: ownerMask,
                groupMask: groupMask,
                everyoneMask: everyoneMask,
                nextOwnerMask: nextOwnerMask,
                creatorId: creatorId,
                ownerId: ownerId,
                lastOwnerId: lastOwnerId,
                groupId: groupId,
                saleType: saleType,
                salePrice: salePrice,
                creationDate: creationDate
            )
        }
    }

    private enum EmbeddedSubBlock {
        case none
        case permissions
        case saleInfo
    }

    private static func parseKeyValue(_ trimmed: Substring) -> (String, String)? {
        guard let splitIdx = trimmed.firstIndex(where: { $0 == " " || $0 == "\t" }) else {
            return nil
        }
        let key = String(trimmed[..<splitIdx]).lowercased()
        let rawVal = trimmed[splitIdx...].drop(while: { $0 == " " || $0 == "\t" })
        return (key, String(rawVal))
    }

    private static func stripPipe(_ raw: String) -> String {
        let withoutPipe = raw.hasSuffix("|") ? String(raw.dropLast()) : raw
        return withoutPipe.trimmingCharacters(in: .whitespaces)
    }

    private static func parseHexU32(_ raw: String) -> UInt32? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.lowercased().hasPrefix("0x") {
            return UInt32(cleaned.dropFirst(2), radix: 16)
        }
        return UInt32(cleaned, radix: 16)
    }

    private static func applyDepth3Field(
        key: String,
        value: String,
        to builder: inout EmbeddedItemBuilder
    ) {
        let trimmedVal = value.trimmingCharacters(in: .whitespacesAndNewlines)
        switch key {
        case "item_id":
            if let uuid = UUID(uuidString: trimmedVal) {
                builder.itemId = uuid
                builder.hasContent = true
            }
        case "parent_id":
            if let uuid = UUID(uuidString: trimmedVal) {
                builder.parentId = uuid
            }
        case "asset_id":
            if let uuid = UUID(uuidString: trimmedVal) {
                builder.assetId = uuid == InventoryStreaming.nullUuid ? nil : uuid
                builder.hasContent = true
            }
        case "shadow_id":
            if let uuid = UUID(uuidString: trimmedVal) {
                builder.shadowId = uuid == InventoryStreaming.nullUuid ? nil : uuid
                builder.hasContent = true
            }
        case "type":
            builder.assetTypeToken = trimmedVal
            builder.assetType = assetTypeCode(for: trimmedVal)
            builder.hasContent = true
        case "inv_type":
            builder.invTypeToken = trimmedVal
            builder.invType = invTypeCode(for: trimmedVal)
        case "flags":
            if let parsed = parseHexU32(trimmedVal) {
                builder.flags = parsed
            }
        case "name":
            let name = stripPipe(value)
            if !name.isEmpty {
                builder.name = name
                builder.hasContent = true
            }
        case "desc":
            builder.description = stripPipe(value)
        case "creation_date":
            if let parsed = Int32(trimmedVal) {
                builder.creationDate = parsed
            }
        default:
            break
        }
    }

    private static func applyDepth4Field(
        subBlock: EmbeddedSubBlock,
        key: String,
        value: String,
        to builder: inout EmbeddedItemBuilder
    ) {
        let trimmedVal = value.trimmingCharacters(in: .whitespacesAndNewlines)
        switch subBlock {
        case .permissions:
            switch key {
            case "base_mask":
                if let parsed = parseHexU32(trimmedVal) { builder.baseMask = parsed }
            case "owner_mask":
                if let parsed = parseHexU32(trimmedVal) { builder.ownerMask = parsed }
            case "group_mask":
                if let parsed = parseHexU32(trimmedVal) { builder.groupMask = parsed }
            case "everyone_mask":
                if let parsed = parseHexU32(trimmedVal) { builder.everyoneMask = parsed }
            case "next_owner_mask":
                if let parsed = parseHexU32(trimmedVal) { builder.nextOwnerMask = parsed }
            case "creator_id":
                if let uuid = UUID(uuidString: trimmedVal) { builder.creatorId = uuid }
            case "owner_id":
                if let uuid = UUID(uuidString: trimmedVal) { builder.ownerId = uuid }
            case "last_owner_id":
                if let uuid = UUID(uuidString: trimmedVal) { builder.lastOwnerId = uuid }
            case "group_id":
                if let uuid = UUID(uuidString: trimmedVal) { builder.groupId = uuid }
            default:
                break
            }
        case .saleInfo:
            switch key {
            case "sale_type":
                builder.saleType = saleTypeCode(for: trimmedVal)
            case "sale_price":
                if let parsed = Int(trimmedVal) { builder.salePrice = parsed }
            default:
                break
            }
        case .none:
            break
        }
    }

    static func embeddedItems(from block: [UInt8]?) -> [NotecardEmbeddedItem] {
        guard let block, !block.isEmpty else { return [] }
        let text = String(decoding: block, as: UTF8.self)
        var items: [NotecardEmbeddedItem] = []
        var depth = 0
        var current: EmbeddedItemBuilder?
        var pendingSubBlock: EmbeddedSubBlock = .none
        var activeSubBlock: EmbeddedSubBlock = .none

        for rawLine in text.split(
            omittingEmptySubsequences: false,
            whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }
        ) {
            let trimmed = rawLine.drop(while: { $0 == " " || $0 == "\t" })

            if depth == 2 {
                if trimmed.hasPrefix("ext char index ") {
                    let idxStr = trimmed.dropFirst("ext char index ".count)
                        .trimmingCharacters(in: .whitespaces)
                    let idx = Int(idxStr) ?? items.count
                    if current == nil {
                        current = EmbeddedItemBuilder(extCharIndex: idx)
                    } else {
                        current?.extCharIndex = idx
                    }
                } else if trimmed.hasPrefix("inv_item") {
                    if current == nil {
                        current = EmbeddedItemBuilder(extCharIndex: items.count)
                    }
                }
            } else if depth == 3 {
                if trimmed.hasPrefix("permissions") {
                    pendingSubBlock = .permissions
                } else if trimmed.hasPrefix("sale_info") {
                    pendingSubBlock = .saleInfo
                } else if var builder = current, let (key, value) = parseKeyValue(trimmed) {
                    applyDepth3Field(key: key, value: value, to: &builder)
                    current = builder
                }
            } else if depth == 4, var builder = current, let (key, value) = parseKeyValue(trimmed) {
                applyDepth4Field(subBlock: activeSubBlock, key: key, value: value, to: &builder)
                current = builder
            }

            for ch in trimmed {
                if ch == "{" {
                    depth += 1
                    if depth == 2, current == nil {
                        current = EmbeddedItemBuilder(extCharIndex: items.count)
                    } else if depth == 4 {
                        activeSubBlock = pendingSubBlock
                        pendingSubBlock = .none
                    }
                } else if ch == "}" {
                    if depth == 4 {
                        activeSubBlock = .none
                    } else if depth == 2 {
                        if let builder = current, builder.hasContent {
                            items.append(builder.build())
                        }
                        current = nil
                        pendingSubBlock = .none
                        activeSubBlock = .none
                    }
                    if depth > 0 { depth -= 1 }
                }
            }
        }
        return items
    }

    static func embeddedItemNames(from block: [UInt8]?) -> [String] {
        embeddedItems(from: block).map(\.name).filter { !$0.isEmpty }
    }

    static func isValidEmbeddedBlock(_ block: [UInt8]) -> Bool {
        let prefix = Array("LLEmbeddedItems ".utf8)
        guard block.count > prefix.count,
              Array(block[..<prefix.count]) == prefix
        else { return false }
        var end = block.count
        while end > 0,
              block[end - 1] == 0x0A || block[end - 1] == 0x0D
              || block[end - 1] == 0x20 || block[end - 1] == 0x09 {
            end -= 1
        }
        guard end > 0, block[end - 1] == 0x7D else { return false }
        var depth = 0
        var opened = false
        var sawCount = false
        let countMarker = Array("count ".utf8)
        for i in 0 ..< end {
            if depth == 1, i + countMarker.count <= end,
               Array(block[i ..< i + countMarker.count]) == countMarker,
               i == 0 || block[i - 1] == 0x0A {
                sawCount = true
            }
            if block[i] == 0x7B {
                depth += 1
                opened = true
            } else if block[i] == 0x7D {
                depth -= 1
                if depth < 0 { return false }
                if depth == 0, i != end - 1 { return false }
            }
        }
        return opened && depth == 0 && sawCount
    }

    enum SaveResolution: Equatable, Sendable {
        case useSuppliedBlock
        case loadExistingFirst
        case createWithoutPreservation
        case failClosed(reason: String)
    }

    static func saveResolution(
        suppliedBlock: [UInt8]?,
        preserveExisting: Bool,
        isCreate: Bool,
        hasReadableAssetId: Bool
    ) -> SaveResolution {
        if let suppliedBlock, !suppliedBlock.isEmpty {
            return isValidEmbeddedBlock(suppliedBlock)
                ? .useSuppliedBlock
                : .failClosed(reason: "invalid embedded items block")
        }
        if isCreate || !preserveExisting {
            return .createWithoutPreservation
        }
        if hasReadableAssetId {
            return .loadExistingFirst
        }
        return .failClosed(reason: loadFailureMessage)
    }

    enum LoadedResolution: Equatable, Sendable {
        case useLoadedBlock
        case useEmptyBlock
        case failClosed(reason: String)
    }

    static func loadedResolution(
        parsed: NotecardParser.ParsedNotecard?,
        loadSucceeded: Bool
    ) -> LoadedResolution {
        guard loadSucceeded, let parsed else {
            return .failClosed(reason: loadFailureMessage)
        }
        if let block = parsed.embeddedItemsBlock {
            return isValidEmbeddedBlock(block)
                ? .useLoadedBlock
                : .failClosed(reason: "invalid embedded items block")
        }
        if parsed.embeddedSectionPresent {
            return .failClosed(
                reason: "embedded items section could not be read"
            )
        }
        return .useEmptyBlock
    }

    enum UploadTiming: Equatable, Sendable {
        case uploadNow
        case deferUntilSceneActive
    }

    static func uploadTiming(sceneActive: Bool) -> UploadTiming {
        sceneActive ? .uploadNow : .deferUntilSceneActive
    }
}

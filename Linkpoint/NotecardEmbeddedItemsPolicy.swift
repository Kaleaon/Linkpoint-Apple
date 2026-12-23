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

enum NotecardEmbeddedItemsPolicy {
    static let minimumTouchTarget: Double = 44
    static let noticeAccessibilityIdentifier =
        "notecard_editor_embedded_items_notice"
    static let blockPersistedToDisk = false
    static let loadFailureMessage =
        "Could not load existing notecard before saving "
            + "to preserve embedded items"

    /// The 14 Second Life asset types eligible to be embedded in a notecard,
    /// matching Firestorm's `LLViewerTextEditor::handleDragAndDrop`.
    static let embeddableAssetTypes: Set<Int> = [
        0, // Texture
        1, // Sound
        2, // Calling Card
        3, // Landmark
        5, // Clothing
        6, // Object
        7, // Notecard
        10, // LSL Script
        13, // Body Part
        20, // Animation
        21, // Gesture
        49, // Mesh
        56, // Settings
        57, // Material
    ]

    /// Unrestricted next-owner permission mask (`PERM_ITEM_UNRESTRICTED` = Copy | Modify | Transfer).
    static let unrestrictedNextOwnerMask: UInt32 = InventoryPermissions.permCMT

    /// Primary open action routing for an embedded item, matching Firestorm's
    /// `LLViewerTextEditor::openEmbeddedItem`.
    enum EmbeddedItemOpenBehavior: Equatable, Sendable {
        case openTexture
        case teleportLandmark
        case openNotecard
        case promptCopyToInventory
    }

    static func openBehavior(for assetType: Int) -> EmbeddedItemOpenBehavior {
        switch assetType {
        case 0:
            return .openTexture
        case 3:
            return .teleportLandmark
        case 7:
            return .openNotecard
        default:
            return .promptCopyToInventory
        }
    }

    static func systemImage(for assetType: Int) -> String {
        switch assetType {
        case 0: return "photo"
        case 1: return "speaker.wave.2"
        case 2: return "person.crop.rectangle"
        case 3: return "mappin.and.ellipse"
        case 5, 13: return "tshirt"
        case 6, 49: return "shippingbox"
        case 7: return "doc.text"
        case 10: return "chevron.left.forwardslash.chevron.right"
        case 20: return "figure.walk"
        case 21: return "hand.wave"
        case 56: return "sun.max"
        case 57: return "square.3.layers.3d"
        default: return "paperclip"
        }
    }

    /// Returns true when `item` is one of the 14 embeddable Second Life asset types
    /// and has unrestricted next-owner permissions (`PERM_ITEM_UNRESTRICTED`) plus
    /// owner copy+transfer rights, matching `LLViewerTextEditor::handleDragAndDrop`.
    static func isEligibleForNotecardAttachment(_ item: InventoryItemInfo) -> Bool {
        guard !item.isLink, embeddableAssetTypes.contains(item.assetType) else {
            return false
        }
        let hasUnrestrictedNextOwner =
            (item.nextOwnerMask & unrestrictedNextOwnerMask) == unrestrictedNextOwnerMask
        let ownerCopyTransfer = InventoryPermissions.permCopy | InventoryPermissions.permTransfer
        let hasOwnerCopyTransfer = (item.effectiveAllowedMask() & ownerCopyTransfer) == ownerCopyTransfer
        return hasUnrestrictedNextOwner && hasOwnerCopyTransfer
    }

    /// Resolves `item` (unwrapping loaded `AT_LINK` items), excludes Trash, and
    /// validates notecard attachment eligibility.
    static func resolveEligibleAttachment(
        in snapshot: InventorySnapshot,
        item: InventoryItemInfo
    ) -> InventoryItemInfo? {
        guard !snapshot.isItemInTrash(item) else { return nil }
        let resolved = snapshot.resolveLinkedItem(item)
        guard !snapshot.isItemInTrash(resolved) else { return nil }
        guard isEligibleForNotecardAttachment(resolved) else { return nil }
        return resolved
    }

    /// Structured representation of one inventory item inside an `LLEmbeddedItems`
    /// block. Preserves `rawEntryBytes` for untouched entries so re-encoding a
    /// modified block keeps untouched items byte-exact.
    struct EmbeddedItem: Identifiable, Equatable, Hashable, Sendable {
        var itemId: UUID
        var parentId: UUID
        var assetId: UUID?
        var name: String
        var description: String
        var assetType: Int
        var invType: Int
        var flags: Int
        var creatorId: UUID
        var ownerId: UUID
        var lastOwnerId: UUID
        var groupId: UUID
        var baseMask: UInt32
        var ownerMask: UInt32
        var groupMask: UInt32
        var everyoneMask: UInt32
        var nextOwnerMask: UInt32
        var saleType: Int
        var salePrice: Int
        var creationDate: Int32
        var extCharIndex: Int
        var rawEntryBytes: [UInt8]?

        var id: String {
            "\(itemId.uuidString.lowercased())-\(extCharIndex)"
        }

        var openBehavior: EmbeddedItemOpenBehavior {
            NotecardEmbeddedItemsPolicy.openBehavior(for: assetType)
        }

        init(
            itemId: UUID,
            parentId: UUID = InventoryStreaming.nullUuid,
            assetId: UUID? = nil,
            name: String,
            description: String = "",
            assetType: Int = 0,
            invType: Int = 0,
            flags: Int = 0,
            creatorId: UUID = InventoryStreaming.nullUuid,
            ownerId: UUID = InventoryStreaming.nullUuid,
            lastOwnerId: UUID = InventoryStreaming.nullUuid,
            groupId: UUID = InventoryStreaming.nullUuid,
            baseMask: UInt32 = InventoryPermissions.permAll,
            ownerMask: UInt32 = InventoryPermissions.permAll,
            groupMask: UInt32 = 0,
            everyoneMask: UInt32 = 0,
            nextOwnerMask: UInt32 = InventoryPermissions.permCMT,
            saleType: Int = 0,
            salePrice: Int = 0,
            creationDate: Int32 = 0,
            extCharIndex: Int = 0,
            rawEntryBytes: [UInt8]? = nil
        ) {
            self.itemId = itemId
            self.parentId = parentId
            self.assetId = assetId
            self.name = name
            self.description = description
            self.assetType = assetType
            self.invType = invType
            self.flags = flags
            self.creatorId = creatorId
            self.ownerId = ownerId
            self.lastOwnerId = lastOwnerId
            self.groupId = groupId
            self.baseMask = baseMask
            self.ownerMask = ownerMask
            self.groupMask = groupMask
            self.everyoneMask = everyoneMask
            self.nextOwnerMask = nextOwnerMask
            self.saleType = saleType
            self.salePrice = salePrice
            self.creationDate = creationDate
            self.extCharIndex = extCharIndex
            self.rawEntryBytes = rawEntryBytes
        }

        init(from item: InventoryItemInfo, extCharIndex: Int = 0) {
            self.itemId = item.id
            self.parentId = item.parentId
            self.assetId = item.assetId
            self.name = item.name
            self.description = item.description
            self.assetType = item.assetType
            self.invType = item.invType
            self.flags = item.flags
            self.creatorId = item.creatorId
            self.ownerId = item.ownerId
            self.lastOwnerId = item.lastOwnerId
            self.groupId = item.groupId
            self.baseMask = item.baseMask
            self.ownerMask = item.ownerMask
            self.groupMask = item.groupMask
            self.everyoneMask = item.everyoneMask
            self.nextOwnerMask = item.nextOwnerMask
            self.saleType = item.saleType
            self.salePrice = item.salePrice
            self.creationDate = item.creationDate
            self.extCharIndex = extCharIndex
            self.rawEntryBytes = nil
        }

        func toInventoryItemInfo(parentId fallbackParentId: UUID) -> InventoryItemInfo {
            InventoryItemInfo(
                id: itemId,
                parentId: parentId == InventoryStreaming.nullUuid ? fallbackParentId : parentId,
                name: name.isEmpty ? assetTypeLabel(for: assetType) : name,
                assetType: assetType,
                description: description,
                assetId: assetId,
                invType: invType,
                flags: flags,
                creatorId: creatorId,
                ownerId: ownerId,
                lastOwnerId: lastOwnerId,
                groupId: groupId,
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

    struct EditContext: Equatable, Sendable {
        var itemId: String
        var embeddedItemsBlock: [UInt8]?
        var embeddedItemCount: Int
        var embeddedSectionPresent: Bool

        init(
            itemId: String,
            parsed: NotecardParser.ParsedNotecard
        ) {
            self.itemId = itemId
            embeddedItemsBlock = parsed.embeddedItemsBlock
            embeddedItemCount = parsed.embeddedItemCount
            embeddedSectionPresent = parsed.embeddedSectionPresent
        }

        init(
            itemId: String,
            embeddedItemsBlock: [UInt8]?,
            embeddedItemCount: Int,
            embeddedSectionPresent: Bool
        ) {
            self.itemId = itemId
            self.embeddedItemsBlock = embeddedItemsBlock
            self.embeddedItemCount = embeddedItemCount
            self.embeddedSectionPresent = embeddedSectionPresent
        }

        var embeddedItems: [EmbeddedItem] {
            NotecardEmbeddedItemsPolicy.parseEmbeddedItems(from: embeddedItemsBlock)
        }

        var isUnreadableSection: Bool {
            guard embeddedSectionPresent else { return false }
            guard let block = embeddedItemsBlock, !block.isEmpty else { return true }
            return !NotecardEmbeddedItemsPolicy.isValidEmbeddedBlock(block)
        }

        func applies(toItemId other: String) -> Bool {
            itemId == other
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

    static func embeddedItemNames(from block: [UInt8]?) -> [String] {
        guard let block, !block.isEmpty else { return [] }
        // Normalize CRLF/CR first: Swift sees "\r\n" as one grapheme
        // cluster, so split(whereSeparator: { $0 == "\n" }) never
        // splits a CRLF block. Decoded copy only; raw bytes untouched.
        let text = String(decoding: block, as: UTF8.self)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var names: [String] = []
        var depth = 0
        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" }) {
            let line = rawLine.hasSuffix("\r") ? rawLine.dropLast() : rawLine
            let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
            if depth == 3,
               trimmed.hasPrefix("name\t") || trimmed.hasPrefix("name ") {
                let valueStart = trimmed.dropFirst(4).drop(while: { $0 == " " || $0 == "\t" })
                let withoutPipe = valueStart.hasSuffix("|") ? valueStart.dropLast() : valueStart
                let name = String(withoutPipe).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty {
                    names.append(name)
                }
            }
            for ch in trimmed {
                if ch == "{" {
                    depth += 1
                } else if ch == "}" {
                    if depth > 0 { depth -= 1 }
                }
            }
        }
        return names
    }

    /// Parses structured `EmbeddedItem` entries from a raw `LLEmbeddedItems` block,
    /// capturing each item's exact raw entry bytes so untouched entries survive
    /// re-encoding byte-for-byte.
    static func parseEmbeddedItems(from block: [UInt8]?) -> [EmbeddedItem] {
        guard let block, !block.isEmpty else { return [] }
        var items: [EmbeddedItem] = []
        var depth = 0
        var entryStart: Int?
        var entryIndex = 0

        for idx in 0 ..< block.count {
            let byte = block[idx]
            if byte == 0x7B { // '{'
                depth += 1
                if depth == 2 {
                    entryStart = idx
                }
            } else if byte == 0x7D { // '}'
                if depth == 2, let start = entryStart {
                    let rawEntry = Array(block[start ... idx])
                    if let parsed = parseSingleEmbeddedEntry(rawEntry, fallbackIndex: entryIndex) {
                        items.append(parsed)
                        entryIndex += 1
                    }
                    entryStart = nil
                }
                if depth > 0 {
                    depth -= 1
                }
            }
        }
        return items
    }

    private static func parseSingleEmbeddedEntry(
        _ rawEntry: [UInt8],
        fallbackIndex: Int
    ) -> EmbeddedItem? {
        let text = String(decoding: rawEntry, as: UTF8.self)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var depth = 0
        var sectionStack: [String] = []
        var pendingSection: String?

        var extCharIndex = fallbackIndex
        var itemId = InventoryStreaming.nullUuid
        var parentId = InventoryStreaming.nullUuid
        var assetId: UUID?
        var name = ""
        var description = ""
        var assetType = -1
        var invType = -1
        var flags = 0
        var creatorId = InventoryStreaming.nullUuid
        var ownerId = InventoryStreaming.nullUuid
        var lastOwnerId = InventoryStreaming.nullUuid
        var groupId = InventoryStreaming.nullUuid
        var baseMask: UInt32 = InventoryPermissions.permAll
        var ownerMask: UInt32 = InventoryPermissions.permAll
        var groupMask: UInt32 = 0
        var everyoneMask: UInt32 = 0
        var nextOwnerMask: UInt32 = InventoryPermissions.permCMT
        var saleType = 0
        var salePrice = 0
        var creationDate: Int32 = 0
        var sawItemData = false

        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" }) {
            let line = rawLine.hasSuffix("\r") ? rawLine.dropLast() : rawLine
            let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
            let trimmedStr = String(trimmed)

            if trimmedStr == "{" {
                depth += 1
                sectionStack.append(pendingSection ?? "")
                pendingSection = nil
                continue
            }
            if trimmedStr == "}" {
                if depth > 0 { depth -= 1 }
                if !sectionStack.isEmpty { sectionStack.removeLast() }
                pendingSection = nil
                continue
            }

            if depth == 1 {
                if trimmedStr.hasPrefix("ext char index ") {
                    let rawIdx = trimmedStr.dropFirst("ext char index ".count)
                        .trimmingCharacters(in: .whitespaces)
                    if let parsedIdx = Int(rawIdx) {
                        extCharIndex = parsedIdx
                    }
                } else if trimmedStr.hasPrefix("inv_item") {
                    pendingSection = "inv_item"
                    sawItemData = true
                }
            } else if depth == 2 {
                if trimmedStr.hasPrefix("permissions") {
                    pendingSection = "permissions"
                } else if trimmedStr.hasPrefix("sale_info") {
                    pendingSection = "sale_info"
                } else if let (key, value) = splitKeyValue(trimmedStr) {
                    sawItemData = true
                    switch key {
                    case "item_id":
                        if let uuid = UUID(uuidString: value) { itemId = uuid }
                    case "parent_id":
                        if let uuid = UUID(uuidString: value) { parentId = uuid }
                    case "asset_id", "shadow_id":
                        if let uuid = UUID(uuidString: value), uuid != InventoryStreaming.nullUuid {
                            assetId = uuid
                        }
                    case "type":
                        assetType = parseAssetTypeCode(value)
                    case "inv_type":
                        invType = parseInventoryTypeCode(value)
                    case "flags":
                        flags = Int(UInt32(value, radix: 16) ?? UInt32(value) ?? 0)
                    case "name":
                        name = stripTrailingPipe(value)
                    case "desc":
                        description = stripTrailingPipe(value)
                    case "creation_date":
                        creationDate = Int32(value) ?? 0
                    default:
                        break
                    }
                }
            } else if depth == 3, let (key, value) = splitKeyValue(trimmedStr) {
                let activeSection = sectionStack.last ?? ""
                if activeSection == "permissions" {
                    switch key {
                    case "base_mask":
                        baseMask = UInt32(value, radix: 16) ?? baseMask
                    case "owner_mask":
                        ownerMask = UInt32(value, radix: 16) ?? ownerMask
                    case "group_mask":
                        groupMask = UInt32(value, radix: 16) ?? groupMask
                    case "everyone_mask":
                        everyoneMask = UInt32(value, radix: 16) ?? everyoneMask
                    case "next_owner_mask":
                        nextOwnerMask = UInt32(value, radix: 16) ?? nextOwnerMask
                    case "creator_id":
                        if let uuid = UUID(uuidString: value) { creatorId = uuid }
                    case "owner_id":
                        if let uuid = UUID(uuidString: value) { ownerId = uuid }
                    case "last_owner_id":
                        if let uuid = UUID(uuidString: value) { lastOwnerId = uuid }
                    case "group_id":
                        if let uuid = UUID(uuidString: value) { groupId = uuid }
                    default:
                        break
                    }
                } else if activeSection == "sale_info" {
                    switch key {
                    case "sale_type":
                        saleType = parseSaleTypeCode(value)
                    case "sale_price":
                        salePrice = Int(value) ?? 0
                    default:
                        break
                    }
                }
            }

            // Handle inline braces if present on the same line.
            for ch in trimmedStr {
                if ch == "{" {
                    depth += 1
                    sectionStack.append(pendingSection ?? "")
                    pendingSection = nil
                } else if ch == "}" {
                    if depth > 0 { depth -= 1 }
                    if !sectionStack.isEmpty { sectionStack.removeLast() }
                    pendingSection = nil
                }
            }
        }

        guard sawItemData else { return nil }
        return EmbeddedItem(
            itemId: itemId,
            parentId: parentId,
            assetId: assetId,
            name: name,
            description: description,
            assetType: assetType,
            invType: invType,
            flags: flags,
            creatorId: creatorId,
            ownerId: ownerId,
            lastOwnerId: lastOwnerId,
            groupId: groupId,
            baseMask: baseMask,
            ownerMask: ownerMask,
            groupMask: groupMask,
            everyoneMask: everyoneMask,
            nextOwnerMask: nextOwnerMask,
            saleType: saleType,
            salePrice: salePrice,
            creationDate: creationDate,
            extCharIndex: extCharIndex,
            rawEntryBytes: rawEntry
        )
    }

    /// Serializes a single `EmbeddedItem` entry. Untouched items with `rawEntryBytes`
    /// are emitted byte-for-byte; newly attached items are formatted in canonical
    /// Second Life `LLInventoryItem::exportFile` syntax.
    private static func serializeEmbeddedItemEntry(_ item: EmbeddedItem, index: Int) -> [UInt8] {
        if let raw = item.rawEntryBytes, !raw.isEmpty {
            return raw
        }
        let safeName = sanitizePipeField(item.name)
        let safeDesc = sanitizePipeField(item.description)
        let assetUuidStr = (item.assetId ?? InventoryStreaming.nullUuid).uuidString.lowercased()
        let lines = [
            "{",
            "ext char index \(index)",
            "\tinv_item\t0",
            "\t{",
            "\t\titem_id\t\(item.itemId.uuidString.lowercased())",
            "\t\tparent_id\t\(item.parentId.uuidString.lowercased())",
            "\tpermissions 0",
            "\t{",
            "\t\tbase_mask\t\(formatHexMask(item.baseMask))",
            "\t\towner_mask\t\(formatHexMask(item.ownerMask))",
            "\t\tgroup_mask\t\(formatHexMask(item.groupMask))",
            "\t\teveryone_mask\t\(formatHexMask(item.everyoneMask))",
            "\t\tnext_owner_mask\t\(formatHexMask(item.nextOwnerMask))",
            "\t\tcreator_id\t\(item.creatorId.uuidString.lowercased())",
            "\t\towner_id\t\(item.ownerId.uuidString.lowercased())",
            "\t\tlast_owner_id\t\(item.lastOwnerId.uuidString.lowercased())",
            "\t\tgroup_id\t\(item.groupId.uuidString.lowercased())",
            "\t}",
            "\t\tasset_id\t\(assetUuidStr)",
            "\t\ttype\t\(assetTypeWireName(item.assetType))",
            "\t\tinv_type\t\(inventoryTypeWireName(item.invType, assetType: item.assetType))",
            "\t\tflags\t\(formatHexMask(UInt32(bitPattern: Int32(truncatingIfNeeded: item.flags))))",
            "\tsale_info\t0",
            "\t{",
            "\t\tsale_type\t\(saleTypeWireName(item.saleType))",
            "\t\tsale_price\t\(item.salePrice)",
            "\t}",
            "\t\tname\t\(safeName)|",
            "\t\tdesc\t\(safeDesc)|",
            "\t\tcreation_date\t\(item.creationDate)",
            "\t}",
            "}",
        ]
        return Array(lines.joined(separator: "\n").utf8)
    }

    /// Encodes a complete `LLEmbeddedItems version 1` block from structured items,
    /// preserving untouched items' `rawEntryBytes` verbatim.
    static func encodeEmbeddedItemsBlock(_ items: [EmbeddedItem]) -> [UInt8] {
        var bytes = Array("LLEmbeddedItems version 1\n{\ncount \(items.count)\n".utf8)
        for (index, item) in items.enumerated() {
            let entry = serializeEmbeddedItemEntry(item, index: index)
            bytes.append(contentsOf: entry)
            if entry.last != 0x0A {
                bytes.append(0x0A)
            }
        }
        bytes.append(0x7D) // '}'
        return bytes
    }

    private static func splitKeyValue(_ line: String) -> (String, String)? {
        guard let sepIdx = line.firstIndex(where: { $0 == "\t" || $0 == " " }) else {
            return nil
        }
        let key = String(line[..<sepIdx])
        let value = String(line[sepIdx...]).trimmingCharacters(in: .whitespaces)
        return (key, value)
    }

    private static func stripTrailingPipe(_ value: String) -> String {
        let withoutPipe = value.hasSuffix("|") ? String(value.dropLast()) : value
        return withoutPipe.trimmingCharacters(in: .whitespaces)
    }

    private static func sanitizePipeField(_ value: String) -> String {
        value
            .replacingOccurrences(of: "|", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private static func formatHexMask(_ mask: UInt32) -> String {
        let hex = String(mask, radix: 16, uppercase: false)
        if hex.count >= 8 { return hex }
        return String(repeating: "0", count: 8 - hex.count) + hex
    }

    private static func parseAssetTypeCode(_ value: String) -> Int {
        switch value.lowercased() {
        case "texture": return 0
        case "sound": return 1
        case "callcard": return 2
        case "landmark": return 3
        case "script": return 4
        case "clothing": return 5
        case "object": return 6
        case "notecard": return 7
        case "category": return 8
        case "lsltext": return 10
        case "lslbyte": return 11
        case "txtr_tga": return 12
        case "bodypart": return 13
        case "animatn": return 20
        case "gesture": return 21
        case "simstate": return 22
        case "link": return 24
        case "link_f": return 25
        case "mesh": return 49
        case "settings": return 56
        case "material": return 57
        default: return Int(value) ?? -1
        }
    }

    private static func assetTypeWireName(_ code: Int) -> String {
        switch code {
        case 0: return "texture"
        case 1: return "sound"
        case 2: return "callcard"
        case 3: return "landmark"
        case 4: return "script"
        case 5: return "clothing"
        case 6: return "object"
        case 7: return "notecard"
        case 8: return "category"
        case 10: return "lsltext"
        case 11: return "lslbyte"
        case 12: return "txtr_tga"
        case 13: return "bodypart"
        case 20: return "animatn"
        case 21: return "gesture"
        case 22: return "simstate"
        case 24: return "link"
        case 25: return "link_f"
        case 49: return "mesh"
        case 56: return "settings"
        case 57: return "material"
        default: return "\(code)"
        }
    }

    private static func parseInventoryTypeCode(_ value: String) -> Int {
        switch value.lowercased() {
        case "texture": return 0
        case "sound": return 1
        case "callcard": return 2
        case "landmark": return 3
        case "object": return 6
        case "notecard": return 7
        case "category": return 8
        case "root": return 9
        case "script": return 10
        case "snapshot": return 15
        case "attach": return 17
        case "wearable": return 18
        case "animation": return 19
        case "gesture": return 20
        case "mesh": return 22
        case "settings": return 25
        case "material": return 26
        default: return Int(value) ?? -1
        }
    }

    private static func inventoryTypeWireName(_ invType: Int, assetType: Int) -> String {
        switch invType {
        case 0: return assetType == 0 ? "texture" : defaultInventoryTypeWireName(for: assetType)
        case 1: return "sound"
        case 2: return "callcard"
        case 3: return "landmark"
        case 6: return "object"
        case 7: return "notecard"
        case 8: return "category"
        case 9: return "root"
        case 10: return "script"
        case 15: return "snapshot"
        case 17: return "attach"
        case 18: return "wearable"
        case 19: return "animation"
        case 20: return "gesture"
        case 22: return "mesh"
        case 25: return "settings"
        case 26: return "material"
        default: return defaultInventoryTypeWireName(for: assetType)
        }
    }

    private static func defaultInventoryTypeWireName(for assetType: Int) -> String {
        switch assetType {
        case 0: return "texture"
        case 1: return "sound"
        case 2: return "callcard"
        case 3: return "landmark"
        case 5, 13: return "wearable"
        case 6: return "object"
        case 7: return "notecard"
        case 10: return "script"
        case 20: return "animation"
        case 21: return "gesture"
        case 49: return "mesh"
        case 56: return "settings"
        case 57: return "material"
        default: return "object"
        }
    }

    private static func parseSaleTypeCode(_ value: String) -> Int {
        switch value.lowercased() {
        case "not": return 0
        case "orig": return 1
        case "copy": return 2
        case "cntn": return 3
        default: return Int(value) ?? 0
        }
    }

    private static func saleTypeWireName(_ saleType: Int) -> String {
        switch saleType {
        case 1: return "orig"
        case 2: return "copy"
        case 3: return "cntn"
        default: return "not"
        }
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

/// Pure `ViewerAsset` notecard download URL builder
/// (`?notecard_id=<uuid>`) with `EndpointSecurityPolicy`
/// enforcement (session 1831), mirroring
/// `GestureViewerAssetURL`: an opted-in cleartext custom
/// grid's cap validates, a strict grid rejects it, and a
/// stale `notecard_id` query item is replaced, never
/// duplicated.
enum NotecardViewerAssetURL {
    static func build(
        capUrl: String,
        assetId: UUID,
        policy: EndpointSecurityPolicy
    ) -> URL? {
        let trimmed = capUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              (try? policy.validateUrl(trimmed)) != nil,
              var components = URLComponents(string: trimmed) else {
            return nil
        }
        var items = components.queryItems ?? []
        items.removeAll { $0.name == "notecard_id" }
        items.append(URLQueryItem(name: "notecard_id", value: assetId.uuidString.lowercased()))
        components.queryItems = items
        guard let url = components.url,
              (try? policy.validateUrl(url.absoluteString)) != nil else {
            return nil
        }
        return url
    }
}

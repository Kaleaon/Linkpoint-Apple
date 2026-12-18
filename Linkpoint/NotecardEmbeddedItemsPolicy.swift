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

    static let readerShelfAccessibilityIdentifier =
        "notecard_reader_embedded_items_shelf"
    static let editorShelfAccessibilityIdentifier =
        "notecard_editor_embedded_items_shelf"
    static let attachButtonAccessibilityIdentifier =
        "notecard_editor_attach_item_button"

    /// Asset types permitted for embedding in Second Life notecards,
    /// matching Firestorm `LLViewerTextEditor::handleDragAndDrop`.
    private static let embeddableAssetTypes: Set<Int> = [
        InventoryActionLogic.assetTexture,
        InventoryActionLogic.assetSound,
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

    /// Primary reader action when tapping an embedded item, matching
    /// Firestorm `LLViewerTextEditor::openEmbeddedItem`.
    enum ReaderPrimaryAction: Equatable, Sendable {
        case openTexture
        case teleportLandmark
        case openNestedNotecard
        case copyToInventory
    }

    static func readerPrimaryAction(
        for item: NotecardParser.EmbeddedItem
    ) -> ReaderPrimaryAction {
        switch item.type {
        case InventoryActionLogic.assetTexture:
            return .openTexture
        case InventoryActionLogic.assetLandmark:
            return .teleportLandmark
        case InventoryActionLogic.assetNotecard:
            return .openNestedNotecard
        default:
            return .copyToInventory
        }
    }

    /// Enforces Second Life copy-permission and asset-type rules before
    /// attaching an inventory item to a notecard.
    static func canEmbedInNotecard(
        _ item: InventoryItemInfo,
        notecardItemId: UUID? = nil,
        in snapshot: InventorySnapshot? = nil
    ) -> Bool {
        guard !item.isLink else { return false }
        guard item.canOwnerCopy else { return false }
        guard embeddableAssetTypes.contains(item.assetType) else { return false }
        if let notecardItemId, item.id == notecardItemId {
            return false
        }
        if let snapshot, snapshot.isItemInTrash(item) {
            return false
        }
        return true
    }

    static func nextExtCharIndex(
        for items: [NotecardParser.EmbeddedItem]
    ) -> Int {
        guard let maxIndex = items.map(\.extCharIndex).max() else {
            return 0
        }
        return max(0, maxIndex + 1)
    }

    static func parseEmbeddedItems(
        from block: [UInt8]?
    ) -> [NotecardParser.EmbeddedItem] {
        NotecardParser.parseEmbeddedItems(from: block)
    }

    struct EditContext: Equatable, Sendable {
        var itemId: String
        var embeddedItemsBlock: [UInt8]?
        var embeddedItemCount: Int
        var embeddedSectionPresent: Bool
        var embeddedItems: [NotecardParser.EmbeddedItem]

        init(
            itemId: String,
            parsed: NotecardParser.ParsedNotecard
        ) {
            self.itemId = itemId
            embeddedItemsBlock = parsed.embeddedItemsBlock
            embeddedItemCount = parsed.embeddedItemCount
            embeddedSectionPresent = parsed.embeddedSectionPresent
            embeddedItems = parsed.embeddedItems
        }

        init(
            itemId: String,
            embeddedItems: [NotecardParser.EmbeddedItem],
            originalBlock: [UInt8]? = nil,
            modified: Bool = true
        ) {
            self.itemId = itemId
            self.embeddedItems = embeddedItems
            embeddedItemCount = embeddedItems.count
            embeddedSectionPresent = true
            embeddedItemsBlock = NotecardParser.serializeEmbeddedItemsBlock(
                embeddedItems,
                originalBlock: originalBlock,
                modified: modified
            )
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
        let text = String(decoding: block, as: UTF8.self)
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

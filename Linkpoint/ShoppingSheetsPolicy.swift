// Linkpoint for iOS — shopping sheets / safe unpacking policy
// (mirror cycle 463, Android PR #117B shell half).
//
// Android feature c99b1162bce17093b26f8553a67c8a32b4bda3db
// shell files only: ObjectBuySheet.kt +478 new,
// BuildStudioSheet.kt +135/-11, ViewerHost.kt +73/-13,
// InfoScreens.kt +34/-4, WorldActionSheet.kt +51/-34,
// InventoryShoppingToolsUi.kt +20, test
// ShoppingSheetsAndUnpackTest.kt +108. The #117A core
// (buyObjectAsync / inventoryDeliveries / CRC) landed cycle
// 462 (InventoryStreamingPolicy.swift, remote 9efe1f2b) and is
// credited, not duplicated. This file is the pure, testable
// shell logic; SwiftUI lives in ShoppingSheetsViews.swift.
//
// iOS parameters (translation, never macOS/Android copy):
// touch sheet with safe-area padding, 44pt targets (Android
// 48dp), SF Symbols for task-item icons, polite VoiceOver live
// region for the balance strip (Android linkpointPoliteStatus).
//
// HONEST LINES: iOS has no WorldActionSheet/ObjectDetailsDialog
// or BuildStudio CONTENTS surface and no base task-inventory /
// deleteObject / rezInventoryItem verbs (D342.1) — the buy
// sheet and contents actions are callback-driven contracts the
// session layer must wire; nothing here sends a packet or
// pretends a purchase/copy/delete happened. UNVERIFIED-ON-APPLE:
// no Xcode here; vectors + swift_balance only.

import Foundation

// MARK: - Live object sale metadata (ObjectPropertiesFamily)

/// Live sale and ownership metadata resolved from `ObjectPropertiesFamily`
/// (`ViewerSession.requestObjectProperties` / `propertiesStore`).
struct ObjectSaleMetadata: Equatable {
    let objectId: UUID
    let name: String
    let description: String
    let ownerId: UUID?
    let groupId: UUID?
    let saleType: Int
    let salePrice: Int
    let baseMask: Int64
    let ownerMask: Int64
    let groupMask: Int64
    let everyoneMask: Int64
    let nextOwnerMask: Int64
    let clickAction: Int

    init(
        objectId: UUID,
        name: String,
        description: String,
        ownerId: UUID?,
        groupId: UUID?,
        saleType: Int,
        salePrice: Int,
        baseMask: Int64 = 0,
        ownerMask: Int64 = 0,
        groupMask: Int64 = 0,
        everyoneMask: Int64 = 0,
        nextOwnerMask: Int64 = 0,
        clickAction: Int = 0
    ) {
        self.objectId = objectId
        self.name = name
        self.description = description
        self.ownerId = ownerId
        self.groupId = groupId
        self.saleType = saleType
        self.salePrice = salePrice
        self.baseMask = baseMask
        self.ownerMask = ownerMask
        self.groupMask = groupMask
        self.everyoneMask = everyoneMask
        self.nextOwnerMask = nextOwnerMask
        self.clickAction = clickAction
    }

    var isForSale: Bool {
        ObjectBuySheetLogic.isForSale(saleType: saleType)
    }

    var isGroupOwned: Bool {
        // Android 23419a68 unified definition: group-owned
        // when the group is non-zero and the owner is nil,
        // zero, or the group itself (deeded objects report
        // owner == group). The old !hasOwner form missed
        // the deeded case and noted the group as an owner.
        GroupOwnedObjectPermissionPolicy.isGroupOwned(
            ownerId: ownerId, groupId: groupId)
    }

    var saleTypeLabel: String {
        ObjectBuySheetLogic.saleTypeLabel(for: saleType)
    }
}

// MARK: - Object buy sheet logic (Android ObjectBuySheetLogic, verbatim)

enum ObjectBuySheetLogic {
    static let permTransfer: Int64 = 0x0000_2000
    static let permModify: Int64 = 0x0000_4000
    static let permCopy: Int64 = 0x0000_8000

    /// True when `saleType` is one of the Second Life / OpenSim sale modes
    /// (`1 = Original`, `2 = Copy`, `3 = Contents`). `0` is not for sale.
    static func isForSale(saleType: Int) -> Bool {
        (1 ... 3).contains(saleType)
    }

    /// Human-readable label for an `ObjectPropertiesFamily` `SaleType` byte.
    static func saleTypeLabel(for saleType: Int) -> String {
        switch saleType {
        case 1: return "Original"
        case 2: return "Copy"
        case 3: return "Contents"
        default: return "Not for sale"
        }
    }

    /// US grouping, Android NumberFormat(Locale.US): 1420 -> "1,420".
    static func formatLinden(_ amount: Int) -> String {
        let negative = amount < 0
        var digits = String(amount.magnitude)
        var grouped = ""
        while digits.count > 3 {
            grouped = "," + digits.suffix(3) + grouped
            digits = String(digits.dropLast(3))
        }
        return (negative ? "-" : "") + digits + grouped
    }

    static func remainingBalance(balance: Int?, price: Int) -> Int? {
        balance.map { $0 - price }
    }

    /// Free items and unknown balance are not blocked locally.
    static func isUnaffordable(balance: Int?, price: Int) -> Bool {
        price > 0 && balance != nil && balance! < price
    }

    static func formatNextOwnerPerms(
        mask: Int64,
        labels: ObjectBuyNextOwnerPermLabels = .english
    ) -> String {
        var parts: [String] = []
        if mask & permCopy != 0 { parts.append(labels.copy) }
        if mask & permModify != 0 {
            parts.append(labels.modify)
        }
        if mask & permTransfer != 0 {
            parts.append(labels.transfer)
        }
        return parts.isEmpty
            ? labels.noTransfer
            : parts.joined(separator: " · ")
    }

    static func deliverySummary(
        saleType: Int, objectName: String,
        labels: ObjectBuyDeliveryLabels = .english
    ) -> String {
        switch saleType {
        case 1: return labels.original
        case 3:
            if objectName.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).isEmpty {
                return labels.contentsDefault
            }
            return labels.contentsNamedTemplate
                .replacingOccurrences(
                    of: "%1$@", with: objectName
                )
        default: return labels.receivedItems
        }
    }

    // Sheet copy / state (ObjectBuySheet composable, verbatim).

    static func clampedPrice(_ salePrice: Int) -> Int { max(salePrice, 0) }

    static func priceFormatted(
        price: Int, locale: Locale = .current
    ) -> String {
        BidiIsolationPolicy.isolateLtr(
            "L$\(formatLinden(price))", locale: locale
        )
    }

    static func balanceFormatted(
        balance: Int?, locale: Locale = .current
    ) -> String {
        balance.map {
            BidiIsolationPolicy.isolateLtr(
                "L$\(formatLinden($0))", locale: locale
            )
        } ?? "—"
    }

    static func remainingFormatted(
        balance: Int?, price: Int, locale: Locale = .current
    ) -> String {
        guard let remaining = remainingBalance(
            balance: balance, price: price
        ) else {
            return "—"
        }
        // Negating Int.min traps; strip formatLinden's sign.
        let label = remaining < 0
            ? "-L$" + String(formatLinden(remaining).dropFirst())
            : "L$\(formatLinden(remaining))"
        return BidiIsolationPolicy.isolateLtr(label, locale: locale)
    }

    static func contentsCountLabel(count: Int?) -> String {
        guard let count else { return "Contents (loading…)" }
        return count == 1 ? "Contents (1 item)" : "Contents (\(count) items)"
    }

    static func emptyContentsText(saleType: Int) -> String {
        saleType == 3
            ? "No contained items reported for this object."
            : "No extra items inside; purchases the object itself."
    }

    static let loadingContentsLabel = "Loading object contents…"

    static func insufficientBalanceText(price: Int, balance: Int?) -> String {
        "Insufficient balance: you need \(priceFormatted(price: price)) but have \(balanceFormatted(balance: balance))."
    }

    static func confirmTitle(submitting: Bool, price: Int) -> String {
        submitting ? "Processing…" : "Confirm Buy \(priceFormatted(price: price))"
    }

    static func confirmEnabled(
        submitting: Bool,
        balance: Int?,
        price: Int,
        guardrailGate: SpendGuardrailSheetGate? = nil
    ) -> Bool {
        !submitting
            && !isUnaffordable(balance: balance, price: price)
            && (guardrailGate?.canSend ?? true)
    }

    /// Evaluates L$ spend guardrails for an in-world object purchase.
    /// Free items (`price <= 0`) always pass without alerts or acknowledgement.
    static func spendGuardrailGate(
        price: Int,
        objectId: UUID?,
        objectName: String,
        ledger: [PaymentNotice],
        config: LindenSpendGuardrailConfig,
        acknowledged: Bool,
        nowMs: Int64
    ) -> SpendGuardrailSheetGate {
        let clamped = clampedPrice(price)
        let evaluation = LindenSpendGuardrailEvaluator.evaluate(
            amount: clamped,
            targetId: objectId,
            targetName: objectName,
            ledger: ledger,
            config: config,
            nowMs: nowMs
        )
        return SpendGuardrailSheetGate(
            evaluation: evaluation,
            acknowledged: clamped > 0 && acknowledged
        )
    }

    static func purchasedMessage(name: String, price: Int) -> String {
        "Purchased \(name) (\(priceFormatted(price: price)))"
    }

    /// Feedback line for a non-Sent buy result; nil for Sent
    /// (sheet dismisses with purchasedMessage instead).
    static func feedbackError(for result: BuyObjectResult) -> String? {
        switch result {
        case .sent: return nil
        case .insufficientBalance(let balance, let price):
            return "Insufficient balance (have L$\(balance), need L$\(price))."
        case .invalidSale(let reason): return reason
        case .disconnected: return "Not connected to simulator."
        }
    }

    /// SF Symbol per task-item asset type (Android taskItemIcon:
    /// 0 texture, 1 sound, 3 landmark, 5/13 clothing/wearable,
    /// 6/49 object/mesh, 7 notecard, 10 script, else tune).
    static func taskItemSymbol(assetType: Int) -> String {
        switch assetType {
        case 0: return "photo"
        case 1: return "waveform"
        case 3: return "mappin"
        case 5, 13: return "tshirt"
        case 6, 49: return "cube"
        case 7: return "doc.text"
        case 10: return "chevron.left.forwardslash.chevron.right"
        default: return "slider.horizontal.3"
        }
    }
}

/// One contained task-inventory row for the buy sheet /
/// contents actions (Android TaskInventoryItem shell fields).
struct ShoppingTaskItem: Equatable, Identifiable {
    let itemId: UUID
    let name: String
    let assetType: Int
    let typeLabel: String
    let nextOwnerMask: Int64
    let assetId: UUID?
    let ownerMask: Int64

    init(
        itemId: UUID,
        name: String,
        assetType: Int,
        typeLabel: String,
        nextOwnerMask: Int64,
        assetId: UUID? = nil,
        ownerMask: Int64 = 0x7FFF_FFFF
    ) {
        self.itemId = itemId
        self.name = name
        self.assetType = assetType
        self.typeLabel = typeLabel
        self.nextOwnerMask = nextOwnerMask
        self.assetId = assetId
        self.ownerMask = ownerMask
    }

    var id: UUID { itemId }

    var isScript: Bool {
        assetType == 10
    }

    var isNotecard: Bool {
        assetType == 7
    }

    var canOpenInEditor: Bool {
        isScript || isNotecard
    }

    var canModify: Bool {
        (ownerMask & ObjectBuySheetLogic.permModify) != 0
    }

    func permissionSummary(
        labels: ObjectBuyNextOwnerPermLabels = .english
    ) -> String {
        let ownerAccess = canModify ? "Mod" : "No-Mod"
        let next = ObjectBuySheetLogic.formatNextOwnerPerms(
            mask: nextOwnerMask, labels: labels
        )
        return "\(ownerAccess) · Next: \(next)"
    }

    /// Android 696cd704: buy-contents type word
    /// resolves through the localized asset-type
    /// labels (unknown codes keep their number);
    /// stored typeLabel stays English for search.
    func localizedTypeLabel(
        assetTypeLabels: AssetTypeLabels = .english
    ) -> String {
        assetTypeLabels.inventoryLabel(for: assetType)
    }

    func subtitle(
        labels: ObjectBuyNextOwnerPermLabels = .english,
        assetTypeLabels: AssetTypeLabels = .english
    ) -> String {
        let perms = ObjectBuySheetLogic.formatNextOwnerPerms(
            mask: nextOwnerMask, labels: labels
        )
        let type = localizedTypeLabel(
            assetTypeLabels: assetTypeLabels
        )
        return "\(type) · \(perms)"
    }
}

// MARK: - Safe unpacking verification (ViewerHost.unpackBoxItem)

/// Pure form of Android's delivery-verification loop: collect
/// inventoryDeliveries into the destination folder (excluding
/// pre-existing ids) BEFORE copying, copy with 60ms spacing,
/// then poll every 250ms up to 8s — stop early when all
/// expected arrived, or when a non-zero count is stable for
/// 3 ticks. Zero confirmed = Unconfirmed (box kept in-world,
/// never deleted); any confirmed = delete box + Done with the
/// verified count (partial counts included, verbatim).
enum SafeUnpackPolicy {
    static let copySpacingMs = 60
    static let verifyDeadlineMs = 8_000
    static let verifyPollMs = 250
    static let stableTicksToStop = 3

    static func verifyingLabel(copied: Int) -> String {
        "Verifying \(copied) copied item\(copied == 1 ? "" : "s") from simulator…"
    }

    static func unconfirmedReason(boxName: String) -> String {
        "Simulator did not confirm delivery into \"\(boxName)\" yet. Kept the box in-world so no-copy items are safe."
    }

    static func verifiedSummary(confirmed: Int, copied: Int, boxName: String) -> String {
        "Verified \(confirmed) of \(copied) item\(copied == 1 ? "" : "s") in \"\(boxName)\"."
    }

    /// Ids from one delivery event that confirm arrival:
    /// parent is the destination and id was not pre-existing.
    static func confirmedIds(
        delivered: [(id: UUID, parentId: UUID)],
        destinationFolderId: UUID,
        preExistingIds: Set<UUID>
    ) -> Set<UUID> {
        Set(delivered.compactMap { item in
            item.parentId == destinationFolderId && !preExistingIds.contains(item.id)
                ? item.id : nil
        })
    }
}

/// Tick-by-tick verifier; the session layer feeds elapsed time
/// and the confirmed count, this decides continue/stop exactly
/// as Android's while loop does.
struct UnpackVerificationTracker: Equatable {
    let expectedCount: Int
    var deadlineMs: Int = SafeUnpackPolicy.verifyDeadlineMs
    private(set) var lastArrivalCount = 0
    private(set) var stableTicks = 0

    enum Decision: Equatable {
        case keepWaiting
        /// Loop exits; caller branches on confirmed == 0.
        case stop(confirmed: Int)
    }

    mutating func tick(elapsedMs: Int, arrived: Int) -> Decision {
        if arrived >= expectedCount { return .stop(confirmed: arrived) }
        if elapsedMs >= deadlineMs {
            return .stop(confirmed: arrived)
        }
        if arrived > 0 {
            if arrived == lastArrivalCount {
                stableTicks += 1
                if stableTicks >= SafeUnpackPolicy.stableTicksToStop {
                    return .stop(confirmed: arrived)
                }
            } else {
                lastArrivalCount = arrived
                stableTicks = 0
            }
        }
        return .keepWaiting
    }

    /// Final state after the loop: 0 = Unconfirmed (keep box),
    /// >0 = Done (delete box, fetch folder).
    static func finalState(
        confirmed: Int, copied: Int, boxName: String, boxLocalId: Int64
    ) -> UnpackProgressState {
        if confirmed == 0 {
            return .unconfirmed(
                itemName: boxName,
                reason: SafeUnpackPolicy.unconfirmedReason(boxName: boxName),
                boxLocalId: boxLocalId
            )
        }
        return .done(
            itemName: boxName,
            summary: SafeUnpackPolicy.verifiedSummary(
                confirmed: confirmed, copied: copied, boxName: boxName
            )
        )
    }
}

// MARK: - Inventory refresh / rez row (InfoScreens.kt)

enum InventoryRefreshPolicy {
    /// Fetch on first open, or whenever Refresh is tapped
    /// (forceRefreshNonce bypasses the loaded guard).
    static func shouldFetch(loaded: Bool, isForcedRefresh: Bool) -> Bool {
        isForcedRefresh || !loaded
    }

    static func showRefreshButton(isGlobalSearch: Bool) -> Bool {
        !isGlobalSearch
    }

    static func refreshEnabled(loading: Bool, mutationBusy: Bool) -> Bool {
        !loading && !mutationBusy
    }

    static let rezInWorldTitle = "Rez in World"
    static let rezInWorldSubtitle = "Places this object 2 m in front of your avatar"
    static let unpackSubtitle =
        "Rezzes box, copies contents into a folder, then verifies arrival before cleanup"
}

// MARK: - Build contents actions (BuildStudioSheet CONTENTS tab)

enum ContentsActionsPolicy {
    static let copySpacingMs = 50
    static let wearWaitDeadlineMs = 3_000
    static let wearWaitPollMs = 200

    static func containerName(inspectName: String?, localId: Int64) -> String {
        if let inspectName,
           !inspectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return inspectName
        }
        return "Prim #\(localId)"
    }

    static func copyingStatus(count: Int) -> String {
        "Copying \(count) item\(count == 1 ? "" : "s") to inventory…"
    }

    static let copyingAndWearStatus = "Copying contents and preparing to wear…"

    static func copiedStatus(count: Int, containerName: String) -> String {
        "Copied \(count) item\(count == 1 ? "" : "s") into \"\(containerName)\""
    }

    static func copiedAndWearingStatus(
        containerName: String, worn: Int
    ) -> String {
        worn > 0
            ? "Copied into \"\(containerName)\" and wearing \(worn) item\(worn == 1 ? "" : "s")"
            : "Copied into \"\(containerName)\" (no wearable items ready yet)"
    }

    static func copiedItemStatus(name: String) -> String {
        "Copied \(name) to inventory"
    }

    static func removedStatus(name: String) -> String { "Removed \(name)" }

    static let deleteConfirmTitle = "Remove from Object?"

    static func deleteConfirmText(name: String) -> String {
        "Remove \"\(name)\" from this object's contents? This cannot be undone for no-copy items."
    }

    /// Copy-&-wear waits for live arrivals, fetches the folder
    /// only if still empty, then wears (Android order).
    static func shouldFetchBeforeWear(arrivedCount: Int) -> Bool {
        arrivedCount == 0
    }

    static let filterLabel = "Filter Contents"
    static let filterPlaceholder = "Filter by name or type"
    static let resetScriptsLabel = "Reset Scripts"
    static let noMatchingContentsText = "No contents match this filter."
    static let loadingContentsText = "Loading object contents…"
    static let loadingNotecardText = "Loading notecard…"
    static let searchInventoryPrompt = "Search Inventory"

    /// Evaluated session, permission, and simulator capability gates for
    /// interactive object contents mutations and script controls.
    struct CapabilitiesGate: Equatable {
        let canRead: Bool
        let canCopy: Bool
        let canInsert: Bool
        let canCreateScript: Bool
        let canRemove: Bool
        let canControlScripts: Bool
        let notice: String?

        static func evaluate(
            hasActiveSession: Bool,
            canModifyObject: Bool,
            objectLocked: Bool = false,
            capabilities: LinkpointBaseCapabilities
        ) -> CapabilitiesGate {
            guard hasActiveSession else {
                return CapabilitiesGate(
                    canRead: false,
                    canCopy: false,
                    canInsert: false,
                    canCreateScript: false,
                    canRemove: false,
                    canControlScripts: false,
                    notice: "Connect to a simulator session to view or modify object contents."
                )
            }

            let canRead = capabilities.taskInventoryRead || capabilities.taskInventory
            let canCopy = capabilities.taskInventoryCopy || capabilities.taskInventory
            let writable = canModifyObject && !objectLocked
            let supportsInsert = capabilities.taskInventoryInsert || capabilities.taskInventory
            let supportsCreateScript = capabilities.taskInventoryInsert
                || capabilities.scriptCompile
                || capabilities.taskInventory
            let supportsRemove = capabilities.taskInventoryRemove || capabilities.taskInventory
            let supportsScriptControl = capabilities.scriptControl

            let canInsert = writable && supportsInsert
            let canCreateScript = writable && supportsCreateScript
            let canRemove = writable && supportsRemove
            let canControlScripts = writable && supportsScriptControl

            let notice: String?
            if objectLocked {
                notice = "Object is locked. Unlock it before modifying contents or scripts."
            } else if !canModifyObject {
                notice = "You do not have modify permission on this object."
            } else {
                var missing: [String] = []
                if !supportsInsert { missing.append("adding items") }
                if !supportsCreateScript { missing.append("creating scripts") }
                if !supportsRemove { missing.append("removing items") }
                if !supportsScriptControl { missing.append("controlling scripts") }
                if missing.isEmpty {
                    notice = nil
                } else {
                    notice = "This build does not support \(missing.joined(separator: ", ")) in object contents yet."
                }
            }

            return CapabilitiesGate(
                canRead: canRead,
                canCopy: canCopy,
                canInsert: canInsert,
                canCreateScript: canCreateScript,
                canRemove: canRemove,
                canControlScripts: canControlScripts,
                notice: notice
            )
        }
    }

    static func filterItems(_ items: [ShoppingTaskItem], query: String) -> [ShoppingTaskItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter { item in
            item.name.localizedCaseInsensitiveContains(trimmed)
                || item.typeLabel.localizedCaseInsensitiveContains(trimmed)
        }
    }

    static func scriptItems(in items: [ShoppingTaskItem]) -> [ShoppingTaskItem] {
        items.filter(\.isScript)
    }

    static func resetScriptsSummary(resetCount: Int, totalCount: Int) -> (message: String, isError: Bool) {
        if totalCount == 0 {
            return ("No scripts found in this object.", false)
        }
        if resetCount == totalCount {
            return ("Reset \(resetCount) \(resetCount == 1 ? "script" : "scripts").", false)
        }
        if resetCount > 0 {
            return ("Reset \(resetCount) of \(totalCount) scripts.", true)
        }
        return ("Could not reset scripts in this object.", true)
    }

    static func scriptRunningStatus(
        name: String,
        running: Bool,
        succeeded: Bool
    ) -> (message: String, isError: Bool) {
        if succeeded {
            return ("\"\(name)\" is now \(running ? "running" : "stopped").", false)
        }
        return ("Could not update running state for \"\(name)\".", true)
    }

    static func resetSingleScriptStatus(name: String, succeeded: Bool) -> (message: String, isError: Bool) {
        if succeeded {
            return ("Reset script \"\(name)\".", false)
        }
        return ("Could not reset script \"\(name)\".", true)
    }
}

// Linkpoint for iOS — BiDi isolation policy
// (mirror cycles 717/718).
//
// Translation of Android 7f485249 "Centralize BiDi isolation
// helpers in LocaleFormatters" (PR #1582, in ae55a3d1..838c6f79)
// into iOS parameters: Swift value types, touch single-window
// shell, safe-area SwiftUI text. Pure Foundation policy — no
// SwiftUI/UIKit. iOS had no isolate handling at all (no
// U+2066..U+2069, no layoutDirection use in the shell), so
// L$ amounts and dynamic names embedded in RTL prose could
// scramble. Host wiring: commerce price/balance labels below;
// destination-row wiring remains catch-up.

enum BidiIsolationPolicy {
    static let lri: Character = "\u{2066}"
    static let rli: Character = "\u{2067}"
    static let fsi: Character = "\u{2068}"
    static let pdi: Character = "\u{2069}"

    /// True when the locale's language is right-to-left
    /// (Arabic, Hebrew, Persian, Urdu, ...). Resolved from
    /// the locale at call time so per-app language switches
    /// take effect without relaunch, as on Android.
    static func isRtlLocale(_ locale: Locale = .current) -> Bool {
        locale.language.characterDirection == .rightToLeft
    }

    /// Wrap an inherently LTR token (L$ amount, signed
    /// number, timestamp, URL) in LRI/PDI when the locale
    /// is RTL. Unchanged for LTR locales, empty strings,
    /// or text already wrapped in an outer LRI/PDI isolate.
    static func isolateLtr(
        _ text: String,
        locale: Locale = .current
    ) -> String {
        if text.isEmpty || !isRtlLocale(locale)
            || hasOuterIsolate(text, opening: lri) {
            return text
        }
        return "\(lri)\(text)\(pdi)"
    }

    /// Wrap a dynamic identifier (avatar, group, object,
    /// parcel, region name) in FSI/PDI when the locale is
    /// RTL so its own script direction is inferred without
    /// scrambling surrounding prose. Unchanged for LTR
    /// locales, empty strings, or text already wrapped in
    /// any outer directional isolate (LRI/RLI/FSI + PDI).
    static func isolateBidi(
        _ text: String,
        locale: Locale = .current
    ) -> String {
        if text.isEmpty || !isRtlLocale(locale)
            || hasOuterIsolate(text, opening: nil) {
            return text
        }
        return "\(fsi)\(text)\(pdi)"
    }

    /// True when the whole string is one balanced isolate:
    /// opens with the required mark (or any isolate opener
    /// when `opening` is nil), closes with PDI, and the
    /// outer isolate never closes early. Nested balanced
    /// isolates inside still count as outer-wrapped.
    static func hasOuterIsolate(
        _ text: String,
        opening: Character?
    ) -> Bool {
        let chars = Array(text)
        guard chars.count >= 2, chars.last == pdi else {
            return false
        }
        let first = chars[0]
        if let opening {
            guard first == opening else { return false }
        } else {
            guard first == lri || first == rli || first == fsi
            else { return false }
        }
        var depth = 0
        for ch in chars.dropLast() {
            switch ch {
            case lri, rli, fsi:
                depth += 1
            case pdi:
                depth -= 1
                if depth <= 0 { return false }
            default:
                break
            }
        }
        return depth == 1
    }
}

// MARK: - ObjectBuyNextOwnerPermLabels (session 1673)

/// Android e3e2b16a: localized object-buy next-owner
/// permission labels. Copy/Modify/Transfer reuse the
/// existing upload permission keys (shell.common.copy,
/// shell.upload.modify/transfer); No transfer is the new
/// commerce_object_buy_perm_no_transfer catalog key,
/// verbatim Android x11. English defaults reproduce the
/// previous literals; blank, raw-key, control-character,
/// or placeholder catalog values degrade per-field to
/// English (cycle-822/830 shape). iOS parameters: sheet
/// contained-item subtitle and contents-row permission
/// summary, both in the in-app locale; VoiceOver reads
/// the same rendered text. The contents row's Mod/No-Mod
/// and Next: prefixes stay English (not in Android's
/// chunk, disclosed).
struct ObjectBuyNextOwnerPermLabels: Equatable {
    var copy = "Copy"
    var modify = "Modify"
    var transfer = "Transfer"
    var noTransfer = "No transfer"

    static let english = ObjectBuyNextOwnerPermLabels()

    static func localized(
        in locale: Locale
    ) -> ObjectBuyNextOwnerPermLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> ObjectBuyNextOwnerPermLabels {
        ObjectBuyNextOwnerPermLabels(
            copy: plain(
                localized(L10n.Shell.Common.copy),
                key: L10n.Shell.Common.copy,
                androidKey: "upload_perm_copy"
            ) ?? english.copy,
            modify: plain(
                localized(L10n.Shell.Upload.modify),
                key: L10n.Shell.Upload.modify,
                androidKey: "upload_perm_modify"
            ) ?? english.modify,
            transfer: plain(
                localized(L10n.Shell.Upload.transfer),
                key: L10n.Shell.Upload.transfer,
                androidKey: "upload_perm_transfer"
            ) ?? english.transfer,
            noTransfer: plain(
                localized(
                    L10n.Shell.Upload.objectBuyPermNoTransfer
                ),
                key: L10n.Shell.Upload.objectBuyPermNoTransfer,
                androidKey: "commerce_object_buy_perm_no_transfer"
            ) ?? english.noTransfer
        )
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - ObjectBuyDeliveryLabels (session 1699)

/// Android dd710e67: localized object-buy delivery
/// summary. The four world_object_buy_delivery_* catalog
/// keys are verbatim Android x11 (%1$s -> %1$@); English
/// defaults reproduce the previous literals byte-for-byte.
/// Blank, raw-key, control-character, or malformed
/// placeholder catalog values degrade per-field to
/// English (cycle-822/830 shape); the named template
/// must carry exactly one %1$@ and no other %. iOS
/// parameters: the buy sheet delivery line in the in-app
/// locale; VoiceOver reads the same rendered text.
struct ObjectBuyDeliveryLabels: Equatable {
    var original = "Transfers original object in-world"
    var contentsDefault =
        "Delivers live to \"Purchased Contents\" folder"
    var contentsNamedTemplate =
        "Delivers live to \"%1$@\" folder"
    var receivedItems =
        "Delivers live to Received Items folder"

    static let english = ObjectBuyDeliveryLabels()

    static func localized(
        in locale: Locale
    ) -> ObjectBuyDeliveryLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> ObjectBuyDeliveryLabels {
        ObjectBuyDeliveryLabels(
            original: plain(
                localized(
                    L10n.World.objectBuyDeliveryOriginal
                ),
                key: L10n.World.objectBuyDeliveryOriginal,
                androidKey: "world_object_buy_delivery_original"
            ) ?? english.original,
            contentsDefault: plain(
                localized(
                    L10n.World
                        .objectBuyDeliveryContentsDefault
                ),
                key: L10n.World
                    .objectBuyDeliveryContentsDefault,
                androidKey: "world_object_buy_delivery_contents_default"
            ) ?? english.contentsDefault,
            contentsNamedTemplate: template(
                localized(
                    L10n.World
                        .objectBuyDeliveryContentsNamed
                ),
                key: L10n.World
                    .objectBuyDeliveryContentsNamed,
                androidKey: "world_object_buy_delivery_contents_named"
            ) ?? english.contentsNamedTemplate,
            receivedItems: plain(
                localized(
                    L10n.World
                        .objectBuyDeliveryReceivedItems
                ),
                key: L10n.World
                    .objectBuyDeliveryReceivedItems,
                androidKey: "world_object_buy_delivery_received_items"
            ) ?? english.receivedItems
        )
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func template(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              trimmed.components(separatedBy: "%1$@").count == 2,
              !trimmed.replacingOccurrences(
                  of: "%1$@", with: ""
              ).contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - ObjectSaleTypeLabels (mirror cycle 870)

/// Android 1aa3f431: object sale-type label localized
/// in the buy and world sheets, reusing the existing
/// inventory_properties_sale_* catalog keys (x11 since
/// s1687, typed L10n.Shell.BuildStudio.sale*). English
/// defaults reproduce ObjectBuySheetLogic.saleTypeLabel
/// byte-for-byte (core English stays debug/fallback,
/// as on Android); blank, raw-key, control-character,
/// or placeholder catalog values degrade per-field to
/// English. Unknown codes take the not-for-sale label,
/// matching the core switch default. iOS parameters:
/// buy-sheet subtitle and object-details sale row in
/// the in-app locale, single window; VoiceOver reads
/// the same rendered text.
struct ObjectSaleTypeLabels: Equatable {
    var notForSale = "Not for sale"
    var original = "Original"
    var copy = "Copy"
    var contents = "Contents"

    static let english = ObjectSaleTypeLabels()

    static func localized(
        in locale: Locale
    ) -> ObjectSaleTypeLabels {
        resolve { $0.localized(in: locale) }
    }

    func label(for saleType: Int) -> String {
        switch saleType {
        case 1: return original
        case 2: return copy
        case 3: return contents
        default: return notForSale
        }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> ObjectSaleTypeLabels {
        typealias K = L10n.Shell.BuildStudio
        return ObjectSaleTypeLabels(
            notForSale: plain(
                localized(K.saleNone), key: K.saleNone
            ) ?? english.notForSale,
            original: plain(
                localized(K.saleOriginal),
                key: K.saleOriginal
            ) ?? english.original,
            copy: plain(
                localized(K.saleCopy), key: K.saleCopy
            ) ?? english.copy,
            contents: plain(
                localized(K.saleContents),
                key: K.saleContents
            ) ?? english.contents
        )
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

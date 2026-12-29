// Linkpoint for iOS — inventory sheet-action + give-path
// consolidation policy (mirror cycle 562).
//
// Translation of Android PR #508 ("Consolidate inventory sheet
// actions and ViewerSession give paths", merge e00c5c5b, head
// 30318f5f, base 4d6b86a5, 21 files) into iOS parameters: SwiftUI
// single-window phone/tablet, touch input, safe-area sheets,
// strict lifecycle (a give plan is built only while connected
// with a live circuit; nothing is queued across backgrounding or
// disconnect), and the 44pt HIG touch-target floor instead of
// Android's 48dp. Never macOS window/menu parameters.
//
// Credited prior work, not duplicated: cycle 473
// InventoryTabsSharingPolicy (canOwnerCopy/canOwnerTransfer owner
// masks, isLink) and cycle 499 InventoryRecentGivePolicy
// (giveDecision guard order, no-copy confirm, the live
// InventoryGiveSheetView). What PR #508 adds and iOS lacked is
// the consolidation contract below: ONE canonical give path
// (shareInventoryItem; giveInventoryItem is a thin delegate;
// the divergent giveInventory path is removed), a fresh
// transaction UUID per offer that never reuses the item id,
// owner-mask no-copy local removal, from-name fallback without
// force-unwrapping login/circuit, sole-owner sheet action
// identifiers (attach_picker_mode_add belongs only to the modal
// attachment-point picker), and the localized copied-UUID notice
// (never hardcoded English).
//
// Foundation-only so LinkpointCore compiles it and LinkpointTests
// unit-tests it under swift test; the SwiftUI sheets and the base
// give verb consume these decisions (live wiring owed, G-562-1).
// No protocol behaviour is invented here: the offer itself
// (ImprovedInstantMessage / INVENTORY_OFFERED /
// [assetType][itemId] bucket, official-viewer llgiveinventory)
// stays in the base; this policy only pins the plan fields.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed (G-562-2).

import Foundation

/// The three historical give entry points Android PR #508
/// consolidated. Only the canonical path may send.
enum InventoryGiveEntryPoint: CaseIterable, Equatable {
    case shareInventoryItem
    case giveInventoryItem
    case giveInventory

    enum Resolution: Equatable {
        case canonical
        case delegateToCanonical
        case removed
    }

    var resolution: Resolution {
        switch self {
        case .shareInventoryItem: return .canonical
        case .giveInventoryItem: return .delegateToCanonical
        case .giveInventory: return .removed
        }
    }

    /// True only for entry points that may reach the send; the
    /// removed path must never send again.
    var maySend: Bool { resolution != .removed }
}

/// Sheet surfaces that own inventory action identifiers. Each
/// identifier has exactly one owner (Android's
/// attach_picker_mode_add collision is the cautionary tale).
enum InventorySheetSurface: CaseIterable, Equatable {
    case itemSheet
    case propertiesSheet
    case giveSheet
    case attachmentPointPicker
}

struct InventorySheetAction: Equatable {
    let identifier: String
    let owner: InventorySheetSurface
}

/// Why a canonical give offer may not be sent. The first six
/// mirror InventoryGiveDenial (cycle 499); the transaction case
/// is PR #508's fresh-UUID rule.
enum InventoryGiveConsolidationDenial: Equatable {
    case notConnected
    case invalidRecipient
    case selfRecipient
    case isLink
    case noTransferPermission
    case inTrash
    case invalidTransactionId
}

/// Primitive inputs for one canonical give offer. The live sheet
/// fills these from the snapshot/bridge; keeping them primitive
/// keeps the policy Foundation-only and unit-testable.
struct InventoryGiveOfferRequest: Equatable {
    var entryPoint: InventoryGiveEntryPoint = .shareInventoryItem
    var isConnected: Bool
    var hasCircuit: Bool
    var itemId: UUID
    var assetType: Int
    var itemName: String
    var isLink: Bool
    var canOwnerTransfer: Bool
    var canOwnerCopy: Bool
    var inTrash: Bool
    var recipientId: UUID
    var recipientName: String = ""
    var selfId: UUID?
    var loginFullName: String?
    var selfName: String?
    /// Caller-generated fresh UUID (Android UUID.randomUUID()).
    var transactionId: UUID
}

/// The single canonical send plan every surviving entry point
/// resolves to.
struct InventoryGiveOfferPlan: Equatable {
    let transactionId: UUID
    let recipientId: UUID
    let recipientName: String
    let itemId: UUID
    let assetType: Int
    let itemName: String
    let fromName: String
    /// ImDialog.INVENTORY_OFFERED; the numeric dialog value and
    /// bucket encoding stay in the base wire layer.
    let dialogName: String
    let requiresNoCopyConfirm: Bool
    /// Owner-mask no-copy: remove the local copy immediately
    /// after sending (PR #508 canOwnerCopy, not canCopy).
    /// Copyable items stay in local inventory.
    let removesLocalCopyAfterSend: Bool
}

enum InventoryGiveOfferOutcome: Equatable {
    case send(InventoryGiveOfferPlan)
    case denied(InventoryGiveConsolidationDenial)
    case removedEntryPoint
}

enum InventoryGiveConsolidationPolicy {
    /// 44pt HIG floor for sheet actions (not Android 48dp).
    static let minimumTouchTargetPoints: Double = 44

    static let nullUuid = UUID(uuidString:
        "00000000-0000-0000-0000-000000000000")!

    /// Localization key for the copied-UUID notice (Android
    /// inventory_properties_copied_uuid). The view supplies the
    /// localized template; English is never hardcoded here.
    static let copiedUuidNoticeKey = "inventory.properties.copied_uuid"

    /// Sole-owner catalogue of consolidated sheet actions.
    /// Retained item-sheet attach rows stay; the modal picker
    /// alone owns attach_picker_mode_*.
    static let sheetActions: [InventorySheetAction] = [
        InventorySheetAction(identifier: "inventory_sheet_attach_slot",
                             owner: .itemSheet),
        InventorySheetAction(identifier: "inventory_sheet_add_attachment",
                             owner: .itemSheet),
        InventorySheetAction(identifier: "inventory_sheet_wear_attachment",
                             owner: .itemSheet),
        InventorySheetAction(identifier: "attach_picker_mode_add",
                             owner: .attachmentPointPicker),
        InventorySheetAction(identifier: "attach_picker_mode_replace",
                             owner: .attachmentPointPicker),
        InventorySheetAction(identifier: "inventory_properties_copy_item_uuid",
                             owner: .propertiesSheet),
        InventorySheetAction(identifier: "inventory_properties_copy_asset_uuid",
                             owner: .propertiesSheet),
        InventorySheetAction(identifier: "inventory_give_send_button",
                             owner: .giveSheet),
    ]

    /// Owners of one identifier; consolidation requires exactly
    /// one for every catalogued identifier.
    static func owners(of identifier: String) -> [InventorySheetSurface] {
        sheetActions.filter { $0.identifier == identifier }.map { $0.owner }
    }

    static var catalogueIsCollisionFree: Bool {
        var seen = Set<String>()
        for action in sheetActions where !seen.insert(action.identifier).inserted {
            return false
        }
        return true
    }

    /// Asset-UUID copy row is hidden when there is no asset UUID
    /// (nil or the null UUID), matching Android's conditional row.
    static func showsCopyAssetUuid(assetId: UUID?) -> Bool {
        guard let assetId else { return false }
        return assetId != nullUuid
    }

    /// Render the localized copied-UUID notice from a template
    /// carrying exactly one placeholder (`%1$s` from Android string
    /// resources, `%@` in iOS `.strings`, or `{label}` in
    /// `Localizable.xcstrings`). A template without a placeholder is
    /// a localization defect: return nil rather than falling back to
    /// hardcoded English.
    static func copiedUuidNotice(template: String, label: String) -> String? {
        for placeholder in ["%1$s", "%@", "{label}"] {
            let parts = template.components(separatedBy: placeholder)
            if parts.count == 2 {
                return parts[0] + label + parts[1]
            }
            if parts.count > 2 { return nil }
        }
        return nil
    }

    /// From-name fallback (PR #508): login full name, else self
    /// name, else empty — never a force-unwrapped login.
    static func resolvedFromName(loginFullName: String?,
                                 selfName: String?) -> String {
        for candidate in [loginFullName, selfName] {
            if let candidate {
                let trimmed = candidate.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return ""
    }

    /// Build the canonical offer plan, or the denial. Guard order
    /// matches cycle 499 / Android shareInventoryItem: connected,
    /// recipient, self, link, transfer, trash; then the live
    /// circuit and fresh-transaction checks PR #508 pinned.
    static func plan(_ request: InventoryGiveOfferRequest)
        -> InventoryGiveOfferOutcome {
        guard request.entryPoint.maySend else {
            return .removedEntryPoint
        }
        guard request.isConnected else { return .denied(.notConnected) }
        guard request.recipientId != nullUuid else {
            return .denied(.invalidRecipient)
        }
        guard request.recipientId != request.selfId else {
            return .denied(.selfRecipient)
        }
        guard !request.isLink else { return .denied(.isLink) }
        guard request.canOwnerTransfer else {
            return .denied(.noTransferPermission)
        }
        guard !request.inTrash else { return .denied(.inTrash) }
        guard request.hasCircuit else { return .denied(.notConnected) }
        guard request.transactionId != nullUuid,
              request.transactionId != request.itemId else {
            return .denied(.invalidTransactionId)
        }
        let noCopy = !request.canOwnerCopy
        return .send(InventoryGiveOfferPlan(
            transactionId: request.transactionId,
            recipientId: request.recipientId,
            recipientName: request.recipientName.trimmingCharacters(
                in: .whitespacesAndNewlines
            ),
            itemId: request.itemId,
            assetType: request.assetType,
            itemName: request.itemName,
            fromName: resolvedFromName(
                loginFullName: request.loginFullName,
                selfName: request.selfName
            ),
            dialogName: "INVENTORY_OFFERED",
            requiresNoCopyConfirm: noCopy,
            removesLocalCopyAfterSend: noCopy
        ))
    }

    /// Each offer gets its own transaction UUID: two plans for
    /// the same item must never share one (Android test pin).
    static func transactionIdsAreFresh(_ first: InventoryGiveOfferPlan,
                                       _ second: InventoryGiveOfferPlan) -> Bool {
        first.transactionId != second.transactionId
            && first.transactionId != first.itemId
            && second.transactionId != second.itemId
    }
}

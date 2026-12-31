// Linkpoint for iOS — the confirmed L$ payment sheet (llfloaterpay).
//
// The SwiftUI mirror of the Android trunk's `LindenPaymentModal`
// (Kaleaon/Linkpoint-Android remote main a5a82c21, Merge PR #3,
// `app/src/main/kotlin/app/linkpoint/viewer/ui/LindenPaymentModal.kt`
// + `core/src/main/kotlin/app/linkpoint/core/model/Models.kt` — the
// payment model types were ADDED by that PR, Models.kt +145; they
// are trunk-core types, not linkpoint-base types, see F77.3.
// The PR is a 16-file change (the merge commit's API file list
// was truncated — full list resolved from the recursive tree of
// a5a82c21, F77.2): the two new UI files, the two new tests
// (LindenPaymentModalTest + core LindenPaymentTest), and the
// modified ViewerHost / AreaSearchPanel / InfoScreens /
// PeopleScreens / Root / WorldActionSheet / strings.xml /
// ViewerSession / Models / Messages / Wire / SceneStore / MockGrid.
// Reference: official viewer `llfloaterpay.cpp` / `llpayinfo.h`
// (`PAY_HIDE = -1`, `PAY_DEFAULT = -2`, resident presets [1, 5, 10, 20]).
//
// iOS parameters honoured here (TRANSLATION, never a copy of the
// Android dialog or of macOS):
// - Single-window: the sheet is a SwiftUI `.sheet`, not a child
//   window — the phone/tablet form factor has one window, and a
//   sheet respects the safe areas (notch / Dynamic Island / Home
//   indicator) where a floating dialog would not.
// - Touch input: every control is a large touch target (44 pt
//   minimum, the design loop's touch floor); presets are a grid
//   of tappable chips, not a hoverable list.
// - The custom amount is a number-pad field, digits-only, max 9
//   digits — the same guardrail as the trunk's sanitize.
// - The balance pill has no top bar to live in (ConnectedView is
//   still a placeholder list, no chrome yet), so its iOS home is
//   the "L$ Balance" button on ConnectedView, opening the balance
//   sheet below — the pill itself is a later-chrome follow-up.
//
// THE GATE (the whole point of this file): an L$ transfer is a
// two-step ENTRY → CONFIRM flow. `MoneyTransferRequest` is NEVER
// sent on a single tap: the Review button only advances a VALID
// draft to CONFIRM, and only the Confirm button in CONFIRM — with
// the same validation re-run — may transmit. The bridge's submit
// re-validates and, until the live-transfer leg is Joe-approved,
// returns `.transferGated`: the draft is validated and held, and
// NOTHING is sent (see the bridge's `submitConfirmedPayment`).
// No real L$ moves in this milestone — vectors only.
//
// BASE SURFACE (linkpoint-base, read-only; U-67 in flight — NOT
// modified): the base HAS the wire numbers (RequestPayPrice Low
// 161, PayPriceReply Low 162, MoneyTransferRequest Low 311,
// MoneyBalanceRequest Low 313 — Android-leg-verified),
// `Money.kt` transaction-type codes + flags, the
// `MoneyTransferRequest` codec, and the `ViewerSession`
// `payResident` / `payGroup` / `payObject` / `transferMoney`
// primitives with the money-safety rules (positive amount,
// non-null destination, send-once, never retried) plus
// `balance` + `refreshBalance()`. The trunk's
// `requestObjectPayPrice` sends RequestObjectPropertiesFamily
// (Medium 5) + RequestPayPrice (Low 161) with a 4 s timeout and
// resolves the owner first; its `submitConfirmedPayment` is the
// ONLY sender of `MoneyTransferRequest` (and refreshes the
// balance right after), and the old `payObject` is re-gated
// through it (throws on a local rejection). PR #18 corrected
// the doc to ObjectPropertiesFamily reply Medium 10 (base
// `Wire.kt` agrees: `ObjectPropertiesFamily = medium(10)`);
// the trunk's own `Wire.kt` still pins the reply at
// `medium(9)` — a trunk/base divergence, F86.1, recorded not
// papered over. The base does NOT have `ObjectPayPrice`,
// `PaymentValidator`, `PaymentNotice`, `requestObjectPayPrice`,
// `submitConfirmedPayment`, or a `paymentNotices` feed — so this
// shell carries its own Swift model (below) and the bridge returns
// `.pendingCoreVerb` for the pay-price request and
// `.transferGated` for the submit. The base follow-up (O-PAY-1)
// is a commonMain payment package carrying the model + the
// PayPriceReply decode + the notices feed; the shell wrappers
// then thin out to it. Cycle 86 adds the shell-local half of
// PR #18's group-owned owner resolution
// (`GroupOwnedObjectOwnerResolver`, below): the "Group-owned"
// fallback label and the "<Group Name> (Group)" label once the
// group name arrives, fed from the membership list until the
// base lands the owner feed (BF-86-2). Balance rule order (load-bearing, trunk
// `PaymentValidator.validate`): self-transfer → object
// payability → amount null/invalid → balance null → over-balance
// → Valid.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. This file compiles under
// Xcode when the linkpoint-base XCFramework is linked — it has never
// been compiled here. Do not present a Linux-side check as an
// Apple build.

import Foundation
#if canImport(SwiftUI) && canImport(linkpoint_base)
    import SwiftUI
    #if canImport(UIKit)
        import UIKit
    #endif
#endif

/// Target of an in-viewer L$ transfer opened via
/// `SessionBridge.openPaymentModal` — the trunk's `PaymentTarget`.
enum PaymentTarget: Identifiable, Equatable {
    case resident(id: UUID, name: String)
    case inWorldObject(id: UUID, name: String, localId: Int64?, ownerId: UUID?)

    /// Stable sheet identity: kind + canonical id.
    var id: String {
        switch self {
        case .resident(let id, _):
            return "resident-\(id.uuidString)"
        case .inWorldObject(let id, _, _, _):
            return "object-\(id.uuidString)"
        }
    }

    var targetId: UUID {
        switch self {
        case .resident(let id, _):
            return id
        case .inWorldObject(let id, _, _, _):
            return id
        }
    }

    var initialName: String {
        switch self {
        case .resident(_, let name):
            return name
        case .inWorldObject(_, let name, _, _):
            return name
        }
    }

    var isResident: Bool {
        if case .resident = self { return true }
        return false
    }

    var localId: Int64? {
        if case .inWorldObject(_, _, let localId, _) = self { return localId }
        return nil
    }

    var ownerId: UUID? {
        if case .inWorldObject(_, _, _, let ownerId) = self { return ownerId }
        return nil
    }

    /// Object pay-target construction with the trunk's zero-UUID
    /// owner fallback (mirror cycle 86, PR #18 WorldActionSheet.kt
    /// delta): a known owner id of all-zeros is NOT an owner — the
    /// object's own owner id wins instead. The base `SimObject`
    /// carries no owner id yet, so the Text Mode site passes nil
    /// for both today; the rule lives here (and is vector-pinned)
    /// so the call site does not change when the feed lands
    /// (BF-86-2).
    static func objectTarget(
        id: UUID,
        name: String,
        localId: Int64?,
        knownOwnerId: UUID?,
        objectOwnerId: UUID?
    ) -> PaymentTarget {
        .inWorldObject(
            id: id,
            name: name,
            localId: localId,
            ownerId: GroupOwnedObjectOwnerResolver.resolveOwnerId(
                knownOwnerId: knownOwnerId,
                objectOwnerId: objectOwnerId
            )
        )
    }
}

/// Explicit two-step flow so `MoneyTransferRequest` is never sent
/// on a single tap.
enum PaymentModalStep {
    case entry
    case confirm
}

/// Scripted object pay-price configuration from `PayPriceReply`
/// (Low 162, `llSetPayPrice`), matching official viewer
/// `llfloaterpay.cpp` / `llpayinfo.h`.
struct ObjectPayPrice: Equatable {
    static let payHide = -1
    static let payDefault = -2
    static let maxPayButtons = 4
    static let defaultButtons: [Int] = [1, 5, 10, 20]

    let objectId: UUID
    let defaultPayPrice: Int
    let rawButtons: [Int]

    /// True unless `defaultPayPrice == PAY_HIDE` (-1).
    var allowCustomAmount: Bool { defaultPayPrice != Self.payHide }

    /// Pre-filled positive custom amount when `defaultPayPrice > 0`, else nil.
    var suggestedCustomAmount: Int? { defaultPayPrice > 0 ? defaultPayPrice : nil }

    /// Resolved quick-pay preset amounts in wire order
    /// (`llfloaterpay.cpp` `processPayPriceReply`): slots marked
    /// PAY_HIDE (-1) or non-positive are omitted; slots marked
    /// PAY_DEFAULT (-2) resolve to `defaultButtons` at the same index.
    var visiblePresetButtons: [Int] {
        rawButtons.prefix(Self.maxPayButtons).enumerated().compactMap { index, raw in
            if raw == Self.payHide { return nil }
            if raw == Self.payDefault { return Self.defaultButtons[safe: index] }
            if raw > 0 { return raw }
            return nil
        }
    }

    /// True when at least one preset button or custom amount entry is available.
    var isPayable: Bool { allowCustomAmount || !visiblePresetButtons.isEmpty }
}

/// Local pre-flight validation result for an L$ transfer before
/// enabling confirmation or sending packets.
enum PaymentValidationResult: Equatable {
    case valid(amount: Int)
    case emptyAmount
    case invalidAmount
    case balanceUnavailable
    case insufficientBalance(available: Int, requested: Int)
    case selfTransferNotAllowed
    case customAmountHidden
    case objectNotPayable
}

enum PaymentValidator {
    /// Official viewer `MoneyTransferRequest` transaction types (`lltransactiontypes.h`).
    static let transGift = 5001
    static let transPayObject = 5008

    /// Variable 1 UTF-8 budget excluding the trailing NUL byte written by `WireWriter.str1`.
    static let maxDescriptionBytes = 254

    /// Parse a strictly positive integer L$ amount (>= 1), rejecting
    /// zero, negatives, decimals, and overflow. Non-ASCII digits are
    /// rejected here too: the trunk's `toIntOrNull` fails on them,
    /// so accepting them in the filter and rejecting them in the
    /// parse would be the same outcome one step later (D77.4).
    static func parsePositiveAmount(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              trimmed.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        guard let value = Int(trimmed), value >= 1 else { return nil }
        return value
    }

    /// Validate a proposed L$ payment against the current session
    /// balance and optional `PayPriceReply` rules. Order matches
    /// the trunk: self-transfer first, then the object's payability,
    /// then amount shape, then balance presence, then balance.
    static func validate(
        amount: Int?,
        rawInputEmpty: Bool,
        currentBalance: Int?,
        isResident: Bool,
        targetId: UUID,
        selfId: UUID?,
        payPrice: ObjectPayPrice? = nil,
        usingCustomInput: Bool = false
    ) -> PaymentValidationResult {
        if isResident, let selfId, targetId == selfId {
            return .selfTransferNotAllowed
        }
        if !isResident, let payPrice {
            if !payPrice.isPayable { return .objectNotPayable }
            if usingCustomInput && !payPrice.allowCustomAmount { return .customAmountHidden }
        }
        guard let amount else {
            return rawInputEmpty ? .emptyAmount : .invalidAmount
        }
        if amount < 1 { return .invalidAmount }
        guard let currentBalance else { return .balanceUnavailable }
        if amount > currentBalance {
            return .insufficientBalance(available: currentBalance, requested: amount)
        }
        return .valid(amount: amount)
    }

    /// Truncate a UTF-8 description cleanly on unicode-scalar
    /// (code-point) boundaries within `maxBytes` — the trunk's
    /// `sanitizeDescription` walks code points the same way.
    static func sanitizeDescription(_ description: String, maxBytes: Int = maxDescriptionBytes) -> String {
        let trimmed = description.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.utf8.count <= maxBytes { return trimmed }
        var used = 0
        var out = ""
        for scalar in trimmed.unicodeScalars {
            let bytes = String(scalar).utf8.count
            if used + bytes > maxBytes { break }
            out.unicodeScalars.append(scalar)
            used += bytes
        }
        return out
    }
}

/// Group-owned object owner resolution for the payment
/// confirmation path (mirror cycle 86, Android PR #18
/// `15ea10ce`, `ViewerSession.kt` + `LindenPaymentTest.kt` delta).
/// Pure logic — no session, no packets — mirroring the trunk's
/// `knownObjectOwnerName` / `resolveGroupNameOrNull` /
/// `requestGroupNames` exactly as PR #18 left them, including the
/// PR #18 fix itself: group-ownership is tested on the OBJECT id
/// (`objectId in _groupOwnedObjects`), NOT on the owner id — the
/// pre-PR #18 test (`ownerId in _groupOwnedObjects`) mislabelled
/// any object whose owner id happened to be a group-owned
/// object's id. The trunk keeps this state in `ViewerSession`
/// (`_objectOwners`, `_groupOwnedObjects`, `groupNames`,
/// `_groups`); this shell keeps the same four maps shell-locally
/// in `SessionBridge` until the base exposes the feed (BF-86-2),
/// and the bridge's `paymentOwnerName(for:)` reads them through
/// this resolver.
enum GroupOwnedObjectOwnerResolver {
    /// The all-zeros UUID — "no id", never an owner or a group.
    static let nilUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// Shown on the confirmation sheet while the object is known
    /// group-owned but the group name has not arrived yet.
    static let groupOwnedFallbackLabel = "Group-owned"

    /// The trunk's `requestGroupNames` send chunk: 50 ids per
    /// `UUIDGroupNameRequest` (Low 237).
    static let groupNameRequestChunkSize = 50

    /// The trunk's `"$it (Group)"` label once the group name is
    /// known.
    static func groupDisplayName(_ name: String) -> String { "\(name) (Group)" }

    /// Zero-UUID owner fallback (PR #18, `WorldActionSheet.kt`):
    /// a known owner id of all-zeros falls back to the object's
    /// own owner id; a real known id wins; nil stays nil.
    static func resolveOwnerId(knownOwnerId: UUID?, objectOwnerId: UUID?) -> UUID? {
        if let knownOwnerId, knownOwnerId != nilUUID { return knownOwnerId }
        return objectOwnerId
    }

    /// The trunk's `resolveGroupNameOrNull`: the
    /// `UUIDGroupNameReply`-fed map first, then the membership
    /// list — a blank name or the "—" placeholder counts as
    /// unknown in both, exactly as the trunk's
    /// `takeIf { it.isNotBlank() && it != "—" }`.
    static func resolveGroupNameOrNull(
        groupId: UUID,
        groupNames: [UUID: String],
        membershipNames: [UUID: String]
    ) -> String? {
        if let name = groupNames[groupId], !name.isEmpty, name != "—" {
            return name
        }
        if let name = membershipNames[groupId], !name.isEmpty, name != "—" {
            return name
        }
        return nil
    }

    /// The trunk's `knownObjectOwnerName` (PR #18 shape): nil
    /// owner → nil; a group-owned OBJECT id → "<Group Name>
    /// (Group)" once the name is known, "Group-owned" until then;
    /// any other object → the known agent name for its owner, or
    /// nil when nothing is known. `knownAgentNames` is empty on
    /// iOS today (no agent-name feed yet — the O-PAY-2 remainder),
    /// so non-group objects still resolve to nil honestly.
    static func knownObjectOwnerName(
        objectId: UUID,
        ownerId: UUID?,
        groupOwnedObjectIds: Set<UUID>,
        groupNames: [UUID: String],
        membershipNames: [UUID: String],
        knownAgentNames: [UUID: String]
    ) -> String? {
        guard let ownerId else { return nil }
        if groupOwnedObjectIds.contains(objectId) {
            return resolveGroupNameOrNull(
                groupId: ownerId,
                groupNames: groupNames,
                membershipNames: membershipNames
            ).map(groupDisplayName) ?? groupOwnedFallbackLabel
        }
        return knownAgentNames[ownerId]
    }

    /// The trunk's `requestGroupNames` demand selection: only
    /// ids that are non-zero, not already known, and not already
    /// requested — distinct, in first-seen order. The actual
    /// send is base-gated (BF-86-1: no `UUIDGroupNameRequest`
    /// verb in base); this pure selection is what the bridge
    /// records as requested, so a later send never re-asks.
    static func freshGroupNameRequests(
        wanted: [UUID],
        knownGroupIds: Set<UUID>,
        alreadyRequested: Set<UUID>
    ) -> [UUID] {
        var seen = Set<UUID>()
        var fresh: [UUID] = []
        for id in wanted where id != nilUUID {
            guard !knownGroupIds.contains(id),
                  !alreadyRequested.contains(id),
                  seen.insert(id).inserted else { continue }
            fresh.append(id)
        }
        return fresh
    }
}

enum PaymentDirection: String, Codable, CaseIterable, Equatable, Sendable {
    case outgoing
    case incoming
    case system
}

enum PaymentStatus: String, Codable, CaseIterable, Equatable, Sendable {
    case sent
    case confirmed
    case received
    case failed
}

/// Persistent per-account record of an L$ transfer or simulator
/// `MoneyBalanceReply` payment notice.
struct PaymentNotice: Identifiable, Codable, Equatable, Sendable {
    let id: Int64
    let direction: PaymentDirection
    let status: PaymentStatus
    let targetId: UUID?
    let targetName: String
    let isResident: Bool
    let ownerName: String?
    let amount: Int
    let description: String
    let simulatorMessage: String
    let balanceAfter: Int?
    let timestampMs: Int64

    /// The payment target this notice opens when tapped, or nil
    /// when the notice names no target (a pure balance update).
    var paymentTarget: PaymentTarget? {
        guard let targetId else { return nil }
        if isResident {
            return .resident(id: targetId, name: targetName)
        }
        return .inWorldObject(id: targetId, name: targetName, localId: nil, ownerId: nil)
    }
}

/// Grid-scoped live L$ transfer policy.
///
/// OpenSim and local/test grids allow confirmed L$ transfers by default so
/// users can test and use in-world commerce immediately. Live Second Life
/// grids (`agni` and `aditi`) remain gated behind an explicit maintainer
/// compile flag (`LINKPOINT_ENABLE_LIVE_LINDEN_TRANSFERS`) until approved.
enum LindenTransferGridPolicy {
    static let restrictedGridKeys: Set<String> = [
        "agni",
        "aditi",
        "secondlife",
        "secondlife-main",
        "secondlife-beta",
    ]

    /// Compile-time maintainer gate for Agni and Aditi live L$ transfers.
    static var defaultMaintainerLiveTransfersEnabled: Bool {
        #if LINKPOINT_ENABLE_LIVE_LINDEN_TRANSFERS
            return true
        #else
            return false
        #endif
    }

    /// Returns `true` when `gridKey` identifies a maintainer-restricted live
    /// Second Life grid (`agni` / `aditi`) or is unknown/empty (fail-closed).
    static func isMaintainerRestrictedGrid(_ gridKey: String?) -> Bool {
        guard let raw = gridKey?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty else {
            return true
        }
        if restrictedGridKeys.contains(raw) {
            return true
        }
        return raw.contains("agni") || raw.contains("aditi")
    }

    /// Returns `true` when confirmed L$ transfers may transmit packets on
    /// `gridKey`. OpenSim and test grids are enabled by default; Agni and Aditi
    /// require `maintainerFlagEnabled == true`.
    static func allowsLiveTransfer(
        gridKey: String?,
        maintainerFlagEnabled: Bool = defaultMaintainerLiveTransfersEnabled
    ) -> Bool {
        if isMaintainerRestrictedGrid(gridKey) {
            return maintainerFlagEnabled
        }
        return true
    }
}

/// Pure-Swift snapshot of a `MoneyBalanceReply` / `TransactionHistoryEntry`
/// row used to build `PaymentNotice` items deterministically across
/// `SessionBridge` and `LinkpointCore` unit tests.
struct PaymentTransactionRecord: Equatable {
    let id: Int64
    let incoming: Bool
    let success: Bool
    let amount: Int
    let transactionType: Int
    let counterpartId: UUID?
    let counterpartIsGroup: Bool
    let itemDescription: String
    let balanceAfter: Int?
    let timestampMs: Int64
}

/// Maps session `MoneyBalanceReply` transaction ledger records into
/// `PaymentNotice` rows for `BalanceAndPaymentsView`.
enum PaymentNoticeMapper {
    static func map(
        records: [PaymentTransactionRecord],
        knownAgentNames: [UUID: String] = [:],
        groupNames: [UUID: String] = [:],
        membershipNames: [UUID: String] = [:],
        objectNames: [UUID: String] = [:]
    ) -> [PaymentNotice] {
        let nilId = GroupOwnedObjectOwnerResolver.nilUUID
        return records.map { record in
            let resolvedCounterpartId: UUID? = if let id = record.counterpartId, id != nilId {
                id
            } else {
                nil
            }
            let isPayObject = record.transactionType == PaymentValidator.transPayObject
            let isResidentTarget = !isPayObject && !record.counterpartIsGroup
            let direction: PaymentDirection = if resolvedCounterpartId == nil {
                .system
            } else {
                record.incoming ? .incoming : .outgoing
            }
            let status: PaymentStatus = if !record.success {
                .failed
            } else if record.incoming {
                .received
            } else {
                .confirmed
            }

            let trimmedDesc = record.itemDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedName: String = {
                guard let id = resolvedCounterpartId else {
                    return trimmedDesc
                }
                if record.counterpartIsGroup {
                    if let groupName = GroupOwnedObjectOwnerResolver.resolveGroupNameOrNull(
                        groupId: id,
                        groupNames: groupNames,
                        membershipNames: membershipNames
                    ) {
                        return GroupOwnedObjectOwnerResolver.groupDisplayName(groupName)
                    }
                    return trimmedDesc.isEmpty ? GroupOwnedObjectOwnerResolver.groupOwnedFallbackLabel : trimmedDesc
                }
                if isPayObject {
                    if let objName = objectNames[id], !objName.isEmpty {
                        return objName
                    }
                    return trimmedDesc
                }
                if let agentName = knownAgentNames[id], !agentName.isEmpty {
                    return agentName
                }
                return trimmedDesc
            }()

            return PaymentNotice(
                id: record.id,
                direction: direction,
                status: status,
                targetId: resolvedCounterpartId,
                targetName: resolvedName,
                isResident: isResidentTarget,
                ownerName: nil,
                amount: abs(record.amount),
                description: trimmedDesc,
                simulatorMessage: record.success ? "" : trimmedDesc,
                balanceAfter: record.balanceAfter,
                timestampMs: record.timestampMs
            )
        }
    }
}

/// Outcome of `SessionBridge.submitConfirmedPayment`. The
/// `.transferGated` case holds confirmed drafts on restricted grids
/// (Agni / Aditi without the maintainer release flag) without sending packets.
enum PaymentSubmissionResult {
    case sent(notice: PaymentNotice)
    case rejected(reason: PaymentValidationResult)
    case disconnected
    case transferGated
}

/// Outcome of `SessionBridge.requestObjectPayPrice`. The base has
/// no pay-price request verb yet (O-PAY-1), so today the outcome
/// is `.pendingCoreVerb` — the sheet displays an unavailable notice
/// with only a Close action (no dead-end Retry loop). `.loadFailed`
/// represents a retryable transport/read failure once the verb lands.
enum PaymentPayPriceOutcome: Equatable {
    case loaded(ObjectPayPrice)
    case pendingCoreVerb
    case loadFailed(reason: String? = nil)
}

struct PaymentDraftEvaluation {
    let effectiveAmount: Int?
    let usingCustomInput: Bool
    let validation: PaymentValidationResult
}

/// Pure presentation & guardrail rules for `LindenPaymentView`,
/// mirroring official viewer `llfloaterpay.cpp` / `llpayinfo.h`.
enum LindenPaymentModalDefaults {
    /// Presentation state for an object pay-price request, distinguishing
    /// an unsupported capability (`.unavailable`, Close only) from a
    /// retryable load error (`.loadFailed`, Close + Retry).
    enum PaymentPayPricePresentation: Equatable {
        case loaded(ObjectPayPrice)
        case unavailable
        case loadFailed

        var showsRetryAction: Bool {
            self == .loadFailed
        }
    }

    static func payPricePresentation(for outcome: PaymentPayPriceOutcome) -> PaymentPayPricePresentation {
        switch outcome {
        case .loaded(let reply):
            return .loaded(reply)
        case .pendingCoreVerb:
            return .unavailable
        case .loadFailed:
            return .loadFailed
        }
    }

    /// LindeX Buy L$ web portal — opened externally via `openURL`,
    /// never inside an in-app WKWebView.
    static let buyLindenUrl = URL(string: "https://secondlife.com/my/lindex/buy.php")!

    /// Compact L$ balance pill label for the navigation toolbar and
    /// balance sheet: "L$ <amount>" when reported, "L$ —" until the
    /// first `MoneyBalanceReply` (never a guessed zero).
    static func balancePillLabel(for balance: Int?) -> String {
        if let balance {
            return "L$ \(balance)"
        }
        return "L$ —"
    }

    /// Mirror cycle 681: Android PR #1245 spend-guardrail
    /// evaluation for the payment sheet (daily cap, single
    /// threshold, rapid-duplicate alert). Pure delegation —
    /// the sheet binds banner/block presentation separately.
    static func spendGuardrailEvaluation(
        amount: Int,
        targetId: UUID?,
        targetName: String,
        ledger: [PaymentNotice],
        config: LindenSpendGuardrailConfig,
        nowMs: Int64
    ) -> SpendGuardrailEvaluation {
        LindenSpendGuardrailEvaluator.evaluate(
            amount: amount, targetId: targetId, targetName: targetName,
            ledger: ledger, config: config, nowMs: nowMs
        )
    }

    static func visiblePresetAmounts(isResident: Bool, payPrice: ObjectPayPrice?) -> [Int] {
        if isResident { return ObjectPayPrice.defaultButtons }
        return payPrice?.visiblePresetButtons ?? []
    }

    static func isCustomInputVisible(isResident: Bool, payPrice: ObjectPayPrice?) -> Bool {
        if isResident { return true }
        return payPrice?.allowCustomAmount == true
    }

    static func initialCustomInput(isResident: Bool, payPrice: ObjectPayPrice?) -> String {
        if isResident { return "" }
        return payPrice?.suggestedCustomAmount.map(String.init) ?? ""
    }

    static func sanitizeDigitsInput(_ raw: String, maxDigits: Int = 9) -> String {
        String(raw.filter { $0.isASCII && $0.isNumber }.prefix(maxDigits))
    }

    static func evaluateDraft(
        selectedPreset: Int?,
        customInput: String,
        currentBalance: Int?,
        isResident: Bool,
        targetId: UUID,
        selfId: UUID?,
        payPrice: ObjectPayPrice?
    ) -> PaymentDraftEvaluation {
        let trimmedCustom = customInput.trimmingCharacters(in: .whitespaces)
        let usingCustom = selectedPreset == nil || !trimmedCustom.isEmpty
        let parsedAmount: Int? = if !usingCustom {
            selectedPreset
        } else {
            PaymentValidator.parsePositiveAmount(trimmedCustom)
        }
        let rawEmpty = usingCustom && trimmedCustom.isEmpty
        let validation = PaymentValidator.validate(
            amount: parsedAmount,
            rawInputEmpty: rawEmpty,
            currentBalance: currentBalance,
            isResident: isResident,
            targetId: targetId,
            selfId: selfId,
            payPrice: payPrice,
            usingCustomInput: usingCustom
        )
        return PaymentDraftEvaluation(
            effectiveAmount: parsedAmount,
            usingCustomInput: usingCustom,
            validation: validation
        )
    }

    static func validationMessage(_ validation: PaymentValidationResult) -> String? {
        switch validation {
        case .valid, .emptyAmount:
            return nil
        case .invalidAmount:
            return "Enter a whole-number amount of at least L$ 1."
        case .balanceUnavailable:
            return "Waiting for your L$ balance from the grid. Tap Refresh to retry."
        case .insufficientBalance(let available, let requested):
            return "Insufficient balance: L$ \(requested) exceeds your available L$ \(available)."
        case .selfTransferNotAllowed:
            return "You cannot send L$ to yourself."
        case .customAmountHidden:
            return "This vendor only accepts its preset L$ buttons."
        case .objectNotPayable:
            return "This object has disabled all L$ payment options."
        }
    }

    static func canAdvanceToConfirmation(step: PaymentModalStep, validation: PaymentValidationResult) -> Bool {
        step == .entry && validationIsValid(validation)
    }

    static func canTransmitMoneyTransfer(
        step: PaymentModalStep,
        validation: PaymentValidationResult,
        guardrail: SpendGuardrailSheetGate? = nil
    ) -> Bool {
        // Mirror cycle 682: the spend-guardrail gate is UI-only
        // (never a protocol rule) — hard block, or an
        // unacknowledged soft warning / rapid duplicate, keeps
        // Confirm disabled on top of the draft validation.
        step == .confirm && validationIsValid(validation)
            && (guardrail?.canSend ?? true)
    }

    /// Resolve a validated inline Buy L$ shortfall offer for the payment
    /// modal when the active grid provides a valid HTTPS buy-currency URL
    /// (cycle 587).
    static func shortfallBuyLindenOffer(
        step: PaymentModalStep,
        validation: PaymentValidationResult?,
        rejectedReason: PaymentValidationResult? = nil,
        rawBuyCurrencyURL: String?
    ) -> BuyLindenOffer? {
        BuyLindenShortfallPolicy.paymentOffer(
            step: step,
            validation: validation,
            rejectedReason: rejectedReason,
            rawBuyCurrencyURL: rawBuyCurrencyURL
        )
    }

    private static func validationIsValid(_ validation: PaymentValidationResult) -> Bool {
        if case .valid = validation { return true }
        return false
    }
}

private extension Array {
    /// Bounds-safe subscript: nil past the end, like the trunk's
    /// `DEFAULT_BUTTONS.getOrNull(index)` for a PAY_DEFAULT slot.
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

#if canImport(SwiftUI) && canImport(linkpoint_base)
    /// Confirmed L$ payment sheet for both residents (`TRANS_GIFT =
    /// 5001`) and scripted in-world vendors (`TRANS_PAY_OBJECT =
    /// 5008`). Enforces `PayPriceReply` button/custom visibility,
    /// positive integer & balance validation, and a mandatory
    /// confirmation review showing recipient name, object owner name,
    /// and exact L$ amount before transmitting `MoneyTransferRequest`.
    struct LindenPaymentView: View {
        @Environment(SessionLifecycleStore.self) private var lifecycleStore
        @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
        @Environment(\.locale) private var locale
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.openURL) private var openURL
        @Environment(\.scenePhase) private var scenePhase
        let target: PaymentTarget
        let onDismiss: () -> Void

        @State private var step: PaymentModalStep = .entry
        @State private var payPrice: ObjectPayPrice?
        @State private var loadingPayPrice = false
        @State private var payPricePresentation: LindenPaymentModalDefaults.PaymentPayPricePresentation?
        @State private var retryToken = 0
        @State private var selectedPreset: Int?
        @State private var customInput = ""
        @State private var paymentNote = ""
        @State private var submitError: String?
        @State private var rejectedReason: PaymentValidationResult?
        @State private var browserTripOutstanding = false
        @State private var lindeXQuoteState: LindeXQuoteState = .idle
        @State private var loadTask: Task<Void, Never>?
        // Mirror cycle 682: per-account spend-guardrail config
        // (loaded in `load()`) and the amount the user has
        // explicitly acknowledged a warning for. Keying the
        // acknowledgement to the amount means editing the
        // amount after acknowledging re-arms the warning.
        @State private var spendGuardrailConfig = LindenSpendGuardrailConfig()
        @State private var spendGuardrailAcknowledgedAmount: Int?
        @State private var showingSpendGuardrails = false
        // Mirror cycle 709 (G-708-1): shared spend-gate coordinator
        // (balance + spend guardrails + Face ID/passcode + attempt guard).
        // While the system prompt is up the sheet locks dismissal, and
        // the attempt guard drops any callback arriving after dismissal
        // or from a superseded prompt.
        @State private var spendGate = LindenSpendGateCoordinator()
        @FocusState private var focusedField: PaymentField?

        private enum PaymentField {
            case customAmount, note
        }

        private var evaluation: PaymentDraftEvaluation {
            LindenPaymentModalDefaults.evaluateDraft(
                selectedPreset: selectedPreset,
                customInput: customInput,
                currentBalance: commerceInventoryStore.lindenBalance,
                isResident: target.isResident,
                targetId: target.targetId,
                selfId: lifecycleStore.selfId,
                payPrice: payPrice
            )
        }

        private var presets: [Int] {
            LindenPaymentModalDefaults.visiblePresetAmounts(isResident: target.isResident, payPrice: payPrice)
        }

        private var customVisible: Bool {
            LindenPaymentModalDefaults.isCustomInputVisible(isResident: target.isResident, payPrice: payPrice)
        }

        private var recipientName: String {
            let name = target.initialName.trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? "—" : name
        }

        private var ownerDisplayName: String? {
            guard target.isResident == false else { return nil }
            // Nil when unknown — the view shows "—" and the submit
            // passes nil; never invent an owner name (O-PAY-2).
            return commerceInventoryStore.paymentOwnerName(for: target)
        }

        private var validationText: String? {
            LindenPaymentModalDefaults.validationMessage(evaluation.validation)
        }

        private func spendGateRequest(amount: Int) -> LindenSpendGateRequest {
            LindenSpendGateRequest(
                amountLinden: amount,
                currentBalance: commerceInventoryStore.lindenBalance,
                targetId: target.targetId,
                targetName: recipientName == "—" ? "" : recipientName,
                ledger: commerceInventoryStore.spendGuardrailLedger,
                config: spendGuardrailConfig,
                acknowledged: amount > 0 && spendGuardrailAcknowledgedAmount == amount,
                requireKnownBalance: true,
                biometricReason: LindenSpendGateCoordinator.biometricPromptReason(amountLinden: amount)
            )
        }

        private var spendGateEvaluation: LindenSpendGateEvaluation {
            spendGate.evaluate(spendGateRequest(amount: evaluation.effectiveAmount ?? 0))
        }

        /// Live guardrail evaluation for the current draft against
        /// the account's persisted spend ledger.
        private var spendGuardrailGate: SpendGuardrailSheetGate {
            spendGateEvaluation.guardrailGate
        }

        @ViewBuilder
        private var spendGuardrailBanners: some View {
            SpendGuardrailSectionView(
                amountLinden: evaluation.effectiveAmount ?? 0,
                gate: spendGuardrailGate,
                acknowledged: nil,
                accessibilityPrefix: "payment"
            )
        }

        private var buyLindenOffer: BuyLindenOffer? {
            BuyLindenShortfallPolicy.paymentOffer(
                step: step,
                validation: evaluation.validation,
                rejectedReason: rejectedReason,
                rawBuyCurrencyURL: commerceInventoryStore.buyCurrencyUrl?.absoluteString
            )
        }

        private var shortfallAmount: Int? {
            if let amount = evaluation.effectiveAmount,
               let needed = BuyLindenShortfallPolicy.shortfall(
                   price: amount,
                   balance: commerceInventoryStore.lindenBalance
               ) {
                return needed
            }
            if case .insufficientBalance(let available, let requested) = rejectedReason {
                return BuyLindenShortfallPolicy.shortfall(price: requested, balance: available)
            }
            return nil
        }

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Recipient, object owner, and live balance card.
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(
                                    AppLocalization.string(
                                        target.isResident ? "payment.modal.recipient" : "payment.modal.object",
                                        locale: locale
                                    )
                                )
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                                Text(recipientName)
                                    .linkpointFont(.headline)
                                    .lineLimit(2)
                                    .accessibilityLabel(
                                        recipientName == "—"
                                            ? AppLocalization.string(
                                                target.isResident
                                                    ? "payment.modal.unknown_recipient"
                                                    : "payment.modal.unknown_object",
                                                locale: locale
                                            )
                                            : recipientName
                                    )
                                    .accessibilityIdentifier("payment_recipient_name")
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(L10n.Shell.Payment.yourBalance.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                Text(commerceInventoryStore.lindenBalance.map { "L$ \($0)" } ?? "L$ —")
                                    .linkpointFont(.headline)
                                    .accessibilityLabel(
                                        commerceInventoryStore.lindenBalance.map { "\($0) Linden dollars" } ?? "Balance unavailable"
                                    )
                                    .accessibilityIdentifier("payment_current_balance")
                            }
                            Button(L10n.Shell.Common.refresh.key) {
                                commerceInventoryStore.refreshLindenBalance()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityLabel(L10n.Shell.Ui.refreshLindenDollarBalance.key)
                            .accessibilityIdentifier("payment_modal_refresh_balance")
                        }
                        if target.isResident == false {
                            Divider()
                            HStack {
                                Text(L10n.Shell.Payment.owner.key)
                                    .linkpointFont(.subheadline)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(ownerDisplayName ?? "—")
                                    .linkpointFont(.body)
                                    .accessibilityLabel(ownerDisplayName ?? "Unknown owner")
                                    .accessibilityIdentifier("payment_owner_name")
                            }
                        }
                    }
                    .padding(12)
                    .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))

                    if !commerceInventoryStore.canSendLiveLindenTransfer {
                        // ThemedInline adoption
                        // (s2114): payment
                        // transfer-disabled,
                        // .status neutral polite
                        // via adoptionPlan, no
                        // bottom action (Close
                        // stays a sibling below);
                        // incumbent .body explicit
                        // (host default
                        // .subheadline);
                        // payment_transfer_disabled_banner
                        // kept.
                        let paymentTransferDisabledPlan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .status,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: L10n.Shell.Payment
                                .transferDisabled
                                .localized(in: locale),
                            tone: paymentTransferDisabledPlan.tone,
                            announcementOverride:
                                paymentTransferDisabledPlan
                                .announcementOverride,
                            font: .body
                        )
                        .accessibilityIdentifier("payment_transfer_disabled_banner")
                        HStack {
                            Spacer()
                            Button(L10n.Common.close.key, action: onDismiss)
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        }
                    } else if target.isResident == false && loadingPayPrice {
                        // Before PayPriceReply arrives, object presets
                        // + custom input stay HIDDEN (loading state).
                        AccessibleLoadingRow(L10n.Shell.Payment.loadingPayPrices.localized(in: locale))
                            .accessibilityIdentifier("payment_pay_price_loading")
                    } else if target.isResident == false && payPricePresentation == .unavailable && payPrice == nil {
                        // O-PAY-1: core has no pay-price request verb yet; hide Retry
                        // so users are not trapped in a dead-end retry loop.
                        Text(LocalizedStringKey("payment.object.unavailable"))
                            .linkpointFont(.body)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("payment_object_unavailable_message")
                        HStack {
                            Spacer()
                            Button(L10n.Common.close.key, action: onDismiss)
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        }
                    } else if target.isResident == false && payPricePresentation == .loadFailed && payPrice == nil {
                        // ThemedInline adoption
                        // (mirror c1179): payment
                        // object load-failed,
                        // .error assertive via
                        // adoptionPlan, no bottom
                        // action (Close/Retry stay
                        // siblings below);
                        // incumbent .body explicit
                        // (host default
                        // .subheadline); no banner
                        // identifier existed.
                        let paymentObjectLoadFailedPlan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .error,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: L10n.Shell.Payment
                                .objectLoadFailed
                                .localized(in: locale),
                            tone: paymentObjectLoadFailedPlan.tone,
                            announcementOverride:
                                paymentObjectLoadFailedPlan
                                .announcementOverride,
                            font: .body
                        )
                        HStack {
                            Spacer()
                            Button(L10n.Common.close.key, action: onDismiss)
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            Button(L10n.Common.retry.key) {
                                retryToken += 1
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityIdentifier("payment_retry_pay_price")
                        }
                    } else if target.isResident == false && payPrice?.isPayable == false {
                        // ThemedInline adoption
                        // (s2115): payment
                        // not-payable, .status
                        // neutral polite via
                        // adoptionPlan, no bottom
                        // action (Close stays a
                        // sibling below);
                        // incumbent .body explicit
                        // (host default
                        // .subheadline); custom
                        // announcement and banner
                        // identifier kept verbatim.
                        let paymentNotPayablePlan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .status,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: L10n.Shell.Payment
                                .thisObjectHasHiddenAll
                                .localized(in: locale),
                            tone: paymentNotPayablePlan.tone,
                            announcementOverride:
                                paymentNotPayablePlan
                                .announcementOverride,
                            announcement: "This object has hidden all Linden dollar payment buttons and custom input.",
                            font: .body
                        )
                        .accessibilityIdentifier("payment_not_payable_message")
                        HStack {
                            Spacer()
                            Button(L10n.Common.close.key, action: onDismiss)
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        }
                    } else if step == .entry {
                        entryBody
                    } else {
                        confirmBody
                    }
                }
                .padding()
            }
            .linkpointScreenSurface()
            .linkpointFont(.body)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.close.key, action: onDismiss)
                        .disabled(spendGate.isAuthorizing)
                }
            }
            .linkpointSheetChrome(
                verbatimTitle: AppLocalization.string(
                    commerceInventoryStore.canSendLiveLindenTransfer && step == .confirm
                        ? "payment.modal.confirm_title"
                        : "payment.modal.pay_title",
                    locale: locale
                ),
                showsDismissButton: false
            )
            // Mirror cycle 701 (G-700-1): the confirm step is
            // an irreversible L$ confirmation — swipe-down
            // (the iOS backdrop analogue) never dismisses it
            // and the warning border shows; amount entry
            // keeps the ordinary sheet swipe. Leaving the
            // confirm step is the explicit Close/Back tap.
            // Mirror cycle 709 (G-708-1): while the Face ID
            // prompt is up, dismissal locks entirely and a
            // blocked Escape surfaces feedback (cycle 708)
            // instead of dismissing behind the prompt.
            .linkpointCommerceConfirmation(
                canDismiss: !spendGate.isAuthorizing,
                submitting: spendGate.isAuthorizing,
                isConfirmation: step == .confirm,
                onDismissBlocked: {
                    submitError = LindenSpendGateCoordinator.biometricPromptReason(
                        amountLinden: evaluation.effectiveAmount ?? 0
                    )
                }
            )
            .onAppear { load() }
            .sheet(
                isPresented: $showingSpendGuardrails,
                onDismiss: { reloadSpendGuardrailConfig() },
                content: {
                    LindenSpendGuardrailsSettingsView()
                }
            )
            .onDisappear {
                spendGate.invalidate()
                loadTask?.cancel()
                loadTask = nil
            }
            .onChange(of: retryToken) { _, _ in load() }
            .onChange(of: target) { _, _ in
                step = .entry
                payPrice = nil
                payPricePresentation = nil
                selectedPreset = nil
                customInput = ""
                paymentNote = ""
                submitError = nil
                rejectedReason = nil
                browserTripOutstanding = false
                spendGuardrailAcknowledgedAmount = nil
                load()
            }
            .onChange(of: commerceInventoryStore.lindenBalance) { _, newBalance in
                if BuyLindenShortfallPolicy.rejectedReasonClears(
                    rejectedReason,
                    newBalance: newBalance
                ) {
                    rejectedReason = nil
                    submitError = nil
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                guard newPhase == .active, browserTripOutstanding else { return }
                browserTripOutstanding = false
                if BuyLindenShortfallPolicy.returnPlan.refreshBalance {
                    commerceInventoryStore.refreshLindenBalance()
                }
            }
            .task(id: shortfallAmount) {
                guard let needed = shortfallAmount,
                      LindeXQuoteService.supportsGrid(commerceInventoryStore.activeGridKey) else {
                    lindeXQuoteState = .idle
                    return
                }
                lindeXQuoteState = .loading(lindenAmount: needed)
                lindeXQuoteState = await commerceInventoryStore.fetchLindeXQuote(amount: needed)
            }
        }

        private func launchBuyLinden(_ offer: BuyLindenOffer) {
            switch BuyLindenShortfallPolicy.launchDecision(
                offer: offer,
                browserTripOutstanding: browserTripOutstanding
            ) {
            case .open(let url):
                browserTripOutstanding = true
                openURL(url)
            case .ignoreDuplicateTap, .noOffer:
                break
            }
        }

        private var entryBody: some View {
            Group {
                if !presets.isEmpty {
                    Text(target.isResident ? "Quick Amounts" : "Vendor Amounts")
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 8) {
                        ForEach(presets, id: \.self) { amount in
                            AccessibleFilterChip(
                                label: "L$ \(amount)",
                                isSelected: selectedPreset == amount && customInput.isEmpty,
                                isFullWidth: true,
                                accessibilityLabel: "\(amount) Linden dollars"
                            ) {
                                focusedField = nil
                                selectedPreset = amount
                                customInput = ""
                                submitError = nil
                                rejectedReason = nil
                            }
                            .accessibilityIdentifier("payment_preset_\(amount)")
                        }
                    }
                }
                if customVisible {
                    // Bevel per-field adoption
                    // (mirror cycle 1240): the
                    // Linden payment custom-
                    // amount well takes the
                    // s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true, no
                    // disabled gate on the
                    // field itself), host on
                    // the field control,
                    // caption label outside
                    // the overlay, per field
                    // not to the entry body.
                    // The s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is
                    // decorative and
                    // hit-test-transparent,
                    // label, binding, hint,
                    // identifier, keyboard,
                    // rounded-border style,
                    // focus and sanitising
                    // onChange untouched.
                    AccessibleLabeledTextField(
                        L10n.Shell.Payment.customLAmount.key,
                        text: $customInput,
                        accessibilityHint: validationText,
                        accessibilityIdentifier: "payment_custom_amount_input",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focusEffectDisabled()
                    .focused($focusedField, equals: .customAmount)
                    .linkpointFocusRing(isFocused: focusedField == .customAmount)
                    .numericKeyboardDismissToolbar { focusedField = nil }
                    .onChange(of: customInput) { _, newValue in
                        let clean = LindenPaymentModalDefaults.sanitizeDigitsInput(newValue)
                        if clean != newValue { customInput = clean }
                        if !clean.isEmpty { selectedPreset = nil }
                        submitError = nil
                        rejectedReason = nil
                    }
                }
                if target.isResident {
                    // Bevel per-field adoption
                    // (s2207): the Linden
                    // payment note well takes
                    // the s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true, no
                    // disabled gate on the
                    // field itself), host on
                    // the field control,
                    // caption label outside
                    // the overlay, per field
                    // not to the entry body.
                    // The s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is
                    // decorative and
                    // hit-test-transparent,
                    // label, binding,
                    // identifier,
                    // rounded-border style,
                    // focus and sanitising
                    // onChange untouched.
                    AccessibleLabeledTextField(
                        L10n.Shell.Payment.paymentNoteOptional.key,
                        text: $paymentNote,
                        accessibilityIdentifier: "payment_description_input",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .focusEffectDisabled()
                    .focused($focusedField, equals: .note)
                    .linkpointFocusRing(isFocused: focusedField == .note)
                    .onChange(of: paymentNote) { _, newValue in
                        let clean = PaymentValidator.sanitizeDescription(newValue)
                        if clean != newValue { paymentNote = clean }
                    }
                }
                if let issue = submitError ?? validationText {
                    // ThemedInline adoption
                    // (s2116): payment
                    // validation error,
                    // .error assertive via
                    // adoptionPlan, no bottom
                    // action; incumbent
                    // default .footnote
                    // explicit (host default
                    // .subheadline); banner
                    // identifier kept.
                    let paymentValidationErrorPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: issue,
                        tone: paymentValidationErrorPlan.tone,
                        announcementOverride:
                            paymentValidationErrorPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier("payment_validation_error")
                }
                spendGuardrailBanners
                if let offer = buyLindenOffer, offer.placement == .paymentEntry {
                    LindeXQuoteInlineView(
                        state: lindeXQuoteState,
                        accessibilityIdentifier: "payment_entry_lindex_quote"
                    )
                    BuyLindenShortfallButton(
                        offer: offer,
                        isDisabled: browserTripOutstanding
                    ) {
                        launchBuyLinden(offer)
                    }
                }
                HStack {
                    Spacer()
                    Button(L10n.Common.cancel.key, action: onDismiss)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("payment_cancel_button")
                    Button(reviewLabel) {
                        focusedField = nil
                        submitError = nil
                        rejectedReason = nil
                        step = .confirm
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minHeight: 44)
                    .disabled(!LindenPaymentModalDefaults.canAdvanceToConfirmation(step: step, validation: evaluation.validation))
                    .accessibilityIdentifier("payment_review_button")
                }
            }
        }

        private var reviewLabel: String {
            if case .valid(let amount) = evaluation.validation {
                return "Review L$ \(amount)"
            }
            return "Review Payment"
        }

        private var confirmBody: some View {
            Group {
                let confirmedAmount = evaluation.effectiveAmount ?? 0
                let cleanNote = PaymentValidator.sanitizeDescription(paymentNote)
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.Shell.Payment.pleaseConfirmExactPaymentDetails.key)
                        .linkpointFont(.subheadline)
                        .bold()
                        .linkpointHeading(.h2)
                    confirmationRow(
                        label: target.isResident ? "Recipient" : "Object",
                        value: recipientName,
                        spokenValue: recipientName == "—"
                            ? (target.isResident ? "Unknown recipient" : "Unknown object")
                            : recipientName
                    )
                    if target.isResident == false {
                        confirmationRow(
                            label: "Owner",
                            value: ownerDisplayName ?? "—",
                            spokenValue: ownerDisplayName ?? "Unknown owner"
                        )
                    }
                    // Mirror cycle 701 (G-700-1): Amount /
                    // Current / Projected ledger rows from
                    // CommerceConfirmationPolicy (signed L$,
                    // unknown balance stays unknown); labels
                    // reuse existing copy, no new literals.
                    confirmationRow(
                        label: "Exact Amount",
                        value: CommerceConfirmationPolicy
                            .formatSignedLinden(confirmedAmount),
                        spokenValue: "\(confirmedAmount) Linden dollars",
                        emphasize: true
                    )
                    confirmationRow(
                        label: L10n.Shell.Payment.currentBalance
                            .localized(in: locale),
                        value: commerceInventoryStore.lindenBalance.map {
                            CommerceConfirmationPolicy
                                .formatSignedLinden($0)
                        } ?? "L$ —",
                        spokenValue: commerceInventoryStore.lindenBalance.map { "\($0) Linden dollars" } ?? "Balance unavailable"
                    )
                    confirmationRow(
                        label: "Balance After",
                        value: commerceInventoryStore.lindenBalance.map {
                            CommerceConfirmationPolicy
                                .formatSignedLinden(
                                    $0 - confirmedAmount
                                )
                        } ?? "L$ —",
                        spokenValue: commerceInventoryStore.lindenBalance.map { "\($0 - confirmedAmount) Linden dollars" } ?? "Balance unavailable"
                    )
                    if target.isResident && !cleanNote.isEmpty {
                        confirmationRow(label: "Note", value: cleanNote)
                    }
                }
                .padding(14)
                .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                .accessibilityIdentifier("payment_confirmation_summary")
                SpendGuardrailSectionView(
                    amountLinden: confirmedAmount,
                    gate: spendGuardrailGate,
                    acknowledged: Binding(
                        get: {
                            spendGuardrailAcknowledgedAmount == confirmedAmount
                        },
                        set: { acknowledged in
                            spendGuardrailAcknowledgedAmount =
                                acknowledged ? confirmedAmount : nil
                        }
                    ),
                    accessibilityPrefix: "payment",
                    biometricNoticeMessage: spendGateEvaluation.requiresBiometricPrompt
                        ? LindenSpendGateCoordinator.biometricPromptReason(amountLinden: confirmedAmount)
                        : nil,
                    onOpenSpendGuardrails: {
                        showingSpendGuardrails = true
                    },
                    acknowledgeDisabled: spendGate.isAuthorizing
                )
                if let issue = submitError ?? validationText {
                    // ThemedInline adoption
                    // (c1180): payment
                    // confirm error,
                    // .error assertive via
                    // adoptionPlan, no bottom
                    // action; incumbent
                    // default .footnote
                    // explicit (host default
                    // .subheadline); banner
                    // identifier kept.
                    let paymentConfirmErrorPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: issue,
                        tone: paymentConfirmErrorPlan.tone,
                        announcementOverride:
                            paymentConfirmErrorPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier("payment_confirm_error")
                }
                if let offer = buyLindenOffer, offer.placement == .paymentConfirm {
                    LindeXQuoteInlineView(
                        state: lindeXQuoteState,
                        accessibilityIdentifier: "payment_confirm_lindex_quote"
                    )
                    BuyLindenShortfallButton(
                        offer: offer,
                        isDisabled: browserTripOutstanding
                    ) {
                        launchBuyLinden(offer)
                    }
                }
                HStack {
                    Spacer()
                    Button(L10n.Common.back.key) {
                        submitError = nil
                        rejectedReason = nil
                        spendGuardrailAcknowledgedAmount = nil
                        step = .entry
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 44)
                    .disabled(spendGate.isAuthorizing)
                    .accessibilityIdentifier("payment_back_button")
                    Button(L10n.Shell.Ui.confirmPayL.formatted(in: locale, ["v1": "\(confirmedAmount)"])) {
                        confirmSend(amount: confirmedAmount, note: cleanNote)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minHeight: 44)
                    .disabled(
                        spendGate.isAuthorizing
                            || !LindenPaymentModalDefaults.canTransmitMoneyTransfer(
                                step: step,
                                validation: evaluation.validation,
                                guardrail: spendGuardrailGate
                            )
                    )
                    .accessibilityIdentifier("payment_confirm_send_button")
                }
            }
        }

        private func confirmationRow(
            label: String,
            value: String,
            spokenValue: String? = nil,
            emphasize: Bool = false
        ) -> some View {
            HStack {
                Text(label)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(value)
                    .linkpointFont(emphasize ? .headline : .body)
                    .bold(emphasize)
                    .lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(label): \(spokenValue ?? value)")
        }

        private func reloadSpendGuardrailConfig() {
            spendGuardrailConfig = LindenSpendGuardrailStore.load(
                gridKey: commerceInventoryStore.activeGridKey
                    ?? lifecycleStore.lastGridKey,
                name: lifecycleStore.signedInDisplayName
            )
            spendGuardrailAcknowledgedAmount = nil
        }

        private func load() {
            loadTask?.cancel()
            reloadSpendGuardrailConfig()
            commerceInventoryStore.refreshLindenBalance()
            guard commerceInventoryStore.canSendLiveLindenTransfer else {
                loadingPayPrice = false
                payPricePresentation = nil
                return
            }
            switch target {
            case .resident:
                loadingPayPrice = false
                payPricePresentation = nil
            case .inWorldObject:
                loadingPayPrice = true
                payPricePresentation = nil
                let requestedTarget = target
                loadTask = Task { @MainActor in
                    let outcome = await commerceInventoryStore.requestObjectPayPrice(
                        objectId: requestedTarget.targetId,
                        ownerId: requestedTarget.ownerId
                    )
                    guard !Task.isCancelled, target == requestedTarget else { return }
                    let presentation = LindenPaymentModalDefaults.payPricePresentation(for: outcome)
                    payPricePresentation = presentation
                    loadingPayPrice = false
                    switch presentation {
                    case .loaded(let reply):
                        payPrice = reply
                        customInput = LindenPaymentModalDefaults.initialCustomInput(isResident: false, payPrice: reply)
                        selectedPreset = nil
                    case .unavailable, .loadFailed:
                        payPrice = nil
                    }
                }
            }
        }

        private func confirmSend(amount: Int, note: String) {
            guard !spendGate.isAuthorizing else { return }
            let request = spendGateRequest(amount: amount)
            submitError = nil
            Task { @MainActor in
                let outcome = await spendGate.authorize(request)
                switch outcome {
                case .authorized:
                    transmitConfirmedPayment(amount: amount, note: note)
                case .blocked(let message), .cancelled(let message), .failed(let message):
                    submitError = message
                case .stale, .busy:
                    return
                }
            }
        }

        private func transmitConfirmedPayment(amount: Int, note: String) {
            let result = commerceInventoryStore.submitConfirmedPayment(
                target: target,
                amount: amount,
                isResident: target.isResident,
                ownerName: ownerDisplayName,
                description: note,
                usingCustomInput: evaluation.usingCustomInput,
                payPrice: payPrice
            )
            switch result {
            case .sent:
                rejectedReason = nil
                submitError = nil
                onDismiss()
            case .rejected(let reason):
                rejectedReason = reason
                submitError = LindenPaymentModalDefaults.validationMessage(reason) ?? "Payment rejected locally."
            case .disconnected:
                rejectedReason = nil
                submitError = "Disconnected from simulator. Payment was not sent."
            case .transferGated:
                // D77.5: live transfers are gated in this build.
                rejectedReason = nil
                submitError = L10n.Shell.Payment.transferDisabled.localized(in: locale)
            }
        }
    }

    /// Session L$ balance & recent payment notices sheet, opened from
    /// the "L$ Balance" button on ConnectedView (the trunk's
    /// `BalanceAndPaymentsDialog`, opened by tapping the top-bar L$ pill
    /// in any of the 6 Layout Packs — iOS has no top bar yet, D77.6).
    /// Tapping a notice opens the payment sheet for that notice's
    /// target; notices with no target are rows, not buttons.
    struct BalanceAndPaymentsView: View {
        var embeddedInNavigationStack: Bool = false
        @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
        @Environment(\.dismiss) private var dismiss
        @Environment(\.locale) private var locale
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.openURL) private var openURL
        @Environment(\.scenePhase) private var scenePhase
        @State private var noticeTarget: PaymentTarget?
        @State private var showingSpendGuardrails = false
        @State private var browserTripOutstanding = false
        @State private var presentedMarketplace: MarketplaceSheetURL?
        @State private var lindeXQuoteState: LindeXQuoteState = .idle
        @State private var historyFilter = PaymentHistoryFilter()
        @State private var csvCopyFeedbackVisible = false

        private var filteredNotices: [PaymentNotice] {
            PaymentHistoryLogic.filter(commerceInventoryStore.paymentNotices, using: historyFilter)
        }

        private var filteredTotals: PaymentHistoryTotals {
            PaymentHistoryLogic.totals(for: filteredNotices)
        }

        private var csvTransferable: PaymentHistoryCSVTransferable {
            PaymentHistoryCSVTransferable(notices: filteredNotices)
        }

        private static let timeFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm:ss"
            formatter.locale = Locale(identifier: "en_US_POSIX")
            return formatter
        }()

        var body: some View {
            balanceContent
                .linkpointSheetChrome(
                    verbatimTitle: AppLocalization.string(.paymentBalanceTitle, locale: locale),
                    embeddedInNavigationStack: embeddedInNavigationStack,
                    showsDismissButton: false
                )
                .onAppear { commerceInventoryStore.refreshLindenBalance() }
                .onChange(of: scenePhase) { _, newPhase in
                    guard newPhase == .active, browserTripOutstanding else { return }
                    browserTripOutstanding = false
                    if BuyLindenShortfallPolicy.returnPlan.refreshBalance {
                        commerceInventoryStore.refreshLindenBalance()
                    }
                }
                .task(id: commerceInventoryStore.activeGridKey) {
                    guard LindeXQuoteService.supportsGrid(commerceInventoryStore.activeGridKey) else {
                        lindeXQuoteState = .idle
                        return
                    }
                    let amount = LindeXQuoteService.referenceQuoteAmount
                    lindeXQuoteState = .loading(lindenAmount: amount)
                    lindeXQuoteState = await commerceInventoryStore.fetchLindeXQuote(amount: amount)
                }
        }

        private var balanceContent: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.Shell.Payment.currentBalance.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                Text(LindenPaymentModalDefaults.balancePillLabel(for: commerceInventoryStore.lindenBalance))
                                    .linkpointFont(.title3)
                                    .bold()
                                    .accessibilityIdentifier("balance_dialog_amount")
                            }
                            Spacer()
                            Button(L10n.Shell.Common.refresh.key) {
                                commerceInventoryStore.refreshLindenBalance()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .frame(minHeight: 44)
                            .accessibilityLabel(L10n.Shell.Ui.refreshLindenDollarBalance.key)
                            .accessibilityIdentifier("balance_dialog_refresh_button")
                        }
                        if let buyCurrencyURL = BuyLindenShortfallPolicy.validatedURL(
                            raw: commerceInventoryStore.buyCurrencyUrl?.absoluteString
                        ) {
                            LindeXQuoteInlineView(
                                state: lindeXQuoteState,
                                accessibilityIdentifier: "balance_dialog_lindex_quote"
                            )
                            Button {
                                switch BuyLindenShortfallPolicy.launchDecision(
                                    url: buyCurrencyURL,
                                    browserTripOutstanding: browserTripOutstanding
                                ) {
                                case .open(let url):
                                    browserTripOutstanding = true
                                    openURL(url)
                                case .ignoreDuplicateTap, .noOffer:
                                    break
                                }
                            } label: {
                                Label(
                                    BuyLindenShortfallPolicy.label,
                                    systemImage: BuyLindenShortfallPolicy.symbolName
                                )
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .frame(minHeight: CGFloat(BuyLindenShortfallPolicy.minTouchHeight))
                            .disabled(browserTripOutstanding)
                            .accessibilityHint(BuyLindenShortfallPolicy.accessibilityHint)
                            .accessibilityIdentifier("balance_dialog_buy_linden_button")
                        }
                        if let marketplaceOffer = MarketplacePolicy.offer(
                            url: commerceInventoryStore.marketplaceUrl,
                            placement: .balanceSheet
                        ) {
                            MarketplaceShopButton(
                                offer: marketplaceOffer,
                                isDisabled: presentedMarketplace != nil
                            ) {
                                switch MarketplacePolicy.launchDecision(
                                    offer: marketplaceOffer,
                                    sheetPresented: presentedMarketplace != nil
                                ) {
                                case .present(let url):
                                    presentedMarketplace = MarketplaceSheetURL(url: url)
                                case .ignoreDuplicateTap, .unavailable:
                                    break
                                }
                            }
                        }
                        if !commerceInventoryStore.canSendLiveLindenTransfer {
                            // ThemedInline adoption
                            // (s2117): balance-dialog
                            // transfer-disabled,
                            // .status neutral polite
                            // via adoptionPlan, no
                            // bottom action;
                            // incumbent default
                            // .footnote explicit
                            // (host default
                            // .subheadline); banner
                            // identifier kept. Last
                            // census site in file.
                            let balanceTransferDisabledPlan =
                                ThemedInlineStatusBannerPolicy
                                .adoptionPlan(
                                    for: .status,
                                    hasBottomAction: false)
                            ThemedInlineStatusBanner(
                                message: L10n.Shell.Payment
                                    .transferDisabled
                                    .localized(in: locale),
                                tone: balanceTransferDisabledPlan.tone,
                                announcementOverride:
                                    balanceTransferDisabledPlan
                                    .announcementOverride,
                                font: .footnote
                            )
                            .accessibilityIdentifier("balance_dialog_transfer_disabled_banner")
                        }
                        Button {
                            showingSpendGuardrails = true
                        } label: {
                            Label(L10n.Shell.Payment.spendGuardrails.key, systemImage: "shield.lefthalf.filled")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .accessibilityIdentifier("balance_dialog_spend_guardrails_button")
                    }
                    .padding(12)
                    .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))

                    Text(
                        AppLocalization.string(
                            .paymentBalanceNoticesHeader,
                            locale: locale,
                            placeholders: ["count": "\(filteredNotices.count)"]
                        )
                    )
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)

                    historySummaryStrip
                    historyFilterControls
                    historyExportControls

                    if commerceInventoryStore.paymentNotices.isEmpty {
                        Text(L10n.Shell.Payment.noPaymentsYetThisSession.key)
                            .linkpointFont(.body)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                            .accessibilityIdentifier("balance_dialog_empty_notices")
                    } else if filteredNotices.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L10n.Shell.Payment.historyNoMatchingTransactions.key)
                                .linkpointFont(.body)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("balance_dialog_empty_filtered_notices")
                            Button(L10n.Shell.Payment.historyClearFilters.key) {
                                historyFilter = PaymentHistoryFilter()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("balance_dialog_clear_filters_button")
                        }
                        .padding(.vertical, 8)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(filteredNotices) { notice in
                                paymentNoticeRow(notice)
                            }
                        }
                        .accessibilityIdentifier("balance_dialog_notices_list")
                    }

                    if !embeddedInNavigationStack {
                        HStack {
                            Spacer()
                            Button(L10n.Common.close.key) { dismiss() }
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                                .frame(minHeight: 44)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle(AppLocalization.string(.paymentBalanceTitle, locale: locale))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !embeddedInNavigationStack {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.Common.close.key) { dismiss() }
                    }
                }
            }
            .sheet(item: $noticeTarget) { target in
                LindenPaymentView(target: target, onDismiss: { noticeTarget = nil })
            }
            .sheet(isPresented: $showingSpendGuardrails) {
                LindenSpendGuardrailsSettingsView()
            }
            .sheet(
                item: $presentedMarketplace,
                onDismiss: {
                    commerceInventoryStore.refreshAfterMarketplaceDismissal()
                },
                content: { sheetURL in
                    MarketplaceSafariSheetContainer(url: sheetURL.url)
                }
            )
        }

        private var historySummaryStrip: some View {
            let totals = filteredTotals
            return HStack(spacing: 8) {
                summaryMetricTile(
                    titleKey: L10n.Shell.Payment.historyTotalReceived.key,
                    value: "+L$ \(totals.receivedLinden)",
                    valueColor: Color.primary,
                    identifier: "balance_dialog_total_received"
                )
                summaryMetricTile(
                    titleKey: L10n.Shell.Payment.historyTotalPaid.key,
                    value: "-L$ \(totals.paidLinden)",
                    valueColor: Color.primary,
                    identifier: "balance_dialog_total_paid"
                )
                summaryMetricTile(
                    titleKey: L10n.Shell.Payment.historyTotalNet.key,
                    value: PaymentHistoryLogic.formatSignedNetLinden(totals.netLinden),
                    valueColor: totals.netLinden < 0 ? theme.scheme.error.color : Color.primary,
                    identifier: "balance_dialog_total_net"
                )
            }
            .accessibilityIdentifier("balance_dialog_summary_strip")
        }

        private func summaryMetricTile(
            titleKey: LocalizedStringKey,
            value: String,
            valueColor: Color,
            identifier: String
        ) -> some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(titleKey)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(value)
                    .linkpointFont(.subheadline)
                    .bold()
                    .foregroundStyle(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifier)
        }

        private var historyFilterControls: some View {
            VStack(alignment: .leading, spacing: 8) {
                // Bevel per-field adoption
                // (mirror cycle 1241): the
                // Linden payment history
                // search well takes the
                // s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on
                // the field control,
                // caption label outside
                // the overlay, per field
                // not to the entry body.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding, prompt,
                // identifier and
                // autocapitalisation /
                // autocorrection untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Payment.historySearchLabel.key,
                    text: $historyFilter.searchQuery,
                    prompt: L10n.Shell.Payment.historySearchPlaceholder.key,
                    accessibilityIdentifier: "balance_dialog_history_search",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(PaymentHistoryDirectionFilter.allCases) { chip in
                            directionFilterChip(chip)
                        }
                    }
                }
                .accessibilityIdentifier("balance_dialog_direction_chips")

                AccessibleInlineToggle(
                    title: L10n.Shell.Payment.historyFilterFailedOnly.localized(in: locale),
                    isOn: $historyFilter.failedOnly,
                    accessibilityLabel: L10n.Shell.Payment.historyFilterFailedOnly.localized(in: locale),
                    accessibilityIdentifier: "balance_dialog_failed_only_toggle"
                )
            }
        }

        @ViewBuilder
        private func directionFilterChip(_ chip: PaymentHistoryDirectionFilter) -> some View {
            let isSelected = historyFilter.direction == chip
            let titleKey = directionChipTitleKey(for: chip)
            if isSelected {
                Button {
                    historyFilter.direction = chip
                } label: {
                    Text(titleKey)
                        .linkpointFont(.subheadline)
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(minHeight: 44)
                .accessibilityAddTraits(.isSelected)
                .accessibilityIdentifier("balance_dialog_filter_\(chip.rawValue)")
            } else {
                Button {
                    historyFilter.direction = chip
                } label: {
                    Text(titleKey)
                        .linkpointFont(.subheadline)
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .frame(minHeight: 44)
                .accessibilityIdentifier("balance_dialog_filter_\(chip.rawValue)")
            }
        }

        private func directionChipTitleKey(for chip: PaymentHistoryDirectionFilter) -> LocalizedStringKey {
            switch chip {
            case .all:
                return L10n.Shell.Payment.historyFilterAll.key
            case .incoming:
                return L10n.Shell.Payment.historyFilterIncoming.key
            case .outgoing:
                return L10n.Shell.Payment.historyFilterOutgoing.key
            case .system:
                return L10n.Shell.Payment.historyFilterSystem.key
            }
        }

        private var historyExportControls: some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    ShareLink(
                        item: csvTransferable,
                        preview: SharePreview(PaymentHistoryCSVExporter.defaultFileName)
                    ) {
                        Label(L10n.Shell.Payment.historyExportCsv.key, systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 44)
                    .disabled(filteredNotices.isEmpty)
                    .accessibilityIdentifier("balance_dialog_export_csv_button")

                    Button {
                        let csv = PaymentHistoryCSVExporter.exportCSV(notices: filteredNotices)
                        #if canImport(UIKit)
                            UIPasteboard.general.string = csv
                        #endif
                        csvCopyFeedbackVisible = true
                    } label: {
                        Label(L10n.Shell.Payment.historyCopyCsv.key, systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 44)
                    .disabled(filteredNotices.isEmpty)
                    .accessibilityIdentifier("balance_dialog_copy_csv_button")
                }
                if csvCopyFeedbackVisible {
                    Text(L10n.Shell.Payment.historyCsvCopied.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("balance_dialog_csv_copied_feedback")
                }
            }
        }

        private func paymentNoticeRow(_ notice: PaymentNotice) -> some View {
            let signedAmount: String = {
                switch notice.direction {
                case .outgoing: return "-L$ \(notice.amount)"
                case .incoming: return "+L$ \(notice.amount)"
                case .system: return notice.amount > 0 ? "L$ \(notice.amount)" : "L$ —"
                }
            }()
            let statusLabel: String = {
                switch notice.status {
                case .sent: return AppLocalization.string(.paymentStatusSent, locale: locale)
                case .confirmed: return AppLocalization.string(.paymentStatusConfirmed, locale: locale)
                case .received: return AppLocalization.string(.paymentStatusReceived, locale: locale)
                case .failed: return AppLocalization.string(.paymentStatusFailed, locale: locale)
                }
            }()
            let timeText = Self.timeFormatter.string(
                from: Date(timeIntervalSince1970: TimeInterval(notice.timestampMs) / 1_000)
            )
            let row = VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(notice.targetName.isEmpty ? "—" : notice.targetName)
                        .linkpointFont(.body)
                        .bold()
                        .lineLimit(1)
                    Spacer()
                    Text(signedAmount)
                        .linkpointFont(.headline)
                        .foregroundStyle(notice.status == .failed ? theme.scheme.error.color : Color.primary)
                }
                HStack {
                    Text(paymentNoticeSummary(notice, statusLabel: statusLabel))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(timeText)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                let detail = notice.description.isEmpty ? notice.simulatorMessage : notice.description
                if !detail.isEmpty {
                    Text(detail)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .padding(12)
            .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
            .accessibilityElement(children: .combine)
            if let target = notice.paymentTarget {
                return AnyView(
                    Button { noticeTarget = target } label: { row }
                        .buttonStyle(.plain)
                        .accessibilityHint(L10n.Shell.Ui.opensPaymentSheetFor.formatted(in: locale, ["v1": "\(notice.targetName.isEmpty ? "this recipient" : notice.targetName)"]))
                        .accessibilityIdentifier("payment_notice_\(notice.id)")
                )
            }
            return AnyView(row)
        }

        private func paymentNoticeSummary(_ notice: PaymentNotice, statusLabel: String) -> String {
            let owner: String? = (!notice.isResident && !(notice.ownerName ?? "").isEmpty)
                ? notice.ownerName
                : nil
            let balance: String? = notice.balanceAfter.map { "\($0)" }
            switch (owner, balance) {
            case let (owner?, balance?):
                return AppLocalization.string(
                    .paymentNoticeSummaryStatusOwnerBalance,
                    locale: locale,
                    placeholders: ["status": statusLabel, "name": owner, "amount": balance]
                )
            case let (owner?, nil):
                return AppLocalization.string(
                    .paymentNoticeSummaryStatusOwner,
                    locale: locale,
                    placeholders: ["status": statusLabel, "name": owner]
                )
            case let (nil, balance?):
                return AppLocalization.string(
                    .paymentNoticeSummaryStatusBalance,
                    locale: locale,
                    placeholders: ["status": statusLabel, "amount": balance]
                )
            case (nil, nil):
                return AppLocalization.string(
                    .paymentNoticeSummaryStatusOnly,
                    locale: locale,
                    placeholders: ["status": statusLabel]
                )
            }
        }
    }
#endif

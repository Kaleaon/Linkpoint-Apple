import Foundation

// MARK: - Cockpit drag-and-drop + Pencil hover, iOS

// (mirror cycle 702)
//
// Android PR #1252 (merge a4fee3c8) added cross-pane
// drag-and-drop between Inventory, World, and Chat in the
// adaptive split cockpit, plus a stylus hover reticle and
// primary side-button context menu. The newest Android
// delta since cycle 701 (084bb47d..879a2f03) is the PR
// #1554 localization sweep plus wall-clock test removal —
// iOS already carries its catalog ratchet, so this cycle
// lands the queued #1252 remainder instead.
//
// iOS parameters, never an Android/macOS copy:
// - Touch, single-window: drag sources exist only in the
//   regular-width (iPad) split cockpit. Compact/phone and
//   standalone inventory keep tap, long-press, and modal
//   sheet workflows unchanged (Android's
//   LocalCockpitDragEnabled gate, translated).
// - Apple Pencil hover is the stylus analogue (iPadOS
//   hover, no eraser tool type); the squeeze / double-tap
//   is the primary-button analogue. VoiceOver exploration
//   always wins over hover targeting, as TalkBack did.
// - Safe areas and lifecycle stay with the host: this
//   policy decides only enablement, routing, permission
//   gates, and hover throttling. A pending chat drop is
//   cleared on disconnect/logout/account switch, never
//   carried across sessions.

/// Cross-pane drag enablement, drop routing, and Pencil
/// hover contract for the split cockpit.
enum CockpitDragDropPolicy {
    /// Minimum hover interval, milliseconds (<= 30 Hz).
    static let hoverMinIntervalMs: Double = 34
    /// Minimum hover movement, points, to re-target.
    static let hoverMinDeltaPoints: Double = 3

    // MARK: - Drag source enablement

    /// A row may start a cross-pane drag only inside the
    /// split cockpit, outside multi-select, and while no
    /// inventory operation is busy.
    static func dragEnabled(
        inSplitCockpit: Bool,
        isMultiSelectMode: Bool,
        busy: Bool
    ) -> Bool {
        inSplitCockpit && !isMultiSelectMode && !busy
    }

    // MARK: - Payload

    /// Typed inventory drag payload: item identity, asset
    /// kind, and display name travel together; a blank
    /// name or empty identity never starts a drag.
    struct Payload: Equatable, Codable {
        let itemId: String
        let assetKind: AssetKind
        let name: String
        /// Owner permissions captured at drag start
        /// (cycle 704): the chat host routes share drops
        /// from the payload alone, never re-guessing
        /// transfer/copy from the asset kind. Default
        /// false, so an older payload can never share.
        var canTransfer = false
        var isCopyable = false

        var isValid: Bool {
            !itemId.isEmpty
                && !name.trimmingCharacters(
                    in: .whitespacesAndNewlines
                ).isEmpty
        }
    }

    enum AssetKind: String, Equatable, Codable {
        case object
        case texture
        case wearable
        case landmark
        case other
    }

    /// SL asset type to drag kind: texture 0, landmark 3,
    /// clothing 5 and body part 13 wear, object 6 rezes.
    /// Everything else stays other and never guesses a
    /// world or chat verb.
    static func assetKind(forAssetType assetType: Int) -> AssetKind {
        switch assetType {
        case 0:
            return .texture
        case 3:
            return .landmark
        case 5, 13:
            return .wearable
        case 6:
            return .object
        default:
            return .other
        }
    }

    // MARK: - Drop routing

    /// RLVa restrictions that can block a drop action.
    struct Restrictions: Equatable {
        var rezBlocked = false
        var editBlocked = false
        var addOutfitBlocked = false
        var addAttachBlocked = false
        var shareBlocked = false
    }

    /// Live RLVa state as drop restrictions (session
    /// 1439). A disabled store is allow-all: every store
    /// query already guards on `enabled`, so hosts pass
    /// the store unconditionally and never branch on it.
    static func restrictions(
        fromRlvaStore store: RlvaRestrictionStore
    ) -> Restrictions {
        Restrictions(
            rezBlocked: store.isRestricted("rez"),
            editBlocked: store.isRestricted("edit"),
            addOutfitBlocked: !store.canAddOutfit(),
            addAttachBlocked: store.isRestricted("addattach"),
            shareBlocked: store.isRestricted("share")
        )
    }

    enum WorldDropAction: Equatable {
        case rez
        case applyTexture
        case wear
        case rejected
    }

    /// World viewport drop: objects rez, textures apply
    /// only to modifiable prims, wearables wear. RLVa
    /// blocks each verb independently; anything else is
    /// rejected, never guessed.
    static func worldDropAction(
        payload: Payload,
        restrictions: Restrictions,
        targetCanModify: Bool
    ) -> WorldDropAction {
        guard payload.isValid else { return .rejected }
        switch payload.assetKind {
        case .object:
            return restrictions.rezBlocked ? .rejected : .rez
        case .texture:
            guard targetCanModify, !restrictions.editBlocked
            else { return .rejected }
            return .applyTexture
        case .wearable:
            if restrictions.addOutfitBlocked || restrictions.addAttachBlocked {
                return .rejected
            }
            return .wear
        case .landmark, .other:
            return .rejected
        }
    }

    enum ChatDropAction: Equatable {
        case insertLandmarkLink
        case confirmShare
        case rejected
    }

    /// Chat drop: landmarks insert their SLURL into the
    /// draft; transferable items dropped on an active IM
    /// thread confirm before sharing. No-copy items and
    /// RLVa share blocks never share; a drop with no
    /// active thread has nowhere to go.
    static func chatDropAction(
        payload: Payload,
        restrictions: Restrictions,
        hasActiveThread: Bool,
        canTransfer: Bool,
        isCopyable: Bool
    ) -> ChatDropAction {
        guard payload.isValid, hasActiveThread else {
            return .rejected
        }
        if payload.assetKind == .landmark {
            return .insertLandmarkLink
        }
        guard canTransfer, isCopyable, !restrictions.shareBlocked else {
            return .rejected
        }
        return .confirmShare
    }

    /// Chat routing from the payload's own captured
    /// permissions (cycle 704 host form).
    static func chatDropAction(
        payload: Payload,
        restrictions: Restrictions,
        hasActiveThread: Bool
    ) -> ChatDropAction {
        chatDropAction(
            payload: payload,
            restrictions: restrictions,
            hasActiveThread: hasActiveThread,
            canTransfer: payload.canTransfer,
            isCopyable: payload.isCopyable
        )
    }

    /// Shared drop/confirm feedback when RLVa
    /// forbids inventory sharing (mirror cycle
    /// 706, Android RLVA_SHARE_RESTRICTED_REASON).
    static let rlvaShareRestrictedReason =
        "Inventory sharing is restricted by RLVa."

    /// Reason a confirmed chat-drop share must not
    /// send under the live restrictions, or nil
    /// when it may send. Consulted again at
    /// confirm time, so a `share` restriction
    /// arriving while the confirm alert was up
    /// blocks the send with the same reason the
    /// drop evaluation would have shown; a
    /// disabled RLVa store maps to allow-all in
    /// `restrictions(fromRlvaStore:)`, so it
    /// never blocks here.
    static func confirmShareBlockedReason(
        restrictions: Restrictions
    ) -> String? {
        restrictions.shareBlocked
            ? rlvaShareRestrictedReason
            : nil
    }

    /// A pending chat drop survives only within its
    /// session: disconnect, logout, and account switch
    /// all clear it.
    static func pendingDropSurvives(
        disconnected: Bool,
        loggedOut: Bool,
        accountSwitched: Bool
    ) -> Bool {
        !disconnected && !loggedOut && !accountSwitched
    }

    // MARK: - Pencil hover + primary action

    /// Hover re-targeting is throttled to <= 30 Hz and
    /// ignores sub-3pt jitter. VoiceOver exploration
    /// suppresses hover targeting entirely.
    static func shouldRetargetHover(
        voiceOverExploring: Bool,
        elapsedMs: Double,
        deltaPoints: Double,
        hasTarget: Bool
    ) -> Bool {
        guard !voiceOverExploring else { return false }
        guard hasTarget else { return true }
        return elapsedMs >= hoverMinIntervalMs
            && deltaPoints >= hoverMinDeltaPoints
    }

    /// The Pencil primary action (squeeze / double-tap)
    /// opens the context menu on its rising edge only,
    /// and swallows the gesture: no camera orbit, no
    /// tap-to-click.
    static func primaryActionOpensContextMenu(
        wasPressed: Bool,
        isPressed: Bool
    ) -> Bool {
        isPressed && !wasPressed
    }
}

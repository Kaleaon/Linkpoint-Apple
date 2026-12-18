// Linkpoint for iOS — inventory shopping tools: pure logic (mirror cycle 342).
//
// The Android `InventoryShoppingToolsUi.kt` (a60b1d1c, blob e9572564…,
// 608 lines) + the Quick Unpacker in `ViewerHost.kt` (same commit) +
// the `InventoryActionLogic.kt` texture decision (blob 0f92479c…),
// translated to iOS parameters. This file holds ONLY the pure,
// testable half: progress state + step strings, the rezzed-object
// matcher, the notecard editor rules, and the RGBA row flip. The
// SwiftUI views live in InventoryShoppingToolsViews.swift; the
// bridge verbs live in the SessionBridge.swift.patch.
//
// iOS parameters (translation, never an Android copy):
// - Android's `UnpackProgressState` (ViewerHost MutableStateFlow)
//   is a value-type enum here, published by SessionBridge as
//   `@Published var unpackProgress`.
// - Android's `detectTransformGestures` pinch/pan becomes
//   MagnificationGesture + DragGesture in the view; the clamp
//   rules (zoom 1…4, pan ±360, pan reset at ≤1.01) are verbatim.
// - Android's `textureDataToImageBitmap` (bottom-up RGBA8 ->
//   Android Bitmap) becomes `uprightRGBA8` (bottom-up RGBA8 ->
//   top-up RGBA8 Data); the CGImage is built in the view.
// - Android's 48dp minimum touch target is the iOS 44pt minimum.
//
// HONEST LINES — what is NOT live yet (see LANDING-NOTE.md §6):
// - D342.1 (CLOSED): the seven unpack session verbs landed in
//   linkpoint-base (4fa5741c) and `SessionBridge` wires all seven
//   callbacks into `CommerceInventoryStore`, which computes
//   `supportsQuickUnpack` dynamically from their presence. Unwired
//   stores (tests and previews) still report the honest pending
//   error through this same state machine — no fake success,
//   no silent no-op.
// - D342.2 The rezzed-object name match is unavailable on iOS:
//   base SimObject has no owner id (BF-86-2) and no
//   objectProperties flow, so `firstRezzedCandidate` matches on
//   name only when the caller supplies one (nil today) and
//   otherwise takes Android's own fallback — the first new
//   non-avatar root object.
// - D342.3 No J2K texture fetch source exists on iOS
//   (SharedTextureStreamer TextureFetchSource pending): the
//   texture preview dialog loads through a caller-supplied
//   loader closure and shows its error state until one lands.
// - D342.4 Notecard save needs the base verbs in D342.1; the
//   editor's save path reports the same honest pending error.
//   The Edit path CAN load existing text today via the existing
//   bridge.fetchNotecardText (ViewerAsset cap).
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. Verified by vectors.py
// swift_balance only, plus the XCTest goldens in
// InventoryShoppingToolsTests.swift cross-checked against the
// independent Python re-implementation /tmp/c342-ios-shopping-vectors.py
// (49/49 PASS). Do not present a Linux-side check as an Apple build.

import Foundation

// MARK: - Unpack progress state (Android ViewerHost.UnpackProgressState, verbatim)

/// Progress state for the Inventory boxed-object Quick Unpacker
/// flow. Idle hides the banner; every other state shows it with
/// the Android title/detail strings, verbatim.
enum UnpackProgressState: Equatable {
    case idle
    case working(itemName: String, stepLabel: String)
    case done(itemName: String, summary: String)
    /// Cycle 463 (#117B): copy confirmation timed out; the
    /// temporary rezzed box is kept in-world (boxLocalId kept
    /// for manual cleanup) so no-copy items are not lost.
    case unconfirmed(itemName: String, reason: String, boxLocalId: Int64)
    case error(itemName: String, reason: String)

    var title: String {
        switch self {
        case .idle: return ""
        case .working(let name, _): return "Unpacking \(name)"
        case .done(let name, _): return "Unpacked \(name)"
        case .unconfirmed: return "Copy unconfirmed — box kept in-world"
        case .error(let name, _): return "Could not unpack \(name)"
        }
    }

    var detail: String {
        switch self {
        case .idle: return ""
        case .working(_, let step): return step
        case .done(_, let summary): return summary
        case .unconfirmed(_, let reason, _): return reason
        case .error(_, let reason): return reason
        }
    }
}

/// The unpack step labels + result strings from
/// `ViewerHost.unpackBoxItem`, verbatim (including the ellipsis
/// character and the touch-to-unpack hint).
enum UnpackStepLabels {
    static let rezzing = "Rezzing box in front of avatar…"
    static let reading = "Reading contents inside box…"
    static func copying(_ count: Int) -> String {
        "Creating folder & copying \(count) items…"
    }

    static let cleaningUp = "Cleaning up temporary box…"
    static func doneSummary(copied: Int, boxName: String) -> String {
        "Copied \(copied) item\(copied == 1 ? "" : "s") into \"\(boxName)\"."
    }

    static let notConnected = "Not connected to a region."
    static let boxDidNotRez =
        "Box did not rez here. Check that this parcel allows building/rezzing, or move to a sandbox."
    static func noCopyableItems(boxName: String) -> String {
        "No copyable items were found inside \"\(boxName)\" (it may use a touch-to-unpack script — try wearing or touching it in-world)."
    }

    /// D342.1: the live flow cannot run until base lands the
    /// unpack verbs; this is the error the staged bridge reports
    /// through the same state machine — honest, never silent.
    static let baseVerbsPending =
        "Quick Unpacker needs the base task-inventory verbs (rez / task inventory / copy) — not yet available on iOS."
    static let notecardSavePending =
        "Notecard saving needs the base UpdateNotecardAgentInventory verbs — not yet available on iOS."
}

// MARK: - Rezzed-object matcher (Android unpackBoxItem poll loop, verbatim shape)

/// The fields the unpack matcher needs from one scene object.
/// D342.2: `name` is nil on iOS today (no objectProperties flow
/// in base) and there is no owner id (BF-86-2); the matcher then
/// takes Android's own fallback — the first new non-avatar root.
struct RezzedObjectCandidate: Equatable {
    let localId: Int64
    let parentId: Int64
    let isAvatar: Bool
    /// Object name when the caller can supply one; nil on iOS today.
    let name: String?
}

/// Android's rezzed-box match: among objects whose localId was
/// NOT in the pre-rez snapshot, that are not avatars, and whose
/// parentId is 0 (a linkset root), prefer one whose name equals
/// the box name (case-insensitive) — else the first candidate.
/// Returns nil when no new root object appeared (the "box did
/// not rez" error path).
func firstRezzedCandidate(
    beforeLocalIds: Set<Int64>,
    objects: [RezzedObjectCandidate],
    boxName: String
) -> RezzedObjectCandidate? {
    let candidates = objects.filter {
        !beforeLocalIds.contains($0.localId) && !$0.isAvatar && $0.parentId == 0
    }
    if let named = candidates.first(where: {
        $0.name?.localizedCaseInsensitiveCompare(boxName) == .orderedSame
    }) {
        return named
    }
    return candidates.first
}

// MARK: - Notecard editor mode + rules (Android NotecardEditMode / NotecardEditorDialog)

/// Mode for the notecard editor: creating a brand-new notecard
/// or editing an existing one. Identifiable so a SwiftUI
/// `.sheet(item:)` can present it.
enum NotecardEditMode: Identifiable {
    case create(folderId: UUID)
    case edit(
        item: InventoryItemInfo,
        initialText: String,
        editContext: NotecardEmbeddedItemsPolicy.EditContext? = nil
    )

    var id: String {
        switch self {
        case .create(let folderId): return "create-\(folderId.uuidString)"
        case .edit(let item, _, _): return "edit-\(item.id.uuidString)"
        }
    }

    var isCreate: Bool {
        if case .create = self { return true }
        return false
    }

    var initialBody: String {
        switch self {
        case .create: return ""
        case .edit(_, let text, _): return text
        }
    }

    var defaultTitle: String {
        switch self {
        case .create: return "New Notecard"
        case .edit(let item, _, _): return item.name
        }
    }

    var editContext: NotecardEmbeddedItemsPolicy.EditContext? {
        switch self {
        case .create: return nil
        case .edit(_, _, let context): return context
        }
    }

    var canOwnerModify: Bool {
        switch self {
        case .create: return true
        case .edit(let item, _, _): return item.canOwnerModify
        }
    }

    var draftKey: NotecardDraftKey {
        switch self {
        case .create(let folderId): return .create(folderId: folderId)
        case .edit(let item, _, _): return .edit(itemId: item.id)
        }
    }
}

/// The editor's pure rules, verbatim from Android:
/// byte count is UTF-8; dirty is "create, or body changed";
/// save needs a non-blank title when creating, no save in flight,
/// modify permission when editing, a connected active session,
/// and a serialized payload within Second Life's notecard size limit.
enum NotecardEditorRules {
    /// Second Life maximum UTF-8 byte length for a notecard payload
    /// (`MAX_NOTECARD_TEXT_LENGTH` = 65,536; Android
    /// `NotecardParser.MAX_NOTECARD_BODY_BYTES`, mirror cycle 724).
    static let maxBodyBytes = 65_536

    static func byteCount(_ body: String) -> Int {
        body.utf8.count
    }

    /// True when the raw body exceeds `maxBodyBytes` UTF-8 bytes —
    /// Android's `isOverLimit`, which blocks the save and turns
    /// the size counter into an error.
    static func isOverLimit(_ body: String) -> Bool {
        byteCount(body) > maxBodyBytes
    }

    /// How many UTF-8 bytes the raw body is past `maxBodyBytes`
    /// (0 when within the limit) — the overage Android names in
    /// its too-large notice.
    static func overLimitBy(_ body: String) -> Int {
        max(0, byteCount(body) - maxBodyBytes)
    }

    /// Exact byte length of the serialized `Linden text version 2` payload
    /// produced by `NotecardParser.encodeLindenNotecard(_:embeddedItemsBlock:)`,
    /// including headers, `embeddedItemsBlock` (or empty `count 0` block),
    /// `Text length`, body UTF-8 bytes, and closing delimiter.
    static func serializedByteCount(
        _ body: String,
        embeddedItemsBlock: [UInt8]? = nil
    ) -> Int {
        NotecardParser.encodeLindenNotecard(
            body,
            embeddedItemsBlock: embeddedItemsBlock
        ).count
    }

    /// True when the full serialized Linden text payload exceeds `maxBodyBytes`
    /// (65,536 bytes).
    static func isSerializedPayloadOverLimit(
        _ body: String,
        embeddedItemsBlock: [UInt8]? = nil
    ) -> Bool {
        serializedByteCount(body, embeddedItemsBlock: embeddedItemsBlock) > maxBodyBytes
    }

    /// How many bytes the full serialized Linden text payload exceeds
    /// `maxBodyBytes` (0 when within the 65,536-byte limit).
    static func serializedPayloadOverLimitBy(
        _ body: String,
        embeddedItemsBlock: [UInt8]? = nil
    ) -> Int {
        max(0, serializedByteCount(body, embeddedItemsBlock: embeddedItemsBlock) - maxBodyBytes)
    }

    static func isDirty(
        isCreate: Bool,
        body: String,
        initialBody: String,
        attachmentsModified: Bool = false
    ) -> Bool {
        isCreate || body != initialBody || attachmentsModified
    }

    static func canSave(
        isCreate: Bool, title: String, saving: Bool, body: String
    ) -> Bool {
        !saving
            && (!isCreate
                || !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            && !isOverLimit(body)
    }

    /// Full save guard enforcing `canOwnerModify` in edit mode, the 65,536-byte
    /// serialized payload limit (including `embeddedItemsBlock`), and
    /// `SimulatorConnectionGatePolicy` on `Surface.notecardEditor`.
    static func canSave(
        isCreate: Bool,
        title: String,
        saving: Bool,
        body: String,
        embeddedItemsBlock: [UInt8]?,
        canOwnerModify: Bool = true,
        connectionState: SimulatorConnectionGatePolicy.ConnectionState = .connected,
        scene: SimulatorConnectionGatePolicy.SceneActivity = .active
    ) -> Bool {
        guard !saving else { return false }
        if isCreate {
            guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return false
            }
        } else {
            guard canOwnerModify else { return false }
        }
        guard !isSerializedPayloadOverLimit(
            body,
            embeddedItemsBlock: embeddedItemsBlock
        ) else {
            return false
        }
        return SimulatorConnectionGatePolicy.isEnabled(
            surface: .notecardEditor,
            kind: .simulatorMutating,
            state: connectionState,
            scene: scene
        )
    }

    /// `ViewerSession.createNotecardAsync` title cleaning: trim,
    /// blank becomes "New Note", cap 63 characters.
    static func cleanedNewTitle(_ name: String) -> String {
        String((name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "New Note"
                : name.trimmingCharacters(in: .whitespacesAndNewlines)).prefix(63))
    }

    /// Whether the notecard reader may expose text selection/copying.
    static func canCopyText(canOwnerCopy: Bool) -> Bool {
        canOwnerCopy
    }

    /// Whether the notecard reader may expose Edit and transition into
    /// `NotecardEditorView`. Requires the fetch to have finished without
    /// error, notecard editing to be supported by the store, and owner
    /// modify permission on the item.
    static func canOpenEditorFromReader(
        loading: Bool,
        error: String?,
        supportsNotecardEditing: Bool,
        canOwnerModify: Bool = true
    ) -> Bool {
        !loading && error == nil && supportsNotecardEditing && canOwnerModify
    }

    /// Whether cancelling `NotecardEditorView` should prompt for
    /// confirmation before discarding unsaved draft changes.
    static func shouldConfirmDiscard(
        isCreate: Bool,
        body: String,
        initialBody: String,
        attachmentsModified: Bool = false
    ) -> Bool {
        isDirty(
            isCreate: isCreate,
            body: body,
            initialBody: initialBody,
            attachmentsModified: attachmentsModified
        )
    }

    /// Whether interactive swipe-down dismissal should be blocked in
    /// `NotecardEditorView` to protect unsaved changes or an active save.
    static func shouldPreventInteractiveDismiss(
        isCreate: Bool,
        body: String,
        initialBody: String,
        saving: Bool,
        attachmentsModified: Bool = false
    ) -> Bool {
        saving || isDirty(
            isCreate: isCreate,
            body: body,
            initialBody: initialBody,
            attachmentsModified: attachmentsModified
        )
    }
}

// MARK: - Texture pixel conversion (Android textureDataToImageBitmap, minus Bitmap)

/// Flips one bottom-up RGBA8 mip level 0 into upright (top-up)
/// RGBA8 bytes. Android flips into an ARGB_8888 Bitmap; iOS
/// flips into Data and the view builds the CGImage from it.
/// Returns nil when the dimensions are non-positive or the
/// buffer is short — the "Texture image buffer was empty" path.
enum TexturePixelConversion {
    static func uprightRGBA8(_ bottomUp: Data, width: Int, height: Int) -> Data? {
        guard width > 0, height > 0, bottomUp.count >= width * height * 4 else { return nil }
        var out = Data(count: width * height * 4)
        let rowBytes = width * 4
        for y in 0 ..< height {
            // TextureData stores row 0 at the bottom (SL v = 0);
            // flip vertically for display.
            let srcRow = height - 1 - y
            let src = bottomUp[(srcRow * rowBytes) ..< (srcRow * rowBytes + rowBytes)]
            out.replaceSubrange((y * rowBytes) ..< (y * rowBytes + rowBytes), with: src)
        }
        return out
    }

    /// The dimensions line under the preview, verbatim.
    static func infoLine(width: Int, height: Int, hasAlpha: Bool) -> String {
        "\(width) × \(height)px · \(hasAlpha ? "RGBA (alpha)" : "RGB opaque")"
    }

    /// Zoom/pan clamp rules from the Android gesture handler:
    /// zoom 1…4; pan resets at zoom ≤ 1.01, otherwise ±360.
    static func clampedZoom(_ zoom: CGFloat) -> CGFloat {
        min(max(zoom, 1), 4)
    }

    static func clampedPan(zoom: CGFloat, pan: CGSize, change: CGSize) -> CGSize {
        guard zoom > 1.01 else { return .zero }
        return CGSize(
            width: min(max(pan.width + change.width, -360), 360),
            height: min(max(pan.height + change.height, -360), 360)
        )
    }
}

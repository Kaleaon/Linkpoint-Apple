// Linkpoint for iOS — wearable save slot-switch guard
// (mirror cycle 696).
//
// Swift translation of the genuine user-facing delta in Android
// PR #1498 (merge 3269301e, in 59cccf90..30631c3d):
// OutfitsAppearanceScreen AppearanceEditorTab now (1) disables
// wearable slot chips and layer chips while a wearable save or
// appearance sync is in flight, and (2) snapshots slot, item id,
// display name, and visual params at save / save-as-copy tap
// time, so the async completion applies to the wearable that
// was actually saved even if selection state moved meanwhile.
// Android's test-injection override parameters are test seams,
// not behaviour, and are deliberately not copied.
//
// iOS parameters: Swift/SwiftUI, touch, single-window phone/
// tablet, safe areas owned by shell, strict lifecycle. Pure
// value-type policy: no SwiftUI/UIKit/network. The shell owns
// the editor view, the save request, and chip enablement; this
// policy owns only the switch lock and the save snapshot.
// No Xcode here — UNVERIFIED-ON-APPLE.

import Foundation

enum WearableSaveOperation: Equatable {
    case saveInPlace
    case saveAsCopy
}

/// Everything an async wearable save needs, captured at tap
/// time. Value semantics: mutating the editor's live params or
/// selection after capture cannot leak into the in-flight save.
struct WearableSaveSnapshot: Equatable {
    let generation: Int
    let operation: WearableSaveOperation
    let slot: Int
    let itemID: String?
    let displayName: String
    let visualParams: [UInt8]
}

/// Switch lock + in-flight save ownership for the wearable
/// editor. One save at a time; slot and layer switching are
/// refused while a save or an appearance sync is active.
struct WearableSaveSwitchGuard: Equatable {
    private(set) var inFlight: WearableSaveSnapshot?
    private(set) var syncActive = false
    private var nextGeneration = 1

    var isSaving: Bool { inFlight != nil }

    /// Slot chips: enabled only when idle and not syncing
    /// (Android `enabled = !savingWearable && !isSyncActive`).
    var canSwitchSlot: Bool { !isSaving && !syncActive }

    /// Layer chips share the slot lock; picking a different
    /// layer of the same slot mid-save is the same hazard.
    var canSwitchLayer: Bool { canSwitchSlot }

    mutating func setSyncActive(_ active: Bool) {
        // Sync state never cancels an in-flight save; it only
        // holds the switch lock until it clears.
        syncActive = active
    }

    /// Capture the save snapshot at tap time. Returns nil when
    /// a save is already in flight — a second tap coalesces
    /// onto the first instead of racing it.
    mutating func beginSave(
        operation: WearableSaveOperation,
        slot: Int,
        itemID: String?,
        displayName: String,
        visualParams: [UInt8]
    ) -> WearableSaveSnapshot? {
        guard inFlight == nil else { return nil }
        let snapshot = WearableSaveSnapshot(
            generation: nextGeneration,
            operation: operation,
            slot: slot,
            itemID: itemID,
            displayName: displayName,
            visualParams: visualParams
        )
        nextGeneration += 1
        inFlight = snapshot
        return snapshot
    }

    /// Complete the in-flight save. The returned snapshot is
    /// the one captured at tap time — completion bookkeeping
    /// (draft saved-marking, layer reselection, status text)
    /// must use its slot/item/name, never the editor's current
    /// selection. A stale generation (an older save finishing
    /// after a newer one began) is ignored and returns nil.
    mutating func finishSave(generation: Int) -> WearableSaveSnapshot? {
        guard let snapshot = inFlight,
              snapshot.generation == generation else { return nil }
        inFlight = nil
        return snapshot
    }

    /// Status text names the saved wearable from the snapshot,
    /// so it stays truthful if the editor moved on.
    static func savedStatusText(for snapshot: WearableSaveSnapshot) -> String {
        "Saved \(snapshot.displayName)"
    }
}

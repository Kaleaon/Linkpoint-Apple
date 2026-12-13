// Mirror cycle 531 (iOS): Android PR #379 merge
// 531c9dc7b5ddd32c2fed8878e4bec0d04b475a08 "Unify shape
// editor state, wearable load safety, and reactive PBR
// BoM layers" (15 files +1069/-298, head 6a5890a4).
// Semantics mirrored: one editor state for all shape/
// appearance editors, explicit wearable load lifecycle
// (failed fetch never falls back to a default wearable;
// in-place Save blocked, Save-As-Copy stays enabled,
// Retry offered), sex-filtered sliders keyed by
// (slot, category, query, isMale), Hover (id 11001,
// index 248) live preview that unrelated edits do not
// clobber, dirty clears only on authoritative sync
// success, structural/material completion revisions so
// the BoM card recomposes on attachment/PBR changes
// (not pure motion), glTF BASE_COLOR + override aware
// hidden classic slots, per-item stacked-layer take-off.
//
// Credited iOS coverage, reused not duplicated:
// BodyShapeEditorPolicy + ShapeSliderCatalog (cycle
// 487), WearableCodecPolicy CanonicalWearable +
// WearableSliderSpec (cycle 530), HoverHeightSyncPolicy.
// Sex tags are not on ShapeSliderSpec yet: they arrive
// as input (base avatar_lad table, U-67), never invented
// from slider IDs here.
//
// iOS PARAMETERS (translation, never Android copy):
// pure value-type policy for the single-window touch
// shell; the host owns the 44pt sheet, safe areas,
// scene-region banner + Retry, and lifecycle (background
// sync continues, foreground re-reads revisions).
// UNVERIFIED-ON-APPLE: no Xcode; Appetize owed G-531-2,
// live wiring G-531-1. Base untouched (U-67).
//
// Android defects recorded, NOT copied:
//  - onWearableLoaded rebases baselineParams even while
//    dirty, moving the Revert target under unsaved
//    edits; here baseline moves only when clean.
//  - onWearableLoadFailed deletes the saved wearable,
//    losing last-known-good; here saved/draft survive,
//    only the load state changes.
//  - onWearableSaved rebases the global baseline to
//    current params, absorbing other slots' unsaved
//    edits; here only the saved slot clears, baseline
//    moves only when nothing remains dirty.
//  - isMale reads unhydrated default params (female),
//    flashing the wrong caption/filter; here nil until
//    hydrated.
//  - Some SceneStore paths bump structuralRevision
//    unconditionally; here bumps are change-only.
//  - CapabilityAssetCache writes _completionRevision
//    non-atomically after incrementAndGet, so racing
//    completions can move the revision backwards; here
//    the counter is monotonic-max.
//  - BoM resolver falls through from a present override
//    with no BASE_COLOR texture to the material texture,
//    mixing two sources; here a present override wins.
//  - Worn-chip dedupe covers only the inventory loop,
//    so live layers can duplicate an item; here dedupe
//    is by itemId across both sources.
//  - applyShapePreviewToScene sends empty texture-entry
//    bytes and version 1 defaults when no previous
//    appearance exists; here preview is refused without
//    a previous appearance to preserve.
//  - Hover bytes 127 and 128 both map to 0 (dead zone);
//    kept as landed wire semantics, pinned by test.

import Foundation

/// Sex applicability of one slider (avatar_lad `sex`).
enum SliderSex: Equatable {
    case unisex
    case male
    case female

    func matches(isMale: Bool) -> Bool {
        switch self {
        case .unisex: return true
        case .male: return isMale
        case .female: return !isMale
        }
    }
}

/// WearableSliderSpec plus its sex tag (base-supplied).
struct SexTaggedSlider: Equatable {
    var wearable: WearableSliderSpec
    var sex: SliderSex = .unisex
    var spec: ShapeSliderSpec { wearable.spec }
}

/// Explicit wearable fetch lifecycle. There is no
/// default-wearable fallback case by design.
enum WearableLoadState: Equatable {
    case loading
    case loaded(CanonicalWearable)
    case loadFailed(reason: String?)
}

/// Authoritative grid-sync progress (AppearanceSyncState).
enum ShapeSyncState: Equatable {
    case idle
    case uploading
    case baking
    case succeeded
    case failed(message: String?)
}

struct PreviewHover: Equatable {
    var x: Double = 0
    var y: Double = 0
    var z: Double = 0
}

/// One worn wearable chip; take-off targets itemId so
/// stacked layers of one slot remove individually.
struct WornWearableEntry: Equatable {
    var itemId: String
    var slotCode: Int?
    var slotLabel: String
    var itemName: String
}

/// Monotonic revision for structural/material changes.
/// Change-only bumps; never moves backwards.
struct RevisionCounter: Equatable {
    private(set) var value: Int64 = 0

    mutating func bumpIfChanged(_ changed: Bool) {
        if changed { value += 1 }
    }

    /// Completion events may race; keep the maximum.
    mutating func observeCompletion(_ counter: Int64) {
        value = max(value, counter)
    }
}

enum UnifiedShapeEditorPolicy {
    static let idxMale = 55 // id 80, ShapeSliderCatalog
    static let idxHover = 248 // id 11001
    static let paramIdHover = 11001
    static let shapeTypeCode = 0

    // MARK: Sex filtering + hover preview

    /// Male when the Gender byte weight is >= 0.5
    /// (byte >= 128). Short params read as female,
    /// matching Android wireWeight default 0.
    static func isMaleAvatar(params: [UInt8]) -> Bool {
        guard params.indices.contains(idxMale) else {
            return false
        }
        return Double(params[idxMale]) / 255.0 >= 0.5
    }

    static func filterForSex(
        _ sliders: [SexTaggedSlider], isMale: Bool
    ) -> [SexTaggedSlider] {
        sliders.filter { $0.sex.matches(isMale: isMale) }
    }

    /// Visible sliders keyed by (slot, category, query,
    /// isMale): a non-empty query searches the whole
    /// slot; Shape browses by category; other slots show
    /// all their sliders. Slot is always in the key, so
    /// returning to Shape never serves a stale list.
    static func visibleSliders(
        slotCode: Int, category: String, query: String,
        isMale: Bool, in sliders: [SexTaggedSlider]
    ) -> [SexTaggedSlider] {
        let slotSliders = filterForSex(
            sliders.filter {
                $0.wearable.wearableTypeCode == slotCode
            }, isMale: isMale
        )
        let trimmed = query.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if !trimmed.isEmpty {
            return slotSliders.filter {
                $0.spec.label.range(
                    of: trimmed, options: .caseInsensitive
                )
                    != nil
                    || $0.spec.category.range(
                        of: trimmed, options: .caseInsensitive
                    )
                    != nil
            }
        }
        if slotCode == shapeTypeCode {
            return slotSliders.filter {
                $0.spec.category == category
            }
        }
        return slotSliders
    }

    /// Grouped form, categories in first-appearance
    /// order; same matching rules as visibleSliders.
    static func visibleGroupedSliders(
        slotCode: Int, category: String, query: String,
        isMale: Bool, in sliders: [SexTaggedSlider]
    ) -> [(category: String, sliders: [SexTaggedSlider])] {
        let visible = visibleSliders(
            slotCode: slotCode, category: category,
            query: query, isMale: isMale, in: sliders
        )
        var order: [String] = []
        var groups: [String: [SexTaggedSlider]] = [:]
        for slider in visible {
            if groups[slider.spec.category] == nil {
                order.append(slider.spec.category)
            }
            groups[slider.spec.category, default: []]
                .append(slider)
        }
        return order.map {
            (category: $0, sliders: groups[$0] ?? [])
        }
    }

    /// Hover Z in meters, range -2...+2, neutral bytes
    /// 127/128 map to exactly 0 (landed semantics).
    static func hoverHeightZ(params: [UInt8]) -> Double {
        guard params.indices.contains(idxHover) else {
            return 0
        }
        let raw = params[idxHover]
        if raw == 127 || raw == 128 { return 0 }
        let z = -2.0 + Double(raw) / 255.0 * 4.0
        return min(max(z, -2.0), 2.0)
    }

    /// Editing Hover (or reset/revert, edited == nil)
    /// recomputes Z; any other slider preserves hover.
    static func resolvePreviewHover(
        edited: ShapeSliderSpec?, params: [UInt8],
        previous: PreviewHover
    ) -> PreviewHover {
        if let edited = edited,
           edited.paramIndex != idxHover,
           edited.id != paramIdHover {
            return previous
        }
        return PreviewHover(
            x: previous.x, y: previous.y,
            z: hoverHeightZ(params: params)
        )
    }

    /// Preview may only ride on a previous appearance
    /// (texture entry + versions preserved by host).
    static func canApplyPreview(
        hasPreviousAppearance: Bool
    ) -> Bool {
        hasPreviousAppearance
    }

    // MARK: Save gating

    /// In-place Save needs a successfully loaded wearable
    /// plus dirty/modify/cap and no save/sync in flight.
    static func canSaveInPlace(
        loadState: WearableLoadState?, slotDirty: Bool,
        canModify: Bool, hasRequiredCap: Bool,
        saving: Bool, syncActive: Bool
    ) -> Bool {
        guard case .loaded = loadState else { return false }
        return slotDirty && canModify && hasRequiredCap
            && !saving && !syncActive
    }

    /// Load failure blocks in-place Save only; saving a
    /// copy (new item) and Retry stay available.
    static func loadFailureRecovery(
        loadState: WearableLoadState?
    ) -> (showBanner: Bool, retry: Bool, saveAsCopy: Bool) {
        if case .loadFailed = loadState {
            return (true, true, true)
        }
        return (false, false, true)
    }

    // MARK: BoM hidden classic slots

    /// BASE_COLOR texture for one face: a present
    /// material override wins even when its BASE_COLOR
    /// is nil; only with no override does the glTF
    /// material texture apply.
    static func resolveBaseColorTexture(
        overridePresent: Bool, overrideTexture: String?,
        materialTexture: String?
    ) -> String? {
        overridePresent ? overrideTexture : materialTexture
    }

    /// Hidden classic slots from resolved face textures;
    /// the texture-to-slots mapping is the base
    /// resolver's, supplied by the host.
    static func hiddenClassicSlots(
        faceTextures: [String?],
        slotsForTexture: (String) -> Set<Int>
    ) -> Set<Int> {
        var hidden: Set<Int> = []
        for texture in faceTextures {
            if let texture = texture {
                hidden.formUnion(slotsForTexture(texture))
            }
        }
        return hidden
    }

    /// Dedupe worn entries by itemId across inventory
    /// and live-layer sources, first occurrence wins.
    static func dedupeWornEntries(
        _ entries: [WornWearableEntry]
    ) -> [WornWearableEntry] {
        var seen: Set<String> = []
        return entries.filter { seen.insert($0.itemId).inserted }
    }
}

/// Shared state for every shape/appearance editor.
/// Value type: the SwiftUI host owns one @State copy;
/// incoming appearance revisions hydrate only a clean
/// editor, never overwriting unsaved edits.
struct UnifiedShapeEditorState: Equatable {
    var hydrated = false
    var params: [UInt8] = []
    var baselineParams: [UInt8]?
    var lastAppearanceRevision: Int64 = -1
    var loadStates: [Int: WearableLoadState] = [:]
    var savedWearables: [Int: CanonicalWearable] = [:]
    var draftWearables: [Int: CanonicalWearable] = [:]
    var dirtySlots: Set<Int> = []
    var syncPending = false

    /// Nil until hydrated: no wrong-sex flash.
    var isMale: Bool? {
        hydrated
            ? UnifiedShapeEditorPolicy.isMaleAvatar(
                params: params
            )
            : nil
    }

    var hasAnyDirty: Bool { !dirtySlots.isEmpty }

    var canRevert: Bool {
        hydrated && baselineParams != nil
            && params != baselineParams
    }

    func loadState(slotCode: Int) -> WearableLoadState? {
        loadStates[slotCode]
    }

    func activeWearable(slotCode: Int) -> CanonicalWearable? {
        draftWearables[slotCode] ?? savedWearables[slotCode]
    }

    mutating func onAppearanceUpdate(
        revision: Int64, incomingParams: [UInt8]
    ) {
        guard !incomingParams.isEmpty else { return }
        if !hydrated {
            hydrated = true
            baselineParams = incomingParams
            params = incomingParams
            lastAppearanceRevision = revision
        } else if !hasAnyDirty,
                  revision != lastAppearanceRevision {
            baselineParams = incomingParams
            params = incomingParams
            lastAppearanceRevision = revision
        }
    }

    mutating func onWearableLoading(slotCode: Int) {
        loadStates[slotCode] = .loading
    }

    mutating func onWearableLoaded(
        slotCode: Int, wearable: CanonicalWearable,
        syncedParams: [UInt8]
    ) {
        hydrated = true
        loadStates[slotCode] = .loaded(wearable)
        savedWearables[slotCode] = wearable
        if !hasAnyDirty {
            baselineParams = syncedParams
            params = syncedParams
            draftWearables[slotCode] = wearable
        } else if draftWearables[slotCode] == nil {
            draftWearables[slotCode] = wearable
        }
    }

    /// Failure never fabricates a default wearable and
    /// never discards last-known-good or a dirty draft.
    mutating func onWearableLoadFailed(
        slotCode: Int, reason: String? = nil
    ) {
        loadStates[slotCode] = .loadFailed(reason: reason)
    }

    mutating func onWearableEdited(
        slotCode: Int, draft: CanonicalWearable?,
        nextParams: [UInt8]
    ) {
        params = nextParams
        dirtySlots.insert(slotCode)
        if let draft = draft {
            draftWearables[slotCode] = draft
        }
    }

    /// Saving one slot clears only that slot; the global
    /// baseline moves only when nothing remains dirty.
    mutating func onWearableSaved(
        slotCode: Int, saved: CanonicalWearable?
    ) {
        dirtySlots.remove(slotCode)
        if let saved = saved {
            loadStates[slotCode] = .loaded(saved)
            savedWearables[slotCode] = saved
            draftWearables[slotCode] = saved
        }
        if dirtySlots.isEmpty {
            baselineParams = params
        }
    }

    mutating func onWearableDiscarded(
        slotCode: Int, restoredParams: [UInt8]
    ) {
        params = restoredParams
        dirtySlots.remove(slotCode)
        if let saved = savedWearables[slotCode] {
            draftWearables[slotCode] = saved
        } else {
            draftWearables[slotCode] = nil
        }
    }

    mutating func onSyncStarted() {
        syncPending = true
    }

    /// Dirty clears only on Succeeded for an in-flight
    /// sync; Failed keeps edits and offers Retry;
    /// progress/idle and stale outcomes change nothing.
    mutating func onSyncStateChanged(_ state: ShapeSyncState) {
        switch state {
        case .succeeded where syncPending:
            syncPending = false
            dirtySlots = []
            baselineParams = params
        case .failed where syncPending:
            syncPending = false
        case .idle, .uploading, .baking, .succeeded, .failed:
            break
        }
    }
}

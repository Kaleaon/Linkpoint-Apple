// XCTest goldens for UnifiedShapeEditorPolicy.swift
// (mirror cycle 531, Android PR #379 unified shape
// editor / load safety / reactive PBR BoM, merge
// 531c9dc7). UNVERIFIED-ON-APPLE: no Xcode on this VM;
// goldens cross-checked by python replica.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class UnifiedShapeEditorPolicyTests: XCTestCase {
    private func slider(
        id: Int, label: String, category: String = "Body",
        typeCode: Int = 0, sex: SliderSex = .unisex,
        paramIndex: Int = 0
    ) -> SexTaggedSlider {
        SexTaggedSlider(
            wearable: WearableSliderSpec(
                spec: ShapeSliderSpec(
                    id: id, paramIndex: paramIndex,
                    label: label, category: category
                ),
                wearableTypeCode: typeCode
            ),
            sex: sex
        )
    }

    private var catalog: [SexTaggedSlider] {
        [
            slider(id: 33, label: "Height"),
            slider(id: 507, label: "Breast Size",
                   category: "Torso", sex: .female),
            slider(id: 650, label: "Pectorals",
                   category: "Torso", sex: .male),
            slider(id: 11001, label: "Hover",
                   paramIndex: 248),
            slider(id: 900, label: "Skin Tone",
                   typeCode: 1),
        ]
    }

    private func params(
        male: UInt8 = 0, hover: UInt8 = 128
    ) -> [UInt8] {
        var p = [UInt8](repeating: 128, count: 249)
        p[UnifiedShapeEditorPolicy.idxMale] = male
        p[UnifiedShapeEditorPolicy.idxHover] = hover
        return p
    }

    func testIsMaleThreshold() {
        XCTAssertFalse(UnifiedShapeEditorPolicy
            .isMaleAvatar(params: params(male: 127)))
        XCTAssertTrue(UnifiedShapeEditorPolicy
            .isMaleAvatar(params: params(male: 128)))
        XCTAssertFalse(UnifiedShapeEditorPolicy
            .isMaleAvatar(params: []))
    }

    func testSexFilterKeepsUnisexAndHover() {
        let female = UnifiedShapeEditorPolicy.filterForSex(
            catalog, isMale: false
        ).map { $0.spec.id }
        let male = UnifiedShapeEditorPolicy.filterForSex(
            catalog, isMale: true
        ).map { $0.spec.id }
        XCTAssertTrue(female.contains(507))
        XCTAssertFalse(female.contains(650))
        XCTAssertTrue(male.contains(650))
        XCTAssertFalse(male.contains(507))
        XCTAssertTrue(female.contains(33)
            && male.contains(33))
        XCTAssertTrue(female.contains(11001)
            && male.contains(11001))
    }

    func testVisibleSlidersKeyedBySlotCategoryQuerySex() {
        let body = UnifiedShapeEditorPolicy.visibleSliders(
            slotCode: 0, category: "Body", query: "",
            isMale: false, in: catalog
        ).map { $0.spec.id }
        XCTAssertEqual(body, [33, 11001])
        // Query searches whole slot, ignoring category.
        let found = UnifiedShapeEditorPolicy.visibleSliders(
            slotCode: 0, category: "Body", query: "breast",
            isMale: false, in: catalog
        ).map { $0.spec.id }
        XCTAssertEqual(found, [507])
        // Male query never surfaces female-only slider.
        let none = UnifiedShapeEditorPolicy.visibleSliders(
            slotCode: 0, category: "Torso", query: "breast",
            isMale: true, in: catalog
        )
        XCTAssertTrue(none.isEmpty)
        // Non-shape slot ignores category, no stale shape.
        let skin = UnifiedShapeEditorPolicy.visibleSliders(
            slotCode: 1, category: "Body", query: "",
            isMale: true, in: catalog
        ).map { $0.spec.id }
        XCTAssertEqual(skin, [900])
    }

    func testGroupedOrderAndEmptyCategory() {
        let grouped = UnifiedShapeEditorPolicy
            .visibleGroupedSliders(
                slotCode: 0, category: "Torso", query: "",
                isMale: true, in: catalog
            )
        XCTAssertEqual(grouped.map { $0.category }, ["Torso"])
        XCTAssertEqual(
            grouped.first?.sliders.map { $0.spec.id }, [650]
        )
        let empty = UnifiedShapeEditorPolicy
            .visibleGroupedSliders(
                slotCode: 0, category: "Ears", query: "",
                isMale: true, in: catalog
            )
        XCTAssertTrue(empty.isEmpty)
    }

    func testHoverHeightNeutralAndRange() {
        XCTAssertEqual(UnifiedShapeEditorPolicy
            .hoverHeightZ(params: params(hover: 127)), 0)
        XCTAssertEqual(UnifiedShapeEditorPolicy
            .hoverHeightZ(params: params(hover: 128)), 0)
        XCTAssertEqual(UnifiedShapeEditorPolicy
            .hoverHeightZ(params: params(hover: 255)),
            2.0, accuracy: 0.001)
        XCTAssertEqual(UnifiedShapeEditorPolicy
            .hoverHeightZ(params: params(hover: 0)),
            -2.0, accuracy: 0.001)
        XCTAssertEqual(UnifiedShapeEditorPolicy
            .hoverHeightZ(params: []), 0)
        let raised = UnifiedShapeEditorPolicy
            .hoverHeightZ(params: params(hover: 191))
        XCTAssertGreaterThan(raised, 0.5)
    }

    func testPreviewHoverPreservedForOtherSliders() {
        let prev = PreviewHover(x: 0, y: 0, z: 0.35)
        let height = ShapeSliderSpec(
            id: 33, paramIndex: 25, label: "Height",
            category: "Body"
        )
        XCTAssertEqual(UnifiedShapeEditorPolicy
            .resolvePreviewHover(
                edited: height, params: params(hover: 255),
                previous: prev
            ), prev)
        let hover = ShapeSliderSpec(
            id: 11001, paramIndex: 248, label: "Hover",
            category: "Body"
        )
        XCTAssertEqual(UnifiedShapeEditorPolicy
            .resolvePreviewHover(
                edited: hover, params: params(hover: 255),
                previous: prev
            ).z, 2.0, accuracy: 0.001)
        // Reset/revert (nil) recomputes from params.
        XCTAssertEqual(UnifiedShapeEditorPolicy
            .resolvePreviewHover(
                edited: nil, params: params(hover: 0),
                previous: prev
            ).z, -2.0, accuracy: 0.001)
        XCTAssertFalse(UnifiedShapeEditorPolicy
            .canApplyPreview(hasPreviousAppearance: false))
        XCTAssertTrue(UnifiedShapeEditorPolicy
            .canApplyPreview(hasPreviousAppearance: true))
    }

    func testLoadFailureBlocksInPlaceOnly() {
        let failed = WearableLoadState.loadFailed(
            reason: "404"
        )
        XCTAssertFalse(UnifiedShapeEditorPolicy
            .canSaveInPlace(
                loadState: failed, slotDirty: true,
                canModify: true, hasRequiredCap: true,
                saving: false, syncActive: false
            ))
        let recovery = UnifiedShapeEditorPolicy
            .loadFailureRecovery(loadState: failed)
        XCTAssertTrue(recovery.showBanner)
        XCTAssertTrue(recovery.retry)
        XCTAssertTrue(recovery.saveAsCopy)
        let loaded = WearableLoadState.loaded(
            CanonicalWearable()
        )
        XCTAssertTrue(UnifiedShapeEditorPolicy
            .canSaveInPlace(
                loadState: loaded, slotDirty: true,
                canModify: true, hasRequiredCap: true,
                saving: false, syncActive: false
            ))
        XCTAssertFalse(UnifiedShapeEditorPolicy
            .canSaveInPlace(
                loadState: loaded, slotDirty: true,
                canModify: true, hasRequiredCap: true,
                saving: false, syncActive: true
            ))
        XCTAssertFalse(UnifiedShapeEditorPolicy
            .canSaveInPlace(
                loadState: .loading, slotDirty: true,
                canModify: true, hasRequiredCap: true,
                saving: false, syncActive: false
            ))
    }

    func testHydrationCleanOnlyAndSexNilUntilHydrated() {
        var state = UnifiedShapeEditorState()
        XCTAssertNil(state.isMale)
        state.onAppearanceUpdate(
            revision: 1, incomingParams: params(male: 255)
        )
        XCTAssertEqual(state.isMale, true)
        state.onWearableEdited(
            slotCode: 0, draft: nil,
            nextParams: params(male: 0)
        )
        state.onAppearanceUpdate(
            revision: 2, incomingParams: params(male: 255)
        )
        // Dirty editor is never overwritten.
        XCTAssertEqual(state.isMale, false)
        XCTAssertEqual(state.lastAppearanceRevision, 1)
    }

    func testLoadFailureKeepsSavedAndDirtyDraft() {
        var state = UnifiedShapeEditorState()
        let saved = CanonicalWearable(name: "Mine")
        state.onWearableLoaded(
            slotCode: 0, wearable: saved,
            syncedParams: params()
        )
        state.onWearableEdited(
            slotCode: 0,
            draft: CanonicalWearable(name: "Draft"),
            nextParams: params(male: 255)
        )
        state.onWearableLoadFailed(slotCode: 0, reason: "x")
        XCTAssertEqual(state.savedWearables[0]?.name, "Mine")
        XCTAssertEqual(state.draftWearables[0]?.name, "Draft")
        XCTAssertTrue(state.dirtySlots.contains(0))
    }

    func testLoadedWhileDirtyKeepsBaseline() {
        var state = UnifiedShapeEditorState()
        state.onAppearanceUpdate(
            revision: 1, incomingParams: params()
        )
        let baseline = state.baselineParams
        state.onWearableEdited(
            slotCode: 1, draft: nil,
            nextParams: params(male: 255)
        )
        state.onWearableLoaded(
            slotCode: 0, wearable: CanonicalWearable(),
            syncedParams: params(male: 255, hover: 255)
        )
        XCTAssertEqual(state.baselineParams, baseline)
        XCTAssertTrue(state.canRevert)
    }

    func testSaveOneSlotKeepsOtherDirtyBaseline() {
        var state = UnifiedShapeEditorState()
        state.onAppearanceUpdate(
            revision: 1, incomingParams: params()
        )
        let baseline = state.baselineParams
        state.onWearableEdited(
            slotCode: 0, draft: nil, nextParams: params()
        )
        state.onWearableEdited(
            slotCode: 1, draft: nil,
            nextParams: params(male: 255)
        )
        state.onWearableSaved(
            slotCode: 0, saved: CanonicalWearable()
        )
        XCTAssertEqual(state.dirtySlots, [1])
        XCTAssertEqual(state.baselineParams, baseline)
        state.onWearableSaved(
            slotCode: 1, saved: CanonicalWearable()
        )
        XCTAssertTrue(state.dirtySlots.isEmpty)
        XCTAssertEqual(state.baselineParams, state.params)
    }

    func testSyncClearsDirtyOnlyOnSucceeded() {
        var state = UnifiedShapeEditorState()
        state.onAppearanceUpdate(
            revision: 1, incomingParams: params()
        )
        state.onWearableEdited(
            slotCode: 0, draft: nil,
            nextParams: params(male: 255)
        )
        // Stale success with no sync in flight: no-op.
        state.onSyncStateChanged(.succeeded)
        XCTAssertTrue(state.hasAnyDirty)
        state.onSyncStarted()
        state.onSyncStateChanged(.uploading)
        XCTAssertTrue(state.hasAnyDirty)
        XCTAssertTrue(state.syncPending)
        state.onSyncStateChanged(.failed(message: "no"))
        XCTAssertTrue(state.hasAnyDirty)
        XCTAssertFalse(state.syncPending)
        state.onSyncStarted()
        state.onSyncStateChanged(.baking)
        state.onSyncStateChanged(.succeeded)
        XCTAssertFalse(state.hasAnyDirty)
        XCTAssertEqual(state.baselineParams, state.params)
    }

    func testRevisionCounterChangeOnlyMonotonic() {
        var counter = RevisionCounter()
        counter.bumpIfChanged(false)
        XCTAssertEqual(counter.value, 0)
        counter.bumpIfChanged(true)
        XCTAssertEqual(counter.value, 1)
        counter.observeCompletion(5)
        counter.observeCompletion(3)
        XCTAssertEqual(counter.value, 5)
    }

    func testBomOverrideWinsAndHiddenSlots() {
        XCTAssertNil(UnifiedShapeEditorPolicy
            .resolveBaseColorTexture(
                overridePresent: true, overrideTexture: nil,
                materialTexture: "mat"
            ))
        XCTAssertEqual(UnifiedShapeEditorPolicy
            .resolveBaseColorTexture(
                overridePresent: false, overrideTexture: nil,
                materialTexture: "mat"
            ), "mat")
        XCTAssertEqual(UnifiedShapeEditorPolicy
            .resolveBaseColorTexture(
                overridePresent: true, overrideTexture: "ovr",
                materialTexture: "mat"
            ), "ovr")
        let hidden = UnifiedShapeEditorPolicy
            .hiddenClassicSlots(
                faceTextures: ["a", nil, "b", "a"]
            ) { texture in
                texture == "a" ? [1, 2] : [3]
            }
        XCTAssertEqual(hidden, [1, 2, 3])
    }

    func testWornEntriesDedupeByItemId() {
        let entries = [
            WornWearableEntry(
                itemId: "a", slotCode: 10,
                slotLabel: "Tattoo", itemName: "One"
            ),
            WornWearableEntry(
                itemId: "b", slotCode: 10,
                slotLabel: "Tattoo", itemName: "Two"
            ),
            WornWearableEntry(
                itemId: "a", slotCode: 10,
                slotLabel: "Tattoo", itemName: "Dup"
            ),
        ]
        let deduped = UnifiedShapeEditorPolicy
            .dedupeWornEntries(entries)
        XCTAssertEqual(deduped.map { $0.itemId }, ["a", "b"])
        // Stacked layers stay individually removable.
        XCTAssertEqual(deduped.count, 2)
    }
}

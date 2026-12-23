// Mirror cycle 487 (iOS): behaviour tests for the PR #192
// shape editor + categorized visual params policy.
// UNVERIFIED-ON-APPLE (no Xcode on the VM; Appetize owed).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BodyShapeEditorPolicyTests: XCTestCase {
    typealias P = BodyShapeEditorPolicy

    private func spec(
        id: Int = 646, index: Int = 102, category: String = "Head",
        min: Double = 0, max: Double = 1
    ) -> ShapeSliderSpec {
        ShapeSliderSpec(
            id: id, paramIndex: index, label: "Egg Head",
            category: category, valueMin: min, valueMax: max
        )
    }

    func testCategoriesPinnedNineInOrder() {
        XCTAssertEqual(P.shapeCategories, [
            "Body", "Torso", "Legs", "Head", "Eyes",
            "Ears", "Nose", "Mouth", "Chin",
        ])
        XCTAssertEqual(P.sliderCategories, P.shapeCategories)
        XCTAssertEqual(P.idxEggHead, 102)
        XCTAssertEqual(P.eggHeadParamId, 646)
        XCTAssertEqual(P.standardParamCount, 249)
        XCTAssertEqual(P.editableSliderCountFloor, 80)
        XCTAssertEqual(P.editableSliderCountComment, 83)
    }

    func testSlidersForCategoryExactMatchAndLabelKeys() {
        let sliders = [spec(), spec(id: 1, index: 0, category: "Body")]
        XCTAssertEqual(P.slidersForCategory("Head", in: sliders).count, 1)
        XCTAssertEqual(P.slidersForCategory("head", in: sliders).count, 0)
        XCTAssertEqual(P.slidersForCategory("Arms", in: sliders).count, 0)
        XCTAssertEqual(P.categoryLabelKey("Head"),
                       "shell.shape_studio.category_head")
        // Android falls back to Body; iOS returns nil (defect).
        XCTAssertNil(P.categoryLabelKey("Arms"))
        XCTAssertNil(P.categoryLabelKey("Extremities"))
        XCTAssertNil(P.categoryLabelKey("Bogus"))
    }

    func testWearableParamIdDefaultsToId() {
        XCTAssertEqual(spec().resolvedWearableParamId, 646)
        var s = spec()
        s.wearableParamId = 999
        XCTAssertEqual(s.resolvedWearableParamId, 999)
    }

    func testFloatConversionClampsAndPreservesNegativeRange() {
        let s = spec(min: -2, max: 2)
        XCTAssertEqual(
            P.normalizedToWearableFloat(spec: s, normalized: 0.5),
            0, accuracy: 0.0001
        )
        XCTAssertEqual(
            P.normalizedToWearableFloat(spec: s, normalized: 2),
            2, accuracy: 0.0001
        )
        XCTAssertEqual(
            P.normalizedToWearableFloat(spec: s, normalized: -1),
            -2, accuracy: 0.0001
        )
        XCTAssertEqual(
            P.wearableFloatToNormalized(spec: s, value: 0),
            0.5, accuracy: 0.0001
        )
        XCTAssertEqual(
            P.wearableFloatToNormalized(spec: s, value: 99),
            1, accuracy: 0.0001
        )
        // Degenerate span / non-finite -> defaultNormalized.
        let flat = spec(min: 1, max: 1)
        XCTAssertEqual(
            P.wearableFloatToNormalized(spec: flat, value: 1), 0.5
        )
        XCTAssertEqual(
            P.wearableFloatToNormalized(spec: s, value: .nan), 0.5
        )
        XCTAssertEqual(
            P.wearableFloatToNormalized(spec: s, value: .infinity),
            0.5
        )
    }

    func testDirtyTracksEditableBytesOnlyOobMinusOne() {
        let sliders = [spec()]
        var baseline = [UInt8](repeating: 128, count: 249)
        XCTAssertFalse(P.hasUnsavedChanges(
            current: baseline, savedBaseline: baseline,
            sliders: sliders
        ))
        var edited = baseline
        edited[102] = 217 // 0.85 * 255
        XCTAssertTrue(P.hasUnsavedChanges(
            current: edited, savedBaseline: baseline,
            sliders: sliders
        ))
        // Non-slider byte change is not dirty.
        var other = baseline
        other[0] = 0
        XCTAssertFalse(P.hasUnsavedChanges(
            current: other, savedBaseline: baseline,
            sliders: sliders
        ))
        // OOB (-1) vs present byte is dirty; both OOB is not.
        baseline = []
        XCTAssertTrue(P.hasUnsavedChanges(
            current: edited, savedBaseline: baseline,
            sliders: sliders
        ))
        XCTAssertFalse(P.hasUnsavedChanges(
            current: [], savedBaseline: [], sliders: sliders
        ))
        XCTAssertEqual(P.readSlider(visualParams: [], spec: spec()), 0.5)
        XCTAssertEqual(
            P.readSlider(visualParams: edited, spec: spec()),
            217.0 / 255.0, accuracy: 0.0001
        )
    }

    func testSaveEnableAndHighlightRules() {
        XCTAssertTrue(P.canSaveInPlace(
            hasUnsavedChanges: true, canModifyWornShape: true,
            saving: false
        ))
        XCTAssertFalse(P.canSaveInPlace(
            hasUnsavedChanges: false, canModifyWornShape: true,
            saving: false
        ))
        XCTAssertFalse(P.canSaveInPlace(
            hasUnsavedChanges: true, canModifyWornShape: false,
            saving: false
        ))
        XCTAssertFalse(P.canSaveInPlace(
            hasUnsavedChanges: true, canModifyWornShape: true,
            saving: true
        ))
        XCTAssertTrue(P.shouldHighlightSaveAs(
            canModifyWornShape: false, hasUnsavedChanges: true
        ))
        XCTAssertTrue(P.shouldHighlightSaveAs(
            canModifyWornShape: true, hasUnsavedChanges: false
        ))
        XCTAssertFalse(P.shouldHighlightSaveAs(
            canModifyWornShape: true, hasUnsavedChanges: true
        ))
    }

    func testSaveAsNamesAndDescriptionCaps() {
        XCTAssertEqual(P.defaultSaveAsName("Classic Female Shape"),
                       "Classic Female Shape Copy")
        XCTAssertEqual(P.defaultSaveAsName(nil), "Custom Shape")
        XCTAssertEqual(P.defaultSaveAsName("   "), "Custom Shape")
        let long = String(repeating: "A", count: 100)
        XCTAssertEqual(P.defaultSaveAsName(long).count, 56 + 5)
        XCTAssertNil(P.sanitizeSaveAsName("   "))
        XCTAssertEqual(P.sanitizeSaveAsName("  My Shape  "), "My Shape")
        XCTAssertEqual(P.sanitizeSaveAsName(long)?.count, 63)
        XCTAssertEqual(
            P.sanitizeSaveAsDescription(
                String(repeating: "B", count: 200)
            ).count, 127
        )
    }

    func testTabSwitchPromptAndPendingLeave() {
        XCTAssertTrue(P.shouldPromptOnTabSwitch(
            currentTab: 2, targetTab: 0, bodyShapeTabIndex: 2,
            hasUnsavedChanges: true
        ))
        XCTAssertFalse(P.shouldPromptOnTabSwitch(
            currentTab: 2, targetTab: 2, bodyShapeTabIndex: 2,
            hasUnsavedChanges: true
        ))
        XCTAssertFalse(P.shouldPromptOnTabSwitch(
            currentTab: 2, targetTab: 1, bodyShapeTabIndex: 2,
            hasUnsavedChanges: false
        ))
        XCTAssertFalse(P.shouldPromptOnTabSwitch(
            currentTab: 0, targetTab: 2, bodyShapeTabIndex: 2,
            hasUnsavedChanges: true
        ))
        let pending = PendingShapeLeaveAction.switchTab(targetTab: 0)
        XCTAssertEqual(
            P.pendingLeaveOutcome(pending: pending, saveSucceeded: true),
            pending
        )
        XCTAssertNil(P.pendingLeaveOutcome(
            pending: pending, saveSucceeded: false
        ))
        XCTAssertNil(P.pendingLeaveOutcome(
            pending: nil, saveSucceeded: true
        ))
    }

    func testGatingOrderAndExactReasons() {
        XCTAssertTrue(P.rlvaBlocksShape(
            canModifyOutfit: false, canAddShape: true,
            canRemoveShape: true
        ))
        XCTAssertTrue(P.rlvaBlocksShape(
            canModifyOutfit: true, canAddShape: false,
            canRemoveShape: true
        ))
        XCTAssertTrue(P.rlvaBlocksShape(
            canModifyOutfit: true, canAddShape: true,
            canRemoveShape: false
        ))
        XCTAssertFalse(P.rlvaBlocksShape(
            canModifyOutfit: true, canAddShape: true,
            canRemoveShape: true
        ))
        // RLVa first, even with no worn shape.
        XCTAssertEqual(
            P.inPlacePreflight(
                rlvaBlocked: true, hasWornShape: false,
                canModify: false
            ),
            .blockedByRlva(reason: "Shape changes are restricted by RLVa")
        )
        XCTAssertEqual(
            P.inPlacePreflight(
                rlvaBlocked: false, hasWornShape: false,
                canModify: true
            ),
            .error(reason: P.noWornShapeReason)
        )
        XCTAssertEqual(
            P.inPlacePreflight(
                rlvaBlocked: false, hasWornShape: true,
                canModify: false
            ),
            .notModifiable(reason: P.notModifiableReason)
        )
        XCTAssertNil(P.inPlacePreflight(
            rlvaBlocked: false, hasWornShape: true, canModify: true
        ))
        XCTAssertEqual(
            P.saveAsPreflight(rlvaBlocked: false, hasBodyPartsFolder: false),
            .error(reason: P.noBodyPartsFolderReason)
        )
        XCTAssertNil(P.saveAsPreflight(
            rlvaBlocked: false, hasBodyPartsFolder: true
        ))
    }

    func testUploadRoutesAndKeys() {
        XCTAssertEqual(P.uploadRoute(hasUpdateCap: true),
                       .updateAgentInventoryTwoStep)
        XCTAssertEqual(P.uploadRoute(hasUpdateCap: false),
                       .legacyUdpFallback)
        XCTAssertEqual(P.assetUploadRequestLow, 333)
        XCTAssertEqual(P.assetUploadCompleteLow, 334)
        XCTAssertEqual(P.updateInventoryItemLow, 266)
        XCTAssertEqual(P.udpUploadTimeoutMs, 4_000)
        XCTAssertEqual(P.saveAsAssetTypeCode, 13)
        XCTAssertEqual(P.saveAsInventoryTypeCode, 18)
        XCTAssertEqual(P.wearableCacheKey(assetId: "abc"),
                       "wearable_abc")
        XCTAssertEqual(P.viewerAssetQuery(assetId: "abc"),
                       "bodypart_id=abc")
        XCTAssertEqual(P.minTouchTargetPt, 44)
    }

    func testTableContract() {
        // 80 unique specs across the 9 categories validate.
        var sliders: [ShapeSliderSpec] = []
        for i in 0 ..< 80 {
            sliders.append(ShapeSliderSpec(
                id: 1000 + i, paramIndex: i, label: "S\(i)",
                category: P.shapeCategories[i % 9]
            ))
        }
        XCTAssertTrue(P.tableIsValid(sliders))
        XCTAssertFalse(P.tableIsValid(Array(sliders.dropLast())))
        var dup = sliders
        dup[1].paramIndex = dup[0].paramIndex
        XCTAssertFalse(P.tableIsValid(dup))
        var badCat = sliders
        badCat[0].category = "Arms"
        XCTAssertFalse(P.tableIsValid(badCat))
        var flat = sliders
        flat[0].valueMax = flat[0].valueMin
        XCTAssertFalse(P.tableIsValid(flat))
    }

    func testCloseDecisionAndBoundedSyncIndicator() {
        // Sync in flight blocks close even when dirty; the
        // discard prompt only appears once sync is idle.
        XCTAssertEqual(
            P.closeDecision(syncActive: true, hasUnsavedChanges: true),
            .blockedBySync
        )
        XCTAssertEqual(
            P.closeDecision(syncActive: true, hasUnsavedChanges: false),
            .blockedBySync
        )
        XCTAssertEqual(
            P.closeDecision(syncActive: false, hasUnsavedChanges: true),
            .promptDiscard
        )
        XCTAssertEqual(
            P.closeDecision(syncActive: false, hasUnsavedChanges: false),
            .close
        )
        XCTAssertTrue(P.interactiveDismissDisabled(
            syncActive: true, hasUnsavedChanges: false
        ))
        XCTAssertTrue(P.interactiveDismissDisabled(
            syncActive: false, hasUnsavedChanges: true
        ))
        XCTAssertFalse(P.interactiveDismissDisabled(
            syncActive: false, hasUnsavedChanges: false
        ))

        XCTAssertEqual(P.boundedSyncIndicatorSeconds, 4.5)
        XCTAssertEqual(
            P.syncIndicatorPhase(
                syncActive: false, elapsedSeconds: 99, reduceMotion: false
            ),
            .hidden
        )
        XCTAssertEqual(
            P.syncIndicatorPhase(
                syncActive: true, elapsedSeconds: 0, reduceMotion: true
            ),
            .settled
        )
        XCTAssertEqual(
            P.syncIndicatorPhase(
                syncActive: true, elapsedSeconds: 4.49, reduceMotion: false
            ),
            .spinning
        )
        XCTAssertEqual(
            P.syncIndicatorPhase(
                syncActive: true, elapsedSeconds: 4.5, reduceMotion: false
            ),
            .settled
        )
        XCTAssertEqual(
            P.syncIndicatorPhase(
                syncActive: true, elapsedSeconds: .infinity,
                reduceMotion: false
            ),
            .settled
        )
        XCTAssertEqual(
            P.syncIndicatorPhase(
                syncActive: true, elapsedSeconds: .nan, reduceMotion: false
            ),
            .spinning
        )
    }

    func testCanSaveInPlaceRequiresLoadedWornShapeAsset() {
        XCTAssertFalse(P.canSaveInPlace(
            hasUnsavedChanges: true, canModifyWornShape: true, saving: false,
            requiresLoadedAsset: true, assetLoadStateKind: .idle
        ))
        XCTAssertFalse(P.canSaveInPlace(
            hasUnsavedChanges: true, canModifyWornShape: true, saving: false,
            requiresLoadedAsset: true, assetLoadStateKind: .loading
        ))
        XCTAssertFalse(P.canSaveInPlace(
            hasUnsavedChanges: true, canModifyWornShape: true, saving: false,
            requiresLoadedAsset: true, assetLoadStateKind: .empty
        ))
        XCTAssertFalse(P.canSaveInPlace(
            hasUnsavedChanges: true, canModifyWornShape: true, saving: false,
            requiresLoadedAsset: true, assetLoadStateKind: .timedOut
        ))
        XCTAssertFalse(P.canSaveInPlace(
            hasUnsavedChanges: true, canModifyWornShape: true, saving: false,
            requiresLoadedAsset: true, assetLoadStateKind: .error
        ))
        XCTAssertTrue(P.canSaveInPlace(
            hasUnsavedChanges: true, canModifyWornShape: true, saving: false,
            requiresLoadedAsset: true, assetLoadStateKind: .loaded
        ))
        XCTAssertTrue(P.canSaveInPlace(
            hasUnsavedChanges: true, canModifyWornShape: true, saving: false,
            requiresLoadedAsset: false, assetLoadStateKind: .idle
        ))
    }
}

final class ShapeImportSex945Tests: XCTestCase {
    typealias P = BodyShapeEditorPolicy

    private func spec(
        id: Int, index: Int, category: String, sex: String?
    ) -> ShapeSliderSpec {
        ShapeSliderSpec(
            id: id, paramIndex: index, label: "S\(id)",
            category: category, sex: sex
        )
    }

    private var sliders: [ShapeSliderSpec] {
        [
            spec(id: 80, index: 31, category: "Body", sex: nil),
            spec(id: 1, index: 1, category: "Body", sex: "male"),
            spec(id: 2, index: 2, category: "Body", sex: "female"),
            spec(id: 3, index: 3, category: "Head", sex: nil),
        ]
    }

    private var preview: ShapeImportSexPreview {
        ShapeImportSexPreview(
            beforeIsMale: true, afterIsMale: false,
            changedByCategory: [
                "Body": [
                    ShapeImportSliderDiff(
                        spec: sliders[1], importedFloat: 0.1
                    ),
                    ShapeImportSliderDiff(
                        spec: sliders[2], importedFloat: 0.2
                    ),
                ],
                "Head": [
                    ShapeImportSliderDiff(
                        spec: sliders[3], importedFloat: 0.3
                    ),
                ],
            ]
        )
    }

    func testMatchesAvatarSex() {
        XCTAssertTrue(P.matchesAvatarSex(spec: sliders[1], isMale: true))
        XCTAssertFalse(P.matchesAvatarSex(spec: sliders[1], isMale: false))
        XCTAssertFalse(P.matchesAvatarSex(spec: sliders[2], isMale: true))
        XCTAssertTrue(P.matchesAvatarSex(spec: sliders[2], isMale: false))
        XCTAssertTrue(P.matchesAvatarSex(spec: sliders[3], isMale: true))
        XCTAssertTrue(P.matchesAvatarSex(spec: sliders[3], isMale: false))
    }

    func testGenderCategoryAndFallback() {
        XCTAssertEqual(P.genderCategory(in: sliders), "Body")
        XCTAssertEqual(P.genderCategory(in: []), "Body")
    }

    func testBodyUncheckedKeepsSexNoBanner() {
        let selected: Set<String> = ["Head"]
        XCTAssertTrue(P.effectiveIsMale(
            preview: preview, selectedCategories: selected,
            sliders: sliders
        ))
        XCTAssertFalse(P.effectiveSexChanges(
            preview: preview, selectedCategories: selected,
            sliders: sliders
        ))
        // Effective male: female Body diff omitted, nil-sex kept.
        let filtered = P.filterImportedParamsByCategories(
            preview: preview, selectedCategories: ["Body", "Head"],
            sliders: sliders
        )
        XCTAssertEqual(filtered, [2: 0.2, 3: 0.3])
    }

    func testEmptySelectionEmptyAndOrderKept() {
        XCTAssertEqual(P.filterImportedParamsByCategories(
            preview: preview, selectedCategories: [],
            sliders: sliders
        ), [:])
        let groups = P.effectiveChangedByCategory(
            preview: preview, selectedCategories: ["Head"],
            sliders: sliders
        )
        XCTAssertEqual(groups.map { $0.category }, ["Body", "Head"])
        XCTAssertEqual(groups[0].diffs.map { $0.spec.id }, [1])
    }
}

final class ShapeImportDiffPreview946Tests: XCTestCase {
    typealias P = BodyShapeEditorPolicy

    private func spec(
        id: Int, index: Int, category: String, sex: String?,
        valueMin: Double = 0, valueMax: Double = 1
    ) -> ShapeSliderSpec {
        ShapeSliderSpec(
            id: id, paramIndex: index, label: "S\(id)",
            category: category, sex: sex,
            valueMin: valueMin, valueMax: valueMax
        )
    }

    private var sliders: [ShapeSliderSpec] {
        [
            spec(id: 80, index: 31, category: "Body", sex: nil),
            spec(id: 1, index: 1, category: "Body", sex: "male"),
            spec(id: 2, index: 2, category: "Body", sex: "female"),
            spec(id: 3, index: 3, category: "Head", sex: nil),
        ]
    }

    private var current: [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 249)
        bytes[31] = 255
        bytes[1] = 128
        bytes[3] = 64
        return bytes
    }

    func testSexFlipSkipsOppositeSexUncounted() {
        let preview = P.buildImportDiffPreview(
            fileName: "  ", archetypeName: "A",
            currentParams: current,
            importedParams: [80: 0, 1: 0, 2: 1, 3: 0.25],
            sliders: sliders, skippedNonShapeCount: 2,
            wornShapeModifiable: false
        )
        XCTAssertEqual(preview.fileName, "shape.xml")
        XCTAssertTrue(preview.beforeIsMale)
        XCTAssertFalse(preview.afterIsMale)
        XCTAssertTrue(preview.sexChanges)
        // Changed: gender + female Body. Head byte-equal ->
        // unchanged. Male Body skipped, counted nowhere.
        XCTAssertEqual(preview.totalChangedCount, 2)
        XCTAssertEqual(preview.unchangedCount, 1)
        XCTAssertEqual(preview.skippedNonShapeCount, 2)
        XCTAssertFalse(preview.wornShapeModifiable)
        XCTAssertEqual(
            preview.changedByCategory["Body"]?.map { $0.spec.id },
            [80, 2]
        )
    }

    func testMissingOrNonFiniteMaleKeepsSex() {
        for imported: [Int: Double] in [[:], [80: .nan]] {
            let preview = P.buildImportDiffPreview(
                fileName: "x.xml", archetypeName: nil,
                currentParams: current,
                importedParams: imported, sliders: sliders
            )
            XCTAssertTrue(preview.afterIsMale)
            XCTAssertFalse(preview.sexChanges)
            XCTAssertEqual(preview.totalChangedCount, 0)
            // Gender, male Body, Head missing -> unchanged;
            // female Body skipped for male after-sex.
            XCTAssertEqual(preview.unchangedCount, 3)
        }
    }

    func testClampAndByteEquality() {
        let preview = P.buildImportDiffPreview(
            fileName: "x.xml", archetypeName: nil,
            currentParams: current,
            importedParams: [80: 2, 1: 128.0 / 255.0, 3: -1],
            sliders: sliders
        )
        // Gender clamps 2 -> 1 (byte already 255, unchanged);
        // Body byte-equal unchanged; Head clamps -1 -> 0,
        // byte 64 -> 0 changed with clamped importedFloat.
        XCTAssertEqual(preview.totalChangedCount, 1)
        XCTAssertEqual(preview.unchangedCount, 2)
        let head = preview.changedByCategory["Head"]?.first
        XCTAssertEqual(head?.importedFloat, 0)
        XCTAssertEqual(head?.afterPercent, 0)
    }

    func testIsMaleAvatarBounds() {
        XCTAssertFalse(P.isMaleAvatar(visualParams: []))
        var bytes = [UInt8](repeating: 0, count: 249)
        bytes[31] = 127
        XCTAssertFalse(P.isMaleAvatar(visualParams: bytes))
        bytes[31] = 128
        XCTAssertTrue(P.isMaleAvatar(visualParams: bytes))
    }
}

// Mirror cycle 949 (iOS): XML import sheet policy tests.
final class ShapeXmlImportSheetPolicy949Tests: XCTestCase {
    private func diff(
        id: Int, category: String
    ) -> ShapeImportSliderDiff {
        ShapeImportSliderDiff(
            spec: ShapeSliderSpec(
                id: id, paramIndex: id, label: "S\(id)",
                category: category, valueMin: 0, valueMax: 1
            ),
            importedFloat: 0.5,
            beforeNormalized: 0.25, afterNormalized: 0.5
        )
    }

    private func preview(
        modifiable: Bool = true,
        beforeMale: Bool = false, afterMale: Bool = true
    ) -> ShapeImportDiffPreview {
        let grouped = [
            "Body": [diff(id: 80, category: "Body")],
            "Head": [diff(id: 3, category: "Head"),
                     diff(id: 4, category: "Head")],
        ]
        return ShapeImportDiffPreview(
            fileName: "x.xml", archetypeName: nil,
            importedParams: [80: 1],
            changedByCategory: grouped,
            totalChangedCount: 3, unchangedCount: 0,
            skippedNonShapeCount: 0,
            wornShapeModifiable: modifiable,
            sexPreview: ShapeImportSexPreview(
                beforeIsMale: beforeMale,
                afterIsMale: afterMale,
                changedByCategory: grouped
            )
        )
    }

    func testDefaultsSelectAndExpandAllChanged() {
        XCTAssertEqual(
            ShapeXmlImportSheetPolicy.defaultCategories(preview()),
            ["Body", "Head"]
        )
    }

    func testSelectedCountAndApplyGate() {
        let effective = [
            (category: "Body", diffs: [diff(id: 80, category: "Body")]),
            (category: "Head", diffs: [diff(id: 3, category: "Head"),
                                       diff(id: 4, category: "Head")]),
        ]
        XCTAssertEqual(
            ShapeXmlImportSheetPolicy.selectedChangedCount(
                effective: effective,
                selectedCategories: ["Body", "Head"]
            ), 3
        )
        XCTAssertEqual(
            ShapeXmlImportSheetPolicy.selectedChangedCount(
                effective: effective,
                selectedCategories: ["Head"]
            ), 2
        )
        XCTAssertFalse(ShapeXmlImportSheetPolicy
            .applyEnabled(selectedChangedCount: 0))
        XCTAssertTrue(ShapeXmlImportSheetPolicy
            .applyEnabled(selectedChangedCount: 1))
    }

    func testBanners() {
        let sliders = [ShapeSliderSpec(
            id: 80, paramIndex: 31, label: "Male",
            category: "Body", valueMin: 0, valueMax: 1
        )]
        XCTAssertFalse(ShapeXmlImportSheetPolicy
            .showsNoModifyBanner(preview()))
        XCTAssertTrue(ShapeXmlImportSheetPolicy
            .showsNoModifyBanner(preview(modifiable: false)))
        XCTAssertEqual(
            ShapeXmlImportSheetPolicy.sexBanner(
                preview: preview(),
                selectedCategories: ["Body", "Head"],
                sliders: sliders
            ), .toMale
        )
        // Unchecking the gender category keeps current sex:
        // no banner even though the file flips it.
        XCTAssertEqual(
            ShapeXmlImportSheetPolicy.sexBanner(
                preview: preview(),
                selectedCategories: ["Head"],
                sliders: sliders
            ), .none
        )
        XCTAssertEqual(
            ShapeXmlImportSheetPolicy.sexBanner(
                preview: preview(beforeMale: true,
                                 afterMale: false),
                selectedCategories: ["Body"],
                sliders: sliders
            ), .toFemale
        )
    }
}

// Session 1807: shape-XML import codec (Android
// ShapeXmlCodec.importXml @4da7d291).
final class ShapeXmlCodec1807Tests: XCTestCase {
    private var sliders: [ShapeSliderSpec] {
        [
            ShapeSliderSpec(
                id: 33, paramIndex: 25, label: "Height",
                category: "Body", valueMin: 0, valueMax: 1
            ),
            ShapeSliderSpec(
                id: 646, paramIndex: 102, label: "Egg Head",
                category: "Head", valueMin: -1, valueMax: 1
            ),
        ]
    }

    func testLindenGenepoolSuccessClampSkipDuplicate() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <linden_genepool version="1.0">
          <archetype name="  My Shape ">
            <param id="33" value="1.5"/>
            <param id="646" value="-0.25"/>
            <param id="646" value="0.5"/>
            <param id="11001" value="0.5"/>
            <param id="x" value="0.5"/>
            <param id="33" value="NaN"/>
            <wrap><param id="33" value="0.1"/></wrap>
          </archetype>
        </linden_genepool>
        """
        guard case let .success(ok) = ShapeXmlCodec
            .importXml(xml, sliders: sliders)
        else { return XCTFail("expected success") }
        XCTAssertEqual(ok.archetypeName, "My Shape")
        XCTAssertEqual(ok.parameters, [33: 1.0, 646: 0.5])
        XCTAssertEqual(ok.skippedNonShapeCount, 3)
        XCTAssertEqual(ok.clampedParamIds, [33])
    }

    func testBareArchetypeRootAndBom() {
        let xml = "<archetype><param id=\"33\" "
            + "value=\"0.25f\"/></archetype>"
        let data = Data([0xEF, 0xBB, 0xBF])
            + Data(xml.utf8)
        guard case let .success(ok) = ShapeXmlCodec
            .importXml(data, sliders: sliders)
        else { return XCTFail("expected success") }
        XCTAssertNil(ok.archetypeName)
        XCTAssertEqual(ok.parameters, [33: 0.25])
    }

    func testErrorCases() {
        func err(
            _ xml: String
        ) -> ShapeXmlImportResult {
            ShapeXmlCodec.importXml(xml, sliders: sliders)
        }
        XCTAssertEqual(err("  "), .failure(.emptyInput))
        XCTAssertEqual(
            err("<linden_genepool version=\"2.0\">"
                + "<archetype/></linden_genepool>"),
            .failure(.unsupportedVersion)
        )
        XCTAssertEqual(
            err("<linden_genepool version=\"1.0\"/>"),
            .failure(.invalidSchema)
        )
        XCTAssertEqual(
            err("<shape/>"), .failure(.invalidSchema)
        )
        XCTAssertEqual(
            err("<archetype><param id=\"11001\" "
                + "value=\"0.5\"/></archetype>"),
            .failure(.emptyParams)
        )
        XCTAssertEqual(
            err("<archetype><param"),
            .failure(.malformed)
        )
        XCTAssertEqual(
            err("<!DOCTYPE archetype [<!ENTITY x "
                + "\"y\">]><archetype/>"),
            .failure(.malformed)
        )
        let big = Data(
            repeating: 0x20,
            count: ShapeXmlCodec.maxImportBytes + 1
        )
        XCTAssertEqual(
            ShapeXmlCodec.importXml(big, sliders: sliders),
            .failure(.tooLarge)
        )
    }
}

// Session 1808: shape-XML export half (Android
// ShapeXmlCodec.exportXml @4c341712).
final class ShapeXmlExport1808Tests: XCTestCase {
    private var sliders: [ShapeSliderSpec] {
        [
            ShapeSliderSpec(
                id: 33, paramIndex: 25, label: "Height",
                category: "Body", valueMin: 0, valueMax: 1
            ),
            ShapeSliderSpec(
                id: 646, paramIndex: 102, label: "Egg Head",
                category: "Head", valueMin: -1, valueMax: 1
            ),
        ]
    }

    func testExportImportRoundTripAndEscaping() {
        var params = [UInt8](repeating: 128, count: 249)
        params[25] = 255
        params[102] = 0
        let xml = ShapeXmlCodec.exportXml(
            visualParams: params, sliders: sliders,
            archetypeName: "Lelutka \"Evo\" & Test"
        )
        XCTAssertTrue(xml.hasPrefix(
            "<?xml version=\"1.0\" encoding=\"UTF-8\""
                + " standalone=\"yes\"?>"
        ))
        XCTAssertTrue(xml.contains(
            "name=\"Lelutka &quot;Evo&quot; &amp; Test\""
        ))
        XCTAssertTrue(xml.contains(
            "<param id=\"33\" name=\"Height\""
                + " value=\"1.000000\" u8=\"255\""
                + " type=\"f32\" wearable=\"shape\""
                + " group=\"0\"/>"
        ))
        XCTAssertTrue(xml.contains(
            "value=\"-1.000000\" u8=\"0\""
        ))
        guard case let .success(ok) = ShapeXmlCodec
            .importXml(xml, sliders: sliders)
        else { return XCTFail("expected success") }
        XCTAssertEqual(
            ok.archetypeName, "Lelutka \"Evo\" & Test"
        )
        XCTAssertEqual(ok.parameters, [33: 1.0, 646: -1.0])
    }

    func testShortParamsPadWithDefaultsAndBlankName() {
        let xml = ShapeXmlCodec.exportXml(
            visualParams: [], sliders: sliders,
            archetypeName: " \n "
        )
        XCTAssertTrue(xml.contains(
            "<archetype name=\"My Shape\">"
        ))
        // defaultNormalized 0.5 -> byte 128 -> 128/255.
        XCTAssertTrue(xml.contains(
            "value=\"0.501961\" u8=\"128\""
        ))
        XCTAssertTrue(xml.contains(
            "value=\"0.003922\" u8=\"128\""
        ))
    }

    func testDuplicateAndOutOfBoundsRowsSkipped() {
        let rows = sliders + [
            sliders[0],
            ShapeSliderSpec(
                id: 999, paramIndex: 999, label: "Nope",
                category: "Body", valueMin: 0, valueMax: 1
            ),
        ]
        let xml = ShapeXmlCodec.exportXml(
            visualParams: [UInt8](repeating: 0, count: 249),
            sliders: rows
        )
        XCTAssertEqual(
            xml.components(separatedBy: "<param ").count - 1,
            2
        )
        XCTAssertFalse(xml.contains("id=\"999\""))
    }
}

// Mirror cycle 951 (iOS): XML import apply-to-draft.
final class ShapeXmlImportApply951Tests: XCTestCase {
    private var sliders: [ShapeSliderSpec] {
        [
            ShapeSliderSpec(
                id: 33, paramIndex: 25, label: "Height",
                category: "Body", valueMin: 0, valueMax: 1
            ),
            ShapeSliderSpec(
                id: 80, paramIndex: 31, label: "Gender (Male)",
                category: "Body", valueMin: 0, valueMax: 1
            ),
            ShapeSliderSpec(
                id: 646, paramIndex: 102, label: "Egg Head",
                category: "Head", valueMin: -1, valueMax: 1
            ),
        ]
    }

    func testIdxMaleMatchesCatalogGenderIndex() {
        XCTAssertEqual(BodyShapeEditorPolicy.idxMale, 31)
        XCTAssertEqual(BodyShapeEditorPolicy.maleParamId, 80)
        XCTAssertEqual(
            BodyShapeEditorPolicy.genderCategory(
                in: sliders
            ), "Body"
        )
    }

    func testApplyingImportedParams() {
        var base = [UInt8](repeating: 7, count: 249)
        base[248] = 99
        let out = BodyShapeEditorPolicy
            .applyingImportedParams(
                [33: 1.0, 646: 0.0, 999: 1.0, 80: .nan],
                sliders: sliders, to: base
            )
        XCTAssertEqual(out[25], 255)
        // -1...1 range: 0 -> normalized 0.5 -> byte 128.
        XCTAssertEqual(out[102], 128)
        // Non-finite skipped; unknown id ignored.
        XCTAssertEqual(out[31], 7)
        // Untouched bytes preserved, hover included.
        XCTAssertEqual(out[248], 99)
        XCTAssertEqual(out[0], 7)
        XCTAssertEqual(out.count, 249)
    }

    func testShortArrayPadsToStandardCount() {
        let out = BodyShapeEditorPolicy
            .applyingImportedParams(
                [33: 1.0], sliders: sliders, to: []
            )
        XCTAssertEqual(out.count, 249)
        XCTAssertEqual(out[25], 255)
    }
}

// Session 1809: shape-XML export caller filename
// policy (Android defaultExportFileName verbatim).
final class ShapeXmlExportCaller1809Tests: XCTestCase {
    func testDefaultExportFileName() {
        XCTAssertEqual(
            BodyShapeEditorPolicy
                .defaultExportFileName(nil),
            "my_shape.xml"
        )
        XCTAssertEqual(
            BodyShapeEditorPolicy
                .defaultExportFileName("My Shape"),
            "My_Shape.xml"
        )
        XCTAssertEqual(
            BodyShapeEditorPolicy
                .defaultExportFileName("  Lelutka Evo!! "),
            "Lelutka_Evo.xml"
        )
        XCTAssertEqual(
            BodyShapeEditorPolicy
                .defaultExportFileName("shape.XML"),
            "shape.XML"
        )
        XCTAssertEqual(
            BodyShapeEditorPolicy
                .defaultExportFileName("..."),
            "my_shape.xml"
        )
        XCTAssertEqual(
            BodyShapeEditorPolicy
                .defaultExportFileName("a/b\\c:d"),
            "a_b_c_d.xml"
        )
        XCTAssertEqual(
            BodyShapeEditorPolicy.defaultExportFileName(
                String(repeating: "a", count: 60)
            ),
            String(repeating: "a", count: 48) + ".xml"
        )
    }
}

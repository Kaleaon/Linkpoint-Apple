// Mirror cycle 479 (iOS): Android PR #304 SSA shape-save/bake.
// Behaviour tests only; UNVERIFIED-ON-APPLE, Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SsaShapeSaveBakePolicyTests: XCTestCase {
    func testStateDefaultsAndClearRules() {
        XCTAssertFalse(SsaAppearanceSyncState.idle.isActive)
        XCTAssertTrue(SsaAppearanceSyncState.defaultUploading.isActive)
        XCTAssertTrue(SsaAppearanceSyncState.defaultBaking.isActive)
        XCTAssertEqual(SsaAppearanceSyncState.defaultUploading.cleared(),
                       SsaAppearanceSyncState.defaultUploading)
        XCTAssertEqual(SsaAppearanceSyncState.defaultSucceeded.cleared(), .idle)
        XCTAssertEqual(SsaAppearanceSyncState.resetForSessionBoundary(), .idle)
    }

    func testCanModifyNeedsOwnerAndBase() {
        XCTAssertTrue(SsaShapeSaveBakePolicy.canModify(ownerMask: 0x7FFF_FFFF, baseMask: 0x7FFF_FFFF))
        XCTAssertFalse(SsaShapeSaveBakePolicy.canModify(ownerMask: 0x8000, baseMask: 0x8000))
        XCTAssertFalse(SsaShapeSaveBakePolicy.canModify(ownerMask: 0x4000, baseMask: 0x8000))
    }

    func testSerializerRoundTripPreservesMetadata() {
        let existing = SsaWearableAssetCodec.parse("""
        LLWearable version 22
        Classic Tall

        permissions 0
        {
        base_mask\t7fffffff
        creator_id\taaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa
        }
        sale_info\t0
        {
        sale_type\tnot
        sale_price\t25
        }
        type 0
        parameters 2
        33 0.5000
        999 0.7700
        textures 1
        0 11111111-2222-4333-8444-555555555555
        """)
        XCTAssertNotNil(existing)
        let out = SsaWearableAssetCodec.serializeShape(
            editedParams: [33: 0.80, 36: 0.65, 37: 0.35], name: nil,
            existing: existing, ownerId: "o", creatorId: "c"
        )
        let reparsed = SsaWearableAssetCodec.parse(out)
        XCTAssertEqual(reparsed?.name, "Classic Tall")
        XCTAssertEqual(reparsed?.wearableTypeCode, 0)
        XCTAssertEqual(reparsed?.parameters[33] ?? 0, 0.80, accuracy: 0.01)
        XCTAssertEqual(reparsed?.parameters[999] ?? 0, 0.77, accuracy: 0.001)
        XCTAssertEqual(reparsed?.textures[0], "11111111-2222-4333-8444-555555555555")
        XCTAssertTrue(reparsed?.permissionsBlock?.contains("aaaaaaaa") ?? false)
        XCTAssertTrue(reparsed?.saleInfoBlock?.contains("sale_price\t25") ?? false)
    }

    func testSerializerDefaults() {
        let out = SsaWearableAssetCodec.serializeShape(
            editedParams: [33: 0.9], name: "  New\nShape  ", existing: nil,
            ownerId: "owner-1", creatorId: "creator-1"
        )
        XCTAssertTrue(out.hasPrefix("LLWearable version 22\nNew Shape\n"))
        XCTAssertTrue(out.contains("next_owner_mask\t00082000"))
        XCTAssertTrue(out.contains("sale_price\t10"))
        XCTAssertTrue(out.contains("type 0\nparameters 1\n33 0.9000\ntextures 0\n"))
    }

    func testSavePlanRouting() {
        typealias P = SsaShapeSaveBakePolicy
        XCTAssertEqual(P.savePlan(connected: false, hasSsaCap: true, hasUpdateCap: true,
                                  hasNewFileCap: true, saveAsNew: false,
                                  shapeItemKnown: true, shapeCanModify: true,
                                  hasInPlaceItemId: true, existingFetchFailed: false),
                       .disconnected)
        XCTAssertEqual(P.savePlan(connected: true, hasSsaCap: false, hasUpdateCap: false,
                                  hasNewFileCap: false, saveAsNew: false,
                                  shapeItemKnown: true, shapeCanModify: true,
                                  hasInPlaceItemId: true, existingFetchFailed: false),
                       .legacyAgentSetAppearance)
        XCTAssertEqual(P.savePlan(connected: true, hasSsaCap: true, hasUpdateCap: true,
                                  hasNewFileCap: true, saveAsNew: false,
                                  shapeItemKnown: true, shapeCanModify: false,
                                  hasInPlaceItemId: true, existingFetchFailed: false),
                       .refuseNoModify)
        XCTAssertEqual(P.savePlan(connected: true, hasSsaCap: true, hasUpdateCap: true,
                                  hasNewFileCap: true, saveAsNew: true,
                                  shapeItemKnown: true, shapeCanModify: false,
                                  hasInPlaceItemId: true, existingFetchFailed: false),
                       .createWearAndLinkCof)
        XCTAssertEqual(P.savePlan(connected: true, hasSsaCap: true, hasUpdateCap: true,
                                  hasNewFileCap: false, saveAsNew: false,
                                  shapeItemKnown: true, shapeCanModify: true,
                                  hasInPlaceItemId: true, existingFetchFailed: false),
                       .updateInPlace)
        XCTAssertEqual(P.savePlan(connected: true, hasSsaCap: true, hasUpdateCap: false,
                                  hasNewFileCap: false, saveAsNew: true,
                                  shapeItemKnown: false, shapeCanModify: false,
                                  hasInPlaceItemId: false, existingFetchFailed: false),
                       .missingCap(message: "This region does not advertise NewFileAgentInventory to save a new Shape."))
    }

    func testFailureStates() {
        XCTAssertEqual(SsaShapeSaveBakePolicy.failure(for: .refuseNoModify),
                       .failed(message: "Worn Shape is no-modify. Use Save as New Shape to create an editable copy.",
                               requiresSaveAsNew: true, retryable: false))
        XCTAssertEqual(SsaShapeSaveBakePolicy.bannerAction(
            for: SsaShapeSaveBakePolicy.failure(for: .refuseNoModify)!
        ), .saveAsNew)
        XCTAssertEqual(SsaShapeSaveBakePolicy.bannerAction(
            for: SsaShapeSaveBakePolicy.bakeAfterUploadFailed
        ), .retry)
    }

    func testTargetName() {
        XCTAssertEqual(SsaShapeSaveBakePolicy.targetName(
            itemName: nil, wornName: "Worn", assetName: "Asset",
            saveAsNew: true, newShapeName: "  Custom Tall Copy "
        ),
        "Custom Tall Copy")
        XCTAssertEqual(SsaShapeSaveBakePolicy.targetName(
            itemName: "Tall", wornName: nil, assetName: nil,
            saveAsNew: true, newShapeName: nil
        ), "Tall (Edited)")
        XCTAssertEqual(SsaShapeSaveBakePolicy.targetName(
            itemName: nil, wornName: nil, assetName: nil,
            saveAsNew: false, newShapeName: nil
        ), "My Shape")
    }

    func testBakeHttpMappingAndUiPolicy() {
        XCTAssertEqual(SsaShapeSaveBakePolicy.bakeHttpState(
            status: 200, versionMismatch: false, successFlag: true, errorText: ""
        ),
        .succeeded(message: "Appearance baked on grid"))
        XCTAssertEqual(SsaShapeSaveBakePolicy.bakeHttpState(
            status: 403, versionMismatch: false, successFlag: nil, errorText: ""
        ),
        .failed(message: "Grid bake request failed (HTTP 403). Please try again.",
                requiresSaveAsNew: false, retryable: false))
        XCTAssertFalse(SsaShapeSaveBakePolicy.saveControlsEnabled(
            state: .defaultBaking, connected: true
        ))
        XCTAssertFalse(SsaShapeSaveBakePolicy.rebakeEnabled(state: .defaultBaking))
        XCTAssertTrue(SsaShapeSaveBakePolicy.chipActions(slotCode: 0).editInShapeStudio)
        XCTAssertFalse(SsaShapeSaveBakePolicy.chipActions(slotCode: 0).takeOff)
        XCTAssertTrue(SsaShapeSaveBakePolicy.chipActions(slotCode: 4).takeOff)
        XCTAssertEqual(SsaShapeSaveBakePolicy.viewerAssetParam(isBodyPart: true), "bodypart_id")
        XCTAssertEqual(SsaShapeSaveBakePolicy.viewerAssetParam(isBodyPart: false), "clothing_id")
        XCTAssertEqual(SsaShapeSaveBakePolicy.minTouchTargetPt, 44)
    }

    func testChipActionsAndAssetTypesForAll17WearableSlots() {
        for slotCode in 0 ... 16 {
            let actions = SsaShapeSaveBakePolicy.chipActions(slotCode: slotCode)
            XCTAssertTrue(actions.editInShapeStudio, "Slot \(slotCode) should be editable")
            if slotCode <= 3 {
                XCTAssertFalse(actions.takeOff, "Mandatory body part \(slotCode) must not allow take-off")
                XCTAssertEqual(SsaShapeSaveBakePolicy.newAssetType(forSlotCode: slotCode), "bodypart")
                XCTAssertEqual(SsaShapeSaveBakePolicy.newAssetTypeCode(forSlotCode: slotCode), 13)
            } else {
                XCTAssertTrue(actions.takeOff, "Clothing/BoM slot \(slotCode) must allow take-off")
                XCTAssertEqual(SsaShapeSaveBakePolicy.newAssetType(forSlotCode: slotCode), "clothing")
                XCTAssertEqual(SsaShapeSaveBakePolicy.newAssetTypeCode(forSlotCode: slotCode), 5)
            }
        }
        XCTAssertFalse(SsaShapeSaveBakePolicy.chipActions(slotCode: 99).editInShapeStudio)
    }
}

final class ShapeSyncFallbackLabelsTests: XCTestCase {
    func testEnglishFallbacks() {
        XCTAssertEqual(
            ShapeSyncFallbackLabels.english
                .shapeSyncFailed,
            "Shape sync failed."
        )
        XCTAssertEqual(
            ShapeSyncFallbackLabels.english
                .rebakeUnavailable,
            "Rebake unavailable"
        )
    }

    func testResolveUsesLocalizedValues() {
        let labels = ShapeSyncFallbackLabels.resolve {
            $0 == L10n.Shell.Outfits.errorShapeSyncFailed
                ? "Form-Synchronisierung fehlgeschlagen."
                : "Neu backen nicht verfügbar"
        }
        XCTAssertEqual(
            labels.shapeSyncFailed,
            "Form-Synchronisierung fehlgeschlagen."
        )
        XCTAssertEqual(
            labels.rebakeUnavailable,
            "Neu backen nicht verfügbar"
        )
    }

    func testResolveDegradesPerFieldToEnglish() {
        for bad in ["", "  ",
                    "shell.outfits.error_shape_sync_failed",
                    "settings_outfits_error_shape_sync_failed",
                    "Shape sync %1$@ failed.",
                    "Shape sync {name} failed.",
                    "Shape sync failed.\u{0007}"] {
            let labels = ShapeSyncFallbackLabels
                .resolve { _ in bad }
            XCTAssertEqual(
                labels.shapeSyncFailed,
                ShapeSyncFallbackLabels.english
                    .shapeSyncFailed
            )
        }
        let mixed = ShapeSyncFallbackLabels.resolve {
            $0 == L10n.Shell.Outfits.errorShapeSyncFailed
                ? "Échec de la synchronisation de la forme."
                : "bom_layer_error_rebake_unavailable"
        }
        XCTAssertEqual(
            mixed.shapeSyncFailed,
            "Échec de la synchronisation de la forme."
        )
        XCTAssertEqual(
            mixed.rebakeUnavailable,
            ShapeSyncFallbackLabels.english
                .rebakeUnavailable
        )
    }

    func testTypedKeysAndAllKeys() {
        XCTAssertEqual(
            L10n.Shell.Outfits.errorShapeSyncFailed
                .rawValue,
            "shell.outfits.error_shape_sync_failed"
        )
        XCTAssertEqual(
            L10n.Shell.Outfits.errorRebakeUnavailable
                .rawValue,
            "shell.outfits.error_rebake_unavailable"
        )
        XCTAssertTrue(
            L10n.Shell.Outfits.allKeys.contains(
                L10n.Shell.Outfits.errorShapeSyncFailed
            )
        )
        XCTAssertTrue(
            L10n.Shell.Outfits.allKeys.contains(
                L10n.Shell.Outfits.errorRebakeUnavailable
            )
        )
    }
}

final class AppearanceXmlLabelsTests: XCTestCase {
    private func raw(_ key: String) -> String { key }

    func testErrorKindsStayDistinct() {
        let texts = [
            AppearanceXmlLabels.errorText(
                .emptyInput, resolved: raw
            ),
            AppearanceXmlLabels.errorText(
                .malformed, resolved: raw
            ),
            AppearanceXmlLabels.errorText(
                .tooLarge, resolved: raw
            ),
            AppearanceXmlLabels.errorText(
                .unsupportedVersion, resolved: raw
            ),
        ]
        XCTAssertEqual(Set(texts).count, texts.count)
        XCTAssertTrue(texts[2].contains("512 KB"))
        XCTAssertTrue(texts[3].contains("1.0"))
    }

    func testReadErrorReasonVerbatim() {
        let text = AppearanceXmlLabels.errorText(
            .readFailed(reason: "50% {count}"),
            resolved: raw
        )
        XCTAssertEqual(
            text, "Could not read shape XML: 50% {count}"
        )
    }

    func testCountsClampNegative() {
        let text = AppearanceXmlLabels.counts(
            changed: -3, unchanged: 5,
            locale: Locale(identifier: "en_US"),
            resolved: raw
        )
        XCTAssertEqual(text, "0 changed · 5 unchanged sliders")
    }

    func testApplyButtonCount() {
        let text = AppearanceXmlLabels.applyButton(
            changed: 12,
            locale: Locale(identifier: "en_US"),
            resolved: raw
        )
        XCTAssertEqual(text, "Apply to Draft (12)")
    }

    func testCategoryHeaderAndBlankRefusal() {
        XCTAssertEqual(
            AppearanceXmlLabels.categoryHeader(
                category: " Body ", changed: 2,
                locale: Locale(identifier: "en_US"),
                resolved: raw
            ),
            "Body (2 changed)"
        )
        XCTAssertNil(AppearanceXmlLabels.categoryHeader(
            category: "  ", changed: 2,
            locale: Locale(identifier: "en_US"),
            resolved: raw
        ))
    }

    func testDisclosureDirection() {
        XCTAssertEqual(
            AppearanceXmlLabels.disclosureLabel(
                category: "Head", expanded: true,
                resolved: raw
            ),
            "Collapse Head"
        )
        XCTAssertEqual(
            AppearanceXmlLabels.disclosureLabel(
                category: "Head", expanded: false,
                resolved: raw
            ),
            "Expand Head"
        )
    }

    func testUnpackNotOwnerAndBlankRefusal() {
        XCTAssertEqual(
            AppearanceXmlLabels.unpackNotOwner(
                name: "Box %1$s", resolved: raw
            ),
            "You do not have permission to unpack "
                + "\"Box %1$s\"."
        )
        XCTAssertNil(AppearanceXmlLabels.unpackNotOwner(
            name: "", resolved: raw
        ))
    }

    func testBadTemplateDegradesToEnglish() {
        let text = AppearanceXmlLabels.counts(
            changed: 1, unchanged: 2,
            locale: Locale(identifier: "en_US"),
            resolved: { _ in "{changed} %1$d" }
        )
        XCTAssertEqual(text, "1 changed · 2 unchanged sliders")
    }
}

// Session 1806: XML import sheet title/banner labels.
// English floors verbatim Android strings_settings.xml
// @2da8dc4e; catalog keys pre-existing x11.
final class AppearanceXmlSheetLabels1806Tests: XCTestCase {
    private func raw(_ key: String) -> String { key }

    func testEnglishFloorsVerbatimAndroid() {
        XCTAssertEqual(
            AppearanceXmlLabels.previewTitle(resolved: raw),
            "Import Shape Preview"
        )
        XCTAssertEqual(
            AppearanceXmlLabels.noModifyNotice(resolved: raw),
            "Worn shape is no-modify. Apply to preview, "
                + "then use Save as New Shape."
        )
        XCTAssertEqual(
            AppearanceXmlLabels.sexChangeNotice(
                toMale: true, resolved: raw
            ),
            "This XML changes avatar sex from Female to Male "
                + "and updates sex-specific sliders."
        )
        XCTAssertEqual(
            AppearanceXmlLabels.sexChangeNotice(
                toMale: false, resolved: raw
            ),
            "This XML changes avatar sex from Male to Female "
                + "and updates sex-specific sliders."
        )
        XCTAssertEqual(
            AppearanceXmlLabels.noChanges(resolved: raw),
            "All shape sliders in this XML file already "
                + "match your current draft."
        )
    }

    func testExportFailedCatalogAndFloor() {
        XCTAssertEqual(
            AppearanceXmlLabels.exportFailed(
                reason: "disk full", resolved: raw
            ),
            "Could not export shape XML: disk full"
        )
        XCTAssertEqual(
            AppearanceXmlLabels.exportFailed(
                reason: "disk full",
                resolved: { _ in "Export fehlgeschlagen: {reason}" }
            ),
            "Export fehlgeschlagen: disk full"
        )
        XCTAssertEqual(
            AppearanceXmlLabels.exportFailed(
                reason: "  ", resolved: { _ in "{reason} {reason}" }
            ),
            "Could not export shape XML: unknown"
        )
    }

    func testCatalogValueWinsAndBadValuesDegrade() {
        XCTAssertEqual(
            AppearanceXmlLabels.previewTitle(
                resolved: { _ in "Vorschau" }
            ),
            "Vorschau"
        )
        XCTAssertEqual(
            AppearanceXmlLabels.previewTitle(
                resolved: { _ in "  " }
            ),
            "Import Shape Preview"
        )
        XCTAssertEqual(
            AppearanceXmlLabels.noChanges(
                resolved: { _ in "{count} %1$d" }
            ),
            "All shape sliders in this XML file already "
                + "match your current draft."
        )
    }
}

// c953: preview-sheet labels resolve through the x11
// catalog (was identity in ShapeXmlImportPreviewSheet);
// slot templates from the catalog win, floors hold.
final class AppearanceXmlPreviewResolver953Tests: XCTestCase {
    func testCountsApplyCategoryDisclosureCatalogTemplates() {
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(
            AppearanceXmlLabels.counts(
                changed: 3, unchanged: 5, locale: locale,
                resolved: { _ in
                    "{changed} geaendert, {unchanged} gleich"
                }
            ),
            "3 geaendert, 5 gleich"
        )
        XCTAssertEqual(
            AppearanceXmlLabels.applyButton(
                changed: 2, locale: locale,
                resolved: { _ in "{count} uebernehmen" }
            ),
            "2 uebernehmen"
        )
        XCTAssertEqual(
            AppearanceXmlLabels.categoryHeader(
                category: "Body", changed: 2, locale: locale,
                resolved: { _ in "{category} ({changed})" }
            ),
            "Body (2)"
        )
        let expandKey = L10n.Shell.Outfits
            .appearanceXmlImportExpandCatCd.rawValue
        let collapseKey = L10n.Shell.Outfits
            .appearanceXmlImportCollapseCatCd.rawValue
        XCTAssertNotEqual(expandKey, collapseKey)
        XCTAssertEqual(
            AppearanceXmlLabels.disclosureLabel(
                category: "Body", expanded: false,
                resolved: {
                    $0 == expandKey ? "Oeffnen {category}" : $0
                }
            ),
            "Oeffnen Body"
        )
        XCTAssertEqual(
            AppearanceXmlLabels.disclosureLabel(
                category: "Body", expanded: true,
                resolved: {
                    $0 == collapseKey
                        ? "Schliessen {category}" : $0
                }
            ),
            "Schliessen Body"
        )
    }

    func testRawKeyResolverKeepsEnglishFloors() {
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(
            AppearanceXmlLabels.counts(
                changed: -1, unchanged: 0, locale: locale,
                resolved: { $0 }
            ),
            "0 changed \u{00B7} 0 unchanged sliders"
        )
        XCTAssertEqual(
            AppearanceXmlLabels.applyButton(
                changed: 1, locale: locale, resolved: { $0 }
            ),
            "Apply to Draft (1)"
        )
    }
}

final class ShapeImportDiffHoverText1812Tests: XCTestCase {
    private func diff(
        id: Int, before: Double, after: Double
    ) -> ShapeImportSliderDiff {
        ShapeImportSliderDiff(
            spec: ShapeSliderSpec(
                id: id, paramIndex: 248,
                label: "Hover", category: "Body"
            ),
            importedFloat: after,
            beforeNormalized: before,
            afterNormalized: after
        )
    }

    func testHoverDiffRendersSignedMetres() {
        // Android formatDiffSliderValue @7863bd09:
        // metres = -2 + normalized * 4.
        let d = diff(id: 11001, before: 0.5, after: 0.625)
        XCTAssertEqual(d.beforeText, "+0.00 m")
        XCTAssertEqual(d.afterText, "+0.50 m")
        let down = diff(id: 11001, before: 0.25, after: 0)
        XCTAssertEqual(down.beforeText, "-1.00 m")
        XCTAssertEqual(down.afterText, "-2.00 m")
        let top = diff(id: 11001, before: 1, after: 0.5)
        XCTAssertEqual(top.beforeText, "+2.00 m")
    }

    func testHoverDeadZoneReadsZero() {
        // |m| < 0.016 -> 0 (neutral bytes 127/128).
        let d = diff(
            id: 11001,
            before: 127.0 / 255.0, after: 128.0 / 255.0
        )
        XCTAssertEqual(d.beforeText, "+0.00 m")
        XCTAssertEqual(d.afterText, "+0.00 m")
    }

    func testNonHoverDiffStaysPercent() {
        let d = diff(id: 80, before: 0.004, after: 0.996)
        XCTAssertEqual(d.beforeText, "0%")
        XCTAssertEqual(d.afterText, "100%")
        let mid = diff(id: 646, before: 0.5, after: 0.25)
        XCTAssertEqual(mid.beforeText, "50%")
        XCTAssertEqual(mid.afterText, "25%")
    }
}

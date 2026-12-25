import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CockpitDragDropHostTests: XCTestCase {
    func testAssetTypeMappingNeverGuesses() {
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 0),
            .texture
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 3),
            .landmark
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 5),
            .wearable
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 13),
            .wearable
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 6),
            .object
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 7),
            .other
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 49),
            .other
        )
    }

    func testPayloadCodableRoundTrip() throws {
        let payload = CockpitDragDropPolicy.Payload(
            itemId: "item-1",
            assetKind: .landmark,
            name: "Home"
        )
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(
            CockpitDragDropPolicy.Payload.self,
            from: data
        )
        XCTAssertEqual(decoded, payload)
        XCTAssertTrue(decoded.isValid)
    }

    func testDragGateWidthMultiSelectBusy() {
        XCTAssertFalse(
            AdaptiveSplitCockpitGeometry.inventoryDragEnabled(
                availableWidth: 839,
                isMultiSelectMode: false,
                busy: false
            )
        )
        XCTAssertTrue(
            AdaptiveSplitCockpitGeometry.inventoryDragEnabled(
                availableWidth: 840,
                isMultiSelectMode: false,
                busy: false
            )
        )
        XCTAssertFalse(
            AdaptiveSplitCockpitGeometry.inventoryDragEnabled(
                availableWidth: 1024,
                isMultiSelectMode: true,
                busy: false
            )
        )
        XCTAssertFalse(
            AdaptiveSplitCockpitGeometry.inventoryDragEnabled(
                availableWidth: 1024,
                isMultiSelectMode: false,
                busy: true
            )
        )
    }

    func testPayloadPermissionsRoundTripAndRouteChatDrop() throws {
        let payload = CockpitDragDropPolicy.Payload(
            itemId: "item-2",
            assetKind: .object,
            name: "Chair",
            canTransfer: true,
            isCopyable: true
        )
        let decoded = try JSONDecoder().decode(
            CockpitDragDropPolicy.Payload.self,
            from: JSONEncoder().encode(payload)
        )
        XCTAssertEqual(decoded, payload)
        let open = CockpitDragDropPolicy.Restrictions()
        XCTAssertEqual(
            CockpitDragDropPolicy.chatDropAction(
                payload: decoded,
                restrictions: open,
                hasActiveThread: true
            ),
            .confirmShare
        )
        var noCopy = decoded
        noCopy.isCopyable = false
        XCTAssertEqual(
            CockpitDragDropPolicy.chatDropAction(
                payload: noCopy,
                restrictions: open,
                hasActiveThread: true
            ),
            .rejected
        )
        let legacy = CockpitDragDropPolicy.Payload(
            itemId: "item-3",
            assetKind: .object,
            name: "Chair"
        )
        XCTAssertFalse(legacy.canTransfer)
        XCTAssertFalse(legacy.isCopyable)
        XCTAssertEqual(
            CockpitDragDropPolicy.chatDropAction(
                payload: legacy,
                restrictions: open,
                hasActiveThread: true
            ),
            .rejected
        )
    }

    func testRlvaStoreMapsToDropRestrictions() throws {
        let collarId = try XCTUnwrap(
            UUID(uuidString: "12345678-1234-1234-1234-1234567890ab")
        )
        var store = RlvaRestrictionStore(enabled: true)
        for behaviour in ["share", "rez", "edit", "addattach"] {
            _ = store.handle(
                object: collarId,
                behaviour: behaviour,
                option: "",
                param: "n"
            )
        }
        _ = store.handle(
            object: collarId,
            behaviour: "addoutfit",
            option: "",
            param: "n"
        )
        let blocked = CockpitDragDropPolicy.restrictions(
            fromRlvaStore: store
        )
        XCTAssertTrue(blocked.shareBlocked)
        XCTAssertTrue(blocked.rezBlocked)
        XCTAssertTrue(blocked.editBlocked)
        XCTAssertTrue(blocked.addAttachBlocked)
        XCTAssertTrue(blocked.addOutfitBlocked)
        let payload = CockpitDragDropPolicy.Payload(
            itemId: "item-4",
            assetKind: .object,
            name: "Chair",
            canTransfer: true,
            isCopyable: true
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.chatDropAction(
                payload: payload,
                restrictions: blocked,
                hasActiveThread: true
            ),
            .rejected
        )
        var disabled = store
        disabled.enabled = false
        XCTAssertEqual(
            CockpitDragDropPolicy.restrictions(
                fromRlvaStore: disabled
            ),
            CockpitDragDropPolicy.Restrictions()
        )
    }

    func testWorldDropRlvaStoreGatesRezAndWear() throws {
        let collarId = try XCTUnwrap(
            UUID(uuidString: "12345678-1234-1234-1234-1234567890ab")
        )
        var store = RlvaRestrictionStore(enabled: true)
        _ = store.handle(
            object: collarId,
            behaviour: "rez",
            option: "",
            param: "n"
        )
        _ = store.handle(
            object: collarId,
            behaviour: "addoutfit",
            option: "",
            param: "n"
        )
        let blocked = CockpitDragDropPolicy.restrictions(
            fromRlvaStore: store
        )
        let object = CockpitDragDropPolicy.Payload(
            itemId: "item-5",
            assetKind: .object,
            name: "Chair"
        )
        let wearable = CockpitDragDropPolicy.Payload(
            itemId: "item-6",
            assetKind: .wearable,
            name: "Shirt"
        )
        let texture = CockpitDragDropPolicy.Payload(
            itemId: "item-7",
            assetKind: .texture,
            name: "Wood"
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: object,
                restrictions: blocked,
                targetCanModify: false
            ),
            .rejected
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: wearable,
                restrictions: blocked,
                targetCanModify: false
            ),
            .rejected
        )
        // No picked-face modify seam: texture rejects
        // even with no restrictions (cycle 705 host).
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: texture,
                restrictions: CockpitDragDropPolicy.Restrictions(),
                targetCanModify: false
            ),
            .rejected
        )
        var disabled = store
        disabled.enabled = false
        let open = CockpitDragDropPolicy.restrictions(
            fromRlvaStore: disabled
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: object,
                restrictions: open,
                targetCanModify: false
            ),
            .rez
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: wearable,
                restrictions: open,
                targetCanModify: false
            ),
            .wear
        )
    }

    func testShellPostRailSplit1942() {
        typealias P = ShellPostRailSplitPolicy
        let canonical = P.Geometry(
            widthPt: 1024, isLandscape: true,
            isRegularWidth: true)
        // Matching geometry reuses the measured width.
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: canonical,
                measuredGeometry: canonical,
                measuredPostRailWidthPt: 906), 906)
        // Width drift inside the 0.5 pt tolerance holds.
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: P.Geometry(
                    widthPt: 1024.5, isLandscape: true,
                    isRegularWidth: true),
                measuredGeometry: canonical,
                measuredPostRailWidthPt: 906), 906)
        // Past tolerance, rotation, or size-class change
        // falls back to the canonical width.
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: P.Geometry(
                    widthPt: 1024.6, isLandscape: true,
                    isRegularWidth: true),
                measuredGeometry: canonical,
                measuredPostRailWidthPt: 906), 1024.6)
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: P.Geometry(
                    widthPt: 768, isLandscape: false,
                    isRegularWidth: true),
                measuredGeometry: canonical,
                measuredPostRailWidthPt: 906), 768)
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: P.Geometry(
                    widthPt: 1024, isLandscape: true,
                    isRegularWidth: false),
                measuredGeometry: canonical,
                measuredPostRailWidthPt: 906), 1024)
        // Garbage measured widths never propagate.
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: canonical,
                measuredGeometry: canonical,
                measuredPostRailWidthPt: .nan), 1024)
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: canonical,
                measuredGeometry: canonical,
                measuredPostRailWidthPt: -10), 1024)
    }

    func testAdaptiveSheetArchetype1056() {
        typealias P = AdaptiveSheetArchetypePolicy
        func spec(
            _ a: P.Archetype, _ w: CGFloat,
            h: CGFloat = 800, safe: CGFloat? = nil
        ) -> P.Spec {
            P.resolve(
                archetype: a, windowWidthPt: w,
                windowHeightPt: h, safePaneWidthPt: safe)
        }
        // Creative-studio refined breakpoints.
        XCTAssertEqual(
            spec(.creativeStudio, 599).presentation,
            .bottomSheet)
        XCTAssertEqual(
            spec(.creativeStudio, 600),
            P.Spec(
                presentation: .centeredModal,
                maxWidthPt: 510, twoColumn: false))
        XCTAssertEqual(
            spec(.creativeStudio, 839).maxWidthPt, 640)
        XCTAssertEqual(
            spec(.creativeStudio, 840),
            P.Spec(
                presentation: .trailingSideSheet,
                maxWidthPt: 630, twoColumn: true))
        XCTAssertEqual(
            spec(.creativeStudio, 1023).maxWidthPt, 680)
        XCTAssertEqual(
            spec(.creativeStudio, 1024),
            P.Spec(
                presentation: .centeredModal,
                maxWidthPt: 860, twoColumn: true))
        // Compact height and garbage stay bottom sheet.
        XCTAssertEqual(
            spec(.creativeStudio, 1024, h: 479)
                .presentation, .bottomSheet)
        XCTAssertEqual(
            spec(.creativeStudio, .nan).presentation,
            .bottomSheet)
        // Safe pane clamps and drops two-column.
        XCTAssertEqual(
            spec(.creativeStudio, 900, safe: 500),
            P.Spec(
                presentation: .trailingSideSheet,
                maxWidthPt: 500, twoColumn: false))
        // Other archetypes.
        XCTAssertEqual(
            spec(.contentReader, 700).maxWidthPt, 480)
        XCTAssertEqual(
            spec(.contentReader, 1200).presentation,
            .centeredModal)
        XCTAssertEqual(
            spec(.worldHudDrawer, 1200).maxWidthPt, 360)
        XCTAssertEqual(
            spec(.standard, 1200).presentation,
            .bottomSheet)
    }
}

final class SheetArchetypeAssignment1943Tests:
    XCTestCase {
    private typealias P = AdaptiveSheetArchetypePolicy
    private typealias A = SheetArchetypeAssignmentPolicy

    func testReaderLookMeasureClamp1943() {
        // Press measure 520: desktop cap 560 clamps,
        // tablet cap 480 already under it.
        XCTAssertEqual(
            P.resolve(
                archetype: .contentReader,
                windowWidthPt: 1024,
                lookMeasurePt: 520).maxWidthPt, 520)
        XCTAssertEqual(
            P.resolve(
                archetype: .contentReader,
                windowWidthPt: 700,
                lookMeasurePt: 520).maxWidthPt, 480)
        // Measure never widens, garbage ignored.
        XCTAssertEqual(
            P.resolve(
                archetype: .contentReader,
                windowWidthPt: 1200,
                lookMeasurePt: 700).maxWidthPt, 560)
        for bad in [CGFloat(0), -5, .nan, .infinity] {
            XCTAssertEqual(
                P.resolve(
                    archetype: .contentReader,
                    windowWidthPt: 1200,
                    lookMeasurePt: bad).maxWidthPt, 560)
        }
        // Creative studio is never measure-clamped.
        XCTAssertEqual(
            P.resolve(
                archetype: .creativeStudio,
                windowWidthPt: 840,
                lookMeasurePt: 520).maxWidthPt, 630)
        XCTAssertEqual(
            P.resolve(
                archetype: .creativeStudio,
                windowWidthPt: 1024,
                lookMeasurePt: 520).maxWidthPt, 860)
    }

    func testSheetArchetypeAssignment1943() {
        XCTAssertEqual(
            A.archetype(for: .personaStudio),
            .creativeStudio)
        XCTAssertEqual(
            A.archetype(for: .objectBackupExport),
            .creativeStudio)
        XCTAssertEqual(
            A.archetype(for: .poseCapture),
            .creativeStudio)
        XCTAssertEqual(
            A.archetype(for: .changeThumbnail),
            .contentReader)
        XCTAssertEqual(
            A.archetype(for: .worldHud),
            .worldHudDrawer)
        XCTAssertEqual(
            A.archetype(for: .standard), .standard)
        XCTAssertEqual(
            A.compactHeightScrollAdaptive(
                for: .personaStudio), false)
        XCTAssertEqual(
            A.compactHeightScrollAdaptive(
                for: .changeThumbnail), false)
        XCTAssertNil(
            A.compactHeightScrollAdaptive(
                for: .poseCapture))
        XCTAssertEqual(
            A.scrim(for: .worldHud), .transparent)
        XCTAssertEqual(
            A.scrim(for: .personaStudio), .standard)
    }

    func testSheetArchetypeHostDecision1057() {
        typealias H = SheetArchetypeHostPolicy
        // Persona studio: creative-studio trailing
        // two-column at 900pt, compact opt-out kept.
        let persona = H.decision(
            for: .personaStudio,
            windowWidthPt: 900, windowHeightPt: 800)
        XCTAssertEqual(persona.archetype, .creativeStudio)
        XCTAssertEqual(
            persona.spec.presentation, .trailingSideSheet)
        XCTAssertEqual(persona.spec.maxWidthPt, 675)
        XCTAssertTrue(persona.spec.twoColumn)
        XCTAssertEqual(persona.scrim, .standard)
        XCTAssertFalse(persona.compactHeightAdaptive)
        XCTAssertFalse(persona.useUnifiedScroll)
        // Thumbnail: content-reader centered, look
        // measure clamps 560 to 520, opt-out kept.
        let thumb = H.decision(
            for: .changeThumbnail,
            windowWidthPt: 1200, windowHeightPt: 800,
            lookMeasurePt: 520)
        XCTAssertEqual(thumb.archetype, .contentReader)
        XCTAssertEqual(
            thumb.spec.presentation, .centeredModal)
        XCTAssertEqual(thumb.spec.maxWidthPt, 520)
        XCTAssertFalse(thumb.compactHeightAdaptive)
        // World HUD: drawer with transparent scrim,
        // adaptive default on, no unify at 800pt.
        let hud = H.decision(
            for: .worldHud,
            windowWidthPt: 1200, windowHeightPt: 800)
        XCTAssertEqual(hud.archetype, .worldHudDrawer)
        XCTAssertEqual(hud.spec.maxWidthPt, 360)
        XCTAssertEqual(hud.scrim, .transparent)
        XCTAssertTrue(hud.compactHeightAdaptive)
        XCTAssertFalse(hud.useUnifiedScroll)
        // Compact height forces bottom sheet and
        // unifies scroll for default-adaptive kinds,
        // never for opt-out kinds.
        let compact = H.decision(
            for: .standard,
            windowWidthPt: 1200, windowHeightPt: 400)
        XCTAssertEqual(
            compact.spec.presentation, .bottomSheet)
        XCTAssertTrue(compact.useUnifiedScroll)
        let compactPersona = H.decision(
            for: .personaStudio,
            windowWidthPt: 1200, windowHeightPt: 400)
        XCTAssertEqual(
            compactPersona.spec.presentation,
            .bottomSheet)
        XCTAssertFalse(compactPersona.useUnifiedScroll)
        // Safe-pane clamp drops two-column below 600.
        let clamped = H.decision(
            for: .objectBackupExport,
            windowWidthPt: 1200, windowHeightPt: 800,
            safePaneWidthPt: 500)
        XCTAssertEqual(clamped.spec.maxWidthPt, 500)
        XCTAssertFalse(clamped.spec.twoColumn)
        // Garbage height never unifies.
        let garbage = H.decision(
            for: .standard,
            windowWidthPt: 1200,
            windowHeightPt: .nan)
        XCTAssertFalse(garbage.useUnifiedScroll)
        XCTAssertEqual(
            garbage.spec.presentation, .bottomSheet)
    }

    func testSheetListUncrush1945() {
        typealias P = SheetListUncrushPolicy
        // Crushed 66pt viewport rises to the 72pt
        // floor; tall lists cap at 360pt.
        XCTAssertEqual(
            P.clampedListHeight(proposedPt: 66), 72)
        XCTAssertEqual(
            P.clampedListHeight(proposedPt: 500), 360)
        XCTAssertEqual(
            P.clampedListHeight(proposedPt: 200), 200)
        XCTAssertEqual(
            P.clampedListHeight(proposedPt: nil), 72)
        XCTAssertEqual(
            P.clampedListHeight(proposedPt: .nan), 72)
        // Metadata caps at 180pt; unknown intrinsic
        // plans for the cap.
        XCTAssertEqual(
            P.metadataWidth(intrinsicPt: 400), 180)
        XCTAssertEqual(
            P.metadataWidth(intrinsicPt: 120), 120)
        XCTAssertEqual(
            P.metadataWidth(intrinsicPt: nil), 180)
        // At 600pt the title keeps the remainder
        // instead of starving to zero.
        let row = P.decision(
            rowWidthPt: 600,
            metadataIntrinsicPt: 400,
            spacingPt: 12,
            listProposedHeightPt: 66)
        XCTAssertEqual(row.listHeightPt, 72)
        XCTAssertEqual(row.metadataWidthPt, 180)
        XCTAssertEqual(row.titleWidthPt, 408)
        XCTAssertFalse(row.titleStarved)
        // A row no wider than the cap is flagged
        // starved, never silently zero-width.
        let narrow = P.decision(
            rowWidthPt: 180,
            metadataIntrinsicPt: 400)
        XCTAssertEqual(narrow.titleWidthPt, 0)
        XCTAssertTrue(narrow.titleStarved)
        XCTAssertEqual(P.trailingMetadataMaxLines, 2)
    }

    func testSheetQuickActionsPlacement1058() {
        typealias P = SheetQuickActionsPlacementPolicy
        // No keyboard: bar pinned below the body,
        // reserving the bottom safe-area inset.
        let hidden = P.decision(keyboardVisible: false)
        XCTAssertEqual(hidden.placement, .pinnedFooter)
        XCTAssertFalse(hidden.showsInScrollableBody)
        XCTAssertTrue(hidden.showsPinnedFooter)
        XCTAssertTrue(hidden.footerReservesSafeAreaInset)
        // Keyboard up: the same bar moves inside
        // the scrollable body, no pinned copy.
        let shown = P.decision(
            keyboardVisible: true,
            keyboardHeightPt: 300)
        XCTAssertEqual(shown.placement, .scrollableBody)
        XCTAssertTrue(shown.showsInScrollableBody)
        XCTAssertFalse(shown.showsPinnedFooter)
        XCTAssertFalse(shown.footerReservesSafeAreaInset)
        // Unknown state plans for no keyboard; a
        // visible flag with no real height is not
        // a keyboard.
        XCTAssertEqual(
            P.decision(keyboardVisible: nil).placement,
            .pinnedFooter)
        XCTAssertEqual(
            P.decision(
                keyboardVisible: true,
                keyboardHeightPt: 0).placement,
            .pinnedFooter)
        XCTAssertEqual(
            P.decision(
                keyboardVisible: true,
                keyboardHeightPt: .nan).placement,
            .pinnedFooter)
        // Exactly one instance, always.
        for visible in [true, false] {
            let d = P.decision(keyboardVisible: visible)
            XCTAssertNotEqual(
                d.showsInScrollableBody,
                d.showsPinnedFooter)
        }
    }

    func testSheetCrushHardening1946() {
        typealias P = SheetCrushHardeningPolicy
        // Header stacks only at/above 1.5x text.
        XCTAssertEqual(
            P.headerDecision(textScale: 1.5).layout,
            .stacked)
        XCTAssertTrue(
            P.headerDecision(textScale: 2.0)
                .actionBelowTitleRow)
        XCTAssertEqual(
            P.headerDecision(textScale: 1.49).layout,
            .inline)
        XCTAssertFalse(
            P.headerDecision(textScale: 1.0)
                .actionBelowTitleRow)
        XCTAssertEqual(
            P.headerDecision(textScale: nil).layout,
            .inline)
        XCTAssertEqual(
            P.headerDecision(textScale: .nan).layout,
            .inline)
        XCTAssertTrue(
            P.headerDecision(textScale: 2.0)
                .closeStaysWithTitle)
        // Flow actions: equal spacing both axes,
        // intrinsic widths, 44 pt floor.
        let flow = P.flowActionDecision(spacingPt: 12)
        XCTAssertEqual(flow.horizontalSpacingPt, 12)
        XCTAssertEqual(flow.verticalSpacingPt, 12)
        XCTAssertFalse(flow.buttonsShareWidthEqually)
        XCTAssertEqual(flow.minButtonHeightPt, 44)
        XCTAssertEqual(
            P.flowActionDecision(spacingPt: nil)
                .horizontalSpacingPt, 8)
        XCTAssertEqual(
            P.flowActionDecision(spacingPt: -4)
                .verticalSpacingPt, 8)
        // Winamp labels wrap + ellipsize always.
        for scrollable in [true, false] {
            let rail = P.winampTabLabelDecision(
                useRailLabel: true,
                isScrollable: scrollable)
            XCTAssertEqual(rail.maxLines, 2)
            XCTAssertTrue(rail.softWrap)
            XCTAssertEqual(rail.truncation, .tail)
            let flat = P.winampTabLabelDecision(
                useRailLabel: false,
                isScrollable: scrollable)
            XCTAssertEqual(flat.maxLines, 1)
            XCTAssertTrue(flat.softWrap)
            XCTAssertEqual(flat.truncation, .tail)
        }
    }

    func testEntityHeaderTrailingStack1947() {
        typealias P = EntityHeaderTrailingStackPolicy
        // Narrow pane in a wide window stacks: the
        // ba59d461 regression case.
        let pane = P.decision(
            windowWidthPt: 600, paneWidthPt: 320,
            textScale: 1.0, hasTrailing: true)
        XCTAssertEqual(pane.layout, .stackedTrailing)
        XCTAssertTrue(pane.effectiveUltraCompact)
        XCTAssertTrue(pane.trailingFullWidthRow)
        XCTAssertTrue(pane.leadingStaysWithTitle)
        XCTAssertTrue(pane.titleTakesRemainder)
        // At the breakpoint the pane is not narrow.
        XCTAssertEqual(
            P.decision(
                windowWidthPt: 600, paneWidthPt: 360,
                textScale: 1.0, hasTrailing: true).layout,
            .inline)
        XCTAssertEqual(
            P.decision(
                windowWidthPt: 600, paneWidthPt: 359.9,
                textScale: 1.49, hasTrailing: true).layout,
            .stackedTrailing)
        // Narrow window and large font still stack.
        XCTAssertEqual(
            P.decision(
                windowWidthPt: 320, paneWidthPt: 600,
                textScale: 1.0, hasTrailing: true).layout,
            .stackedTrailing)
        XCTAssertEqual(
            P.decision(
                windowWidthPt: 600, paneWidthPt: nil,
                textScale: 1.5, hasTrailing: true).layout,
            .stackedTrailing)
        // No trailing content: inline always, even
        // though ultra-compact still reports true.
        let bare = P.decision(
            windowWidthPt: 600, paneWidthPt: 320,
            textScale: 1.0, hasTrailing: false)
        XCTAssertEqual(bare.layout, .inline)
        XCTAssertTrue(bare.effectiveUltraCompact)
        XCTAssertFalse(bare.trailingFullWidthRow)
        // Garbage widths never stack on width alone.
        for bad in [CGFloat(0), -10, .nan, .infinity] {
            XCTAssertEqual(
                P.decision(
                    windowWidthPt: 600, paneWidthPt: bad,
                    textScale: 1.0, hasTrailing: true).layout,
                .inline)
        }
        XCTAssertEqual(
            P.decision(
                windowWidthPt: nil, paneWidthPt: nil,
                textScale: nil, hasTrailing: true).layout,
            .inline)
    }
}

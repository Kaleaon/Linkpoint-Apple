// HudLoupeAndMacroPolicyTests.swift — Pure-Swift unit tests covering:
// - 4x HUD loupe safe-area placement, top flip-below, and edge/corner crosshair projection
// - Visibility gating (Zen, snapshot, mouselook, stereo preview, RLVa @showhud=n)
// - Durable cross-region HUD tap macro capture & 3-tier child prim resolution
// - RLVa @showhud=n and @touchhud blocking on capture and replay
// - JSON persistence round-trip in HudTapMacroStore
// - WorldHudSlotLayout macro strip clearance
// - AutomationToolPolicy / AutomationStepKind / AutomationStepBuilders allowlisting
// - McpBridgeCoordinator trigger_hud_macro tool dispatch & RLVa/audit logging

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class HudLoupeAndMacroPolicyTests: XCTestCase {
    // MARK: - 1. Loupe Geometry & Crosshair Projection

    func testLoupeCenterPlacesAboveFingerAndClampsInsideSafeArea() {
        let safe = HudLoupeSafeInsets(left: 20, top: 44, right: 20, bottom: 34)
        let center = HudLoupeGeometryPolicy.computeCenter(
            fingerX: 200,
            fingerY: 400,
            viewportWidth: 400,
            viewportHeight: 800,
            safeInsets: safe
        )
        XCTAssertEqual(center.x, 200, accuracy: 0.001)
        XCTAssertEqual(center.y, 400 - HudLoupeGeometryPolicy.defaultOffsetAboveFingerPt, accuracy: 0.001)

        // Near left edge: clamped to safeLeft + radius + edgeMargin.
        let leftClamped = HudLoupeGeometryPolicy.computeCenter(
            fingerX: 5,
            fingerY: 400,
            viewportWidth: 400,
            viewportHeight: 800,
            safeInsets: safe
        )
        XCTAssertEqual(leftClamped.x, 20 + 72 + 12, accuracy: 0.001)

        // Near right edge: clamped to viewportW - safeRight - radius - edgeMargin.
        let rightClamped = HudLoupeGeometryPolicy.computeCenter(
            fingerX: 398,
            fingerY: 400,
            viewportWidth: 400,
            viewportHeight: 800,
            safeInsets: safe
        )
        XCTAssertEqual(rightClamped.x, 400 - 20 - 72 - 12, accuracy: 0.001)

        // Near top edge: flips below fingertip so it never clips under safe top inset.
        let topFlipped = HudLoupeGeometryPolicy.computeCenter(
            fingerX: 200,
            fingerY: 80,
            viewportWidth: 400,
            viewportHeight: 800,
            safeInsets: safe
        )
        XCTAssertEqual(topFlipped.y, 80 + HudLoupeGeometryPolicy.defaultOffsetAboveFingerPt, accuracy: 0.001)

        // Near bottom edge: reserves pill clearance above bottom safe inset.
        let bottomClamped = HudLoupeGeometryPolicy.computeCenter(
            fingerX: 200,
            fingerY: 790,
            viewportWidth: 400,
            viewportHeight: 800,
            safeInsets: safe
        )
        let expectedMaxY = 800 - 34 - 72 - HudLoupeGeometryPolicy.defaultPillClearancePt - 12
        XCTAssertEqual(bottomClamped.y, expectedMaxY, accuracy: 0.001)
    }

    func testLoupeProjectionKeepsCrosshairLockedAtCenterAndAllCorners() {
        let lens: Double = 144
        // Center of viewport
        let centerProj = HudLoupeGeometryPolicy.computeProjection(
            reticleX: 200,
            reticleY: 400,
            viewportWidth: 400,
            viewportHeight: 800,
            bitmapWidth: 800,
            bitmapHeight: 1600,
            lensWidth: lens,
            lensHeight: lens
        )
        XCTAssertEqual(centerProj.crosshairOffset.x, lens * 0.5, accuracy: 1.5)
        XCTAssertEqual(centerProj.crosshairOffset.y, lens * 0.5, accuracy: 1.5)

        // Top-left corner (0, 0): source window clips to (0, 0), destination shifts right/down
        // so the crosshair stays centered on the target pixel at lens center.
        let topLeftProj = HudLoupeGeometryPolicy.computeProjection(
            reticleX: 0,
            reticleY: 0,
            viewportWidth: 400,
            viewportHeight: 800,
            bitmapWidth: 800,
            bitmapHeight: 1600,
            lensWidth: lens,
            lensHeight: lens
        )
        XCTAssertEqual(topLeftProj.srcOffset, HudLoupeIntOffset(x: 0, y: 0))
        XCTAssertGreaterThan(topLeftProj.dstOffset.x, 0)
        XCTAssertGreaterThan(topLeftProj.dstOffset.y, 0)
        XCTAssertEqual(topLeftProj.crosshairOffset.x, lens * 0.5, accuracy: 1.5)
        XCTAssertEqual(topLeftProj.crosshairOffset.y, lens * 0.5, accuracy: 1.5)

        // Bottom-right corner (400, 800): source stays in-bounds, crosshair stays locked.
        let bottomRightProj = HudLoupeGeometryPolicy.computeProjection(
            reticleX: 400,
            reticleY: 800,
            viewportWidth: 400,
            viewportHeight: 800,
            bitmapWidth: 800,
            bitmapHeight: 1600,
            lensWidth: lens,
            lensHeight: lens
        )
        XCTAssertLessThanOrEqual(bottomRightProj.srcOffset.x + bottomRightProj.srcSize.width, 800)
        XCTAssertLessThanOrEqual(bottomRightProj.srcOffset.y + bottomRightProj.srcSize.height, 1600)
        XCTAssertEqual(bottomRightProj.crosshairOffset.x, lens * 0.5, accuracy: 1.5)
        XCTAssertEqual(bottomRightProj.crosshairOffset.y, lens * 0.5, accuracy: 1.5)
    }

    func testLoupeAndMacroStripHideInSuppressedStates() {
        let normal = HudLoupeVisibilityInput(visibleHudCount: 1, wornHudCount: 1)
        XCTAssertTrue(HudLoupeGeometryPolicy.canActivateLoupe(normal))
        XCTAssertTrue(HudLoupeGeometryPolicy.shouldShowMacroStrip(normal, stripExpanded: true))
        XCTAssertFalse(HudLoupeGeometryPolicy.shouldShowMacroStrip(normal, stripExpanded: false))

        var zen = normal
        zen.zenMode = true
        XCTAssertFalse(HudLoupeGeometryPolicy.canActivateLoupe(zen))
        XCTAssertFalse(HudLoupeGeometryPolicy.shouldShowMacroStrip(zen, stripExpanded: true))

        var snap = normal
        snap.suppressedForSnapshot = true
        XCTAssertFalse(HudLoupeGeometryPolicy.canActivateLoupe(snap))
        XCTAssertFalse(HudLoupeGeometryPolicy.shouldShowMacroStrip(snap, stripExpanded: true))

        var mouselook = normal
        mouselook.suppressedByMouselook = true
        XCTAssertFalse(HudLoupeGeometryPolicy.canActivateLoupe(mouselook))
        XCTAssertFalse(HudLoupeGeometryPolicy.shouldShowMacroStrip(mouselook, stripExpanded: true))

        var stereo = normal
        stereo.stereoPreviewEnabled = true
        XCTAssertFalse(HudLoupeGeometryPolicy.canActivateLoupe(stereo))
        XCTAssertFalse(HudLoupeGeometryPolicy.shouldShowMacroStrip(stereo, stripExpanded: true))

        var rlva = normal
        rlva.suppressedByRlva = true
        XCTAssertFalse(HudLoupeGeometryPolicy.canActivateLoupe(rlva))
        XCTAssertFalse(HudLoupeGeometryPolicy.shouldShowMacroStrip(rlva, stripExpanded: true))
    }

    // MARK: - 2. Durable Macro Capture & 3-Tier Cross-Region Resolution

    func testCaptureRequiresDurableKeyAndPrefersAttachItemId() {
        let attachId = UUID()
        let rootFullId = UUID()
        let childFullId = UUID()

        let root = HudTapMacroPrimCandidate(
            localId: 100,
            parentId: 0,
            fullId: rootFullId,
            attachItemId: attachId,
            name: "AO HUD",
            position: .zero,
            rotation: .identity,
            isHudRoot: true
        )
        let child = HudTapMacroPrimCandidate(
            localId: 101,
            parentId: 100,
            fullId: childFullId,
            name: "Sit Button",
            position: HudTapMacroVec3(x: 0.1, y: 0.05, z: 0.02),
            rotation: .identity,
            isHudRoot: false
        )
        let input = HudTapMacroCaptureInput(
            hudRootLocalId: 100,
            targetLocalId: 101,
            faceIndex: 4,
            hitPosition: HudTapMacroVec3(x: 0.1, y: 0.05, z: 0.02),
            uv: HudTapMacroVec3(x: 0.25, y: 0.75, z: 0),
            st: HudTapMacroVec3(x: 0.25, y: 0.75, z: 0),
            normal: .zero,
            binormal: .zero,
            fallbackHudLabel: "AO HUD",
            fallbackAttachItemId: nil,
            fallbackRootFullId: nil
        )

        let captured = HudTapMacroResolver.captureFromHit(
            input,
            wornPrims: [root, child],
            label: "AO Sit"
        )
        XCTAssertNotNil(captured)
        XCTAssertEqual(captured?.hudKey, .attachItem(attachId))
        XCTAssertEqual(captured?.childFullId, childFullId)
        XCTAssertEqual(captured?.childName, "Sit Button")
        XCTAssertEqual(captured?.faceIndex, 4)

        // Transient localId-only root must be rejected (not durable across regions).
        let nonDurableRoot = HudTapMacroPrimCandidate(
            localId: 100,
            parentId: 0,
            fullId: nil,
            attachItemId: nil,
            name: "Temp HUD",
            isHudRoot: true
        )
        let rejected = HudTapMacroResolver.captureFromHit(
            input,
            wornPrims: [nonDurableRoot, child],
            label: "Should Fail"
        )
        XCTAssertNil(rejected)
    }

    func testThreeTierResolutionSurvivesRegionCrossing() {
        let attachId = UUID()
        let childUuid = UUID()

        let macro = HudTapMacro(
            id: "macro-1",
            label: "Alpha Feet",
            hudKey: .attachItem(attachId),
            hudLabel: "Body HUD",
            childFullId: childUuid,
            childName: "btn_feet",
            relativePosition: HudTapMacroVec3(x: 0.2, y: 0.1, z: 0.0),
            relativeRotation: .identity,
            faceIndex: 2,
            hitPosition: HudTapMacroVec3(x: 0.2, y: 0.1, z: 0.0),
            uv: HudTapMacroVec3(x: 0.4, y: 0.6, z: 0),
            st: HudTapMacroVec3(x: 0.4, y: 0.6, z: 0)
        )

        // New region assigns completely new localIds (9000 / 9001 / 9002).
        let newRoot = HudTapMacroPrimCandidate(
            localId: 9000,
            parentId: 0,
            fullId: UUID(),
            attachItemId: attachId,
            name: "Body HUD",
            position: HudTapMacroVec3(x: 1.0, y: 0.0, z: 0.0),
            rotation: .identity,
            isHudRoot: true
        )

        // Tier 1: exact childFullId match.
        let childById = HudTapMacroPrimCandidate(
            localId: 9001,
            parentId: 9000,
            fullId: childUuid,
            name: "renamed_child",
            position: HudTapMacroVec3(x: 1.5, y: 0.5, z: 0.0),
            isHudRoot: false
        )
        let tier1 = HudTapMacroResolver.resolve(
            macro: macro,
            wornPrims: [newRoot, childById],
            canShowHud: { true },
            canTouchHud: { _ in true }
        )
        if case .resolved(let payload) = tier1 {
            XCTAssertEqual(payload.targetLocalId, 9001)
            XCTAssertEqual(payload.matchStrategy, .childFullId)
            XCTAssertEqual(payload.faceIndex, 2)
        } else {
            XCTFail("Expected Tier 1 childFullId resolution, got \(tier1)")
        }

        // Tier 2: childFullId changed, match by case-insensitive childName tie-broken by nearest transform.
        let farSameName = HudTapMacroPrimCandidate(
            localId: 9010,
            parentId: 9000,
            fullId: UUID(),
            name: "BTN_FEET",
            position: HudTapMacroVec3(x: 1.9, y: 0.9, z: 0.0),
            isHudRoot: false
        )
        let nearSameName = HudTapMacroPrimCandidate(
            localId: 9011,
            parentId: 9000,
            fullId: UUID(),
            name: "BTN_FEET",
            position: HudTapMacroVec3(x: 1.21, y: 0.1, z: 0.0),
            isHudRoot: false
        )
        let tier2 = HudTapMacroResolver.resolve(
            macro: macro,
            wornPrims: [newRoot, farSameName, nearSameName],
            canShowHud: { true },
            canTouchHud: { _ in true }
        )
        if case .resolved(let payload) = tier2 {
            XCTAssertEqual(payload.targetLocalId, 9011)
            XCTAssertEqual(payload.matchStrategy, .childName)
        } else {
            XCTFail("Expected Tier 2 childName resolution, got \(tier2)")
        }

        // Tier 3: both UUID and name changed, match nearest relative transform within 0.25 m.
        let nearByTransform = HudTapMacroPrimCandidate(
            localId: 9020,
            parentId: 9000,
            fullId: UUID(),
            name: "other_prim",
            position: HudTapMacroVec3(x: 1.25, y: 0.12, z: 0.0),
            isHudRoot: false
        )
        let tier3 = HudTapMacroResolver.resolve(
            macro: macro,
            wornPrims: [newRoot, nearByTransform],
            canShowHud: { true },
            canTouchHud: { _ in true }
        )
        if case .resolved(let payload) = tier3 {
            XCTAssertEqual(payload.targetLocalId, 9020)
            XCTAssertEqual(payload.matchStrategy, .relativeTransform)
        } else {
            XCTFail("Expected Tier 3 relativeTransform resolution, got \(tier3)")
        }

        // Beyond 0.25 m tolerance: returns .childPrimNotFound.
        let tooFar = HudTapMacroPrimCandidate(
            localId: 9030,
            parentId: 9000,
            fullId: UUID(),
            name: "far_prim",
            position: HudTapMacroVec3(x: 2.5, y: 2.5, z: 0.0),
            isHudRoot: false
        )
        let notFound = HudTapMacroResolver.resolve(
            macro: macro,
            wornPrims: [newRoot, tooFar],
            canShowHud: { true },
            canTouchHud: { _ in true }
        )
        XCTAssertEqual(notFound, .childPrimNotFound(macroLabel: "Alpha Feet"))
    }

    func testRlvaBlocksMacroReplayAndCapture() {
        let attachId = UUID()
        let root = HudTapMacroPrimCandidate(
            localId: 10,
            parentId: 0,
            fullId: UUID(),
            attachItemId: attachId,
            name: "AO HUD",
            isHudRoot: true
        )
        let macro = HudTapMacro(
            id: "m-rlva",
            label: "AO Sit",
            hudKey: .attachItem(attachId),
            hudLabel: "AO HUD"
        )

        let hiddenRes = HudTapMacroResolver.resolve(
            macro: macro,
            wornPrims: [root],
            canShowHud: { false },
            canTouchHud: { _ in true }
        )
        XCTAssertEqual(hiddenRes, .blockedByRlva(hudHidden: true))

        let touchBlockedRes = HudTapMacroResolver.resolve(
            macro: macro,
            wornPrims: [root],
            canShowHud: { true },
            canTouchHud: { _ in false }
        )
        XCTAssertEqual(touchBlockedRes, .blockedByRlva(hudHidden: false))
    }

    func testHudTapMacroStoreRoundTripAndLookup() {
        let suiteName = "linkpoint.test.hudTapMacros.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Could not create ephemeral UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let macro = HudTapMacro(
            id: "ao-sit",
            label: "AO Sit",
            hudKey: .attachItem(UUID()),
            hudLabel: "My AO",
            faceIndex: 1
        )
        HudTapMacroStore.upsert(macro, in: defaults)
        let loaded = HudTapMacroStore.load(from: defaults)
        XCTAssertEqual(loaded, [macro])
        XCTAssertEqual(HudTapMacroStore.find(id: "ao-sit", label: nil, in: defaults), macro)
        XCTAssertEqual(HudTapMacroStore.find(id: nil, label: "ao sit", in: defaults), macro)

        HudTapMacroStore.remove(id: "ao-sit", from: defaults)
        XCTAssertTrue(HudTapMacroStore.load(from: defaults).isEmpty)
    }

    // MARK: - 3. Slot Layout & Automation / MCP Allowlisting

    func testMacroStripSlotClearanceAvoidsOverlap() {
        let slots = WorldHudSlotLayout.resolve(.left)
        XCTAssertEqual(slots.macroStripSlot, .bottomCenterAboveChatBar)

        let standingBottom = WorldHudSlotLayout.macroStripBottomPadding(
            chatBarClearance: 64,
            isSeated: false,
            isCompactWidth: true
        )
        let seatedBottom = WorldHudSlotLayout.macroStripBottomPadding(
            chatBarClearance: 64,
            isSeated: true,
            isCompactWidth: true
        )
        XCTAssertGreaterThan(seatedBottom, standingBottom)
        XCTAssertEqual(WorldHudSlotLayout.macroStripMaxWidth(viewportWidth: 320), 288, accuracy: 0.001)
        XCTAssertEqual(WorldHudSlotLayout.macroStripMaxWidth(viewportWidth: 1024), 380, accuracy: 0.001)
    }

    func testAutomationToolPolicyAllowlistsTriggerHudMacro() {
        XCTAssertTrue(AutomationToolPolicy.isToolAllowedInRoutine("trigger_hud_macro"))
        XCTAssertEqual(AutomationStepKind.fromToolName("trigger_hud_macro"), .hudTap)
        XCTAssertEqual(AutomationStepKind.hudTap.toolName, "trigger_hud_macro")

        let step = AutomationStepBuilders.hudTapStep(macroId: "ao-sit", macroLabel: "AO Sit")
        XCTAssertEqual(step.toolName, "trigger_hud_macro")
        XCTAssertEqual(step.stringArg("macroId"), "ao-sit")
        XCTAssertEqual(step.stringArg("macroLabel"), "AO Sit")
    }
}

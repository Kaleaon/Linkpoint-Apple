import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SessionPromptAndGraphicsReconciliationTests: XCTestCase {
    // MARK: - SessionPromptRouter priority queue

    func testPromptSignalsPriorityOrder() {
        let allActive = SessionPromptSignals(
            hasTeleportSession: true,
            hasPendingTeleportPrompt: true,
            hasPaymentTarget: true,
            hasScriptDialog: true
        )
        XCTAssertEqual(
            allActive.orderedQueue,
            [.teleportProgress, .externalTeleportConfirm, .payment, .scriptDialog]
        )
        XCTAssertEqual(allActive.nextPrompt, .teleportProgress)
    }

    func testPromptRouterYieldsActiveToolSheetBeforePresenting() {
        var router = SessionPromptRouter()
        let signals = SessionPromptSignals(
            hasTeleportSession: false,
            hasPendingTeleportPrompt: false,
            hasPaymentTarget: true,
            hasScriptDialog: true
        )

        let firstAction = router.resolve(
            signals: signals,
            activeToolSheetId: "minimap",
            isWaitingForToolSheetDismiss: false
        )
        XCTAssertEqual(firstAction, .yieldActiveToolSheet(pending: .payment))
        XCTAssertEqual(router.suspendedToolSheetId, "minimap")
        XCTAssertNil(router.activePrompt)

        let waitingAction = router.resolve(
            signals: signals,
            activeToolSheetId: nil,
            isWaitingForToolSheetDismiss: true
        )
        XCTAssertEqual(waitingAction, .yieldActiveToolSheet(pending: .payment))

        let presentPayment = router.resolve(
            signals: signals,
            activeToolSheetId: nil,
            isWaitingForToolSheetDismiss: false
        )
        XCTAssertEqual(presentPayment, .present(.payment))
        XCTAssertEqual(router.activePrompt, .payment)
        XCTAssertEqual(router.remainingQueuedCount, 1)

        // Dismiss payment -> script dialog advances immediately
        let afterPayment = SessionPromptSignals(
            hasTeleportSession: false,
            hasPendingTeleportPrompt: false,
            hasPaymentTarget: false,
            hasScriptDialog: true
        )
        let presentDialog = router.resolve(
            signals: afterPayment,
            activeToolSheetId: nil,
            isWaitingForToolSheetDismiss: false
        )
        XCTAssertEqual(presentDialog, .present(.scriptDialog))
        XCTAssertEqual(router.activePrompt, .scriptDialog)
        XCTAssertEqual(router.remainingQueuedCount, 0)

        // Dismiss script dialog -> router returns to idle and suspended sheet can be taken
        let idleAction = router.resolve(
            signals: .empty,
            activeToolSheetId: nil,
            isWaitingForToolSheetDismiss: false
        )
        XCTAssertEqual(idleAction, .idle)
        XCTAssertEqual(router.takeSuspendedToolSheetId(), "minimap")
        XCTAssertNil(router.takeSuspendedToolSheetId())
    }

    func testExternalTeleportUsesAlertWhileOtherPromptsUseFullScreenCover() {
        XCTAssertFalse(SessionPromptKind.externalTeleportConfirm.usesFullScreenCover)
        XCTAssertTrue(SessionPromptKind.teleportProgress.usesFullScreenCover)
        XCTAssertTrue(SessionPromptKind.payment.usesFullScreenCover)
        XCTAssertTrue(SessionPromptKind.scriptDialog.usesFullScreenCover)
    }

    // MARK: - LodPreferences & GraphicsRenderPreferences reconciliation

    func testLodPreferencesDefaultsMatchGraphicsRenderPreferences() {
        XCTAssertEqual(LodPreferences.defaultLodFactor, WorldRenderOptimization.defaultLodFactor, accuracy: 0.0001)
        XCTAssertEqual(LodPreferences.defaultLodFactor, GraphicsRenderPreferences.default.lodFactor, accuracy: 0.0001)
        XCTAssertEqual(LodPreferences.defaultDrawDistance, Int(WorldRenderOptimization.defaultDrawDistanceMeters))
        XCTAssertEqual(LodPreferences.defaultDrawDistance, Int(GraphicsRenderPreferences.default.drawDistanceMeters))
        XCTAssertEqual(LodPreferences.minLodFactor, WorldRenderOptimization.minLodFactor, accuracy: 0.0001)
        XCTAssertEqual(LodPreferences.maxLodFactor, WorldRenderOptimization.maxLodFactor, accuracy: 0.0001)
        XCTAssertEqual(LodPreferences.minDrawDistance, Int(WorldRenderOptimization.minDrawDistanceMeters))
        XCTAssertEqual(LodPreferences.maxDrawDistance, Int(WorldRenderOptimization.maxDrawDistanceMeters))
    }

    func testLodPreferencesReconciledFromGraphicsPreferences() {
        var graphics = GraphicsRenderPreferences.default
        graphics.drawDistanceMeters = 256
        graphics.lodFactor = 2.5

        let reconciled = LodPreferences.reconciled(with: graphics, showLodDebug: true)
        XCTAssertEqual(reconciled.drawDistance, 256)
        XCTAssertEqual(reconciled.lodFactor, 2.5, accuracy: 0.0001)
        XCTAssertTrue(reconciled.showLodDebug)
    }

    func testGraphicsQualitySnapshotRespondsToShadowDetailAndGlow() {
        let midPrefs = GraphicsRenderPreferences.default.applyingPreset(.mid)
        let matchingSnapshot = midPrefs.snapshot(
            shadowDetail: GraphicsPreset.mid.shadowDetail,
            glowOn: GraphicsPreset.mid.glowOn
        )
        XCTAssertEqual(WorldRenderOptimization.matchingPreset(matchingSnapshot), .mid)

        let alteredShadowSnapshot = midPrefs.snapshot(
            shadowDetail: GraphicsPreset.mid.shadowDetail == 2 ? 0 : 2,
            glowOn: GraphicsPreset.mid.glowOn
        )
        XCTAssertNil(WorldRenderOptimization.matchingPreset(alteredShadowSnapshot))
    }
}

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SessionPromptAndGraphicsReconciliationTests: XCTestCase {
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

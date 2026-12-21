import Foundation
import simd
import XCTest
#if SWIFT_PACKAGE
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class HighlightTransparentAndBeaconsTests: XCTestCase {
    // MARK: - Highlight Transparent Policy

    func testShouldHighlightTransparentFaceMatchesTranslucentAndInvisibleWorldFaces() {
        // Translucent world face (alpha < 0.99)
        XCTAssertTrue(LitBlendMaterialPolicy.shouldHighlightTransparentFace(
            highlightEnabled: true,
            isHud: false,
            isMirror: false,
            alpha: 0.5,
            isAlphaMasked: false,
            isInvisible: false
        ))

        // Fully invisible world face (alpha == 0 or invisible flag)
        XCTAssertTrue(LitBlendMaterialPolicy.shouldHighlightTransparentFace(
            highlightEnabled: true,
            isHud: false,
            isMirror: false,
            alpha: 0.0,
            isAlphaMasked: false,
            isInvisible: true
        ))

        // Opaque world face is NOT highlighted
        XCTAssertFalse(LitBlendMaterialPolicy.shouldHighlightTransparentFace(
            highlightEnabled: true,
            isHud: false,
            isMirror: false,
            alpha: 1.0,
            isAlphaMasked: false,
            isInvisible: false
        ))

        // Alpha-masked cutout foliage/fence is NOT highlighted when opaque
        XCTAssertFalse(LitBlendMaterialPolicy.shouldHighlightTransparentFace(
            highlightEnabled: true,
            isHud: false,
            isMirror: false,
            alpha: 1.0,
            isAlphaMasked: true,
            isInvisible: false
        ))

        // Feature toggle OFF never highlights
        XCTAssertFalse(LitBlendMaterialPolicy.shouldHighlightTransparentFace(
            highlightEnabled: false,
            isHud: false,
            isMirror: false,
            alpha: 0.2,
            isAlphaMasked: false,
            isInvisible: true
        ))
    }

    func testShouldHighlightTransparentFaceExcludesHudsAndMirrorProbes() {
        XCTAssertFalse(LitBlendMaterialPolicy.shouldHighlightTransparentFace(
            highlightEnabled: true,
            isHud: true,
            isMirror: false,
            alpha: 0.3,
            isAlphaMasked: false,
            isInvisible: false
        ))

        XCTAssertFalse(LitBlendMaterialPolicy.shouldHighlightTransparentFace(
            highlightEnabled: true,
            isHud: false,
            isMirror: true,
            alpha: 0.3,
            isAlphaMasked: false,
            isInvisible: false
        ))
    }

    func testNeedsResyncDetectsHighlightMaterialTransitionWithoutSceneRebuild() {
        XCTAssertTrue(LitBlendMaterialPolicy.needsResync(
            appliedShaderPath: "materials/prim_blend.filamat",
            targetShaderPath: LitBlendMaterialPolicy.highlightTransparentShaderPath,
            appliedAllowLitBlend: true,
            targetAllowLitBlend: true
        ))
        XCTAssertFalse(LitBlendMaterialPolicy.needsResync(
            appliedShaderPath: LitBlendMaterialPolicy.highlightTransparentShaderPath,
            targetShaderPath: LitBlendMaterialPolicy.highlightTransparentShaderPath,
            appliedAllowLitBlend: true,
            targetAllowLitBlend: true
        ))
    }

    // MARK: - Beacons Model & Six-Category Evaluator

    func testBeaconOverlaySettingsDefaultOffAndClearAllResetsCategories() {
        var settings = BeaconOverlaySettings.default
        XCTAssertFalse(settings.hasActiveBeacon)
        XCTAssertTrue(settings.showBeaconLines)
        XCTAssertTrue(settings.showHighlights)
        XCTAssertEqual(settings.lineWidth, 4)

        settings.setEnabled(true, for: .scripted)
        settings.setEnabled(true, for: .sound)
        XCTAssertTrue(settings.hasActiveBeacon)
        XCTAssertTrue(settings.isEnabled(.scripted))
        XCTAssertTrue(settings.isEnabled(.sound))

        settings.setLineWidth(99)
        XCTAssertEqual(settings.lineWidth, BeaconOverlaySettings.maxLineWidth)
        settings.setLineWidth(-3)
        XCTAssertEqual(settings.lineWidth, BeaconOverlaySettings.minLineWidth)

        settings.clearAll()
        XCTAssertFalse(settings.hasActiveBeacon)
        for category in BeaconCategory.allCases {
            XCTAssertFalse(settings.isEnabled(category))
        }
    }

    func testBeaconOverlayEvaluatorMatchesAllSixCategoriesAndExcludesMirror() {
        let soundPrimId = UUID()
        let particlePrimId = UUID()

        let physicalPrim = WorldRenderPrim(
            localId: 1,
            position: SIMD3<Float>(10, 10, 22),
            scale: SIMD3<Float>(1, 1, 1),
            isPhysical: true
        )
        let scriptedPrim = WorldRenderPrim(
            localId: 2,
            position: SIMD3<Float>(12, 10, 22),
            scale: SIMD3<Float>(1, 1, 1),
            isScripted: true
        )
        let touchOnlyPrim = WorldRenderPrim(
            localId: 3,
            position: SIMD3<Float>(14, 10, 22),
            scale: SIMD3<Float>(1, 1, 1),
            isScripted: true,
            isTouchScripted: true
        )
        let soundPrim = WorldRenderPrim(
            localId: 4,
            objectId: soundPrimId,
            position: SIMD3<Float>(16, 10, 22),
            scale: SIMD3<Float>(1, 1, 1)
        )
        let particlePrim = WorldRenderPrim(
            localId: 5,
            objectId: particlePrimId,
            position: SIMD3<Float>(18, 10, 22),
            scale: SIMD3<Float>(1, 1, 1)
        )
        let mediaPrim = WorldRenderPrim(
            localId: 6,
            position: SIMD3<Float>(20, 10, 22),
            scale: SIMD3<Float>(1, 1, 1),
            hasMedia: true
        )
        let mirrorPrim = WorldRenderPrim(
            localId: 7,
            position: SIMD3<Float>(22, 10, 22),
            scale: SIMD3<Float>(1, 1, 1),
            isScripted: true,
            isPhysical: true,
            isMirror: true
        )

        let emitter = WorldParticleEmitter(
            sourceId: particlePrimId,
            sourceLocalId: 5,
            sourcePosition: SIMD3<Float>(18, 10, 22),
            pattern: 0x02,
            burstRate: 0.1,
            burstParticleCount: 4,
            maxAge: 2.0,
            startColor: SIMD4<Float>(1, 1, 1, 1),
            endColor: SIMD4<Float>(1, 1, 1, 0),
            startScale: SIMD2<Float>(0.2, 0.2),
            endScale: SIMD2<Float>(0.4, 0.4),
            burstSpeedMin: 0.5,
            burstSpeedMax: 1.0,
            burstRadius: 0.1,
            acceleration: SIMD3<Float>(0, 0, 0.2),
            flags: 0,
            textureId: nil
        )

        let snapshot = WorldLiveSceneSnapshot(
            isConnected: true,
            prims: [physicalPrim, scriptedPrim, touchOnlyPrim, soundPrim, particlePrim, mediaPrim, mirrorPrim],
            particleEmitters: [emitter],
            activeSoundObjectIds: [soundPrimId]
        )

        let cases: [(BeaconCategory, Int64)] = [
            (.physical, 1),
            (.scripted, 2),
            (.touchOnly, 3),
            (.sound, 4),
            (.particles, 5),
            (.media, 6),
        ]

        for (category, expectedLocalId) in cases {
            var settings = BeaconOverlaySettings.default
            settings.setEnabled(true, for: category)
            let matches = BeaconOverlayEvaluator.matchingTargets(in: snapshot, settings: settings)
            XCTAssertTrue(
                matches.contains(where: { $0.localId == expectedLocalId && $0.category == category }),
                "Expected prim \(expectedLocalId) to match category \(category)"
            )
            XCTAssertFalse(
                matches.contains(where: { $0.localId == 7 }),
                "Mirror probe must never be matched by beacons"
            )
        }

        // Beam width scaling increases monotonically across 1...16
        let narrow = BeaconOverlayEvaluator.beamHalfWidthMeters(for: BeaconOverlaySettings.minLineWidth)
        let wide = BeaconOverlayEvaluator.beamHalfWidthMeters(for: BeaconOverlaySettings.maxLineWidth)
        XCTAssertLessThan(narrow, wide)
    }

    // MARK: - Cockpit Pill & Tools Menu Coordinator

    func testCockpitBeaconPillAndToolsActiveIndicator() {
        var cockpit = WorldCockpitState()
        XCTAssertFalse(cockpit.beaconPillVisible)
        XCTAssertFalse(cockpit.toolsChipActive)

        cockpit.hasActiveBeacon = true
        XCTAssertTrue(cockpit.beaconPillVisible)
        XCTAssertTrue(cockpit.toolsChipActive)

        cockpit.hasActiveBeacon = false
        cockpit.hasActiveRenderFilterOverrides = true
        XCTAssertFalse(cockpit.beaconPillVisible)
        XCTAssertTrue(cockpit.toolsChipActive)

        let htResolution = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .highlightTransparent,
            selectedPick: nil,
            canOpenEepEditor: false
        )
        XCTAssertEqual(htResolution.action, .toggleHighlightTransparent)

        let beaconsResolution = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .beacons,
            selectedPick: nil,
            canOpenEepEditor: false
        )
        XCTAssertEqual(beaconsResolution.action, .openBeaconsPanel)
    }

    // MARK: - WorldAction Keybindings & Serialization

    func testWorldActionSerializationAndDefaultChordsForHighlightTransparentAndBeacons() {
        XCTAssertEqual(WorldAction.toggleHighlightTransparent.rawValue, "TOGGLE_HIGHLIGHT_TRANSPARENT")
        XCTAssertEqual(WorldAction.toggleBeacons.rawValue, "TOGGLE_BEACONS")
        XCTAssertEqual(WorldAction(rawValue: "TOGGLE_HIGHLIGHT_TRANSPARENT"), .toggleHighlightTransparent)
        XCTAssertEqual(WorldAction(rawValue: "TOGGLE_BEACONS"), .toggleBeacons)
        XCTAssertEqual(WorldAction.toggleHighlightTransparent.category, .interface)
        XCTAssertEqual(WorldAction.toggleBeacons.category, .interface)

        let defaults = WorldInputConfig.default.keyBindings
        XCTAssertEqual(
            defaults[.toggleHighlightTransparent],
            [WorldKeyChord(key: .t, ctrl: true, alt: true)]
        )
        XCTAssertEqual(
            defaults[.toggleBeacons],
            [WorldKeyChord(key: .n, ctrl: true, shift: true, alt: true)]
        )

        let encoded = WorldInputConfig.default.toDictionary()
        let decoded = WorldInputConfig.fromDictionary(encoded)
        XCTAssertEqual(decoded.keyBindings[.toggleHighlightTransparent], defaults[.toggleHighlightTransparent])
        XCTAssertEqual(decoded.keyBindings[.toggleBeacons], defaults[.toggleBeacons])
    }

    // MARK: - Material Catalog Registration

    func testMaterialCatalogRegistersBeaconAndHighlightTransparent() throws {
        XCTAssertTrue(MaterialBundlePolicy.catalog.contains(FilamentMaterialName.primBlendHighlight.rawValue))
        XCTAssertTrue(MaterialBundlePolicy.catalog.contains(FilamentMaterialName.beacon.rawValue))
        XCTAssertEqual(FilamentMaterialName.primBlendHighlight.rawValue, "prim_blend_highlight")
        XCTAssertEqual(FilamentMaterialName.beacon.rawValue, "beacon")

        let thisFile = URL(fileURLWithPath: #filePath)
        let repoRoot = thisFile.deletingLastPathComponent().deletingLastPathComponent()
        let filamatURL = repoRoot
            .appendingPathComponent("Linkpoint/Materials", isDirectory: true)
            .appendingPathComponent("prim_blend_highlight.filamat")
        let data = try Data(contentsOf: filamatURL)
        let pkg = try FilamentMaterialCatalog.validateBundle(data: data, name: "prim_blend_highlight")
        XCTAssertEqual(pkg.header.materialVersion, FilamentVersion.targetMaterialVersion)
    }
}

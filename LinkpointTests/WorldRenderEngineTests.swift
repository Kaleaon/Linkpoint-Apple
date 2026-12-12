// LinkpointTests — Pure-Swift unit tests for WorldRenderEngine, camera pose,
// quality tier resolution (.metal vs .metalReduced), .filamat v81 binary
// validation, and SceneDiagnostics integration.

import Foundation
import XCTest
#if SWIFT_PACKAGE
@testable import LinkpointCore
#else
@testable import Linkpoint
#endif

final class WorldRenderEngineTests: XCTestCase {

    // MARK: - Camera pose orbit & pinch clamping

    func testCameraOrbitUpdatesYawAndClampsPitch() {
        var pose = WorldOrbitCameraPose.default
        let initialYaw = pose.yawRadians
        pose.applyOrbitDelta(dxPoints: 100, dyPoints: 0)
        XCTAssertLessThan(pose.yawRadians, initialYaw)

        pose.applyOrbitDelta(dxPoints: 0, dyPoints: 10_000)
        XCTAssertEqual(pose.pitchRadians, WorldOrbitCameraPose.maxPitchRadians, accuracy: 1e-5)

        pose.applyOrbitDelta(dxPoints: 0, dyPoints: -20_000)
        XCTAssertEqual(pose.pitchRadians, WorldOrbitCameraPose.minPitchRadians, accuracy: 1e-5)
    }

    func testCameraPinchZoomClampsToAccessibilityLimits() {
        var pose = WorldOrbitCameraPose.default
        pose.applyPinchScale(2.0)
        XCTAssertEqual(pose.distanceMeters, 3.0, accuracy: 1e-4)

        pose.applyPinchScale(100.0)
        XCTAssertEqual(pose.distanceMeters, WorldOrbitCameraPose.minDistanceMeters, accuracy: 1e-4)

        pose.applyPinchScale(0.01)
        XCTAssertEqual(pose.distanceMeters, WorldOrbitCameraPose.maxDistanceMeters, accuracy: 1e-4)
    }

    // MARK: - Quality tier resolution (.metal vs .metalReduced)

    func testFullMetalQualityEnablesPbrShadowsAndGlow() {
        let cfg = WorldRenderQualityConfig.resolve(
            backend: .metal,
            drawDistanceMeters: 256,
            shadowDetail: 2,
            glowOn: true
        )
        XCTAssertEqual(cfg.backend, .metal)
        XCTAssertEqual(cfg.resolutionScale, 1.0, accuracy: 1e-5)
        XCTAssertTrue(cfg.sunShadowsEnabled)
        XCTAssertTrue(cfg.spotShadowsEnabled)
        XCTAssertEqual(cfg.sunShadowCascades, 4)
        XCTAssertTrue(cfg.glowEnabled)
        XCTAssertTrue(cfg.postProcessingEnabled)
        XCTAssertTrue(cfg.fxaaEnabled)
    }

    func testReducedMetalQualityDisablesShadowsGlowAndScalesDown() {
        let cfg = WorldRenderQualityConfig.resolve(
            backend: .metalReduced,
            drawDistanceMeters: 256,
            shadowDetail: 2,
            glowOn: true
        )
        XCTAssertEqual(cfg.backend, .metalReduced)
        XCTAssertLessThan(cfg.resolutionScale, 1.0)
        XCTAssertFalse(cfg.sunShadowsEnabled)
        XCTAssertFalse(cfg.spotShadowsEnabled)
        XCTAssertEqual(cfg.sunShadowCascades, 1)
        XCTAssertFalse(cfg.glowEnabled)
        XCTAssertFalse(cfg.postProcessingEnabled)
        XCTAssertFalse(cfg.fxaaEnabled)
        XCTAssertLessThanOrEqual(cfg.drawDistanceMeters, 128.0)
    }

    // MARK: - .filamat binary chunk parser & FilamentVersion.canLoad(materialVersion:)

    private func makeSyntheticFilamat(version: UInt32, featureLevel: UInt8 = 1, name: String = "prim_lit") -> Data {
        var data = Data()
        // MAT_VERS ("SREV_TAM")
        data.append(contentsOf: "SREV_TAM".utf8)
        var verSize = UInt32(4).littleEndian
        data.append(Data(bytes: &verSize, count: 4))
        var verVal = version.littleEndian
        data.append(Data(bytes: &verVal, count: 4))

        // MAT_FEAT ("TAEF_TAM")
        data.append(contentsOf: "TAEF_TAM".utf8)
        var featSize = UInt32(1).littleEndian
        data.append(Data(bytes: &featSize, count: 4))
        data.append(featureLevel)

        // MAT_NAME ("EMAN_TAM")
        data.append(contentsOf: "EMAN_TAM".utf8)
        let nameBytes = Data(name.utf8) + Data([0])
        var nameSize = UInt32(nameBytes.count).littleEndian
        data.append(Data(bytes: &nameSize, count: 4))
        data.append(nameBytes)
        return data
    }

    func testMaterialPackageValidatorAcceptsVersion81() throws {
        let blob = makeSyntheticFilamat(version: 81, featureLevel: 1, name: "prim_lit")
        let meta = try FilamentMaterialPackage.validate(blob, resourceName: "prim_lit")
        XCTAssertEqual(meta.materialVersion, 81)
        XCTAssertEqual(meta.featureLevel, 1)
        XCTAssertEqual(meta.materialName, "prim_lit")
        XCTAssertTrue(FilamentVersion.canLoad(materialVersion: meta.materialVersion))
    }

    func testMaterialPackageValidatorRejectsVersion53AndVersion80() {
        for badVersion: UInt32 in [53, 80, 0] {
            let blob = makeSyntheticFilamat(version: badVersion, name: "flat")
            XCTAssertThrowsError(try FilamentMaterialPackage.validate(blob, resourceName: "flat")) { err in
                XCTAssertEqual(
                    err as? FilamentMaterialError,
                    .incompatibleVersion(name: "flat", found: Int(badVersion), expected: 81)
                )
            }
        }
    }

    func testMaterialPackageValidatorRejectsTruncatedData() {
        XCTAssertThrowsError(try FilamentMaterialPackage.validate(Data([1, 2, 3]), resourceName: "broken")) { err in
            XCTAssertEqual(err as? FilamentMaterialError, .truncatedHeader("broken"))
        }
    }

    func testAll13RequiredMaterialNamesArePinned() {
        let expected: Set<String> = [
            "clouds", "flat", "particle", "particle_add", "prim", "prim_blend",
            "prim_lit", "prim_lit_mask", "sky", "stars", "terrain", "underwater", "water",
        ]
        XCTAssertEqual(Set(FilamentMaterialPackage.requiredMaterialNames), expected)
        XCTAssertEqual(FilamentMaterialPackage.requiredMaterialNames.count, 13)
    }

    func testBundled13MetalFilamatFilesAreAllVersion81() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let materialsDir = repoRoot.appendingPathComponent("Linkpoint/Materials")
        // Verify on-disk compiled Metal .filamat files when running from the source checkout.
        guard FileManager.default.fileExists(atPath: materialsDir.path) else {
            return
        }
        for name in FilamentMaterialPackage.requiredMaterialNames {
            let url = materialsDir.appendingPathComponent("\(name).filamat")
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "Missing \(name).filamat")
            let data = try Data(contentsOf: url)
            let meta = try FilamentMaterialPackage.validate(data, resourceName: name)
            XCTAssertEqual(meta.materialVersion, FilamentVersion.targetMaterialVersion, "\(name).filamat must be v81")
            XCTAssertTrue(FilamentVersion.canLoad(materialVersion: meta.materialVersion))
            XCTAssertGreaterThan(meta.byteCount, 1024, "\(name).filamat unexpectedly small")
        }
    }

    // MARK: - Diagnostics snapshot integration

    func testFrameDiagnosticsBuildsSceneDiagnosticsSnapshot() {
        let diag = WorldFrameDiagnostics(
            backend: .metal,
            drawnRecords: [
                DiagnosticDrawnRecord(localId: 1, geometryKind: "terrain", meshLod: nil, skinningMode: "none", faceCount: 1),
                DiagnosticDrawnRecord(localId: 2, geometryKind: "prim", meshLod: "HIGH", skinningMode: "none", faceCount: 6),
            ],
            objectsInRegion: 10,
            culled: 8,
            avatars: 1,
            jellyDolls: 0,
            fps: 60,
            vramUsedMb: 96,
            totalFramesRendered: 120,
            activeMaterialInstances: 4,
            pipelineTelemetry: nil
        )
        let snapshot = diag.toSceneDiagnosticsSnapshot()
        XCTAssertEqual(snapshot.engineLabel, "Metal")
        XCTAssertEqual(snapshot.drawn, 2)
        XCTAssertEqual(snapshot.objectsInRegion, 10)
        XCTAssertEqual(snapshot.fps, 60)
        XCTAssertEqual(snapshot.vramUsedMb, 96)
        XCTAssertEqual(snapshot.statsStrip, "[Metal] 2/10 objs · 60 fps · 96MB")
    }
}

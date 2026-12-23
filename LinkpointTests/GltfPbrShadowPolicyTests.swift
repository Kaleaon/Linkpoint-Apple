// XCTest goldens for GltfPbrShadowPolicy.swift (mirror cycle
// 467, Android PR #121 feature 738da60b). Android HEAD form:
// glTF 2.0 PBR 4 slots + KHR transforms + AlphaMode, Sun/Moon
// single-map 4-tap PCF (bias 0.0025, strength 0.68, map
// 256-2048, half-extent 48 m), battery-saver gate, projectors
// Filament-only on GLES. iOS form: Filament/Metal parameters,
// projectors enabled, Low Power Mode gate.
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM; goldens
// cross-checked by python vectors + swift_balance.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class GltfPbrShadowPolicyTests: XCTestCase {
    typealias P = GltfPbrShadowPolicy

    func testSlotsAndAlphaModes() {
        XCTAssertEqual(P.slots, [.baseColor, .normal,
                                 .metallicRoughness, .emissive])
        XCTAssertTrue(P.perSlotKhrTextureTransform)
        XCTAssertEqual(P.AlphaMode.allCases, [.opaque, .mask, .blend])
    }

    func testFactorDefaultsAndClamps() {
        XCTAssertEqual(P.defaultMetallic, 0.0)
        XCTAssertEqual(P.defaultRoughness, 0.85)
        XCTAssertEqual(P.dielectricF0, 0.04)
        XCTAssertEqual(P.clampRoughness(0.0), 0.04)
        XCTAssertEqual(P.clampRoughness(2.0), 1.0)
        XCTAssertEqual(P.clampMetallic(-1.0), 0.0)
        XCTAssertEqual(P.effectiveRoughness(factor: 0.85, ormG: 0.5), 0.425,
                       accuracy: 1e-9)
        XCTAssertEqual(P.effectiveMetallic(factor: 1.0, ormB: 0.25), 0.25)
    }

    func testAlphaResolution() {
        XCTAssertEqual(P.effectiveAlpha(mode: .opaque, faceAlpha: 0.2,
                                        baseColorAlpha: 0.5), 1.0)
        XCTAssertEqual(P.effectiveAlpha(mode: .blend, faceAlpha: 0.2,
                                        baseColorAlpha: 0.5), 0.1,
                       accuracy: 1e-9)
        XCTAssertEqual(P.alphaCutoff(mode: .mask, materialCutoff: 0.5), 0.5)
        XCTAssertEqual(P.alphaCutoff(mode: .blend, materialCutoff: 0.5), 0.0)
        XCTAssertFalse(P.isPbr(hasMaterial: true, isJelly: true))
        XCTAssertTrue(P.isPbr(hasMaterial: true, isJelly: false))
        XCTAssertEqual(P.emissive(isJelly: true, resolved: [1, 1, 1]),
                       [0, 0, 0])
        XCTAssertFalse(P.cullBackFaces(doubleSided: true))
        XCTAssertTrue(P.cullBackFaces(doubleSided: false))
    }

    func testShadowTiersFilamentMetal() {
        XCTAssertEqual(P.shadowDetailOptions, [0, 1, 2])
        XCTAssertEqual(P.defaultShadowDetail, 1)
        XCTAssertTrue(P.projectorsEnabled)
        XCTAssertEqual(P.effectiveSelectedDetail(2), 2)
        XCTAssertEqual(P.effectiveSelectedDetail(9), 1)
    }

    func testShadowMapSizeClamps() {
        XCTAssertEqual(P.shadowMapSize(viewportWidth: 390,
                                       viewportHeight: 844,
                                       resolutionScale: 1.0), 844)
        XCTAssertEqual(P.shadowMapSize(viewportWidth: 100,
                                       viewportHeight: 100,
                                       resolutionScale: 0.25), 256)
        XCTAssertEqual(P.shadowMapSize(viewportWidth: 4000,
                                       viewportHeight: 3000,
                                       resolutionScale: 2.0), 2048)
        XCTAssertEqual(P.shadowFarMetres, 240.0)
    }

    func testPcfParameters() {
        XCTAssertEqual(P.pcfTapCount, 4)
        XCTAssertEqual(P.pcfBias(ndl: 1.0), 0.0025 * 0.35, accuracy: 1e-12)
        XCTAssertEqual(P.pcfBias(ndl: 0.0), 0.0025, accuracy: 1e-12)
        XCTAssertEqual(P.shadowTexel(mapSize: 1024), 1.0 / 1024.0)
        XCTAssertEqual(P.shadowTexel(mapSize: 0), 0.001)
        XCTAssertEqual(P.pcfLitFraction(active: false, litTaps: 0,
                                        fade: 1.0), 1.0)
        XCTAssertEqual(P.pcfLitFraction(active: true, litTaps: 4,
                                        fade: 1.0), 1.0)
        XCTAssertEqual(P.pcfLitFraction(active: true, litTaps: 0,
                                        fade: 1.0), 1.0 - 0.68,
                       accuracy: 1e-9)
        XCTAssertEqual(P.pcfLitFraction(active: true, litTaps: 2,
                                        fade: 1.0), 1.0 - 0.34,
                       accuracy: 1e-9)
    }

    func testShadowFrameGate() {
        XCTAssertTrue(P.shadowActive(detail: 1, lowPowerMode: false,
                                     appActive: true, lightDirZ: 0.5,
                                     lightDirLength: 1.0))
        XCTAssertFalse(P.shadowActive(detail: 0, lowPowerMode: false,
                                      appActive: true, lightDirZ: 0.5,
                                      lightDirLength: 1.0))
        XCTAssertFalse(P.shadowActive(detail: 1, lowPowerMode: true,
                                      appActive: true, lightDirZ: 0.5,
                                      lightDirLength: 1.0))
        XCTAssertFalse(P.shadowActive(detail: 1, lowPowerMode: false,
                                      appActive: false, lightDirZ: 0.5,
                                      lightDirLength: 1.0))
        XCTAssertFalse(P.shadowActive(detail: 1, lowPowerMode: false,
                                      appActive: true, lightDirZ: 0.03,
                                      lightDirLength: 1.0))
        XCTAssertFalse(P.shadowActive(detail: 1, lowPowerMode: false,
                                      appActive: true, lightDirZ: 0.5,
                                      lightDirLength: 0.0))
    }

    func testTexelSnapping() {
        XCTAssertEqual(P.texelWorldSize(mapSize: 1024), 96.0 / 1024.0)
        let snapped = P.snappedTranslation(10.0, mapSize: 1024)
        XCTAssertLessThanOrEqual(snapped, 10.0)
        XCTAssertGreaterThan(snapped, 10.0 - 96.0 / 1024.0)
    }
}

final class SunMoonProjectorSummaryLabelsTests:
    XCTestCase {
    func testEnglishMatchesPolicyConstants() {
        let e = SunMoonProjectorSummaryLabels.english
        XCTAssertEqual(
            e.sunMoonSummary,
            GltfPbrShadowPolicy.sunMoonSummary
        )
        XCTAssertEqual(
            e.projectorsSummary,
            GltfPbrShadowPolicy.projectorsSummary
        )
    }

    func testResolveUsesLocalizedValues() {
        let labels = SunMoonProjectorSummaryLabels
            .resolve {
                $0 == L10n.Shell.Graphics
                    .backendSunMoonSummaryFilament
                    ? "Gerichtete Schattenkarten" : "x"
            }
        XCTAssertEqual(labels.sunMoonSummary,
                       "Gerichtete Schattenkarten")
        XCTAssertEqual(labels.projectorsSummary, "x")
    }

    func testResolveDegradesPerFieldToEnglish() {
        for bad in ["", "  ",
                    "shell.graphics.backend_sun_moon_"
                        + "summary_filament",
                    "settings_graphics_backend_sun_moon_"
                        + "summary_filament",
                    "Maps %1$@", "Maps {name}",
                    "Maps\u{0007}"] {
            let labels = SunMoonProjectorSummaryLabels
                .resolve { _ in bad }
            XCTAssertEqual(
                labels.sunMoonSummary,
                SunMoonProjectorSummaryLabels.english
                    .sunMoonSummary
            )
            XCTAssertEqual(
                labels.projectorsSummary,
                SunMoonProjectorSummaryLabels.english
                    .projectorsSummary
            )
        }
    }
}

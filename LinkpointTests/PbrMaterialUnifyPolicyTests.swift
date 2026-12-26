// Mirror cycle 570 — XCTest vectors for PbrMaterialUnifyPolicy
// (Android PR #527 PBR unify, iOS translation).
// UNVERIFIED-ON-APPLE until Xcode/Appetize runs them.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class PbrMaterialUnifyPolicyTests: XCTestCase {
    private typealias Policy = PbrMaterialUnifyPolicy

    func testCanonicalAndRetiredMaterials() {
        XCTAssertEqual(PbrCoreMaterial.allCases.map(\.rawValue),
                       ["prim_lit", "prim_lit_mask", "prim_lit_blend",
                        "prim", "prim_blend"])
        for name in Policy.retiredMaterialNames {
            XCTAssertEqual(Policy.canonicalMaterial(named: name),
                           .failure(.retiredSkinnedMaterial(name)), name)
        }
        XCTAssertEqual(Policy.canonicalMaterial(named: "prim_lit_mask"),
                       .success(.primLitMask))
        XCTAssertEqual(Policy.canonicalMaterial(named: "prim_lit_skinned_v2"),
                       .failure(.unknownMaterial("prim_lit_skinned_v2")))
        XCTAssertTrue(PbrCoreMaterial.primLitBlend.isLit)
        XCTAssertFalse(PbrCoreMaterial.primBlend.isLit)
    }

    func testSharedIncludesAndWarmup() {
        XCTAssertEqual(Policy.sharedIncludeNames.count, 8)
        XCTAssertTrue(Policy.sharedIncludeNames.contains("pbr_lit_params.glsl"))
        XCTAssertTrue(Policy.sharedIncludeNames.contains("pbr_water_fog.glsl"))
        XCTAssertEqual(Policy.coreWarmupMaterialNames,
                       ["prim_lit", "prim_lit_mask", "prim_lit_blend",
                        "terrain", "sky"])
        for name in Policy.coreWarmupMaterialNames {
            XCTAssertFalse(Policy.retiredMaterialNames.contains(name), name)
        }
    }

    func testMatSourceKeepsSkinningVariants() {
        XCTAssertTrue(Policy.matSourceKeepsSkinningVariants(
            "material { name : prim_lit, vertexDomain : object }"
        ))
        XCTAssertTrue(Policy.matSourceKeepsSkinningVariants(
            "material { name : prim_lit }"
        ))
        XCTAssertFalse(Policy.matSourceKeepsSkinningVariants(
            "material { variantFilter : [skinning] }"
        ))
        XCTAssertFalse(Policy.matSourceKeepsSkinningVariants(
            "material { vertexDomain : device }"
        ))
    }

    private func input(
        fullbright: Bool = false,
        mode: PbrAlphaMode = .opaque,
        blendedPool: Bool = false,
        alpha: Double = 1,
        glow: Double = 0
    ) -> Policy.FaceRoutingInput {
        Policy.FaceRoutingInput(
            fullbright: fullbright, alphaMode: mode,
            blendedPool: blendedPool, faceAlpha: alpha, glow: glow
        )
    }

    func testLitVariantRouting() {
        // Fullbright always unlit, every alpha mode.
        for mode in [PbrAlphaMode.opaque, .mask, .blend] {
            XCTAssertEqual(Policy.litVariant(input(fullbright: true, mode: mode),
                                             allowLitBlend: true),
                           .success(.unlit))
        }
        // Glowing MASK stays masked-lit (uGlow in prim_lit_mask).
        XCTAssertEqual(Policy.litVariant(input(mode: .mask, glow: 0.8),
                                         allowLitBlend: true),
                       .success(.masked))
        XCTAssertEqual(Policy.litVariant(input(mode: .mask, glow: 0.8),
                                         allowLitBlend: false),
                       .success(.masked))
        // BLEND lit unless conserve tier.
        XCTAssertEqual(Policy.litVariant(input(mode: .blend), allowLitBlend: true),
                       .success(.blend))
        XCTAssertEqual(Policy.litVariant(input(mode: .blend), allowLitBlend: false),
                       .success(.unlit))
        // OPAQUE actually opaque -> opaque lit; 0.99 boundary.
        XCTAssertEqual(Policy.litVariant(input(alpha: 0.99), allowLitBlend: true),
                       .success(.opaque))
        XCTAssertEqual(Policy.litVariant(input(alpha: 0.989), allowLitBlend: true),
                       .success(.blend))
        XCTAssertEqual(Policy.litVariant(input(alpha: 0.5), allowLitBlend: false),
                       .success(.unlit))
        XCTAssertEqual(Policy.litVariant(input(blendedPool: true, alpha: 1),
                                         allowLitBlend: true),
                       .success(.blend))
    }

    func testLitVariantRejectsNonFinite() {
        XCTAssertEqual(Policy.litVariant(input(alpha: .nan), allowLitBlend: true),
                       .failure(.nonFiniteAlpha))
        XCTAssertEqual(Policy.litVariant(input(glow: .infinity), allowLitBlend: true),
                       .failure(.nonFiniteGlow))
    }

    func testMinimumAlphaAndLitColor() {
        XCTAssertEqual(Policy.minimumAlpha(alphaMode: .mask, alphaCutoff: 0.5), 0.5)
        XCTAssertEqual(Policy.minimumAlpha(alphaMode: .opaque, alphaCutoff: 0.5), -1)
        XCTAssertEqual(Policy.minimumAlpha(alphaMode: .blend, alphaCutoff: 0.5), -1)
        XCTAssertEqual(Policy.minimumAlpha(alphaMode: .mask, alphaCutoff: 2), 1)
        XCTAssertEqual(Policy.minimumAlpha(alphaMode: .mask, alphaCutoff: .nan), 0.5)
        XCTAssertEqual(Policy.resolveLitColor(faceColor: [1, 0.5, 0, 0.8],
                                              baseColor: [0.5, 1, 1, 0.5]),
                       [0.5, 0.5, 0, 0.4])
        XCTAssertEqual(Policy.resolveLitColor(faceColor: [.nan], baseColor: []),
                       [1, 1, 1, 1])
    }

    func testFaceShaderRouting() {
        func shader(_ kind: PbrResolvedAlphaKind, blended: Bool = false,
                    fullbright: Bool = false, glow: Double = 0,
                    hud: Bool = false, allow: Bool = true) -> Result<PbrFaceShader, Policy.RoutingRejection> {
            Policy.faceShader(resolvedKind: kind, resolvedIsBlended: blended,
                              fullbright: fullbright, glow: glow,
                              isHud: hud, allowLitBlend: allow)
        }
        XCTAssertEqual(shader(.opaque, hud: true), .success(.unlitOpaque))
        XCTAssertEqual(shader(.blend, blended: true, hud: true), .success(.unlitBlend))
        XCTAssertEqual(shader(.hidden), .success(.hidden))
        XCTAssertEqual(shader(.opaque), .success(.opaqueLit))
        XCTAssertEqual(shader(.opaque, fullbright: true), .success(.unlitOpaque))
        XCTAssertEqual(shader(.mask, glow: 1), .success(.maskedLit))
        XCTAssertEqual(shader(.mask, fullbright: true), .success(.unlitBlend))
        XCTAssertEqual(shader(.blend), .success(.blendLit))
        XCTAssertEqual(shader(.blend, allow: false), .success(.unlitBlend))
        XCTAssertEqual(shader(.blend, fullbright: true), .success(.unlitBlend))
        XCTAssertEqual(shader(.blend, glow: .nan), .failure(.nonFiniteGlow))
    }

    func testCpuSkinningFallbackUsesCanonicalAvailability() {
        func needs(_ shader: PbrFaceShader, masked: Bool = true,
                   blend: Bool = true, unlit: Bool = true) -> Bool {
            Policy.riggedFaceRequiresCpuSkinning(
                shader: shader, canonicalMaskedAvailable: masked,
                canonicalBlendAvailable: blend, canonicalUnlitAvailable: unlit
            )
        }
        XCTAssertFalse(needs(.opaqueLit, masked: false, blend: false, unlit: false))
        XCTAssertTrue(needs(.maskedLit, masked: false))
        XCTAssertFalse(needs(.maskedLit))
        XCTAssertFalse(needs(.blendLit, blend: false)) // unlit fallback
        XCTAssertTrue(needs(.blendLit, blend: false, unlit: false))
        XCTAssertTrue(needs(.unlitBlend, unlit: false))
        XCTAssertTrue(needs(.hidden, masked: false))
    }

    func testAvatarSkinMetallicFallback() {
        XCTAssertEqual(Policy.avatarSkinMetallic(hasPbrMaterial: false,
                                                 resolvedMetallic: 0.9), 0)
        XCTAssertEqual(Policy.avatarSkinMetallic(hasPbrMaterial: true,
                                                 resolvedMetallic: 0.9), 0.9)
        XCTAssertEqual(Policy.avatarSkinMetallic(hasPbrMaterial: true,
                                                 resolvedMetallic: .nan), 0)
        XCTAssertEqual(Policy.avatarSkinMetallic(hasPbrMaterial: true,
                                                 resolvedMetallic: 2), 1)
    }

    func testConserveTierAndLifecycle() {
        XCTAssertTrue(Policy.allowLitBlend(lowPowerMode: false, thermalState: .nominal))
        XCTAssertTrue(Policy.allowLitBlend(lowPowerMode: false, thermalState: .fair))
        XCTAssertFalse(Policy.allowLitBlend(lowPowerMode: true, thermalState: .nominal))
        XCTAssertFalse(Policy.allowLitBlend(lowPowerMode: false, thermalState: .serious))
        XCTAssertFalse(Policy.allowLitBlend(lowPowerMode: false, thermalState: .critical))

        let active = Policy.lifecyclePlan(phase: .active, memoryWarning: false)
        XCTAssertTrue(active.mayWarmUp)
        XCTAssertTrue(active.mayCompileFallback)
        XCTAssertEqual(active.evictionOrder, [])
        let background = Policy.lifecyclePlan(phase: .background, memoryWarning: true)
        XCTAssertFalse(background.mayWarmUp)
        XCTAssertFalse(background.mayCompileFallback)
        XCTAssertEqual(background.evictionOrder, [.blend, .masked])
        XCTAssertEqual(Policy.refogBroadcastVariants, [.opaque, .masked, .blend])
    }

    func testDiagnosticsContract() {
        XCTAssertEqual(Policy.diagnosticsChecks(for: .primLitBlend),
                       ["UNLIT_WHITE_UNTEXTURED"])
        XCTAssertTrue(Policy.diagnosticsChecks(for: .primBlend)
            .contains("UNLIT_ALPHA_BLEND"))
        XCTAssertEqual(Policy.diagnosticsChecks(for: .primLit), [])
    }

    func testCacheKeysSeparateCutoffAndGlow() {
        let masked = PbrLitMaterialKey(masked: true, blended: false, cutoff: 0.5,
                                       glow: 0, doubleSided: false,
                                       textureNative: 7, roughness: 1, metallic: 0)
        let glowing = PbrLitMaterialKey(masked: false, blended: false, cutoff: 0,
                                        glow: 0.5, doubleSided: false,
                                        textureNative: 7, roughness: 1, metallic: 0)
        XCTAssertNotEqual(masked, glowing)
        var doubleSided = masked
        doubleSided.doubleSided = true
        XCTAssertNotEqual(masked, doubleSided)
        let unlit = PbrUnlitMaterialKey(blend: true, glow: 0, fullbright: false,
                                        doubleSided: false, textureNative: 7)
        var unlitDouble = unlit
        unlitDouble.doubleSided = true
        XCTAssertNotEqual(unlit, unlitDouble)
    }

    func testExpandIncludesRecursive() {
        let files = [
            "a.glsl": "A1\n//!include \"b.glsl\"\nA2",
            "b.glsl": "B1",
        ]
        let result = Policy.expandIncludes(
            source: "top\n//!include \"a.glsl\"\nbottom",
            resolveInclude: { files[$0] }
        )
        XCTAssertEqual(result, .success("top\nA1\nB1\n\nA2\n\nbottom"))
    }

    func testExpandIncludesRejections() {
        XCTAssertEqual(
            Policy.expandIncludes(source: "//!include \"nope.glsl\"",
                                  resolveInclude: { _ in nil }),
            .failure(.missingInclude("nope.glsl"))
        )
        let cyclic = ["a.glsl": "//!include \"b.glsl\"",
                      "b.glsl": "//!include \"a.glsl\""]
        XCTAssertEqual(
            Policy.expandIncludes(source: "//!include \"a.glsl\"",
                                  resolveInclude: { cyclic[$0] }),
            .failure(.includeCycle(["a.glsl", "b.glsl", "a.glsl"]))
        )
        XCTAssertEqual(
            Policy.expandIncludes(source: "//!include \"../secret.glsl\"",
                                  resolveInclude: { _ in "x" }),
            .failure(.unsafeIncludePath("../secret.glsl"))
        )
        XCTAssertEqual(
            Policy.expandIncludes(source: "//!include \"/etc/passwd\"",
                                  resolveInclude: { _ in "x" }),
            .failure(.unsafeIncludePath("/etc/passwd"))
        )
        // Inline mention is not a directive.
        XCTAssertEqual(
            Policy.expandIncludes(source: "code //!include \"a.glsl\"",
                                  resolveInclude: { _ in nil }),
            .success("code //!include \"a.glsl\"")
        )
        XCTAssertNil(Policy.includeDirectiveName("//!include a.glsl"))
        XCTAssertEqual(Policy.includeDirectiveName("  //!include \"a.glsl\"  "),
                       "a.glsl")
    }

    func testExpandIncludesDepthCap() {
        var files: [String: String] = [:]
        for i in 0 ..< 12 {
            files["f\(i).glsl"] = "//!include \"f\(i + 1).glsl\""
        }
        files["f12.glsl"] = "leaf"
        let result = Policy.expandIncludes(
            source: "//!include \"f0.glsl\"",
            resolveInclude: { files[$0] }
        )
        if case .failure(.includeTooDeep) = result {
            // expected
        } else {
            XCTFail("expected includeTooDeep, got \(result)")
        }
    }

    func testVariantWarmupMasksSyncWaterFogAndPcss() {
        typealias Warmup = MaterialVariantWarmupPolicy
        // Water warms the fog variant, never the unlit base.
        XCTAssertEqual(Warmup.variantMask(for: "water"), Warmup.fog)
        XCTAssertEqual(Warmup.variantMask(for: "underwater"), 0)
        XCTAssertEqual(Warmup.variantMask(for: "sky", ssrEnabled: true,
                                          vsmEnabled: true), 0)
        // Lit skinned scene materials take SSR+VSM only when active.
        for name in ["prim_lit", "prim_lit_mask", "prim_lit_blend"] {
            XCTAssertEqual(Warmup.variantMask(for: name),
                           Warmup.skinnedSceneVariantMask)
            XCTAssertEqual(
                Warmup.variantMask(for: name, ssrEnabled: true, vsmEnabled: true),
                Warmup.skinnedSceneVariantMask | Warmup.ssr | Warmup.vsm
            )
        }
        // The 2-pass blend never takes VSM, even under PCSS.
        XCTAssertEqual(
            Warmup.variantMask(for: "prim_lit_blend_2pass",
                               ssrEnabled: true, vsmEnabled: true),
            Warmup.skinnedSceneVariantMask | Warmup.ssr
        )
        // Unskinned scene + unknown names share the scene mask.
        for name in ["terrain", "prim_mirror", "something_new"] {
            XCTAssertEqual(
                Warmup.variantMask(for: name, vsmEnabled: true),
                Warmup.sceneVariantMask | Warmup.vsm
            )
        }
        // Unlit prims: fog + skinning, SSR/VSM ignored.
        XCTAssertEqual(
            Warmup.variantMask(for: "prim_blend", ssrEnabled: true, vsmEnabled: true),
            Warmup.fog | Warmup.skinning
        )
        // STE / motion-vector bits are never warmed.
        XCTAssertEqual(
            Warmup.variantMask(for: "prim_lit", ssrEnabled: true, vsmEnabled: true)
                & 0x180, 0
        )
    }

    // Session 1982 (Android 31de1ecd): unlit materials keep
    // the baseColor Beer-Lambert spectral tint; emissive,
    // postAdd and caustics stay lit-only inside the guard.
    func testWaterFogSpectralTint1982() {
        typealias Tint = WaterFogSpectralTintPolicy
        XCTAssertEqual(Tint.beerCoefficients, [0.045, 0.0202, 0.014])
        let shallow = Tint.spectralTint(depth: 0, density: 2)
        XCTAssertEqual(shallow[2], 1, accuracy: 1e-12)
        let deep = Tint.spectralTint(depth: 10, density: 2)
        XCTAssertLessThan(deep[0], deep[1])
        XCTAssertLessThan(deep[1], deep[2])
        XCTAssertEqual(deep[2], 1, accuracy: 1e-12)
        XCTAssertEqual(
            Tint.spectralTint(depth: .nan, density: 2),
            Tint.spectralTint(depth: 0.1, density: 2))
        XCTAssertEqual(
            Tint.spectralTint(depth: 10, density: .infinity),
            [1, 1, 1])
        XCTAssertEqual(
            Tint.application(lit: false),
            Tint.Application(
                baseColor: true, emissive: false,
                postAdd: false, caustics: false))
        XCTAssertEqual(
            Tint.application(lit: true),
            Tint.Application(
                baseColor: true, emissive: true,
                postAdd: true, caustics: true))
        let fixed = """
            vec3 beerTrans = exp(-l * kd * vec3(0.045, 0.0202, 0.014));
            //!ifndef PBR_WATER_FOG_UNLIT
            material.emissive.rgb *= spectralTint;
            postAdd *= spectralTint;
            //!endif
            material.baseColor.rgb *= spectralTint;
            """
        XCTAssertTrue(
            Tint.expandedSourceKeepsUnlitBaseColorTint(fixed))
        let regressed = """
            vec3 beerTrans = exp(-l * kd * vec3(0.045, 0.0202, 0.014));
            //!ifndef PBR_WATER_FOG_UNLIT
            material.baseColor.rgb *= spectralTint;
            material.emissive.rgb *= spectralTint;
            postAdd *= spectralTint;
            //!endif
            """
        XCTAssertFalse(
            Tint.expandedSourceKeepsUnlitBaseColorTint(regressed))
        XCTAssertFalse(
            Tint.expandedSourceKeepsUnlitBaseColorTint(
                "material.baseColor.rgb *= spectralTint;"))
    }
}

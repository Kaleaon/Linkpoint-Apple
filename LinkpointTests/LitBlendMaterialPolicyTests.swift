import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 519 vectors for Android PR #392 (lit
/// transparent blend PBR materials, iOS Filament/Metal
/// translation). UNVERIFIED-ON-APPLE until Appetize/Xcode.
final class LitBlendMaterialPolicyTests: XCTestCase {
    typealias P = LitBlendMaterialPolicy

    func testLitVariantBlendRouting() {
        XCTAssertEqual(
            P.litVariant(fullbright: false, blend: true,
                         alphaMode: .blend),
            .blend
        )
        XCTAssertEqual(
            P.litVariant(fullbright: false, blend: true,
                         alphaMode: .blend, allowLitBlend: false),
            .unlit
        )
        XCTAssertEqual(
            P.litVariant(fullbright: true, blend: true,
                         alphaMode: .blend),
            .unlit
        )
    }

    func testLitVariantMaskAndOpaqueUnchanged() {
        XCTAssertEqual(
            P.litVariant(fullbright: false, blend: false,
                         alphaMode: .mask),
            .masked
        )
        XCTAssertEqual(
            P.litVariant(fullbright: false, blend: false,
                         alphaMode: .mask, glow: 0.5),
            .unlit
        )
        XCTAssertEqual(
            P.litVariant(fullbright: false, blend: false,
                         alphaMode: .opaque, colorAlpha: 0.99),
            .opaque
        )
        XCTAssertEqual(
            P.litVariant(fullbright: false, blend: false,
                         alphaMode: .opaque, colorAlpha: 0.98),
            .unlit
        )
        XCTAssertEqual(
            P.litVariant(fullbright: false, blend: true,
                         alphaMode: .opaque, colorAlpha: 1),
            .unlit
        )
        // Non-finite inputs sanitize, never trap or go lit.
        XCTAssertEqual(
            P.litVariant(fullbright: false, blend: false,
                         alphaMode: .opaque, colorAlpha: .nan),
            .unlit
        )
        XCTAssertEqual(
            P.litVariant(fullbright: false, blend: false,
                         alphaMode: .mask, glow: .nan),
            .masked
        )
    }

    func testSelectFaceShader() {
        XCTAssertEqual(
            P.selectFaceShader(resolvedAlpha: .blend,
                               fullbright: false),
            .blendLit
        )
        XCTAssertEqual(
            P.selectFaceShader(resolvedAlpha: .blend,
                               fullbright: false,
                               allowLitBlend: false),
            .unlitBlend
        )
        XCTAssertEqual(
            P.selectFaceShader(resolvedAlpha: .blend,
                               fullbright: true),
            .unlitBlend
        )
        XCTAssertEqual(
            P.selectFaceShader(resolvedAlpha: .blend,
                               fullbright: false, hud: true),
            .unlitBlend
        )
        XCTAssertEqual(
            P.selectFaceShader(resolvedAlpha: .opaque,
                               fullbright: false, hud: true),
            .unlitOpaque
        )
        XCTAssertEqual(
            P.selectFaceShader(resolvedAlpha: .hidden,
                               fullbright: false),
            .hidden
        )
        XCTAssertEqual(
            P.selectFaceShader(resolvedAlpha: .mask,
                               fullbright: false, glow: 0.1),
            .unlitBlend
        )
        XCTAssertEqual(P.FaceShader.blendLit.rawValue, "prim_lit_blend")
        XCTAssertEqual(
            P.FaceShader.blendLit.skinnedMaterialName,
            "prim_lit_skinned_blend"
        )
        XCTAssertTrue(P.FaceShader.blendLit.isTransparent)
    }

    func testCpuSkinningFallback() {
        XCTAssertFalse(P.faceRequiresCpuSkinning(shader: .blendLit))
        XCTAssertFalse(P.faceRequiresCpuSkinning(
            shader: .blendLit, hasBlendSkinnedShader: false
        ))
        XCTAssertFalse(P.faceRequiresCpuSkinning(
            shader: .blendLit, hasUnlitSkinnedShader: false
        ))
        XCTAssertTrue(P.faceRequiresCpuSkinning(
            shader: .blendLit, hasBlendSkinnedShader: false,
            hasUnlitSkinnedShader: false
        ))
        XCTAssertEqual(
            P.requiredSkinnedMaterialName(
                alphaMode: .blend, fullbright: false
            ),
            "prim_lit_skinned_blend"
        )
        XCTAssertEqual(
            P.requiredSkinnedMaterialName(
                alphaMode: .blend, fullbright: false,
                allowLitBlend: false
            ),
            "prim_unlit_skinned"
        )
        XCTAssertEqual(
            P.requiredSkinnedMaterialName(
                alphaMode: .blend, fullbright: true
            ),
            "prim_unlit_skinned"
        )
    }

    func testAllowGate() {
        XCTAssertEqual(
            P.allowLitBlend(lowPowerMode: false, conserveTier: false),
            P.AllowDecision(allowed: true, reason: .none)
        )
        XCTAssertEqual(
            P.allowLitBlend(lowPowerMode: true, conserveTier: false)
                .reason,
            .lowPowerMode
        )
        XCTAssertEqual(
            P.allowLitBlend(lowPowerMode: false, conserveTier: true)
                .reason,
            .conserveTier
        )
        XCTAssertEqual(
            P.allowLitBlend(lowPowerMode: false, conserveTier: false,
                            thermalThrottled: true).reason,
            .thermalThrottled
        )
        XCTAssertFalse(
            P.allowLitBlend(lowPowerMode: true, conserveTier: true)
                .allowed
        )
    }

    func testResyncAndBlendPaths() {
        XCTAssertTrue(P.isBlendShaderPath("prim_lit_blend"))
        XCTAssertTrue(P.isBlendShaderPath("prim_lit_skinned_blend"))
        XCTAssertTrue(P.isBlendShaderPath("prim_blend"))
        XCTAssertFalse(P.isBlendShaderPath("prim_lit"))
        XCTAssertTrue(P.needsResync(
            appliedAllowLitBlend: true, currentAllowLitBlend: false,
            appliedShaderPath: "prim_lit_blend"
        ))
        XCTAssertFalse(P.needsResync(
            appliedAllowLitBlend: true, currentAllowLitBlend: true,
            appliedShaderPath: "prim_lit_blend"
        ))
        XCTAssertFalse(P.needsResync(
            appliedAllowLitBlend: true, currentAllowLitBlend: false,
            appliedShaderPath: "prim_lit"
        ))
        XCTAssertTrue(P.usesTransparentPriority(
            shaderPath: "prim_lit_skinned_blend"
        ))
    }

    func testCameraInsideHide() {
        XCTAssertTrue(P.cameraInsideShouldHide(
            shaderPaths: ["prim_lit_blend", "hidden"]
        ))
        XCTAssertTrue(P.cameraInsideShouldHide(
            shaderPaths: ["prim_blend"]
        ))
        XCTAssertFalse(P.cameraInsideShouldHide(
            shaderPaths: ["hidden"]
        ))
        XCTAssertFalse(P.cameraInsideShouldHide(
            shaderPaths: ["prim_lit_blend", "prim_lit"]
        ))
        XCTAssertFalse(P.cameraInsideShouldHide(shaderPaths: []))
    }

    func testTransparencyParsing() {
        XCTAssertEqual(P.parseTransparency(nil).mode, .default)
        XCTAssertTrue(P.parseTransparency(nil).recognized)
        XCTAssertEqual(
            P.parseTransparency("twoPassesOneSide").mode,
            .twoPassesOneSide
        )
        XCTAssertEqual(
            P.parseTransparency(" two_passes_two_sides ").mode,
            .twoPassesTwoSides
        )
        XCTAssertEqual(
            P.parseTransparency("TWOPASSES-ONESIDE").mode, .default
        )
        XCTAssertFalse(P.parseTransparency("bogus").recognized)
        XCTAssertEqual(P.parseTransparency("bogus").mode, .default)
    }

    func testDescriptorsAndAlphaMath() {
        XCTAssertEqual(P.litBlendDescriptor.name, "prim_lit_blend")
        XCTAssertEqual(P.litBlendDescriptor.shadingModel, "lit")
        XCTAssertEqual(P.litBlendDescriptor.blending, "transparent")
        XCTAssertFalse(P.litBlendDescriptor.depthWrite)
        XCTAssertTrue(P.litBlendDescriptor.isCoreMaterial)
        XCTAssertEqual(P.litBlendDescriptor.maxCachedInstances, 256)
        XCTAssertFalse(P.litSkinnedBlendDescriptor.isCoreMaterial)
        XCTAssertEqual(
            P.litSkinnedBlendDescriptor.maxCachedInstances, 128
        )
        XCTAssertTrue(
            P.litSkinnedBlendDescriptor.requires.contains("boneWeights")
        )
        XCTAssertEqual(
            P.effectiveAlpha(textureEntryAlpha: 0.5,
                             baseColorAlpha: 0.5),
            0.25, accuracy: 0.0001
        )
        XCTAssertEqual(
            P.effectiveAlpha(textureEntryAlpha: 2, baseColorAlpha: 1),
            1, accuracy: 0.0001
        )
        XCTAssertEqual(
            P.effectiveAlpha(textureEntryAlpha: .nan,
                             baseColorAlpha: 1),
            0, accuracy: 0.0001
        )
        let premul = P.premultipliedBaseColor(
            r: 1, g: 0.5, b: 0, a: 0.5
        )
        XCTAssertEqual(premul.r, 0.5, accuracy: 0.0001)
        XCTAssertEqual(premul.g, 0.25, accuracy: 0.0001)
        XCTAssertEqual(premul.a, 0.5, accuracy: 0.0001)
    }

    func testCacheKeyBlendedDistinguishes() {
        let blend = P.LitInstanceKey.ofBlend(
            colorR: 1, colorG: 1, colorB: 1, colorA: 0.5,
            textureNative: 7, roughness: 0.4, metallic: 0,
            doubleSided: false
        )
        var opaque = blend
        opaque.blended = false
        XCTAssertTrue(blend.blended)
        XCTAssertFalse(blend.masked)
        XCTAssertNotEqual(blend, opaque)
    }
}

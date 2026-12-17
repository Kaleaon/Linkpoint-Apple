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

    func testHighlightBlendPathAndResyncSkip() {
        typealias P = LitBlendMaterialPolicy
        XCTAssertTrue(P.isBlendShaderPath("prim_blend"))
        XCTAssertTrue(P.isBlendShaderPath("prim_lit_blend"))
        XCTAssertTrue(P.isBlendShaderPath("prim_blend_highlight"))
        XCTAssertFalse(P.isBlendShaderPath("prim_lit"))
        XCTAssertFalse(P.isBlendShaderPath("prim_lit_mask"))
        XCTAssertFalse(P.isBlendShaderPath("prim"))
        XCTAssertFalse(P.isBlendShaderPath("prim_mirror"))
        XCTAssertFalse(P.isBlendShaderPath("hidden"))
        XCTAssertFalse(P.isBlendShaderPath("hidden_water_prim"))
        // Highlight faces never rebind for allowLitBlend flips.
        XCTAssertFalse(P.needsResync(
            appliedAllowLitBlend: true,
            currentAllowLitBlend: false,
            appliedShaderPath: "prim_blend_highlight"
        ))
        XCTAssertFalse(P.needsResync(
            appliedAllowLitBlend: false,
            currentAllowLitBlend: true,
            appliedShaderPath: "prim_blend_highlight"
        ))
        XCTAssertTrue(P.needsResync(
            appliedAllowLitBlend: true,
            currentAllowLitBlend: false,
            appliedShaderPath: "prim_lit_blend"
        ))
        XCTAssertTrue(P.needsResync(
            appliedAllowLitBlend: false,
            currentAllowLitBlend: true,
            appliedShaderPath: "prim_blend"
        ))
        XCTAssertFalse(P.needsResync(
            appliedAllowLitBlend: true,
            currentAllowLitBlend: true,
            appliedShaderPath: "prim_lit_blend"
        ))
        XCTAssertFalse(P.needsResync(
            appliedAllowLitBlend: true,
            currentAllowLitBlend: false,
            appliedShaderPath: "prim_lit"
        ))
    }

    func testHighlightTransparentEligibility() {
        typealias P = LitBlendMaterialPolicy
        XCTAssertFalse(P.shouldHighlightTransparentFace(
            highlightTransparent: false, faceAlpha: 0.5,
            resolvedAlpha: .blend
        ))
        XCTAssertFalse(P.shouldHighlightTransparentFace(
            highlightTransparent: true, hud: true,
            faceAlpha: 0.5, resolvedAlpha: .blend
        ))
        XCTAssertFalse(P.shouldHighlightTransparentFace(
            highlightTransparent: true, isMirror: true,
            faceAlpha: 0.5, resolvedAlpha: .blend
        ))
        XCTAssertFalse(P.shouldHighlightTransparentFace(
            highlightTransparent: true, resolvedAlpha: .opaque
        ))
        XCTAssertFalse(P.shouldHighlightTransparentFace(
            highlightTransparent: true, resolvedAlpha: .mask
        ))
        // Fullbright MASK routes to unlit blend: highlights.
        XCTAssertTrue(P.shouldHighlightTransparentFace(
            highlightTransparent: true, resolvedAlpha: .mask,
            fullbright: true
        ))
        XCTAssertTrue(P.shouldHighlightTransparentFace(
            highlightTransparent: true, resolvedAlpha: .blend
        ))
        XCTAssertTrue(P.shouldHighlightTransparentFace(
            highlightTransparent: true, faceAlpha: 0.5,
            resolvedAlpha: .opaque
        ))
        XCTAssertTrue(P.shouldHighlightTransparentFace(
            highlightTransparent: true, resolvedAlpha: .hidden
        ))
    }

    func testEntityBlendRenderStateHighlight() {
        typealias P = LitBlendMaterialPolicy
        let highlighted = P.resolveEntityBlendRenderState(
            shaderPaths: [
                "prim_blend_highlight", "prim_blend_highlight",
            ]
        )
        XCTAssertTrue(highlighted.hasBlend)
        XCTAssertTrue(highlighted.allBlend)
        XCTAssertEqual(
            highlighted.priority, .transparentAndParticles
        )
        XCTAssertEqual(highlighted.waterCaster, .nonCaster)
        let hiddenOnly = P.resolveEntityBlendRenderState(
            shaderPaths: ["hidden", "hidden"]
        )
        XCTAssertFalse(hiddenOnly.hasBlend)
        XCTAssertFalse(hiddenOnly.allBlend)
        XCTAssertEqual(hiddenOnly.priority, .opaqueWorld)
        XCTAssertEqual(hiddenOnly.waterCaster, .caster)
        let mixed = P.resolveEntityBlendRenderState(
            shaderPaths: ["prim_lit", "prim_blend_highlight"]
        )
        XCTAssertTrue(mixed.hasBlend)
        XCTAssertFalse(mixed.allBlend)
        XCTAssertEqual(mixed.priority, .transparentAndParticles)
        XCTAssertEqual(mixed.waterCaster, .caster)
        let mirror = P.resolveEntityBlendRenderState(
            shaderPaths: ["prim_blend_highlight"], isMirror: true
        )
        XCTAssertTrue(mirror.hasBlend)
        XCTAssertTrue(mirror.allBlend)
        XCTAssertEqual(mirror.priority, .transparentAndParticles)
        XCTAssertEqual(
            mirror.waterCaster, .preserveMirrorOwnership
        )
        let empty = P.resolveEntityBlendRenderState(
            shaderPaths: []
        )
        XCTAssertFalse(empty.hasBlend)
        XCTAssertFalse(empty.allBlend)
        XCTAssertEqual(empty.priority, .opaqueWorld)
        XCTAssertEqual(empty.waterCaster, .caster)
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

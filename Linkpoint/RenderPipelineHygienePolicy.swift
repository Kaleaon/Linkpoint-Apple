// Linkpoint for iOS — render-pipeline hygiene policy
// (mirror cycle 558).
//
// Translation of Android PR #554 (merge 32e5b083, head
// 5e7b65d0, base 94c024f8, 8 files +806/-117) "Fix GLES
// 3.0 offscreen FBO precision, EGL context loss,
// multi-view camera, PBR fullbright, sky discs, and GL
// state hygiene". Android facts pinned:
// 1. Offscreen formats: ES3 depth renderbuffer probes
//    DEPTH_COMPONENT24 then 16 (ES2: 16 only); colour
//    probes RGBA16F, then R11F_G11F_B10F, then RGBA8
//    (ES2: RGBA), each verified by FBO completeness /
//    glGetError, rejected candidates deleted; the chosen
//    spec feeds scene, bloom and DoF targets alike.
// 2. Sky: offscreen passes upload raw linear atmosphere
//    radiance (POST_BLOOM tone-maps exactly once), direct
//    passes pre-tone-mapped colours; sun disc/halo colour
//    is sunDiffuse, scene light colour is lightDiffuse
//    (night moonlight must not tint the sun disc); both
//    sky shaders gate sun disc/halo and moon disc/glow
//    by horizonMask = smoothstep(0.0, 0.04, d.z).
// 3. EGL_CONTEXT_LOST (0x300E) is classified apart from
//    surface errors and not-ready at make-current (window
//    + offscreen) and swap; recovery drops every stale
//    GL handle WITHOUT glDelete* on the dead context,
//    recreates the context, re-attaches a still-valid
//    Surface and re-initialises; uniform-buffer handles
//    reset to 0 the same way.
// 4. Per-view camera: renderWorldViewport copies
//    pose.eye into a preallocated viewCamPos and feeds
//    THAT to frame uniforms, terrain, water, weather and
//    draw buckets — never the shared camPos another view
//    may have overwritten.
// 5. Fullbright routing: a fullbright face that is PBR,
//    has an emissive map, any emissive factor > 0, or a
//    base/emissive KHR transform routes to PRIM_LIT with
//    uFullbright = 1 (KHR UVs + emissive survive); plain
//    fullbright keeps PRIM_UNLIT; rigged-with-bones wins
//    over both. In the lit shader emissive is added
//    AFTER the fullbright mix (removed from both shaded
//    branches, so it is neither dimmed nor doubled).
// 6. State hygiene: weather/god-ray passes restore
//    blend func (SRC_ALPHA, ONE_MINUS_SRC_ALPHA), disable
//    blend and re-enable cull face; every texture upload
//    activates TEXTURE0 first and unbinds in a finally.
//
// iOS parameters (translation, never Android/macOS copy):
// Filament on Metal (iosArm64 / iosSimulatorArm64
// XCFramework); there is no EGL/GLES here, so (1) becomes
// Metal pixel-format probing for the offscreen passes
// Filament does not own (refraction/bloom/DoF targets),
// (3) becomes Metal device / Filament engine loss, and
// (6) becomes encoder-state restore. Single window,
// touch shell; strict lifecycle: recovery never runs
// GPU work while backgrounded — it defers to scene
// activation (iOS kills background GPU use). The live
// half of (2) lands in materials/sky.mat this cycle:
// sun/moon disc contributions gain the horizon mask
// (the dome already gates on uSunUp/uMoonUp and
// tone-maps once via toneMapSky; credited, not redone).
// LitShaderContractPolicy (cycle 554, credited) owns
// normal ordering + emissive exposure weight; this
// policy owns only the PR #554 orderings above.
// FilamentHandleLifecyclePolicy (cycle 557, credited)
// owns skybox/refraction/water handle orderings.
//
// Defects in the origin NOT copied:
// - R11F_G11F_B10F has NO alpha channel, yet Android
//   accepts it for the scene target whose alpha later
//   passes may read. Here alpha-less formats are only
//   candidates for passes that declare alpha unused.
// - Emissive factor test is `> 0` per channel with no
//   finiteness guard: NaN emissive silently routes
//   unlit. Here non-finite emissive counts as present
//   (lit path, where it can be sanitised) — fail safe.
// - handleContextLost re-initialises immediately even
//   if the surface is gone-but-context-created, and has
//   no re-entrancy guard: a second CONTEXT_LOST during
//   recovery re-enters. Here recovery is a plan value
//   with an already-recovering gate and a foreground
//   gate; the caller owns cadence.
// - Source-text contract tests (contains) can be fooled
//   by comments. The sky validator here strips line
//   comments and checks every disc contribution.
// - Texture-upload finally unbinds TEXTURE0 even if the
//   caller had a different texture bound there before.
//   Here the restore step names the prior binding.
//
// UNVERIFIED-ON-APPLE (no Xcode here; Appetize owed).

import Foundation

enum RenderPipelineHygienePolicy {
    // MARK: - 1. Offscreen format probing (Metal)

    /// Metal pixel formats an offscreen pass may probe,
    /// in Android's preference order translated: HDR
    /// float first, packed float second, 8-bit last.
    enum ColorFormat: Equatable {
        case rgba16Float
        case rg11b10Float
        case rgba8Unorm

        var isHdrFloat: Bool { self != .rgba8Unorm }
        /// rg11b10Float carries no alpha channel.
        var hasAlpha: Bool { self != .rg11b10Float }
    }

    enum DepthFormat: Equatable {
        case depth32Float
        case depth24UnormStencil8
        case depth16Unorm

        var depthBits: Int {
            switch self {
            case .depth32Float: return 32
            case .depth24UnormStencil8: return 24
            case .depth16Unorm: return 16
            }
        }
    }

    /// Colour candidates for one offscreen pass. The
    /// alpha-less packed format is offered only when the
    /// pass declares alpha unused (origin defect above).
    /// A non-HDR-capable device gets the 8-bit format
    /// alone, mirroring the ES2 fallback.
    static func colorCandidates(hdrCapable: Bool,
                                alphaRequired: Bool) -> [ColorFormat] {
        guard hdrCapable else { return [.rgba8Unorm] }
        if alphaRequired { return [.rgba16Float, .rgba8Unorm] }
        return [.rgba16Float, .rg11b10Float, .rgba8Unorm]
    }

    /// Depth candidates: at least Android's 24-bit floor
    /// first (32F, then 24), 16-bit only as last resort;
    /// a device without 32F/24 support starts at 16.
    static func depthCandidates(supports32Float: Bool,
                                supports24: Bool) -> [DepthFormat] {
        var out: [DepthFormat] = []
        if supports32Float { out.append(.depth32Float) }
        if supports24 { out.append(.depth24UnormStencil8) }
        out.append(.depth16Unorm)
        return out
    }

    /// First candidate the probe accepts, probing in
    /// order and stopping at the first success — the
    /// FBO-completeness walk. Returns nil when every
    /// candidate is rejected (pass must disable itself,
    /// never render into an unverified target). The
    /// SAME chosen format feeds scene/bloom/DoF targets
    /// of one pass family, as in the origin.
    static func selectColorFormat(hdrCapable: Bool,
                                  alphaRequired: Bool,
                                  probe: (ColorFormat) -> Bool) -> ColorFormat? {
        colorCandidates(hdrCapable: hdrCapable,
                        alphaRequired: alphaRequired).first(where: probe)
    }

    static func selectDepthFormat(supports32Float: Bool,
                                  supports24: Bool,
                                  probe: (DepthFormat) -> Bool) -> DepthFormat? {
        depthCandidates(supports32Float: supports32Float,
                        supports24: supports24).first(where: probe)
    }

    // MARK: - 2. Sky colour + horizon gate

    /// Which sky colours a pass uploads. Offscreen
    /// (post chain will tone-map) = raw linear radiance,
    /// tone-mapped exactly once downstream; direct =
    /// pre-tone-mapped. Never both.
    enum SkyColorSpace: Equatable {
        case linearRadiance
        case toneMapped
    }

    static func skyColorSpace(directToScreen: Bool) -> SkyColorSpace {
        directToScreen ? .toneMapped : .linearRadiance
    }

    struct SkyColors: Equatable {
        var horizon: [Float]
        var zenith: [Float]
        /// Sun disc/halo colour: ALWAYS sunDiffuse.
        var sunColor: [Float]
        /// Scene light colour: ALWAYS lightDiffuse.
        var sceneLightColor: [Float]
    }

    /// Resolve sky colours keeping sunDiffuse (disc) and
    /// lightDiffuse (scene light) separate — at night
    /// lightDiffuse is cool moonlight and must not tint
    /// the sun disc. Horizon/zenith pick the linear or
    /// tone-mapped triple by pass kind; malformed triples
    /// (not 3 finite components) reject the whole sample
    /// so stale colours stay rather than NaN uploading.
    static func resolveSkyColors(linearHorizon: [Float],
                                 linearZenith: [Float],
                                 toneMappedHorizon: [Float],
                                 toneMappedZenith: [Float],
                                 sunDiffuse: [Float],
                                 lightDiffuse: [Float],
                                 directToScreen: Bool) -> SkyColors? {
        let triples = [linearHorizon, linearZenith, toneMappedHorizon,
                       toneMappedZenith, sunDiffuse, lightDiffuse]
        guard triples.allSatisfy({ $0.count == 3 && $0.allSatisfy { $0.isFinite } })
        else { return nil }
        return SkyColors(
            horizon: directToScreen ? toneMappedHorizon : linearHorizon,
            zenith: directToScreen ? toneMappedZenith : linearZenith,
            sunColor: sunDiffuse,
            sceneLightColor: lightDiffuse
        )
    }

    /// Horizon mask for sun/moon disc + halo/glow:
    /// smoothstep(0.0, 0.04, directionZ), exactly the
    /// origin's gate. At/below the horizon discs
    /// contribute nothing; 0.04 (~2.3 degrees) and above
    /// they are unattenuated. Non-finite direction
    /// contributes nothing (fail dark, never NaN).
    static func horizonMask(directionZ: Float) -> Float {
        guard directionZ.isFinite else { return 0 }
        let t = min(max(directionZ / 0.04, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Validate a sky .mat source carries the horizon
    /// gate on BOTH disc contributions. Line comments
    /// are stripped first (origin's raw-contains test
    /// could be fooled by a comment); every
    /// `color +=` disc line must multiply by the mask.
    static func skySourceHasHorizonGate(_ source: String) -> Bool {
        let stripped = source.split(separator: "\n").map { line -> String in
            if let range = line.range(of: "//") {
                return String(line[..<range.lowerBound])
            }
            return String(line)
        }.joined(separator: "\n")
        guard stripped.contains("float horizonMask = smoothstep(0.0, 0.04, dir.z);")
        else { return false }
        let discLines = stripped.split(separator: "\n").filter {
            $0.contains("sunTex") && $0.contains("color +=")
                || $0.contains("moonTex") && $0.contains("color +=")
        }
        return discLines.count == 2
            && discLines.allSatisfy { $0.contains("horizonMask") }
    }

    // MARK: - 3. Device/context loss

    /// Typed outcome of a make-current / present call,
    /// Android's GlesEglStatus translated to Metal.
    enum PresentStatus: Equatable {
        case ok
        case deviceLost
        case surfaceError
        case notReady
    }

    /// Classify: success is ok regardless of a stale
    /// error code; only the device-lost error class
    /// triggers recovery, everything else is a surface
    /// error (skip the frame, keep handles).
    static func classifyPresent(succeeded: Bool,
                                deviceLostError: Bool,
                                ready: Bool) -> PresentStatus {
        if !ready { return .notReady }
        if succeeded { return .ok }
        return deviceLostError ? .deviceLost : .surfaceError
    }

    enum RecoveryStep: Equatable {
        case dropStaleHandlesWithoutDestroy
        case resetUniformHandles
        case destroyEngine
        case recreateEngine
        case reattachDrawable
        case reinitialiseResources
        case deferUntilSceneActive
        case alreadyRecovering
        case keepHandlesSkipFrame
    }

    /// Ordered recovery plan for a present status.
    /// Device loss: drop stale handles WITHOUT destroy
    /// calls against the dead device (origin's core
    /// rule), reset uniform handles, recreate, re-attach
    /// a still-valid drawable, re-initialise. iOS
    /// strict lifecycle: while backgrounded the whole
    /// plan defers to scene activation — no GPU work in
    /// background. Re-entrant loss during recovery is a
    /// no-op (origin defect). Surface error / not-ready
    /// keep every handle and skip the frame.
    static func recoveryPlan(status: PresentStatus,
                             sceneActive: Bool,
                             alreadyRecovering: Bool,
                             drawableStillValid: Bool) -> [RecoveryStep] {
        switch status {
        case .ok:
            return []
        case .surfaceError, .notReady:
            return [.keepHandlesSkipFrame]
        case .deviceLost:
            if alreadyRecovering { return [.alreadyRecovering] }
            if !sceneActive { return [.deferUntilSceneActive] }
            var steps: [RecoveryStep] = [
                .dropStaleHandlesWithoutDestroy,
                .resetUniformHandles,
                .destroyEngine,
                .recreateEngine,
            ]
            if drawableStillValid { steps.append(.reattachDrawable) }
            steps.append(.reinitialiseResources)
            return steps
        }
    }

    // MARK: - 4. Per-view camera

    struct ViewCamera: Equatable {
        var eye: [Float]
        var viewIndex: Int
    }

    /// The camera a viewport renders with is ITS OWN
    /// pose eye, copied at viewport entry — never a
    /// shared mutable camera another view (split/PiP/
    /// reflection) may have overwritten. Non-finite eye
    /// rejects the viewport rather than uploading NaN
    /// uniforms.
    static func viewCamera(poseEye: [Float],
                           viewIndex: Int) -> ViewCamera? {
        guard poseEye.count == 3,
              poseEye.allSatisfy({ $0.isFinite }),
              viewIndex >= 0 else { return nil }
        return ViewCamera(eye: poseEye, viewIndex: viewIndex)
    }

    /// Every consumer of camera position in one viewport
    /// (frame uniforms, terrain, water, weather, draw
    /// buckets) receives the same per-view eye.
    static let cameraConsumers = [
        "frameUniforms", "terrain", "water", "weather", "drawBuckets",
    ]

    // MARK: - 5. Fullbright PBR/emissive routing

    struct FaceRouting: Equatable {
        var fullbright: Bool
        var isPbr: Bool
        var hasEmissiveMap: Bool
        var emissive: [Float]
        var hasBaseKhrTransform: Bool
        var hasEmissiveKhrTransform: Bool
        var isRigged: Bool
        var hasBoneMatrices: Bool
    }

    enum Program: Equatable {
        case primLit
        case primUnlit
        case riggedMesh
    }

    /// A fullbright face needs the lit program (KHR UV
    /// transforms + emissive survive) when it is PBR,
    /// has an emissive map, any emissive factor > 0, or
    /// a base/emissive KHR transform. Non-finite emissive
    /// counts as present (fail safe to lit; origin's
    /// bare `> 0` routed NaN to unlit).
    static func requiresLitFullbright(_ face: FaceRouting) -> Bool {
        if face.isPbr || face.hasEmissiveMap
            || face.hasBaseKhrTransform
            || face.hasEmissiveKhrTransform { return true }
        return face.emissive.contains { !$0.isFinite || $0 > 0 }
    }

    /// Rigged-with-bones wins over fullbright routing;
    /// plain fullbright keeps the unlit fast path;
    /// everything else is lit. Fullbright on the lit
    /// program sets uFullbright = 1 (see below).
    static func resolveProgram(_ face: FaceRouting) -> Program {
        if face.isRigged && face.hasBoneMatrices { return .riggedMesh }
        if face.fullbright && !requiresLitFullbright(face) { return .primUnlit }
        return .primLit
    }

    /// Lit-shader emissive placement: added AFTER the
    /// fullbright mix, exactly once — neither dimmed by
    /// the mix nor doubled across shaded branches.
    /// Returns the composed colour for one channel:
    /// mix(shaded, base, clamp(fullbright)) + emissive.
    static func composeLitChannel(shaded: Float,
                                  base: Float,
                                  fullbright: Float,
                                  emissive: Float) -> Float {
        let f = fullbright.isFinite ? min(max(fullbright, 0), 1) : 0
        let e = emissive.isFinite ? emissive : 0
        return shaded + (base - shaded) * f + e
    }

    // MARK: - 6. Encoder/state hygiene

    enum StateRestore: Equatable {
        case restoreBlendFuncSrcAlphaOneMinusSrcAlpha
        case disableBlend
        case enableCullFace
        case restoreDepthWrite
        case restorePriorTextureBinding
    }

    /// After a pass that changed blend/cull/depth state
    /// (weather precip, god rays in the origin), restore
    /// the canonical state in this order before the next
    /// pass draws.
    static let passStateRestore: [StateRestore] = [
        .restoreBlendFuncSrcAlphaOneMinusSrcAlpha,
        .disableBlend,
        .enableCullFace,
        .restoreDepthWrite,
    ]

    /// Texture upload discipline: activate unit 0, bind,
    /// upload, then restore the PRIOR binding in a
    /// finally-equivalent — even when the upload throws.
    /// (Origin unbound to 0 unconditionally, clobbering
    /// a caller's binding; here prior is named.)
    enum UploadStep: Equatable {
        case activateTextureUnit0
        case bindTarget
        case upload
        case restorePriorBinding
    }

    static func uploadPlan(uploadSucceeded: Bool) -> [UploadStep] {
        // Restore runs on both paths: success and failure.
        _ = uploadSucceeded
        return [.activateTextureUnit0, .bindTarget,
                .upload, .restorePriorBinding]
    }
}

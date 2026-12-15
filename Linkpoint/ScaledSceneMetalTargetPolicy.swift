import Foundation

// Mirror cycle 594 (iOS): scaled-scene offscreen render
// target contract, translated to Metal/Filament.
//
// Origin: Android PR #662 (merge aa60dca0, head
// 39e56524) "feat(gles): offscreen scaled scene FBO
// with bilinear composite and draw-distance scaling"
// (6 files, +940/-90):
// - GlesRenderScaleController quantizes the governor
//   profile scale onto 0.50/0.65/0.72/0.80/0.90/1.00
//   with 0.03 hysteresis and a 500 ms resize cooldown;
//   ES 2.0 or a broken FBO falls back immediately to
//   1.00; scaled dimensions are even (clean half-res
//   bloom/DoF) with a 16 px floor.
// - GlesPostBloomPass allocates sceneFbo at scaled
//   dimensions independent of the native viewport and
//   bloomFboA/B + dofFboA/B (+ sampleable depth) only
//   when bloom/DoF is active, so Battery Saver and
//   Picture-in-Picture allocate only sceneFbo; a scaled
//   scene without post-processing is blit linearly to
//   the default framebuffer, native viewport restored
//   before HUD drawing.
// - GlesWorldRenderer applies effective draw distance
//   (governor drawDistanceScale, 64 m floor, user pref
//   never mutated) across frustum culling, labels,
//   object/light sync, particles and preload; forwards
//   thermalPressure + gpuOverloaded to the frame
//   governor; mono path only (cubemap capture and
//   stereo preview stay on the default framebuffer);
//   telemetry reports the real applied scale percent.
// - Graphics settings enable dynamic resolution on
//   ES 3.0+ and badge/summarize it only on ES 2.0.
//
// iOS audit at 4af39081: code search ScaledScene and
// MetalRenderTarget both 0 - no scaled-scene target
// contract; AdaptiveFrameGovernor, FilamentRenderPolicy
// and PictureInPicturePolicy credited, not duplicated.
// This policy pins the decisions in iOS parameters; it
// allocates nothing itself.
//
// iOS parameters (translation, never an Android GLES
// or macOS copy): the offscreen target is a Metal /
// Filament render target composited into the single
// window's drawable; HUD and touch UI always draw and
// hit-test at native drawable size inside the safe
// areas (notch / home indicator), never at scaled
// scene size, with 44 pt touch targets unaffected by
// render scale. Rotation, Split View and size-class
// changes are native-size changes, not scale changes.
// Scene-inactive/background: no new target allocation
// and no composite from the background; a pending
// scale transition is deferred and re-evaluated on
// activation. Memory warning: auxiliary bloom/DoF
// targets are releasable first, the scene target next,
// falling back to native direct rendering - never a
// half-allocated set presented as complete. Thermal
// pressure maps to the governor caps below. No new
// entitlement; same vectors govern iosArm64 and
// iosSimulatorArm64. UNVERIFIED-ON-APPLE.
//
// Defects not copied:
// - Android quantizeScale(NaN) lands on 0.50 (every
//   distance comparison is false); here non-finite
//   input fails closed to native 1.00.
// - Android scaledDimensions coerces a non-positive
//   native size to 1 px and fabricates a target; here
//   invalid native size or a size past the device cap
//   yields no plan.
// - Android cooldown lets a backwards clock transition
//   immediately (negative elapsed is outside the
//   window); here it is treated as inside cooldown.
// - Android degrades silently when a requested bloom
//   or depth attachment is unusable; here a requested
//   but invalid/incomplete attachment set fails closed
//   to native direct rendering with a reason, so
//   telemetry never claims a scaled/post path that is
//   not actually complete.

enum ScaledSceneMetalTargetPolicy {
    static let minimumScale: Float = 0.50
    static let maximumScale: Float = 1.00
    static let hysteresisBand: Float = 0.03
    static let loadPressureRatio: Float = 1.08
    static let transitionCooldownNanos: Int64 = 500_000_000
    static let discreteScaleSteps: [Float] = [
        0.50, 0.65, 0.72, 0.80, 0.90, 1.00,
    ]
    static let minimumTargetDimension = 16
    static let drawDistanceFloorMeters: Float = 64
    static let minimumTouchTarget: Double = 44
    static let compositeIsLinear = true
    static let hudDrawsAtNativeSizeAfterComposite = true

    // MARK: Capability (ES 3.0+ gate, translated)

    struct Capability: Equatable, Sendable {
        var dynamicResolutionEnabled: Bool
        var badge: String?
        var unsupportedSummary: String?
    }

    static func capability(
        metalTargetSupported: Bool, targetBroken: Bool
    ) -> Capability {
        if metalTargetSupported, !targetBroken {
            return Capability(
                dynamicResolutionEnabled: true,
                badge: nil, unsupportedSummary: nil
            )
        }
        return Capability(
            dynamicResolutionEnabled: false,
            badge: "Metal",
            unsupportedSummary: "Dynamic resolution scaling requires a "
                + "working Metal render target"
        )
    }

    // MARK: Scale profile and quantization

    struct Profile: Equatable, Sendable {
        var enabled: Bool
        var minScale: Float
        var maxScale: Float
    }

    static func quantizeScale(_ rawScale: Float) -> Float {
        guard rawScale.isFinite else { return maximumScale }
        let clamped = min(max(rawScale, minimumScale), maximumScale)
        var best = discreteScaleSteps[0]
        var bestDistance = abs(clamped - best)
        for candidate in discreteScaleSteps.dropFirst() {
            let distance = abs(clamped - candidate)
            if distance < bestDistance {
                best = candidate
                bestDistance = distance
            }
        }
        return best
    }

    static func resolveTargetScale(
        profile: Profile,
        metalTargetSupported: Bool,
        targetBroken: Bool,
        emaFrameTimeMs: Float,
        targetFrameTimeMs: Float
    ) -> Float {
        guard metalTargetSupported, !targetBroken, profile.enabled,
              profile.minScale.isFinite, profile.maxScale.isFinite
        else { return maximumScale }
        let maxScale = min(
            max(profile.maxScale, minimumScale), maximumScale
        )
        let minScale = min(
            max(profile.minScale, minimumScale), maxScale
        )
        if emaFrameTimeMs.isFinite, targetFrameTimeMs.isFinite,
           emaFrameTimeMs > 0, targetFrameTimeMs > 0,
           emaFrameTimeMs > targetFrameTimeMs * loadPressureRatio {
            // Fragment fill-rate scales quadratically
            // with linear render scale.
            let loadScale = Float(
                (Double(targetFrameTimeMs)
                    / Double(emaFrameTimeMs)).squareRoot()
            )
            return min(maxScale, min(max(loadScale, minScale), maxScale))
        }
        return maxScale
    }

    /// Stateful controller: hysteresis + cooldown, with
    /// immediate native fallback. Main-thread confined,
    /// like AdaptiveFrameGovernor.
    final class Controller {
        private(set) var activeScale: Float = 1.00
        private var lastTransitionNanos: Int64 = 0
        private var hasTransitioned = false

        func reset() {
            activeScale = 1.00
            lastTransitionNanos = 0
            hasTransitioned = false
        }

        func update(
            profile: Profile,
            metalTargetSupported: Bool,
            targetBroken: Bool,
            emaFrameTimeMs: Float,
            targetFrameTimeMs: Float,
            nowNanos: Int64,
            sceneActive: Bool = true,
            forceImmediate: Bool = false
        ) -> Float {
            if !metalTargetSupported || targetBroken {
                if activeScale != maximumScale {
                    activeScale = maximumScale
                    lastTransitionNanos = nowNanos
                    hasTransitioned = true
                }
                return maximumScale
            }
            // No reallocation while backgrounded; the
            // pending transition re-evaluates on the
            // first active frame.
            guard sceneActive else { return activeScale }
            let rawTarget = resolveTargetScale(
                profile: profile,
                metalTargetSupported: true, targetBroken: false,
                emaFrameTimeMs: emaFrameTimeMs,
                targetFrameTimeMs: targetFrameTimeMs
            )
            let quantized = quantizeScale(rawTarget)
            if abs(quantized - activeScale) < 0.001 {
                return activeScale
            }
            let exceedsCeiling =
                profile.maxScale.isFinite
                    && activeScale > profile.maxScale + 0.001
            if !forceImmediate, !exceedsCeiling,
               abs(rawTarget - activeScale) < hysteresisBand {
                return activeScale
            }
            if !forceImmediate, hasTransitioned {
                let elapsed = nowNanos - lastTransitionNanos
                if elapsed < transitionCooldownNanos {
                    return activeScale
                }
            }
            activeScale = quantized
            lastTransitionNanos = nowNanos
            hasTransitioned = true
            return activeScale
        }
    }

    // MARK: Dimensions and formats

    struct Dimensions: Equatable, Sendable {
        var width: Int
        var height: Int
    }

    /// Even scaled dimensions, or nil when the native
    /// size is invalid or past the device cap supplied
    /// by the caller (never a fabricated 1 px target).
    static func scaledDimensions(
        nativeWidth: Int, nativeHeight: Int,
        scale: Float, maxDimension: Int
    ) -> Dimensions? {
        guard nativeWidth > 0, nativeHeight > 0,
              maxDimension > 0,
              nativeWidth <= maxDimension,
              nativeHeight <= maxDimension,
              scale.isFinite
        else { return nil }
        if scale >= 0.999 {
            return Dimensions(width: nativeWidth, height: nativeHeight)
        }
        let clamped = min(max(scale, minimumScale), maximumScale)
        func even(_ native: Int) -> Int {
            let raw = Int((Float(native) * clamped).rounded())
            let floored = raw >= 2 ? raw & ~1 : raw
            return min(max(floored, min(minimumTargetDimension, native)),
                       native)
        }
        return Dimensions(
            width: even(nativeWidth), height: even(nativeHeight)
        )
    }

    enum ColorFormat: Equatable, Sendable {
        case bgra8Unorm
        case rgba16Float
        case unsupported
    }

    enum DepthFormat: Equatable, Sendable {
        case depth32Float
        case depth32FloatStencil8
        case unsupported
    }

    // MARK: Allocation plan (fail-closed incomplete)

    struct AllocationPlan: Equatable, Sendable {
        var allocateSceneTarget: Bool
        var allocateBloomTargets: Bool
        var allocateDofTargets: Bool
        var allocateDepthTexture: Bool
        var scene: Dimensions?
        var half: Dimensions?
        var failureReason: String?
    }

    static func allocationPlan(
        metalTargetSupported: Bool,
        targetBroken: Bool,
        scene: Dimensions?,
        wantOffscreenScene: Bool,
        wantBloom: Bool,
        wantDofDepth: Bool,
        colorFormat: ColorFormat,
        depthFormat: DepthFormat,
        depthSampleable: Bool
    ) -> AllocationPlan {
        func none(_ reason: String?) -> AllocationPlan {
            AllocationPlan(
                allocateSceneTarget: false,
                allocateBloomTargets: false,
                allocateDofTargets: false,
                allocateDepthTexture: false,
                scene: nil, half: nil, failureReason: reason
            )
        }
        guard wantOffscreenScene else { return none(nil) }
        guard metalTargetSupported, !targetBroken else {
            return none("metal render target unavailable")
        }
        guard let scene,
              scene.width >= minimumTargetDimension,
              scene.height >= minimumTargetDimension
        else { return none("scene target size invalid") }
        guard colorFormat != .unsupported else {
            return none("scene color format unsupported")
        }
        if wantDofDepth {
            guard depthFormat != .unsupported, depthSampleable else {
                return none("depth texture unsupported for depth of field")
            }
        }
        return AllocationPlan(
            allocateSceneTarget: true,
            allocateBloomTargets: wantBloom,
            allocateDofTargets: wantDofDepth,
            allocateDepthTexture: wantDofDepth,
            scene: scene,
            half: Dimensions(
                width: max(1, scene.width / 2),
                height: max(1, scene.height / 2)
            ),
            failureReason: nil
        )
    }

    // MARK: Composite and lifecycle

    enum CompositePath: Equatable, Sendable {
        case directNative
        case linearBlitToDrawable
        case postCompositeToDrawable
        case deferUntilSceneActive
    }

    static func compositePath(
        plan: AllocationPlan,
        postProcessingActive: Bool,
        sceneActive: Bool
    ) -> CompositePath {
        guard sceneActive else { return .deferUntilSceneActive }
        guard plan.allocateSceneTarget else { return .directNative }
        return postProcessingActive
            ? .postCompositeToDrawable : .linearBlitToDrawable
    }

    enum MemoryWarningAction: Equatable, Sendable {
        case releaseAuxiliaryThenScene
        case releaseScene
        case nothingAllocated
    }

    static func memoryWarningAction(
        plan: AllocationPlan
    ) -> MemoryWarningAction {
        if plan.allocateBloomTargets || plan.allocateDofTargets {
            return .releaseAuxiliaryThenScene
        }
        return plan.allocateSceneTarget
            ? .releaseScene : .nothingAllocated
    }

    // MARK: Draw distance, governor caps, telemetry

    /// Governor-scaled effective draw distance; the
    /// user's configured distance is never mutated and
    /// a sub-64 m user setting stays the floor.
    static func effectiveDrawDistanceMeters(
        userMeters: Float, drawDistanceScale: Float
    ) -> Float {
        guard userMeters.isFinite, userMeters > 0 else { return 0 }
        guard drawDistanceScale.isFinite, drawDistanceScale > 0 else {
            return userMeters
        }
        let floor = min(drawDistanceFloorMeters, userMeters)
        return max(userMeters * min(drawDistanceScale, 1), floor)
    }

    enum ThermalPressure: Equatable, Sendable {
        case none
        case elevated
        case throttling
    }

    struct GovernorCaps: Equatable, Sendable {
        var drawDistanceScale: Float
        var maxRenderScale: Float
    }

    /// Thermal/GPU caps forwarded to the frame governor:
    /// elevated caps at Balanced, throttling forces
    /// Conserve; GPU overload alone never loosens caps.
    static func governorCaps(
        thermal: ThermalPressure, gpuOverloaded: Bool
    ) -> GovernorCaps? {
        switch thermal {
        case .throttling:
            return GovernorCaps(
                drawDistanceScale: 0.60, maxRenderScale: 0.72
            )
        case .elevated:
            return GovernorCaps(
                drawDistanceScale: 0.80, maxRenderScale: 0.90
            )
        case .none:
            return gpuOverloaded
                ? GovernorCaps(
                    drawDistanceScale: 0.80, maxRenderScale: 0.90
                )
                : nil
        }
    }

    static func appliedRenderScalePercent(
        appliedScale: Float, offscreenAllocated: Bool
    ) -> Int {
        guard offscreenAllocated, appliedScale.isFinite else {
            return 100
        }
        return min(
            max(Int((appliedScale * 100).rounded()), 50), 100
        )
    }
}

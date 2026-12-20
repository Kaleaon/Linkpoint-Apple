// VisionOsSpatialSceneModel.swift — Pure-Swift spatial scene metadata, bounded
// collision hull sizing, EEP environment lighting/sky/IBL synthesis, and
// spatial interaction routing for Apple visionOS (`VisionOsImmersiveWorldView`).
//
// Compiled in both `LinkpointCore` (SwiftPM) and all Xcode platform targets
// (iOS, macOS, visionOS) so spatial entity metadata, lighting math, and touch
// routing are directly unit-testable without booting an immersive RealityKit view.

import Foundation
import simd

// MARK: - Attachment Identifiers

/// Stable `RealityView` attachment identifiers hosted inside `VisionOsImmersiveWorldView`.
enum VisionOsSpatialAttachmentId {
    static let hud = "linkpoint_spatial_hud"
}

// MARK: - Entity Metadata

/// Deterministic naming and metadata helpers mapping RealityKit `ModelEntity`
/// instances back to Second Life prim `localId` values without relying solely on
/// pointer identity.
enum VisionOsEntityMetadata {
    static let primEntityPrefix = "lp_prim_"

    static func entityName(forLocalId localId: Int64) -> String {
        "\(primEntityPrefix)\(localId)"
    }

    static func localId(fromEntityName name: String) -> Int64? {
        guard name.hasPrefix(primEntityPrefix) else { return nil }
        let suffix = name.dropFirst(primEntityPrefix.count)
        guard !suffix.isEmpty else { return nil }
        return Int64(suffix)
    }
}

// MARK: - Bounded Collision Hulls

/// Axis-aligned local-space bounding box used to generate O(1) bounded
/// `ShapeResource.generateBox` collision volumes off the main actor so dense
/// Second Life regions do not exhaust visionOS memory or 90 Hz frame budgets.
struct VisionOsCollisionBounds: Equatable, Sendable {
    var center: SIMD3<Float>
    var size: SIMD3<Float>

    static let minimumExtent: Float = 0.12
    static let maximumExtent: Float = 64.0
    static let defaultBox = VisionOsCollisionBounds(
        center: SIMD3<Float>(0, 0, 0),
        size: SIMD3<Float>(1, 1, 1)
    )

    /// Computes a clamped axis-aligned bounding box in RealityKit local space
    /// from generated mesh vertices, falling back to `prim.scale` when vertex
    /// data is unavailable.
    static func computeLocalBounds(
        for prim: WorldRenderPrim,
        realityKitVertexPositions: [SIMD3<Float>]
    ) -> VisionOsCollisionBounds {
        if realityKitVertexPositions.isEmpty {
            let fallbackSize: SIMD3<Float>
            if prim.isAvatar && prim.sculptAssetId == nil {
                let height = clampExtent(max(prim.scale.z, 1.65))
                fallbackSize = SIMD3<Float>(0.55, height, 0.45)
                return VisionOsCollisionBounds(
                    center: SIMD3<Float>(0, height * 0.5, 0),
                    size: fallbackSize
                )
            }
            fallbackSize = SIMD3<Float>(
                clampExtent(prim.scale.x),
                clampExtent(prim.scale.z),
                clampExtent(prim.scale.y)
            )
            return VisionOsCollisionBounds(center: .zero, size: fallbackSize)
        }

        var minCorner = realityKitVertexPositions[0]
        var maxCorner = realityKitVertexPositions[0]
        for vertex in realityKitVertexPositions.dropFirst() {
            minCorner = simd_min(minCorner, vertex)
            maxCorner = simd_max(maxCorner, vertex)
        }
        let rawSize = maxCorner - minCorner
        let clampedSize = SIMD3<Float>(
            clampExtent(rawSize.x),
            clampExtent(rawSize.y),
            clampExtent(rawSize.z)
        )
        let center = (minCorner + maxCorner) * 0.5
        return VisionOsCollisionBounds(center: center, size: clampedSize)
    }

    private static func clampExtent(_ value: Float) -> Float {
        guard value.isFinite else { return 1.0 }
        return min(max(value, minimumExtent), maximumExtent)
    }
}

// MARK: - EEP Environment Lighting & IBL State

/// Pure-Swift EEP atmosphere, directional sun light, sky dome, and image-based
/// lighting (IBL) snapshot consumed by `VisionOsImmersiveWorldView`.
struct VisionOsEepEnvironmentState: Equatable, Sendable {
    var presetLabel: String
    var sunAzimuthDegrees: Float
    var sunElevationDegrees: Float
    /// Unit vector in RealityKit Y-up space pointing from origin toward the sun.
    var sunDirectionRealityKit: SIMD3<Float>
    var sunColor: SIMD3<Float>
    var sunIntensityLux: Float
    var ambientColor: SIMD3<Float>
    var horizonColor: SIMD3<Float>
    var zenithColor: SIMD3<Float>
    var groundColor: SIMD3<Float>
    var waterTint: SIMD3<Float>
    var iblIntensityExponent: Float
    var hazeHorizon: Float
    var starBrightness: Float

    /// Quantized hash signature used to skip redundant off-main-actor IBL and
    /// sky-dome texture regeneration when atmosphere settings have not changed.
    var signature: Int {
        var hasher = Hasher()
        hasher.combine(Int((sunAzimuthDegrees * 2.0).rounded()))
        hasher.combine(Int((sunElevationDegrees * 2.0).rounded()))
        hasher.combine(quantize(sunColor))
        hasher.combine(quantize(ambientColor))
        hasher.combine(quantize(horizonColor))
        hasher.combine(quantize(zenithColor))
        hasher.combine(quantize(waterTint))
        hasher.combine(Int((iblIntensityExponent * 20.0).rounded()))
        hasher.combine(Int((hazeHorizon * 50.0).rounded()))
        return hasher.finalize()
    }

    private func quantize(_ color: SIMD3<Float>) -> SIMD3<Int> {
        SIMD3<Int>(
            Int((color.x * 100.0).rounded()),
            Int((color.y * 100.0).rounded()),
            Int((color.z * 100.0).rounded())
        )
    }

    /// Resolves active EEP environment lighting from the shared cross-platform
    /// `EepSkyResolver` using the local EEP studio preview (when active),
    /// Quick-Prefs sky preset, and current water fog settings.
    static func resolve(
        skyPreset: QuickSkyPreset,
        eepPreview: EepLocalPreviewPayload?,
        waterSettings: WaterFogSettings
    ) -> VisionOsEepEnvironmentState {
        let resolved = EepSkyResolver.resolve(
            skyPreset: skyPreset,
            eepPreview: eepPreview,
            waterSettings: waterSettings
        )
        return VisionOsEepEnvironmentState(
            presetLabel: resolved.presetLabel,
            sunAzimuthDegrees: resolved.sunAzimuthDegrees,
            sunElevationDegrees: resolved.sunElevationDegrees,
            sunDirectionRealityKit: resolved.sunDirectionRealityKit,
            sunColor: resolved.sunColor,
            sunIntensityLux: resolved.sunIntensityLux,
            ambientColor: resolved.ambientColor,
            horizonColor: resolved.horizonColor,
            zenithColor: resolved.zenithColor,
            groundColor: resolved.groundColor,
            waterTint: resolved.waterTint,
            iblIntensityExponent: resolved.iblIntensityExponent,
            hazeHorizon: resolved.hazeHorizon,
            starBrightness: resolved.starBrightness
        )
    }

    /// Converts Second Life azimuth/elevation angles (Z-up) into a normalized
    /// RealityKit Y-up direction vector pointing toward the sun.
    static func sunDirectionInRealityKit(
        azimuthDegrees: Float,
        elevationDegrees: Float
    ) -> SIMD3<Float> {
        EepSkyResolver.sunDirectionInRealityKit(
            azimuthDegrees: azimuthDegrees,
            elevationDegrees: elevationDegrees
        )
    }

    /// Synthesizes an RGBA8 equirectangular environment image (off the main
    /// actor) representing the active EEP zenith/horizon/ground gradient and
    /// solar disc. Used for both the RealityKit sky dome and `EnvironmentResource`
    /// image-based lighting.
    func synthesizeEquirectangularRgba8(width: Int = 128, height: Int = 64) -> Data {
        let clampedW = max(width, 8)
        let clampedH = max(height, 4)
        var bytes = Data(count: clampedW * clampedH * 4)
        let sunDir = sunDirectionRealityKit
        let sunGlowStrength: Float = sunElevationDegrees >= -6.0 ? 1.0 : 0.22

        bytes.withUnsafeMutableBytes { rawBuffer in
            guard let ptr = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
            for y in 0 ..< clampedH {
                let v = (Float(y) + 0.5) / Float(clampedH)
                let theta = v * Float.pi // 0 = zenith (+Y), pi = nadir (-Y)
                let sinTheta = sin(theta)
                let cosTheta = cos(theta)

                let baseSky: SIMD3<Float>
                if cosTheta >= 0.0 {
                    let t = pow(cosTheta, 0.55)
                    let hazeBlend = min(max(hazeHorizon, 0.0), 0.75) * (1.0 - t)
                    let mixedHorizon = horizonColor * (1.0 - hazeBlend) + ambientColor * hazeBlend
                    baseSky = mixedHorizon * (1.0 - t) + zenithColor * t
                } else {
                    let t = min(max(-cosTheta * 1.8, 0.0), 1.0)
                    baseSky = horizonColor * (1.0 - t) + groundColor * t
                }

                for x in 0 ..< clampedW {
                    let u = (Float(x) + 0.5) / Float(clampedW)
                    let phi = (u * 2.0 - 1.0) * Float.pi
                    let dir = SIMD3<Float>(
                        sinTheta * sin(phi),
                        cosTheta,
                        -sinTheta * cos(phi)
                    )
                    let sunDot = max(simd_dot(dir, sunDir), 0.0)
                    let halo = pow(sunDot, 16.0) * 0.38 * sunGlowStrength
                    let disc = pow(sunDot, 220.0) * 1.15 * sunGlowStrength
                    let pixel = baseSky + sunColor * (halo + disc)

                    let offset = (y * clampedW + x) * 4
                    ptr[offset] = Self.floatToByte(pixel.x)
                    ptr[offset + 1] = Self.floatToByte(pixel.y)
                    ptr[offset + 2] = Self.floatToByte(pixel.z)
                    ptr[offset + 3] = 255
                }
            }
        }
        return bytes
    }

    private static func floatToByte(_ value: Float) -> UInt8 {
        UInt8(min(max((value * 255.0).rounded(), 0.0), 255.0))
    }
}

// MARK: - Spatial Interaction State & Router

/// Snapshot of the user's current spatial selection and quick-touch state
/// displayed inside the `RealityView` attachment HUD.
struct VisionOsSpatialInteractionState: Equatable, Sendable {
    var selectedLocalId: Int64?
    var selectedName: String?
    var selectedIsAvatar: Bool = false
    var selectedIsScripted: Bool = false
    var selectedDistanceMeters: Float?
    var quickTouchEnabled: Bool = true
    var lastTouchedLocalId: Int64?
    var lastTouchedName: String?
    var lastActionSummary: String?

    var hasSelection: Bool { selectedLocalId != nil }
}

/// Pure-Swift spatial interaction router translating RealityKit tap and drag
/// events on entity metadata into selection updates and `CommerceInventoryStore.touchObject`
/// calls.
enum VisionOsSpatialInteractionRouter {
    /// Routes a `SpatialTapGesture` on `entityName` against the active scene prims.
    /// Returns `true` if a touch dispatch occurred.
    @discardableResult
    static func handleTap(
        entityName: String,
        prims: [WorldRenderPrim],
        avatarOrigin: SIMD3<Float>,
        state: inout VisionOsSpatialInteractionState,
        onTouchObject: (Int64) -> Void
    ) -> Bool {
        guard let localId = VisionOsEntityMetadata.localId(fromEntityName: entityName),
              let prim = prims.first(where: { $0.localId == localId }) else {
            return false
        }
        select(prim: prim, avatarOrigin: avatarOrigin, state: &state)
        if state.quickTouchEnabled {
            onTouchObject(prim.localId)
            state.lastTouchedLocalId = prim.localId
            state.lastTouchedName = prim.name
            state.lastActionSummary = "Touched \(prim.name)"
            return true
        }
        state.lastActionSummary = "Selected \(prim.name)"
        return false
    }

    /// Routes a `DragGesture` change on `entityName` so pinching/dragging an
    /// object immediately selects it in the spatial HUD.
    static func handleDragChanged(
        entityName: String,
        prims: [WorldRenderPrim],
        avatarOrigin: SIMD3<Float>,
        state: inout VisionOsSpatialInteractionState
    ) {
        guard let localId = VisionOsEntityMetadata.localId(fromEntityName: entityName),
              let prim = prims.first(where: { $0.localId == localId }) else {
            return
        }
        if state.selectedLocalId != prim.localId {
            select(prim: prim, avatarOrigin: avatarOrigin, state: &state)
            state.lastActionSummary = "Targeting \(prim.name)"
        }
    }

    /// Routes a `DragGesture` completion on `entityName`, triggering a touch
    /// when quick-touch is active.
    @discardableResult
    static func handleDragEnded(
        entityName: String,
        prims: [WorldRenderPrim],
        avatarOrigin: SIMD3<Float>,
        state: inout VisionOsSpatialInteractionState,
        onTouchObject: (Int64) -> Void
    ) -> Bool {
        guard let localId = VisionOsEntityMetadata.localId(fromEntityName: entityName),
              let prim = prims.first(where: { $0.localId == localId }) else {
            return false
        }
        select(prim: prim, avatarOrigin: avatarOrigin, state: &state)
        if state.quickTouchEnabled {
            onTouchObject(prim.localId)
            state.lastTouchedLocalId = prim.localId
            state.lastTouchedName = prim.name
            state.lastActionSummary = "Touched \(prim.name)"
            return true
        }
        state.lastActionSummary = "Selected \(prim.name)"
        return false
    }

    /// Explicitly touches the currently selected prim from the spatial HUD card.
    @discardableResult
    static func touchSelected(
        state: inout VisionOsSpatialInteractionState,
        onTouchObject: (Int64) -> Void
    ) -> Bool {
        guard let localId = state.selectedLocalId else { return false }
        onTouchObject(localId)
        state.lastTouchedLocalId = localId
        state.lastTouchedName = state.selectedName
        state.lastActionSummary = "Touched \(state.selectedName ?? "#\(localId)")"
        return true
    }

    static func clearSelection(state: inout VisionOsSpatialInteractionState) {
        state.selectedLocalId = nil
        state.selectedName = nil
        state.selectedIsAvatar = false
        state.selectedIsScripted = false
        state.selectedDistanceMeters = nil
        state.lastActionSummary = nil
    }

    private static func select(
        prim: WorldRenderPrim,
        avatarOrigin: SIMD3<Float>,
        state: inout VisionOsSpatialInteractionState
    ) {
        state.selectedLocalId = prim.localId
        state.selectedName = prim.name
        state.selectedIsAvatar = prim.isAvatar
        state.selectedIsScripted = prim.isScripted
        state.selectedDistanceMeters = simd_distance(prim.position, avatarOrigin)
    }
}

// Linkpoint for iOS — punctual (local) lights (E-3, design §6).
//
// Swift-side mirror of the Android E-3 decode + nearby selection
// (Kaleaon/Linkpoint-Android remote main e6774594, local 0bfcdae:
// `core/scene/LightParams.kt`, LightParamsTest 16/16,
// NearbyLightsTest 10/10). A light is an ExtraParams entry in
// ObjectUpdate, not a separate field: `PARAMS_LIGHT = 0x20`
// (16 bytes) and `PARAMS_LIGHT_IMAGE = 0x40` (28 bytes)
// (`llprimitive.h:194,198`; `isValid` requires exactly those sizes,
// `llprimitive.cpp:3180-3223`).
//
// This file is the model + the resolver only — no renderer consumes
// it yet (renderer-pending). The Filament-on-Metal world view wires
// it as its point/spot lights (see docs/E3-PUNCTUAL-LIGHTS-IOS.md).
//
// BASE STATUS (read-only; base-seed local HEAD fa73026, U-60 in
// flight there, NOT modified): linkpoint-base does NOT have E-3
// yet — its `ObjectDecoder` (base `scene/ObjectDecoder.kt:235-239`)
// records only the PRESENCE of a 0x20 block (`hasLight = true`,
// which is what the render-cost path needs) and skips the payload,
// and its `SimObject` has no `light` field. So there are no light
// parameters to read from the core today: the SessionBridge keeps a
// shell-side registry (`updateLight`, fed by the base E-3 port when
// it lands) and the resolver runs over it. Until then, do NOT
// expect `nearbyLights` to return anything on the live grid — the
// registry is empty until the feed point is wired. Test vectors:
// docs/E3-PUNCTUAL-LIGHTS-IOS.md §Test vectors.
//
// TRAPS — do NOT "fix" these; they are the corrected rules from
// the session-228 raw read of the official viewer (cf58687),
// 1-indexed raw lines:
// - The 6-cap is NON-DEFERRED-ONLY (`pipeline.cpp:10356`): deferred
//   inserts every in-range light into `mNearbyLights` and batches the
//   rest through the fullscreen multi-light passes (16 per draw).
// - Radius <= 0 does NOT exclude a light: there is no radius check
//   in `calc_light_dist`; a radius-0 light is just far.
// - `mCutoff` is packed/stored but has NO renderer caller — the
//   forward path hard-codes SpotCutoff 90; the rendered cone comes
//   from the projection texture / FOV, not `mCutoff`.
// - Wire order is radius, CUTOFF, falloff — not radius, falloff,
//   cutoff. `unpack` routes every scalar through its setter, so
//   wire values ARE clamped to MIN/MAX on receipt; this parser
//   mirrors that clamping.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): this file imports only Foundation and
// bridges nothing — it is pure Swift over plain `[Double]`
// triples, so it compiles standalone. The future feed point (see
// `SessionBridge.updateLight`) must pin the base
// `SimObject.light` / `LightParams` export shapes first; those pins
// are TODO(first-Xcode-build) in the doc, not guessed here.

import Foundation

/// ExtraParams type for `LLLightParams` (`llprimitive.h:194`).
let paramsLight: Int = 0x20
/// ExtraParams type for `LLLightImageParams` (`llprimitive.h:198`).
let paramsLightImage: Int = 0x40

/// Light radius bounds (`llprimitive.cpp:138-154`).
let lightMinRadius: Double = 0
/// Build-floater initial radius (`LIGHT_DEFAULT_RADIUS`).
let lightDefaultRadius: Double = 5
let lightMaxRadius: Double = 20
/// Light falloff bounds (`llprimitive.cpp:138-154`).
let lightMinFalloff: Double = 0
/// Build-floater initial falloff (`LIGHT_DEFAULT_FALLOFF`).
let lightDefaultFalloff: Double = 1
let lightMaxFalloff: Double = 2
/// Light cutoff bounds (`llprimitive.cpp:138-154`).
let lightMinCutoff: Double = 0
/// Build-floater initial cutoff (`LIGHT_DEFAULT_CUTOFF`).
let lightDefaultCutoff: Double = 0
let lightMaxCutoff: Double = 180

/// Closest-lights cap, non-deferred mode only (`pipeline.cpp:10356`).
let maxLocalLights: Int = 6
/// Candidate gate (`pipeline.cpp:10345`, `RenderLocalLightCount` default).
let localLightCountDefault: Int = 256
/// Falloff multiplier passed to the shaders in deferred mode
/// (`pipeline.cpp` const; `getLightFalloff(0.5)`).
let deferredLightFalloff: Double = 0.5
/// Deferred light-size scale: size = radius × 1.5 (forward path: × 1.0).
let deferredLightSizeScale: Double = 1.5
/// Intensity below which `calc_light_dist` excludes the light
/// (`pipeline.cpp:10286`).
let lightMinIntensity: Double = 0.001
/// PBR punctual-light intensity (`deferredUtil.glsl:1016`):
/// intensity = spot_atten × dist_atten × lightColour × 3.0.
let deferredLightPbrIntensity: Double = 3.0
/// Point/spot-light shader intensity (`pointLightF.glsl:197`,
/// `spotLightF` / `multiPointLightF` — search-only pins).
let pointLightPbrIntensity: Double = 3.25

private func clamp(_ value: Double, _ minimum: Double, _ maximum: Double) -> Double {
    max(minimum, min(value, maximum))
}

private func readF32LE(_ data: Data, _ offset: Int) -> Double {
    let bits = UInt32(data[offset])
        | (UInt32(data[offset + 1]) << 8)
        | (UInt32(data[offset + 2]) << 16)
        | (UInt32(data[offset + 3]) << 24)
    return Double(Float(bitPattern: bits))
}

private func writeF32LE(_ value: Double, into data: inout Data, at offset: Int) {
    let bits = Float(value).bitPattern
    data[offset] = UInt8(bits & 0xFF)
    data[offset + 1] = UInt8((bits >> 8) & 0xFF)
    data[offset + 2] = UInt8((bits >> 16) & 0xFF)
    data[offset + 3] = UInt8((bits >> 24) & 0xFF)
}

/// Punctual (local) light parameters (design §6, E-3): the decoded
/// PARAMS_LIGHT (0x20) block. Linear colour, 0...1 (wire: U8 channel
/// / 255); colour alpha = intensity — there is NO separate intensity
/// field. All scalars are clamped to the viewer's MIN/MAX bounds on
/// receipt, as `LLLightParams::unpack` does through the setters.
struct LightParams: Equatable, Sendable {
    /// Linear red, 0...1.
    let colorR: Double
    /// Linear green, 0...1.
    let colorG: Double
    /// Linear blue, 0...1.
    let colorB: Double
    /// Colour alpha = intensity (viewer: no separate intensity field).
    let intensity: Double
    let radius: Double
    let falloff: Double
    let cutoff: Double

    /// `LLLightParams` constructor defaults (white, intensity 1,
    /// radius 10, falloff 0.75, cutoff 0 — `llprimitive.cpp:3230-3245`).
    static let `default` = LightParams(
        colorR: 1, colorG: 1, colorB: 1, intensity: 1,
        radius: 10, falloff: 0.75, cutoff: 0
    )

    /// `LIGHT_DEFAULT_*` constants (radius 5, falloff 1, cutoff 0 —
    /// `llprimitive.cpp:138-154`): the Build-floater initial values.
    /// Do not conflate with the constructor defaults above.
    static let buildFloaterDefaults = LightParams(
        colorR: 1, colorG: 1, colorB: 1, intensity: 1,
        radius: lightDefaultRadius, falloff: lightDefaultFalloff,
        cutoff: lightDefaultCutoff
    )

    /// Parse a PARAMS_LIGHT (0x20) payload: 4×U8 colour, then radius,
    /// cutoff, falloff as little-endian F32. Nil when fewer than 16
    /// bytes (the viewer's `isValid` requires size 16; a malformed
    /// block is dropped, never fatal to the object update).
    static func parse(data: Data) -> LightParams? {
        guard data.count >= 16 else { return nil }
        return LightParams(
            colorR: Double(data[0]) / 255,
            colorG: Double(data[1]) / 255,
            colorB: Double(data[2]) / 255,
            intensity: Double(data[3]) / 255,
            radius: clamp(readF32LE(data, 4), lightMinRadius, lightMaxRadius),
            falloff: clamp(readF32LE(data, 12), lightMinFalloff, lightMaxFalloff),
            cutoff: clamp(readF32LE(data, 8), lightMinCutoff, lightMaxCutoff)
        )
    }

    /// Encode the 16-byte PARAMS_LIGHT payload (inverse of `parse`).
    func encode() -> Data {
        var out = Data(repeating: 0, count: 16)
        out[0] = UInt8((clamp(colorR, 0, 1) * 255 + 0.5).rounded(.down))
        out[1] = UInt8((clamp(colorG, 0, 1) * 255 + 0.5).rounded(.down))
        out[2] = UInt8((clamp(colorB, 0, 1) * 255 + 0.5).rounded(.down))
        out[3] = UInt8((clamp(intensity, 0, 1) * 255 + 0.5).rounded(.down))
        writeF32LE(radius, into: &out, at: 4)
        writeF32LE(cutoff, into: &out, at: 8)
        writeF32LE(falloff, into: &out, at: 12)
        return out
    }
}

/// Spot/projection parameters (design §6, E-3): the decoded
/// PARAMS_LIGHT_IMAGE (0x40) block — projection-texture UUID
/// followed by (fov, focus, ambiance) as little-endian F32.
/// A light is a spot iff it has a projection texture
/// (`isLightSpotlight` = `mLightTexture.notNull()`); the zero UUID
/// is stored as `texture == nil`.
struct LightImageParams: Equatable, Sendable {
    /// Projection texture, or nil for the zero UUID (not a spot).
    let texture: UUID?
    /// Projection field of view (radians; constructor default π/2).
    let fov: Double
    let focus: Double
    let ambiance: Double

    /// True when the light has a projection texture
    /// (non-zero UUID). A BoM sentinel names no
    /// projection texture, so it is never a spot
    /// however constructed; blank/invisible stay real
    /// (Android 227e8608).
    var isSpotlight: Bool {
        texture.map { !AvatarTextureSlots.isBomSentinel($0) }
            ?? false
    }

    /// Constructor defaults (zero texture, fov π/2, focus 0,
    /// ambiance 0 — `llprimitive.cpp:4108-4116`).
    static let `default` = LightImageParams(texture: nil, fov: .pi / 2, focus: 0, ambiance: 0)

    /// Parse a PARAMS_LIGHT_IMAGE (0x40) payload: texture UUID,
    /// then fov, focus, ambiance as little-endian F32. Nil when
    /// fewer than 28 bytes (the viewer's `isValid` requires
    /// size 28).
    static func parse(data: Data) -> LightImageParams? {
        guard data.count >= 28 else { return nil }
        // BoM sentinel = no projection texture, masked
        // like nil (Android 227e8608).
        let parsed = Self.uuid(from: data, at: 0)
        return LightImageParams(
            texture: parsed.flatMap {
                AvatarTextureSlots.isBomSentinel($0) ? nil : $0
            },
            fov: readF32LE(data, 16),
            focus: readF32LE(data, 20),
            ambiance: readF32LE(data, 24)
        )
    }

    /// Encode the 28-byte PARAMS_LIGHT_IMAGE payload (inverse of
    /// `parse`). A nil texture encodes as the zero UUID.
    func encode() -> Data {
        var out = Data(repeating: 0, count: 28)
        if let texture {
            let hex = texture.uuidString.replacingOccurrences(of: "-", with: "")
            for i in 0 ..< 16 {
                let a = hex.index(hex.startIndex, offsetBy: i * 2)
                let b = hex.index(a, offsetBy: 2)
                out[i] = UInt8(hex[a ..< b], radix: 16) ?? 0
            }
        }
        writeF32LE(fov, into: &out, at: 16)
        writeF32LE(focus, into: &out, at: 20)
        writeF32LE(ambiance, into: &out, at: 24)
        return out
    }

    /// Read 16 big-endian bytes as a UUID; the all-zero UUID
    /// returns nil (not a spotlight).
    private static func uuid(from data: Data, at offset: Int) -> UUID? {
        let bytes = data[offset ..< (offset + 16)]
        guard bytes.contains(where: { $0 != 0 }) else { return nil }
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        let dashed = "\(hex.prefix(8))-\(hex.dropFirst(8).prefix(4))-\(hex.dropFirst(12).prefix(4))-\(hex.dropFirst(16).prefix(4))-\(hex.dropFirst(20))"
        return UUID(uuidString: dashed)
    }
}

/// `calcLegacyDistanceAttenuation`
/// (`class1/deferred/deferredUtil.glsl:173`, 1-indexed raw):
/// dist_atten = 1 − clamp((distance+falloff)/(1+falloff), 0, 1),
/// squared, ×2.0. `distance` is the NORMALISED distance
/// (lightDist / size).
func legacyDistanceAttenuation(distance: Double, falloff: Double) -> Double {
    let t = 1 - clamp((distance + falloff) / (1 + falloff), 0, 1)
    return t * t * 2
}

/// Deferred light size = radius × 1.5; forward path size = radius.
func lightSize(radius: Double, deferred: Bool) -> Double {
    radius * (deferred ? deferredLightSizeScale : 1)
}

/// One light the scene knows about, as `selectNearbyLights` sees it.
/// Positions are [x, y, z] in world space (Z up), matching the
/// core's `Vec3` triples.
struct LightCandidate {
    let localId: Int64
    let position: [Double]
    let params: LightParams
    /// The light's projection parameters, when the object carries a
    /// PARAMS_LIGHT_IMAGE (0x40) block; nil for a point light.
    let image: LightImageParams?
    /// Drawable ACTIVE in the viewer: the light is moving.
    let isMoving: Bool
    /// The light's object is selected in the build floater.
    let isSelected: Bool
    /// Render rotation (world space); the spot direction is
    /// rotation × (0,0,−1) — carried through for the Filament
    /// spec (`FilamentLights.resolveFilamentLights`, mirror
    /// cycle 19; Android `LightParams.kt` added it in s238).
    let rotation: CameraQuat
    /// Prim scale (world space), when the Filament view has
    /// supplied the scene object's scale — the viewer's
    /// `setupSpotLight` reading (O-SP-1, mirror cycle 31).
    /// Nil until the view wires it; a candidate with no scale
    /// is ineligible for the bound-projector selection (like a
    /// non-resident texture), never resolved against a guessed
    /// default — a zero scale is degenerate in the viewer and
    /// the resolver coerces components to ≥ 1e-6 only once a
    /// real scale is supplied.
    let scale: [Double]?

    init(
        localId: Int64,
        position: [Double],
        params: LightParams,
        image: LightImageParams? = nil,
        isMoving: Bool = false,
        isSelected: Bool = false,
        rotation: CameraQuat = .identity,
        scale: [Double]? = nil
    ) {
        precondition(position.count == 3, "position must be a 3-vector")
        self.localId = localId
        self.position = position
        self.params = params
        self.image = image
        self.isMoving = isMoving
        self.isSelected = isSelected
        self.rotation = rotation
        self.scale = scale
    }

    /// True when the light has a projection texture (design §6, E-3).
    var isSpotlight: Bool { image?.isSpotlight == true }
}

/// One light selected for this frame, with its viewer distance.
struct NearbyLight {
    let localId: Int64
    let position: [Double]
    let params: LightParams
    /// Viewer distance: 0 when the camera is inside the volume or
    /// the light is selected.
    let distance: Double
    /// Render rotation, carried through for the spot direction
    /// (`FilamentLights.resolveFilamentLights`, mirror cycle 19).
    let rotation: CameraQuat
    /// Projection block, carried through for the spot cone
    /// (`FilamentLights.resolveFilamentLights`, mirror cycle 19).
    let image: LightImageParams?
}

/// `calc_light_dist` (`pipeline.cpp:10280`, 1-indexed raw):
/// intensity below 0.001 → `maxDistance` (excluded); selected → 0
/// (highest priority); otherwise
/// `max(|renderPos − cam| − radius, 0)`, with a moving light getting
/// a further `radius*0.25` shaved off that surface distance. The
/// shell has no render position (interpolated between updates), so
/// the last decoded object position stands in for it — the same
/// substitution the Android trunk makes.
func lightDistance(
    params: LightParams,
    position: [Double],
    cameraPosition: [Double],
    isMoving: Bool,
    isSelected: Bool,
    maxDistance: Double
) -> Double {
    if params.intensity < lightMinIntensity { return maxDistance }
    if isSelected { return 0 }
    let dx = position[0] - cameraPosition[0]
    let dy = position[1] - cameraPosition[1]
    let dz = position[2] - cameraPosition[2]
    var dist = max((dx * dx + dy * dy + dz * dz).squareRoot() - params.radius, 0)
    if isMoving { dist = max(dist - params.radius * 0.25, 0) }
    return dist
}

/// `calcNearbyLights` (`pipeline.cpp:10327`, 1-indexed raw), pure
/// candidate selection without the viewer's frame state:
/// `localLightCount` below 1 → no lights; maxDistance =
/// `farClip` when deferred, else `min(farClip, LIGHT_MAX_RADIUS*4)`;
///
/// candidates are the lights with distance < maxDistance, closest
/// first. The 6-cap (`maxLocalLights`) applies ONLY in non-deferred
/// mode — in deferred mode every in-range light joins the set (the
/// viewer additionally batches the rest of `mLightSet` through the
/// fullscreen multi-light passes). NOT modelled here (needs frame
/// state, later chunk): the `LIGHT_FADE_TIME` fade in/out, the
/// already-nearby preference, attachment/HUD/complex-avatar
/// exclusions.
func selectNearbyLights(
    candidates: [LightCandidate],
    cameraPosition: [Double],
    farClip: Double,
    deferred: Bool,
    localLightCount: Int = localLightCountDefault
) -> [NearbyLight] {
    guard localLightCount >= 1 else { return [] }
    let maxDistance = deferred ? farClip : min(farClip, lightMaxRadius * 4)
    let scored = candidates.compactMap { candidate -> NearbyLight? in
        let d = lightDistance(
            params: candidate.params,
            position: candidate.position,
            cameraPosition: cameraPosition,
            isMoving: candidate.isMoving,
            isSelected: candidate.isSelected,
            maxDistance: maxDistance
        )
        guard d < maxDistance else { return nil }
        return NearbyLight(
            localId: candidate.localId,
            position: candidate.position,
            params: candidate.params,
            distance: d,
            rotation: candidate.rotation,
            image: candidate.image
        )
    }.sorted { $0.distance < $1.distance }
    return deferred ? scored : Array(scored.prefix(maxLocalLights))
}

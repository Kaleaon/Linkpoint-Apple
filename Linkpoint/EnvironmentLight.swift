// Linkpoint for iOS — the one scene light (E-1, design §6).
//
// Swift-side mirror of the Android E-1 rule (Kaleaon/Linkpoint-Android
// remote 5ae59cff, SceneLightTest 5/5): there is NO second directional
// light — the sun diffuse when the sun is up, the moon diffuse when
// only the moon is up, black when neither body is up; lightDirection
// is (0, 0, -1) when neither is up (official viewer
// `llsettingssky.cpp:1352-1384` getLightDirection / getLightDiffuse,
// design §6). The fixed 3.0 intensity is NOT a gap — it matches the
// viewer's non-classic ×3.0 (`deferredUtil:615`); do not "fix" it.
// `sceneLightStrength` divides ONLY the forward backlight
// (`sumLightsSpecularV:47`) — it never scales this light.
//
// This file is the model + the branch only — no renderer consumes it
// yet (renderer-pending). The Filament-on-Metal world view wires it
// as its directional light (see docs/E1-SUN-MOON-LIGHT-IOS.md).
//
// BASE STATUS (read-only; base-seed local HEAD e7c58b0, U-59 in flight
// there, NOT modified): linkpoint-base does NOT have E-1 yet — its
// `SkyState` has no `lightDiffuse` field, its `skyState` still takes
// the below-horizon moon direction when neither body is up, and
// `EnvSample.lightColor` still returns the 0.001× moon diffuse in
// that case. So this model derives the branch from the base fields
// that DO exist (sun/moon direction + sun/moon diffuse + ambient),
// and the renderer chunk calls this initialiser with them. When the
// base E-1 port lands (a base follow-up, not this chunk), the shell
// reads `base.lightDiffuse` / `base.lightDirection` directly and this
// initialiser becomes a thin mapping. Until then, do NOT read
// `EnvSample.lightColor` for the scene light — it is the pre-E-1
// shape. Test vectors: docs/E1-SUN-MOON-LIGHT-IOS.md §Test vectors.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): this file imports no framework and bridges
// nothing — it is pure Swift over plain [Double] triples, so it
// compiles standalone. The future `init(base: SkyState)` mapping
// (see the doc) must pin the Kotlin `DoubleArray` → Swift bridging
// first; that pin is TODO(first-Xcode-build) in the doc, not guessed
// here.

/// Which body lights the scene (E-1): the sun when it is up, the
/// moon when only it is up, neither when both are below the horizon.
enum EnvironmentLightBody: Equatable {
    case sun
    case moon
    case neither
}

/// The one scene light (design §6, E-1): a colour, a direction, and
/// the ambient that travels with them. All vectors are [x, y, z] in
/// world space (Z up), matching the core's `DoubleArray` triples.
struct EnvironmentLight: Equatable {
    /// The scene light colour: the sun diffuse when the sun is up,
    /// the moon diffuse when only the moon is up, black (0, 0, 0)
    /// when neither body is up. Feeds the Filament directional
    /// light's colour and the water material's `uLightColor`.
    let lightDiffuse: [Double]
    /// Towards whichever body is up (the sun when both are up);
    /// (0, 0, -1) — straight down — when neither is up. Feeds the
    /// Filament directional light's direction (negated: the light
    /// shines from the body towards the scene) and the water
    /// material's `uLightDir`.
    let lightDirection: [Double]
    /// Which body is up.
    let upBody: EnvironmentLightBody
    /// The ambient that feeds the water surface ambient and the IBL
    /// intensity: the sun ambient when the sun is up, the moon
    /// ambient otherwise (including the neither-up case — the
    /// Android trunk's `if (st.sunUp) st.sunAmbient else
    /// st.moonAmbient`).
    let ambient: [Double]

    /// The fixed directional-light intensity (Android
    /// `WorldRenderer.SUN_INTENSITY`): the viewer's non-classic
    /// ×3.0 (`deferredUtil:615`). NOT a gap — do not "fix" it, and
    /// do not scale it by `sceneLightStrength` (that divides only
    /// the forward backlight).
    static let sunIntensity: Float = 3.0

    /// Resolve the one scene light from the core's already-attenuated
    /// diffuse/ambient values and the (normalised) body directions.
    /// Up-ness is the core's rule — a body's z >= 0 — applied to the
    /// normalised directions, so raw test vectors normalise to the
    /// same answer the core gives.
    init(
        sunDirection: [Double],
        moonDirection: [Double],
        sunDiffuse: [Double],
        moonDiffuse: [Double],
        sunAmbient: [Double],
        moonAmbient: [Double]
    ) {
        precondition(sunDirection.count == 3, "sunDirection must be a 3-vector")
        precondition(moonDirection.count == 3, "moonDirection must be a 3-vector")
        precondition(sunDiffuse.count == 3, "sunDiffuse must be a 3-vector")
        precondition(moonDiffuse.count == 3, "moonDiffuse must be a 3-vector")
        precondition(sunAmbient.count == 3, "sunAmbient must be a 3-vector")
        precondition(moonAmbient.count == 3, "moonAmbient must be a 3-vector")

        let sun = Self.normalized(sunDirection)
        let moon = Self.normalized(moonDirection)
        let sunUp = sun[2] >= 0
        let moonUp = moon[2] >= 0
        if sunUp {
            upBody = .sun
            lightDirection = sun
            lightDiffuse = sunDiffuse
            ambient = sunAmbient
        } else if moonUp {
            upBody = .moon
            lightDirection = moon
            lightDiffuse = moonDiffuse
            ambient = moonAmbient
        } else {
            // Neither body is up (viewer `getLightDirection` /
            // `getLightDiffuse` else-branch, `setupHWLights` Light0
            // black): straight down, black. The pre-E-1 trunk fed
            // the below-horizon moon direction and a 0.001× moon
            // diffuse here — both wrong, neither survives.
            upBody = .neither
            lightDirection = [0.0, 0.0, -1.0]
            lightDiffuse = [0.0, 0.0, 0.0]
            ambient = moonAmbient
        }
    }

    /// Normalise a 3-vector; a zero vector stays zero (the core
    /// falls back to its rotation-derived direction instead, so a
    /// zero never reaches this model from the core — this is only
    /// the defensive path for direct callers).
    private static func normalized(_ v: [Double]) -> [Double] {
        let n = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).squareRoot()
        guard n > 1e-9 else { return [0.0, 0.0, 0.0] }
        return [v[0] / n, v[1] / n, v[2] / n]
    }
}

// Killer Frost water prims — draw half (mirror cycle 87;
// Android 7e523fd1, WaterPrimRenderer.kt,
// blob 18e66eca59857f8f8a3532014a2889d4380a2993, +260 lines;
// WorldRenderer.kt,
// blob 0e585a7da44c7f88d08163a4390d84915ef5eea4, +74 lines;
// EnvironmentRenderer.kt,
// blob c76098a7bb2a36733135384b9b2188d4181d581a, +24/−16 lines;
// core WaterPrimRender.kt,
// blob d1707145450f1a3ef612094c7f8d4a8ff076b11a, +42/−5 lines).
//
// The `WaterPrimRender.Plan.water` half of the render decision,
// drawn: each marked prim gets one water entity — its surface
// footprint (world XY at z = 0; the water material's vertex stage
// lifts every vertex to `waterLevel`, exactly like the region
// water quad) with its own water material instance, driven by the
// plan's resolved parameters — face-0 colour as the fog colour,
// clarity-derived fog density, description-over-EEP fresnel /
// wave directions / normal scale / blur, and the description's
// normal map when it has landed (analytic four-wave fallback
// until then, same as the region water). The prim's own faces are
// hidden by the world renderer (the `INVISIBLE_APPEARANCE` path);
// the prim entity itself stays in the scene graph, so picking
// still hits it — touch, edit and right-click keep working.
//
// This file is the PURE model + the Filament bind seam — no
// Filament entity exists on iOS yet (no Filament world view;
// first Xcode build pending), so nothing on screen changes from
// this file alone. `WaterPrimRenderer` owns the reconcile
// (create / rebuild-on-geometry-change / destroy-stale), the
// per-sync uniform resolution, and the per-prim draw commands
// (`WaterPrimDrawCommand`) the Filament-on-Metal view consumes
// when it lands. `SessionBridge.syncWaterPrimDraws` is the feed
// point (the trunk's `WorldRenderer.syncWaterPrims`).
//
// The underwater variant (spec §4 "camera inside") IS done here
// since cycle 92 (Android 84017d51): while the eye is inside a
// prim's water volume — ray parity against the mesh plus below
// the level, decided in :core
// (`WaterPrimRender.isEyeInsideVolume`) and carried on the
// `Entry` — the surface entity swaps to the underwater material
// instance (underwater.mat with the prim's own fog: face-0
// colour, clarity density modified by the `u` fog modifier),
// exactly the region water's swap in `EnvironmentRenderer`, per
// prim. V rides as uVolumetric on the underwater instance, the
// sun-direction brightening of the underwater fog (see the
// .mat comment for the trunk choice) — the surface itself
// does not consume V (cycle 111, Android 09a2beda). The description's `U0` disables the effect for that
// prim; an absent `U` leaves it on. The finite-box walls keep
// drawing while underwater and take the same modified fog
// density. The reflections cubemap bind IS done here since cycle
// 91 (Android 0985e441): `bindEnvironmentMap` (same policy as
// the region water's, design §6 W-3) puts the reflections
// texture on every live prim-water instance, and a prim
// created after the cubemap landed starts in the bound state —
// see `WaterPrimRenderer.bindEnvironmentMap` and
// `EnvironmentMapBind.swift`. The renderer-specific keys S/W/O/T/Y/C
// (spec §3) ARE done here too — S/W/O since cycle 94 (Android
// 1e424b26), via `WaterPrimWind`: the time scale S scales
// uTime, the wind rotation O turns the wave directions in world
// frame, and the wind speed W scales their scroll rate; T rides
// as uTurbulence, the small-wave boost in water.mat (see the
// .mat comment for the trunk choice); Y rides as
// uDynamicWaves, the wave-time gate that freezes the wave
// field at Y = 0 (the displacer wake keeps animating — it
// reads raw uTime); C rides as uCaustics, the surface-caustic
// shimmer on the refracted colour (see the .mat comment for
// the trunk choice). The finite-box side walls ARE
// drawn here since cycle 88 (Android b8e4fb27): one `prim_blend`
// wall set per finite-box prim — the water material flattens z,
// so the walls reuse the plain-prim material with the face-0
// colour/alpha, lit by the live lighting and fogged by the
// prim's own water (D87.1 / O87-1 closed as a model + command
// seam; no Filament entity exists on iOS yet). Displacer cuts of
// the region water / other prim water ARE cut here since cycle 89
// (Android dedb0723): the caller passes the region's displacers
// and each prim water instance takes the ones whose Z range
// straddles its own level (`WaterPrimDisplacerUniforms`, packed
// by `cutsForLevel`); the region water takes its own selection
// (`WaterPrimRegionDisplacerState`) when the region-water
// renderer lands.
//
// Shared atmosphere uniforms (the trunk's `EnvironmentRenderer`
// lift at 7e523fd1: the private `atmosphere()` becomes the shared
// top-level `setAtmosphereUniforms`, called for the sky, cloud,
// region-water and prim-water instances alike): iOS has no
// `EnvironmentRenderer` and no atmosphere block yet — there is
// nothing to lift from — so the shared definition lives here
// (`WaterPrimAtmosphereUniforms.resolve`, one function, consumed
// by the prim-water uniforms and by the region-water renderer
// when it lands). The sky-sourced values arrive via
// `WaterPrimSkyAtmosphere`; until the environment sync exposes
// them they stay nil (the material default / analytic fallback
// applies — nothing is invented). The one value the shell already
// has, `uLightNorm`, resolves from `EnvironmentLight` today.
//
// iOS notes:
// - `EnvironmentLight` (EnvironmentLight.swift, E-1) is the one
//   scene light: its `lightDirection` / `lightDiffuse` are the
//   trunk's `state.lightDirection` / `state.lightDiffuse`, and its
//   `ambient` already resolves the trunk's `sunUp ? sunAmbient :
//   moonAmbient` branch, so the water surface ambient reads it
//   directly.
// - `WaterGlint` (WaterGlint.swift, session 249, E-4) supplies
//   the glint chain: `glintRoughness` (2x the blur multiplier),
//   `probeLod` (cubemap levels from the 64px default), and
//   `waterSpecular` (WATER_SPECULAR colour).
// - The wave tables (`uFrequency` / `uPhase` / `uAmplitude` /
//   `uDirection01` / `uDirection23`, `uNormalScale` 0.06) are the
//   trunk's constants from the web renderer (`WATER_WAVES` in
//   sky.ts) — the same constants the region water takes; the
//   analytic fallback path needs them. Since cycle 97 (D96-3)
//   the tables live in `WaterTurbulence` (with the footprint
//   fade, four-wave slope loop, normal, analytic fresnel and
//   the wake-after-both-branches rule) and these delegate to
//   them, so the constants exist once.
// - The normal-map bind is applied-id gated: a map that has not
//   landed yet keeps the analytic waves (`useNormalMap` false);
//   the texture lookup itself (`normalMapAvailable`) is a caller
//   seam — iOS has no GPU texture cache yet, so the default
//   answers false until the texture cache lands (O87-5).
// - Index counts above 65,535 are skipped (the trunk's USHORT
//   index-buffer limit); an empty footprint is skipped the same
//   way — the prim is not drawn and leaves the hidden set.
// - `uWaterBlend` stays 0 (the description's single normal map
//   goes in both slots — no cross-fade); `uUseEnvironmentMap`
//   resolves from the applied cubemap bind (cycle 91): 1 once
//   `bindEnvironmentMap` has bound a texture, 0 on the analytic
//   path until then — a prim created after the cubemap landed
//   starts bound, never analytic.
// - `uUseRefraction` resolves from the applied refraction bind
//   (cycle 118, Android 11b5e5d2): 1 once `bindRefractionMap`
//   has bound the RefractionPass texture, 0 on the analytic
//   path until then — a prim created after the pass produced
//   its first texture starts bound, never analytic. The R/D/P
//   plan (`uRefractionOffset` / `uRefractionEta` /
//   `uRefractionDispersion` / `uRefractionDepth`) resolves per
//   sync from the prim's own keys, eye-side-aware; the shader
//   only reads it while `uUseRefraction` is 1.
//
// Unverified until a device/CI run proves it: no Filament entity
// for a water prim has ever rendered on screen. No Xcode compile
// — Apple proof pending.

import Foundation

/// The sky-sourced half of the shared atmosphere block (the
/// trunk's `EnvSample.sky` + `EnvSample.state` fields
/// `setAtmosphereUniforms` reads). The environment sync does not
/// expose these on iOS yet — this struct is the shape it feeds in
/// when it lands (O87-4).
struct WaterPrimSkyAtmosphere: Equatable {
    var blueHorizon: [Double]
    var blueDensity: [Double]
    /// The sky ambient (NOT the scene-light ambient — the trunk's
    /// `sky.ambient`, distinct from `EnvironmentLight.ambient`).
    var ambient: [Double]
    var sunlightColor: [Double]
    var glow: [Double]
    var hazeHorizon: Double
    var hazeDensity: Double
    var densityMultiplier: Double
    var maxY: Double
    var cloudShadow: Double
    var sunUp: Bool
    var sunMoonGlowFactor: Double
}

/// The shared atmosphere uniforms (the `uBlueHorizon` …
/// `uSunMoonGlow` parameters all the water/sky/cloud materials
/// take): one definition, bound everywhere from the same sample,
/// so the region water and the prim water can never disagree.
/// A nil entry is not bound — the material default / analytic
/// fallback applies — until the environment sync supplies it.
struct WaterPrimAtmosphereUniforms: Equatable {
    var blueHorizon: [Float]?
    var blueDensity: [Float]?
    var ambient: [Float]?
    var sunlight: [Float]?
    var glow: [Float]?
    /// From the state light direction — the one value the shell
    /// already has (`EnvironmentLight.lightDirection`).
    var lightNorm: [Float]?
    var hazeHorizon: Float?
    var hazeDensity: Float?
    var densityMultiplier: Float?
    var maxY: Float?
    var cloudShadow: Float?
    var sunUp: Float?
    var sunMoonGlow: Float?

    /// The trunk's `setAtmosphereUniforms` (7e523fd1), as a pure
    /// value: `lightDirection` always resolves (`uLightNorm`); the
    /// sky-sourced entries resolve only when `sky` is supplied.
    static func resolve(lightDirection: [Double], sky: WaterPrimSkyAtmosphere?) -> WaterPrimAtmosphereUniforms {
        func f3(_ a: [Double]) -> [Float] {
            [Float(a[0]), Float(a[1]), Float(a[2])]
        }
        return WaterPrimAtmosphereUniforms(
            blueHorizon: sky.map { f3($0.blueHorizon) },
            blueDensity: sky.map { f3($0.blueDensity) },
            ambient: sky.map { f3($0.ambient) },
            sunlight: sky.map { f3($0.sunlightColor) },
            glow: sky.map { f3($0.glow) },
            lightNorm: f3(lightDirection),
            hazeHorizon: sky.map { Float($0.hazeHorizon) },
            hazeDensity: sky.map { Float($0.hazeDensity) },
            densityMultiplier: sky.map { Float($0.densityMultiplier) },
            maxY: sky.map { Float($0.maxY) },
            cloudShadow: sky.map { Float($0.cloudShadow) },
            sunUp: sky.map { $0.sunUp ? 1 : 0 },
            sunMoonGlow: sky.map { Float($0.sunMoonGlowFactor) }
        )
    }
}

/// The per-prim water uniforms for one sync, resolved from the
/// plan + the environment light + the camera — the values the
/// trunk's `WaterPrimRenderer.updateUniforms` sets on the prim's
/// water material instance (7e523fd1).
struct WaterPrimDrawUniforms: Equatable {
    /// Face-0 colour as the fog tint (spec §2).
    var fogColor: [Float]
    /// Clarity-derived fog density.
    var fogDensity: Float
    var fresnelScale: Float
    var fresnelOffset: Float
    var lightDir: [Float]
    var lightColor: [Float]
    /// The water surface ambient (design §6, E-6 — the raised sun
    /// ambient; `EnvironmentLight.ambient` already resolves the
    /// sun/moon branch).
    var surfaceAmbient: [Float]
    var cameraPos: [Float]
    var timeSeconds: Float
    var pixelAngle: Float
    /// The plan's water level (`uWaterHeight`).
    var waterHeight: Float
    /// Prim-local wave directions rotated into world frame by
    /// the prim's yaw (spec §3, "rotates with prim yaw"),
    /// then by the wind rotation O and scaled by the wind
    /// speed W (cycle 94, Android 1e424b26 — `WaterPrimWind`).
    /// `timeSeconds` above is the elapsed time scaled by the
    /// time scale S, so it moves every time-driven term in
    /// water.mat at once. With no S/W/O keys the resolved
    /// values are today's values.
    var waveDir1: [Float]
    var waveDir2: [Float]
    var normalScaleMap: [Float]
    /// Always 0: the description's single normal map goes in both
    /// slots — no cross-fade.
    var waterBlend: Float
    /// The T turbulence (spec §3, cycle 96, Android 20ed5243 —
    /// `WaterTurbulence`): the small-wave boost, resolved once
    /// per sync from the prim's `T` key (0–1, default 0). The
    /// material scales the 0.4/0.6 small-wave weights by (1 + T)
    /// in the normal-mapped path and the analytic slope by (1 + T)
    /// in the fallback; T = 0 reproduces today's surface exactly.
    /// Region water never sets it (stays at the .mat default 0);
    /// underwater.mat and the walls do not consume it.
    var turbulence: Float
    /// The Y dynamic waves (spec §3, cycle 105, Android e32ae6d3 —
    /// `WaterDynamicWaves`): the wave-time gate, resolved once
    /// per sync from the prim's `Y` key (0 = frozen wave field,
    /// 1 = today's animated surface; absent = 1). The material
    /// gates the normal-mapped wave time (`t = uTime * 0.5 *
    /// uDynamicWaves`) and the analytic phase (`arg = ... + uTime
    /// * uDynamicWaves * phase[i]`) by it, in both paths; the
    /// displacer wake is NOT gated (it reads raw uTime). Region
    /// water sets it to 1 at creation (it has no description);
    /// underwater.mat and the walls do not consume it.
    var dynamicWaves: Float
    /// The C caustics (spec §3, cycle 109, Android 73c9bdb6 —
    /// `WaterCaustics`): the surface-caustic shimmer on the
    /// refracted colour, resolved once per sync from the prim's
    /// `C` key (0–10, default 0). The material brightens the
    /// refracted colour where the wave field tilts the final
    /// (post-wake) surface normal — `caustic = ((1 -
    /// normal.z) * 4)^2`, scaled by C/10 — in one site after
    /// both wave paths; C = 0 reproduces today's colour
    /// exactly and C = 10 doubles the refracted colour at
    /// full tilt. Only the refracted colour is modulated —
    /// the sky reflection and the glint are not. Region
    /// water never sets it (stays at the .mat default 0);
    /// underwater.mat and the walls do not consume it.
    var caustics: Float
    /// PBR glint (design §6, E-4): effective roughness (2x the
    /// blur multiplier), probe mip level, WATER_SPECULAR colour.
    var roughness: Float
    var reflectionLod: Float
    var specular: [Float]
    /// The description's normal map is bound (its texture landed).
    var useNormalMap: Bool
    var normalMapId: UUID
    /// The reflections cubemap is bound to this instance
    /// (`uUseEnvironmentMap` 1, cycle 91, Android 0985e441): the
    /// instance samples `uEnvironmentMap` (the renderer's
    /// `appliedEnvironmentMap`) instead of the analytic
    /// atmosphereColor. False keeps the analytic path — the
    /// white placeholder is never sampled either way.
    var useEnvironmentMap: Bool
    /// The refraction-pass texture is bound to this instance
    /// (`uUseRefraction` 1, cycle 118, Android 11b5e5d2): the
    /// instance samples `uRefractionMap` (the renderer's
    /// `appliedRefractionMap`) at the screen UV offset by the
    /// resolved plan below. False keeps the analytic fog tint
    /// as the refracted colour — the white placeholder is
    /// never sampled either way.
    var useRefraction: Bool
    /// The R/D/P refraction plan for this sync (spec §3,
    /// cycle 118, Android 11b5e5d2 — `WaterPrimRefraction`):
    /// the offset scale (`uRefractionOffset`, a above / b
    /// below the surface), the eye-side-aware IOR eta
    /// (`uRefractionEta`, 1/1.33 above / 1.33 below, 0 for
    /// SIMPLE), the dispersion spread (`uRefractionDispersion`,
    /// P) and the assumed water depth (`uRefractionDepth`, D).
    /// Set unconditionally every sync like the other water
    /// uniforms — the shader only reads them while
    /// `useRefraction` is true (see `bindRefractionMap`).
    /// The underwater variant has no surface to refract
    /// through and does not consume R/D/P.
    var refractionOffset: Float
    var refractionEta: Float
    var refractionDispersion: Float
    var refractionDepth: Float
    /// The shared atmosphere block (one definition for region +
    /// prim water).
    var atmosphere: WaterPrimAtmosphereUniforms
    /// The displacer cuts for this prim's water (cycle 89,
    /// Android dedb0723): the `uDisplacerCount` / `uDisplacerRect*`
    /// / `uDisplacerWake*` uniforms, packed from the cuts whose Z
    /// range straddles this prim's level and whose `x` cuts prims
    /// (`WaterPrimRender.cutsForLevel`, want `.prims`). The water
    /// material discards cut fragments before the normal fetch
    /// and ripples both normals within a 1 m wake band — the band
    /// and the slope are a trunk choice (the spec gives no wake
    /// formula), recorded in docs/WATER-PRIMS-IOS.md.
    var displacers: WaterPrimDisplacerUniforms
}

/// The displacer-cut uniforms for one water.mat instance
/// (Killer Frost water prims, spec §3 `d`/`x`/`k`; Phase 5
/// track, step (c)+(d)) — the trunk's `Materials.applyDisplacers`
/// as data: the caller passes the cuts already selected for this
/// water's level (`WaterPrimRender.cutsForLevel`) — the Z-range
/// straddle test is CPU-side, so the shader tests XY only. The
/// list is packed into the `WaterPrimRender.maxDisplacers` slots
/// in order; missing slots are zeroed, and `uDisplacerCount`
/// gates every slot in the shader, so a stale slot is never read.
/// Set unconditionally per sync, like the other water uniforms —
/// the same contract as the fog uniforms.
struct WaterPrimDisplacerUniforms: Equatable {
    /// `uDisplacerCount` — the number of live slots (0...4).
    var count: Int
    /// `uDisplacerRect0..3` — one (minX, minY, maxX, maxY) per
    /// slot; unused slots are [0, 0, 0, 0].
    var rects: [[Float]]
    /// `uDisplacerWake0..3` — one wake strength `k` (0..10) per
    /// slot; unused slots are 0.
    var wakes: [Float]

    static let countName = "uDisplacerCount"
    static let rectNames = ["uDisplacerRect0", "uDisplacerRect1",
                            "uDisplacerRect2", "uDisplacerRect3"]
    static let wakeNames = ["uDisplacerWake0", "uDisplacerWake1",
                            "uDisplacerWake2", "uDisplacerWake3"]

    /// The empty pack — no displacers (count 0, all slots zeroed).
    static let empty = WaterPrimDisplacerUniforms(
        count: 0,
        rects: [[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]],
        wakes: [0, 0, 0, 0]
    )

    /// Pack the cuts into the four slots in order (the trunk's
    /// `applyDisplacers`); cuts past the fourth are dropped — the
    /// caller caps with `cutsForLevel` first.
    static func pack(
        cuts: [WaterPrimRender.WaterPrimDisplacerCutGeometry]
    ) -> WaterPrimDisplacerUniforms {
        let n = min(cuts.count, WaterPrimRender.maxDisplacers)
        var rects: [[Float]] = []
        var wakes: [Float] = []
        for i in 0 ..< WaterPrimRender.maxDisplacers {
            if i < n {
                rects.append(cuts[i].rect)
                wakes.append(cuts[i].wakeStrength)
            } else {
                rects.append([0, 0, 0, 0])
                wakes.append(0)
            }
        }
        return WaterPrimDisplacerUniforms(count: n, rects: rects, wakes: wakes)
    }
}

/// The displacer cuts for the region water (Killer Frost water
/// prims, spec §3 `d`/`x`/`k`; Phase 5 track, step (c)+(d)) — the
/// trunk's `EnvironmentRenderer.regionDisplacers` +
/// `setRegionWaterDisplacers` as pure state: the latest
/// world-space cut geometries, stored here so the region-water
/// renderer can filter them against the live region water level
/// when it lands (the Z-range straddle test needs the level,
/// which only the region water's update knows). Empty until the
/// first sync that finds a displacer. iOS has no
/// `EnvironmentRenderer` yet, so this state lives here beside
/// the prim-water uniforms until the region-water renderer
/// lands — the selection itself (`uniforms(waterHeight:)`) is
/// the trunk's `update()` call, as a pure value.
struct WaterPrimRegionDisplacerState: Equatable {
    var cuts: [WaterPrimRender.WaterPrimDisplacerCutGeometry] = []

    /// Push the latest displacer cuts for the region water
    /// (called from `SessionBridge.syncWaterPrimDraws` on the
    /// object-sync cadence). The uniforms themselves are applied
    /// by `uniforms(waterHeight:)`, filtered by the live water
    /// level — a stored list is never applied stale, because the
    /// selection re-filters every sync.
    mutating func set(_ cuts: [WaterPrimRender.WaterPrimDisplacerCutGeometry]) {
        self.cuts = cuts
    }

    /// The region-water cuts at this level, largest first, capped
    /// at the water.mat slots — set unconditionally every sync
    /// like the other water uniforms, so a displacer that moves
    /// or leaves takes effect on the next sync.
    func uniforms(waterHeight: Float) -> WaterPrimDisplacerUniforms {
        WaterPrimDisplacerUniforms.pack(cuts: WaterPrimRender.cutsForLevel(
            cuts: cuts, waterLevel: waterHeight, want: .region
        ))
    }
}

/// The per-prim wall uniforms for one sync, resolved from the
/// plan + the live lighting + the camera — the values the trunk's
/// `WaterPrimRenderer.updateWallUniforms` sets on the wall's
/// `prim_blend` material instance (cycle 88, Android b8e4fb27):
/// the face-0 colour + `wallAlpha` as `uColor`, the live lighting
/// (`Materials.applyLight`), and the prim's OWN water fog
/// (`Materials.applyPrimWaterFog` — face-0 colour, clarity
/// density, water level — because the eye sees the walls through
/// this prim's water, not the region's). `fogKS` is
/// `1 / max(lightDir.z, 0.3)` (`llsettingsvo.cpp:1123`), the same
/// formula `WaterFog.waterFogKS` uses. The fog uniforms are the
/// `WaterFogBinding` order (`uWaterFogColor`, `uWaterFogDensity`,
/// `uWaterFogKS`, `uWaterHeight`, `uEyePos`) — the
/// `applyPrimWaterFog` assignment list, as data, so the view
/// pushes exactly those five into the wall instance (never into
/// an opaque lit instance).
struct WaterPrimWallUniforms: Equatable {
    /// Face-0 colour + `wallAlpha` (spec §2: the walls look like
    /// the prim's own side faces, as other viewers see them).
    var color: [Float]
    var lightDir: [Float]
    var lightColor: [Float]
    var ambient: [Float]
    /// Face-0 colour as the fog tint (spec §2).
    var fogColor: [Float]
    /// Clarity-derived fog density — modified by the `u` fog
    /// modifier while the eye is inside this prim's water
    /// (cycle 92, Android 84017d51); the raw density above water.
    var fogDensity: Float
    var fogKS: Float
    /// The plan's water level (`uWaterHeight`).
    var waterHeight: Float
    /// The live eye (camera) position (`uEyePos`).
    var eye: [Float]

    /// The `applyPrimWaterFog` uniforms in the order the view
    /// pushes them.
    var fogUniforms: [WaterFogUniform] {
        [
            .float3(name: "uWaterFogColor", value: fogColor.map { Double($0) }),
            .float(name: "uWaterFogDensity", value: Double(fogDensity)),
            .float(name: "uWaterFogKS", value: Double(fogKS)),
            .float(name: "uWaterHeight", value: Double(waterHeight)),
            .float3(name: "uEyePos", value: eye.map { Double($0) }),
        ]
    }
}

/// The per-prim underwater uniforms for one sync — the values the
/// trunk's `WaterPrimRenderer` sets on the prim's `underwater.mat`
/// instance (cycle 92, Android 84017d51): the prim's own fog
/// (face-0 colour, clarity density modified by the `u` fog
/// modifier — `WaterFog.modifiedWaterFogDensity`, always the
/// underwater branch: this instance is only bound while the eye
/// is inside), at the prim's level, with the live lighting +
/// camera. The view swaps the surface entity's material instance
/// to the underwater instance while
/// `WaterPrimDrawCommand.underwater` is true — the region water's
/// swap in `EnvironmentRenderer`, per prim. No Filament entity
/// exists on iOS yet, so this is the uniform-name + flag contract
/// + the per-sync values, never a live material parameter set.
struct WaterPrimUnderwaterUniforms: Equatable {
    /// `uFogColor` — face-0 colour (spec §2).
    var fogColor: [Float]
    /// `uFogDensity` — clarity density modified by the `u` fog modifier.
    var fogDensity: Float
    /// `uFogKS` — `WaterFog.waterFogKS(lightDirection.z)`.
    var fogKS: Float
    /// `uWaterHeight` — the plan's water level.
    var waterHeight: Float
    /// `uCameraPos` — the live eye.
    var cameraPos: [Float]
    /// `uSurfaceAmbient` — the water surface ambient.
    var surfaceAmbient: [Float]
    /// `uLightColor` — the live light colour.
    var lightColor: [Float]
    /// `uLightDir` — the scene light direction TOWARD the
    /// sun (`EnvironmentLight.lightDirection`), set beside
    /// `uVolumetric` every sync (cycle 111, Android 09a2beda):
    /// the shader normalises it inside the V gate, so it only
    /// ever runs on a real sun direction.
    var lightDir: [Float]
    /// `uVolumetric` — the V volumetric lighting (spec §3,
    /// cycle 111, Android 09a2beda — `WaterVolumetric`):
    /// the sun-direction brightening of the underwater fog,
    /// resolved once per sync from the prim's `V` key (1 when
    /// the description sets V, else 0). The material brightens
    /// the fog term where the eye looks toward the sun —
    /// `volumetric = max(dot(view, lightDir), 0)^2` — so V = 1
    /// doubles the fog contribution looking straight at the
    /// sun and V = 0 is today's fog exactly. Only the fog term
    /// is modulated — the refracted surface tint is not.
    /// Region water never sets it (stays at the .mat default
    /// 0); water.mat and the walls do not consume it.
    var volumetric: Float

    static let fogColorName = "uFogColor"
    static let fogDensityName = "uFogDensity"
    static let fogKSName = "uFogKS"
    static let waterHeightName = "uWaterHeight"
    static let cameraPosName = "uCameraPos"
    static let surfaceAmbientName = "uSurfaceAmbient"
    static let lightColorName = "uLightColor"
    static let lightDirName = "uLightDir"
    static let volumetricName = "uVolumetric"
}

/// One drawn water prim: the plan, its footprint, and the prim's
/// world rotation — the trunk's `WaterPrimRenderer.Entry`.
struct WaterPrimRendererEntry {
    var plan: WaterPrimPlan
    var geometry: WaterPrimRender.WaterPrimSurfaceGeometry
    /// The finite-box side walls (empty unless the plan is a
    /// finite box) — the trunk's `Entry.walls`.
    var walls: WaterPrimRender.WaterPrimWallGeometry
    /// The prim's world rotation: the description's wave
    /// directions are prim-local (spec §3, "rotates with prim
    /// yaw") and must be rotated into world frame before they
    /// reach the shader's world-XY scroll.
    var rotation: CameraQuat
    /// Whether the eye is inside this prim's water volume — ray
    /// parity against the mesh plus below the water level,
    /// decided in :core (`WaterPrimRender.isEyeInsideVolume`)
    /// at plan time in `SessionBridge.syncWaterPrimDraws`
    /// (cycle 92, Android 84017d51). The renderer swaps this
    /// prim's surface to the underwater variant while this is
    /// true, unless the description sets `U0`.
    var underwater: Bool
    /// Optional monotonic generation counter for `geometry` and `walls`.
    /// When non-nil and matching the previously synced generation for this
    /// prim, `WaterPrimRenderer.sync` skips O(V) position/wall array
    /// comparisons.
    var geometryGeneration: UInt64?
}

/// What the world view supplies per marked object on the
/// object-sync cadence — the trunk's `WorldRenderer.syncWaterPrims`
/// inputs, as Swift values (the world view owns the meshes +
/// transforms; the bridge only reconciles them). For a mesh/sculpt
/// prim the mesh is the triangulated supply
/// (`WaterPrimMeshSupply.peekTriangulated` — one face per triangle,
/// fresh sequential triangle ids, not SL face numbers; cycle 104,
/// Android 3b0b7c70); for a parametric prim it is
/// `PrimVolume.build`. While a mesh/sculpt prim's asset is still
/// downloading the world view returns no supply and the prim is
/// planned on a later sync.
struct WaterPrimDrawSupply {
    var input: WaterPrimObjectInput
    var mesh: PrimMesh
    /// Avatars never carry a marker (the trunk skips them).
    var isAvatar: Bool
    /// The prim is worn (attachment root resolved) — the trunk
    /// skips attachments; the world view reports this once the
    /// attachment root is pinned on iOS (O85-2).
    var isAttachment: Bool
    /// The linkset-resolved world transform (root prims: the
    /// object's own position/rotation; children: resolved through
    /// the linkset chain).
    var worldPosition: CameraVec3
    var worldRotation: CameraQuat
    /// Optional monotonic mesh revision (e.g. from `WaterPrimMeshSupply.revision(for:)`)
    /// so `WaterPrimSyncCache` can detect asset replacement in O(1) time.
    var meshRevision: UInt64?
}

/// Input fingerprint for `WaterPrimSyncCache`: covers every input that
/// affects a marked prim's plan, surface footprint, side walls, or
/// displacer cut geometry.
struct WaterPrimSyncFingerprint: Equatable {
    var objectId: UUID?
    var inputPosition: CameraVec3
    var inputRotation: CameraQuat
    var worldPosition: CameraVec3
    var worldRotation: CameraQuat
    var scale: CameraVec3
    var params: PrimParams
    var hasSculpt: Bool
    var isFlexible: Bool
    var face0Color: [Float]?
    var settings: WaterPrimSettings
    var eep: WaterPrimEepWater
    var meshRevision: UInt64?
}

/// Cached plan and static geometry for one marked water/displacer prim.
struct WaterPrimCachedSync {
    var fingerprint: WaterPrimSyncFingerprint
    var mesh: PrimMesh
    var plan: WaterPrimPlan
    var geometry: WaterPrimRender.WaterPrimSurfaceGeometry
    var walls: WaterPrimRender.WaterPrimWallGeometry
    var displacerCut: WaterPrimRender.WaterPrimDisplacerCutGeometry?
    var localBounds: [Float]?
    var geometryGeneration: UInt64
}

/// Per-session, per-object cache for `SessionBridge.syncWaterPrimDraws`.
/// Reuses the computed `WaterPrimPlan`, `WaterPrimSurfaceGeometry`,
/// `WaterPrimWallGeometry`, `WaterPrimDisplacerCutGeometry?`, local bounds,
/// and geometry generation counter whenever a prim's inputs are unchanged.
final class WaterPrimSyncCache {
    private var entries: [UUID: WaterPrimCachedSync] = [:]
    private var nextGeneration: UInt64 = 1

    /// Number of cache misses that rebuilt plan + geometry since `clear()`.
    private(set) var rebuildCount: Int = 0
    /// Number of steady-state cache hits since `clear()`.
    private(set) var cacheHitCount: Int = 0

    /// Number of prims currently cached.
    var count: Int { entries.count }

    /// Return the cached plan and geometry for `objectId` when all inputs
    /// match, or rebuild and store a fresh entry with a bumped
    /// `geometryGeneration`.
    func resolve(
        objectId: UUID,
        supply: WaterPrimDrawSupply,
        settings: WaterPrimSettings,
        eep: WaterPrimEepWater
    ) -> WaterPrimCachedSync {
        let fingerprint = WaterPrimSyncFingerprint(
            objectId: supply.input.objectId,
            inputPosition: supply.input.position,
            inputRotation: supply.input.rotation,
            worldPosition: supply.worldPosition,
            worldRotation: supply.worldRotation,
            scale: supply.input.scale,
            params: supply.input.params,
            hasSculpt: supply.input.hasSculpt,
            isFlexible: supply.input.isFlexible,
            face0Color: supply.input.face0Color,
            settings: settings,
            eep: eep,
            meshRevision: supply.meshRevision
        )
        if let cached = entries[objectId],
           cached.fingerprint == fingerprint,
           Self.meshMatches(cached: cached, incoming: supply.mesh, revision: supply.meshRevision) {
            cacheHitCount += 1
            return cached
        }

        let plan = WaterPrimRender.planFor(
            supply.input, settings: settings, mesh: supply.mesh, eep: eep
        )
        let geometry: WaterPrimRender.WaterPrimSurfaceGeometry
        let walls: WaterPrimRender.WaterPrimWallGeometry
        let displacerCut: WaterPrimRender.WaterPrimDisplacerCutGeometry?
        let localBounds: [Float]?

        switch plan {
        case .displacer:
            geometry = WaterPrimRender.WaterPrimSurfaceGeometry(positions: [], indexCount: 0)
            walls = .empty
            displacerCut = WaterPrimRender.displacerCut(
                input: supply.input, settings: settings, mesh: supply.mesh,
                worldPosition: supply.worldPosition,
                worldRotation: supply.worldRotation
            )
            localBounds = nil
        case .water:
            geometry = WaterPrimRender.surfaceFootprint(
                plan: plan, mesh: supply.mesh,
                worldPosition: supply.worldPosition,
                worldRotation: supply.worldRotation,
                scale: supply.input.scale
            )
            if geometry.indexCount == 0 || geometry.indexCount > WaterPrimRenderer.maxIndexCount {
                walls = .empty
                localBounds = nil
            } else {
                walls = WaterPrimRender.wallGeometry(
                    plan: plan, mesh: supply.mesh,
                    worldPosition: supply.worldPosition,
                    worldRotation: supply.worldRotation,
                    scale: supply.input.scale
                )
                localBounds = supply.mesh.bounds()
            }
            displacerCut = nil
        case .notWater:
            geometry = WaterPrimRender.WaterPrimSurfaceGeometry(positions: [], indexCount: 0)
            walls = .empty
            displacerCut = nil
            localBounds = nil
        }

        let generation = nextGeneration
        nextGeneration &+= 1
        rebuildCount += 1
        let cached = WaterPrimCachedSync(
            fingerprint: fingerprint,
            mesh: supply.mesh,
            plan: plan,
            geometry: geometry,
            walls: walls,
            displacerCut: displacerCut,
            localBounds: localBounds,
            geometryGeneration: generation
        )
        entries[objectId] = cached
        return cached
    }

    func remove(objectId: UUID) {
        entries.removeValue(forKey: objectId)
    }

    func prune(keeping liveIds: Set<UUID>) {
        for key in entries.keys where !liveIds.contains(key) {
            entries.removeValue(forKey: key)
        }
    }

    func clear() {
        entries.removeAll()
        rebuildCount = 0
        cacheHitCount = 0
    }

    private static func meshMatches(
        cached: WaterPrimCachedSync,
        incoming: PrimMesh,
        revision: UInt64?
    ) -> Bool {
        if revision != nil {
            return true
        }
        if cached.mesh === incoming {
            return true
        }
        let sameStorage = cached.mesh.faces.withUnsafeBufferPointer { lhs in
            incoming.faces.withUnsafeBufferPointer { rhs in
                lhs.count == rhs.count && (lhs.count == 0 || lhs.baseAddress == rhs.baseAddress)
            }
        }
        if sameStorage { return true }
        return cached.mesh == incoming
    }
}

/// One draw command for the Filament-on-Metal view: the footprint
/// to build the vertex/index buffers from, the bounding box, and
/// the uniforms for this sync. The view creates one water entity
/// per command (its own water material instance) and destroys it
/// when the command disappears from `sync` output. While
/// `underwater` is true the view binds the command's
/// `underwaterUniforms` to the prim's own underwater material
/// instance (underwater.mat) at slot 0 instead — the region
/// water's swap, per prim (cycle 92, Android 84017d51).
struct WaterPrimDrawCommand: Equatable {
    var objectId: UUID
    var geometry: WaterPrimRender.WaterPrimSurfaceGeometry
    /// Filament `Box` as [centreX, centreY, waterLevel,
    /// halfX, halfY, 1] (see `WaterPrimRenderer.footprintBounds`).
    var bounds: [Float]
    var uniforms: WaterPrimDrawUniforms
    /// Whether the surface entity currently shows the underwater
    /// variant — the eye is inside this prim's water and the
    /// description does not set `U0`.
    var underwater: Bool
    /// The underwater variant's per-sync uniforms (always
    /// resolved, so the swap never shows stale values).
    var underwaterUniforms: WaterPrimUnderwaterUniforms
    /// The Filament layer assignment for this surface's
    /// entity (mirror cycle 117, the trunk's
    /// `.layerMask(WATER_LAYER_SELECT, WATER_LAYER_VALUES)`
    /// at the WaterPrimRenderer surface build site): the
    /// view passes these to the renderable builder when it
    /// creates the entity, so the surface lives on the
    /// water layer only and the refraction pass (which
    /// deselects that bit) never sees it. The underwater
    /// variant swaps material instances on the same entity,
    /// so it needs no separate mask.
    var layerMaskSelect: Int
    /// The `values` paired with `layerMaskSelect` (bit 1
    /// set, bit 0 clear — the entity ends up on the water
    /// layer only).
    var layerMaskValues: Int
}

/// One wall draw command for the Filament-on-Metal view: the wall
/// triangle soup to build the vertex/index buffers from, the
/// bounding box, and the uniforms for this sync. The view creates
/// one `prim_blend` wall entity per command (its own material
/// instance — the water material cannot draw vertical faces, its
/// vertex stage flattens z) and destroys it when the command
/// disappears from `wallDrawCommands` output. The walls reuse the
/// plain-prim material, not water.mat, with the prim's face-0
/// colour and alpha as `uColor`.
struct WaterPrimWallDrawCommand: Equatable {
    var objectId: UUID
    var walls: WaterPrimRender.WaterPrimWallGeometry
    /// Filament `Box` as [centreX, centreY, centreZ,
    /// halfX, halfY, halfZ] (see `WaterPrimRenderer.wallBounds`).
    var bounds: [Float]
    var uniforms: WaterPrimWallUniforms
    /// The Filament layer assignment for this wall set's
    /// entity (mirror cycle 117, the trunk's
    /// `.layerMask(WATER_LAYER_SELECT, WATER_LAYER_VALUES)`
    /// at the WaterPrimRenderer wall build site): the view
    /// passes these to the renderable builder when it
    /// creates the entity, so the walls live on the water
    /// layer only and the refraction pass never sees them.
    var layerMaskSelect: Int
    /// The `values` paired with `layerMaskSelect` (bit 1
    /// set, bit 0 clear).
    var layerMaskValues: Int
}

/// Killer Frost water prims, app renderer (studio-plan/
/// water-prims-format.md §4; Phase 5 track, steps (c)+(d)) — the
/// pure reconcile + uniform resolution. The Filament entity
/// lifecycle (create / setGeometryAt / destroy) is the view's job
/// from the `WaterPrimDrawCommand`s this class emits; the class
/// itself holds no engine handle, so it stays testable without a
/// renderer.
final class WaterPrimRenderer {
    /// One drawn water prim: the last geometry + uniforms, and the
    /// normal-map bind state (applied-id gated, as on the trunk).
    /// The wall set rides alongside: its last geometry + uniforms,
    /// or empty/nil when the plan carries no walls (the trunk's
    /// `PrimWater.wall`). The underwater variant rides alongside
    /// too: its per-sync uniforms + whether the entity currently
    /// shows it (the trunk's `PrimWater.underwaterMi` /
    /// `PrimWater.underwater` — on iOS the view owns the material
    /// instances, so the uniforms + flag are the model and the
    /// view swaps on the flag change).
    struct DrawnPrim {
        var objectId: UUID
        var positions: [Float]
        var appliedNormalMap: UUID?
        var normalMapEnabled: Bool
        var uniforms: WaterPrimDrawUniforms
        var walls: WaterPrimRender.WaterPrimWallGeometry
        var wallUniforms: WaterPrimWallUniforms?
        var underwaterUniforms: WaterPrimUnderwaterUniforms
        var underwater: Bool
        var geometryGeneration: UInt64?
    }

    /// The USHORT index-buffer limit (the trunk skips footprints
    /// over this count — they cannot be drawn).
    static let maxIndexCount = 65_535

    /// Wave tables from the web renderer (`WATER_WAVES` in
    /// sky.ts) — the same constants the region water sets on its
    /// instance; the analytic fallback path needs them. They
    /// delegate to `WaterTurbulence`'s analytic tables (cycle
    /// 97, D96-3), so the constants exist once — the full
    /// four-wave fallback contract (footprint fade, slope loop,
    /// normal, fresnel, wake-after-both-branches) lives there.
    static let waveFrequency: [Float] = WaterTurbulence.analyticFrequency
    static let wavePhase: [Float] = WaterTurbulence.analyticPhase
    static let waveAmplitude: [Float] = WaterTurbulence.analyticAmplitude
    static let waveDirection01: [Float] = WaterTurbulence.analyticDirection01
    static let waveDirection23: [Float] = WaterTurbulence.analyticDirection23
    static let waveNormalScale: Float = WaterTurbulence.analyticNormalScale

    private(set) var prims: [UUID: DrawnPrim] = [:]

    /// Number of times `sync` skipped O(V) position/wall array comparisons
    /// because `entry.geometryGeneration` matched the previously synced
    /// generation.
    private(set) var geometryComparisonSkipCount: Int = 0

    /// Marked water prims currently drawn (the trunk's
    /// `WorldStats.waterPrims`).
    var drawnCount: Int { prims.count }

    /// Reflections cubemap currently bound to prim water's
    /// `uEnvironmentMap` (cycle 91, Android 0985e441; design §6,
    /// W-3; same applied-id pattern as the region water's bind):
    /// the cubemap is rebuilt as a fresh texture object when the
    /// SH fingerprint moves, so an identity check is the rebind
    /// trigger. Nil while the analytic atmosphereColor path is in
    /// use. No separate enabled flag: the identity gate in
    /// `resolveEnvironmentMapBind` subsumes it — a null bind
    /// after a null bind is a no-change, never a re-set. The
    /// handle is opaque `AnyObject` — no Filament Texture type
    /// exists on iOS yet; the Filament-on-Metal view supplies
    /// the real reflections texture when it lands, and binds
    /// this one texture to every prim-water instance (the
    /// per-instance flag rides in
    /// `WaterPrimDrawUniforms.useEnvironmentMap`).
    private(set) var appliedEnvironmentMap: AnyObject?

    /// Bind the reflections cubemap into every live prim-water
    /// instance (cycle 91, Android 0985e441; design §6, W-3;
    /// Killer Frost water prims, spec §3, Phase 5 track, step
    /// (c)+(d)). The caller is
    /// `SessionBridge.syncWaterPrimEnvironmentMap`, beside the
    /// region-water bind (`SessionBridge`
    /// .syncRegionWaterEnvironmentMap`, cycle 93), so both
    /// water kinds always see the same cubemap:
    /// `texture` is the reflections cubemap, or nil when the
    /// cubemap was torn down (dynamic-sky IBL flag off) or never
    /// built (format unsupported). A null bind restores the white
    /// placeholder and flips the flag back to 0, so the analytic
    /// path resumes. Rebinds only when the texture identity
    /// moves; a prim created after a bind starts in the bound
    /// state — see `sync`.
    func bindEnvironmentMap(_ texture: AnyObject?) {
        let bind = resolveEnvironmentMapBind(texture: texture, applied: appliedEnvironmentMap)
        if bind.changed {
            for id in prims.keys {
                applyEnvironmentMapBind(&prims[id]!.uniforms, bind: bind)
            }
        }
        appliedEnvironmentMap = texture
    }

    /// Apply one resolved cubemap bind to a single water
    /// material instance's uniforms (the trunk's
    /// `applyEnvironmentMapBind`, as data: the texture itself is
    /// the renderer's `appliedEnvironmentMap`, bound by the view
    /// — only the flag rides per instance).
    private func applyEnvironmentMapBind(
        _ uniforms: inout WaterPrimDrawUniforms,
        bind: EnvironmentMapBind<AnyObject>
    ) {
        uniforms.useEnvironmentMap = bind.useEnvironmentMap
    }

    /// The refraction-pass texture (`uRefractionMap`, cycle
    /// 118, Android 11b5e5d2; design §6, water; same
    /// applied-id pattern as the region water's bind): the
    /// RefractionPass colour texture (the scene behind the
    /// water, water entities excluded). Nil while the analytic
    /// fog tint is the refracted colour. No separate enabled
    /// flag: the identity gate in `resolveRefractionMapBind`
    /// subsumes it — a null bind after a null bind is a
    /// no-change, never a re-set. The handle is opaque
    /// `AnyObject` — no Filament Texture type exists on iOS
    /// yet; the Filament-on-Metal view supplies the real
    /// refraction texture when it lands, and binds this one
    /// texture to every prim-water instance (the per-instance
    /// flag rides in `WaterPrimDrawUniforms.useRefraction`).
    private(set) var appliedRefractionMap: AnyObject?

    /// Bind the refraction-pass texture into every live
    /// prim-water instance (cycle 118, Android 11b5e5d2;
    /// design §6, water; Killer Frost water prims, spec §3,
    /// Phase 5 track, step (c)+(d)). The caller is
    /// `SessionBridge.syncWaterPrimRefractionMap`, beside the
    /// region-water bind (`SessionBridge`
    /// .syncRegionWaterRefractionMap`, cycle 118), so both
    /// water kinds always see the same texture:
    /// `texture` is the RefractionPass colour texture, or nil
    /// before the first resize (the pass has produced no
    /// target yet) or after teardown. A null bind restores
    /// the white placeholder and flips the flag back to 0, so
    /// the analytic path resumes. Rebinds only when the
    /// texture identity moves; a prim created after a bind
    /// starts in the bound state — see `sync`.
    func bindRefractionMap(_ texture: AnyObject?) {
        let bind = resolveRefractionMapBind(texture: texture, applied: appliedRefractionMap)
        if bind.changed {
            for id in prims.keys {
                applyRefractionMapBind(&prims[id]!.uniforms, bind: bind)
            }
        }
        appliedRefractionMap = texture
    }

    /// Apply one resolved refraction bind to a single water
    /// material instance's uniforms (the trunk's
    /// `applyRefractionMapBind`, as data: the texture itself is
    /// the renderer's `appliedRefractionMap`, bound by the view
    /// — only the flag rides per instance).
    private func applyRefractionMapBind(
        _ uniforms: inout WaterPrimDrawUniforms,
        bind: RefractionMapBind<AnyObject>
    ) {
        uniforms.useRefraction = bind.useRefraction
    }

    /// The effective underwater state for one entry: the eye is inside
    /// the prim's water volume, unless the description sets `U0` (spec
    /// §3, underwater effect off for this prim). An absent `U` leaves
    /// the effect on — the region/parcel EEP water has no such toggle to
    /// fall back to. (Cycle 92, Android 84017d51 — the trunk's
    /// `WaterPrimRenderer.isUnderwaterEffect`, verbatim.)
    static func isUnderwaterEffect(entry: WaterPrimRendererEntry) -> Bool {
        entry.underwater && entry.planUnderwaterEffect != false
    }

    /// Reconcile the drawn water prims with the current plans and
    /// push the per-sync uniforms. Runs on the object-sync
    /// cadence (scene version change or 500 ms), like the region
    /// water's ~1/s cadence — the time and camera uniforms ride
    /// every sync, so the waves keep moving. Uniform sets are
    /// unconditional per sync (the region water does the same);
    /// only the normal-map bind is applied-id gated.
    /// `displacers` is the region's full displacer list (world
    /// space); each prim water instance takes the ones whose Z
    /// range straddles its own level and whose `x` cuts prims —
    /// the region water takes its own selection from
    /// `WaterPrimRegionDisplacerState` when it lands.
    func sync(
        entries: [WaterPrimRendererEntry],
        displacers: [WaterPrimRender.WaterPrimDisplacerCutGeometry] = [],
        light: EnvironmentLight,
        sky: WaterPrimSkyAtmosphere? = nil,
        camera: [Float],
        timeSeconds: Float,
        pixelAngle: Float,
        normalMapAvailable: (UUID) -> Bool = { _ in false }
    ) {
        var keep: Set<UUID> = []
        // Reflection env (cycle 91, Android 0985e441): the
        // current applied bind, as the flag every sync passes in
        // — a prim created after the cubemap landed resolves
        // against this state and starts in the bound state (the
        // trunk's `create()` initial-bind resolution), never on
        // the analytic path until a rebind that may never come.
        let environmentMapBound = appliedEnvironmentMap != nil
        // Refraction texture (cycle 118, Android 11b5e5d2):
        // the same pattern — a prim created after the pass
        // produced its first texture starts in the bound state.
        let refractionMapBound = appliedRefractionMap != nil
        for entry in entries {
            guard case let .water(objectId: objectId, _, _, params: _, _, _, _) = entry.plan,
                  let id = objectId else { continue }
            if entry.geometry.indexCount == 0 || entry.geometry.indexCount > Self.maxIndexCount { continue }
            keep.insert(id)
            let available = normalMapAvailable(entry.planNormalMapId)
            if var drawn = prims[id] {
                let sameGeneration = entry.geometryGeneration != nil
                    && entry.geometryGeneration == drawn.geometryGeneration
                if sameGeneration {
                    geometryComparisonSkipCount += 1
                } else if entry.geometry.positions != drawn.positions {
                    drawn.positions = entry.geometry.positions
                }
                drawn.uniforms = Self.resolveUniforms(
                    entry: entry, displacers: displacers,
                    light: light, sky: sky, camera: camera,
                    timeSeconds: timeSeconds, pixelAngle: pixelAngle,
                    normalMapIsAvailable: available,
                    useEnvironmentMap: environmentMapBound,
                    useRefraction: refractionMapBound
                )
                drawn.normalMapEnabled = available
                drawn.appliedNormalMap = available ? entry.planNormalMapId : nil
                Self.syncWall(&drawn, entry: entry, light: light, camera: camera,
                              sameGeneration: sameGeneration)
                Self.syncUnderwater(&drawn, entry: entry, light: light, camera: camera)
                drawn.geometryGeneration = entry.geometryGeneration
                prims[id] = drawn
            } else {
                let uniforms = Self.resolveUniforms(
                    entry: entry, displacers: displacers,
                    light: light, sky: sky, camera: camera,
                    timeSeconds: timeSeconds, pixelAngle: pixelAngle,
                    normalMapIsAvailable: available,
                    useEnvironmentMap: environmentMapBound,
                    useRefraction: refractionMapBound
                )
                var drawn = DrawnPrim(
                    objectId: id,
                    positions: entry.geometry.positions,
                    appliedNormalMap: available ? entry.planNormalMapId : nil,
                    normalMapEnabled: available,
                    uniforms: uniforms,
                    walls: .empty,
                    wallUniforms: nil,
                    underwaterUniforms: Self.resolveUnderwaterUniforms(
                        entry: entry, light: light, camera: camera
                    ),
                    underwater: Self.isUnderwaterEffect(entry: entry),
                    geometryGeneration: entry.geometryGeneration
                )
                Self.syncWall(&drawn, entry: entry, light: light, camera: camera,
                              sameGeneration: false)
                prims[id] = drawn
            }
        }
        for id in prims.keys where !keep.contains(id) {
            prims.removeValue(forKey: id)
        }
    }

    /// The draw commands for the Filament-on-Metal view, one per
    /// drawn prim, in object-id order (deterministic for the view).
    func drawCommands() -> [WaterPrimDrawCommand] {
        prims.values.sorted { $0.objectId.uuidString < $1.objectId.uuidString }.map {
            WaterPrimDrawCommand(
                objectId: $0.objectId,
                geometry: WaterPrimRender.WaterPrimSurfaceGeometry(
                    positions: $0.positions, indexCount: $0.positions.count / 3
                ),
                bounds: Self.footprintBounds(positions: $0.positions, waterLevel: $0.uniforms.waterHeight),
                uniforms: $0.uniforms,
                underwater: $0.underwater,
                underwaterUniforms: $0.underwaterUniforms,
                layerMaskSelect: WaterRenderLayers.waterLayerSelect,
                layerMaskValues: WaterRenderLayers.waterLayerValues
            )
        }
    }

    /// The wall draw commands for the Filament-on-Metal view, one
    /// per drawn prim that carries walls, in object-id order
    /// (deterministic for the view). A prim whose walls empty out
    /// (plan stops being a finite box, or the geometry empties)
    /// drops out of this list and the view destroys its wall
    /// entity — the trunk's `syncWall` destroy path, as data.
    func wallDrawCommands() -> [WaterPrimWallDrawCommand] {
        prims.values
            .filter { !$0.walls.positions.isEmpty && $0.wallUniforms != nil }
            .sorted { $0.objectId.uuidString < $1.objectId.uuidString }
            .map {
                WaterPrimWallDrawCommand(
                    objectId: $0.objectId,
                    walls: $0.walls,
                    bounds: Self.wallBounds(positions: $0.walls.positions),
                    uniforms: $0.wallUniforms!,
                    layerMaskSelect: WaterRenderLayers.waterLayerSelect,
                    layerMaskValues: WaterRenderLayers.waterLayerValues
                )
            }
    }

    /// Reconcile the finite-box walls for one prim (the trunk's
    /// `syncWall`, as pure state): create the wall set on the
    /// first sync that carries walls, rebuild it when the wall
    /// geometry moves, and destroy it when the plan stops being a
    /// finite box (or the geometry empties). A wall set is never
    /// created for a plan without walls. The wall uniforms ride
    /// every sync, like the surface uniforms — the lighting and
    /// the prim's own water fog track the live environment.
    private static func syncWall(
        _ drawn: inout DrawnPrim,
        entry: WaterPrimRendererEntry,
        light: EnvironmentLight,
        camera: [Float],
        sameGeneration: Bool = false
    ) {
        let walls = entry.walls
        if walls.indexCount == 0 || walls.indexCount > Self.maxIndexCount {
            drawn.walls = .empty
            drawn.wallUniforms = nil
            return
        }
        if !sameGeneration && walls != drawn.walls {
            drawn.walls = walls
        }
        drawn.wallUniforms = Self.resolveWallUniforms(
            entry: entry, light: light, camera: camera
        )
    }

    /// Reconcile the underwater variant for one prim (the trunk's
    /// per-sync underwater block, as pure state): the underwater
    /// uniforms ride every sync with the prim's fog — face-0
    /// colour, clarity density modified by the `u` fog modifier
    /// (always the underwater branch: this instance is only bound
    /// while the eye is inside) — at the prim's level, so the
    /// swap never shows stale values. The entity swaps material
    /// instances when the eye crosses into/out of the prim's
    /// water — the region water's swap in `EnvironmentRenderer`,
    /// per prim; on iOS the view owns the instances, so the swap
    /// is the `underwater` flag change on the draw command, and
    /// the flag is only ever written when the wanted state moves.
    private static func syncUnderwater(
        _ drawn: inout DrawnPrim,
        entry: WaterPrimRendererEntry,
        light: EnvironmentLight,
        camera: [Float]
    ) {
        drawn.underwaterUniforms = Self.resolveUnderwaterUniforms(
            entry: entry, light: light, camera: camera
        )
        let wantUnderwater = Self.isUnderwaterEffect(entry: entry)
        if wantUnderwater != drawn.underwater {
            drawn.underwater = wantUnderwater
        }
    }

    /// The per-sync underwater uniforms for one entry (the trunk's
    /// underwater-material parameter set, as a pure value).
    static func resolveUnderwaterUniforms(
        entry: WaterPrimRendererEntry,
        light: EnvironmentLight,
        camera: [Float]
    ) -> WaterPrimUnderwaterUniforms {
        guard case let .water(_, _, waterLevel: level, params: p, _, _, _) = entry.plan else {
            preconditionFailure("resolveUnderwaterUniforms needs a .water plan")
        }
        return WaterPrimUnderwaterUniforms(
            fogColor: [p.colour.r, p.colour.g, p.colour.b],
            fogDensity: Float(WaterFog.modifiedWaterFogDensity(
                density: Double(p.fogDensity), fogMod: Double(p.fogModifier),
                underwater: true
            )),
            fogKS: Float(WaterFog.waterFogKS(lightDirZ: light.lightDirection[2])),
            waterHeight: level,
            cameraPos: camera,
            surfaceAmbient: light.ambient.map { Float($0) },
            lightColor: light.lightDiffuse.map { Float($0) },
            // Volumetric lighting (spec §3 `V`, 0/1, cycle 111):
            // the sun direction rides beside uVolumetric every
            // sync, so the shader's normalize only ever runs on
            // a real direction. The trunk's
            // `uwMi.setParameter("uLightDir", st.lightDirection
            // [0..2])` + `uwMi.setParameter("uVolumetric", if
            // (p.volumetricLighting == true) 1f else 0f)`
            // (WaterPrimRenderer.kt:502-512). Absent = 0 =
            // today's fog exactly; the region water never sets
            // either and stays at the .mat defaults.
            lightDir: light.lightDirection.map { Float($0) },
            volumetric: WaterVolumetric.resolved(p.volumetricLighting)
        )
    }

    /// The wall bounding box as [centreX, centreY, centreZ,
    /// halfX, halfY, halfZ] (a Filament `Box` — the trunk's
    /// `Geometry.upload` bounds for the wall face).
    static func wallBounds(positions: [Float]) -> [Float] {
        var minX = Float.greatestFiniteMagnitude
        var minY = Float.greatestFiniteMagnitude
        var minZ = Float.greatestFiniteMagnitude
        var maxX = -Float.greatestFiniteMagnitude
        var maxY = -Float.greatestFiniteMagnitude
        var maxZ = -Float.greatestFiniteMagnitude
        for i in stride(from: 0, to: positions.count, by: 3) {
            if positions[i] < minX { minX = positions[i] }
            if positions[i] > maxX { maxX = positions[i] }
            if positions[i + 1] < minY { minY = positions[i + 1] }
            if positions[i + 1] > maxY { maxY = positions[i + 1] }
            if positions[i + 2] < minZ { minZ = positions[i + 2] }
            if positions[i + 2] > maxZ { maxZ = positions[i + 2] }
        }
        return [(minX + maxX) / 2, (minY + maxY) / 2, (minZ + maxZ) / 2,
                (maxX - minX) / 2, (maxY - minY) / 2, (maxZ - minZ) / 2]
    }

    /// The per-sync wall uniforms for one entry (the trunk's
    /// `updateWallUniforms`, as a pure value). The density is
    /// modified by the `u` fog modifier while the eye is inside
    /// this prim's water (`WaterFog.modifiedWaterFogDensity`) —
    /// above water the raw density is returned unchanged, so the
    /// above-water look is identical (cycle 92, Android 84017d51).
    static func resolveWallUniforms(
        entry: WaterPrimRendererEntry,
        light: EnvironmentLight,
        camera: [Float]
    ) -> WaterPrimWallUniforms {
        guard case let .water(_, _, waterLevel: level, params: p, _, _, _) = entry.plan else {
            preconditionFailure("resolveWallUniforms needs a .water plan")
        }
        let lightDirZ = Float(light.lightDirection[2])
        return WaterPrimWallUniforms(
            color: [p.colour.r, p.colour.g, p.colour.b, p.wallAlpha],
            lightDir: light.lightDirection.map { Float($0) },
            lightColor: light.lightDiffuse.map { Float($0) },
            ambient: light.ambient.map { Float($0) },
            fogColor: [p.colour.r, p.colour.g, p.colour.b],
            fogDensity: Float(WaterFog.modifiedWaterFogDensity(
                density: Double(p.fogDensity), fogMod: Double(p.fogModifier),
                underwater: Self.isUnderwaterEffect(entry: entry)
            )),
            fogKS: 1 / max(lightDirZ, 0.3),
            waterHeight: level,
            eye: camera
        )
    }

    /// The footprint's bounding box as [centreX, centreY,
    /// waterLevel, halfX, halfY, 1] (the trunk's
    /// `footprintBounds`, a Filament `Box`).
    static func footprintBounds(positions: [Float], waterLevel: Float) -> [Float] {
        var minX = Float.greatestFiniteMagnitude
        var minY = Float.greatestFiniteMagnitude
        var maxX = -Float.greatestFiniteMagnitude
        var maxY = -Float.greatestFiniteMagnitude
        for i in stride(from: 0, to: positions.count, by: 3) {
            if positions[i] < minX { minX = positions[i] }
            if positions[i] > maxX { maxX = positions[i] }
            if positions[i + 1] < minY { minY = positions[i + 1] }
            if positions[i + 1] > maxY { maxY = positions[i + 1] }
        }
        return [(minX + maxX) / 2, (minY + maxY) / 2, waterLevel,
                (maxX - minX) / 2, (maxY - minY) / 2, 1]
    }

    /// The per-sync uniforms for one entry (the trunk's
    /// `updateUniforms`, as a pure value). `useEnvironmentMap`
    /// is the current applied cubemap bind (cycle 91): the
    /// caller passes the renderer's applied state, so a prim
    /// created after the cubemap landed starts bound.
    /// `useRefraction` is the current applied refraction bind
    /// (cycle 118): the caller passes the renderer's applied
    /// state, so a prim created after the pass produced its
    /// first texture starts bound. The R/D/P plan resolves
    /// per sync from the prim's own keys, with the eye side
    /// (camera below the prim's level) picking the active a/b
    /// scale and inverting the IOR eta under the surface.
    static func resolveUniforms(
        entry: WaterPrimRendererEntry,
        displacers: [WaterPrimRender.WaterPrimDisplacerCutGeometry] = [],
        light: EnvironmentLight,
        sky: WaterPrimSkyAtmosphere? = nil,
        camera: [Float],
        timeSeconds: Float,
        pixelAngle: Float,
        normalMapIsAvailable: Bool = false,
        useEnvironmentMap: Bool = false,
        useRefraction: Bool = false
    ) -> WaterPrimDrawUniforms {
        guard case let .water(_, _, waterLevel: level, params: p, _, _, _) = entry.plan else {
            preconditionFailure("resolveUniforms needs a .water plan")
        }
        // Wind + time scale (spec §3 S/W/O, :core
        // WaterPrimWind, cycle 94): the description's wave
        // directions are prim-local (rotate with prim yaw);
        // the resolver turns them into world frame, rotates
        // them by the wind rotation O, and scales their
        // scroll rate by the wind speed W. The time scale S
        // scales uTime, so it moves every time-driven term
        // in water.mat at once (normal-map scroll, analytic
        // phase, displacer wake). With no keys the resolved
        // values are today's values.
        // Turbulence (spec §3 `T`, 0-1, cycle 96): the small-wave
        // boost, set unconditionally every sync like the other
        // water uniforms — the trunk's `mi.setParameter(
        // "uTurbulence", p.turbulence ?: 0f)` (WaterPrimRenderer.kt
        // :431-435). Absent = 0 = today's surface exactly; the
        // region water never sets it and stays at the .mat
        // default 0.
        // Dynamic waves (spec §3 `Y`, 0/1, cycle 105): the
        // wave-time gate, set unconditionally every sync like
        // the other water uniforms — the trunk's
        // `mi.setParameter("uDynamicWaves", if (p.dynamicWaves
        // == false) 0f else 1f)` (WaterPrimRenderer.kt:444).
        // Absent = 1 = today's animated surface; the region
        // water sets it to 1 at creation (it has no
        // description) and stays at the .mat default 1;
        // underwater.mat has no wave terms and does not
        // consume Y.
        // Caustics (spec §3 `C`, 0-10, cycle 109): the
        // surface-caustic shimmer on the refracted colour,
        // set unconditionally every sync like the other
        // water uniforms — the trunk's
        // `mi.setParameter("uCaustics", p.caustics ?: 0f)`
        // (WaterPrimRenderer.kt:453). Absent = 0 = today's
        // colour exactly; the region water never sets it
        // and stays at the .mat default 0; underwater.mat
        // has no wave terms and does not consume C.
        let wind = WaterPrimWind.resolve(
            largeLocal: p.largeWaveDirection,
            smallLocal: p.smallWaveDirection,
            rotation: entry.rotation,
            windSpeed: p.windSpeed,
            windRotation: p.windRotation,
            timeScale: p.timeScale
        )
        let rough = WaterGlint.glintRoughness(blurMultiplier: Double(p.blurMultiplier))
        let lod = WaterGlint.probeLod(roughness: rough, levels: WaterGlint.cubemapLevels())
        let spec = WaterGlint.waterSpecular(
            lightDiffuse: light.lightDiffuse, lightDirection: light.lightDirection
        )
        // Displacer cuts (spec §3 d/x/k): the displacers whose Z
        // range straddles this prim's own water level and whose
        // `x` cuts prims — set unconditionally every sync like
        // the other water uniforms, so a displacer that moves or
        // leaves takes effect on the next sync.
        // Screen-space refraction (spec §3 R/D/P, cycle 118):
        // the resolved plan for this prim — the eye side
        // (camera below the prim's level) picks the active a/b
        // scale and inverts the IOR eta under the surface.
        // Set unconditionally every sync like the other water
        // uniforms; the shader only reads them while
        // uUseRefraction is 1 (see bindRefractionMap). The
        // underwater variant has no surface to refract through
        // and does not consume R/D/P.
        let refraction = WaterPrimRefraction.plan(
            for: p, eyeBelowWater: camera[2] < level
        )
        let primCuts = WaterPrimRender.cutsForLevel(
            cuts: displacers, waterLevel: level, want: .prims
        )
        return WaterPrimDrawUniforms(
            fogColor: [p.colour.r, p.colour.g, p.colour.b],
            fogDensity: p.fogDensity,
            fresnelScale: p.fresnelScale,
            fresnelOffset: p.fresnelOffset,
            lightDir: light.lightDirection.map { Float($0) },
            lightColor: light.lightDiffuse.map { Float($0) },
            surfaceAmbient: light.ambient.map { Float($0) },
            cameraPos: camera,
            timeSeconds: WaterPrimWind.scaledTime(timeSeconds, timeScale: p.timeScale),
            pixelAngle: pixelAngle,
            waterHeight: level,
            waveDir1: wind.largeDirection,
            waveDir2: wind.smallDirection,
            normalScaleMap: p.waveletNormalScale,
            waterBlend: 0,
            turbulence: WaterTurbulence.resolved(p.turbulence),
            dynamicWaves: WaterDynamicWaves.resolved(p.dynamicWaves),
            caustics: WaterCaustics.resolved(p.caustics),
            roughness: Float(rough),
            reflectionLod: Float(lod),
            specular: spec.map { Float($0) },
            useNormalMap: normalMapIsAvailable,
            normalMapId: p.normalMapId,
            useEnvironmentMap: useEnvironmentMap,
            useRefraction: useRefraction,
            refractionOffset: refraction.offsetScale,
            refractionEta: refraction.eta ?? 0,
            refractionDispersion: refraction.dispersion,
            refractionDepth: refraction.depthMeters,
            atmosphere: WaterPrimAtmosphereUniforms.resolve(
                lightDirection: light.lightDirection, sky: sky
            ),
            displacers: WaterPrimDisplacerUniforms.pack(cuts: primCuts)
        )
    }

    func destroy() {
        prims.removeAll()
        // The underwater variant dies with the prims: each
        // `DrawnPrim` carries its underwater uniforms + flag, so
        // removing the prims destroys the underwater instances
        // too (the trunk's `destroyMaterialInstance(underwaterMi)`
        // per prim, as data — the view owns the instances).
        // The cubemap is torn down with the world (the trunk
        // recreates the renderer per world); the next world
        // starts analytic until its environment sync binds again.
        appliedEnvironmentMap = nil
        // The refraction texture is torn down with the world
        // the same way (cycle 118): the next world starts
        // analytic until the pass produces its first target.
        appliedRefractionMap = nil
        geometryComparisonSkipCount = 0
    }
}

extension WaterPrimRendererEntry {
    /// The plan's resolved normal-map id (`.water` only — the
    /// sync loop never calls this on another plan).
    var planNormalMapId: UUID {
        guard case let .water(_, _, _, params: p, _, _, _) = plan else {
            preconditionFailure("planNormalMapId needs a .water plan")
        }
        return p.normalMapId
    }

    /// The plan's `U` key (`.water` only): nil when the
    /// description sets no `U` — the effect stays on; false
    /// (`U0`) disables the underwater variant for this prim.
    var planUnderwaterEffect: Bool? {
        guard case let .water(_, _, _, params: p, _, _, _) = plan else {
            preconditionFailure("planUnderwaterEffect needs a .water plan")
        }
        return p.underwaterEffect
    }
}

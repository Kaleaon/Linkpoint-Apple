# WATER-MATERIAL-DRIVER-IOS — Mirror cycle 440 (iOS leg, STAGED)

2026-12-11. STAGED behind s896 execution-risk flag — no landing,
no push, no checkout of Kaleaon/Linkpoint-Apple; queue behind
staged-cycle439. NOT re-asked, NOT routed around.

Target: Android PR61 merge
`cd40b9cb1656423855ad607c738889000666d9db` (parents
46ea14d6 + 2c319446, 9 files +521/-553, PAT gh.py STATUS 200,
evidence `android-cd40b9cb-commit.txt`): shared
WaterMaterialDriver.kt +319 deduping EnvironmentRenderer
(+44/-268) / WaterPrimRenderer (+54/-220), WorldRenderer
+14/-6, 5 guard tests retargeted.

Staged contract (`WaterMaterialDriverPolicy.swift` + tests +
vectors): one driver per water plane owns water.mat +
underwater.mat instances; WaterSurfaceParams 32 fields / 10
defaults (region = cross-fade + REGION + defaults ride, prim =
single map + refraction mode/depth/dispersion + nil-coalesced
turbulence/caustics, `dynamicWaves != false`,
`volumetric == true`, PRIMS, seeded binds); init wave tables +
white placeholders + explicit defaults; identity-gated env
(repeating sampler, white cubemap null) / refraction (ALWAYS
clampLinear) binds; update writes all surface uniforms + ALL 9
underwater uniforms every sync, refraction resolve with
camera-below test, glint roughness/LOD/specular; swap only on
crossing, applied flips even without a renderable instance;
readiness-gated normal bind (id OR texture identity), white
unbind; onBeforeDestroyTexture rebind-or-white; destroy water
then underwater; WorldRenderer bindWaterEnvironmentMap /
bindWaterRefractionMap forward to both renderers, unbind null
before ReflectionsManager.uninstall; renderers never write
uRefractionMap directly (guard tests).

iOS translation: Filament Metal, iosArm64/iosSimulatorArm64
XCFramework, single-window touch shell (renderer-internal,
safe areas do not inset), strict lifecycle (bind/update/swap
only foreground-active; unbind before cubemap destroy). No iOS
water renderer wiring yet — contract + vectors honestly
unwired. No Xcode — Apple proof pending. Base untouched (U-67).

Catch-up: G-440-1 s896 landing (behind 439); G-440-2 driver +
region/prim renderer wiring over Metal seam; G-440-3 Xcode /
device proof; G-440-4 base untouched (U-67).

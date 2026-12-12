# MIRROR-CYCLE-466 — iOS leg

Android PR #120 feature
38016ee55af625088090c4998b7330415557b971 (merge 000442d8,
60 files +350/-1281, HEAD form 22052949a39d8829f791f165bf2b80
cf4faab151, read via PAT): canonical `materials/` consolidation,
12 duplicate assets `.mat` removed, 20 mobile GLES+Vulkan
`.filamat` pre-compiled with Filament 1.81.0 `matc`,
`Materials.kt` preferSourceOverAsset removed,
`tools/compile_materials.sh` include-expansion + matc version
check, CI/publish freshness gates (recompile + `git diff
--exit-code` + porcelain) with SHA-256-verified matc download,
10 material tests repointed. Credit cycle 369/438.
Disk 66 GB. No Xcode: UNVERIFIED-ON-APPLE.

## Landed (iOS translation, never Android/macOS copy)

- `materials/` (new): the 20 canonical `.mat` sources verbatim
  from Android HEAD (aurora_sky, beacon, clouds, flat,
  god_rays, particle, particle_add, prim, prim_blend, prim_lit,
  prim_lit_mask, prim_lit_skinned, prim_lit_skinned_mask,
  prim_unlit_skinned, sky, stars, terrain, underwater, water,
  weather_precip) + `materials/include/atmosphere.glsl`
  (included by clouds/sky/water) + iOS `materials/README.md`.
- `Linkpoint/Materials/` (new): 20 `.filamat` bundles compiled
  HERE from those sources with matc 1.81.0 (material version
  81) `--platform=mobile --api=metal --optimize-size` — Metal
  variants, never copies of Android's GLES/Vulkan binaries.
  Re-running the script reproduces all 20 byte-identically
  (sha256 verified). Wired as a folder resource in the Xcode
  project; excluded from SwiftPM.
- Duplicate removed: `Linkpoint/weather_precip.mat` (the iOS
  analogue of Android's 12 duplicate removals; canonical source
  only now), pbxproj resource entry replaced by the Materials
  folder. pbxproj IDs C466466466466460–…465 (rebased onto the
  moving Stitch head; local dup audit clean).
- `scripts/compile-materials.sh`: include-expansion + matc
  version check against the `FilamentVersion.swift` pin,
  `--api=metal` only, freshness-gate commands documented.
- `MaterialBundlePolicy.swift` (pure): 20-material catalog,
  compile parameters, load order = precompiled bundle only
  (no prefer-source path, no on-device compiler fallback),
  freshness-gate semantics (missing/orphan/duplicate-source/
  version-mismatch/stale/dirty).
- `MaterialBundlePolicyTests.swift`: 7 XCTest.
- `.github/workflows/appetize.yml`: `materials/**` triggers +
  structural freshness gate step (sources == bundles == 20, no
  duplicate `.mat`) before SwiftPM tests.
- Verification: real matc 1.81.0 Metal compile 20/20 +
  deterministic recompile; python vectors 26/26;
  swift_balance ([],0) x2; workflow YAML parses. No
  Xcode/Appetize run by this leg.

## Gaps / catch-up

- G-466-1: CI full recompile-and-diff gate (Android form)
  needs the macOS matc download pinned + SHA-256-verified on
  the runner; structural gate landed instead, script gate
  documented. Do not claim CI recompiles yet.
- G-466-2: no Filament Metal world view yet — bundles are
  packaged resources awaiting the renderer that loads them;
  Appetize/device verdict owed. Nothing faked.

Landed: remote cfb6bf3e00bb450e2cf1e253bee9ec79a120219b
(parent a70372a68170d75aacf099668aea35956141e179, tree
ddbabb91ae6bf69fd6484bc10f5a39d93927fa95, 49 files
+2883/-8, PATCH 200, commit readback verified). Apple
head was moving under a Stitch merge burst during the
leg (2621b543 -> a70372a6); the landing was rebased
onto the fresh head each attempt, never pushed stale.

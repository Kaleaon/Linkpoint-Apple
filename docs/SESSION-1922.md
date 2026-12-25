# Session 1922 (iOS)

Multiply/screen particle material selection, owed
by s1921 (blendPreset landed, material choice was
still additive-vs-alpha).

Android maps the preset straight to a material in
WorldRendererParticleDelegate (transparent ->
particle, add -> particle_add, multiply ->
particle_multiply, screen -> particle_screen).
iOS had neither multiply/screen source nor bundle,
so those batches drew alpha/add.

Now:
- materials/particle_multiply.mat +
  particle_screen.mat, Android sources verbatim
  (multiply transmittance clamp / screen HDR
  clamp included), compiled here with matc
  1.81.0 --platform=mobile --api=metal
  --optimize-size into Linkpoint/Materials/
  (material version 81 chunk verified; Android
  GLES/Vulkan bundles never copied).
- MaterialBundlePolicy catalog 23 -> 25,
  StagedMaterialCatalog core 15 -> 17 (particle
  materials load at init), FilamentMaterialName
  gains particleMultiply/particleScreen (19).
- WorldParticleMaterialSelection.resolve(preset:
  isAdditive:) drives the engine batch material.
  Non-default presets win over the emissive flag
  (Android); emissive on the default alpha pair
  keeps the additive material iOS has always
  used there.
- Pinned counts updated; the staged partition
  test (22 vs a 23 catalog) and host catalog test
  (14 vs 17 cases) were already stale and now
  pin the real sets.

Still owed: AO reconcile 53f3391c, audio cache
c1b33db6, Try-on revert 822a9aaf, hypergrid COF
1fb1cd49, self-avatar mouselook pick, host wiring
queue, on-device. UNVERIFIED-ON-APPLE (matc +
balance + replica only, no Xcode here).

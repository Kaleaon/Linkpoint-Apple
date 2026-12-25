# Session 1921 (iOS)

Particle blendMode batching consumption, the
follow-up owed by mirror c1040 (48e8f67d blend-ext
decode into spec fields).

Android packs particle batches per
`(textureId, blendMode)` (`GlesParticleBatchPacker`)
and maps the packed pair onto a canonical Filament
preset (`resolveFilamentParticleBlendPreset` in
world Particles.kt: transparent / add / multiply /
screen, independent of the emissive flag). iOS
grouped only by `(isAdditive, textureId)`, so
emitters with different extended-block blend
factors merged into one draw.

Now `WorldParticleBatchKey` carries the packed
`blendMode` (defaulting to the alpha pair so older
call sites keep their key), `buildBatches` groups
and sorts by it, and `blendPreset` /
`resolveBlendPreset` mirror the Android preset
table exactly, invalid factors sanitizing through
the unpack helpers. XCTest
`testParticleBlendBatchKeyAndPreset1921` pins the
full preset table, same-texture blend separation,
and same-blend merging.

Still owed: multiply/screen material selection in
the render engine (material choice is still
additive-vs-alpha; batches are now separated so
the preset can drive it), AO reconcile 53f3391c,
audio cache c1b33db6, Try-on revert 822a9aaf,
hypergrid COF 1fb1cd49, self-avatar mouselook
pick, host wiring queue, on-device.
UNVERIFIED-ON-APPLE.

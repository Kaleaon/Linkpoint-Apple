# Mirror cycle 1040 (iOS)

Particle blend-extension decode, the follow-up owed
by s1920 (da59a56b wire constants, Android 603710f8).

Android `Particles.kt:219-224` reads two sanitized
blend-factor bytes after the glow extension, gated
on an extended block carrying FLAG_BLEND_EXT with
both bytes remaining; defaults are source-alpha /
one-minus-source-alpha. iOS now mirrors that exactly
in `WorldParticleEmitterSpec.parse`: `blendFuncSource`
/ `blendFuncDest` spec fields (sanitized on init and
on every mutation), packed `blendMode` /
`defaultBlendMode` / pack+unpack helpers matching
Android `packBlendMode`, and the gated decode after
glow. No flag, a legacy block, or a truncated pair
keeps the alpha defaults; invalid wire factors
(6, 8, ...) sanitize, never reach the renderer.

XCTest `testParticleBlendExtensionDecode1040` pins
defaults, mutation sanitize, pack/unpack, glow-then-
blend order, blend-without-glow, invalid factors,
no-flag, and truncated-pair cases.

Still owed: renderer batching consumption of
blendMode (batch key is still texture+additive),
AO reconcile 53f3391c, audio cache c1b33db6,
Try-on revert 822a9aaf, hypergrid COF 1fb1cd49,
self-avatar mouselook pick, host wiring queue,
on-device. UNVERIFIED-ON-APPLE.

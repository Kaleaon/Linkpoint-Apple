# Session 1920 - particle PSBlock wire constants

CI a5cbcfcd (Mirror 1039) pending x3; 09b1b7b2 Lint
failure standing, Appetize/Swift Lint queued; 9afe12d0
all failure standing. Android 19b39f72..4897eca7
ahead 2: 603710f8 pins the particle PSBlock pattern/
flag/blend wire constants, 4897eca7 is gates churn.

iOS audit @a5cbcfcd: WorldParticleEmitterSpec named
only the flag subset the simulator consumed
(interp-color/scale, bounce, follow-velocity,
emissive, glow) and had no blend-factor table at
all. Landed the full official table: wind 0x008,
follow-source 0x010, target-pos 0x040,
target-linear 0x080, ribbon 0x400, blend-ext
0x20000, allDataFlagsInBitOrder (0x200 unnamed,
deliberately absent), PSYS_PART_BF_* factors
(one 0 ... source-alpha 7, one-minus-source-alpha
9; 6 and 8 invalid), isValidBlendFunc +
sanitizeBlendFunc, and Bool accessors for the new
flags. XCTest pins every value, mirroring Android
603710f8.

Still owed: blend-extended decode into spec fields
(bfSrc/bfDst sanitized reads after glow, Android
Particles.kt:221), AO reconcile 53f3391c, audio
cache c1b33db6, Try-on revert 822a9aaf, hypergrid
COF 1fb1cd49, self-avatar mouselook pick, host
wiring queue, on-device. UNVERIFIED-ON-APPLE.

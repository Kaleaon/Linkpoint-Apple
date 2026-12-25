# Session 1914: particle StartAge semantics

Android ba6dc07e..e34518de ahead46 (Stitch merge
train); taken 9cce216f "Fix particle StartAge
semantics and update cached emitters in place".
CI 93c061c7 pending x3; 5bcc87aa queued/cancelled.

iOS audit at 93c061c7: WorldParticleSimulator.step
still used the pre-fix formula
`systemAge >= startAge && systemAge <= maxAge +
startAge` (startAge as a delay, infinite emitters
with large startAge silent for that long), and
syncEmitters updated specs in place but never
re-anchored systemAge on age-bound changes.

Landed in WorldPbrTerrainAndParticles.swift:
active = maxAge <= 0 || max(startAge, 0) +
systemAge <= maxAge (startAge is elapsed age
already spent; negative clamps to 0; startAge >=
maxAge never emits; live particles still age
out), and syncEmitters resets systemAge only
when a finite emitter's maxAge or startAge
changes, preserving live particles, burst
cadence, and RNG on every in-place update
(LLViewerPartSourceScript::unpackPSS, per
Android). XCTest testParticleStartAge1914
translates Android's rows to the iOS 0.1 s dt
clamp with exact-binary 1/16 s steps.
UNVERIFIED-ON-APPLE (no Xcode here).

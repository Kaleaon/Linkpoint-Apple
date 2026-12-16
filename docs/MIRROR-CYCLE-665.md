# Mirror cycle 665 — iOS leg: flexible-prim update policy

Date: 2026-12-16. Parent: d1b96a70 (cycle 664 iOS).
Disk 50 GB free, below the 55 GB floor — no downloads,
source-only. UNVERIFIED-ON-APPLE (no Xcode on the VM;
CI/Appetize is the proof).

## G-664-1 verdicts

578831ac Appetize 49797998834 final: FAILURE overall,
iphoneos job 153422984079 SUCCESS, simulator
153422984160 + macOS 153422984291 FAILURE with sole
failures the two audit-guard tests
(AccessibleLoadingAuditTests:340,
AccessibleHeadingAuditTests:172) that d1b96a70 fixed,
visionOS 153422984127 known non-blocking XCFramework
failure, publish skipped, CI gate failure. No new layer.
d1b96a70 Appetize 49799635872 still queued/in progress
at leg time (simulator running, macOS/iphoneos/visionOS
queued); its finals are owed on this cycle's successor
(G-665-1) — macOS/simulator past the audit layer is the
proof point.

## Origin: Android b985a099..e3f0b8d6

25 commits: PR #1064/#1065 Android test-race and lint
fixes (no shell surface) plus PR #1057 core d3ba73cb
"Cull, throttle, and pool buffers for CPU flexible prim
deformation" — `SharedFlexiblePrimPolicy` +
`FlexiScratchBuffers`. That policy is the genuine
shell-facing contract: 48 m distance gate, frustum gate
past an 8 m near-camera guard with bend-expanded
bounding radius (0.5 m floor), governor/battery/thermal
step divisors 1/2/3/4, deterministic floor-mod slot
staggering, grow-only scratch buffers.

## Chunk landed (iOS parameters)

Gap at d1b96a70: iOS had the deformer
(`FlexibleParams.deformFace`, cycle 178) but no gate on
whether a prim deforms this frame.

- `Linkpoint/FlexiblePrimUpdatePolicy.swift` — pure
  policy translated to iOS seams: `AdaptiveBudgetTier`
  (cycle 185 governor) for tier, `ThermalHeadroomTier`
  (cycle 509, only `.throttled` steps down) for thermal,
  existing `FrustumCuller` + `SharedSceneCuller`
  near-guard constant reused so cullers cannot drift,
  `CameraVec3` positions, Android numbers/formula
  verbatim, Java floorMod staggering, `FlexiScratchBuffers`
  grow-only pool (render-thread-owned contract).
- `LinkpointTests/FlexiblePrimUpdatePolicyTests.swift` —
  divisor table, battery/thermal precedence, stagger +
  negative floor-mod, radius floor + bend-padding golden
  (20.99424), 48 m gate, frustum gate + near guard,
  scratch grow-only.
- pbxproj registration for both files (C665 ids).

Not claimed: Metal renderer consumer wiring (deform +
vertex upload through the scratch pool) — that is the
renderer follow-up. Nothing calls the policy yet, and
the doc/header say so.

## Catch-up

G-665-1: Appetize finals on d1b96a70/successor
(macOS+simulator past audit layer; iphoneos final).
G-528-1 minimap overlay consumer still queued (needs
compact overlay view first). Xcode/on-device proof owed.

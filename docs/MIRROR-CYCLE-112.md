# Mirror cycle 112 — iOS leg — Killer Frost water prims: R/D/P refraction resolution (contract for the screen-sample pass)

Target: Linkpoint-Android remote main `d7fb4747`
(tree `da2c1c12`, parent `09a2beda`, committed
2026-12-03T20:41:11Z = 14:41:11 CST) — the R/D/P
renderer keys resolve into the refraction plan the
screen-sample pass will consume: mode R (default
SIMPLE, IOR eta 1/1.33), active offset scale a above
/ b below by eye side, depth D (default 1.0 m),
dispersion P (channel scales 1+P/1/1−P). Trunk source
(SHA-verified by recomputing the git blob hash of
the fetched content — the compare
`09a2beda...d7fb4747` is exactly 1 commit, 3 files
+210/−2): core `WaterPrimRefraction.kt` (blob
`a255a7eb…`, 4,769 bytes, +99/−0, new), core
`WaterPrimRender.kt` (blob `90851560…`, 26,174 bytes,
+4/−2), test `WaterPrimRefractionTest.kt` (blob
`88f27b1e…`, 4,056 bytes, +107/−0, new, exactly 10
`@Test` methods). Tests on the trunk:
`WaterPrimRefractionTest` 10/10 (new) + 165 core +
50 material tests + WORLD COMPILE OK. Unverified
until a device/CI run proves it, on the trunk as on
iOS — and no shell has drawn a live refraction leg on
screen yet.

## Push

- Parent (cycle-111 head): `6f08a616` (local HEAD
  `b73136d`, tree `4824cb23`)
- Code: `2eb06239c0628bc853cabba3a2ed765ed388e539` (local `5c0485b15107be596072993e78eb0d2de83f36a5`, tree `310390329fb166145afffb87187d1469959f801d`)
- Record: `8ea8bd11b99aa0a0556959861fb52e6d7bddfbc4` (local `79fafed54d5114548784c05886eb87e4fb608619`, tree `d6406ecdaacc0f8b6d89ab73bd4c9a1bf7e14afa`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/WaterPrimRefraction.swift` (NEW, +148,
  pbxproj `...60226` build / `...60227` ref) — the
  Swift mirror of the trunk `WaterPrimRefraction`:
  `ior` (1.33), `defaultDepthMeters` (1.0),
  `RefractionPlan` (mode, offsetScale, depthMeters,
  dispersion, eta, channelScales), `resolve` (mode
  nil → SIMPLE; p clamped 0–1; offset scale from the
  eye side, clamped 0–3; depth nil → 1.0, clamped
  0.1–50; eta 1/1.33 in IOR mode, nil in SIMPLE;
  channel scales (1+p, 1, 1−p)), and the per-sync
  feed `plan(for:eyeBelowWater:)` from a prim's
  already-resolved params. Pure Swift — no Filament,
  no UIKit.
- `Linkpoint/WaterPrimRender.swift` (+5/−4, net +1) — the
  `WaterPrimResolvedParams` KDoc now records R/D/P/a/b
  as resolved by `WaterPrimRefraction` into the plan
  the screen-sample pass will consume (contract-only —
  water.mat has no consumer for them yet), mirroring
  the trunk's `WaterPrimRender.kt` +4/−2.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`
  (+4) — `WaterPrimRefraction.swift` wired
  (`...60226` build / `...60227` ref; live max now
  `...60227`).
- `docs/R-D-P-REFRACTION-IOS.md` (NEW) — the R/D/P
  parity spec (F112/D112/O112, test vectors R1–R20).
- `docs/WATER-PRIMS-IOS.md` — cycle-112 section
  appended (F112/D112/O112, verification TBD).
- `docs/MIRROR-CYCLE-112.md` (this file) — the cycle
  record.
- `vectors.py` (Apple goal hidden_files, extended in
  place — not a repo file) — R31: target commit pin,
  trunk blob pins, water.mat/underwater.mat
  no-refraction grep, all 10 trunk test vectors
  transliterated + the consumer vectors (identity
  plan, full split, feed, no-consumer scope) +
  source pins, balance scan, pbxproj validation.

## Findings

- F112.1 trunk R/D/P rule pinned from the fetched
  `WaterPrimRefraction.kt` (R default SIMPLE; IOR eta
  1/1.33; a/b 0–3 eye-side; D 0.1–50 default 1.0;
  P 0–1, channel scales (1+P, 1, 1−P); EEP defaults
  a 0.0299 / b 0.2).
- F112.2 scope proven by grep on the trunk blobs at
  d7fb4747: water.mat (blob `d7b21dda…`, 22,874 bytes)
  and underwater.mat (blob `b04a2dce…`, 6,247 bytes —
  the cycle-111 one) contain ZERO "refraction"
  mentions — no consumer for R/D/P/a/b in either
  material today.
- F112.3 trunk `WaterPrimRender.kt` change is
  KDoc-only (+4/−2); the resolved params carry R/D/P
  beside the resolved a/b — exactly the shape iOS
  already has.
- F112.4 iOS already parses R/D/P/a/b
  (`WaterPrim.swift:193–209`, clamps match the trunk)
  and carries them on `ResolvedWaterParams` — wired
  in, not re-parsed.
- F112.5 defaults are no-change defaults: no keys →
  SIMPLE, EEP scales, depth 1.0 m, P 0, eta nil,
  channel scales (1, 1, 1).
- F112.6 the eye side is a caller input; the renderer
  entry already knows whether the eye is inside a
  prim's volume.
- F112.7 P = 1 is the full split (2, 1, 0); P = 0 is
  no split (1, 1, 1); green is always 1.
- F112.8 the trunk test's 10 methods are all
  transliterated (R1–R10); R11–R20 pin the feed, the
  identity plan, the full split, and the
  no-consumer scope.
- F112.9 no base-seed touch (U-67 in flight), no
  WORK-QUEUE claim; s287 honoured (PR #6 never
  fetched); disk 53 GB, BELOW the 55 GB floor — no
  downloads, trunk blobs via the GitHub API only
  (already reported once — do not re-report).

## Verification

- Vectors: tree `1548 passed, 0 failed, 1 pending`
  (vectors.py R31, run before the push); `--landed`
  TBD after the push.
- Swift brace/paren balance: clean on every file
  touched (vectors.py R31T balance + R3 balanceAll).
- pbxproj referential validation: passed (R4, live
  max `...60227`).
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 112 close (coordinator's).
- O112.1–O112.6 (carried); O111.1–O111.6; O110.1–
  O110.5; O105.1–O105.6; O104.1–O104.5; O97.1–O97.6;
  O96.1–O96.6; O95.1–O95.6; O92.2–O92.4;
  O87-4…O87-7; O90.1–O90.6; BF-89-1 + BF-87-1/2 +
  BF-85-1; O-SD-1/O-SD-2; O-MS-1/O-MS-2.
- First Xcode build + Simulator/device leg.
- macOS cycle-88 record `c40ef47` still stranded
  locally (branch `stranded-c88-record`), recovery
  conditional on Joe's go-ahead.
- U-67 IN PROGRESS (base-seed, NOT landed).

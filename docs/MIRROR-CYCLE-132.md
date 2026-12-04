# Mirror cycle 132 — iOS record: tone-mapping / refraction-pass post-processing fix

Target: Linkpoint-Android trunk commit `6d1e7a7f`
("fix(water): disable post-processing on the refraction pass",
parent `e5839404`, tree `2c6867fd`, committed 2026-12-04T11:59:21Z).
The refraction View ran Filament defaults (post ON, ACES_LEGACY)
while the main View runs post OFF (LINEAR), so the sampled scene
carried a single misplaced ACES_LEGACY grade (+ FXAA on the
half-res target). The fix disables post-processing on the
refraction pass.

## Landing

- Code: remote `25ffa5cddd5e004ff965cb6c6e961b90b059772a`
  (local twin `42ef4ccaaff3779f5c4ede278518a93c86ff65e3`,
  tree `12ce8794d311df9a84e2bd57e48954107c1a1ff7` == local tree,
  parent `6fb78923` re-read fresh immediately before pushing,
  remote tree verified == local parent tree — gate passed in a
  separate step, no push race; ref PATCHed, no 422).
  3 files: `Linkpoint/RefractionPass.swift` (the
  `RefractionPassEngine.setPostProcessingEnabled` seam + the
  `false` call in `init`), `README.md` (cycle-132 paragraph),
  `docs/TONE-MAPPING-REFRACTION-IOS.md` (parity spec, F132.1–F132.7).
  The mono pass and both stereo eye passes inherit the pin
  (`StereoRefractionPasses` builds one `RefractionPass` per eye
  on the same engine). No new Swift file, no pbxproj change.
- Record: this file, remote `37cf337c78825aaff3a7af8347d22e28e989effc`
  (local twin `7d01c7664c6a774119612adbbf393f7fd60da092`,
  tree `57bf188c6710c594158c128ecdf998d85d58dc4b` == local tree,
  parent `25ffa5cd`).
- Vectors: `cycle133-ios-tone-mapping-vectors.py` (R43)
  tree-mode **30 passed / 0 failed / 0 pending** (trunk blobs
  re-verified by recomputation, Swift seam + order + stereo
  inheritance, README + parity doc, balance, tree discipline,
  OpenSim HTTP 404). R43 `--landed`: **35 passed / 0 failed /
  0 pending** (remote head + tree + record doc verified).

## Verification

- Trunk blobs SHA-verified by recomputation on every run:
  RefractionPass.kt `ad9a4c7a…`, WaterRefractionMaterialTest.kt
  `46c707e4…`, water.mat `61320cc5…` (full SHAs in the vectors
  script).
- No Xcode compile on this VM — Apple proof pending; no live
  leg claimed (no Filament world view on iOS yet; the pass
  shape travels through `RefractionPassEngine` closures the
  Filament-on-Metal view fills in when it lands).
- The cycle-132 iOS leg's staged work was landed unchanged
  (code + doc as staged, timed out before verification/push);
  the vectors script is this leg's (the staged leg left none).

## Still open

- O-TM-1 first Xcode build (the `setPostProcessingEnabled`
  closure spelling against the real Filament Metal view).
- O-TM-2 live refraction leg once the world view exists
  (O117.6: render the pass live).
- O-TM-3 the `--landed` fill — CLOSED by the fill commit (this
  record's follow-up; R43 `--landed` 35/0/0).

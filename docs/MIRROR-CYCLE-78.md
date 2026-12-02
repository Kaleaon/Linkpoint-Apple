# Mirror cycle 78 — iOS leg record (PR #17 world HUD accessibility + input focus)

Target: Linkpoint-Android remote main `8c719052`
(full `8c719052f149677711630e220100df564eb7bd59`,
2026-12-02T22:05:34Z = 16:05:34 CST; parents `3b4b525a` +
`06b3d3e9`, tree `7fb6c65f9733f61c5c3a12bb5ad592c03d9c6102` —
"fix(a11y,input): add accessible WorldSurfaceView,
single-pointer HUD/world controls, and viewport-scoped key
handling", Merge PR #17). Branch commit
`06b3d3e9032bb99af829a000a48a6d91159e1581`.

## Recovery

The cycle-78 iOS leg was interrupted mid-piece (no final
report). Its work stood stranded locally in
`~/workspace/linkpoint-apple` (local HEAD `9f8f2f6`): ONE
untracked file, `Linkpoint/WorldInput.swift` (36,133 bytes,
mtime 16:42 CST). Assessment (F78.9): COMPLETE — the full
input model + controller, verified against merge blob
`1d19549a` line for line. Landed unchanged; this leg
finished the piece around it (accessible surface, focus
controller + pointer split, settings pane + rebind capture,
bridge wiring, pbxproj entries, docs). The cycle-77
payment modal was NOT re-pushed (already on remote at
`3d2b47a0`). The pre-existing staged pieces
(`PhotoTools` / `Poser` / `PHOTO-STUDIO-IOS.md` /
`MIRROR-CYCLE-53.md`) were left untracked exactly as they
were.

## What landed

- `Linkpoint/WorldInput.swift` (recovered, 876 lines) —
  `WorldAction` (24) + `WorldKey` + `WorldGamepadButton` +
  `WorldKeyChord` + `WorldInputConfig` (trunk defaults
  verbatim) + `WorldInputController` (four gates, capture,
  axes, sticks/triggers). `viewportFocused` defaults FALSE
  (D78.7 / trap T7).
- `Linkpoint/WorldAccessibility.swift` (NEW) — virtual
  nodes, collision-free ids (`2^60`/`2^61`), 750 ms cache,
  HUD + scene node builders (48 pt single floor), HUD
  layout limits, activation contract, `WorldSurfaceView:
  UIView` (host element + virtual button children,
  tap 24 pt / 500 ms with VoiceOver duration waiver,
  second finger feeds pinch only).
- `Linkpoint/WorldInputFocus.swift` (NEW) — step constants
  (350 ms / 0.28 rad / 1.4 m), pointer split + capture,
  `UIKeyCommand` spec builder (traversal chord refused),
  `WorldInputFocusController` (flags forwarded into the
  input controller, Escape releases capture).
- `Linkpoint/WorldInputSettings.swift` (NEW) — per-account
  store (`world-input-settings.txt`), rebind capture
  coordinator, Controls pane (toggles, sliders, rebind
  rows, capture sheet with Bind Esc / Bind Tab, conflict
  Overwrite/Cancel).
- `Linkpoint/SessionBridge.swift` — `worldInputController`
  (shared instance), `worldInputAccount`,
  `loadWorldInputSettings()` / `applyWorldInputConfig(_:)`
  (persist-first), login/logout hooks,
  `touchObject(localId:face:uv:st:)` (S6 fallback surface).
- `Linkpoint/LinkpointApp.swift` — "Controls" button +
  sheet in `ConnectedView`.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — ids
  `...6014D`–`...60154` (4 files). Live max before the leg:
  `...6014C`. Tree: 92 → 96 Swift files.
- `docs/WORLD-HUD-A11Y-IOS.md` (NEW) — parity spec
  (findings F78.1–F78.19, base follow-up F78-B1, open
  items O78.1–O78.7).
- `docs/MIRROR-CYCLE-78.md` (this file).

## Verification

- All seven merge blobs re-fetched at the merge and
  SHA-verified by recomputation (R2): `WorldInput.kt`
  `1d19549a`, `ControlsSettingsScreen.kt` `94ebc2f4`,
  `WorldScreen.kt` `e1eb176c`, `HudRenderer.kt` `447d8905`,
  `WorldRenderer.kt` `a1ccf7cd`, `WorldSurfaceView.kt`
  `b5bdfc4d`, `WorldInputTest.kt` `60db5de9`.
- Cycle-78 iOS vectors (`vectors.py`, fixed name,
  rewritten in place for this cycle): R1 Python mirrors
  of the Swift semantics (virtual-id distinctness, label
  rules, hit-priority, cache TTL, tap rule, key gates,
  serialize/parse round-trip, axis shaping, step
  constants, command-spec builder); R2 blob SHAs; R3
  Swift balance scan over all 96 files; R4 pbxproj /
  tree / git-status checks; R5 OpenSim HTTP 404; R6
  remote tree holds the landed files. Result (tree mode,
  before push): **106/0/0 ALL PASS**. Result (--landed,
  after the record push): **114 passed, 2 failed** — R5
  OpenSim flap (service inactive at record-push time,
  ~17:57 CST; it had answered 404 at the tree-mode run
  ~17:45 CST — F78.21) and R6.recordNamesHead (the
  record could not yet name the record remote sha —
  filled by the follow-up commit below; the check was
  replaced with recordNamesCode/recordNamesRecord).
  Final --landed run after the follow-up: (see STATE.md).
- No Xcode compile — Apple proof pending. No live leg.
  Disk 53 GB free (BELOW the 55 GB floor; source-only,
  no downloads; already reported once — do not
  re-report).

## Shas

- Code commit (local): `4b65a87db41e3f65e4356ca992c45b8e6a29a5c1`
  (tree `6a9b18d0d96965138f1882d708c2925b8bf43958`)
- Code commit (remote): `03c16f528dd6406cfc0d81a99c05a060acca23b9`
  (tree `6a9b18d0d96965138f1882d708c2925b8bf43958` — matches
  the local tree exactly; parent `3d2b47a0`, verified by
  independent gh.py readback)
- Record commit (local): `f33fe6b07d095219b367d6891df3595cf43c29bc`
  (tree `3b27a34702b5067d7fe7bea5dab359a145ac56ca`)
- Record commit (remote): `0dd2a68674b7b452e5d6c62ded2369a52a07f169`
  (tree `3b27a34702b5067d7fe7bea5dab359a145ac56ca` — matches
  the local tree exactly; parent `03c16f52`, verified by
  independent gh.py readback)
- Follow-up commit (remote): (this commit — fills the
  record remote sha + the --landed result above; verified
  by readback — see Apple STATE.md for the sha)
- Parent (remote head at push): `3d2b47a0`
  (tree `6f1f2f22`, verified == local parent tree
  immediately before pushing)

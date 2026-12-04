# Mirror cycle 138 — O7-a slice 1 (iOS)

Target: linkpoint-pc remote main
`be19cf5b2f59a6ac32b029e919967e5f5f8ae925` (tree `ac5a4e02`,
parent `e044a8413030c150ffdeea85f3360728a9aa2185`),
"Modernization pass 2: O7-a slice 1 (TOGGLE_HUD rename + alias,
atomic layout save, saved viewport), chat modernisation
(@mentions, group snooze, torn-off IM), inventory favourites +
filter tabs, minimap range rings + camera wedge, adaptive quality
(DeltaFPS), whole-UI font scaling, O4 panel migrations + PANELS
launcher" (+1169/−40, 13 files). The pc commit is a 7-feature
bundle — this cycle mirrors ONLY the O7-a slice 1 named first.
Full iOS disposition in `docs/O7A-SLICE-1-IOS.md`.

## What landed (code commit)

- `Linkpoint/WorldInput.swift` — `WorldAction.toggleZenHud`
  renamed to `toggleHud = "TOGGLE_HUD"` (label, category,
  default Ctrl+Alt+H chord, default gamepad SELECT, both
  `GamepadPreset` tables, short label `"Hide HUD"` — bindings
  unchanged); new `WorldInputConfig.resolveWorldAction` maps the
  old `TOGGLE_ZEN_HUD` config-file name to `.toggleHud` for both
  `k.` and `g.` parse lines, so old files keep binding;
  serialisation writes the new name.
- `Linkpoint/LayoutModel.swift` — `toProperties` writes
  `layout.viewportWidthDp` / `layout.viewportHeightDp` from
  `state.viewport` (additive keys, schema stays v1).
- `Linkpoint/DockedSessionWindow.swift` — `loadLayoutState`
  loads against the saved viewport when both keys are present
  and positive, else the live viewport (fail-open); `saveLayoutState`
  reads the dictionary back after the set and returns false unless
  the stored dictionary is exactly what was written.
- `docs/O7A-SLICE-1-IOS.md` (new) — parity spec with pc
  file:line pins, the iOS translations, and the explicit
  "desktop maximise/resize has NO iOS equivalent" statement.
- `docs/GAMEPAD-VISUALIZER-IOS.md` — `Select=TOGGLE_HUD`
  (renamed from `TOGGLE_ZEN_HUD`, old name stays a parse alias).

## What did NOT land (recorded, not faked)

- The other six bundle slices (chat modernisation, inventory
  favourites, minimap, adaptive quality, font scaling, O4 panels
  + PANELS launcher) — queued for later cycles, not folded in.
- Atomic layout save, file store: no code — VERIFIED-ALREADY
  (`AppearanceStore.save` writes `appearance.txt` with
  `atomically: true`, temp file + rename).
- Quit-in-Zen round-trip (V-O7-12): no code — VERIFIED-ALREADY
  (`layout.zen` already round-trips through `toProperties` /
  `fromPropertiesOrDefaults`).
- Desktop maximise / resize: NO iOS equivalent — single-window
  phone/tablet form factor; the translation is orientation +
  split-view / Stage Manager size changes arriving as viewport
  updates (`updateViewport`), not a window-geometry record.
- No base write (U-67 in flight; Windows-loop Session 2 flag
  blocks base-seed ops). No macOS code (separate repo + separate
  subagent). `BugReportsView`'s Vercel transport line untouched
  (flagged stale per Joe's Dec 4 email-transport order).

## Shas

- Code commit: local `f5bec603b62c65f26f66d9b3bee4bbc439079f4c` /
  remote `81aae83155572d8f47a9ae0dc6fb740b45004f37`, tree
  `5873ab7673c313f79a00f6b5a12533ae80d6502a`
- Record commit (this doc): local
  `a3e31855d57f6083f73093aad44fb193e17b6663` / remote
  `302e746aba5a56f4778d8e9abbf91ab7c74b38fe`, tree
  `e9c85fba0c5d864eb389a1455a91fb43c47c02fa`
- Follow-up commit (fill shas + R47 --landed): TBD (local TBD,
  remote TBD, tree TBD)
- Parent: local `82d3265adef845afee53d0b61d25780fd4d95de3` /
  remote `17ca93bc58f811afb0a7bfb93444ed6d185d0507` (tree `4a2707e0`)

## Verification

- Slice diff read from the pc local twin `c257520` (tree
  `ac5a4e02` == remote target tree); target commit verified by
  independent `gh_commit.py` readback (parent, tree, 13 files,
  +1169/−40).
- R47 targeted tree-mode: **61/0/0** (`run_r47_pr138` +
  `run_r47_tree` in the fixed `vectors.py` — pc target pins,
  trunk-rule pins from hash-verified fetched blobs, Swift pins,
  balance checks, pure mirrors of the alias / saved-viewport /
  read-back / zen values).
- Proper Swift balance scanner: no errors on all three touched
  files (`WorldInput.swift`, `LayoutModel.swift`,
  `DockedSessionWindow.swift`); scanner sanity confirmed
  (catches imbalance).
- pbxproj: no new files — no pbxproj change; the three touched
  files' refs verified present, no `O7A` ref.
- OpenSim leg: grid answering HTTP 404 on `http://127.0.0.1:9000/`.
- Disk: 64 GB free — above the 55 GB floor (source-only, no
  downloads).
- No Xcode compile on this VM — Apple proof pending (O-SL-1).
- Live input path pending (O-U74-IOS-3): the `UIKeyCommand`
  install and the `GCController` adapter that make the renamed
  toggle fire from a real keyboard / gamepad. Model + specs are
  correct; the live path is a follow-up, not this cycle.

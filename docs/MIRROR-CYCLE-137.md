# Mirror cycle 137 — O3 login + G-D1 diagnostics (iOS)

Target: linkpoint-pc remote main
`e044a8413030c150ffdeea85f3360728a9aa2185` (tree `99423948`,
parent `5f6bfc83`), "Modernization 2026-12-04: docked window
default + maximised + live resize (O2 complete), O3 login (pack
geometry, LOGIN 4010 title, saved profiles, Aditi/Kitely chips,
fullscreen-capable), Diagnostics header dialog (G-D1)"
(+527/−38, 4 files). Full iOS disposition in
`docs/O3-LOGIN-DIAGNOSTICS-IOS.md`.

## What landed (code commit)

- `Linkpoint/LoginProfile.swift` (new) — `LoginProfile`
  (name + grid + start, never a password) +
  `LoginProfileStore` (UserDefaults JSON, fail-open load, 64
  cap) + `upsertLoginProfile` / `removeLoginProfile` + the
  `LOGIN · 4010` title + the 480pt column cap. Wired in the
  pbxproj as `...60257` ref / `...60258` build.
- `Linkpoint/DiagnosticsSummary.swift` (new) — pure
  `diagnosticsSummaryLines` (live values only, honest NOT
  CONNECTED SimStats line) + `DiagnosticsSummaryView`. Wired
  in the pbxproj as `...60259` ref / `...60260` build.
- `Linkpoint/LoginView.swift` — saved-profile picker + Save /
  Remove above the avatar-name row, LOGIN · 4010 caption,
  480pt column cap.
- `Linkpoint/LinkpointApp.swift` — Diagnostics button + sheet
  in ConnectedView.
- `docs/O3-LOGIN-DIAGNOSTICS-IOS.md` (new) — per-part
  disposition (O2 N/A, O3 pack geometry translated, grid chips
  verified-already, base follow-ups).
- `README.md` — Cycle 137 entry at the top of Mirror status.

## What did NOT land (recorded, not faked)

- O2 docked window (maximised + live resize): N/A on iOS
  single-window — no desktop window exists to maximise; the
  in-window docked panels (cycle 125) are untouched.
- Aditi/Kitely grid chips: no code — verified-already
  (`SessionBridge.grids` has carried all four since an earlier
  cycle).
- O3 pack geometry: translated through the theme layout pack,
  not copied from the PC geometry record.
- No base write (U-67 in flight; read-only reference only).
  No macOS code (separate repo + separate subagent).

## Shas

- Code commit: local `d42a701093004f91b5244c4561507935f3ae5474` /
  remote `af189f94ece8dac76ed1ab5c20d0a03274d25221`, tree
  `a54be8b486c25aff49d2596dad03988c3dfa24dc`
- Record commit (this doc): local
  `e205dc355d19e50d2f22ad6a8357a8a2452b0a1d` / remote
  `53ba5a56836c9cfbcbc282f5c25cefab989aabdd`, tree
  `ebc1d0e9c1c1b758d57678757141e5740b8c11a9`
- Follow-up commit (fill shas + R46 --landed): TBD (local TBD,
  remote TBD, tree TBD)
- Parent: local `76ee2bd` / remote `761c3038` (tree `cacc583e`)

## Verification

- R46 tree-mode: 58/0/0 (targeted run, this session — see STATE.md
  cycle-137 entry for the count)
- R46 --landed: 12/0/0 (record-tree verification this session —
  remote record tree `ebc1d0e9` holds all 8 leg files with matching
  blob SHAs; code/record chain verified. Full R46L run against the
  follow-up tree follows after this push.)
- No Xcode compile — Apple proof pending. OpenSim leg re-verified
  (service active, grid answering HTTP 404). Disk 66 GB free (above
  the 55 GB floor).

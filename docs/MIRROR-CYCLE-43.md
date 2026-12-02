# Mirror cycle 43 — iOS leg: U-74 Accessibility pack

## §0 — Result

**LANDED** on Kaleaon/Linkpoint-Apple main (remote commit —
see §4). The SwiftUI Settings ACCESSIBILITY section in iOS
parameters: text size, colourblind preset, reduce motion,
input remap editor, comfort FOV, honest-unavailable live
captions, informational screen reader, disabled high
contrast. Spec mirror — no U-74 base half exists, so no
session push in v1.

## §1 — What landed

- `Linkpoint/AccessibilitySettings.swift` (new) — the
  five-field v1 value + format + fail-safe parse, the
  Okabe-Ito cue resolver (one mapping for all three
  presets), the `linkpointTextScale` environment key, the
  reduce-motion transition helper, the per-account file
  store (`linkpoint/accessibility/<grid>_<name>/
  accessibility-settings.txt`).
- `Linkpoint/AccessibilityRemap.swift` (new) — the
  13-row Avatar-mode keyboard table (exact
  `GameControlAction` labels, WASD + QE fixture, 7
  Unbound), the hold↔toggle latch, the JSON mappings
  store (`linkpoint/input/<grid>_<name>/
  input-mappings.json`, diffs only).
- `Linkpoint/AccessibilitySettingsView.swift` (new) — the
  sheet + the remap editor (conflict banner with
  Replace, Apply blocked while a conflict stands).
- `Linkpoint/SessionBridge.swift` — `accessibilitySettings`
  + `remapTable` published state, `accessibilityAccount`
  + `pendingPreLoginAccessibility`, pre-login + login
  load, `applyAccessibilitySettings` /
  `applyRemapTable` / `applyComfortFovStandard`.
- `Linkpoint/LinkpointApp.swift` — Accessibility button
  + sheet + the root `linkpointTextScale` environment.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — the
  three new files (ids `…00DD`–`…00E2`).
- `docs/ACCESSIBILITY-IOS.md` — the parity spec
  (D-A11Y-1…D-A11Y-10, O-U74-IOS-1…O-U74-IOS-5).
- `hidden_files/test-vectors/
  cycle43-ios-accessibility-vectors.py` — 86 checks,
  all green (see §3).

## §2 — Decisions (iOS reading of U-74)

D-A11Y-1 text size System/Large/Extra Large (1.0/1.25/
1.50×, the Windows multipliers — a setting saved here
reads back identically on every shell). D-A11Y-2 one
Okabe-Ito cue mapping for all three presets; no M2 cue
host exists on iOS yet, so the preset is stored and the
resolver is tested. D-A11Y-3 high contrast DISABLED
(no Ktheme variant minted). D-A11Y-4 reduce motion
LIVE (UI half; fresh install from the iOS system
setting; E-3 light fade NOT gated). D-A11Y-5 captions
honest-unavailable, never a toggle (no audio callback
in the core). D-A11Y-6 screen reader informational
(VoiceOver + U-60 text client). D-A11Y-7 comfort FOV
Standard only (60°); Narrow not offered until the
camera-preset range pins it. D-A11Y-8 remap editor =
table + hold↔toggle + conflict banner; rebind capture
waits on the GameController/UIKeyCommand input path;
sprint has no `GameControlAction` label (not a row);
"Toggle sit" is the 13th row (sit/stand verb).
D-A11Y-9 per-account persistence (v1 text + separate
JSON mappings file). D-A11Y-10 no session push in v1
(no base half; the C-ABI names are PROPOSED-ONLY).

## §3 — Verification

- `cycle43-ios-accessibility-vectors.py`: **86/86
  green** — T14 format round-trip + fail-safe parse
  (10), T2/T3 multipliers (4), T5 cue mapping (9),
  T7/T8 remap defaults/conflicts/latch (14), T10/T11
  Director factor 0.1052 + 0 gate + replay ungated
  (4), T1 fresh-install defaults (2), source checks
  S1–S25 (25), pbxproj P1–P6 (12), brace balance B1
  (5), OpenSim leg O1 (HTTP 404 = grid listening).
- Neighbour re-run: cycle-42 mainscope vectors —
  see §4 (re-run after the SessionBridge edit; the
  scope line must still resolve).
- **No Xcode compile here — Apple proof pending.**
  No live-socket tests. No live leg — Joe-gated
  (T8 toggle proof on device, T4 largest-size fr/ja
  layout pass, Director smoothing gate once the base
  half lands).

## §4 — Push record

- Remote head before push: e6a9964f8c6fa5623141c6865fb441cc3ff84b4b
  (re-read fresh immediately before pushing; the Apple loop's
  APPETIZE.md green-run record — adopted locally first as sync
  commit 576a311 so the push could not revert it).
- Pushed commit: 68e8487fbe514c0b8eec34e41114d7e383df75d3
  (recreated via api_push_generic.py; local leg commit 9867c07,
  parent 576a311; ref PATCHed, no 422).
- Tree verification: remote tree c173a3bc5b83f77067971576947b6b61b1b89c25
  == local tree c173a3bc5b83f77067971576947b6b61b1b89c25 (API readback;
  8 files, all present; APPETIZE.md blob 62f5d418 intact — the
  loop's commit was not reverted). Parent on remote: e6a9964f.

## §5 — Open items (carried)

O-U74-IOS-1 app-wide text-scale rendering (K19 token
pass); O-U74-IOS-2 cue hosts as they land;
O-U74-IOS-3 GameController/UIKeyCommand input path +
capture + latch end-to-end proof, first device;
O-U74-IOS-4 sprint toggle needs a core label
decision; O-U74-IOS-5 key-name validation table is
the input path's job. Plus the standing Apple
catch-up: O-MS-1/O-MS-2, ShellScopeKt spelling
unconfirmed, O-E7-1 first Xcode build, O-E7-2
Filament Metal shadow-map application, O-SD-1/O-SD-2,
live dialog leg Joe-gated.

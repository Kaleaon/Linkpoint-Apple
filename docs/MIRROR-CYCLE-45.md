# Mirror cycle 45 — E-5 glow/bloom: iOS leg

> LANDED by Apple loop session 408 (2026-12-01 ~21:10 CST). The
> cycle-45 iOS leg staged this piece while session 406 landed the
> cycle-44 U-79 piece; mirror cycle 46 aligned the persistence to
> global-as-interim and recorded the landing gate. The §7
> divergence decision is recorded below (ALIGN TO GLOBAL AS
> INTERIM) — the landing session did not re-open it.

## Target

E-5 glow/bloom (design §6): the Filament post-processing route is
DECIDED — Filament 1.81's built-in bloom (`View.setBloomOptions`,
`Options.h:271–383`), NOT a custom extract/blur/combine chain.
Authority is design §6 as written by session 256 (pinned official
viewer cf58687 + Filament 1.81 `BloomOptions`, raw read 19:36 CST).
The Android trunk (`core/scene/Glow.kt`) is the reference only —
session 256 timed out during verification, its tree is dirty, and
its `GlowTest` (17 tests) is UNVERIFIED: never cited as passing.

## What landed

- `Linkpoint/Glow.swift` — the 12 `RenderGlow*` viewer defaults,
  the pure resolvers (`glowBufferResolution`, `glowBlurPassCount`,
  `glowBlurDelta`, `glowExtractLuminance/Warmth/Alpha`,
  `resolveGlowBloom`), the Filament bloom-options mapping, and
  `GlowPreferences` (global persistence, interim — one fixed
  `linkpoint.glowOn` key, aligned in mirror cycle 46). Pure Swift /
  Foundation — no base import, no renderer consumption yet.
- `Linkpoint/GlowSettingsView.swift` — Settings → Graphics →
  Glow / bloom toggle (sheet from the connected view). The ONLY
  glow control: the other eleven settings stay fixed at viewer
  defaults (no width knob, no noise path, no minLuminance control).
- `docs/GLOW-BLOOM-IOS.md` — parity spec: viewer chain pins, the
  twelve defaults, the full Android surface table with file:line
  pins, the Filament mapping, the honest mismatch, iOS parameters,
  the flagged divergence (§7), test vectors V1–V12.
- `Linkpoint/SessionBridge.swift` — Glow section: published
  `glowOn` + `glowBloomOptions` + `glowPostProcessingEnabled`,
  `appliedGlowBloom` hysteresis, `syncGlow()` (the trunk's
  `WorldRenderer.syncGlow`, applied-options-gated, ~1/s
  environment cadence), `setGlowOn(_:)` (tap writes the global
  key at once), global `GlowPreferences` load on login success,
  live bindings dropped (stored value kept) on logout.
- `Linkpoint/LinkpointApp.swift` — "Glow / bloom" button + sheet
  (`GlowSettingsView`, same pattern as LOD / Shadow detail).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — the two new
  files (ids `...600E9`–`...600EC`, max re-verified live at
  landing: `...600E8` before, `...600EC` after).
- `README.md` — E-5 status line.

## iOS parameters honoured

Touch-only SwiftUI Toggle (44 pt target); single-window
phone/tablet form factor; safe areas via `NavigationStack`; sheet
from the connected view (no unified Settings screen yet); global
persistence (interim, O-LOD-UI-4 open — see below); bridge holds published
`glowOn` + resolved `GlowBloomOptions` + the post-processing gate,
re-applied only when the options change (the trunk's
`appliedGlowBloom` hysteresis). No macOS code — iOS only.

## Verification

- `python3 hidden_files/test-vectors/cycle45-ios-glow-vectors.py`
  — 12 vector groups, 60 individual checks (V1–V12), plus balance
  + pin + pbxproj checks: staged run 111 passed / 0 failed / 4
  pending at staging (the 4 pendings are the expected staged-mode
  items: bridge/app/pbxproj/first-Xcode-build); re-run after the
  cycle-46 global alignment: **116 passed / 0 failed / 4 pending**
  (the +5 is the global-signature checks: fixed `linkpoint.glowOn`
  key, `load()`/`save(_:)`/`clear()` with no grid/name parameters,
  scope UNDECIDED O-LOD-UI-4, no `glowAccount` declaration).
  `--landed` run at landing: **127 passed / 0 failed / 0 pending**
  (first run 123/127 — four harness pins still expected the
  staged pbxproj state; fixed in-session by mode-gating them,
  sources right).
- Neighbours re-run at landing: cycle-40 iOS E-7 + cycle-37 iOS —
  both fail ONLY the stale "62 Swift files" count pin (now 70 ==
  70, pbxproj and tree agree: 62 + 3 cycle-43 U-74 files + 3
  cycle-44 minimap files + 2 cycle-45 glow files); no drift.
- Both new Swift files brace/paren/bracket-balanced by the
  proper scanner (strings with interpolation + comments handled).
- Base pins re-read live at local base-seed HEAD `9ab9dd4`
  (read-only): no Glow model in base commonMain; the only glow in
  base is the per-face TE attribute (`TextureEntry.glow`).
- OpenSim liveness probe: HTTP 404 on `http://127.0.0.1:9000/` (grid
  listening). No login attempted.
- Disk 52 GB — BELOW the 55 GB floor; no downloads, source-only.

## Landing session notes (session 408)

- **Execution-risk flag CLEARED, not overridden.** Session 407
  deferred this landing on a platform security notice attached
  to a git fetch/log/grep exec. This session's first repo git
  commands (fetch, rev-parse, merge attempt, reset, status —
  five invocations) returned with NO notice attached, so the
  landing gate's "flag clearing" branch is satisfied and the
  landing proceeded. No Joe go-ahead was received; the gate as
  written (LANDING-NOTES.md) names flag clearing as sufficient.
  If the notice recurs on a later session, that session defers
  again and reports it — the flag is not assumed gone for good.
  The local tree was synced first: `git merge --ff-only` failed
  (diverging branches — local `8d40336` is the recreated twin
  of remote `64c2dbe7`, same tree `012be5cf`); `git reset --hard
  origin/main` moved local main to `64c2dbe7` after verifying
  every local commit has a remote twin with the identical tree
  (code `62c5509`/`a0ea2f3f` tree `6a4f88c4`, record
  `8d40336`/`64c2dbe7` tree `012be5cf`) — no content lost.
- **F46.1 (macOS compile defect) does NOT apply to iOS.**
  Mirror cycle 46 found macOS `Glow.swift` calling
  `.clamped(to:)` at 5 sites with no definition. The iOS
  `Glow.swift` calls no `.clamped(to:)` anywhere — it clamps
  with `min`/`max` throughout — verified by grep over the
  landed tree. No fix owed on iOS.
- **LANDING-NOTES correction:** step 2's `glowPreferences`
  initializer was written `= .glowDefault`, but the staged
  `Glow.swift` spells the default `.default` (`static let
  default`; `glowDefault` is the file-level `Bool`). Landed
  with `= .default`.
- **Harness fix (same class as F406.4):** the vectors script's
  four pbxproj checks pinned the staged state (max `...600E8`,
  Glow files absent, ids free) with no `--landed` branch; they
  are now mode-gated (landed: max `...600EC`, files present,
  ids used).

## Divergence flagged

The cycle-45 brief says the toggle is persisted PER ACCOUNT; the
Android trunk persists it GLOBALLY (`Prefs.glowOn`) and the
viewer's `RenderGlow` is viewer-wide. This leg follows the brief
(per-account `GlowPreferences`). Landing decision (Apple loop
session 407, revised ~20:40 CST after the cycle-45 close — the
~20:38 keep-per-account call is SUPERSEDED): **ALIGN TO GLOBAL AS
INTERIM** — a single fixed `linkpoint.glowOn` key, dropping the
grid/name parameters from `GlowPreferences` load/save/clear and
the `glowAccount` binding in the bridge, with the scope question
explicitly left UNDECIDED (O-LOD-UI-4), exactly as macOS
(`linkpoint.glowSettings`) and Windows (single `glowOn` property
in the shell settings file) landed it. Verified by API blob reads:
macOS + Windows both cite O-LOD-UI-4 and went global as the
interim; Linux landed no persistence in cycle 45; the trunk stays
global but unverified. iOS per-account would be the sole outlier,
and the coordinator's cycle-45 close tasks the landing session
with aligning it. The interim convention does NOT decide the scope
question — it stays Joe's. The switch is IMPLEMENTED in the staged
files by mirror cycle 46 (global `GlowPreferences`, global bridge
patch notes in `LANDING-NOTES.md` steps 2(a)–2(e), vectors updated
for the global signatures); the landing session applied the staged
global signatures as written and ran `--landed` — it did not
re-open the question.

No other divergence from the trunk was found.

## What landed (shas)

- Code commit: remote `d54079d47ed3d636a5e90c34e98fc60806923546`
  (local `02ebf465bb9577d0b14fb561d6e6ab76bb1a4a81`;
  parent = remote head `64c2dbe7fe67289b093dfb4020e6b2854b762c3f`,
  re-read fresh immediately before pushing; remote head tree
  `012be5cfa472110fad6c14319568bedc592bbc1b` == local parent tree).
  Post-push independent `gh_commit.py` readback: parent
  `64c2dbe7`, tree `a7ccacd259112fa39e3974f28f69d35936b183e5`
  == local tree, exactly the 7 files.
- Record commit: this file's own commit (Apple loop session 408;
  Apple STATE.md entry + tracking entry on goal_a00b6e7ea298).

## Pending — Apple proof

No Xcode compile here: the framework module name, the
`BloomOptions` application in the Metal world view (no world view
exists yet — no bloom is rendered until it lands), the XCFramework
not built, no Simulator/device run, no on-screen bloom look.
Renderer remainder: the Metal world view applying the published
`glowBloomOptions` + post-processing gate (+ `ToneMapping.LINEAR`),
and the `uGlow` additive in the Filament materials. Still open
from design §6: the emissive-alpha vertex attribute + `PASS_GLOW`
registration, the exact `TYPE_EMISSIVE`-alpha → image-alpha formula
(unpinned at cf58687), on-device tuning of the 1.0 threshold.

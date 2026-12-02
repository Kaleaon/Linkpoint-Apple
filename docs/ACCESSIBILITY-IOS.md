# U-74 Accessibility pack — iOS (mirror cycle 43)

## §0 — Status

**LANDED** on Kaleaon/Linkpoint-Apple main (remote — see
`docs/MIRROR-CYCLE-43.md` for the commit): the SwiftUI Settings
ACCESSIBILITY section + the input remap editor + the
colourblind cue resolver + the per-account v1 persistence,
in iOS parameters. Spec mirror — no U-74 base half exists
(no queue item, only a base-claim pre-stage), so there is
no session push in v1 (D-A11Y-10).

Sources (read-only): design §14 U-74; Apple session 347
survey (`hidden_files/test-vectors/session347-u74-survey.md`,
F347.1–F347.11, T1–T7, O347.1–O347.7); Windows reference
spec (`u74-accessibility-spec.md`, 936 lines) + base/C-ABI
claim pre-stages (Windows goal hidden_files). Base
`GameControl.kt` (read-only) for the action labels and the
WASD + QE fixture.

## §1 — The ACCESSIBILITY sheet

One sheet (`AccessibilitySettingsView`), reached from the
connected view's Accessibility button and the login
screen's Accessibility button — the same sheet pattern as
Language / Privacy / Camera / Text Mode (no unified
Settings screen exists yet, session 361 F361.10).
Staged behind the section's own APPLY button (the D-LANG-3
pattern — write-then-update; a failed write stops before
the in-memory value changes).

| Row | Control | State in v1 |
|---|---|---|
| Text size | Picker: System / Large / Extra Large | LIVE as editor (D-A11Y-1) |
| Colourblind preset | Picker: Off / Protanopia / Deuteranopia / Tritanopia | LIVE as editor (D-A11Y-2) |
| High contrast | Toggle, disabled | DISABLED — "High-contrast theme arrives with the Ktheme mint." No file written (D-A11Y-3) |
| Reduce motion | Toggle, default from system | LIVE, UI half (D-A11Y-4) |
| Input remapping | Navigation row → remap editor | Table + hold↔toggle LIVE; rebind capture pending (D-A11Y-8) |
| Comfort field of view | Active preset fov in degrees + reset to Standard (60°) on Apply | LIVE as editor; Narrow not offered (D-A11Y-7) |
| Live captions | Honest-unavailable text | Never a toggle (D-A11Y-5) |
| Screen reader | Informational text | No toggle (D-A11Y-6) |

## §2 — Decisions (D-A11Y-1…D-A11Y-10)

- **D-A11Y-1 — Text size.** System (Dynamic Type, live
  today via semantic fonts) / Large (1.25×) / Extra Large
  (1.50×). The multipliers are the Windows spec's values,
  so a setting saved here reads back identically on every
  shell (T2/T3: 16 pt → 20.0 / 24.0 pt; 14 pt → 17.5 /
  21.0 pt; 12 pt → 15.0 / 18.0 pt). The multiplier is
  published at the root as the `linkpointTextScale`
  environment key (from the saved settings, next to
  `\.locale` and `\.linkpointTheme`); the sheet displays
  effective sizes from the staged pick. App-wide rendering
  adoption rides the K19 typography-token pass
  (O-U74-IOS-1) — the token owns the size the multiplier
  scales (Windows §2.1).
- **D-A11Y-2 — Colourblind.** ONE Okabe-Ito cue mapping
  for all three presets (Windows D-U74-3, taken
  verbatim): chat other → blue `#0072B2`; self →
  bluish green `#009E73`; object → orange `#E69F00`;
  system → unchanged (muted, italic carries it); radar
  friend → `#009E73` + filled circle; stranger →
  vermillion `#D55E00` + hollow diamond; speaking →
  `#E69F00` + icon; voice meter → sky blue `#56B4E9`
  segments; name tag → `#0072B2` + glyph; camera active
  → `#009E73` + "ACTIVE" text; minimap → covered when
  U-79 lands. No M2 cue host exists on iOS yet — no CHAT ·
  2010 screen, the M2 radar is a text list (no dots,
  Windows K-U74-6), no nameplates, no voice lists, no
  minimap — so the preset is stored and the resolver is
  tested; cues apply per host as they land (O-U74-IOS-2).
  The iOS system Colour Filters setting is a fallback,
  never the landing (F347.5 — it filters the whole
  screen including the 3D world, which the design entry
  forbids).
- **D-A11Y-3 — High contrast.** Toggle DISABLED with the
  honest line. No Ktheme variant exists (G-U74-3); a
  toggle that switched to a theme that does not exist
  would be a dead control pretending to be live. No file
  is written while disabled (D-U67-6 precedent). When the
  variant is minted, the toggle goes LIVE and switches
  the Ktheme variant — the mint is a Ktheme job, measured
  at mint time (WCAG AA 4.5:1 / 3:1, T6).
  Differentiate-without-colour is a shell-wide rule, not
  a toggle: icons/text accompany colour for state
  everywhere (the cue table's redundancy column is the
  enforcement).
- **D-A11Y-4 — Reduce motion.** Toggle, default OFF,
  LIVE (UI half). Fresh install initialises from the iOS
  Reduce Motion system setting (`UIAccessibility.
  isReduceMotionEnabled`, D-U74-10 iOS reading); the
  system setting is never re-read over a stored value.
  Scope is UI transitions only — with ON, transitions
  become crossfades; interaction feedback is kept. The
  E-3 0.2 s light fade is renderer-side and is NOT gated
  (it is a light, not UI motion — T9). The U-66 Director
  smoothing gate (0.15 s → 0 when ON, T10) is a U-66
  follow-up: it needs the session's `reduce_motion` flag,
  which needs the base half.
- **D-A11Y-5 — Live captions.** Honest-unavailable row,
  never a toggle: "Live captions unavailable — the voice
  engine has no audio tap. iOS Live Captions (in iOS
  Settings > Accessibility) covers calls." No audio
  callback exists in the core (F347.6) — a captions
  toggle with nothing behind it is the U-73-shaped
  failure. v1 must NOT promise captions until the audio
  tap (O347.1) or a server-side feed is proven.
- **D-A11Y-6 — Screen reader.** Informational row, no
  toggle: "Screen reader: VoiceOver reads native
  controls. For a text-only session, enable Text Mode —
  the text client is the screen-reader half (U-60)."
  U-60 is the screen-reader half; U-74 does not rebuild
  it. The sheet never promises narration of the 3D scene
  — no scene-description feed exists.
- **D-A11Y-7 — Comfort field of view.** Standard only
  (60°, `CameraPresetValue.defaultFovRadians` =
  1.047197551). Narrow is NOT offered until the
  camera-preset range pins its value (G-U74-6,
  O-U61-UI-3 family). The row shows the active preset's
  stored `fov=` in degrees and stages a reset to
  Standard on Apply: live, through `saveAndApplyCamera-
  Preset` (the camera follows at once); offline, the
  preset mirror is updated and the camera file is
  persisted with the Swift serialization, pushed at the
  next login. The row edits the active preset's
  `fovRadians` the same way the u61 FoV slider does.
- **D-A11Y-8 — Input remapping.** The editor is the
  Avatar-mode keyboard table (13 rows, exact
  `GameControlAction` labels) + hold↔toggle column +
  conflict banner. Defaults are the WASD + QE fixture
  only — W/S/A/D/Q/E for the six movement actions;
  every other action starts Unbound (never blank, never
  an invented key). Toggleable: Advance forward/back,
  Fly up/down, Toggle mouselook, Toggle speak
  (push-to-talk), Toggle flycam (camera orbit). Hold
  only: everything else — a toggle on Jump would latch
  the avatar into the air. Sprint has no
  `GameControlAction` label (it is the `isRunning`
  modifier in `translateKeyboard`) — not a remappable
  row (O-U74-IOS-4). The latch lives in the shell
  adapter (`AccessibilityRemapLatch`): TOGGLE latches
  on press, releases on the next press; HOLD follows the
  physical key. Key rebind CAPTURE waits on the
  GameController + UIKeyCommand input path (O-U74-IOS-3)
  — no capture button is shipped that cannot capture.
  The 13th row is "Toggle sit" (the spec's sit/stand
  verb — `GameControlAction.TOGGLE_SIT`, one-shot, so
  "Hold only" per the §4.3 rule). Out of the v1 editor
  by scope, not by omission: Crouch, Toggle mouse
  cursor, Toggle fly, Look up/down, Scroll +/− are
  Avatar ModeMappings keys the spec's verb list does
  not cover — future rows, recorded here so the claim
  does not silently re-decide the set.
  Conflicts (action-vs-action, one key two actions) show
  the banner naming both actions with Replace (steal
  the key, unbind the other); Swap arrives with capture
  (it needs the rebound action's previous key). Apply is
  blocked while a conflict stands. CmdLine has NO
  keybindings (K-U74-7) — no phantom list is shown.
  The composer-focus rule is stated in the doc: keys
  type text while a text field has focus; push-to-talk
  is exempt by design.
- **D-A11Y-9 — Persistence.** Accessibility settings:
  Application Support/`linkpoint/accessibility/
  <grid>_<name>/accessibility-settings.txt`, the
  five-field v1 text (`# linkpoint-accessibility-settings
  v1`), fail-safe parse (blank lines / `#` comments /
  unknown keys ignored; bad values fail safe to
  defaults). Remap table: separate JSON file
  `linkpoint/input/<grid>_<name>/input-mappings.json`
  (shell-owned, diffs only — the B8.5 settlement: the
  core never reads or writes it). Names are sanitized
  the same way as every other per-account store
  (letters/digits/`-_.` survive, anything else `_`).
- **D-A11Y-10 — No session push in v1.** No base half,
  no C-ABI names. `lp_accessibility_get_settings` /
  `lp_accessibility_set_settings` are PROPOSED-ONLY in
  the C-ABI pre-stage; the claim freezes the count
  (+2). The file is the store; the push (login push +
  logout clear, T16) waits on the U-74 base claim. The
  sheet's status line says so instead of pretending the
  grid was told.

## §3 — Files

- `Linkpoint/AccessibilitySettings.swift` (new) — the
  five-field value + v1 format + fail-safe parse, the
  Okabe-Ito cue resolver, the text-scale environment key,
  the reduce-motion transition helper, the per-account
  file store.
- `Linkpoint/AccessibilityRemap.swift` (new) — the
  Avatar-mode table model, the hold↔toggle latch, the
  JSON mappings store.
- `Linkpoint/AccessibilitySettingsView.swift` (new) — the
  sheet + the remap editor.
- `Linkpoint/SessionBridge.swift` — `accessibilitySettings`
  + `remapTable` published state, `accessibilityAccount`
  + `pendingPreLoginAccessibility`, pre-login + login
  load, `applyAccessibilitySettings` / `applyRemapTable`
  / `applyComfortFovStandard` (+ outcome enums).
- `Linkpoint/LinkpointApp.swift` — Accessibility button +
  sheet + the root `linkpointTextScale` environment.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — the
  three new files (ids `…00DD`–`…00E2`).
- `docs/ACCESSIBILITY-IOS.md` (this file),
  `docs/MIRROR-CYCLE-43.md` (cycle record).

## §4 — Test vectors

`hidden_files/test-vectors/cycle43-ios-accessibility-vectors.py`
— the survey T1–T7 translated (T1 fresh-install defaults,
T2/T3 multipliers, T4 largest size in every language —
the sheet uses semantic fonts only, no fixed point sizes,
T5 distinguishability by shape/label, T6 mint
measurement — Ktheme job, not this leg, T7 captions row
honest) + the shell's own vectors (format round-trip +
fail-safe parse, cue mapping incl. the one-mapping rule,
remap defaults/conflicts/latch, Director factor 0.1052 +
0 gate, replay speed ungated, file paths + sanitize,
pbxproj referential validation, Swift balance, OpenSim
404). Run green before the push — see
`docs/MIRROR-CYCLE-43.md` for the counts.

## §5 — Open items

- **O-U74-IOS-1 — App-wide text-scale rendering.**
  The multiplier is stored, defined, and vector-tested;
  the sheet displays effective sizes. Rendering it
  across all screens rides the K19 typography-token pass
  (the token owns the size the multiplier scales).
- **O-U74-IOS-2 — Cue hosts.** Chat name colours apply
  when the CHAT · 2010 screen lands; radar dots with the
  M3 radar; name tags with nameplates; speaking/voice
  meter with the voice lists; minimap markers with U-79.
  Each host re-verifies its cue at landing.
- **O-U74-IOS-3 — Input path.** GameController +
  UIKeyCommand wiring: key rebind capture, the latch
  driving `lp_set_movement`, the T8 on-device proof
  (press once → moves; press again → stops).
- **O-U74-IOS-4 — Sprint.** No `GameControlAction`
  label exists for sprint (the `isRunning` modifier);
  a sprint toggle needs a core label decision.
- **O-U74-IOS-5 — Key-name validation.** The mappings
  store drops unknown action labels; key names are
  accepted as written (only the capture path writes
  them). A key-name table is the input path's job.
- **O-U74-1 (design-doc fold, owner session), O-U74-2
  (captions audio tap, U-10 follow-up), O-U74-9
  (narrow-FOV value), O-U74-10 (high-contrast mint)** —
  carried from the Windows spec §13, unchanged.
- **First Xcode build** (O-E7-1 family): the file, the
  sheet, and the bridge wiring are uncompiled here.
  **Live legs** (Joe-gated): the T8 toggle proof, the
  largest-size fr/ja layout pass (T4), the Director
  smoothing gate once the base half lands.

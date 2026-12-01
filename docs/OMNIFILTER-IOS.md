# U-65 Omnifilter + CmdLine — iOS shell-side piece

Mirror cycle 30, 2026-12-01. The iOS shell over the LANDED U-65 core
(linkpoint-base remote main `679aebeb`, local `aeda00d`, tree
`d71b5b92`; landing record in base-seed
`docs/WORK-QUEUE.md:2339–2415`; suite 1306 → 1362, +56 `@Test`;
LIVE-LEG-OK vs local OpenSim).

## What this piece is

The U-65 iOS shell-side piece — the editor, the filter log, the
composer dispatch, and the Settings toggles — over the core that
already runs all matching and all dispatch. The shell renders and
collects; it never re-implements matching (WinUI spec §3) and never
re-implements CmdLine dispatch: `ViewerSession.sendChatLine` /
`runChatCommand` is the runtime authority for every word.

Reference: the WinUI 3 shell spec
`~/workspace/goals/linkpoint-viewer-for-windows-continual-development/hidden_files/u65-omnifilter-spec.md`
(§§0–12) — translated to iOS parameters below, never copied in
WinUI form. C-ABI position (record only): session 189's pre-stage
`u65-cabi-claim-prestage.md` (5 getters + 3 actions, 8 names, freeze
152 → 160 standalone / 166 → 174 standing order; D-U65-C4
`lp_teleport_to_person` DROPPED; D-U65-C6 rule-object schema = the
landed three reply fields; D-U65-C10 import/export deferred).

## iOS parameters (never copy macOS)

Touch input, single-window phone/tablet form factor, safe areas /
notch, strict app lifecycle and background limits, iOS
entitlements/sandbox. Concretely here: the editor is a SwiftUI
sheet (iOS has no child windows — the WinUI floater is translated,
not copied); the filter log is a segmented tab in that sheet (not a
`TabView` floater tab); the composer is a single-line `TextField` +
Send button with the keyboard's return key submitting; the rule
store is per-account UserDefaults JSON (the MacroPreferences
precedent) instead of a `%LOCALAPPDATA%` file — iOS sandboxes files
and the account is the natural key; Dynamic Type throughout; no
control is ever hidden, no disabled control ever looks live.

## Files

| File | What it is |
|---|---|
| `Linkpoint/OmnifilterPreferences.swift` | Swift mirror of `OmnifilterSettings` + `MessageRule` + `OmnifilterRuleSet` + `FilterLogEntry`: 13 source types with Firestorm ordinals, 3 match kinds, per-account UserDefaults store, `toBase()` / `init(base:)` mapping, editor guards (owner-UUID shape, matches-everything warning, action derivation). |
| `Linkpoint/CmdLinePreferences.swift` | Swift mirror of `CmdLineSettings` + the 20 v1 commands with Firestorm's shipped words, per-account store, `toBase()` / `init(base:)`, plus pure-Swift mirrors of the core's pure parsing functions (`firstWord`, `argsAfter`, `parsePosition`, `parseDice`, `evaluateCalc`, `formatNumber`, `parseCameraSpec`, `formatCameraSpec`). |
| `Linkpoint/ChatComposer.swift` | The composer pipeline classification (`empty` / `macro` / `cmdLineCandidate` / `chat`) + `ChatComposerView`, the first iOS chat bar. |
| `Linkpoint/OmnifilterViews.swift` | `OmnifilterSettingsView`: the editor sheet (master toggle, rule-set manager, rule list with Up/Down reorder, one-rule editor pane, filter-log tab, notecard import/export, Chat Commands tab with the CmdLine toggle + word list). |
| `Linkpoint/SessionBridge.swift` | `omnifilterPreferences` / `cmdLinePreferences` / `filterLogEntries` `@Published`; `apply*` / `update*` pairs; per-account load at login; `refreshFilterLog` / `clearFilterLog`; `importOmnifilterRuleSet` / `exportOmnifilterRuleSet`; `sendChatLine` composer entry (`/lua` via `MacroSource.chatLine` first, then core `sendChatLine`). |
| `Linkpoint/LinkpointApp.swift` | "Message rules" button + sheet, `ChatComposerView` bar in `ConnectedView`. |
| `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` | 4 new sources (42 total). |

## Core surface consumed (base-seed at aeda00d, read-only)

| Core | Location | iOS use |
|---|---|---|
| `MessageRule` / `MessageRuleEngine` | `core/filter/MessageRule.kt` (291 lines) | Model mirror; engine is core-only. First enabled rule in user order wins, one match per message; 13 types; sender regex FULL / content regex SEARCH; empty content matches anything; empty type set = ANY; invalid regex never matches; `parseOfferRegion` (SLURL 7-token split, region token −4, URL-unescape; OpenSim `located at <region> <`); ScriptError dropped (D65.2). |
| `OmnifilterSettings` | `core/filter/OmnifilterSettings.kt` (201 lines) | LLSD `# linkpoint-omnifilter` v1; "Default" always exists, cannot be removed; parse tolerant, fails safe to OFF. |
| `OmnifilterNotecard` | `core/filter/OmnifilterNotecard.kt` (76 lines) | Header `omnifilter_rule_set`, version ≤ 4; owner always read (D65.12 — Firestorm's owner-only-when-enabled quirk NOT reproduced); duplicate names rejected by the session verb. |
| `CmdLine` / `CmdLineSettings` | `core/cmdline/CmdLine.kt` (295 lines) | 20-word table (Firestorm 7.2.5 defaults); `parsePosition` (z optional → NaN); `parseDice` (1d6 default, dice 1..100, faces 2..1000); calc evaluator; camera `pos\|focus\|roll` spec; `# linkpoint-cmdline` v1; empty word disables that command. |
| `ViewerSession.omnifilterSettings` / `cmdLineSettings` / `filterLog` | `ViewerSession.kt:541–555` | StateFlows read by the bridge (`.value`); filter log capped at 200 rows, newest last; cleared on disconnect (`:726`). |
| `updateOmnifilterSettings` / `loadOmnifilterSettings` / `omnifilterSettingsText` | `ViewerSession.kt:5459–5469` | Push / load / export text. |
| `importOmnifilterRuleSet` / `exportOmnifilterRuleSet` | `ViewerSession.kt:5478–5490` | Notecard import (duplicate rejected) / export body. |
| `clearFilterLog` | `ViewerSession.kt:5494` | Clears the view only. |
| `updateCmdLineSettings` / `loadCmdLineSettings` / `cmdLineSettingsText` | `ViewerSession.kt:5660–5670` | Push / load / export text. |
| `setDrawDistance` / `setBandwidthKbps` / `clearChat` | `ViewerSession.kt:5680–5705` | `dd` clamped 16..1024 m (D65.10); `bw` clamped 50..3000 KBPS (D65.11); `clrchat` clears the transcript. |
| `sendChatLine` / `runChatCommand` | `ViewerSession.kt:5747` / `:5774` | Channel-0 only (D65.15); consumed reports as system lines (D65.13); grid verbs report "Not connected" offline; local verbs (calc, rolld, clrchat, cpcampos) work offline; malformed commands are consumed with a usage report, never sent as chat. |
| Chat/IM replace-or-drop hook | `ViewerSession.kt:1312` (ChatFromSimulator), `:1614` (group), `:1621` (IM), `:1629` (object IM), `:1707` (group) | `filterInboundChat` (`:5535`): empty `chatReplace` drops, else rewrites as `Omnifilter Replacement: […]`; dropped lines are never delivered, noted, or historied (D65.3). |
| Dialog / offer auto-answer | `ViewerSession.kt:1651`, `:1672`, `:1685`, `:1723`, `:1757`, `:1790`, `:1822` | `maybeAutoAnswerOffer` (`:5573`, Accept/Decline only, case-insensitive), `maybeAutoAnswerScriptDialog` (`:5598`, label→index exact-then-insensitive, textbox reply as chat on the dialog's channel, empty submits `"true"`), LoadURL suppression, group-notice attachment-only (D65.6). |
| RLVa gate | `ViewerSession.kt:5510–5533` | `macroEnforcement.check("omnifilter-reply")`, fail closed; a denial is logged and the message/offer surfaces normally. |
| TP Request dialog 26 | — | No v1 hook (D65.4) — a TP-request-only rule cannot fire yet. |

## The composer pipeline (WinUI spec §6.1, iOS translation)

1. Trim. Empty after trim → nothing happens.
2. `/lua` prefix (U-59, from `MacroPreferences.commandPrefix`,
   default `/lua`) → macro line, never chat, never a CmdLine word —
   runs through `runMacroCommand(text, MacroSource.CHAT_LINE)`.
   The source is `.chatLine`, not `.console`: the engine's
   source-gated commands apply as they do for a line typed in the
   composer.
3. Chat-type triggers (`/me`, `/shout`, `/1` gestures) — reserved,
   still gapped on iOS (G-U65-13); until they land a `/me` line is
   sent as chat verbatim, never consumed.
4. Gesture expansion — reserved; none exists in the composer today.
5. CmdLine word match — in the core (`sendChatLine`): the first word
   is looked up in the command-word table; a match consumes the line
   and reports as a local system line; an unknown word falls through
   to chat (D-U65-4). The shell classifies only far enough to route
   `/lua` first.
6. Send as chat — Say on channel 0. The composer has no channel
   selector (the whisper/shout/channel selector is out, recorded
   gap); the core enforces D65.15.

## Settings toggles (M2-visible-but-disabled, D-U65-1 / D-U65-4)

In M2 nothing Omnifilter/CmdLine exists anywhere in the shell: no
editor, no filter log, no CmdLine words — typed words are sent as
chat. The two Settings toggles are the only M2-visible pieces, and
they are visible-but-disabled with honest lines, on the
voice-processing precedent. This sheet ships with the U-65 core
(base 679aebeb), so its toggles are live here; the M2 lines are
recorded in the Chat Commands tab footer ("Chat commands arrive
with the U-65 core.") and in the editor's master-toggle footer.
The iOS shell has no unified Settings screen yet, so the toggles
live in this sheet until one exists — the same placeholder pattern
as Camera and Text Mode.

## Test vectors

The core's 56 tests are the oracle (27 `OmnifilterTest` + 11
`CmdLineTest` + 18 `OmnifilterSessionTest`); the iOS vectors mirror
them against the Swift code, plus the WinUI spec T1–T20 translated
to iOS. Verified by `cycle30-ios-u65-vectors.py` — a Python
transliteration of the exact Swift logic (see the Verification
section in the cycle note; the script lives in the goal
`hidden_files/` run log, not in the repo).

- **T1** Sender exact: `Bob` exact → matches `Bob`, not `Bobby`,
  not `bob` (case-sensitive exact is exact).
- **T2** Sender substring: `Bob` substring, case-insensitive →
  matches `Bobby`, `bobby`, `xxBobxx`; case-sensitive → `Bobby` only.
- **T3** Sender regex FULL match: `Bob` does NOT match `Bobby`;
  `Bob` matches `Bob`; `Bo.*` matches `Bobby`. The asymmetry is the
  point (K-U65-4).
- **T4** Content regex SEARCH match: `free` matches `free money
  here`; `^free` does NOT match `a free lunch`.
- **T5** Empty content matches anything, including empty messages.
- **T6** Case default: case-insensitive substring `bob` in `bobby`
  → True; case-sensitive `BOB` in `bobby` → False. New rules
  default to the insensitive form.
- **T7** First-enabled-rule-wins: R1 + R2 both match → R1 fires,
  R2 never sees the message; R1 disabled → R2 fires.
- **T8** Region exact: `Haven` → matches `Haven`, not `Havenwood`,
  not `haven`; a rule with a region set never matches an unknown
  region (G-U65-14 — case behaviour owed at claim).
- **T9** Owner UUID exact: matches the dialog's `ownerId`, never
  its `fromId` (K-U65-7).
- **T10** Source types: a Local-Chat-only rule fires on
  `LOCAL_CHAT` and never on `IM`; a Dialog-only rule fires on
  `ScriptDialog` and never on chat. All 13 map per the core table
  (G-U65-17 — Obj. Chat vs Object IM and Notice vs group notice stay
  claim-time pins in the core).
- **T11** Chat Replace format: replacement `hello` → the delivered
  line reads exactly `Omnifilter Replacement: [hello]`.
- **T12** Button Reply by label: dialog buttons [`Pay`, `Ignore`],
  rule label `Ignore` → answers index 1 (never button 0 by default,
  K-U65-8).
- **T13** Text Box Reply empty → submits boolean `true`; the log
  row reads "TEXT REPLY (blank)"; a dialog answered by hand before
  the delay elapses is never answered again.
- **T14** Reply Delay steps: 31 values 0.0–3.0 in 0.1 s steps; 3.0
  accepted, 3.1 refused by the slider (the slider cannot produce it).
- **T15** Empty replace drops: the message never reaches chat; the
  filter log shows a DROPPED row.
- **T16** Dialog haystack button lines: `"Pay L$100 to enter\n
  button_name=Pay\nbutton_name=Ignore"` → a rule matching content
  `Pay` matches the dialog on its button line.
- **T17** Offer region parse: the full SL description
  `"'Vendor Box'  ( http://slurl.com/secondlife/Aditi/128/128/30 )"`
  → `Aditi`; `Region%20Name` → `Region Name`; wrong token count →
  `UnknownRegion`; OpenSim `located at My Region <128, 128, 30>` →
  `My Region`.
- **T18** CmdLine `gtp`: `gtp 128 128 30` → consumed, teleports to
  (128, 128, 30); `gtp 128` → failure line "Usage: gtp <x> <y> [z]",
  consumed either way.
- **T19** CmdLine unknown word: `frobnicate x` → NOT consumed —
  sent as chat verbatim (D-U65-4).
- **T20** `/lua` precedence: `/lua say("hi")` → macro path (U-59),
  never reaches CmdLine, never sent as chat.
- **Session-level (from `OmnifilterSessionTest`)**: `dd 300` →
  "Draw distance 300.0 m", clamped 16..1024, relative `dd +10`;
  `bw` default ~1400–1500 KBPS, clamped 50..3000; `calc 2 + 3 * 4`
  → "calc: 2 + 3 * 4 = 14"; `clrchat` → "Chat cleared"; `tph` →
  "Teleporting home"; disabled CmdLine → `dd 300` sent as chat on
  channel 0; `sendChatLine("calc 1 + 1")` consumed, report as a
  system line, nothing on the wire.

## Deliberate deviations (iOS vs WinUI spec)

- **Store:** per-account UserDefaults JSON of the Swift model (the
  MacroPreferences precedent), not a `%LOCALAPPDATA%\omnifilter.xml`
  file. The core's LLSD text is the interchange/export format
  (`coreFormatText` via the core's own `serialize()`), never parsed
  back on iOS. The WinUI per-machine vs per-account question
  (O-U65-6) resolves per-account on iOS because the core's own KDoc
  calls these "per-account preference, NOT cleared on
  connect/disconnect" (`ViewerSession.kt:540,544`).
- **Action tracking:** the core model has no single `action` field —
  it stores the three reply fields and derives the action from the
  hook path — so the editor tracks the chosen action in view state
  and writes the matching field (clearing the other two) on save.
  An empty `textBoxReply` is a real action (submit blank), so a
  rule with only an empty textbox reply cannot be told from
  "no action" by value; the editor's saved choice is authoritative.
- **No Error checkbox:** ScriptError is not rendered (D65.2 /
  D-U65-8) — 13 types only.
- **No "Aa" inversion bug:** the checkbox means CASE SENSITIVE when
  checked (K-U65-3) — the stored flag is `*_case_insensitive`, so
  the checkbox is its negation.
- **Import/export:** export shows the notecard body text (ShareLink
  + copyable text) — the inventory write (creating the notecard
  item) is a follow-up; no notecard-create verb exists in the core
  yet. Import pastes a body; duplicate names are rejected by the
  core verb. The shipped export-description typo "Omnifiler" is NOT
  reproduced (K-U65-5); the owner-import quirk is NOT reproduced
  (K-U65-6 / D65.12).
- **Filter log polling:** the bridge reads `session.filterLog.value`
  when the sheet appears and on Refresh — the WinUI 1 s timer
  while the floater is open is not reproduced; a live StateFlow
  collector is the follow-up. No new event kind (WinUI §9.3).
- **Word rename:** the Chat Commands tab lists the 20 words
  read-only; renaming is a follow-up (WinUI §6.1).
- **No undo for rule deletion** (G-U65-16): the store is the only
  undo, and no previous version is kept.
- **`/siton` core divergence (G-U65-iOS-1, found this cycle):** the
  core's SIT_ON arm calls `sitOnGround()` — it sits on the ground,
  not on an object — while U-55's `requestSitOnObject(targetId:)`
  exists unused by the arm. The word says "sit on"; the arm sits
  on the ground. Flagged for the core, not fixed in the shell.
  (`ViewerSession.kt` SIT_ON arm; see the cycle note.)

## First-Xcode-build pins (TODO in code)

- Framework module name (`linkpoint_base`) + the XCFramework link.
- `MessageRule` / `OmnifilterRuleSet` / `OmnifilterSettings` /
  `CmdLineSettings` constructor spellings (all params explicit —
  Kotlin default arguments do not cross); the
  `Set<MessageSourceType>` and `Map<String, String>` crossings;
  the `Uuid?` owner crossing.
- `CmdLine.Command` nested-enum flattening (`CmdLineCommand`) and
  the `MessageSourceType` / `FieldMatchKind` lowerCamelCase case
  spellings.
- `OmnifilterImportResultImported` /
  `OmnifilterImportResultRejected` subclass spellings + their
  `ruleSet` / `reason` fields.
- `FilterLogEntry` field spellings (`timestampMs`, `ruleName`,
  `action`) and the `filterLog` / `omnifilterSettings` `.value` reads.
- `sendChatLine(text:chatType:channel:)` completion-handler spelling
  (a suspend fun returning Bool).
- `updateOmnifilterSettings` / `updateCmdLineSettings` /
  `importOmnifilterRuleSet` / `exportOmnifilterRuleSet` /
  `omnifilterSettingsText` / `cmdLineSettingsText` /
  `clearFilterLog` call shapes.
- `MacroSource.chatLine` spelling (the composer uses it, not
  `.console`).

## C-ABI position (record only — session 189's pre-stage)

5 getters (`lp_omnifilter_json`, `lp_omnifilter_log_json`,
`lp_omnifilter_capabilities_json`, `lp_omnifilter_settings_text`,
`lp_cmdline_json`) + 3 actions (`lp_omnifilter_set_rules`,
`lp_omnifilter_load_text`, `lp_cmdline_set_enabled`), 0 events;
freeze 152 → 160 standalone / 166 → 174 standing order.
`lp_teleport_to_person` DROPPED (D-U65-C4 — `tp2` runs inside the
core's `sendChatLine` interceptor). The rule-object schema is the
landed three reply fields (D-U65-C6); import/export deferred
(D-U65-C10). The iOS shell calls the core directly (Kotlin/Native),
not through C-ABI — this section is the Windows claim's record,
kept here so the platforms agree on the names.

## Still open

- First Xcode build (all pins above) + Simulator/device login +
  live leg (Joe-gated): a scripted-object dialog on the local
  OpenSim is the live leg the WinUI spec §12 names.
- The inventory notecard-create verb (export writes the item, not
  just the body) + the inventory picker for import.
- Word rename UI; drag-and-drop rule reorder; chat-type triggers
  (`/me`, `/shout`, `/1` — G-U65-13); gesture expansion (G-U65-20);
  the 362395 echo default (G-U65-4); the per-minute auto-reply cap
  number (G-U65-12); `dd` range vs the LOD UI's 16–512 m (G-U65-10);
  region-match case behaviour (G-U65-14).
- G-U65-iOS-1: the core's `/siton` arm sits on the ground
  (`sitOnGround()`), not on an object — the arm should use
  `requestSitOnObject` with the shell's selection, or the word's
  help should say ground.
- TP Request dialog 26 has no v1 hook (D65.4); take/package,
  `/media`, `/music`, `/zoffset*`, `trkpos`, `rezplat` wait on core
  verbs that do not exist yet (D65.14).
- The renderer remainder (Filament world view replacing
  ConnectedView), a CHAT · 2010 screen to host the composer and the
  filter log properly, a unified Settings screen for the toggles.
- Apple-side status UNVERIFIED-ON-APPLE (no Xcode on this VM).

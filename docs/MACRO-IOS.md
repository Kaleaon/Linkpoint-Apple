# U-59 Lua scripting / automation — iOS shell-side piece

Mirror cycle 4, Nov 30, 2026. The core landed in linkpoint-base
remote main `e951b6f7` (code `a3d63f06`, landing record 17:09 CST;
local base-seed HEAD `d28393d`). This document is the iOS shell-side
piece: the automation-script file store, the per-account macro
settings, and the `/lua` console UI — wired to the session bridge's
macro surface. No macOS code; no base-seed writes.

## What U-59 is (and is not)

Cool VL's in-viewer Lua scripting and automation, reimplemented as
user-driven macros, not unattended botting. The core chose a
Kotlin-native macro DSL in common code (D59.1 — Lua is C and cannot
live in KMP common code); scripts are NOT portable to/from Cool VL
Lua. The DSL is one command per line, `#` comments, blank lines
ignored, double-quoted strings with `\"` / `\\` escapes:

| Word | Shape | Notes |
| --- | --- | --- |
| `say` / `whisper` / `shout` | `"text"` | chatType 1 / 0 / 2, channel 0 |
| `im` | `<uuid> "text"` | instant message |
| `teleport` | `<region> [x y z]` | defaults 128 / 128 / 30 |
| `home` | — | teleport home |
| `sit` / `stand` | — | sit on the ground / stand up |
| `moveitem` | `<item-uuid> <folder-uuid> ["name"]` | inventory move + optional rename |
| `wait` | `<seconds>` | > 0; costs 1 step, not its seconds |
| `print` | `"text"` | run log only — never a viewer action |
| `stop` | — | halt the run (outcome Stopped) |
| `on chat` / `on im` | `[from <uuid>] <command>` | callback; callbacks do not nest |

Honest limits, carried from the core landing record: **no
variables, conditionals, or loops**; no teleport/region callbacks;
no real RLVa gate yet (the default is AllowAll); no D-Bus input; no
background threads. The console offers no repeat/loop/branch
affordance and nothing here schedules or re-runs a script on its
own — a run is always the user's own explicit tap (or the one
login-time run of the saved automation script).

## Base surface wired against (read-only)

Base-seed local HEAD `d28393d` (U-59 code `a3d63f06`, remote
`e951b6f7`). All pins below are against that tree.

| Base symbol | Location | What the shell uses |
| --- | --- | --- |
| `MacroSource` | `core/macro/MacroDsl.kt` | `LOCAL_FILE` (automation script), `CONSOLE` (console runs), `CHAT_LINE`, `UI_CALLBACK`, `LSL`, `DBUS`. Trusted = the first four. |
| `MacroCommand` | `MacroDsl.kt` | Say / Im / Teleport / Home / Sit / Stand / MoveItem / Wait / Print / Stop (see table above). |
| `MacroCallbackKind` / `MacroCallback` | `MacroDsl.kt` | CHAT / IM; optional `fromId` filter; the registering source stamps the callback's trust. |
| `MacroScript` | `MacroDsl.kt` | Sequential commands + hoisted callbacks. |
| `MacroError` | `MacroDsl.kt` | ParseError(line, message), UnknownCommand(line, command), BudgetExceeded, Denied(action, reason), ActionFailed(action, cause). All parse errors carry 1-based line numbers; the parser collects every error rather than stopping at the first. |
| `MacroOutcome` | `MacroDsl.kt` | COMPLETED / STOPPED / FAILED. |
| `MacroRunResult` | `MacroDsl.kt` | outcome, stepsUsed, log, error (first error only). |
| `MacroParser` | `MacroDsl.kt` | Grammar: one command per line, `#` comments, quoted strings with `\"` / `\\`. |
| `MacroSettings` | `core/macro/MacroEngine.kt` | automationScriptName `automation.macro`, commandPrefix `/lua`, acceptLslCommands `false`, lslCommandPrefix `/lua`, maxStepsPerRun `1000`. `serialize()` → `# linkpoint-macro-settings v1` + key=value lines; `parse()` tolerant, fail-safe (acceptLsl → false on corrupt input, maxSteps clamped 1..100000). |
| `MacroEnforcement` / `AllowAllMacroEnforcement` | `MacroEngine.kt` | Gate checked before every viewer action, fail closed; `print`/`wait`/`stop` never checked. No RLVa code exists anywhere yet — the gate is the hook, not a fake enforcement. The shell never installs its own gate. |
| `MacroActions` | `MacroEngine.kt` | say / im / teleport / teleportHome / sit / stand / moveItem / sleep / log. Implemented by the session; the shell never calls them directly. |
| `MacroEngine` | `MacroEngine.kt` | `registeredCallbacks`, `parse`, `executeText`, `execute`, `fire`, `clear`. `fire` runs one inbound entry's matching callbacks as mini-runs with fresh budgets; a failing callback is logged, never propagated. Unsafe sources may only print + chat, and may not register callbacks. |
| `ViewerSession.macros` | `ViewerSession.kt:249` | The session's engine instance. |
| `ViewerSession.macroSettings` | `ViewerSession.kt:512-514` | `StateFlow<MacroSettings>`; per-account, NOT cleared on connect/disconnect. |
| `ViewerSession.updateMacroSettings` | `ViewerSession.kt:4612` | Replaces the settings; the shell persists them. |
| `ViewerSession.setMacroEnforcement` | `ViewerSession.kt:4617` | Installs the RLVa gate — U-42 plugs the real gate here later. Not called by this shell. |
| `ViewerSession.runMacro` | `ViewerSession.kt:4629` | `runMacro(text, source = CONSOLE): MacroRunResult` (suspend). Parse errors, budget exhaustion, denials, and action failures come back in the result — nothing throws except a cancelled scope. |
| `ViewerSession.runMacroCommand` | `ViewerSession.kt:4639` | Strips the configured prefix when present, then runs one command or one `on` registration. LSL lines refused while the channel is OFF. |
| `ViewerSession.addChat` hook | `ViewerSession.kt:4754-4757` | Fires callbacks for inbound non-outgoing non-SYSTEM non-history entries. Outbound, SYSTEM, and history rows never fire — a macro must not trigger itself. |
| `macros.clear()` on connect | `ViewerSession.kt:625` | The engine forgets all callbacks on connect; the automation script re-registers its own when it runs at login. |

## Files landed (this chunk)

| File | What it is |
| --- | --- |
| `Linkpoint/MacroPreferences.swift` | Swift mirror of `MacroSettings` (5 fields, verbatim defaults), Codable, per-account UserDefaults JSON (same pattern as AnimeshPreferences), `toBase()` / `init(base:)`, budget clamped 1...100000, `coreFormatText` via the core's own `serialize()` (export/inspection only — the shell never re-implements the v1 format and never calls the companion `parse` from Swift). |
| `Linkpoint/MacroScriptStore.swift` | Per-account automation-script file in Application Support (`linkpoint/macros/<grid>_<name>/<script-name>`). Load / save / exists, filename sanitization (letters/digits/`-_.` survive, everything else `_`, `..` falls back to `automation.macro` — a settings value can never escape the account directory), starter script template (commented DSL tour; only a `print` acts). |
| `Linkpoint/MacroConsoleView.swift` | The `/lua` console sheet: script editor (monospace, no autocapitalization/autocorrect), Save + Run (LOCAL_FILE), one-command field (`/lua …`, CONSOLE via `runMacroCommand`), output log (`print` lines, outcome + step count, errors with line numbers), callback status (kind / from / command word / registering source), settings section (prefixes, script name, step stepper, LSL opt-in toggle with its warning, RLVa honesty line, core-format text). |
| `Linkpoint/SessionBridge.swift` | Macro section: `macroPreferences` (@Published), `macroAccount`, `applyMacroSettings` / `updateMacroPreferences`, script load/save, login-time `runAutomationScript` (LOCAL_FILE, once per login, result waits in `automationScriptResult` for the console), `runAutomationScriptText` / `runConsoleCommand`, `registeredMacroCallbacks`, `MacroRunSummary` / `MacroCallbackSummary`, error formatter with line numbers. `finishLogin` loads + applies the account's macro settings BEFORE running the script; `logout` drops only the account binding (stored settings survive, per the base KDoc). |
| `Linkpoint/LinkpointApp.swift` | ConnectedView gains an "Automation (/lua)" button opening the console sheet. LoginView untouched. |
| `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` | The three new files in the Sources phase + group (8 sources now). |

## iOS parameters honoured (translation, never a copy)

- **Touch-first:** large full-width Run button; the keyboard gets an
  explicit Done button (no Ctrl+Alt+L on a phone); toggles and
  steppers are finger-sized; no keyboard/mouse assumptions.
- **Single-window:** the console is a `.sheet` (medium/large
  detents) over the one WindowGroup; it lays out inside the safe
  area. (Contrast macOS, which gets its own multi-window shell in
  Kaleaon/linkpoint-mac — never copied here.)
- **Lifecycle:** a run lives in the session scope. If iOS suspends
  the app mid-run (a `wait` in flight), the run pauses with it —
  the console never claims background execution. No
  UIBackgroundModes are declared.
- **Sandbox:** the script lives in app-private Application Support
  — no file provider, no shared container, no iCloud sync. The
  settings live in UserDefaults JSON per account; the device id and
  MFA hash stay in the Keychain (login-work pattern). No password
  or token is ever stored with the macros.
- **LSL opt-in is explicit and warned:** the toggle carries its
  warning in the same section — OFF is the safe default, the LSL
  prefix is the password, and the channel is refused while off
  (core-side, `executeText`).
- **RLVa honesty:** the settings section states in plain words
  that no RLVa gate exists yet (AllowAll) and that every macro
  action still goes through the same enforcement point as the
  equivalent manual action, so the U-42 gate will apply
  automatically when it lands. Nothing here presents enforcement
  as real.

## What the console does at login

1. `finishLogin` loads the account's `MacroPreferences` and pushes
   them with `updateMacroSettings` — before any script runs, so the
   script's budget and LSL gate are the account's own.
2. The saved automation script (if any, non-empty) runs once as
   `LOCAL_FILE` via `runMacro`. A missing or empty file is not an
   error — nothing runs. A failure never blocks the login; the
   result waits in the bridge for the console to show (consumed
   once, on the console's next opening).
3. The core forgets the previous session's callbacks on connect
   (`macros.clear()`), so the login-time run is what re-registers
   the script's `on` lines.

## Verification performed (this sandbox)

- Swift files brace/paren/bracket-balanced by a proper scanner
  (strings with interpolation + comments handled); review fixes
  applied from the scan (see below).
- `project.pbxproj` referentially validated: every id resolves,
  the three new files are in the Sources phase and the Linkpoint
  group, 8 sources total.
- Base symbols read at local HEAD `d28393d` (remote `e951b6f7`);
  every spelling in the bridge/doc pinned file:line against
  `MacroDsl.kt`, `MacroEngine.kt`, and `ViewerSession.kt`.
- Local OpenSim probe: grid answering on `http://127.0.0.1:9000/`
  (HTTP 404 = grid listening). No live login leg was run — the
  macro surface is session-local, and a live login proves nothing
  about this chunk that the endpoint check does not; the live leg
  (say macro on the live circuit, on-chat callback answered, LSL
  refused while OFF / accepted after opt-in) already exists in the
  core landing record (LIVE-LEG-OK).
- No live-socket MockGrid tests (excluded by the mirror rules).
- Disk 54 GB free at start and end (below the 55 GB floor; no
  downloads by this chunk — source-only, ~30 KB).

## Pending — Apple proof (first Xcode build must confirm)

- Framework module name (`import linkpoint_base` follows the KMP
  default from `rootProject.name`; see SessionBridge header).
- `MacroSettings` constructor with all five parameters explicit;
  Kotlin Int → Swift Int32 on `maxStepsPerRun`.
- `MacroSettings.serialize()` member-function export.
- `runMacro(text:source:)` / `runMacroCommand(line:source:)`
  suspend → completion-handler spelling, and the
  `(MacroRunResult?, Error?)` shape.
- `MacroRunResult` properties (`outcome`, `stepsUsed`,
  `log` as `[String]`, `error`).
- `MacroOutcome` cases (`.completed` / `.stopped` / `.failed`).
- `MacroError` nested-class Swift names
  (`MacroErrorParseError`, `MacroErrorUnknownCommand`,
  `MacroErrorDenied`, `MacroErrorActionFailed`,
  `MacroErrorBudgetExceeded`) — the error formatter falls back to
  the Kotlin `toString` for anything unrecognized, which still
  carries the line number for the data classes.
- `MacroSource` cases (`.localFile` / `.console` / `.chatLine` /
  `.uiCallback` / `.lsl` / `.dbus`).
- `session.macros.registeredCallbacks` list export, `MacroCallback`
  properties (`kind`, `fromId`, `command`, `source`),
  `Uuid.description` on the `fromId`.
- `macroSettings` StateFlow observation from Swift is unpinned
  (same as the U-58 `animeshSettings` note) — the bridge pushes
  settings and does not observe the flow.
- Simulator/device login + a live console run (say macro, callback
  registration, LSL opt-in round-trip), and the Filament world view
  replacing ConnectedView (later milestone).

## Base follow-ups (not this chunk's to fix)

- **No new core clock need for U-59.** The U-58 follow-up (public
  core clock accessor — `animationNow()` is private,
  `ViewerSession.kt:2861`) does NOT gate macros: `wait` uses the
  core's own delay, and no shell-side clock is needed. The
  follow-up stands for the renderer chunks, unchanged.
- **No real RLVa gate yet** (AllowAll default) — U-42's work, not
  U-59's. The console says so plainly.
- **Companion `MacroSettings.parse` is not called from Swift**
  (export spelling unpinned). If a future shell needs to import a
  v1 settings file, pin the companion export first — do not
  re-implement the parser in Swift.

## Catch-up / next chunk

- Chat-bar `/lua` prefix interception (the console's one-command
  field is the console source; the chat bar needs its own
  pre-send hook — U-65's CmdLine work touches the same seam).
- A settings UI outside the console (the animesh settings UI is
  also still a later chunk; the two belong together in a Settings
  screen).
- Renderer remainder from cycles 2–3 (control-avatar draw, bounds
  culling, E-1 light in the Filament view) and the first Xcode
  build — unchanged by this chunk.

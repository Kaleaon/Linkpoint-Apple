# O3 login + G-D1 diagnostics (iOS) — mirror cycle 137

Target: linkpoint-pc remote main `e044a8413030c150ffdeea85f3360728a9aa2185`
(tree `9942394894cb807c965f54ab85b28574d0432db5`, parent
`5f6bfc83b63936d4829648943237bd5dd9bff347`, committed
2026-12-04T16:29:13Z), "Modernization 2026-12-04: docked window
default + maximised + live resize (O2 complete), O3 login (pack
geometry, LOGIN 4010 title, saved profiles, Aditi/Kitely chips,
fullscreen-capable), Diagnostics header dialog (G-D1)"
(+527/−38, 4 files: `AppConfig.kt`, `Main.kt`, `SelfTest.kt`,
`PcDockedWindow.kt`).

This doc is the per-part disposition of that commit on iOS.
Nothing here is faked: each part is LANDED, VERIFIED-ALREADY,
or N/A with the parameter reason.

## What landed

### O3 saved login profiles — LANDED

- `Linkpoint/LoginProfile.swift` (new) — `LoginProfile`
  (:54; `label` :68, `knownGridKeys` :73, `sanitized` :80,
  `sanitizedStart` :96) mirrors PC `PcLoginProfile`
  (AppConfig.kt) field-for-field: name + gridKey + customUrl +
  start, never a password — the schema has no credential field
  by construction. `upsertLoginProfile` (:113) /
  `removeLoginProfile` (:124) mirror PC Main.kt's helpers with
  the same rules (replace same name+grid in place, append new,
  blank names never save, remove deletes exactly the match).
  `LoginProfileStore` (:131; `load` :140, `save` :159) is the
  MacroPreferences pattern: one JSON array in UserDefaults
  (`linkpoint.loginProfiles`, 64-profile cap), fail-open load
  (corrupt blob → none, blank name dropped, unknown grid →
  Agni, unparsable start → `last` — never a throw).
  `sanitizedStart` translates PC `LoginClient.normalizeStart`
  through the shell's own `SlurlParser.parse` (which accepts
  the `uri:` form, SlurlParser.swift:169): `last` / `home`
  verbatim, a parseable `uri:` normalized to its canonical
  form, anything else → `last`.
- `Linkpoint/LoginView.swift` — the picker sits above the
  avatar-name row (PC §3 order): native Menu (:268,
  `login_profile_picker`) + Save (:283) + Remove (:288),
  44pt targets, all disabled while a login is in flight.
  `applyProfile` (:720) fills name/grid/start — never the
  password; `saveProfileFromForm` (:746) stores the form's
  current name + grid + start (the `start` state already holds
  the resolved value in every path); `removeSelectedProfile`
  (:758) deletes the selection and clears it.
- iOS translation, recorded explicitly: the picker has no
  custom-grid entry (SessionBridge.grids is the four grids +
  the DEBUG-only local grid), so a stored profile naming
  `custom` — or any unknown key — applies as Agni
  (`SessionBridge.grid(forKey:)` fail-open) while the stored
  `customUrl` is preserved in the profile. The per-account
  Keychain pieces the PC comment names (device id + MFA hash)
  already live in SessionBridge (Keychain, not UserDefaults)
  and are untouched by this cycle.

### O3 title LOGIN · 4010 — LANDED

- `loginScreenTitle` (LoginProfile.swift:38) = `LOGIN · 4010`
  (PC `LOGIN_SCREEN_TITLE`, O3 spec §3). On iOS the logo
  lockup stays the visual title (PR #7); the code sits under
  the version line (LoginView.swift:218) so the screen still
  carries its own code.

### O3 fullscreen-capable / 480 column cap — LANDED

- `loginFormColumnMaxWidth` = 480 (LoginProfile.swift:43) +
  pure `loginFormColumnWidth` (:48, PC `loginFormColumnWidth`
  verbatim: capped at 480, full width when narrower, never
  negative) + the view cap (LoginView.swift:614). iOS
  translation, recorded explicitly: the login IS fullscreen
  on iOS by form factor — a single scrolling column, safe-area
  aware — so there is no desktop window, no maximise control,
  no resizable frame. The cap is the whole of the §7 rule here;
  on a phone it never binds and the layout is unchanged.

### G-D1 diagnostics header surface — LANDED

- `Linkpoint/DiagnosticsSummary.swift` (new) —
  `diagnosticsSummaryLines` (:41) mirrors PC
  `diagnosticsSummaryLines` (Main.kt) line-for-line in values:
  version, grid, region (blank → "not connected"), queued bug
  reports + crash reports, asset cache limit
  (`bridge.cachePreferences.totalLimitMb` — the PC
  `cacheTotalLimitMb` half, same number, same unit), and the
  honest SimStats line: "NOT CONNECTED — the shared core has
  no SimStats surface yet, so nothing here is estimated."
  Two iOS translations, recorded explicitly: the log line
  reports the in-memory `DiagnosticsLogBuffer` line count
  (`DiagnosticsLog.buffer.size` / capacity 300) because iOS
  has no on-disk log file — no file name is invented; the
  renderer line reads "Filament on Metal (native shell)" and
  names the LWJGL/OpenGL bridge as the PC shell's.
- `DiagnosticsSummaryView` (:68) renders the lines; the region
  name comes from the presenting ConnectedView.
- `Linkpoint/LinkpointApp.swift` — the Diagnostics button
  (:385, `session_diagnostics_button`) sits beside Bug
  reports in ConnectedView's button list, opening the sheet
  (:484) on the same sheet-per-section pattern as Camera /
  Text Mode / Bug reports, refreshed on every open
  (`bridge.refreshDiagnosticsState()`). A sheet, not a desktop
  dialog — iOS has no analogue for `JOptionPane`.

## Verified-already (no code this cycle)

### O3 grid chips Aditi + Kitely — VERIFIED-ALREADY

`SessionBridge.grids` (SessionBridge.swift:1181-1190) has
carried all four — Agni / Aditi / OSgrid / Kitely, in the PC
picker order — since an earlier cycle, with the DEBUG-only
local-OpenSim entry appended after them; `grid(forKey:)`
fails open to Agni. `SlurlParser.matchKnownGridKey`
(SlurlParser.swift:193-208) already matches Aditi + Kitely
hosts, so SLurl grid switching (PC V-O3-6's `c74` half) holds
on iOS too. The PC commit only now adds the two chips to the
PC picker; iOS had them first.

## N/A on iOS (parameter reason, not a gap)

### O2 docked window default + maximised + live resize — N/A

A desktop window is not a thing iOS has: single-window
phone/tablet form factor, strict app lifecycle, no
maximise/restore/minimise, no resizable frame. There is
nothing to open maximised and no `resizeViewport` to feed —
SwiftUI lays the single window out on rotation / split-view
by itself. The in-window docked panels (DockedSessionWindow.swift,
cycle 125 O2) are the iOS translation of the docked model and
are untouched by this cycle; the docked-layout Settings
toggle (T125.1/T125.4, cycle 126) already defaults the
in-window shape per the stored flag. No desktop dock was
built, no "maximise" control was faked.

### O3 pack geometry — TRANSLATED, not copied

PC §4 takes the form's gaps/insets from the active layout
pack (`LpLayoutModel.geometryFor` + pack `spacingUnit`). iOS
has no per-screen geometry table: the login form's spacing
comes from the theme layout pack (`theme.layout.cornerMedium`
on the field corners, 16pt VStack spacing) — the same pack
tokens, the shell's own layout idiom. No hardcoded geometry
table was added, no PC insets were copied.

## Base follow-ups

None new. The SimStats surface is still missing in base
(B3.13, pre-existing) — the diagnostics line names that
honestly instead of estimating. Base-seed was read-only
reference this cycle (U-67 in flight there; the
Windows-loop Session 2 flag blocks base-seed ops) — no base
write, no claim, no suite run.

## Vectors

R46 (vectors.py): the PC target commit pinned (sha / parent /
tree / +527/−38 / 4 files / message), the trunk rules pinned
from the fetched blobs (`KNOWN_GRID_KEYS`, label format,
picker order, `LOGIN · 4010`, 480 cap, diagnostics wording),
the iOS files + pbxproj refs pinned, and the pure logic
transliterated (upsert/remove, fail-open load, column cap,
diagnostics lines — the PC V-O3-4 / V-O3-5 / V-O3-6 / V-O3-7
and modernization-vector values). Tree-mode run this cycle;
`--landed` fill follows the push.

## Verification

- All Swift files brace/paren/bracket-balanced by the
  scanner (`/tmp/swift_scan.py`, recreated this cycle —
  interpolation-aware); pbxproj structurally checked (all
  Swift files on disk have refs + build files; new ids
  `...60257`/`...60258` LoginProfile,
  `...60259`/`...60260` DiagnosticsSummary).
- No Xcode compile here — Apple proof pending. No live login
  leg — the profile store is session-local and the live leg
  belongs to the first-Xcode-build / Simulator run.
- OpenSim leg re-verified (service active, grid answering
  HTTP 404 on `http://127.0.0.1:9000/`).
- Disk 66 GB free (above the 55 GB floor); source-only, no
  downloads.

## Still open

- First Xcode build (framework module name + XCFramework
  link + `SlurlParser`/`Grid` interop pins); Simulator/device
  login + live profile round-trip on device; live diagnostics
  sheet observation in a connected session.
- PC login form has no start-location control — do NOT copy
  the omission (pre-existing note; iOS has the control since
  cycle 74).

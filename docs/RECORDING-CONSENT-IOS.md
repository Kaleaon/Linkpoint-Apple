# Recording-consent privacy flag — iOS (U-67, mirror cycle 22)

WolfViewer's "Don't include me in other people's recordings"
(7.2.5.113 "Space Dragon", 2026-11-25): a privacy preference + a
presence flag on the session. Other viewers that honour it show a
grey shape instead of the resident, name tag hidden; the recorder
is told how many nearby people opted out (a count, never names);
your own screen still shows everyone. The iOS piece translates the
Windows session-178 spec (`u67-recording-consent-spec.md`, §§0–14)
into iOS parameters — never a copy of the Windows/macOS code.

## What landed

- `Linkpoint/RecordingConsent.swift` — pure-Swift model + store:
  the polarity mapping (toggle ON ⇔ `recording_consent` false,
  stored default TRUE), the nearby ride-home row
  (`NearbyAvatarConsent`, nil = unknown, never fabricated), the
  opted-out count, the capture-mode grey-shape rule (mute-list
  HIDDEN first, then opted-out → SILHOUETTE, never self, unknown
  renders normally), name-tag suppression in capture only, chat
  bubbles always stay, the verbatim honest-limit sentence, the
  0.3f grey pin, and the per-account v1 file store
  (`recording-consent.txt` under
  `linkpoint/privacy/<grid>_<name>/`, key `recording_consent`).
- `Linkpoint/RecordingConsentView.swift` — the Privacy sheet
  (toggle + scope line + honest push-state line) and
  `RecorderPrivacyRow` (count pill + verbatim sentence), the
  recorder UI's Privacy row for the Director panel (U-66, M3)
  and the U-73 capture UI. The row is NOT mounted anywhere yet
  (D-U67-10 — no recorder exists in M2).
- `Linkpoint/SessionBridge.swift` — U-67 section: published
  consent + nearby snapshot + push result, `loadRecordingConsent`
  once per login (always, even for the default), `setRecordingConsentOptOut`
  (file + push seam), `pushRecordingConsent` (seam — see below),
  `refreshNearbyRecordingConsent` (seam), `captureRenderDecisionFor`
  + `isNameTagHiddenInCaptureFor` (the render-time rule the
  Filament view will call while capturing). Logout clears the
  session flag, the snapshot and the push result; the file
  survives (T17).
- `Linkpoint/LinkpointApp.swift` — Privacy button + sheet on the
  connected view, snapshot refresh on appear.
- `project.pbxproj` — both new files, fresh ids `...60095`–
  `...60098` above the verified max `...60094`.
- README status updated.

## Pin table (read live this cycle)

| Pin | Value | Source |
|---|---|---|
| Toggle default | OFF; stored `recording_consent` defaults TRUE | Spec §2.1, K-U67-3 |
| Polarity | Toggle ON ⇔ consent `false` ⇔ `lp_set_recording_consent(false)` | Spec §2.1 table |
| Scope line | "Other Linkpoint viewers that honour this show a grey shape instead of you in their recordings. Screen-recording programs outside the viewer can't be stopped." | Spec §2 |
| Honest-limit sentence (verbatim) | "Other screen-recording programs can't be stopped." | Spec §4, T20 |
| Count label | "`N` opted out nearby" — count only, never names | Spec §4, D-U67-1 |
| Grey value | `0.3f` (`jellyColor` for `DO_NOT_RENDER` / `MUTE_LIST`) | `RenderMode.kt:376`, T12 |
| Render cases | `RenderDecision` FULL / IMPOSTER / SILHOUETTE / HIDDEN | `RenderMode.kt:86-91` (read-only) |
| `JellyReason` | DO_NOT_RENDER / MUTE_LIST / TOO_COMPLEX / TOO_SLOW — no `RECORDING_OPT_OUT` yet | `RenderMode.kt:94-100` (read-only) |
| `NearbyAvatar` | `(id, name, x, y, z, distance)` — no consent field yet | `core/model/Models.kt:80` (spec K-U67-8) |
| C-ABI | 0 new names; freeze 152 stands | Spec §7 |
| Base remote | `f16bce33` = U-63 i18n claim only; no U-67 base half | Re-read fresh this cycle |
| Login push | Once per login, always, even for the default | Spec §2.2, T5 |
| Logout | Session flag cleared; file persists; next login re-pushes | Spec §2.2, T17 |
| Unknown | Absent = unknown, renders normally, never counts | Spec §3, D-U67-8 |
| Self row | Only row populated on SL/OpenSim; count can only be 0 or 1 today | Spec §3, D-U67-9/D-U67-11 |
| Voice | Untouched — flag never covers voice, never mutes voice | Spec §4, T9 |

## Seams (honest, not faked)

1. **Push seam** — `pushRecordingConsent()` returns
   `.pendingBase` with a session: B8.17 has not landed, so the
   core exposes no `lp_set_recording_consent` action and no
   session flag. The Privacy sheet's push-state line says the
   value is stored, not live. TODO(B8.17): replace the
   `.pendingBase` branch with the core call as the claim spells
   it.
2. **Nearby seam** — `refreshNearbyRecordingConsent()` leaves the
   snapshot empty: the `recording_consent` field does not exist
   on the core's nearby snapshot yet. The count pill honestly
   shows 0 until the field exists. TODO(B8.17): fill from the
   core's nearby snapshot on the existing cadence.
3. **Capture seam** — `captureRenderDecisionFor` is written for
   the Filament view to call while recording (U-73); no recorder
   exists yet, so no frame is ever greyed today. The
   `RenderDecision` case spellings are a first-Xcode-build pin
   (lowerCamelCase switch follows the tree's `teleportPhaseValue`
   pattern).
4. **No unified Settings screen** — the Privacy sheet hangs off
   the connected view (post-login only), the same pattern as
   Camera / Text Mode / LOD. A pre-login toggle has no UI home
   yet; the model handles the pre-login flip (T4) and the file
   path is the same.

## Deliberately not built

- No §12 open item decided: carrier standard (O-U67-1), field/key
  names as pinned by the claim (O-U67-2/O-U67-3 — this file
  RECOMMENDS `recording_consent`), grey4 exact value (O-U67-4),
  WolfViewer default (O-U67-5), U-43 notice link (O-U67-6).
- No server-side enforcement, no grid send in v1 (D-U67-7 — no
  wire form exists). No LSL surface, no chat/IM leak (§6.6).
- No person-row surface anywhere (D-U67-1): no RADAR badge, no
  Friends column, no chat header, no profile row.
- No live recording leg — U-73 capture does not exist yet; the
  grey-shape rule is verified against scripted vectors only.
- No macOS code; linkpoint-mac untouched. No base-seed touch
  (U-63 in flight there, flag-blocked).

## Test vectors

`hidden_files/test-vectors/cycle22-ios-u67-vectors.py` — T1–T20
translated from spec §9 (see the script header for the
per-vector mapping). **103/103 pass** (one script-caught fix
in-session: T13j's expectation — the spec orders mute-list HIDDEN
first, then opted-out → SILHOUETTE "whatever the live decision
would have been", so a non-mute live HIDDEN still greys; the
Swift was right, the vector was wrong).
`hidden_files/test-vectors/cycle22-ios-check.py` — proper Swift
scanner (strings with interpolation + comments handled): all 31
Swift files balanced, 0 errors; pbxproj — 78 definitions / 78
unique ids, 0 duplicated, 0 dangling, 0 unreferenced, 31 Sources
entries == 31 files on disk.

## Still open

First Xcode build (framework name + `RenderDecision` case
spellings + XCFramework link), Simulator/device login, live
login-push leg once B8.17 lands, Director recording panel (U-66,
M3) to host `RecorderPrivacyRow`, U-73 capture UI, U-43 notice
link joining the Privacy sheet when U-43 lands.

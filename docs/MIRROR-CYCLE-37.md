# Script dialogs + E-4 glint remainder — iOS mirror note (cycle 37)

## Result

**LANDED** — both mirror targets, shell-side, on
Kaleaon/Linkpoint-Apple remote main `614b5877` (code `56a02122`,
docs `614b5877`; remote chain `63fd52b3` → `56a02122` → `614b5877`;
local `074599c`, tree `415345d2`). The remote head was re-read
immediately before pushing (`63fd52b3`, unchanged since the
re-chain) and the remote tree was verified == the local parent tree
at every step — no push race; refs PATCHed; remote head re-read
after = `614b5877`.

Note on the chain: remote main had moved 6 commits ahead of
`4b4c648` while this cycle was in flight (Appetize CI track,
`ec3c6b48..63fd52b3` — first-Xcode-build error fixes). The leg
re-chained first: local sync commit `d613857` (tree `ea0c4c13` ==
remote `63fd52b3`'s tree, verified by `git write-tree`) carries the
6 remote files verbatim, so the code/docs pushes built on the true
remote tree and nothing was clobbered. The sync commit has no
remote twin (the push script parents the remote code commit on
`63fd52b3` directly) — the known chain-push artifact, same as
cycle 35's bug-reporting landing.

## What landed (Linkpoint-Apple only)

- `Linkpoint/ScriptDialog.swift` (new) — `ScriptDialog` (marker,
  254-byte cap, visible buttons, template numbers 190/191) +
  `ScriptDialogReply` (Low 191 Data block) +
  `ScriptDialogSendOutcome` (`.sent` / `.pendingCoreVerb` /
  `.refused`) + `ScriptDialogQueue` (cap 25 drop-oldest, answer
  validation, dismiss sends nothing).
- `Linkpoint/ScriptDialogView.swift` (new) — the dialog sheet:
  oldest first, wire-order button grid (3/row, answers by index),
  text field + Submit for text boxes, Ignore dismisses silently,
  pending/refusal footnotes.
- `Linkpoint/WaterGlint.swift` (new) — `WaterGlint` (×2 bind,
  probe mip, WATER_SPECULAR, punctual normal, GGX reference) +
  `cubemapLevels` (32-bit semantics) + `WaterGlintParameters` +
  `WaterGlintBinding` (uRoughness / uReflectionLod / uSpecular) +
  `WaterUnderwaterBinding` (the 7 underwater uniforms).
- `Linkpoint/SessionBridge.swift` — `scriptDialogs` published +
  `refreshScriptDialogs` (polls `session.offers`) /
  `answerScriptDialog` (base `respondToScriptDialog`) /
  `answerScriptDialogText` (validates, returns `.pendingCoreVerb`
  — O-SD-1) / `dismissScriptDialog` (`declineOffer`, local-only) /
  `clearScriptDialogs` (logout + next login); `waterGlintBinding` /
  `waterUnderwaterBinding` / `waterUnderwater` published, refreshed
  in `syncFilamentLights` (new optional light parameters), cleared
  in `clearLights()`.
- `Linkpoint/LinkpointApp.swift` — the dialog sheet over
  ConnectedView (oldest first; swipe-dismiss ignores) +
  `refreshScriptDialogs()` on appear.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — the three new
  files (`…D5/…D6`, `…D7/…D8`, `…D9/…DA`; 61 Swift files, ids
  unique, Sources == files on disk).
- `docs/SCRIPT-DIALOGS-IOS.md` (new parity spec: D-SD-1–10 /
  G-SD-1–2 / O-SD-1–4) + `docs/WATER-GLINT-IOS.md` (new parity
  spec: D-GL-1–7 / G-GL-1–3 / O-GL-1–3) + README (E-4 paragraph).

No `.mat` files were copied into this repo: the iOS renderer uses
the same compiled `.filamat` set as Android (README "Stack"), so the
trunk's `water.mat` / `underwater.mat` at committed `95f6a0fc` ARE
the pinned material sources; this chunk is the shell-side resolver +
binds + per-sync resolve. The rebuilt shared `.filamat` set is still
open (O-GL-1) — until it lands, the glint uniforms are undeclared in
the compiled set and there is no underwater material to swap to, so
the view must not push them yet (D-GL-6).

## Findings

- F393.1 — THE ANDROID LANDING'S WIRE NUMBERS ARE WRONG (found this
  cycle; the target itself, not a mirror gap): da6e1b062 numbers
  ScriptDialog / ScriptDialogReply Low 430 / Low 431, citing "the
  official message_template.msg". The template says Low 190 / Low
  191 (verified from `secondlife-skills-repo/sources/
  message_template.msg:4321` / `:4347`, primary source). The base
  agrees (190/191). A viewer listening on 430 never sees a real
  sim's dialog (sims send 190), and a reply sent as 431 is not the
  message the sim expects (191) — the Android landing cannot
  complete one live dialog exchange until its numbers are corrected
  to 190/191. Its own tests cannot catch this (FakeSim speaks the
  same wrong numbers on both ends). This iOS mirror follows the
  TEMPLATE (190/191) and the base, NOT the trunk's numbers. The
  coordinator owns the Android correction (two constants in the
  trunk's `Wire.kt`).
- F393.2 — The base already decodes ScriptDialog (Low 190) and
  routes it into the core offers flow (`onScriptDialog` →
  `PendingOffer.ScriptDialog`, mute-suppressed, omnifilter
  auto-answer first; `respondToScriptDialog` sends the reply) — so
  the iOS shell reads dialogs from `session.offers` and answers
  through it, instead of owning a second wire decode. The base's
  decode layout is field-identical to the trunk's and the template's.
- F393.3 — The base has NO text-box reply verb (O-SD-1): its
  `respondToScriptDialog` reads the label from the offer's buttons,
  and for a text box that button IS the marker string — sending it
  would hand the script "!!llTextBox!!" as the typed text. Valid
  text-box answers return `.pendingCoreVerb` and stay queued.
- F393.4 — The base offer drops the owner's joined name and the
  image id (O-SD-2): a dialog built from an offer has `ownerName =
  ""` (shown as "—") and `imageId = nil`, never a guessed name or a
  made-up id. `fromId` is NOT taken as the owner id (it falls back
  to the object itself when the grid sent no owner).
- F393.5 — The bridge NEVER calls `acceptOffer` for a dialog: the
  core's accept path answers button 0 unconditionally.
- F393.6 — `cubemapLevels` uses 32-bit leading-zero semantics
  (`Int32(size).leadingZeroBitCount`): a 64-bit count would return
  −25 levels for the 64px cubemap. Pinned by vector G3.
- F393.7 — F383.2 still open and owner-blocked (base file = U-67
  in-flight work; Swift file = this cycle's tree until this landing
  closes — the stale-KDoc lines were not touched here; the fix
  belongs to a follow-up once the owners clear).
- F393.8 — OpenSim leg re-verified — service active, grid answering
  HTTP 404.

## Verification

- `cycle37-ios-script-dialogs-glint-vectors.py` — 67/67 pass
  (first run 65/67 — two harness bugs fixed in-session, sources
  right in both: the enum-case declaration has no leading dot; the
  pbxproj Sources check must count distinct names, each file
  appearing twice): SD1–SD20 (template numbers 190/191 asserted
  against the template file itself, marker + 254-byte cap incl.
  multi-byte UTF-8, queue cap-25 drop-oldest, bridge + view wiring)
  + G1–G25 (all 11 `WaterGlintTest` goldens transliterated in
  float64 Python — GGX overhead 1942.8094, rough 0.039789, angled
  0.000670/0.000586/0.000503 — plus the 5 + 4 material-test
  identifier pins against `water.mat` / `underwater.mat` at
  95f6a0fc, the bind + swap pins) + pbxproj (61 Swift files, ids
  unique, Sources == files on disk) + Swift balance with the proper
  scanner on all five touched files + OpenSim 404.
- Neighbour regression: `cycle30-ios-u65-vectors.py` 155/155, no
  drift (the `syncFilamentLights` signature extension is
  backwards-compatible — three optional parameters, all defaulted).
- No Xcode compile — Apple proof pending. No live dialog / glint /
  underwater leg — Joe-gated. No suite run (U-67 in flight in base).

No base-seed writes (U-67 in flight there; this leg needed none —
the base dialog half already exists). No WORK-QUEUE claim (O-SD-1 /
O-SD-2 are base follow-ups, recorded not claimed). Design doc NOT
edited. MIRROR-STATE.md NOT edited (coordinator owns it). **Disk:**
52–53 GB free at start and end (BELOW the 55 GB floor; no downloads
by this session — source-only reads + API reads). Apple-side status
UNVERIFIED-ON-APPLE.

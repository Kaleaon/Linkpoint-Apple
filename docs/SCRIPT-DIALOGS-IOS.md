# Script dialogs — iOS parity spec (mirror cycle 37)

## What this piece is

The iOS shell-side piece of script dialogs (llDialog / llTextBox):
the `ScriptDialog` model, the `ScriptDialogReply` payload, the
cap-25 drop-oldest queue, the bridge wiring through the core's
offers flow, and the SwiftUI sheet — over the Android trunk's
script-dialog landing (Kaleaon/Linkpoint-Android remote main
`da6e1b062`) and linkpoint-base's already-landed decode + offers
routing. One bounded chunk: model + queue + bridge + view, no live
dialog leg (Joe-gated).

## Base / trunk surface (read 2026-12-01)

| Item | Source | iOS mirror |
|---|---|---|
| ScriptDialog Low 190, ScriptDialogReply Low 191 | `message_template.msg:4321` / `:4347` (the official template — the primary source) | `ScriptDialog.messageNumber` / `.replyMessageNumber` (190/191) |
| ScriptDialog decode: Data block (ObjectID, FirstName V1, LastName V1, ObjectName V1, Message V2, ChatChannel S32, ImageID) + Buttons Variable (ButtonLabel V1 each) + optional OwnerData | Template + base `Messages.kt:1546-1560` + trunk `Messages.kt` (da6e1b062) — field-identical in all three | The base decodes; the shell never re-decodes. The layout is pinned here so the mapping is checkable |
| ScriptDialogReply builder: AgentData + ObjectID + ChatChannel S32 + ButtonIndex S32 + ButtonLabel V1, reliable | Template + base `Messages.kt:665-675` + trunk `Messages.kt` — field-identical | `ScriptDialogReply` (the Data block; AgentData comes from the live session at send time) |
| `onScriptDialog` → `PendingOffer.ScriptDialog`, mute-suppressed, omnifilter auto-answer first | Base `ViewerSession.kt:1783-1792` | `SessionBridge.refreshScriptDialogs()` polls `session.offers` |
| `respondToScriptDialog(offer, buttonIndex)` sends the reply; label from the offer's buttons | Base `ViewerSession.kt:4879-4884` | `SessionBridge.answerScriptDialog` calls it, then refreshes |
| `declineOffer` on a dialog is local-only (sends nothing) | Base `ViewerSession.kt:4873-4874` | `SessionBridge.dismissScriptDialog` calls it |
| Model: marker, 254-byte cap, visible buttons | Trunk `Models.kt` (da6e1b062) | `ScriptDialog` (verbatim) |
| Queue cap 25 drop-oldest; cleared on connect | Trunk `ViewerSession.kt` (da6e1b062) + React `interactions.ts` | `ScriptDialogQueue` (cap 25) + clear on login/logout |
| Answer rules: bad index / textbox-via-button / empty text / overlong text refused, dialog stays queued | Trunk `ViewerSession.kt` + `ScriptDialogTest.kt` | `ScriptDialogQueue.replyForButton` / `.replyForText` |
| Card: object name, owner, message, wire-order button grid (3/row), text field + Submit, Ignore | Trunk `InfoScreens.kt` `ScriptDialogCard` + `Root.kt` | `ScriptDialogView` sheet over ConnectedView |

## The wire-number correction (F393.1)

The Android landing da6e1b062 numbers the messages Low 430 / Low
431, citing "the official message_template.msg". The template says
Low 190 / Low 191 (verified from
`~/workspace/secondlife-skills-repo/sources/message_template.msg`
:4321 / :4347 this cycle). The base agrees (190/191,
`Wire.kt:126-127`). A viewer listening on 430 never sees a real
sim's dialog (sims send 190), and a reply sent as 431 is not the
message the sim expects (191) — the Android landing cannot complete
one live dialog exchange until its numbers are corrected to 190/191.
The trunk's own tests cannot catch this: its FakeSim speaks the same
wrong numbers on both ends. This iOS mirror follows the TEMPLATE
(190/191) and the base, NOT the trunk's numbers. The coordinator owns
the Android correction (two constants in the trunk's `Wire.kt`); this
leg does NOT touch the Android repo. Parity claim, stated honestly:
iOS and base agree with the template; Android does not (yet).

**Verified against the authoritative master template, Dec 1 ~15:04
CST (follow-up to the macOS leg's F37.1, which reported the same
discrepancy independently):** fetched
`secondlife/master-message-template` `message_template.msg` live from
GitHub (master, commit `9e1954e67f9ff99e0a6335457cda92a9f84a02a1`,
file SHA `f2f146f9b42163c0ffb4980ae0f19e9fd6a7f19b`) — the repo whose
README states it is "the official public description [of] all of the
UDP messages the SL service uses" and that messages not agreeing with
it "will be dropped". It reads verbatim:

- `ScriptDialog Low 190 Trusted`
- `ScriptDialogReply Low 191 NotTrusted`
- `LargeGenericMessage Low 430 NotTrusted`
- `ObjectBypassModUpdate Low 431 NotTrusted`

Zero occurrences of `ScriptDialog Low 430` or `ScriptDialogReply Low
431` anywhere in the file. Two independent local copies agree
word-for-word (the skills-repo copy above, and the viewer copy at
`~/workspace/linkpoint-u25/viewer/message_template.msg`), so the
local copies are faithful to the master — the trunk's numbers are the
outlier. Note the trunk commit da6e1b062 contains NO
`message_template.msg` file at all: its "per the official
message_template.msg" cites a template that is not in its own tree.
430/431 are the last two Low numbers in the v2.0 template (header:
"Low: 431"), which is consistent with the author having taken the
tail-end numbers by mistake. **This iOS leg landed with 190/191 and
never used 430/431 — no fix is owed on the iOS side.**

## Decisions (D-SD)

- D-SD-1 — Wire numbers are the template's 190/191 (F393.1). The
  trunk's 430/431 is a bug in the target, not a difference to mirror.
- D-SD-2 — The shell never decodes ScriptDialog itself. The base
  decodes (Low 190) and routes into `session.offers`; the shell polls
  that flow (`refreshScriptDialogs`, the `refreshFilterLog` idiom) and
  maps ScriptDialog offers into its queue.
- D-SD-3 — The shell queue caps at 25, drop-oldest (React's rule,
  the trunk's `MAX_PENDING_DIALOGS`). The base offers flow itself is
  uncapped; the cap is applied at the mapping, a deliberate
  difference from the base.
- D-SD-4 — Button answers go through the base verb that exists
  (`respondToScriptDialog`). The bridge NEVER calls `acceptOffer`
  for a dialog: the core's accept path answers button 0
  unconditionally, which would answer the wrong button whenever the
  user picked another.
- D-SD-5 — A text-box answer is validated and built, then returned
  as `.pendingCoreVerb` (O-SD-1): the base has no text-box reply
  verb yet, and its `respondToScriptDialog` would send the marker
  string itself as the "typed text". The dialog stays queued; the
  view says the reply is ready and waiting on the core verb. No
  text-box reply leaves this shell today, and the view never claims
  it did.
- D-SD-6 — Dismissing is local-only (`declineOffer` on a dialog
  sends nothing — the viewer's ignore path). A swipe-dismiss of the
  sheet is the same ignore.
- D-SD-7 — The dialog sheet shows the oldest first, one at a time
  (the teleport-progress sheet's binding idiom). Answering or
  ignoring surfaces the next.
- D-SD-8 — The queue is in-memory only, cleared on logout and on the
  next login (the trunk's connect-clear). Dialogs are NOT persisted.
- D-SD-9 — The base offer drops the owner's joined name and the
  image id (O-SD-2): a dialog built from an offer has `ownerName =
  ""` (shown as "—") and `imageId = nil` — never a guessed name or
  a made-up id. `fromId` is NOT taken as the owner id (it falls back
  to the object itself when the grid sent no owner); only the offer's
  own `ownerId` is used.
- D-SD-10 — Buttons answer by wire-order INDEX, not by label — two
  buttons may share a label, and the sim hears the index.

## Gaps carried (G-SD)

- G-SD-1 — No live dialog leg: no scripted object has been driven
  on the live grid from this shell (Joe-gated). The queue + view +
  bridge are verified by vectors only.
- G-SD-2 — No Xcode compile here (UNVERIFIED-ON-APPLE). The
  `session.offers.value` read, the `PendingOfferScriptDialog`
  subclass spelling, and the `Uuid` → String conversion are
  TODO(first-Xcode-build) pins in the bridge, not guessed facts.

## Open items (O-SD)

- O-SD-1 — Base text-box reply verb: `respondToScriptDialogText
  (offer, text)` (or a label override on the existing verb). Until
  it lands, text-box replies stay `.pendingCoreVerb`. Base
  follow-up, not this chunk; no WORK-QUEUE claim made here (U-67 in
  flight in base).
- O-SD-2 — Owner-name / image-id exposure on the base offer (or an
  `Incoming.ScriptDialog` exposure): the offer carries neither, so
  the sheet cannot show the owner name or the dialog image. Base
  follow-up, not this chunk.
- O-SD-3 — A live StateFlow collector for offers (the follow-up to
  the polling idiom, same as the filter log's).
- O-SD-4 — The Android 430/431 correction (F393.1, coordinator's).

## iOS parameters

- Touch input, single-window phone/tablet form factor, safe areas /
  notch: the dialog is a sheet over ConnectedView, never a floating
  window; the button grid is three to a row, tappable at phone size.
- Strict app lifecycle: the queue is in-memory only (D-SD-8); no
  background execution, no persistence.
- Sandbox: pure model + queue, no I/O.
- Unknown values are shown as "—", never invented (repo
  FAKE_DATA_POLICY, carried from the trunk).

## Test vectors

Vectors live in
`hidden_files/test-vectors/cycle37-ios-script-dialogs-glint-vectors.py`
(SD1–SD20). SD1–SD6 transliterate the trunk's `ScriptDialogTest`
wire/model tests (decode layout pins against the template + base,
reply construction, marker semantics, 254-byte cap incl. multi-byte
UTF-8); SD7–SD12 pin the queue (arrival order, cap-25 drop-oldest,
dedupe on re-poll, dismiss, answer validation); SD13–SD20 pin the
bridge + view wiring (poll mapping, `acceptOffer` never used for
dialogs, text-box `.pendingCoreVerb`, logout/login clear, sheet
binding, button-index answering, pbxproj Sources 61 == 61 Swift
files). The template-number check (SD1) asserts 190/191 against the
template file itself — it fails against the trunk's 430/431 by design.

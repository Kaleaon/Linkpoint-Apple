# L$ Payment Modal — iOS mirror (cycle 77)

The SwiftUI mirror of the Android trunk's confirmed L$ payment
modal (Kaleaon/Linkpoint-Android remote main `a5a82c21`, Merge PR
#3, 2026-12-02T20:56:51Z, "feat(payments): add confirmed L$ payment
modal, PayPriceReply support, and tappable balance notices").
Reference: official viewer `llfloaterpay.cpp` / `llpayinfo.h`.

## What landed

- `Linkpoint/LindenPaymentModal.swift` (NEW) — the Swift model
  (`PaymentTarget`, `ObjectPayPrice`, `PaymentValidationResult`,
  `PaymentValidator`, `PaymentDirection`, `PaymentStatus`,
  `PaymentNotice`, `PaymentSubmissionResult`,
  `PaymentPayPriceOutcome`, `LindenPaymentModalDefaults`), the
  `LindenPaymentView` confirmed-payment sheet (ENTRY → CONFIRM)
  and the `BalanceAndPaymentsView` balance + notices sheet.
- `Linkpoint/SessionBridge.swift` — payment surface:
  `lindenBalance`, `paymentNotices`, `paymentTarget`, `selfId`,
  `openPaymentModal` / `dismissPaymentModal`,
  `refreshLindenBalance`, `requestObjectPayPrice`
  (`.pendingCoreVerb`), `paymentOwnerName` (nil),
  `submitConfirmedPayment` (`.transferGated`), `clearPaymentState`
  on login/logout.
- `Linkpoint/LinkpointApp.swift` — ConnectedView "L$ Balance"
  button (`topbar_balance_pill`), the balance sheet mount, and the
  payment sheet mount on `bridge.paymentTarget`.
- `Linkpoint/TextModeView.swift` — "Pay" button per nearby-object
  row (full-id-gated), presenting the payment sheet locally.
- `Linkpoint.xcodeproj/project.pbxproj` — ids `...6014B` /
  `...6014C` (live max `...6014C`).

## Findings

- F77.1 Target verified: `a5a82c21` (parents `c5522739` +
  `68f1c3a2`, tree `52308d22`). All trunk blobs re-fetched from
  the committed remote and SHA-verified by recomputation (see
  vectors R1).
- F77.2 The PR is a **16-file** change, not the 10-file subset in
  the brief — the merge commit's API file list was truncated.
  Full list resolved from the recursive tree of `a5a82c21`
  (truncated=False): LindenPaymentModal.kt,
  LindenPaymentModalTest.kt, LindenPaymentTest.kt (core test),
  ViewerSession.kt, Models.kt, Messages.kt, Wire.kt,
  SceneStore.kt, MockGrid.kt, ViewerHost.kt, AreaSearchPanel.kt,
  InfoScreens.kt, PeopleScreens.kt, Root.kt,
  WorldActionSheet.kt, strings.xml.
- F77.3 The payment model types (`ObjectPayPrice`,
  `PaymentValidator`, `PaymentValidationResult`, `PaymentNotice`,
  `PaymentDirection` / `PaymentStatus`,
  `PaymentSubmissionResult`) are ALL NEW in PR #3 (Models.kt
  +145) — the brief's "pre-existing in trunk core" was WRONG.
  Parent Models.kt (689 lines) had zero payment lines
  (Android-leg-verified). They are trunk-core types, NOT
  linkpoint-base types.
- F77.4 Wire + send shape (trunk ViewerSession.kt at target,
  re-read + hash-verified): RequestPayPrice Low 161 /
  PayPriceReply Low 162; MoneyTransferRequest Low 311 (txType
  5001 gift / 5008 pay-object); MoneyBalanceRequest Low 313
  (Android-leg-verified). `requestObjectPayPrice` sends
  ObjectPropertiesFamily (Medium 5) + RequestPayPrice (Low 161)
  with a 4 s timeout and resolves the owner first
  (knownOwnerId / scene / objectOwners + UUIDNameRequest).
  `submitConfirmedPayment` is the ONLY sender of
  MoneyTransferRequest (and refreshes the balance right after);
  the old `payObject` is re-gated through it (throws
  IllegalArgumentException on a local rejection).
- F77.5 **Trunk test contradiction (coordinator's attention):**
  `LindenPaymentModalTest` asserts WorldActionSheet contains no
  `session.payObject(` — but the committed WorldActionSheet.kt
  :502 still calls it inside the `showPay` inline drawer (a live
  toggle, :353–355). The call is now *validated* (payObject
  routes through submitConfirmedPayment) but still
  *unconfirmed*: a single tap sends a valid payment with no
  ENTRY → CONFIRM step. The trunk test as committed fails
  against the committed file. iOS does NOT copy this: the Text
  Mode Pay button opens the confirmed sheet only, and the
  bridge never calls a pay verb directly.
- F77.6 Balance rule order (load-bearing, trunk
  `PaymentValidator.validate`, implemented in the same order):
  self-transfer → object payability → amount null/invalid →
  balance null → over-balance → Valid.
- F77.7 Base surface (linkpoint-base, read-only; U-67 in flight):
  HAS the wire numbers, `Money.kt` codes + flags, the
  MoneyTransferRequest codec, `payResident` / `payGroup` /
  `payObject` / `transferMoney` with the money-safety rules, and
  `balance` + `refreshBalance()`. LACKS `ObjectPayPrice`,
  `PaymentValidator`, `PaymentNotice`, `requestObjectPayPrice`,
  `submitConfirmedPayment`, and a `paymentNotices` feed — so
  this shell carries its own Swift model and the bridge gates
  both verbs (O-PAY-1).
- F77.8 iOS entry points: ConnectedView "L$ Balance" button (no
  top bar exists yet — D77.6); Text Mode "Pay" per object row
  (full-id-gated); balance-notice tap (wired, store empty until
  the base feed lands). People/profile has NO iOS view yet, so
  no resident entry point exists in the shell — the
  `bridge.paymentTarget` API is ready for it (O-PAY-3).
- F77.9 OpenSim was DOWN at ~15:33 CST (curl 000, service
  inactive) — restored via `opensim-instance/ensure-running.sh`
  (service `active`); the vectors R5 probe ran after the
  restore.
- F77.10 /tmp was wiped between turns (the `c77-payment` fetch
  dir vanished) — the ViewerSession blob was re-fetched and its
  hash re-verified (`5d3d1571…`) before the F77.4 read. Keep
  trunk evidence under `~/workspace` for multi-turn legs, not
  /tmp.

## Decisions

- D77.1 One file (`LindenPaymentModal.swift`) for model +
  defaults + both sheets, mirroring Android's single-file
  modal + balance dialog.
- D77.2 Digits-only means ASCII digits: the trunk's
  `sanitizeDigitsInput` keeps Unicode digits but its
  `parsePositiveAmount` (`toIntOrNull`) rejects them — the Swift
  filter drops non-ASCII digits one step earlier, same
  validation outcome.
- D77.3 `.transferGated` is the iOS-shell addition to
  `PaymentSubmissionResult`: the trunk sends on confirm, but
  this shell's live transfers are Joe-gated — a valid draft is
  held and nothing is sent. The bridge NEVER calls
  `payResident` / `payObject` / `transferMoney`.
- D77.4 `.pendingCoreVerb` for the pay-price request: the base
  has no `requestObjectPayPrice` verb, so the sheet shows the
  honest load-failed state with a retry; object presets stay
  hidden until the verb lands.
- D77.5 Owner name is nil / "—" when unknown — never invented
  (O-PAY-2).
- D77.6 Balance pill → ConnectedView "L$ Balance" button: iOS
  has no top bar yet; the button shows the balance when known,
  "L$ —" until the first MoneyBalanceReply.
- D77.7 One modal at a time: Text Mode and the balance sheet
  present the payment sheet locally from inside their own sheet
  (a presenter-mounted sheet would not surface while another
  sheet is up — the teleport-progress note in LinkpointApp).
  `bridge.paymentTarget` stays the API for entries that live
  outside sheets.
- D77.8 Notices are a local-only store, tappable rows when they
  name a target; empty (honestly) until the base feed lands.
- D77.9 No People/profile Pay entry yet — no iOS People view
  exists to host it (O-PAY-3).
- D77.10 Balance read is `session.balance.value_ as? NSNumber`
  (Kotlin `Int?` exports as `NSNumber?` per the SessionBridge
  handler idiom) — pinned for the first Xcode build (T77.1).

## Cycle 86 — PR #18 group-owned owner resolution (2026-12-02)

Mirror of Android merge `15ea10ce` ("fix(payments): resolve PR
#3 post-merge regressions cleanly against latest main", parents
`6f17fea9` + `663ab92c`, tree `2afd49a8`; merge diff vs first
parent = 3 files: `WorldActionSheet.kt` +1/−1,
`ViewerSession.kt` +9/−4, `LindenPaymentTest.kt` +65). All
three trunk blobs SHA-verified (vectors R14).

What landed (shell-local only — no base touch, U-67 in flight):

- `GroupOwnedObjectOwnerResolver` (NEW in
  `LindenPaymentModal.swift`) — pure mirror of the trunk's
  `knownObjectOwnerName` / `resolveGroupNameOrNull` /
  `requestGroupNames` as PR #18 left them: zero-UUID owner
  fallback (`resolveOwnerId`), group-name resolution
  (reply-fed map, then membership list; blank / "—" counts as
  unknown), the payment-confirmation owner label
  ("Group-owned" until the name arrives, "<Group Name>
  (Group)" after), and the `requestGroupNames` demand
  selection (non-zero, unknown, not already requested,
  distinct, first-seen order; 50 per request).
- `PaymentTarget.objectTarget(...)` — object pay-target
  construction through the zero-UUID fallback (the
  `WorldActionSheet.kt` delta). The Text Mode Pay button uses
  it; both ids are nil there today (the base `SimObject`
  carries no owner id — BF-86-2).
- `SessionBridge` — shell-local `_objectOwners` /
  `_groupOwnedObjects` / `groupNames` / `requestedGroupNames`
  equivalents; `paymentOwnerName(for:)` now resolves through
  the resolver instead of returning nil; `noteGroupOwnedObject`
  / `noteObjectOwner` / `requestGroupNamesIfNeeded` are the
  ObjectProperties / ObjectUpdate arm hookups (no live call
  site until the base exposes the owner feed — BF-86-2); the
  membership list feeds `groupNamesById` in `refreshGroupChat`.
- Doc correction: the pay-price request is
  RequestObjectPropertiesFamily (Medium 5) → ObjectPropertiesFamily
  reply **Medium 10** (PR #18's doc fix; base `Wire.kt` agrees).

Findings:

- F86.1 **Trunk Wire.kt contradicts its own PR #18 doc fix:**
  trunk `Wire.kt` still pins `ObjectPropertiesFamily =
  medium(9)` while the PR #18 doc says Medium 10 and base
  `Wire.kt` pins `medium(10)`. iOS pins the base's Medium 10
  (the base is the authority under this shell). The trunk's
  `medium(9)` needs a trunk-side ruling — recorded, not
  papered over.
- F86.2 **The brief's "base already has UUIDGroupNameRequest
  Low 237/238" was WRONG.** Base-seed `Wire.kt` has only
  `UUIDNameRequest`/`Reply` Low 235/236 — no 237/238, no
  `requestGroupNames`, no `groupNames` feed, no
  `knownObjectOwnerName` / `objectOwners` / `groupOwnedObjects`.
  Cycle-82's B82-4 said only that the base "has the messages"
  (the group-notice wire + `AgentGroupDataUpdate` feeds) — the
  on-demand group-name request was never there. Recorded as
  BF-86-1; the shell records demand and sends nothing.
- F86.3 The PR #18 fix itself: group-ownership is tested on
  the OBJECT id, not the owner id — the pre-PR #18
  `knownObjectOwnerName` (`ownerId in _groupOwnedObjects`)
  mislabelled any object whose owner id happened to be a
  group-owned object's id. The iOS resolver pins this with a
  regression vector (R14.3).
- F86.4 The trunk's `_knownNames.value = HashMap(names)` →
  `names.toMap()` hunk is a Kotlin-idiom no-op with no Swift
  counterpart — noted, not ported.
- F86.5 The trunk test's wire layout (ObjectPropertiesFamily
  body: OwnerID nil + GroupID set; `UUIDGroupNameReply` with
  "Creators Guild") is mirrored behaviourally in R14, not as
  wire bytes — iOS has no packet path to inject (no live-socket
  MockGrid tests in this sandbox).

## Base follow-ups (recorded, NOT claimed — U-67 in flight)

- O-PAY-1: linkpoint-base commonMain payment package —
  `ObjectPayPrice` + `PaymentValidator` + `PaymentNotice` +
  `PayPriceReply` decode + `requestObjectPayPrice` +
  `submitConfirmedPayment` + `paymentNotices` feed. The shell
  wrappers then thin out to it.
- O-PAY-2: `knownObjectOwnerName` / `objectOwners` feed for the
  owner line (today "—" for non-group objects; group-owned
  objects resolve shell-locally since cycle 86).
- BF-86-1: base `UUIDGroupNameRequest` / `UUIDGroupNameReply`
  (Low 237/238, trunk `Wire.kt` :131–132) + `requestGroupNames`
  + `groupNames` feed + `UUIDGroupNameReply` decode — the
  shell records demand (`requestGroupNamesIfNeeded`) and sends
  nothing until this lands.
- BF-86-2: base ObjectProperties / ObjectUpdate owner feed —
  `objectOwners` + `groupOwnedObjects` + `knownObjectOwnerName`
  in commonMain, and an owner id on the scene object (base
  `SimObject` has none) so the Text Mode Pay site can pass a
  real `objectOwnerId` into `PaymentTarget.objectTarget`. The
  bridge's `noteGroupOwnedObject` / `noteObjectOwner` are the
  hookup points.
- BF-86-3: trunk `Wire.kt` `ObjectPropertiesFamily = medium(9)`
  vs base `medium(10)` + PR #18 doc (F86.1) — needs a
  trunk-side ruling on the true reply number.
- BF-86-4: base `knownNames` agent-name feed — the resolver's
  `knownAgentNames` is `[:]` on iOS today, so non-group
  objects still resolve to nil.
- O-PAY-3: iOS People/profile view (Friends/Radar) to host the
  resident Pay entry.

## First-Xcode-build items

- T77.1 Pin the `session.balance.value_` NSNumber cast and the
  `session.refreshBalance()` export against the built
  framework's generated header.
- T77.2 Pin the `PaymentTarget` Identifiable sheet + the nested
  sheet presentations (Text Mode, balance sheet) on device.
- T77.3 Number-pad keyboard + 44 pt targets on device.
- T77.4 Live-transfer leg (Joe-gated): flips `.transferGated`
  to the real submit through the base's
  `submitConfirmedPayment` — vectors only until then, no real
  L$ moves in this milestone.

## Still open

- **Grid-scoped transfers & live commerce wiring landed:**
  - `LindenTransferGridPolicy` enables confirmed L$ transfers by default on OpenSim and local/test grids while keeping Agni and Aditi gated behind the explicit maintainer compile flag (`LINKPOINT_ENABLE_LIVE_LINDEN_TRANSFERS`).
  - `SessionBridge` now collects `session.transactionHistory.entries` (`MoneyBalanceReply` ledger) into `CommerceInventoryStore.paymentNotices`, collects `session.nameStore.names` and `session.groups` for resident and group-owned object owner resolution, and bridges `session.requestObjectProperties` + `session.resolveNames` for live sale metadata in `ObjectInteractionSheetView` -> `ObjectBuySheetView`.
- **Remaining `linkpoint-base` upstream verbs (not yet exported at pinned `linkpoint-base.rev`):**
  - `requestObjectPayPrice` (`PayPriceReply` Low 162 decode) — `CommerceInventoryStore.requestObjectPayPrice` is async and callback-ready (`onRequestObjectPayPrice`), returning `.pendingCoreVerb` until exported.
  - `requestTaskInventory` and `buyObjectAsync` — `CommerceInventoryStore.requestTaskInventory` / `buyObject` are callback-ready (`onFetchShoppingTaskInventory`, `onBuyObject`), returning honest capability feedback until exported.
  - `UUIDGroupNameRequest` / `UUIDGroupNameReply` (Low 237/238) for non-member group names.

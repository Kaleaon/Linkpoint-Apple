# Mirror cycle 86 — iOS leg — PR #18 group-owned owner resolution

Target: Android merge `15ea10ce3bf7769ab3c2d9531bea8027886c340f`
("fix(payments): resolve PR #3 post-merge regressions cleanly
against latest main", parents `6f17fea9` + `663ab92c`, tree
`2afd49a87989a96371ca20f3658f19a80da18edd`, merged
2026-12-03T03:27:27Z). Merge diff vs first parent verified via
the GitHub API (compare `6f17fea9...15ea10ce`, ahead 9, behind
0): 3 files — `WorldActionSheet.kt` +1/−1,
`ViewerSession.kt` +9/−4, `LindenPaymentTest.kt` +65. All three
trunk blobs SHA-verified (vectors R14).

## What landed

- `Linkpoint/LindenPaymentModal.swift` — NEW pure
  `GroupOwnedObjectOwnerResolver` (zero-UUID owner fallback,
  group-name resolution with membership fallback, the
  "Group-owned" → "<Group Name> (Group)" confirmation label,
  `requestGroupNames` demand selection) + `PaymentTarget
  .objectTarget(...)` factory applying the zero-UUID fallback;
  header doc corrected to ObjectPropertiesFamily reply
  Medium 10.
- `Linkpoint/SessionBridge.swift` — shell-local
  `objectOwners` / `groupOwnedObjectIds` / `groupNamesById` /
  `requestedGroupNames`; `paymentOwnerName(for:)` now resolves
  through the resolver; `noteGroupOwnedObject` /
  `noteObjectOwner` / `requestGroupNamesIfNeeded` are the
  ObjectProperties / ObjectUpdate arm hookups (no live call
  site until the base exposes the owner feed — BF-86-2);
  membership list feeds `groupNamesById` in `refreshGroupChat`.
- `Linkpoint/TextModeView.swift` — Pay button builds the
  target through `PaymentTarget.objectTarget(...)` (both ids
  nil today — the base `SimObject` carries no owner id).
- `docs/PAYMENTS-IOS.md` — cycle-86 section + BF-86-1…BF-86-4.

## Findings

- F86.1 Trunk `Wire.kt` still pins `ObjectPropertiesFamily =
  medium(9)` while the PR #18 doc says Medium 10 and base
  `Wire.kt` pins `medium(10)`. iOS pins the base's Medium 10.
- F86.2 The brief's "base already has UUIDGroupNameRequest
  Low 237/238" was WRONG: base-seed `Wire.kt` has only
  `UUIDNameRequest`/`Reply` Low 235/236 — no 237/238, no
  `requestGroupNames`, no group-name feed, no
  `knownObjectOwnerName` / `objectOwners` / `groupOwnedObjects`.
  Recorded as BF-86-1; the shell records demand and sends
  nothing.
- F86.3 The PR #18 fix itself: group-ownership is tested on
  the OBJECT id, not the owner id (regression vector R14.3b).
- F86.4 The trunk's `HashMap(names)` → `names.toMap()` hunk is
  a Kotlin-idiom no-op — noted, not ported.
- F86.5 The trunk test's wire layout is mirrored behaviourally
  in R14, not as wire bytes (no packet path in this sandbox).
- F86.6 Disk 53 GB free (BELOW the 55 GB floor; source-only,
  no downloads; already reported once — do not re-report).

## Divergences (recorded, not papered over)

- D86.1 Group-name resolution is shell-local (membership
  list), not a `UUIDGroupNameReply`-fed map — BF-86-1.
- D86.2 `paymentOwnerName` has no agent-name feed
  (`knownAgentNames` is `[:]`) — non-group objects still
  resolve to nil — BF-86-4.
- D86.3 No live ObjectProperties / ObjectUpdate call sites for
  the note functions — BF-86-2.
- D86.4 No `requestGroupNames` send — BF-86-1.

## Base follow-ups (recorded, NOT claimed — U-67 in flight)

- BF-86-1: base `UUIDGroupNameRequest` / `UUIDGroupNameReply`
  (Low 237/238) + `requestGroupNames` + `groupNames` feed.
- BF-86-2: base ObjectProperties / ObjectUpdate owner feed
  (`objectOwners` + `groupOwnedObjects` +
  `knownObjectOwnerName`) + an owner id on the scene object.
- BF-86-3: trunk `Wire.kt` `medium(9)` vs base `medium(10)` +
  PR #18 doc — needs a trunk-side ruling.
- BF-86-4: base `knownNames` agent-name feed.

## Verification

Cycle-86 iOS vectors tree-mode: **508/0/1 ALL PASS** (1 pending =
superseded R7 pin; R14 covers the PR #18 merge file list +
SHA-verified trunk blobs, the new trunk test behaviourally, the
zero-UUID fallback, the `requestGroupNames` demand selection,
source pins, the Medium 10 pin, base follow-up pins, and the
balance scan). `--landed`: TBD. No Xcode compile — Apple proof
pending. No live L$ leg (Joe-gated).

## Landing

- Code commit: `964e5ecc272b51d18b58ee75f2a2d96711469120` (local
  `22aa607f0756ab8238f804eaef99c8a35ff0df14`, tree
  `9c02d9fa24c1be92a9f68b2d8104e1d516e8128f`, parent `f227a7c3`)
- Record commit: `4f70890f1200351775aaa2a1c8ae25f063b6a139` (local
  `15d0a243d60d2a466c1fc17f2bc9833bee89614b`, tree
  `afa9b7d00a34c18004d587556183d94f33391818`, parent = code)
- Follow-up: TBD

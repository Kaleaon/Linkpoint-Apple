# Mirror cycle 82 — iOS leg (PR #5: group chat, group notices, pending offers)

- Target: Android PR #5, merge `0637ec86` (parents `1440e2c4` +
  `92215f6c`, merged 2026-12-02T20:37:27Z, 13 files, +2467/−108).
  CORRECTION: cycles 77–81 recorded PR #5 as "still unmerged" —
  the GitHub API says merged: True, merge_commit_sha `0637ec86`,
  an ancestor of Android main (PR #7's branch head `e7139666`
  has parent `0637ec86`; `ccfab4bf` is an ancestor of remote main
  `17a60179`). It had NEVER been mirrored to any shell.
- Lock: session 481 carries a completion line (~19:20 CST) — the
  lock did not apply. Apple loop session 481 was verify-only
  (no tree writes, no push).
- Remote Apple head at cycle start: `0d258736` (re-read fresh
  before pushing; see shas below).

## Landed

1. `Linkpoint/GroupChat.swift` (NEW, 720 lines) — shell models
   (`GroupChatEntry`, `GroupChatSessionRow`, `GroupNoticeRow` +
   shell-local `GroupNoticeAttachmentState`, `GroupChatInviteRow`,
   `GroupMembership`, `GroupConversationRow`, `GroupTarget`,
   `PendingOfferRow` for the four banner kinds) + pure logic
   (`assetTypeLabel` verbatim trunk mapping, `mergeGroupConversations`
   verbatim trunk merge, `groupChatPreview` / `groupSessionStatus`
   verbatim strings) + `GroupIcs` (verbatim trunk Ics port:
   SLT zone, ISO/US/am-pm parse, next-hour default, 60-min
   duration, 15-min reminder, escape / 75-octet fold / file-name,
   PRODID, CRLF; `build` returns nil instead of throwing).
2. `Linkpoint/GroupChatView.swift` (NEW, 744 lines) — Groups
   sheet (list → session view: header, notices panel max 260 pt,
   transcript with auto-scroll, composer), `GroupNoticeCardView`
   (subject/time/meta/body, attachment Save/Decline, .ics export
   via ShareLink), `PendingOffersBannerView` (first offer, fee
   badge, Accept/Decline — NO Block button, O82-2), invite rows
   (Join/Dismiss).
3. `SessionBridge.swift` (+320) — group mirrors
   (`refreshGroupChat` poll-on-appear; `clearGroupChat` on login
   + logout) + verbs (`openGroupChat`, `sendGroupChat` with lazy
   open, `leaveGroupChat`, `requestGroupNotices`,
   `requestGroupNotice`, `answerGroupNoticeAttachment`
   (shell-local state), `accept/declinePendingOffer`,
   `accept/dismissGroupChatInvite`, `groupTarget` open/consume).
   Base objects retained by id for answering.
4. `LinkpointApp.swift` (+49) — "Groups" button + sheet,
   `PendingOffersBannerView` above the composer, `onAppear`
   `refreshGroupChat`, `onChange` of `groupTarget` opens the sheet.
5. `project.pbxproj` (+8) — ids `...60157` build / `...60158`
   ref (GroupChat.swift), `...60159` build / `...6015A` ref
   (GroupChatView.swift). Live max now `...6015A`.
6. `docs/GROUP-CHAT-NOTICES-OFFERS-IOS.md` (NEW) — parity spec:
   PR #5 file table, base surface pins (file:line), iOS
   translation, base follow-ups B82-1…B82-4, open items
   O82-1…O82-6, decisions D82-1…D82-7.

## Findings

- F82.1 The PR #5 core half lives in the ANDROID TRUNK core,
  not linkpoint-base: base-seed was NOT touched (U-67 in flight
  there). The base already has the group surface — `groups`,
  `groupStore` (notices / noticeLists / chats / invites),
  `chat` as the transcript (dialog 17 + fromGroup dialog 0),
  `offers` (7 subclasses), and all the verbs — so the shell
  wires against the base, and the trunk-only core behaviour
  (cap-based start, 16-session LRU, notice/line caps, echo
  dedup, attachment state, group-name requests) is recorded as
  B82-1…B82-4, not re-implemented in Swift.
- F82.2 Base dialog numbers match the trunk exactly (15/17/18/
  32/33/34/37), except the name: base calls 18 SESSION_DROP,
  the trunk SESSION_LEAVE — same value.
- F82.3 Base `PendingOffer` names differ from the trunk:
  InventoryOffer == Inventory, GroupInvitation == GroupInvite;
  trunk `fromAgentId` == base `fromId`. The shell enum maps
  them; the vectors pin the mapping.
- F82.4 Base `GroupNotice` has NO attachment state — the
  answered state is shell-local (bridge-kept set). A second
  shell or a re-login shows AVAILABLE again (B82-3).
- F82.5 No base mute-entity verb exists — the banner has no
  Block button (O82-2). A button that declines without muting
  would lie about what it does.
- F82.6 The base's `sendGroupChat` appends the outgoing line
  AND the inbound echo appends again (no 10 s dedup like the
  trunk) — the same line can appear twice (B82-2).
- F82.7 OpenSim probe: grid answers HTTP 404 (R5 pass).

## Shas

- Code remote: `dfbcdeb2aac538b93e5c026ba5c32a1a50e71783` (local
  `142707b`, tree `6aadbefd7ede3e9591ea48906470f82746fd617d`,
  parent `0d258736` re-read fresh immediately before pushing;
  remote tree == local tree)
- Record remote: `12b7a5812ff6d185b81ff16a81baf06244dffa8a` (local
  `400a2b2`, tree `c4ba7762d60d343931bb463328b7ffcd1b099f69`,
  parent = code remote)
- Follow-up remote: TBD (local TBD, tree TBD, parent = record
  remote)

All three pushes verified by independent gh.py readback (head +
parent + tree). Remote Apple head is now `12b7a581`.

## Verification

Cycle-82 iOS vectors (`vectors.py`, fixed name, R10 added)
tree-mode **251/0/1 ALL PASS** (1 pending = superseded R7 pin);
`--landed` (after follow-up) TBD. R10 covers:
PR #5 merge file list (+/− counts, live API), trunk reference
blobs, Python mirrors of every pure function (asset labels 16,
merge ×4, preview ×3, status ×2, ICS: event-hint ×6, ISO ×3,
US ×3, am-pm ×3 incl. the 20261206T040000Z vector, fold ×3,
escape, fileName ×3, build incl. the full trunk test event),
source pins, bridge pins, pbxproj wiring, balance scan. No
Xcode compile — Apple proof pending.

## Still open

- B82-1…B82-4 (base follow-ups: session/notice caps + cap
  start; echo dedup; notice attachment state; group-name
  requests + invite-accept refresh).
- O82-1…O82-6 (unread/typing badges; Block button; ScriptPermissions
  / LoadUrl banner; notice compose; accept-notices toggle; live leg).
- iOS U-51 + cycle-51–64 + cycle-67 + cycle-69 staged pieces
  landing in order (PhotoTools/Poser untouched); first Xcode
  build, Simulator/device login, renderer remainder (Filament
  world view replacing ConnectedView); O-SD-1/O-SD-2; O-MS-1/O-MS-2;
  Vercel ingest function deploy (bug-reporting delivery);
  base-seed refresh (voice-gate `5569886f`) owed to the main
  session; shared-vectors.py ruling; F383.2 base half; U-67 IN
  PROGRESS; U-68 claim once U-67 lands.

## Gate note for the 20-min loop

Remote Apple head is now `12b7a581` (cycle-82 record; follow-up
TBD). Remote Android head `17a60179`; remote base head
`f251ca87` (U-67 still IN PROGRESS, NOT landed). Cycle 81 CLOSED
~19:07 CST; cycle 82 OPEN (coordinator's close). Re-read remote
heads before any push, per the push-race rule. The working iOS
tree is `~/workspace/linkpoint-apple` (98 Swift files on disk,
pbxproj live max `...6015A`, next claim block from `...6015B`).

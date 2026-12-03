# Group chat, group notices & pending offers — iOS parity spec (PR #5, mirror cycle 82)

Android PR #5 ("feat: group chat sessions, group notices, and
interactive pending offer cards", Linkpoint-Android merge
`0637ec86`, parents `1440e2c4` + `92215f6c`, merged
2026-12-02T20:37:27Z, 13 files, +2467/−108) landed its core half
in the ANDROID TRUNK core — not in linkpoint-base commonMain.
This shell therefore wires against the BASE surface that already
exists, and records the trunk-only core behaviour as base
follow-ups below. Nothing in this spec re-implements the core in
Swift.

## 1. What PR #5 changed on Android (read from the merged PR, not the brief)

| File | Change |
|---|---|
| `core/.../ViewerSession.kt` +564/−21 | `groupChat` / `activeGroupSessions` / `groupNotices` flows; `startGroupSession` (cap `ChatSessionRequest` "start session", UDP `SESSION_GROUP_START` 15 fallback, 16-session LRU eviction via `SESSION_LEAVE` 18); `sendGroupChat` (dialog 17 + 10 s self-echo dedup); `leaveGroupSession`; `accept/declineGroupNoticeAttachment` (dialogs 33/34, target folder in bucket); offer answers incl. `InventoryOffer` (dialog 5/6, 10/11 task, decline-to-Trash) and `GroupInvitation` (dialog 35/36, offline-cap accept, fee → balance refresh) |
| `core/.../model/Models.kt` +90/−1 | `PendingOffer.InventoryOffer` + `GroupInvitation` (fee, roleId, useOfflineCap); `GroupChatEntry`; `NoticeAttachmentState`; `GroupNotice` (subject/body, attachment metadata + state); `assetTypeLabelFor` |
| `core/.../net/Messages.kt` +196/−10 | `ImDialog` constants (0/3/4/9/15/17/18/19/22/32–40); `UuidGroupNames` + `AgentGroupData` incoming; `parseInventoryOfferBucket` / `parseGroupInvitationBucket` / `parseGroupNoticePayload` (+ encoders); `instantMessage` builder |
| `core/.../net/Wire.kt` +4 | `UUIDGroupNameRequest` 237, `UUIDGroupNameReply` 238, `AgentDataUpdateRequest` 386, `AgentGroupDataUpdate` 389 |
| `core/.../net/Caps.kt` +1/−1 | `ChatSessionRequest` added to WANTED |
| `core/.../tools/Ics.kt` +107 | `looksLikeEventNotice`, `fromGroupNotice` (SLT zone, ISO/US/am-pm parse, next-hour default), 60-min duration, 15-min reminder |
| `core/.../GroupAndOffersTest.kt` +667 (new) | 5 tests: avatar offer accept/Trash-decline; task offer dialog 10/11; group invite fee + name + groups update; group chat lazy-join / isolation / 16-cap eviction; notices + attachment answers + valid .ics (DTSTART 20261206T040000Z for "2026-12-05 20:00 SLT") |
| `app/.../ui/ChatScreen.kt` +279/−4 | Third tab Groups; `GroupsChat` (list merge, lazy start, transcript, composer, notices panel max 260 dp, auto-open on pending attachment); `GroupTranscript` |
| `app/.../ui/InfoScreens.kt` +505/−69 | `GroupNoticeCard` (subject/time/meta/body, attachment Save/Decline, .ics export); `GroupsScreen` notice wiring; `OffersBanner` (4 kinds, fee badge, Block = decline + mute) |
| `ViewerHost.kt` +3, `Root.kt` +7 | `groupTarget` flow; tab switch to CHAT on group target; cleared on disconnect |
| `MoreScreens.kt` +2/−2 | `share` → exported `shareCalendarIcs` (used by the notice card) |
| `GroupChatAndOffersSourceTest.kt` +42 (new) | Source test (file list pin) |

## 2. Base surface this shell uses (verified read-only in base-seed)

All pins are base-seed file:line at the cycle-82 read (base head
`f251ca87`, U-67 in flight — do NOT touch base-seed this cycle).

- `ViewerSession.kt:165` `groups: StateFlow<List<GroupInfo>>` —
  membership list. `Models.kt:147` `GroupInfo(id, name,
  acceptNotices, powers, insigniaId, contribution, listInProfile)`.
- `ViewerSession.kt:261` `groupStore = GroupStore()` (public).
  `groups/GroupStore.kt`: `notices: StateFlow<Map<Uuid,
  GroupNotice>>` (one store, both paths, dedup by id),
  `noticeLists` (summaries per group), `chats:
  StateFlow<Map<Uuid, GroupChatSession>>` (session id == group
  id; `joined` once the sim confirms), `invites:
  StateFlow<List<GroupChatInvite>>`, `profiles` / `roles` /
  `members` / `titleChoices` / `ownTitles`.
- `Models.kt:204` `GroupNotice(id, groupId, fromName, subject,
  body, timestampSec, attachment: GroupNoticeAttachment?)` —
  NO attachment state (see B82-3). `GroupNoticeAttachment(assetType,
  name)`. `Models.kt:210` `GroupChatSession(sessionId, name,
  tempSessionId, joined)`. `Models.kt:217`
  `GroupChatInvite(sessionId, fromId, fromName, text, voice)`.
- `ViewerSession.kt:109` `chat: StateFlow<List<ChatEntry>>`.
  Group traffic lands here as `ChatKind.IM` with `sessionId` ==
  group id: dialog 17 arm (`ViewerSession.kt:1705`-ish, "Session
  traffic (17)") and the fromGroup dialog-0 arm. There is NO
  separate base groupChat flow.
- `ViewerSession.kt:168` `offers: StateFlow<List<PendingOffer>>`.
  `Models.kt:288` subclasses: Lure / Friend / Inventory /
  GroupInvite / ScriptDialog / ScriptPermissions / LoadUrl.
  Trunk names differ: `InventoryOffer` == base `Inventory`
  (`assetType`, `objectId`, `fromTask`); `GroupInvitation` == base
  `GroupInvite` (`fee`, `roleId: Uuid` non-optional,
  `transactionId: Uuid?`, `offline: Bool`); trunk `fromAgentId`
  == base `fromId`.
- Verbs (`ViewerSession.kt`): `openGroupChat` :3736
  (SESSION_GROUP_START 15, UDP only — no cap start),
  `sendGroupChat` :3743 (SESSION_SEND 17; appends the outgoing
  `ChatEntry` itself), `leaveGroupChat` :3753 (SESSION_DROP 18 —
  the trunk calls the same value SESSION_LEAVE),
  `acceptGroupChatInvite` :3765 / `dismissGroupChatInvite` :3788
  (accept via `ChatSessionRequest` "accept invitation"; decline
  has NO wire form — dismiss is local-only),
  `requestGroupNotices` :3793 (Low 58), `requestGroupNotice`
  :3799 (Low 60; answer dialog 37), `sendGroupNotice` :3810
  (dialog 32, `subject|body`, LLSD attachment bucket),
  `respondToGroupNoticeAttachment` :4897 (dialog 33 accept with
  destination folder id, 34 decline empty bucket),
  `acceptOffer` :4823 / `declineOffer` :4856 (Inventory,
  GroupInvite, Friend, Lure, ScriptDialog, ScriptPermissions,
  LoadUrl), `setGroupAcceptNotices` :3934.
- `net/Messages.kt:38` `SESSION_GROUP_START = 15`, `:42`
  `SESSION_SEND = 17`, `:44` `SESSION_DROP = 18`; `GROUP_NOTICE
  = 32`, `GROUP_NOTICE_INVENTORY_ACCEPTED = 33`,
  `GROUP_NOTICE_INVENTORY_DECLINED = 34`, `GROUP_NOTICE_REQUESTED
  = 37`. `groups/groupNoticeFromIm` decodes the notice IM:
  `subject|body` split, bucket `[has-attachment, asset type,
  group id (16 B), name NUL-terminated]` (≥19 bytes).
- `ConversationStore` tracks unread/typing per conversation key
  (group id for a group session); the shell does not render
  unread badges yet (O82-1).

## 3. iOS translation (what landed this cycle)

Files: `Linkpoint/GroupChat.swift` (NEW, models + pure logic +
`GroupIcs`), `Linkpoint/GroupChatView.swift` (NEW, Groups sheet
+ notice card + offers banner), `SessionBridge.swift` (+320,
group mirrors + verbs), `LinkpointApp.swift` (+49, Groups
button + sheet + banner + onAppear refresh), pbxproj ids
`...60157`–`...6015A`.

- **Groups sheet** (no CHAT · 2010 screen exists on iOS yet —
  same sheet pattern as Text Mode / Minimap / Camera): list →
  session view. List merge verbatim from the trunk's `GroupsChat`
  (memberships first, then extras from active sessions / chat
  traffic / notices, fallback name from the first notice, else
  "—"). Extras are ordered by resolved name, NOT session-start
  order: the base's Swift maps lose insertion order, so arrival
  order is not claimable (documented in the code).
- **Session view**: back, name, "Group session active" /
  "Starting group session…" (verbatim trunk strings), Notices
  toggle with count, Leave while active; notices panel max 260
  pt (the trunk's 260 dp); auto-opens when a notice carries an
  unanswered attachment; transcript auto-scrolls to the newest
  line (no animation under Reduce Motion); composer sends via
  the bridge and clears only on accept. Opening the view starts
  the session lazily (the trunk's `LaunchedEffect(gid)`); the
  bridge opens the session first inside `sendGroupChat` when it
  is not open (the base's send does NOT auto-open — the trunk's
  lazy start is the shell's call).
- **Transcript source**: base `chat` filtered to `ChatKind.IM`
  rows with `sessionId == groupId`. A group line NEVER appears
  in the 1-to-1 list — the shell has no 1-to-1 list yet, and the
  filter is the same isolation the trunk's test pins
  (`s.chat.value.none { it.kind == ChatKind.IM }` after a group
  message — on iOS that assertion is about the filter, and the
  vectors pin it).
- **Notice card**: subject + time, "Group · From sender", body,
  attachment block (Save Attachment / Decline while available,
  "Saved to Inventory" / "Declined" after), .ics export. The
  answered state is SHELL-LOCAL (bridge-kept set of notice ids):
  the base keeps no attachment state. Export shares a temp .ics
  file via ShareLink; nothing is written to the calendar unasked.
- **`.ics` port** (`GroupIcs`): the trunk's regexes, SLT zone
  (America/Los_Angeles), parse order (ISO → US → bare time →
  next hour), 60-min duration (min 15), 15-min reminder, escape /
  75-octet fold / file-name rules, PRODID
  `-//Linkpoint Viewer//Group notices//EN`, CRLF. One deliberate
  divergence: the trunk's `build` throws on a bad event; Swift
  returns nil and the export button hides (never a crash, never
  a broken file). Test vector pinned: "Friday Rooftop Set|Live
  synthwave on 2026-12-05 20:00 SLT at
  secondlife://Mock%20Isle/128/64/40", now 2026-12-01T12:00:00Z
  → DTSTART 20261206T040000Z, LOCATION the SLurl, TRIGGER -PT15M.
- **Offers banner**: first waiting offer only, "1 of N" when
  more wait, badge titles verbatim (Teleport Offer / Friendship
  Offer / Inventory Offer / Object Inventory Offer / Group
  Invitation), asset-type chip, fee badge ("Enrollment fee:
  L$N (charged upon joining)" / "L$0 (Free to join)"), Accept
  label "Pay L$N & Join" / "Join Group" / "Accept". ScriptDialog
  offers never reach the banner (their sheet presents them).
- **ChatterBox invites**: Join / Dismiss rows above the group
  list. Dismiss sends nothing (no wire form exists).
- **`groupTarget`**: the bridge holds it; the connected view
  opens the Groups sheet on change; the sheet opens the group
  and clears it — the trunk's `ViewerHost.groupTarget` flow.
- **Bridge idiom**: poll-on-appear refresh (`refreshGroupChat`,
  like `refreshScriptDialogs`), base objects retained by id for
  answering, `Uuid` via `"\(uuid)"` / `Uuid.companion.parse`,
  `clearGroupChat` on login + logout (connect-clear). All
  Kotlin/Native spellings carry TODO(first-Xcode-build) pins.

## 4. Base follow-ups (NOT landed — base-seed untouched this cycle)

- **B82-1 — trunk session/notice caps + cap-based start (core).**
  The trunk's `startGroupSession` uses the `ChatSessionRequest`
  capability ("start session", with a UDP fallback) and enforces
  `MAX_ACTIVE_GROUP_SESSIONS = 16` LRU eviction (oldest leaves
  via dialog 18), `MAX_GROUP_NOTICES = 100` (drop-oldest) and
  `MAX_GROUP_CHAT_PER_SESSION = 500`. The base's `openGroupChat`
  is UDP-only with no cap and no eviction; `GroupStore` is
  unbounded; base `chat` is capped at 1000 lines TOTAL. The
  shell pins the trunk bounds as documented constants
  (`GroupChatBounds`) but enforces none of them. Needs a base
  WORK-QUEUE item (claim first; U-67 is in flight there).
- **B82-2 — self-echo dedup on group sends (core).** The trunk's
  `appendGroupChatEntry` drops an echo of our own line sent
  within 10 s. The base's `sendGroupChat` appends the outgoing
  `ChatEntry` AND the inbound SESSION_SEND echo appends a second
  one — the same line can appear twice. The shell cannot dedup
  (it renders the base flow as-is); the trunk's test pins the
  2-line result (1 outgoing + 1 deduped echo), the base would
  show 3 without the fix.
- **B82-3 — notice attachment state in the base (core).** The
  trunk's `GroupNotice` carries `attachmentState` (AVAILABLE /
  ACCEPTED / DECLINED) and its accept/decline verbs update the
  flow. The base's `GroupNotice` has none and
  `respondToGroupNoticeAttachment` sends the dialog without
  recording anything. The shell tracks answers locally in the
  bridge; a second shell (or a re-login) would show AVAILABLE
  again. A base `GroupNotice` + `GroupStore` state field is the
  fix.
- **B82-4 — group-name resolution + Wire 237/238/386/389 (core).**
  The trunk resolves unknown group names via
  `UUIDGroupNameRequest`/`Reply` (Wire 237/238) and refreshes
  membership via `AgentDataUpdateRequest`/`AgentGroupDataUpdate`
  (386/389, incl. after a group-invite accept). The base has the
  messages (`Messages.kt` carries the group-notice wire, the
  `AgentGroupDataUpdate` caps event feeds `groups`) but no
  on-demand group-name request the shell can call; unknown groups
  stay "—" until the next membership feed. Also the trunk's
  invite-accept refreshes the balance when the fee > 0 — the
  base's `acceptOffer` for GroupInvite does not (verify at claim
  time).

## 5. Open items (shell)

- **O82-1 — unread / typing in group rows.** The base's
  `ConversationStore` tracks unread counts + typing per group
  key; the Groups list shows neither yet (the trunk's list
  shows neither either — its preview is the last message only).
  Render unread badges + typing when the CHAT · 2010 screen
  lands.
- **O82-2 — Block button (no base verb).** The trunk's banner
  Block = decline + `muteEntity(senderId, name, isObject)`.
  The base has NO mute-entity verb (`ViewerSession` carries no
  `muteEntity`; the mute store is internal), so the iOS banner
  has Accept / Decline only. A base mute verb (or a shell mute
  path) is needed before Block can exist; a button that declines
  without muting would lie about what it does.
- **O82-3 — ScriptPermissions / LoadUrl banner.** The base
  surfaces these offer kinds; the trunk has no such kinds, so
  its banner has no design for them. The bridge filters them
  out; they are currently unreachable on iOS (ScriptDialog has
  its own sheet; the other two need banner designs).
- **O82-4 — notice compose + `sendGroupNotice`.** PR #5's UI is
  read-only for notices (list / detail / attachment answer /
  .ics). The base HAS `sendGroupNotice` (subject/body/attachment
  item); the compose UI is a follow-up, not part of this cycle.
- **O82-5 — `setGroupAcceptNotices` toggle.** The base HAS the
  verb; neither the trunk's GroupsScreen nor this sheet wires a
  per-group accept-notices toggle. Follow-up with the Groups
  settings surface.
- **O82-6 — live leg.** No live group-chat leg from this code
  (needs a live session + a group — Joe-gated). The transcript,
  session start, notice answers and offer answers are all
  verified only by vectors + the OpenSim probe (grid listening).

## 6. Decisions (iOS)

- **D82-1 — base-first, no trunk-core port.** The trunk's group
  core (sessions map, notice list, 16-cap, echo dedup) is NOT
  re-implemented in Swift; the shell renders the base flows and
  records the gaps as B82-1…B82-4. A Swift re-implementation
  would drift from the base the moment the base lands its own.
- **D82-2 — transcript from `chat`, not a new flow.** Group
  lines are base `ChatEntry` rows with `sessionId == groupId`;
  the shell filters, exactly as the trunk filters its own
  groupChat map. No second transcript store.
- **D82-3 — attachment state is shell-local.** Until B82-3
  lands, the bridge keeps the answered set; the card never
  claims the core remembers the answer.
- **D82-4 — .ics via ShareLink, not EventKit.** No calendar
  write without the resident's tap; the file is built fresh per
  tap and shared as a file, never persisted as an event.
- **D82-5 — no Block button without a mute verb.** See O82-2.
- **D82-6 — extras ordered by name, not arrival.** The Swift
  bridge cannot see the base maps' insertion order; the list
  orders non-member rows by resolved name for stability.
- **D82-7 — invites in the Groups list.** The trunk's PR #5 UI
  has no invite row; the base's `GroupChatInvite` flow exists
  and has accept/dismiss verbs, so the sheet shows Join /
  Dismiss rows — the smallest honest surface for the API.

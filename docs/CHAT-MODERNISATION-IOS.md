# Chat modernisation — iOS parity spec (mirror cycle 139)

Target: linkpoint-pc remote main
`be19cf5b2f59a6ac32b029e919967e5f5f8ae925` (tree `ac5a4e02`,
parent `e044a8413030c150ffdeea85f3360728a9aa2185`),
"Modernization pass 2: O7-a slice 1 (TOGGLE_HUD rename + alias,
atomic layout save, saved viewport), chat modernisation
(@mentions, group snooze, torn-off IM), inventory favourites +
filter tabs, minimap range rings + camera wedge, adaptive quality
(DeltaFPS), whole-UI font scaling, O4 panel migrations + PANELS
launcher" (+1169/−40, 13 files). The pc commit is a 7-feature
bundle — this cycle mirrors ONLY the chat-modernisation slice
named second (slice 2). Slice 1 (O7-a) was mirrored in cycle
138; the remaining five slices (inventory favourites, minimap,
adaptive quality, font scaling, O4 panels) queue for later
cycles, not folded in.

Slice source (read from the pc local twin `c257520`, tree
`ac5a4e02` == remote target tree):
- `app/src/main/kotlin/app/linkpoint/pc/ChatModern.kt`
  (blob `264b4427`, 8,462 bytes) — the whole slice's logic.
- `app/src/main/kotlin/app/linkpoint/pc/Main.kt`
  (blob `d942950a`, 313,020 bytes) — the wiring: mention
  highlight, snooze button + dialog, detach button, torn-off
  frames.
- `app/src/main/kotlin/app/linkpoint/pc/SelfTest.kt`
  (blob `c9952df6`, 1,263,896 bytes) — `runPass2Checks`
  (:17619), the goldens this leg transliterates.

## What landed (code commit)

- `Linkpoint/ChatModernisation.swift` (new) — the pure-Swift
  mirror of `ChatModern.kt` + the iOS translations:
  `MentionDetector` (nameForms / findMentions / isMention),
  `MentionCompletion` (trailing-@ prefix, candidates,
  completion), `GroupSnooze` (durations, isSnoozed / snooze /
  unsnooze / pruneExpired / serialize / parse),
  `GroupSnoozeStore` (per-account file, the AppearanceStore
  pattern), `TornOffConversations` (detach / reattach /
  isDetached / prune), `ImChatEntry` (1-to-1 line), and
  `DetachedConversationSheet` (the torn-off sheet).
- `Linkpoint/SessionBridge.swift` — `signedInDisplayName`
  (the connected session's displayName, the mention target);
  `groupSnoozes` + `groupSnoozeAccount`, loaded at login
  (pruned in memory) and saved on every change;
  `isGroupSnoozed` / `snoozeGroup` / `unsnoozeGroup` verbs;
  `imChatEntries` (1-to-1 IM mirror), `detachedImPartners`
  (in-memory registry, pruned on every refresh),
  `detachImConversation` / `reattachImConversation`,
  `sendInstantMessage` (the base's `ViewerSession.kt:3196`
  verb); `mentionCandidateNames` (nearby + friends + group
  senders, self excluded); `GroupChatEntry` mapping gains
  `history` + `isMention`; `clearGroupChat` clears the new
  per-session mirrors and the in-memory snooze map.
- `Linkpoint/GroupChat.swift` — `GroupChatEntry` gains
  `history` + `isMention`.
- `Linkpoint/GroupChatView.swift` — the Groups list row shows
  " [snoozed]" after a snoozed group's name (pc-verbatim);
  the session header gains a Snooze Menu (1 hour / 8 hours /
  until I turn it back on, or "Turn snooze off"); the
  transcript highlights mention lines (bold + accent
  background + "mentioned you" caption); the session composer
  gains the mention-completion chip row.
- `Linkpoint/ChatComposer.swift` — the local composer bar
  gains the same mention-completion chip row.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — new file
  refs, ids `...60261` (file ref) + `...60262` (build file).
- `README.md` — Mirror status, cycle 139 entry.

## What did NOT land (recorded, not faked)

- The other five bundle slices (inventory favourites,
  minimap, adaptive quality, font scaling, O4 panels +
  PANELS launcher) — queued for later cycles, not folded in.
- Tap-to-open-profile (O-139-3): no resident-profile view
  exists on iOS yet and the bridge has no profile verb, so a
  mention tap has no target. The mention line names the sender
  and carries the "mentioned you" caption; the tap lands with
  the profile view.
- The detached sheet's host (O-139-4): the Messages view does
  not exist on iOS (LinkpointApp.swift: the `chat.im` builder
  is deliberately unwired), so nothing presents
  `DetachedConversationSheet` today. The sheet, the registry,
  the IM mirror and the send verb are the landable shell-side
  piece; the host lands with the Messages view.
- No base write (U-67 in flight; Windows-loop Session 2 flag
  blocks base-seed ops). No macOS code (separate repo +
  separate subagent). `BugReportsView`'s stale transport line
  untouched (out of this cycle's target — the hands-off
  endpoint is now live per the Dec 4 MEMORY.md update; the
  BugReportsView line is a separate owner's fix).

## Translations (D139.x)

- D139.1 — @mentions: the detector is a line-for-line Swift
  mirror (word-char = letter/digit/`_`/`."; longest form
  first; `@`-forms + bare forms; boundary on both sides).
  The pc's `isMentionFor` takes a `ChatEntry`; the Swift
  `isMention` takes the fields, so both call sites (group
  transcript, detached sheet) share it.
- D139.2 — Mention highlight: the pc's `mentionAttrs` (bold,
  accent text lifted to the text floor, surf2 background)
  becomes bold + accent-coloured name + accent-tinted
  background on the text + a visible "mentioned you"
  caption (VoiceOver-readable; the pc announces through its
  live region, iOS has no equivalent hook here).
- D139.3 — Group snooze: durations, v1 file format and
  fail-open parse are pc-verbatim. The pc's properties file
  (`linkpoint-group-snooze-<grid>-<user>.properties` in the
  app dir, atomic save via `AtomicFiles`) becomes the
  Application Support file
  `linkpoint/group-snooze/<grid>_<name>/group-snooze.txt`
  (the AppearanceStore pattern, sanitized pieces, atomic
  write) — the same shape as every other per-account iOS
  store. The pc's JOptionPane duration dialog becomes a
  SwiftUI Menu in the session header; the pc's status-label
  feedback becomes the " [snoozed]" row tag + the Menu label
  flipping to "Snoozed".
- D139.4 — Snooze surfacing: the pc suppresses unread /
  notification surfaces for a snoozed group. iOS has no
  unread-badge / notification surface for groups yet, so the
  suppression half is vacuous today — the row tag and the
  `isGroupSnoozed` gate are the landable part, and the
  suppression lands with the first unread surface (O-139-1).
- D139.5 — Torn-off IM: a floating desktop window has NO iOS
  equivalent. The translation is a sheet
  (`DetachedConversationSheet`): same stitched entries as the
  Messages pane (the `imChatEntries` mirror), same send verb
  (`sendInstantMessage`), Reattach on close (the pc's
  windowClosed arm). One sheet at a time, like every other
  iOS sheet (D-O2-IOS-4). The pc's torn-off registry is
  in-memory only — iOS matches (no file).
- D139.6 — Mention completion: the pc slice has NO composer
  completion (its detector is receive-side only). The chip
  row is the iOS translation the brief's parameters require:
  a trailing "@<partial>" token offers matching names; a tap
  completes to "@Full Name ". The candidate pool is the
  bridge's seen-names list (nearby + friends + group-chat
  senders, self excluded) until the nearby/friends feeds have
  their own published lists (O-139-2).
- D139.7 — The local chat composer gets the same chip row as
  the group composer. The local transcript does not exist on
  iOS yet, so local-chat mention *highlighting* has nowhere
  to render — it lands with the local transcript view
  (F139.6); the detector and the `kind != .system` gate the
  pc's Main.kt applies are recorded here for that call site.

## Findings (F139.x)

- F139.1 — The pc slice is 190 lines of pure logic
  (`ChatModern.kt`) + ~200 lines of Main.kt wiring + 6
  SelfTest goldens. Nothing in it needs a base change: the
  detector runs over `ChatEntry` fields, snooze is a bridge
  notification preference, the torn-off registry is window
  bookkeeping (the file header says so, and the base read
  confirms it — `ChatEntry` already carries `history`,
  `offline`, `sessionId`).
- F139.2 — The pc's mention goldens (SelfTest.kt:17630–17644)
  pin the exact boundary behaviour: "@Kaleaon Resident",
  "@kaleaon" and bare "Kaleaon:" all match; "Kaleaons",
  "Resident evil" and unrelated text never match; outgoing /
  history / self lines never count as mentions. The Swift
  mirror transliterates all six checks (vectors R48.3).
- F139.3 — The pc's snooze goldens (SelfTest.kt:17647–17670)
  pin: timed snooze live before expiry and dead after,
  indefinite never expires, unsnooze clears; prune drops
  expired timed snoozes and keeps indefinite; serialize /
  parse round-trips; file save / load round-trips. The Swift
  mirror transliterates all of them (vectors R48.3).
- F139.4 — The pc's torn-off golden (SelfTest.kt:17672)
  pins detach / reattach / prune set logic. The Swift mirror
  transliterates it (vectors R48.3).
- F139.5 — The base HAS the send verb the detached sheet
  needs: `ViewerSession.sendInstantMessage(toId: Uuid,
  text: String)` (`ViewerSession.kt:3196`, exercised by
  `OpenSimLiveSocialTest.kt:70–73`). The bridge wrapper
  follows the `sendGroupChat` pattern; the selector spelling
  is pinned TODO(first-Xcode-build) like every other
  unverified `.value_` / verb mapping.
- F139.6 — There is NO local-chat transcript view on iOS:
  the "chat" panel builder is the composer bar only
  (LinkpointApp.swift), and the local lines have no SwiftUI
  surface. Local-chat mention highlighting therefore has no
  render target this cycle; the group transcript (which
  exists) and the detached sheet (new) are the two surfaces
  that highlight. The local transcript view is the follow-up
  (O-139-5).
- F139.7 — Swift lowercasing can change the character count
  for exotic scripts ("İ" lowercases to two characters), so
  the detector matches on the lowercased text and takes the
  token from the original text only when the counts align;
  otherwise it tokenises from the lowercased text. All
  goldens are ASCII, where the counts always align — the
  fallback is documented in the code, not silently assumed.
- F139.8 — The candidate pool has no dedicated feed: the
  bridge publishes no nearby/friends name list (only the
  minimap reads `session.nearby` / `session.friends`, for
  markers). The pool is therefore built in `refreshGroupChat`
  from the same two flows plus group-chat senders. A
  dedicated published list is the follow-up (O-139-2).
- F139.9 — The pc's `Main.kt` mention gate excludes
  `ChatKind.SYSTEM` at the call site, not in `isMentionFor`.
  The iOS call sites are IM-only, so the gate is vacuous
  here — but the future local-chat call site must add it
  (D139.7).

## Open items (O-139.x)

- O-139-1 — Snooze suppression: wire `isGroupSnoozed` into
  the first unread-badge / notification surface for groups
  when one lands; today there is none, so the suppression
  half is vacuous.
- O-139-2 — Dedicated mention-candidate feed: publish
  `nearby` / `friends` names as their own bridge list
  instead of rebuilding the pool in `refreshGroupChat`.
- O-139-3 — Tap-to-open-profile on a mention: needs the
  resident-profile view + bridge verb (neither exists on
  iOS yet).
- O-139-4 — Detached-sheet host: present
  `DetachedConversationSheet` from the Messages view when
  it lands (`chat.im` is deliberately unwired today).
- O-139-5 — Local-chat transcript view: the render target
  for local-chat mention highlighting (with the
  `kind != .system` gate, F139.9).
- O-139-6 — First Xcode build (O-SL-1): pin the
  `sendInstantMessage` selector, the `session.nearby` /
  `session.friends` reads, and the `NearbyAvatar.name` /
  `Friend.name` spellings against the built framework.

## Verification

- Slice diff read from the pc local twin `c257520` (tree
  `ac5a4e02` == remote target tree); target commit verified by
  independent `gh_commit.py` readback (parent, tree, 13 files,
  +1169/−40).
- R48 targeted tree-mode: **58/0/0** (`run_r48_ios_pr139` +
  `run_r48_ios_tree` in the fixed `vectors.py` — pc target pins,
  trunk-rule pins from hash-verified fetched blobs, Swift
  pins, balance checks, pure mirrors of the mention /
  snooze / torn-off / completion goldens).
- Proper Swift balance scanner: no errors on all five
  touched files (`ChatModernisation.swift`,
  `SessionBridge.swift`, `GroupChat.swift`,
  `GroupChatView.swift`, `ChatComposer.swift`); scanner
  sanity confirmed (catches imbalance).
- pbxproj: new file refs `...60261` + `...60262` present,
  referentially validated (R48, live max `...60262`).
- OpenSim leg: grid answering HTTP 404 on
  `http://127.0.0.1:9000/`.
- Disk: 65 GB free — above the 55 GB floor (source-only, no
  downloads).
- No Xcode compile on this VM — Apple proof pending (O-SL-1).
- Live legs pending (O-139-3/4/5/6): mention highlight
  against a live group line, snooze persistence across
  relaunch, detach/reattach round-trip in a live IM, first
  Xcode build.

# Mirror cycle 139 — chat modernisation (iOS)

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
138; the remaining five slices queue for later cycles, not
folded in. Full iOS disposition in
`docs/CHAT-MODERNISATION-IOS.md`.

## What landed (code commit)

- `Linkpoint/ChatModernisation.swift` (new) — the pure-Swift
  mirror of `ChatModern.kt`: `MentionDetector` (nameForms /
  findMentions / isMention), `MentionCompletion` (trailing-@
  prefix, candidates, completion), `GroupSnooze` (durations,
  isSnoozed / snooze / unsnooze / pruneExpired / serialize /
  parse), `GroupSnoozeStore` (per-account file, the
  AppearanceStore pattern), `TornOffConversations` (detach /
  reattach / isDetached / prune), `ImChatEntry` (1-to-1 line),
  and `DetachedConversationSheet` (the torn-off sheet).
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
- `docs/CHAT-MODERNISATION-IOS.md` (new) — parity spec with
  pc file:line pins, the iOS translations (D139.1–D139.6),
  and the explicit "torn-off has NO floating window on iOS"
  statement.

Code commit: local `4f998b5` → remote
`55efb0b5448f3da4a05c415dbb662bee4325625c` (tree
`5cca8b80d5a40b4a657e717139c4f6207eac6ee1`, parent
`beb315ed8501b5add503ea350ab63a19c3eebbda`). 8 files,
+1135/−15.

## What did NOT land (recorded, not faked)

- The other five bundle slices (inventory favourites,
  minimap, adaptive quality, font scaling, O4 panels +
  PANELS launcher) — queued for later cycles, not folded in.
- Tap-to-open-profile (O-139-3): no resident-profile view
  exists on iOS yet and the bridge has no profile verb, so a
  mention tap has no target. The mention line names the
  sender and carries the "mentioned you" caption; the tap
  lands with the profile view.
- The detached sheet's host (O-139-4): the Messages view
  does not exist on iOS (LinkpointApp.swift: the `chat.im`
  builder is deliberately unwired), so nothing presents
  `DetachedConversationSheet` today. The sheet, the registry,
  the IM mirror and the send verb are the landable shell-side
  piece; the host lands with the Messages view.
- Snooze suppression (O-139-1): iOS has no unread-badge /
  notification surface for groups yet, so the suppression
  half is vacuous today — the row tag and the
  `isGroupSnoozed` gate are the landable part, and the
  suppression lands with the first unread surface.
- Mention-completion candidate pool (O-139-2): the bridge's
  seen-names list (nearby + friends + group-chat senders,
  self excluded) until the nearby/friends feeds have their
  own published lists.
- No base write (U-67 in flight; Windows-loop Session 2
  flag blocks base-seed ops). No macOS code (separate repo +
  separate subagent).

## Verification (to be filled by the follow-up commit)

- R48i pr139 (PC target pin + trunk rules): 49/0/0 —
  re-run by the parent after the code push
  (vectors.py run_r48_ios_pr139).
- R48iT tree-mode: superseded — the leg committed locally
  as `4f998b5` before the cron timeout, so the pre-push
  tree-state window (HEAD `948a264`, leg files uncommitted)
  had already closed; the landed checks below supersede it.
- R48iL --landed: 15/0/0 (9 remote blobs + 6 chain checks)
  — run by the parent against the follow-up tree
  (vectors.py run_r48_ios_landed, constants filled in
  vectors.py). Chain: code `55efb0b5448f` (tree `5cca8b80`,
  parent `beb315ed`) → record `763fbcbb` (tree `3b4e43e5`)
  → follow-up (this commit).
- Apple proof pending: no Xcode compile (module name,
  ViewerSession.chat export, ChatEntry field spellings);
  no live session attach; no Messages-view host for the
  detached sheet.

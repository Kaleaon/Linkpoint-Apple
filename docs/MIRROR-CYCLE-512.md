# Mirror cycle 512 — iOS leg (Android PR #382)

Android PR #382 "Consolidate background notifications into
BackgroundNotificationManager" (merge `fea8865c`, head `45702e84`,
base `3bb6ed93`, 7 files +584/-71; shipped in release
v2.0.0.423 / Linkpoint 2.0.321, target `fea8865c`). The PR body
overstates the diff: legacy-manager deletion, canonical channels,
group-notice deep links and Local Chat routing were already in the
base. The actual diff: per-group `GroupChatEntry.id` tracking with
a first-emission baseline replacing `seenCounts`, a group-notices
observer, Do Not Disturb guards on private/group entry points,
retired legacy channel deletion, boolean `showNotices` extra
parsing, deep-link routing extraction — plus unrelated appearance
work (legacy-bake mutex, once-only `AgentWearablesRequest` CAS,
immediate-sync cancelling the debounced bake).

## Landed here (one bounded slice)

Prior iOS work credited: cycle-426 `BackgroundSessionPolicy` /
`BackgroundSessionLifecycleController` (ChatFreshness ID watermark,
scene-gated `shouldNotify`, grouped `threadIdentifier` payloads,
live `SessionBridge.evaluateBackgroundNotifications` wiring).

- `GroupFreshness` now mirrors #382: per-group last-entry-ID
  watermarks + first-emission baseline instead of seen counts, so
  a newly active group's first message and messages past the
  500-entry sliding cap notify. `BackgroundSessionGroupInput`
  carries the `ChatEntry.id`; `SessionBridge` wires `entry.id`.
- DND guards mirror #382: `shouldNotify` / `shouldNotifyGroup`
  and `evaluateIncomingMessages(doNotDisturb:)` suppress private
  IM, local chat and group chat while watermarks still advance,
  so DND-suppressed mail never re-notifies after DND lifts.
- Tests: first-message / past-cap / empty-retains freshness,
  DND matrix, controller DND watermark advance.

## Defects in #382 deliberately not copied

- Android clears group watermarks on an empty snapshot / vanished
  group / emptied list, so re-emitted history re-notifies. iOS
  retains watermarks; IDs are session-monotonic and logout resets
  freshness, so retention only suppresses duplicates.
- Group-notice seen-ID set is unbounded and also cleared on
  empty (duplicate notices on re-emission) — not mirrored yet.
- `wearablesRequestSent` CAS is never reset, so a reconnect
  would not re-request wearables; queued legacy bakes serialise
  on the mutex instead of coalescing. Appearance half not
  mirrored in this slice.

## Owed / follow-up (not claimed)

- Live DND source: `SessionBridge` holds no DND state, so the
  controller parameter defaults to `false` until the
  notification-center DND state is plumbed through.
- Group-notice background observer + `showNotices` deep link;
  Local Chat deep-link routing; retired-channel cleanup has no
  iOS twin (UN categories, not Android channels).
- UNVERIFIED-ON-APPLE: no Xcode on this VM; Appetize owed.

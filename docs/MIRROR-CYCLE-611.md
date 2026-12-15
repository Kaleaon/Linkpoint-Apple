# Mirror cycle 611 (iOS) - #167/#187 live-wiring audit

Target: wire the #167 world-tools and #187 localization
contracts into real SwiftUI entry points, or prove already
wired / fix an entry-point defect. Audited at d543c2b3,
anchors re-verified at 399fc713 (PR #186 localization
sweep merge landed mid-leg; it touches neither
SessionBridge nor the mute surface).

## Already wired (verified, no change)

- #187 localization: root injects
  `.environment(\.locale, bridge.renderingSettingsStore.appLocale)`
  (LinkpointApp.swift), language sheet reachable from
  Settings, `AppLocalization.string` used across the shell
  (58 call sites in LinkpointApp.swift alone). Gap noted:
  MuteAndBlacklistView strings are still hard-coded English;
  it is outside the #187 daily-driver surfaces and localizing
  it needs new catalog keys - queued, not faked here.
- #167 entry points: MuteAndBlacklistView is reachable from
  More (.blocked sheet) and docked panels `mute_list` /
  `blacklist`; SocialChatStore + TeleportStore are injected
  at the root; capability probe (`probeBaseCapabilities`)
  feeds commerce/teleport/social stores on session start;
  local derender callback is assigned.

## Defect found and fixed (SessionBridge.swift)

The mute surface was reachable but dead:

1. `SocialChatStore.onRequestMuteList` / `onAddMuteEntry` /
   `onRemoveMuteEntry` were never assigned anywhere, so with
   `muteListSync` capability true the view enabled Add and
   Refresh and every action still failed as "not available
   in this build yet".
2. The `session.muteStore.entries` collector mapped only
   resident entries into `mutedResidents` and never called
   `applyMuteList`, so `MuteAndBlacklistView`'s list was
   always empty.

Fix: assign the three handlers in `wireStoreCallbacks`
(base verbs `requestMuteList` / `addMute` / `removeMute`;
type via `MuteType.companion.fromCode`, the proven
WearableType pattern; flags pass through, 0 is the legacy
full mute), and publish all entry types from the collector
(shell `MuteEntryType` raw values are the base wire codes
0-4, mapping exact). Base mute verbs are fire-and-forget -
no protocol confirmation exists - so the collector remains
the source of truth that republishes the list.

Touch/single-window parameters unchanged: 44pt targets,
segmented tab picker, safe-area form surface already in
the view; no macOS parameters copied.

## Also landed (separate CI layer, scoped s1296-s1298)

InventoryVerbsWiringTests: `InventoryStreaming.permCopy` /
`permTransfer` (8 occurrences) renamed to the canonical
`InventoryPermissions.*` constants; `InventoryStreaming
.nullUuid` untouched. This was the Appetize SwiftPM
test-compile failure layer on 7cb45eae/d543c2b3.

UNVERIFIED-ON-APPLE: no Xcode here; Appetize verdict owed.
Catch-up: mute-view localization keys; on-device mute
round-trip against a live grid.

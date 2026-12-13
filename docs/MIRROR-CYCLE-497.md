# Mirror cycle 497 (iOS) — Android PR #268 live regions + panel focus

Source: Android PR #268 "Extend local live regions and
non-modal panel focus across Compose UI", merge
`f3131b1cecb583d32e74550402e3d0df36c50fb6` (20 files
+1455/-92). PR #237 is tooling-only and was not taken.

## Prior iOS credit

`AccessibleControls.swift` already had the polite/assertive
VoiceOver announcement convention
(`linkpointPoliteStatus`/`linkpointAssertiveAlert`), the
original `ChatAnnouncementCoalescer` (scrollback baseline,
outgoing/muted filter, 1.5 s throttle),
`formatCoalescedChatAnnouncement`, and merged-row spoken
descriptions. None of the PR #268 symbols existed in the
Apple tree (code search: `ingestGroupChat`,
`AutoPilotAnnouncementTracker`, `TransitionPoliteAnnouncer`,
`McpApprovalExpiryTracker`, `SlashCommandDispatchResult`,
`NonModalPanelFocus`, `discardPending` — all 0).

## Landed

- `Linkpoint/LiveRegionsPanelFocusPolicy.swift`
  - `formatCoalescedGroupChatAnnouncement` — exact Android
    copy for single/burst, with/without group label.
  - `LiveRegionChatCoalescer` — unified chat + group pending
    queue; per-group high-water marks; `suppress` advances
    marks without replay; `discardPending()`; mixed-snapshot
    burst format; throttle/flush parity.
  - `AutoPilotAnnouncementHelper`/`AutoPilotAnnouncementTracker`
    — transition-keyed polite announcements (idle/following/
    walking/waypoint); distance ticks never re-speak;
    stopped message comes from the previous active snapshot.
  - `McpHudAnnouncementDefaults`/`McpApprovalExpiryTracker` —
    single 10 s expiry warning per request, kill-switch
    alert, pending-count status copy.
  - `SlashCommandDispatchResult` — ignored/chatSent/status/
    error with `clearInput` and polite/assertive mapping;
    error preserves input by default.
  - `NonModalPanelFocusPolicy` — transfer on mount/focus-key
    change, restore on dispose, as an element-id decision
    for `@AccessibilityFocusState` (iOS parameters: touch,
    single window, safe areas; not a macOS copy).
  - `transitionAnnouncement` blank gate.
- `LinkpointTests/LiveRegionsPanelFocusPolicyTests.swift` —
  8 XCTest cases pinning the above.
- pbxproj entries cloned from the cycle-494 pattern.

## Defects not copied

- Android `suppress` cleared all pending across channels;
  here it drops only its own channel's pending.
- Whitespace-only text/sender handling (`isBlank` parity;
  existing iOS coalescer only checked `isEmpty`).
- High-water marks only move forward on out-of-order rows.
- Focus restore only after an actual transfer and only to a
  still-present restore target.

## Owed

Live wiring: group-chat/mini-feed live regions with
suppression while the chat input is focused or the full chat
screen is visible, MCP approval card/kill-switch
announcements, Auto-Pilot/waypoint strip announcer, drawer/
popover `@AccessibilityFocusState` transfer/restore, slash
status/error announcements in the chat bar. Base/session
surfaces remain U-67 territory.

UNVERIFIED-ON-APPLE (no Xcode in sandbox; Appetize owed).

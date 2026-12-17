# Mirror cycle 695 (iOS)

Origin: Apple bdc437cd..ddf59f1c is s1422 iOS-internal
(SwiftFormat indent + G-692-1 teleport host wiring) —
nothing to mirror. pc ad2964e1..7150e879 (PR #64 session
shell + PR #33 accessible status/chat announcers): the
categorized tabs/menus/command palette are desktop-shell
parameters with no iOS analogue (single-window touch
shell already navigates by its own tab/sheet model), and
logout already confirms via ConfirmDestructiveAction.
The genuine residue is the PR #33 announcer state
contract, translated here.

iOS already had pure live-region dedupe
(resolveLiveRegionAnnouncement) and ChatAnnouncementCoalescer
(scrollback baseline, muted/outgoing filter, 1.5 s
coalesce). Added in AccessibleControls.swift:

- AccessibleStatusAnnouncementTracker: initial text seeds
  dedupe silently, blank resets, polite repeats suppressed,
  assertive errors re-announce even when identical; polite
  queues behind VoiceOver speech, assertive posts now.
  pc focus movement is not translated (no iOS analogue
  for a status label).
- ConversationAnnouncerLifecycle: IM/group/local identity,
  keep on re-render, replace stops the old coalescer and
  baselines the new conversation's scrollback, stop on
  deselect and on session end (disconnect/logout).
- LinkpointLiveRegionModifier gains announceInitial
  (default true, preserving every existing call site);
  status surfaces that mount with placeholder text pass
  false for the pc wrapper behaviour.

Catch-up G-695-1: host wiring — bind the lifecycle to the
visible IM/group transcript and adopt announceInitial:
false on placeholder status surfaces; exit-guard
preference toggle (pc confirmSessionExit) if Joe wants
logout confirmation optional. UNVERIFIED-ON-APPLE.

# Mirror cycle 577 — iOS leg

Target: Android PR #540 remainder convergence (merge
`7cbeceea`). Cycle 567 (`a155df5f`) already landed the
contract for Transactions receipts, offline LocalGrid
accounts + OAR, and the CACHE/NOTICES/PROFILE 22-screen
routes in `SharedStateSimStatsPolicy`; this cycle audited
that coverage against the PR #540 diff (56 files) and
filled only the genuine gap: the NOTICES and PROFILE
screens' content rules from `MoreScreens.kt`, which 567
recorded as routes + tab cases only. No duplicates.

## Gap filled (policy level, iOS parameters)

- Tab resolution: `ProfileTab` (`2nd_life`/`picks`) and
  `NoticesTab` (`im`/`system`) resolve from the stored
  sub-view; absent = Android default, present-but-unknown
  = same default with `recognised == false`.
- More placement: PROFILE avatar-creation, NOTICES
  world/social, CACHE viewer/system; CACHE reuses the
  storage & cache settings items, not a second cache UI.
- Notices: kind partition (IM = offer/web-link; System =
  simulator-alert/script-dialog/script-permission, reusing
  the existing `NotificationKind`), group notices only
  under System, empty-state rule (filtered empty and no
  group notices beneath), mark-all-read visibility (any
  unread, either tab), row display fallbacks (blank title
  em dash, blank subtitle/body omitted, unread emphasis),
  group-notice subject/meta/body fallbacks, empty-message
  keys, accessibility identifiers (`notices_screen`,
  `notices_tab_im/system`, `notices_mark_all_read`,
  `notices_empty_state`).
- Profile: fetch plan (profile + picks only with a self
  id; failures degrade to em-dash detail / empty picks),
  content plan (loading skeleton over both tabs, picks
  empty/list, 2nd Life detail), display fallbacks
  (born/about em dash, blank URL omitted), pick rows
  (blank name em dash, pick id subtitle), identifiers
  (`profile_screen`, `profile_tab_2nd_life/picks`,
  `profile_open_editor_btn`, `profile_picks_empty`).
- iOS translation: single-window NavigationStack push,
  44pt rows/chips (Android 48dp), safe areas, 760pt
  readable panel cap on iPad, no macOS window/menu code.

## Origin defects not copied

- Unknown stored sub-view silently switching screens
  (Android: non-`im` renders System, non-`picks` renders
  2nd Life). Here unknown resolves to the screen default
  and is flagged unrecognised for rewrite.
- Profile URL rendered as raw text with no scheme gate;
  here display text is kept but `profileUrlIsOpenable`
  is true only for http(s), so a stored `javascript:` or
  `file:` value can never become a tappable link.
- (567 defects remain not copied: `passwordHash` to UI,
  malformed-line deletion, regex OAR, stale/NaN stats.)

## Verification

swift_balance `([], 0)` on both modified Swift files
(vectors.py import, targeted), python replica of the new
decisions (tab resolution, kind partition, empty-state,
content plan, display fallbacks) PASS.
UNVERIFIED-ON-APPLE: no Xcode compile proof on this VM.

## Catch-ups

- G-577-1 live wiring: SwiftUI NOTICES/PROFILE/CACHE
  screens consume these plans (session notifications +
  group notices feed, mark-read actions, profile/picks
  requests, editor handoff, localized strings); joins
  G-567-1.
- G-577-2 Xcode/Appetize verdict on this head.

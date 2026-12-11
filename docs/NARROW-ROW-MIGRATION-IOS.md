# Narrow-row first migrations — iOS mirror of Android PR68 residual (#46)

Mirror cycle 444, iOS leg, STAGED behind the s896 execution-risk
flag (queue …443 → 444). Target Android
`dfa9fe26c89cfcc237f3cf00268e6c686547a6d5` (merge PR68, parents
`0cb89702` + `59773f46`, 6 files +710/−58), read exactly via PAT
gh.py GET (GH_LIMIT=1000000, STATUS 200), pinned as
`android-dfa9fe26-commit.txt`; InfoScreens object-row supporting
limit confirmed at that ref via contents GET (STATUS 200).
Apple proof pending — no Xcode, UNVERIFIED-ON-APPLE.

## Residual scope (428 credited, not re-mirrored)

Cycle 428 already staged the SafeListItem clamped slot budgets
16/10/12/56, the broadened raw-`ListItem` source-scan ban, and
the e258-C sweep (staged-cycle428, 70/70). This leg stages only
what PR68 originally added beyond that: the Chat/People/More/Info
first migrations and the original `SafeListItemLayoutTest` cases
428's vectors do not cover. No budget maths is reimplemented;
original-case pins are asserted against 428's `SafeListRowPolicy`
at landing.

## PR68 first migrations (exact)

- Chat IM row: headline `name` / `name · Blocked` and supporting
  last-message both gained 1-line ellipsis; trailing TextButton
  only when the other party is known and not self.
- Chat group row: leading Groups icon; headline (blank → `—`)
  1-line ellipsis; supporting preview 1-line ellipsis; trailing
  badge row (`N notice(s)` at 6dp, `Live`) is now conditional —
  slot is null when noticeCount = 0 and not active, instead of an
  always-present possibly-empty Row.
- People friend row: headline/supporting (status + ` · Blocked`)
  1-line ellipsis, leading status dot; wide icon-button row moved
  trailing → bottomContent, full-width horizontal scroll, padding
  start 32 / end 12.
- People radar row: headline 1-line ellipsis (bold when selected),
  supporting detail 2-line ellipsis; `ListItemDefaults.colors`
  replaced by containerColor secondaryContainer @ 0.45 alpha when
  selected else transparent; actions trailing → bottom scroll,
  padding horizontal 8 / vertical 2.
- More contact row: headline 1-line, supporting (note · link
  labels, fallback `No note or links`) 2-line ellipsis; trailing
  action row unchanged.
- More blocked row: headline/supporting 1-line ellipsis; Unblock
  outlined button stays trailing.
- Info object row: headline 1-line, supporting (owner · kind ·
  scale · distance) 2-line ellipsis; Touch/Sit(/Stand) buttons
  trailing → bottom scroll row, padding 16/16/8, spacing 6 → 8,
  labels 1-line ellipsis with Touch/Sit fallbacks, 48dp min size.

## Original layout-test cases not in 428

- #46 reproduction: width 360, leading 12, content 220×(40·scale),
  trailing 368·scale at fontScales 1/1.5/2/2.5 — content budget
  clamps to exactly 0, height ≥ 56.
- Extreme widths 0/8/16/32/48/120/200/240/320/411 × densities
  1/2.625/3.0 at fontScale 2 — row width = offered width, all
  budgets/placements non-negative (30 cases).
- Unbounded width intrinsic exactly 300, height 68; tight height
  40 at width 360 coerces to exactly 40.
- Normal width 400: content budget 240, placements x 16/52/304.
- Vulnerable-screen identifier preservation: friend_offer_tp_,
  friend_request_tp_, friend_remove_, friend_block_, radar_row_,
  radar_row_tp_, radar_block_, group_chat_item_,
  contact_open_profile_, blocked_unblock_, objects_row_,
  objects_touch_, objects_stand_, objects_sit_.
- Original narrow scan: only a raw row whose trailingContent
  contains a `Row` (balanced-parenthesis block extraction) is a
  violation — 428 broadened this; the narrow form is retained
  here as the #46-pattern regression scan.

## iOS translation

SwiftUI, touch, single-window, safe areas: descriptors in
`NarrowRowMigrationPolicy` (line limits + tail truncation —
Dynamic Type grows row height, never line count; action placement
trailing vs bottom horizontal-scroll row with point insets, safe
area added at landing; conditional slots omitted rather than
empty; identifier prefixes become accessibilityIdentifiers).
Group analogue exists (`GroupChatView.GroupConversationRowView`,
already carrying `group_chat_item_`); friend/radar/contact/
blocked/object rows have no dedicated iOS row views yet — policy
honestly unwired, no surface faked. 48pt object-action target
kept (clears the 44pt floor).

## Gaps

- G-444-1: s896 landing flag (queue …443 → 444), not re-asked.
- G-444-2: SafeListRow view (G-428-1) plus per-surface wiring of
  these seven specs; friend/radar/contact/blocked/object iOS row
  surfaces themselves.
- G-444-3: original-case pins asserted against 428 policy +
  XCTest/device proof (no Xcode here).
- G-444-4: base n/a — PR68 is app-shell UI, zero core/base;
  U-67 untouched.

Verification: `NarrowRowMigrationVectors.py` (see LANDING-NOTE
for count); `swift_balance` via fixed vectors.py import on both
Swift files. No Xcode compile, no on-device proof.

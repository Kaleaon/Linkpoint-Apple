# Mirror cycle 498 (iOS) — FlowRow reflow / overflow / single-axis panels

Android origin: PR #257 "Implement FlowRow reflow, overflow menus, and
single-axis scrollable panels" (merge `4b59010c`, head `8994a33d`,
23 files +1149/-649), WCAG 2.2 SC 1.4.4 (Resize Text) and SC 1.4.10
(Reflow) at compact 320x640 viewports, fontScale 1.0 and 2.0.

## What Android did

- Shared primitives: `ThemedFlowActionRow` (FlowRow wrapper),
  `OverflowMenuAction` + `ThemedOverflowActionMenu` (48dp trigger,
  destructive coloring, preserved testTags), `ThemedToolPanel`
  `scrollableBody` (single vertical scroll owner), panel titles wrap
  to 2 lines, radio title 2 / summary 3 lines.
- Header: `shouldCollapseHeaderActions(widthDp, fontScale)` =
  `width < 420 || fontScale > 1.3`; balance pill stays inline,
  Notifications / Theme & Layout / Account Hub / Teleport Back+Forward
  collapse into the overflow menu (`topbar_more_actions_button`),
  identifiers preserved across the collapse.
- Friends/Radar: primary 48dp Chat/Teleport stays inline, secondary
  actions move to `friend_more_*` / `radar_more_*` overflow menus,
  permission/toggle chips wrap in flow rows, 2-line names.
- Voice / error recovery / bug report / diagnostics / grid splash /
  teleport sheet / map: nested vertical scrollers flattened to plain
  columns inside one scroll owner, horizontal strips become flow rows,
  WebView traps replaced with summary cards + modal, scalable type
  instead of hardcoded sizes.

## iOS translation (not a copy)

- Wrapping geometry already existed: `WrappingFlowLayout` is the iOS
  FlowRow analogue (Director, GroupChat, TextMode). This cycle lands
  the missing decision layer, `ReflowOverflowPolicy`:
  - Collapse decision on the **safe-area-adjusted** available width
    (notch / split-view aware) and Dynamic Type scale, same 420pt /
    1.3 thresholds and boundary behaviour as Android's tests.
  - Action partition: primary always inline, secondary to overflow
    when collapsed, order and identifiers preserved, disabled state
    retained, destructive flag carried for menu role coloring.
  - Single-axis scroll plans: `singleVertical`, `flattenNested`,
    `flowWrap`, `none`.
  - Line limits: title 2, summary 3, status 4.
  - 44pt HIG touch-target floor (D90.1), not Android's 48dp.
- Foundation-only so SwiftPM (`LinkpointCore`) compiles and tests it;
  SwiftUI surfaces consume the decisions.

## Defects not copied

- Raw window width comparison (clips under safe areas) — safe-area
  width required; unmeasured/non-finite width collapses fail-safe.
- Raw fontScale trust — clamped to >= 1.0, non-finite treated as 1.0.
- No enabled state on overflow actions — explicit `isEnabled`.
- Duplicate/blank test tags rendered as-is — de-duplicated, blank
  dropped; empty overflow never shows a trigger.
- Hardcoded visible strings — localization keys only.

## Verification / status

UNVERIFIED-ON-APPLE; Appetize verdict owed (step 8 SwiftPM runs the
new tests, step 12 simulator compile). Live wiring owed: header
collapse + overflow `Menu`, friends/radar row menus, panel
`scrollableBody` adoption, Dynamic Type scale derivation at call
sites. Base consolidation candidate (U-67) for the shared thresholds.

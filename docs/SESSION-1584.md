# Session 1584 — Swift app compile, next layer

CI at 4b1ad4bc (s1583): Lint workflows SUCCESS, static
guardrails SUCCESS, Swift Lint FAILURE (pre-existing format
debt), visionOS `unknown platform: visionossimulator`
(infra), simulator still running at audit. The ed772168
simulator suite finished 4646 tests / 0 failures; its job
was red only on the later base XCFramework step s1582/s1583
then cleared.

Device and macOS jobs now fail compiling the Swift app, one
layer past s1583's 12 errors:

- macOS, AbuseReportSheetView:152 — ternary mixing
  `.primary` (HierarchicalShapeStyle) with `.red` (Color)
  in `foregroundStyle`. Both branches are now explicit
  `Color.primary` / `Color.red`. The same shape in
  RlvaAuditSheetView:33 (`.orange` / `.secondary`) is fixed
  the same way before it becomes the next layer.
- macOS, AbuseReportSheetView:280 — `AccessibleSwitchRow`
  has no `accessibilityId:` parameter; its init
  (AccessibleControls.swift) takes `accessibilityIdentifier:`.
  Renamed, value unchanged.
- Device, GroupInfoHubView:1105 — `socialChatStore.signedInAgentId`
  is `private`. Two more external readers exist
  (DockedPanelHostViews, WorldViewportHostView), so the
  declaration in SocialChatStore is now `private(set)`:
  readable by the shell, writable only by the store, as
  before.

UNVERIFIED-ON-APPLE (no Xcode in sandbox); swift_balance
([], 0) on all three edited files, no trailing whitespace.
iOS shell only, nothing to mirror.

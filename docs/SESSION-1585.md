# Session 1585 — theme-token guardrail + next Swift layer

CI at c8a4be6f (s1584): Swift Lint FAILURE (pre-existing
format debt), visionOS `unknown platform: visionossimulator`
(infra), device and simulator still running at audit. Two
regressions from s1584's own fix: static guardrails and the
ShellCheck/actionlint job (which runs the same guardrails)
failed the theme/typography check — the explicit
`Color.primary` / `Color.red` and `Color.orange` /
`Color.secondary` ternaries are raw UI Color literals.

Both sites now use theme tokens, which also keeps both
ternary branches one type (`Color` via `LinkpointRGB.color`):

- AbuseReportSheetView submission banner text:
  `theme.scheme.onSurface.color` when submitted,
  `theme.scheme.error.color` otherwise (was primary/red).
- RlvaAuditSheetView status icon: `theme.extra.warn.color`
  when RLVa is enabled, `theme.scheme.onSurfaceVariant.color`
  when disabled (was orange/secondary).

Both views gain `@Environment(\.linkpointTheme)`.

macOS compile moved one layer past s1584 and stopped at
McpControlCenterView:182 — the same `AccessibleSwitchRow`
label defect s1584 fixed in AbuseReportSheetView:
`accessibilityId:` renamed to the init's
`accessibilityIdentifier:`, value (`enableTag`) unchanged.
A code search for `accessibilityId:` across the repo plus a
call-site scan found this was the only remaining
`AccessibleSwitchRow` misuse; the other hits are legitimate
parameters of other components (ThemedHudChip, EEP sliders,
settings rows).

UNVERIFIED-ON-APPLE (no Xcode in sandbox); swift_balance
([], 0) on all three edited files, no trailing whitespace.
iOS shell only, nothing to mirror. The staged c783 PiP
localization stage is untouched and still to land.

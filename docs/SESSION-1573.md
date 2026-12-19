# Session 1573 — guardrail ratchet, group-notice test, ProgressView audit

CI on 14bc4c3b (session 1572): simulator failures down to 10 unique
asserts / 8 tests. Lint workflows + static guardrails failed only on
the reachability ratchet: ceiling 1875 > actual 1874, stale entry
`EndpointSecurityPolicy.requireHttpsOrLoopback` (wired in s1571).
Swift Lint failure pre-existing; macOS/iOS-device/visionOS still the
base XCFramework layer.

## Changes

- `scripts/policy-reachability-baseline.json`: remove the stale
  `requireHttpsOrLoopback` entry, lower
  `max_unwired_policy_symbols` 1875 -> 1874.
- `GroupNoticeComposerTests`: the s1572 c767 guard wiring made a
  valid notice while disconnected return the reconnecting copy, but
  the dispatch test never bound a session. It now asserts the
  disconnected outcome first (no dispatch), then binds a session
  before the successful dispatch path.
- AccessibleLoading audit (12 raw `ProgressView()` sites in 8 files):
  every spinner is decorative beside visible text or a button label,
  so each gains `.accessibilityHidden(true)`. Files with no live
  status region gain one carrying existing localized copy, no new
  strings: AbuseReport submit row polite-announces the sending copy
  while submitting; GestureEditor loading row and region-restart
  landmark loading row carry `.linkpointLoadingStatus` with their
  existing labels (the latter view also gains the locale
  environment it now reads); parcel-video placeholder spinners carry
  the common loading status.

Remaining simulator asserts after this: AccessibleTextField audit,
Diagnostics persisted-session, Filament refraction resize + PBR
unify x2, GroupInfo invitable/stream x2.

UNVERIFIED-ON-APPLE: verified on Linux by replica of the audit
scanner over the edited files (12/12 compliant), swift_balance,
JSON re-parse. No Apple compile/run in this sandbox.

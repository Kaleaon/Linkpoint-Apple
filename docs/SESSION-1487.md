# Session 1487 — @showloc=n on diagnostics/help telemetry

CI: dbd5271b (cycle 732) Lint 50223983072 SUCCESS — the
s1486 reachability fix holds — Swift Lint & Format
50223983002 + Appetize 50223985659 FAILURE. af5ced68 Lint
50223247255 SUCCESS, Appetize 50223247374 FAILURE. The
SwiftFormat / XCFramework+guardrails layers are unchanged.

Audit: s1481 gated the docked panel's current-region row
and s1485 the minimap, but two telemetry surfaces still
printed the real region under `@showloc=n` — and both let
it leave the device. `DiagnosticsSummaryView` fed the raw
region into the summary lines and the telemetry snapshot
text, which the copy-summary, copy-telemetry, and share
actions export verbatim. `HelpAndAboutView` showed the raw
region in its info rows and in the copyable/shareable
system-info text.

Landed:

- `RlvaUiGateDecision.telemetryRegionName(_:hideLocation:)`
  pure helper: blank stays blank so callers keep their
  honest "not connected" line; a real name under the lock
  becomes "hidden by an RLVa restriction (@showloc)",
  never a false "not connected"; unlocked names pass
  through trimmed.
- Diagnostics summary + telemetry snapshot (display and
  every copy/share export derived from them) read the
  gated name from the live commerce-store decision. The
  store is root-injected for both scenes, so no caller
  changes were needed.
- Help & About region row + system-info export read the
  same gated name; its diagnostics sheet re-gates itself.
- 1 XCTest for the helper's four cases.

Display/export only: session state, teleport, and the
bug-report session context keep the real region — support
reports are user-initiated and region is load-bearing
there. The abuse-report prefill (region + coordinates)
is likewise untouched this session; whether its sheet
should hide the prefill from the reporter under the lock
is a separate call. iOS shell wiring; nothing to mirror.
UNVERIFIED-ON-APPLE (Linux VM, no Xcode).

Remainder: localized biometric reason, localized
notices, @tplure offer surface, G-702-1, G-715-1,
G-701-1 SellLand, burst #1546, on-device.

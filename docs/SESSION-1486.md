# Session 1486 — reachability ratchet after cycle 731 wiring

CI on db9b3efc (mirror cycle 731): Lint 50221230134,
Swift Lint & Format 50221230137, and Appetize 50221230173
all FAILURE. On 98f877af Lint 50221027049 was SUCCESS
(Swift FAILURE, Appetize cancelled), so the Lint flip is
new and owned by the cycle-731 landing, not the
pre-existing SwiftFormat / XCFramework+guardrails layers.

Job log for 50221230134: shell syntax, ShellCheck, and
actionlint passed; `scripts/check-reachability.py` failed
with a stale allowlist entry —
`Linkpoint/WearableLinkFetchPolicy.swift` is now
reachable from LinkpointApp.swift because cycle 731
host-wired its prefetch queue into WearablesController,
and the `max_deferred_files` ceiling (35) exceeds the
actual unreachable count (34).

Landed:

- `scripts/reachability-allowlist.json`: removed the
  WearableLinkFetchPolicy deferred entry, ceiling
  35 -> 34 (34 entries remain).
- `scripts/policy-reachability-baseline.json`: removed
  the matching zero-caller entry before the policy gate
  (skipped in the failed run) could fail on it the same
  way, ceiling 34 -> 33 (33 entries remain). Cross-file
  parity holds: allowlist *Policy.swift entries equal
  baseline entries.

Ratchet bookkeeping only; no Swift changed. Nothing to
mirror. UNVERIFIED-ON-APPLE; the next Lint run is the
proof for the reachability steps.

Remainder: showloc telemetry/SLURL surfaces, @tplure
offer surface, G-702-1, G-715-1, G-701-1 SellLand,
burst #1546, on-device.

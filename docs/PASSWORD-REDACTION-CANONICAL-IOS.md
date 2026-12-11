# Mirror cycle 451 (iOS leg, STAGED) — canonical password redaction

2026-12-11. STAGED behind s896 — do not push to
Kaleaon/Linkpoint-Apple (head 22510a82). Queue …449 -> 450 -> 451.
Apple proof pending (no Xcode), UNVERIFIED-ON-APPLE.

## Realignment (2026-12-11, supersedes decision below)

Android landed `ffc5db73` harmonising MCP redaction to the
house form `password=[REDACTED]`. Canonical is now exactly
`[REDACTED]`, superseding this leg's earlier `***` canonical
and the E-test `<redacted>` form; both earlier spellings are
legacy-only (detect/normalise, never emit). Policy, tests and
vectors updated accordingly (28/28). The evidence/decision
sections below are retained as superseded context. Staged
445/449 still pin superseded forms on disk — realignment
owed there at landing, in queue order.

## Question

G-449-1: which redaction spelling is canonical — the E-test form
`password=<redacted>` or the shipped-code form `password=***`
(three asterisks)? Staged 445's policy and test already use
`***`; staged 449 pins both forms and harmonises neither.

## Evidence (PAT route, ~/workspace/custom-connectors/custom.github-pat/CONNECTOR.md)

Fetched via the Apple goal's fixed `gh_file.py` from
Kaleaon/Linkpoint-Android at both the E commit
5959400e1f409846bf418f3b11eb1c38b9743f84 and current head
c5f6d57bc7794e069a1eb58ea63ac13fbbfa57db (fresh `heads.py`):

- Code (producer): `core/src/main/kotlin/app/linkpoint/core/mcp/McpPolicyController.kt`,
  blob 4c437488af89e98a69d81c10f4e476225fdd103e at both refs
  (byte-identical). `summarizeArguments` (line 331): any key
  containing `password` or `token` (case-insensitive) renders
  `"***"`; other values `take(48)`; pairs joined `", "`, summary
  `take(160)`; empty -> `(no arguments)`. `recordAudit` stores
  that summary (again `take(160)`) — it is the only producer of
  shipped audit-log summaries, so shipped logs read
  `password=***`.
- E-test (assertion): `core/src/test/kotlin/app/linkpoint/core/McpServerAndPolicyTest.kt`,
  blob 40270fa8893b8b24df3ba5143d2122e85b515f5e at both refs.
  Line 436 asserts `entry.summary.contains("password=<redacted>")`
  for the `login_credentials` / `SuperSecretPassword123` scenario.
  Against the producer above that assertion cannot pass; the
  no-leak assertion (line 435) is the sound half.

## Decision

~~Canonical = shipped-log form `***`.~~ SUPERSEDED by
`ffc5db73`: canonical = house form `[REDACTED]` (see
Realignment above). `<redacted>` and `***` are legacy-only.

## Staged alignment

`PasswordRedactionCanonicalPolicy.swift`: `canonicalValue = "[REDACTED]"`,
sensitive-key rule, `pair`/`summarize` translating the Android
48/160/`(no arguments)` contract, `isCanonical`,
`containsLegacyTestForm`, and `normalizeLegacy` (rewrites only
exact `password=`/`token=` legacy pairs (`<redacted>` and
`***`) in imported summaries; never un-redacts). Tests
(5 XCTest) assert `password=[REDACTED]` for the exact E-test
scenario. At landing, 445/449 pins are realigned to
`canonicalValue` in queue order.

iOS parameters only: pure policy for a touch/single-window audit
surface (safe areas, Dynamic Type); redaction happens once at
production, so iOS background/foreground lifecycle never
re-derives a summary from secrets. No macOS code/settings copied
(macOS divergence is the macOS leg's to reconcile; this leg
follows Android `ffc5db73` house form).

Gaps: G-451-1 CLOSED by Android `ffc5db73` (`[REDACTED]`).
G-451-2 macOS realignment to `[REDACTED]` (macOS leg).
G-451-3 Xcode proof pending. G-451-4 staged 445/449 pins
still superseded forms, realign at landing.

# Session 1667 — typed MCP URL validation reasons

Android delta since 97b913b3 is 15 commits (PR sweep
merges, typed core reasons, SharedMedia/GLES/skin,
event-queue #32 fix, and 24cffd6e typed MCP URL
validation reasons localized at consumers). Taken
here ahead of the queued update-failure slice: it is
the newest direct delta and the direct successor of
cycle 837's typed relay status.

Landed: `McpUrlValidationReason` (13 kinds — every
iOS relay/public validation branch) on
`McpUrlValidation.invalid(reason:kind:)`, English
reason seam preserved byte-identical from the kind's
`englishText`; `McpRelayStatus.validation(kind)` so
relay start failures localize through the cycle-837
status labels; catalog
`shell.mcp.relay_validation_*` 13 keys x11 verbatim
Android 24cffd6e (catalog 4859 -> 4872, pre-existing
asserted unchanged, sorted, no placeholders); typed
`L10n.Shell.Mcp` keys + allKeys;
`McpUrlValidationLabels` (English defaults,
localized(in:), cycle-822/830 per-field degradation)
nested in `McpRelayStatusLabels`; live consumers
localized in the in-app locale — public/relay URL
field supporting text and the control-center relay
status. Coordinator public-URL `failStart` keeps the
English reason (no locale in the coordinator;
disclosed). Android's blocked-non-public-host kind
and relay-token kinds have no iOS branch/surface, so
they are not mirrored — no fake checks invented.

CI at session start: b279356a lint/ShellCheck
FAILURE, Appetize in progress, builds unreported;
5f0f458c same lint class, Appetize cancelled.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance
via vectors.py import, catalog JSON parse + sorted /
pre-existing-unchanged assertions, anchor counts.
CI verdict owed.

Catch-up: update-failure i18n 0f8ad6ae App-Store
adaptation, typed core reasons 8689bc4b, c836
QuickTouchRlva stage, minimap halos,
plurals/bg-telemetry, coordinator failStart locale,
on-device proof.

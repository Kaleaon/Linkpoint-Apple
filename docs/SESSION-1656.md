# Session 1656 — CI unblock: AO store-test isolation + picker reachability

CI on 9ae3f83f (s1655): simulator FAILURE root-caused from
the job log — every error is main-actor isolation in
`ClientAoTests`: `testStoreAoDrawerOptionsAndSlotConfig`
(s1654) and `testStoreRenameSetAndMoveAnimation` (s1655)
construct the `@MainActor` `ClientAoStore` from nonisolated
test methods. Every older store test in the file already
carries `@MainActor`; these two were added without it.
fb6d615c (s1653) simulator/macOS/device all SUCCESS, so
the controller facet itself is CI-confirmed; ae0422aa
reported only lint-class checks.

Guardrails on 9ae3f83f: localization lint PASSED, then
reachability failed — unreachable Swift files 18 > ceiling
17, the one unlisted file being
`Linkpoint/PickerFilterGenerationPolicy.swift` (mirror
c824/c825). Its header states the truth: the picker sheet
still filters synchronously in the view body, so there is
no async filter for the generation gate to guard yet.
Rather than fake a call site, the file is recorded in
`scripts/reachability-allowlist.json` as
`ui_wiring_pending` (wave-3-inventory-appearance) with the
dependency named, ceiling 17 -> 18, deferred count 18.

Android head dfd492b7 unchanged — no delta to mirror.

Still queued: 11 missing AO slots vs Android, picker
async-filter wiring (removes the allowlist entry), macOS
AO facets (staged-only gate stands), Traveller/Privacy
Shield/c817 plurals/PiP didStart/cache remainders,
on-device. UNVERIFIED-ON-APPLE (Linux sandbox); the
simulator + guardrails verdicts on this commit are the
proof to check next session.

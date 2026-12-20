# Session 1657 — AO codec trunk field order + rename-alert audit allowlist

CI on d6d0d497 (s1656): device SUCCESS; simulator and
macOS FAILURE sole shared cause
`AccessibleTextFieldAuditTests` — the s1655 rename-set
alert's raw `TextField` in `ClientAoSettings.swift` was
not in the audit allowlist (simulator also had one
`WorldToolsAndMuteListTests` teleport `timedOut` vs
`confirmed`, timing-shaped, not touched here). visionOS,
guardrails, lint/strict/ShellCheck FAILURE as before.
4cf8dfd3 (mirror c829) builds in progress at audit;
guardrails/lint-class FAILURE.

Android delta since 8940b465: 89689b88, 14 commits —
i18n batches (Auto-Pilot TalkBack, transcript sender
headers, graphics backend summaries, transaction receipt
/ local-grid status), CI/lint fixes, SharedMedia refactor.
Queued as mirror candidates; this session took the
flagged codec defect instead.

## Codec order (mirror c829 flag)

Android `PresenceAndAo.kt` writes
`set|...|yieldToHudAo|sitMode|mouselookStandDisable`;
iOS wrote `...|yieldToHudAo|mouselookStandDisable|sitMode`,
so an Android-written profile decoded on iOS swapped
smart-sit and mouselook-disable (Android's decoder already
tolerated both orders). Now:

- Encode emits trunk order.
- Decode accepts both: sit-mode key in field 7 = trunk
  order, boolean in field 7 = legacy iOS order, mirroring
  the trunk decoder.
- `testCodecSlotConfigRoundTripAndLegacyDecode` encoded
  assertion updated to `|true|SMART|true`; new
  `testCodecTrunkAndLegacyIosFieldOrderDecode` pins both
  orders decoding identically and trunk-order encode.

## Audit allowlist

`ClientAoSettings.swift` rename-set field added to
`AccessibleTextFieldAuditTests.rawFieldAllowlist` under
the existing single-field system `.alert` prompt category
(same as GraphicsSettings preset name, Inventory rename).

UNVERIFIED-ON-APPLE (no Xcode on this VM).

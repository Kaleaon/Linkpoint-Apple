# Session 1650 — AO per-slot model + codec facet

Android delta since 5176cc1e: none (head unchanged).
CI: 625628ae builds in progress at audit, guardrails/
lint/strict/ShellCheck failure (known); d0a60766
simulator+device+macOS success, visionOS/guardrails/
lint/strict/ShellCheck failure.

Landed the bounded model+codec facet of Android
88a4220f (Firestorm-parity AO per-slot cycling,
Mouselook disable, Smart Sit, set rename) in
`Linkpoint/ClientAo.swift`:

- `ClientAoSlotConfig` (cycle/shuffle/interval,
  5-600 s clamp, 30 s default) and
  `ClientAoSitOverrideMode` (off/smart/always,
  case-insensitive `fromKey`).
- `ClientAoSet` gains `yieldToHudAo`,
  `mouselookStandDisable`, `sitOverrideMode`,
  `slotConfigs` (all defaulted; existing call sites
  unchanged), plus `resolvedSitOverrideMode()`,
  `slotConfigFor(_:)` (STAND derives cycle-on from
  legacy fields), `withSlotConfig` (STAND mirrors
  legacy fields), `withSitOverrideMode` (legacy flag
  sync), `withAnimationMoved` (no-op out of range).
- Codec: set line gains trailing
  yield/mouselook/sit-mode fields and `slotcfg|`
  lines, byte-compatible with Android `AoCodec`;
  legacy files decode with legacy defaults.

Queued (no fake wiring): controller per-slot cycling/
transport stepping, mouselook/smart-sit runtime
suppression, drawer UI + 17x11 strings, set rename UI.
UNVERIFIED-ON-APPLE.

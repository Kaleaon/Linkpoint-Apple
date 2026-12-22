# Mirror cycle 923 (iOS) — studio-plan prim-body decode

Android delta 0c5697a4..cf4a328b is one verbatim
InventoryActionSheet extraction, no iOS contract.
Advanced the s1771-owed prim-body decode:
`StudioPlanPrimBodyCodec` beside the envelope codec
in LocalizedStrings.swift, mirroring Android
`parsePrim`/`parsePrimParams`/`parseVec3`/`parseQuat`/
`inferPreset` (StudioPlanRezzer.kt:219-386 @cf4a328b)
and `PrimPreset` (Models.kt): name 63/blank fallback,
description 127, 18 params with per-field defaults,
case-insensitive preset else inference (hole nibble
masked, Android order, box floor), vec3/quat defaults
and normalization (1e-6 identity fallback), flags.

Light/lightImage/flexible/textures are NOT decoded
yet; their presence is recorded in
`undecodedSections` so rez can refuse a body whose
appearance iOS would drop. Wizard sheet, .pfs
picker, and rez remain owed. Android throws
uncaught on non-object prim/params/flags/sections
and non-array vectors; iOS fails closed as
`.invalidJson` (flagged). Name truncation counts
graphemes vs Kotlin UTF-16 units (flagged).

UNVERIFIED-ON-APPLE (no Xcode): swift_balance +
python replica only; 3 XCTest added for CI.

# Mirror cycle 478 (iOS) — design-token contract

Android PR #235 merge `5de466d5` (20f +5739/-543): canonical
`canonical-tokens.json` snapshot of linkpoint-design
(schemaVersion 1), Gradle codegen + parity-verify wired into
check/CI, 62 palettes (43 canonical + 19 extension), 21 layouts
(13 + 8), 7 explicit M3 surface tokens on canonical palettes,
layout aliases (art_deco→rule_rail, modern_glass→liquid_glass,
material3→m3_expressive, sweep→lcars, tiles→metro,
glass→frutiger_aero, rules→rule_rail), palette alias
pipboy→pipboy_green, rule_rail 0 corners, press serif body.

iOS translation: `DesignTokenContractPolicy.swift` lands the
contract (counts/keys/aliases/resolution/surface precedence/
drift rules), not generated copies. Credited: Palettes.swift
56 packs, Theme.swift 17 layouts + derived surfaces, cycles
370/472. Exact gap: palettes vaporwave/retro_os/cassette/
bauhaus/midcentury/vaulttec; layouts swiss/brutalist/
skeuomorph/cyberpunk (new NavChrome cases land only with their
exhaustive-switch shells). Catch-up: snapshot import + codegen
drift check in CI, explicit surface values in Theme, 6 palettes,
4 layout shells. UNVERIFIED-ON-APPLE; Appetize verdict owed.

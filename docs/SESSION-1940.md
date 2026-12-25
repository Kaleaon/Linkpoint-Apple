# Session 1940 — radial pie token-carried high contrast

Android wave-24b `8be52dca` (head at audit; delta since
`16a08e9e` is `0a5ef750` roborazzi baseline churn plus
`8be52dca` guardrail/stale-pin fixes) closed a silent-drop
hole in `resolveRadialPieSliceColors`: a caller passing
pre-resolved high-contrast `ThemedControlStateTokens`
without repeating the flag got AA floors. The tokens now
carry `highContrast`, and the pie floors use
`effectiveHighContrast = highContrast || stateTokens.highContrast`
(text 7.0 / chrome 4.5 when either is set).

iOS tokens already carried the flag (s1931), but the
frosted (c1050) and gloss/Pip-Boy (s1937) radial pie
policies took the bare flag only. This session adds
token-taking overloads to both policies in `Theme.swift`:
`effectiveHighContrast(highContrast:stateTokens:)`, floor
and tint-envelope resolvers, and `resolveInactive` /
`resolveGlossText` / `resolvePipBoy` forms that delegate
through the effective flag. A future pie host passing HC
tokens can no longer silently drop to AA by omitting the
flag; hosts with no token set keep the bare-flag forms.

Android's live caller now also passes the flag (its
`remember` keys include `highContrast`), so the c1051
caller-omission defect is fixed upstream and not copied.

Verification: swift_balance ([], 0) on both Swift files,
python replica 12/12 of the effective-flag/floor table,
XCTest `testRadialPieTokenCarriedHighContrast1940`
(all four flag/token combinations, frosted and Pip-Boy
resolution at HC floors from tokens alone), trailing
whitespace 0, readback at the landed commit.
UNVERIFIED-ON-APPLE (Linux VM, no Xcode).

Still owed: iOS radial pie host + tint/envelope builders
(calling these overloads), group-perm/legacy-bake host
wiring, cold-start host, on-device proof. Mac seam owed
at the staged-only gate.

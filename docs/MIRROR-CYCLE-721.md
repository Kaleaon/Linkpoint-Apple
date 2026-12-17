# Mirror cycle 721 — iOS leg

Target (a): Apple head moved 4ff20a39 -> 456a7e63 mid-leg
(PR #320 DeRezObject Take/Take Copy merge, iOS origin —
nothing to re-mirror); Android d7ca4d1f is a Gradle-cache
merge, and the genuine contract past it is 7afd2dcc
"sync shader warmup masks for water fog and PCSS"
(G-715-1 water fog).

Landed as pure policy in the existing reachable
`PbrMaterialUnifyPolicy.swift` (no new file, no pbxproj or
ratchet change): `MaterialVariantWarmupPolicy` with
Filament `UserVariantFilterBit` values from the bundled
`MaterialEnums.h` and the exact Android mask table —
`water` warms the unlit fog variant (was unlit base, so
its fog specialization compiled late), lit scene
materials gain VSM only while PCSS is active,
`prim_lit_blend_2pass` never takes VSM, unlit groups
ignore SSR/VSM, unknown names fall back to the scene mask.

Not done here: Metal renderer-host consumption of the
mask and verifying each bundled `.mat` fog declaration
against the table — that stays G-715-1 remainder with the
G-693-1 renderer host. UNVERIFIED-ON-APPLE (no Xcode).

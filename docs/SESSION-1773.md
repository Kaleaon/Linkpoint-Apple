# Session 1773 — studio-plan full decode + duplicate failure-type fix

CI: 2ace961c and 73441847 Lint/Swift Lint/Appetize all completed/failure (standing class). Android f11679c4..78917dd9 ahead1 GroupsRolesSubView extraction only, no iOS contract.

Fixed a compile break found while scoping the wizard chunk: `StudioPlanParseFailure` was defined twice at top level in LocalizedStrings.swift (c916 labels + s1771 envelope codec). The labels definition now carries `Error` conformance and the duplicate is removed, so codec failures render through `StudioPlanFailureLabels` directly.

Landed the full decode the wizard/rez coordinator consume: `StudioPlan` + `StudioPlanCodec.parse` assembling prim bodies and envelope in Android validation order (`StudioPlanCodec.parse` StudioPlanRezzer.kt:141-183 @78917dd9 — prim failures beat root-index/local-texture failures), plus `referencedLocalTextureIds()` (kt:89-110: default face, explicit faces, spotlight, first-reference dedup; iOS scans explicit faces ascending since its dictionary lost Android's insertion order — flagged). Local-id test uses the existing `LocalTextureRegistry.isLocalTextureId` synthetic namespace.

2 XCTest (full decode + referenced-id order/dedup, failure precedence + labels rendering). Wizard sheet/.pfs picker and rez application still owed, disclosed.

UNVERIFIED-ON-APPLE (no Xcode): swift_balance + python replica only; XCTest added for CI.

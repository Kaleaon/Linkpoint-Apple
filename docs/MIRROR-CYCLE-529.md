# Mirror cycle 529 — iOS leg

Android PR #388 "Add temporary and permanent object/avatar
derender with Asset Blacklist manager" (merge
2969e5701db536ae1266f8b21fc721f763bdce03, 19 files
+1518/-36, shipped v2.0.0.433) mirrored to iOS as
`Linkpoint/AssetBlacklistPolicy.swift` +
`LinkpointTests/AssetBlacklistPolicyTests.swift` (14 tests).

Landed: beeed38aec054bd9e3e59bedff2e6310260b854e on a4261ee3.
Appetize 49107454981 completed/SUCCESS, all steps 1-16
(G-529-2 closed; compile+simulator-test verified).

Contract: temporary (session) vs permanent (persisted)
entries; types Object/Avatar/Texture/Sound; self-avatar
and zero-UUID guards; promotion temp -> permanent;
restore; clear-temporary on logout/disconnect/region
change; permanent reload on CONNECTED/account switch;
object/avatar vs texture vs sound id sets; parent-chain
derender (linkset children, attachment roots/children);
JSON codec cap 5000, name 160, region 120; persistence
key `asset_blacklist_v1_<sanitized account/grid>`;
manager scope/type/search filter.

Prior iOS credit: "blacklist" layout slot (LayoutModel,
DockedSessionWindow); mute/jelly decisions stay separate.
No store existed — that was the gap.

Defects not copied: unknown type decoding as Object;
encode keeping zero/duplicate ids decode drops; unbounded
store + version bump on no-ops; parent walk depth 8 with
no cycle guard; timestamp-only ordering ties; UTF-16
caps and trim asymmetry. See header of the policy file.

Catch-up:
- G-529-1 (pure-Swift asset blacklist wiring): **CLOSED** — `AssetBlacklistStore` is wired in `SessionBridge.swift` (per-account/grid permanent persistence via `AssetBlacklistPolicy.persistenceKey`/`encode`/`decode`, temporary clear on logout/disconnect/region-handle change, live scene snapshot filtering), `FilamentWorldPipeline.swift` (culling candidate skip via `isObjectDerendered`), `WorldViewportHostView.swift` (48 pt Temporary Derender & Permanent Blacklist actions on `pickActionCard`), and `LinkpointApp.swift` (`AssetBlacklistManagerView` in the `"blacklist"` panel slot with scope/type/search filters, Restore, and Clear Temporary).
- Remaining `linkpoint-base` FFI follow-up: particle/texture suppression and in-world sound blacklisting once shared-core texture/sound pipelines expose asset-level skip hooks (base untouched).

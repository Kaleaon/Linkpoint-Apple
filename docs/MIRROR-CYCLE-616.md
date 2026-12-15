# Mirror cycle 616 (iOS) — @Observable follow-through: G-615-1/G-615-2

UNVERIFIED-ON-APPLE (no Xcode on this VM; CI/Appetize verdict owed).

## G-615-1: assetBlacklistSnapshot invalidation (fixed)

`SessionBridge` is a plain `@MainActor` coordinator, not
`@Observable`; all UI state lives in the seven domain stores.
It nevertheless stored its own `assetBlacklistSnapshot` (plain
`var`) plus a second `AssetBlacklistStore`, duplicating
`SocialChatStore`'s tracked snapshot/store. After the #192
`@Observable` migration, `AssetBlacklistManagerView`
(LinkpointApp.swift) read `session.assetBlacklistSnapshot`
with no Observation registration, so restore/clear/derender
never invalidated the manager view; the two stores also
diverged (scene culling + manager on the bridge store,
MuteAndBlacklistView on the social store, both persisting to
the same key).

Fix, without notify-all and without making the 7k-line
coordinator `@Observable`:

- `SessionBridge.assetBlacklistStore` /
  `assetBlacklistSnapshot` are now computed forwarding to
  `SocialChatStore`'s store and tracked snapshot. A view
  reading through the bridge registers with Observation on
  the underlying tracked property, so only snapshot readers
  invalidate.
- `derenderObject` / `restoreBlacklistedAsset` /
  `clearTemporaryBlacklist` delegate to
  `SocialChatStore.addAssetBlacklistEntry` /
  `removeAssetBlacklistEntry` / `clearTemporaryAssetBlacklist`
  (publish + persist + `onLocalDerenderChanged` scene removal;
  derender previously skipped the scene-removal callback).
- Duplicate login load removed: `socialChatStore.bindSession`
  already loads permanent entries (signedInAgentId set first).
- Snapshot publishing is equality-suppressed
  (`publishAssetBlacklistSnapshot`): reload/reset with
  identical entries no longer invalidates readers.
- Regression test: observation tracking on the snapshot —
  add invalidates once, duplicate add does not, clear does.

## G-615-2: @ObservationIgnored audit (bounded subset)

Subset: the seven domain stores (SocialChatStore,
SessionLifecycleStore, TeleportStore, VoiceStore,
CameraDirectorStore, CommerceInventoryStore,
RenderingSettingsStore) — 345 ignored properties:
193 callbacks, 119 private internals, 18 `let` constants,
15 public vars. Public vars are gateways/coordinators/lazy
adapters or timing config, except:

- `CommerceInventoryStore.maintainerLiveTransfersEnabled`
  (Bool UI/policy gate, ignored) — same-class stale risk;
  now tracked.
- `private(set)` suspects checked and left ignored with
  reason: Social `capabilities`/`endpointSecurityPolicy`
  (written on bind, no in-file UI read; capability UI reads
  tracked `muteCapabilities`), Rendering
  `latestCameraPosition` (per-frame; tracking would
  invalidate per tick), `filamentLightCount` and
  projector/water bindings (renderer-internal, equality-
  guarded writes), Lifecycle `diagnosticsRefreshScanCount`
  (diagnostics/test counter only).

Remaining ignored properties outside the seven stores
(20 further files from code search) were not audited this
cycle — G-616-1. CI layers (Appetize/SwiftFormat) remain
open — G-616-2.

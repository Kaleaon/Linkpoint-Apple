# Mirror cycle 639 — iOS leg (G-638-1 subset)

Appetize successor 49671397486 on f2f979a1: iphoneos + simulator
failed, macOS still in progress at landing, visionOS non-blocking
failure. iphoneos annotations are the same G-638-1 layer as
49668321140 (no new iphoneos drift). Simulator shows a NEW layer
(queued G-639-1): FilamentWorldRenderEngine.swift:751 `MSAA4x`
renamed to `msaa4x`, :1192 argument `textureId` must precede
`color`; ParcelInfoView.swift:789 `locale` not in scope.

Landed subset (iOS parameters: touch/single-window shell, strict
lifecycle — compile-drift repair only, no protocol change):

- `SessionBridge`: `lifecycleStore.capabilities` (x3) ->
  `sessionCapabilities`, the store's actual filtered capability
  dictionary (`applyCapabilities`); `.logout` ->
  `.explicitLogout`, the real `TeardownKind` case; derender
  `regionName` -> `teleportStore.minimapSnapshot?.regionName ?? ""`
  (same source the teleport paths use).
- `SessionBridge` live-profile/social helpers (fetch/update own
  profile, friend request, teleport offer, mute list/mute/unmute)
  were declared inside `CachingHttpBridgeAdapter`, where `session`
  and `lifecycleStore` do not exist and `LiveResidentProfileGateway`
  calls them on the bridge. Closed the adapter and reopened them
  as `extension SessionBridge` (same file, so `private session`
  remains accessible; @MainActor isolation inherited).
- `IosWebRtcVoiceEngine.setInitialIceServersOverride`: the two
  group-join call sites passed `beginJoin`'s resolved initial ICE
  list to a method that did not exist. Implemented as a one-shot
  override consumed by the next peer construction (wins over
  cached/grid defaults, then cleared so a later join cannot reuse
  stale servers); live peers, if any, get `updateIceServers`.
  Empty list clears a pending override.
- `LinkpointApp` AssetBlacklistManagerView: bare-footer `Section` pinned
  with `footer: { EmptyView() } (header already Text)` for the generic `V` inference
  failure at :2562.

Still queued: `ViewerSession.copyTaskInventoryToFolder` (base verb
unlanded — do not stub), DockedPanelHostViews type-check timeout,
Apple-repo macOS-target WorldViewportHostView redeclaration +
VoiceCallKitCoordinator UNNotificationResponse, G-639-1 simulator
layer above, on-device proof. UNVERIFIED-ON-APPLE (no Xcode here;
swift_balance + replica only).

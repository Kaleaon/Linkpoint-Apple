# Session 1562 - SwiftPM test stale-API batch

CI b98f368e (s1561): Lint workflows SUCCESS, Appetize FAILURE.
Mirror c773 landed cbe871a8 (group powers bits); its Appetize
simulator job: 29 unique Swift errors, down from 49 (s1561
top-4 clusters cleared). Swift Lint FAILURE pre-existing.

## Landed (test files only)
- BuildStudioTextureLogic: FaceAppearance color [Float] literals.
- ContactSetsStore: colourblind cases .deutan/.protan/.tritan.
- BuildStudioLiveCommit: bindSession agentId: + applyCapabilities
  (capabilities: parameter no longer exists).
- CommerceConfirmation: formatNumber closure takes the amount.
- FilamentBridge: coordinator init() (no sceneStore:),
  renderStereoRefractionEye(.left) binder closure,
  leaveStereoRefraction binder, destroy(reflectionsEngine:)
  via the existing ReflectionsEngineSpy (last two were masked
  behind the init error).
- InventoryStreaming: RadarOutgoingMessage is id+body only;
  reliable/zerocoded asserts dropped with note.
- InventoryThumbnailSync: setActiveSession -> bindSession x2.
- VoiceDetach: VoiceMirrorIdentity(sessionId:generation: 0)
  (generations start at 1, so 0 is stale by construction).
- NavigationCoordinator: Int64(regionHandle) like the mock init.
- VisionOsSpatialScene: WaterFogSettings full memberwise init
  from WaterFog defaults, waterHeight 24.5 override.

Remaining after this batch (expected ~9): LindenSpendGuardrail
2 (incl. type-check timeout), InventoryShoppingTools 2,
LiveTaskInventory 2, NotecardEmbeddedItems 1,
PredictivePreload 1, ShapeStudio 1, Wearables 1.
UNVERIFIED-ON-APPLE (no Xcode in sandbox; simulator owed).

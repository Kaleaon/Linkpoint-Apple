# Session 1871 (iOS): sentinel refusal in anim/settings/sound seams

Android 4bf5604c (Refuse sentinel texture ids in
Anim, Settings, and Sound fetchers), audited at
Linkpoint-Apple 3972a039. Android delta since
38736071 was 2 commits (a compile import fix plus
this contract). iOS gaps: no AnimFetcher or
SettingsAssetFetcher type exists yet (the c993
CapabilityAssetNullIdPolicy seam refused null
only), EepSettingsPolicy.isUsableAssetID was
null-only, and WorldSoundAssetPipeline accepted
any sound id including null/blank/invisible/BoM.

Landed, iOS parameters (per-session pipeline, no
UI surface; no fetch is the point):

- CapabilityAssetSentinelPolicy appended to
  StreamingCache.swift (no pbxproj change):
  isSentinelId delegates to
  AvatarTextureSlots.isSentinelMaterialId (c999:
  null/blank/invisible/transparent/BoM), with
  mayRequest (forceRetry never overrides) /
  mayFetch / mayServePeek / mayServeFailure gates
  for future Anim/Settings fetcher conformers,
  beside the retry/decode/null-id policies.
- EepSettingsPolicy.isUsableAssetID consumes
  mayFetch, so sentinel settings ids plan no
  fetchPlan (.missingAssetID) and mark no picker
  row usable.
- WorldSoundAssetPipeline refuses sentinels
  before blacklist/PCM/disk/capability:
  loadClip and the off-actor fetch fail with the
  new WorldSoundFetchError.sentinelSoundId,
  peekDecoded serves nothing, preload queues
  nothing, and SoundPcmCache get/put never serve
  or store a poisoned sentinel entry (remove/clear
  stay unguarded for cleanup).

Four XCTests (Session1871SentinelTests x2 files).
CI at session start: 3972a039 pending/pending/
queued x3; 59105452 Lint failure standing,
Appetize cancelled, Swift Lint queued.

UNVERIFIED-ON-APPLE (no Xcode on this VM); disk
50 GB below the 55 GB floor, source-only, no
downloads. Still owed: land c1000 DiagnosticsArc
stage + diagnostics host wiring, bump-core API
reconciliation, world/Places mount
HopHudHostView + HopPanelHostView, hop
deep-link/QR, deselect base-first, scene hooks,
future Anim/Settings/Sculpt/Material fetcher port
boundary refusal, on-device.

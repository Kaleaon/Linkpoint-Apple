# Session 1872 (iOS): sentinel refusal in gesture, notecard, landmark, and LSL fetches

Android 691e2e19 (Refuse sentinel texture ids in
gesture, notecard, landmark, and LSL fetches),
audited at Linkpoint-Apple 284d1aba. iOS gap was
wider than Android's: fetchLandmarkAsset,
fetchGestureAsset, fetchNotecard, fetchNotecardText,
and fetchScriptSource (LSL) in
CommerceInventoryStore.swift refused nothing at
all, not even the null UUID, before session,
capability, handler-seam, or disk use.

Landed, iOS parameters (per-session store, no UI
surface; no fetch is the point), all consuming
CapabilityAssetSentinelPolicy.mayFetch (s1871;
null/blank/invisible/transparent/BoM via
AvatarTextureSlots.isSentinelMaterialId):

- fetchLandmarkAsset returns nil for sentinels.
- fetchGestureAsset throws unsupportedVerb.
- fetchNotecard / fetchNotecardText complete with
  "This notecard has no readable asset ID."
  (Android's message verbatim).
- fetchScriptSource throws unsupportedVerb when
  the target asset id is a sentinel (nil asset id
  keeps its existing fail-closed path).
- playGesture / playGestureAsset return false for
  sentinel asset ids, and setGestureActive refuses
  activation of a sentinel-asset gesture before the
  circuit; deactivation stays unguarded cleanup,
  mirroring Android's activate/play refusal and
  the unguarded-remove rule from s1871.
- No pending/batch gesture fetch queue exists on
  iOS yet; when one lands it must filter sentinels
  like Android's fetchPendingGestureAssets.

Two XCTests (Session1872SentinelTests appended to
GestureManagerAndCodecTests.swift). CI at session
start: 284d1aba pending x3, 61c276f6 queued x3.

UNVERIFIED-ON-APPLE (no Xcode on this VM); disk
50 GB below the 55 GB floor, source-only, no
downloads. Still owed: diagnostics host wiring,
hop deep-link/QR, deselect base-first, scene
hooks, bump-core API reconciliation, world-Places
mount, future fetcher port boundary refusal,
on-device.

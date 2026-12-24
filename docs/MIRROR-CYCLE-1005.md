# Mirror cycle 1005 (iOS leg)

- Apple head before: e0acc30f (s1877 sentinel
  `new_asset` from script/notecard saves, the
  iOS-origin half of this delta). CI e0acc30f
  pending x3; 0d00b76c Lint failure (standing),
  others queued.
- Android 4e1a8ef9..5d5a7f98 ahead2: 60efefd2
  (s1877, done) and 5d5a7f98, masking sentinel
  ids in asset-upload completion replies.
  Android live head c81316f6 is a further 38
  Stitch merges past 5d5a7f98, owed next audit.
- iOS audit @e0acc30f: the capability client's
  step-2 parser masked only the null UUID and
  required `new_asset`; the Commerce confirm
  path accepted any parseable asset id and any
  item id; the snapshot confirm did the same;
  a gesture update stamped the raw completion
  asset id. A blank/invisible/BoM sentinel
  could be handed back as the minted asset or
  item, where every fetch path refuses it.
- Landed: CapabilityAssetSentinelPolicy
  uploadCompletionAssetId (BoM masked on any
  upload, blank/invisible/transparent masked
  off texture, kept on texture),
  uploadCompletionItemId (full sentinel set),
  and resolvedUploadCompletion (surviving real
  id fills both roles, both-sentinel nil),
  wired at the capability step-2 parser
  (new-file fallback; update replies report a
  masked asset as the null marker so the s1877
  notecard refresh and the gesture keep-old-id
  guard apply, never the item id), the Commerce
  NewFile confirm (quote asset type), and the
  snapshot confirm (texture). The snapshot
  codec now parses an item-only reply so the
  fallback can apply. 3 XCTest
  Mirror1005UploadCompletionTests.
- UNVERIFIED-ON-APPLE (no Xcode on this VM);
  disk below the 55 GB floor, source-only, no
  downloads. Catch-up: Android delta since
  5d5a7f98 (live c81316f6 Stitch train), editor
  sheet/include resolver consumers, hop
  deep-link/QR, deselect base-first, scene
  hooks, bump-core, world-Places mount,
  on-device.

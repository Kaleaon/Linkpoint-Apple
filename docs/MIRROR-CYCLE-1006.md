# Mirror cycle 1006 (iOS)

- Briefed Android delta c81316f6..d89a4e53
  (ahead 14): Stitch merge train (screen-catalog
  sync, start-rail inset, Phototools extraction,
  StateFlow lint) plus genuine head d89a4e53,
  BoM sentinel masking in legacy baked-texture
  upload replies. That head was already landed
  iOS-side by session s1878 as 5fe26d2a (parent
  9d06e289, cycle-1005 upload-completion masking),
  so the delta is verified-already, not duplicated.
  Android head has since moved to f64ce4e9; that
  delta is owed the next audit, not taken here.
- Next owed iOS item taken: editor-sheet consumer
  of the cycle-1004 script load-mode policy.
  Audit @5fe26d2a: LSLEditorSheetView loads via
  CommerceInventoryStore.fetchScriptSource, which
  only had a bare sentinel pre-check -- a masked
  modifiable object script could never reach the
  handler (task-transfer) seam, a read-only object
  script with a readable asset fetched anyway
  (against Android precedence), and a nil-asset
  inventory script could reach the handler instead
  of failing closed.
- Landed: LSLEditorRules.loadMode(for:) mapping
  (object script = task script, read-only = not
  modifiable) and fetchScriptSource routing on it:
  restricted/missing fail closed before session or
  handler use with no boilerplate; taskTransfer
  loads only via the handler seam and fails closed
  without one (never a ViewerAsset sentinel fetch);
  viewerAsset fetches only the readable id carried
  by the policy. Resolved once at sheet
  presentation, refusal surfaced in-sheet via the
  existing loadError -- iOS touch-sheet parameters,
  no polling or background fetch. 2 XCTest
  Mirror1006ScriptEditorLoadModeConsumerTests.
- UNVERIFIED-ON-APPLE (no Xcode on this VM); disk
  below the 55 GB floor, source-only, no downloads.
  Catch-up: LSL include-resolver consumer
  (lslIncludeRefusal still unused -- no include
  resolver in the iOS tree), baked-upload client
  consumer, hop deep-link/QR, deselect base-first,
  scene hooks, bump-core, world-Places mount,
  on-device.

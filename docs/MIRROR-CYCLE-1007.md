# Mirror cycle 1007 -- iOS leg

Target delta verified already: s1879 (`e6c0ccfa`)
landed Android `f64ce4e9` ask-before-installing in
iOS parameters; not duplicated.

Chunk: the LSL include-resolver consumer owed since
c1004/s1879 (`lslIncludeRefusal` was unused; no
resolver or preprocessor existed in the iOS tree).
Android origin: `InventoryLslIncludeResolver`
(core/lsl, read live at Android `fd4dbea4`).

Landed in iOS parameters:

- `LSLIncludeResult` + `InventoryLSLIncludeResolver`
  actor in `Linkpoint/LSLEditorRules.swift` (existing
  file; pbxproj source set untouched). Resolution
  order verbatim: optional caller-supplied local
  reader first (iOS: a Files security-scoped reader
  the sheet supplies per run; no SAF folder, no
  background access), then agent inventory
  (`assetType == 10`, Trash skipped, `AT_LINK`
  followed via `resolveLinkedItem`). Matching
  precedence verbatim: exact leaf, then exact
  `.lsl`-candidate, then case-insensitive candidate;
  query folder segments must match the ancestor
  chain case-insensitively. Folder iteration sorted
  by id for determinism where Android map order is
  not. A matched missing/sentinel asset id fails
  closed through the c1004 `lslIncludeRefusal` --
  never fetched, never cached under the sentinel.
  Fetched text cached per resolver instance (one
  preprocessor run) by readable asset id only.
  Cancellation propagates as `CancellationError`.
- `CommerceInventoryStore.makeLSLIncludeResolver`
  wiring over the current inventory snapshot and the
  existing bounded pinned `ViewerAsset?lsltext_id=`
  fetcher; no session / no cap fails closed.
- 2 XCTest `Mirror1007LSLIncludeResolverTests`.

Not copied / still owed: Android Library-folder
skip (iOS snapshot has no library helper; none
invented, per the `canReceivePaste` precedent);
`LslUnprocessedBlockCodec` decode on both legs
(no iOS codec yet -- content verbatim, decode owed
with the preprocessor port, no half-codec faked);
the preprocessor itself and editor-sheet adoption
(local Files reader supply, include expansion on
Save & Compile); baked-upload client, hop
deep-link/QR, deselect base-first, scene hooks,
bump-core, world-Places mount, on-device.

UNVERIFIED-ON-APPLE (no Xcode on this VM); disk
below the 55 GB floor, source-only, no downloads.

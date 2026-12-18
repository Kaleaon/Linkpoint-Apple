# Session 1493 — DeviceTier propagation to bounded stores

Bounded-stores remainder from Android `5726655a` ("Bound
app-private stores and register them in AssetCacheManager").
ChatLog global cap (c732), OutfitLookbook bounds (c733), and
bug-reports byte cap (s1492) already landed; this session
takes DeviceTier propagation. AssetCacheManager registration
and MobileMaterialCompiler remain queued — neither exists on
iOS (tree grep: only `BackgroundAssetCache.swift`).

## Audit

- Android `DeviceTierDefaults` store caps (`5726655a`):
  constrained chat 1 MiB/account + 4 MiB global, lookbook
  4 MiB / 64 files per account, bug reports 4 MiB, filamat
  cache 6 MiB; standard and high-end share the defaults
  (chat 4/16 MiB, lookbook 16 MiB / 128, bug reports
  20 MiB, filamat 16 MiB). ViewerHost propagates on
  reclassification via `updateMaxLogBytes`,
  `updateLimits`, `updateMaxReportsDirBytes`, and
  `MobileMaterialCompiler.updateMaxCacheBytes`; initial
  construction takes the same defaults.
- Android classification (`classifyDeviceTier`): constrained
  wins on low-RAM flag, RAM <= 4 GiB, memory class
  <= 192 MiB, heap <= 256 MiB, GLES <= 2, or weak/software
  GPU token; high-end on RAM >= 8 GiB or Media Performance
  Class >= 33; probed GLES without Vulkan is constrained;
  unknown metrics are standard.
- iOS had no DeviceTier at all. Lookbook (`updateLimits`)
  and bug reports (`updateMaxReportsDirBytes`, s1492)
  already had update anchors; ChatLogStore had none — its
  global cap was an immutable `let` on a struct, so copies
  could not be re-capped, and the per-account 4 MiB was a
  private constant.

## Landed (iOS terms)

- `Linkpoint/DeviceTierPolicy.swift`: `DeviceTier`
  (constrained/standard/highEnd), `DeviceTierStoreCaps`
  with Android's exact values, `DeviceTierInputs`
  (physical memory, Low Power, thermal severity) with a
  live `ProcessInfo` snapshot, RAM-only classification,
  and `apply` / `applyCurrentDeviceTier` propagating caps
  to the three stores through their update anchors
  (nil stores skipped).
- ChatLogStore gains the missing anchor following s1492's
  pattern: lock-held caps in a shared box (struct copies
  share it, as they already shared the io queue),
  `maxLogBytes`/`maxGlobalLogBytes` reads,
  `updateMaxLogBytes(_:maxGlobalLogBytes:)` clamping at
  zero and enforcing on lower (oversize trim, then global
  reclaim with no account protected), plus
  `defaultMaxLogBytes` / `constrainedMaxLogBytes` /
  `constrainedMaxGlobalLogBytes` constants. Existing init
  call sites are unchanged (new parameter has a default).
- OutfitLookbookStore gains the constrained constants next
  to its defaults; its `updateLimits` anchor is reused
  as-is. AutoBugReporter's s1492 constrained constant is
  now consumed by the policy.
- XCTest: RAM boundaries (unknown/4 GiB/8 GiB inclusive),
  power signals never reclassify, caps equal Android's and
  agree with store constants, apply propagates to all
  three real stores (and through a struct copy), chat
  lower-enforce + clamp + no resurrection on raise.

## Deliberate iOS differences / defects not copied

- Only RAM translates: iOS exposes no low-RAM flag, memory
  class, heap cap, GLES/Vulkan probe, or media performance
  class, so no proxies were invented for them.
- Thermal state and Low Power Mode do not lower caps.
  They are transient power signals (Android's separate
  `isPowerConstrained`); lowering a disk cap deletes data
  irreversibly, so a thermal spike must not trigger it.
  Carried as `isPowerConstrained` for work throttling.
- High-end does not raise store caps above standard —
  preserved from Android, whose test asserts the sharing.
- Host launch call-site is the follow-up: the store
  instances are owned privately by SocialChatStore (chat)
  and CommerceInventoryStore (lookbook), so this chunk
  lands the tested propagation entry point
  (`applyCurrentDeviceTier`) for those owners to call,
  the RegionHandoffPolicy (c735) precedent. Until then
  stores keep their default caps, as today.
- Filamat cache cap (16/6 MiB) is recorded here for the
  queued MobileMaterialCompiler chunk, not coded dead.

## Verification

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
`swift_balance` via `vectors.py` import on all touched
Swift files, a Python replica of classification/caps/chat
reclaim passing the XCTest cases, and no trailing
whitespace. Details in the session report.

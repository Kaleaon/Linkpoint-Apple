# Mirror cycle 730 (iOS) — unloaded-link prefetch queue

Origin: Android `99550b9d` "Queue unloaded-link outfit
prefetch behind active operation" (ViewerSession +46/-8,
test +156). Contract from its test: while an outfit
operation holds the busy guard, wearing an unloaded link
(object link, invType 6) queues with Success instead of
the busy error, nothing rezzes while the guard is held,
and the queued prefetch completion runs (rezzes the
fetched target) once the active operation finishes; a
resolved item still fails fast with an "in progress"
busy reason. Apple delta `d8817aa6..3b349bf6` is iOS's
own @shownames/@showloc shell wiring (s1481-s1482),
already landed here, nothing to re-mirror. Cycle 729's
region-restart work is not duplicated.

Landed in `WearableLinkFetchPolicy` (pure policy, iOS
parameters: touch single-window shell owns presentation;
ids-only queue entries so the shell re-resolves against
the live snapshot and re-checks connected at drain time
under strict iOS lifecycle):

- `isUnloadedLink` — AT_LINK with non-null, unloaded
  target; broader than `needsLinkTargetFetch` (object
  links queue too, per Android's test item).
- `outfitMutationAdmission` — idle: proceed; busy +
  unloaded link: queuePrefetch (success-queued, never
  reported worn); busy + anything else: failFastBusy
  with `outfitBusyNotice` ("in progress", as Android).
- `PrefetchWearQueue` — FIFO, duplicate-link coalescing
  (first replace flag wins), dequeue refused while busy,
  clear() at login/disconnect.

Catch-up: WearablesController host wiring (its isBusy is
flag-only today; admission check at wear/attach entry,
queue storage, drain on busy-clear, localized busy
notice), base pin carrying the session-side queue for
delegated mutations, on-device proof.

Verification: swift_balance via vectors.py import,
policy replica, readback compare. UNVERIFIED-ON-APPLE
(Linux VM, no Xcode).

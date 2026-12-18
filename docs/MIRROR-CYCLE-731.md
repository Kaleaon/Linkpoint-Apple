# Mirror cycle 731 (iOS) — prefetch queue host wiring

Cycle 730 landed the pure `PrefetchWearQueue` policy
(6bac1c3c) with host wiring owed. Head chain checked:
6bac1c3c -> 00ceaceb (s1483) -> 8019a647 (s1484) ->
9ceb3bea/98f877af (s1485 minimap, no file overlap).

Landed in `WearablesController` (iOS parameters: touch
single-window shell, strict lifecycle; queue entries are
ids-only and re-resolve against the live snapshot):

- Admission at `wearItem`/`attachItem` entry via
  `outfitMutationAdmission`: idle proceeds; busy +
  unloaded link queues (success-queued notice, never
  reported worn, nothing rezzes under the guard);
  busy + anything else fails fast with
  `outfitBusyNotice`. Duplicate taps coalesce.
- Queue storage + published `queuedPrefetchCount`;
  `QueuedPrefetchWear.attachPoint` (defaulted, cycle-730
  constructions unchanged) preserves the encoded attach
  point for attach-queued entries.
- All eight busy operations end through
  `finishBusyOperation()`, which drains the queue FIFO
  once the guard clears. Drain re-checks connected
  (disconnect drops the rest with a notice) and
  re-resolves each item from the live snapshot before
  re-entering wear/attach; missing items drop with a
  notice. Login/disconnect resets clear the queue.

Tests: host test (busy refresh holds the guard, unloaded
link queues + coalesces, resolved item fails fast, drain
rezzes target after the guard clears) plus policy
attachPoint preservation.

Catch-up: localized busy/queued notices (controller
notices are English literals today), base pin carrying
the session-side queue for delegated mutations,
biometric localized reason / G-708-1 / G-702-1,
on-device proof.

Verification: swift_balance via vectors.py import
([], 0) x4, python replica 11/11, readback compare.
UNVERIFIED-ON-APPLE (Linux VM, no Xcode).

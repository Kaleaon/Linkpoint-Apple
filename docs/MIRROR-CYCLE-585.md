# Mirror cycle 585 (iOS) — bounded caches

Target: Android PR #676 merge
73d869cb58b9141924f19171264d3d5282c439d6 (head
e955bb26349d1fd685d295aa2eaed26d114542b8), newest
substantive landing in 3bce7eca..73d869cb (range also
#682/#685/#613/#659/#618/#624/#656/#657/#684/#649 and
direct commits, queued). Apple base 72685f2e.

## Semantics mirrored

- Decoded-animation byte-LRU, 8 MiB default cap, exact
  estimateAnimBytes (128 + emote*2 + joints 64/name*2/
  keys*48 + constraints 128/volumes*2); peek refreshes
  recency; trimMemory drops completed, keeps failures.
- Synchronized access-ordered LRU map/set, exact caps:
  object properties/owners/group-owned 4096, requested
  object props 8192, landmark assets 512, known names
  8192, requested names 8192, group names 2048,
  requested group names 2048. get/put/re-add refresh;
  containsKey does not; snapshots LRU -> MRU.
- Region entry clears object properties/owners/
  group-owned + requested props after scene clear,
  preserving grid-wide known/group names and landmark
  cache; full reset also clears known names.
- Texture queuedHints: prune only when not
  budget-deferred and every hinted variant resident
  full-resolution (media counts full); deferred and
  preview-awaiting-promotion retain hints (RGB565
  restriction intact); eviction removes hints only
  when no non-media resident variant remains.

## iOS parameters / defects not copied

Trim on memory warning / scene backgrounding, never
on the touch path; single window; Metal residency is
the full-res signal. Non-positive cap = retain-none
explicitly, estimate saturates on overflow. Audit:
SynchronizedLruMap/queuedHints/MAX_KNOWN_NAMES code
search 0 on Linkpoint-Apple. No macOS code/settings.

## Verification

swift_balance ([],0) policy+tests via vectors.py
import; python replica PASS. UNVERIFIED-ON-APPLE
(no Xcode; Appetize owed).

## Catch-ups

- G-585-1 live wiring: session maps adopt
  BoundedLruMap/Set with caps, animation fetcher byte
  cap + trim on memory warning, region-entry reset,
  texture coordinator hint prune/evict hooks.
- G-585-2 Xcode/Appetize verdict.
- Queued: Android #682/#685/#613/#659/#618/#624/#656/
  #657/#684/#649, #619 login draft, earlier queues.

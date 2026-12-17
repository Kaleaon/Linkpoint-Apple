# Session 1453 (iOS): G-694-1 staged-file deletion host

CI on entry: e0383cb3 (s1452) Lint success, Swift Lint &
Format + Appetize queued; c713 3fd145ad Lint success,
Swift queued, Appetize cancelled; merge-sweep PRs were
landing on main during the session, so this chunk
re-chains onto the live head and aborts if it moves
before the ref PATCH.

Residue: `decodeViaAVAudioFile` stages each decode as
`linkpoint-snd-<uuid>.audio` in the temporary directory
and defer-deletes it, but a crash/kill between staging
and the defer orphans the file, and no host ever swept
them — the G-694-1 staged-file deletion host was still
open, and `clearCache()` had no staged-file half.

Fix, in iOS parameters: `StagedSoundClearPolicy` now
owns the staged name shape (`stagedFileName(id:)`, so
staging and sweeping cannot drift), a one-hour stale
bound, and `shouldDeleteStagedFile` selection (shape,
non-empty id, never in-use, unknown/future/young ages
kept). The coordinator tracks in-use staged names for
the life of each decode (registered before the write,
so a failed write still unregisters), sweeps stale
orphans at init and inside the single-owner
`clearCache()`, best-effort per file. Two XCTest pin
the name shape and the nine selection vectors.

Verification: python replica of the selection rule
(9 vectors), `swift_balance` via vectors.py import on
touched Swift, exact-anchor subs, tree/commit
readback. No Xcode in this sandbox —
UNVERIFIED-ON-APPLE; on-device temp-directory sweep
check still owed. iOS shell host for the c694 policy;
Android already deletes its staged sounds, nothing to
mirror. Catch-up: G-702-1 texture/landmark, G-693-1
renderer host, G-701-1 BuyLand/SellLand, burst #1546.

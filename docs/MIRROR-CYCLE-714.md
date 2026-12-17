# Mirror cycle 714 (iOS): landmark favorites unbound guard

Origin deltas: Android 36038b74..08bec09a is one commit,
a Phototools gyro pin string-literal fix in a test file
(Spotless parse) — no shell contract to mirror. Apple
3fd145ad..b17b8ccc is 52 commits: Stitch PR merges
#264-#304 (object mute, notecard embedded items, Places
drawer + landmark favorites, spend guardrails, RLVa
shared folders, onboarding, Filament Metal default,
async reminders, CI trims) plus session 1453 G-694-1
staged-file deletion host — already iOS, nothing to
re-mirror.

So this leg audits the newest iOS surface for residue:
`LandmarkFavoritesStore` (Places drawer, this delta)
accepted pin/unpin/reorder/move/prune while unbound
(logged out / between grids). `persistPinnedIds` needs
a grid key, so an unbound pin lived in memory only —
the favorites bar showed it, then the next `bindGrid`
silently dropped it, and `togglePin` reported success.

Fix, in iOS lifecycle parameters: every mutation now
no-ops unless a grid is bound (`clearGridData` stays
explicit-grid, reads unchanged). One XCTest pins
never-bound and post-logout no-ops plus persisted
favorites surviving an unbound mutation attempt.

Verification: python replica of the guard contract
(5 vectors), `swift_balance` via vectors.py import on
touched Swift, exact-anchor subs, tree/commit
readback. No Xcode in this sandbox —
UNVERIFIED-ON-APPLE; on-device Places drawer /
VoiceOver check still owed. iOS-only store, nothing
to mirror to other shells.

Catch-up: G-702-1 texture/landmark-insertion/Pencil
hosts, G-693-1 renderer host, G-701-1 BuyLand/SellLand
surfaces, VoiceOver badge rows, burst #1546.

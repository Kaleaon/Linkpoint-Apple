# Mirror cycle 991 (iOS): hop itinerary controller slice 1

Target: Apple `17d84cec..fd80d940` (s1858 undo-feedback catalog +
s1859 Map MINI readout, iOS-origin, verified genuine, not
duplicated) + Android delta since `4fdcca95` (ahead 1,
BenchmarkIntentHandling/MainActivity only, no iOS contract).
Queued parity taken: hop controller, the next hop slice after the
codec (c986/s1854), snapshot+reducer (c987), persistence codec
(s1855), and file store (s1856).

Audit-first: iOS code search `HopItineraryController` /
`HopController` / `HopPanel` = 0 hits; Android
`HopItineraryController.kt` (674 lines) read live at `91f8fce7`.

Landed in `Linkpoint/SlurlParser.swift` (appended, no pbxproj
change), mirroring Android transition-for-transition:

- `HopTourImportResult`, `DeletedHopItinerary`, `DeletedHopStop`,
  `CrossGridHopStopPrompt` tokens.
- `HopItineraryUiState` (active itinerary / next actionable stop /
  HUD visibility derived exactly as Android).
- `HopItineraryController`: bind (trim, blank resets, pre-login
  staged tours flush + save), reset, clearAccount (case-insensitive
  evict), clearGrid (blank rejected, sanitized match), create /
  rename / move / duplicate / delete, delete-with-undo + restore
  (index/active/paused captured, target + cross-grid prompt cleared),
  addStop (unbound preview, active/first/default-tour resolution),
  removeStop / remove-with-undo + restore, moveStop,
  toggleStopVisited, start (unknown id no-op, HUD expands),
  pause/resume (no active = no-op snapshot), exit (target + prompt
  cleared), toggleHudCollapsed, importTour / importTourWithResult
  (pre-login staging capped at 50, oldest dropped).
- Every mutation persists through `HopItineraryFileStore` before
  republishing state, as Android's `mutateSnapshot` does. The
  recursive lock mirrors Android's reentrant `synchronized(lock)`;
  state republishes through `onStateChange` for the SwiftUI host.

iOS parameters: single-window touch shell value state; the HUD flag
drives the compact safe-area pill. Nothing copied from macOS.

Still owed (next slices): teleport dispatch
(next/stop/skip/defer/retry-later), arrival marking on teleport
session change, cross-grid confirm/dismiss dispatch, panel/HUD
SwiftUI host wiring, deselect base-first, scene hooks.

Verification: swift_balance via vectors.py import, python replica
of the state transitions, readback counts. UNVERIFIED-ON-APPLE
(no Xcode in sandbox; CI/Appetize verdict pending).

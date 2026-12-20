# Mirror cycle 824 (iOS) — picker filter generation, landed cycle 825

Origin: Android `5176cc1e` picker anti-starvation
(MyEnvironments/ProfileTexture pickers claim a filter
generation up front, finish under NonCancellable when
inventory emissions restart the effect, publish + set
loaded only if still current). Staged cycle 824 under
the s1649 lock; landed cycle 825 after s1650
(`eddad618`). Android `5176cc1e..f6aba4f1` is
FrameTiming benchmark/merge only; Apple
`d0a60766..eddad618` is s1649 cache labels + s1650 AO
model/codec, iOS-origin.

iOS translation (touch, single-window sheet, safe
areas, iOS lifecycle — not macOS):
`PickerFilterGenerationPolicy.swift` —
claim-before-debounce, generation 0 never publishes,
loaded only on current-generation publish, sheet
dismissal/logout abandon + invalidate, backgrounding
keeps the result publishable. The picker still filters
synchronously in the view body; wire this gate only
when the filter moves off the main actor (no fake
call site). 8 XCTest. UNVERIFIED-ON-APPLE.

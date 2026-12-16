# Mirror cycle 661 (iOS) — G-660-1 verdicts + G-528-1 banner slot consumer

## CI verdicts read first (G-660-1)

- `7bb1d996`: Lint `49775802519` SUCCESS, Swift Lint & Format
  `49775802553` SUCCESS, Appetize `49775802568` still in progress
  at this leg (iphoneos `153353170494`, macOS `153353170654`,
  simulator `153353170680` building; visionOS `153353170621`
  failure is the known non-blocking xros XCFramework layer).
  No new failure layer is named yet, so no CI fix is guessed.
- Successor `0d5f8e93` (Apple s1375, UiFontScale exact scaling,
  fixing the `59f47d78` simulator UiFontScaleTests layer): both
  lints SUCCESS, Appetize `49779767728` pending. This leg chains
  on `0d5f8e93`, not on the stale `7bb1d996`.

## Landed: first consumer of the measured top slots (G-528-1)

`HudMeasuredSlotLayout.solveTopSlots` geometry was published by
`AppContentDispatcherView` into `\.hudMeasuredTopSlots` but had
no consumer, and `PendingOffersBannerView` sat outside the
environment scope, stretching edge to edge at every width.

- The dispatcher now also publishes the solved slots to the
  pending-offers banner (same geometry, safe-area inputs
  unchanged: notch/Dynamic Island insets shift the usable
  region; touch targets stay 48 pt).
- The banner caps its width at the solved `bannerBounds` width
  (460 pt cap, 12 pt side margins from the solver) and centres
  in the remaining width. Hosts publishing no slot geometry
  (chat sheet, app root) keep the previous full-width banner —
  the fallback is `.infinity`, never a guessed width.
- iOS parameters only: single-window phone/tablet widths,
  safe areas from the dispatcher proxy. No macOS shell code or
  settings copied; the environment key and geometry types are
  platform-neutral Foundation/SwiftUI already in the module.

## Not done here

- `solveBottomSlots` / chat-bar / minimap-bounds consumers
  remain G-528-1 remainder (world host has no minimap overlay
  yet; bottom inputs live in the world host, not the
  dispatcher).
- Appetize verdicts on `7bb1d996` / `0d5f8e93` / this commit
  (G-661-1): iphoneos, simulator and macOS app-target finals.
- UNVERIFIED-ON-APPLE: no Xcode on this VM; balance and
  preprocessor checks only. CI is the Apple proof.

# Mirror cycle 641 — iOS leg

Target: newest Android landing `448af79a..15918e72` (1 commit,
`15918e72` fix(renderer): suppress ApplySharedPref lint on
crash-marker commit, #856; `Prefs.kt` +2/-0). That is an
Android-lint annotation on the synchronous `commit()` that arms
the render-attempt marker — no behaviour change and no iOS
contract: iOS arms its marker with `UserDefaults.set`, whose
value is handed to `cfprefsd` and survives app process death
(the failure #856 guards against), so there is no
apply-vs-commit distinction to mirror and no annotation to copy.

Queued parity advanced instead (cycle 640 catch-up + G-638-1
remainder):

- Viewport mark/clear wiring: cycle 640 landed the marker
  policy and `RenderingSettingsStore.markRenderAttemptStarted` /
  `clearRenderAttemptMarker`, but nothing called them.
  `WorldViewportHostController.attachIfNeeded` now arms the
  marker immediately before `FilamentWorldRenderEngine` creation
  (iOS, full Metal + experimental Filament opt-in only) and
  clears it after `createdEngine.start()` — covering both the
  Filament-ready path and the handled in-constructor fallback to
  Reduced Metal, matching Android's `completeRenderAttempt` in
  `onEngineReady`. If Filament and the fallback both fail, the
  marker stays armed so the next launch reverts. Clear is
  idempotent for reduced-only starts; mark/clear run
  synchronously on the main actor, so no other attach can clear
  a live attempt. `setRenderBackend` to a non-Metal backend also
  clears, matching Android's backend-switch completion.
- G-638-1 macOS-target layer (Appetize 49668321140, scoped by
  Apple session s1343): deleted the obsolete non-UIKit fallback
  `WorldViewportHostView` struct that redeclared the
  unconditional multiplatform host view on macOS (call-site
  callbacks `onOpenGraphicsSettings` / `onOpenVoiceControls` /
  `onOpenAreaSearch` / `onZenModeChanged` all exist on the main
  struct; the `viewportUnavailable` / `viewportIosOnly` L10n
  keys stay defined for reuse), and added the missing
  `UserNotifications` import to the non-CallKit branch of
  `VoiceCallKitCoordinator`, whose
  `onUnhandledNotificationResponse` property is gated on
  `canImport(UserNotifications)` but compiled without the import.

Catch-up: staged optional-material non-fatal half of #856
against `StagedMaterialPreloadPolicy`; G-638-1 remainder
(`copyTaskInventoryToFolder` base verb unlanded, SwiftLint
layer — run 49679503115 on `14d8e610` still failure, generic
annotation only); Appetize 49679503082 (`14d8e610`) still
queued at leg start, successor verdict owed. UNVERIFIED-ON-APPLE
(no Xcode on this VM; swift_balance + replica only).

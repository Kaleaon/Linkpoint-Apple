# Session 1741 - reactive preloading caller wiring

Mirror cycle 899 landed the ReactivePreloadingPolicy
seam (fdf51a5a) with caller wiring owed. Android
48767410 binds the preloader to the effective state
(saved AND not CONSTRAINED tier AND not effective
battery saver AND not thermal protection AND not
cellular data saver, saved preference unmutated).

iOS wiring, preserving the existing suspension-flag
semantics (enabled stays the saved preference, as
CellularDataSaverPolicyTests pins):
- PredictiveTexturePreloader gains
  suspendedByReactivePolicy beside
  suspendedByDataSaver; effectiveEnabled requires
  enabled and neither suspension; setting it
  invalidates the worker queue and updates
  telemetry exactly like the Data Saver flag.
- RenderingSettingsStore maps the live signals:
  constrained tier via DeviceTierPolicy RAM-only
  classification, effective battery saver as app
  preference or Low Power Mode, thermal
  protection as serious/critical thermal state
  (fair is pre-throttle only).
  effectivePredictivePreloadingEnabled now runs
  the full five-gate policy instead of Data Saver
  alone; avatarPrefetchMaxAvatars exposes the
  constrained 8 / default 24 cap.
- syncPredictivePreloaderGate() pushes saved +
  both suspension flags and is called on session
  bind, graphics-preference updates, Data Saver
  cap changes, and session reset.

Still owed, disclosed: a thermal/Low-Power
observer calling syncPredictivePreloaderGate()
on change (NetworkDataSaverMonitor observes both
but has no store wiring yet), and a live avatar-
prefetch caller consuming avatarPrefetchMaxAvatars
(prefetchAvatarAssets has no iOS caller yet).

UNVERIFIED-ON-APPLE (no Xcode here).

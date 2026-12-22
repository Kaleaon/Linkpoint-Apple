# Session 1742 - thermal/Low Power observer wiring

CI: f8b752bc Lint + Swift Lint completed/failure, Appetize pending;
fdf51a5a Lint + Swift Lint failure, Appetize in progress (standing).
Android c22b7714..99882ae6 ahead 1: WorldStatusBanners extraction
refactor only, no iOS contract. Press 520dp / HUD-drag /
DirectDelivery candidates from s1741 remain queued.

Landed the s1741-owed observer wiring. NetworkDataSaverMonitor
already observed ProcessInfo.thermalStateDidChangeNotification and
NSProcessInfoPowerStateDidChange, and SessionBridge already routed
monitor.onStateChanged to syncDataSaverPolicyToRuntime() ->
RenderingSettingsStore.applyDataSaverCaps ->
syncPredictivePreloaderGate(). The missing link: refreshThermal-
PowerGuidance() mutated thermalPowerGuidance silently, so a
mid-session thermal-protection (serious/critical) or Low Power
Mode transition never re-synced the reactive predictive-
preloading gate until an unrelated change. refresh now routes
through applyThermalPowerGuidance(_:), which notifies
onStateChanged only when guidance actually changes (Equatable),
so startMonitoring and GraphicsSettingsView appear-refreshes do
not fire spurious runtime syncs. One XCTest covers nominal ->
serious -> Low Power transitions and same-guidance no-notify.

Still owed, disclosed: live avatar-prefetch caller consuming
avatarPrefetchMaxAvatars; Texture Refresh eviction/refetch caller;
fetchMissingAnimations caller.

UNVERIFIED-ON-APPLE (no Xcode here).

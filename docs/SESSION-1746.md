# Session 1746 - background cache engine creation

Apple parent 055d1399 (mirror c902 bake-hash). Android
027232a9..90dcdc67 ahead1: script-debug/gyro host
extraction refactor only, no iOS contract. CI 055d1399
pending/queued x3; 010408e7 all cancelled.

Landed the engine-creation half owed since c901/s1745:
loadCachePreferences now stops and clears any previous
backgroundCacheEngine when it resets for a new account
(so startAvatarPrefetcher honestly returns false during
async setup), and its completion installs a fresh
BackgroundAssetCacheEngine on the new manager via
installBackgroundCacheEngine(manager:) and starts it -
write-behind hooks and the disk-space auto-purge
monitor go live with the account's cache. Replacing
stops the old engine first. No overview callback is
wired; overview refresh stays with
cacheOverviewCoordinator. 1 XCTest (install starts,
starter now true, replacement stops the old engine).

Still owed, not claimed: the live scene adapter
conforming to BackgroundAssetSceneSource and real
AvatarPrefetchHooks caller for startAvatarPrefetcher;
HUD-drag/LSL, Texture Refresh/fetchMissingAnimations
callers, TrustedGridDomains consumers, typing
producers. UNVERIFIED-ON-APPLE (Linux sandbox, no
Xcode). Disk 54 GB below floor, source-only.

# Mirror cycle 901 (iOS) - avatar-prefetch cap

Apple 83365bd5..e192d20e is s1743 (DirectDelivery
caller). Android f2465589..228f3461 refactor only.
Press 520dp was taken by s1744 mid-leg (804b88b9,
parent e192d20e) and is not duplicated here.

Landed the s1741-owed avatar-prefetch cap caller
seam: BackgroundAssetCacheEngine.startAvatarPrefetcher
takes maxAvatarsProvider (default 24, preserving
existing callers), PrefetchConfig carries it, and
the poll timer passes config.maxAvatarsProvider()
into prefetchAvatarAssets every poll, so the
reactive cap (constrained 8 / default 24,
RenderingSettingsStore.avatarPrefetchMaxAvatars)
applies live without restarting the prefetcher.
prefix cap clamped at zero so a negative provider
value cannot trap. The live scene caller that
starts the prefetcher with the store provider is
still owed and not claimed. 1 XCTest (cap values).
UNVERIFIED-ON-APPLE. Disk below floor, source-only.

# Mirror cycle 792 (iOS) - prim flag toggle labels

Android 2a53c48f..c95240b4: Filament soak/renderer-internal
commits plus c95240b4 localizing the Build Studio prim flag
toggles (Physical/Phantom/Temporary/Shadows, 4 keys x11).
Apple 8d1c9a20..76c5afa5 is s1602/s1603 origin (compass,
badge LEVEL), nothing to mirror out.

iOS audit: physical already exact Android x11; phantom
diverged de/ru/zh-Hans; temporary borrowed the asset-
blacklist label (ru adverb form); no Shadows toggle or
castShadows field exists in the iOS flags model.

Landed: dedicated shell.build_studio.temporary x11 exact
Android world_build_studio_flag_temporary, typed
L10n.Shell.BuildStudio.temporary + allKeys, flag toggle
rewired off AssetBlacklist.temporary; phantom de/ru/zh-Hans
aligned to Android flag_phantom (de passthrough allowlisted,
mirroring Android's allowlist entry); exact-value tests.
Shadows stays queued until the iOS flags model/wire carries
castShadows - no unwired key added. Touch sheet, safe-area
switch rows unchanged. UNVERIFIED-ON-APPLE (no Xcode).

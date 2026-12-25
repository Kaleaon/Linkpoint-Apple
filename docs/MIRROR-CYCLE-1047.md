# Mirror cycle 1047 (iOS) - pending texture upload index

Origin verify: Apple 9fd9ce65..a15f68b1 is s1929
bulk-upload concurrency (genuine contract, landed
00:4x CST), then s1930 AO reconcile ebaf8c0b on top;
neither duplicated. CI ebaf8c0b queued x3; a15f68b1
all failure standing. Android fa83565c..47a48713
soft-key/chat-bar/scrim (no iOS soft-key surface),
plus 4c747669 high-contrast state-token routing
(skin-native/cache-purge; iOS highContrast surfaces
exist, token-routing audit owed next).

Taken from the queued list: f2247af9, route all
successful GLES texture uploads to retained draw
patching. Android semantics read live: the texture
cache reports every successful asset upload
(glId != 0; direct get, prewarm, particle/HUD/
terrain, priority drain) to GlesPendingTextureIndex
.recordUploadedTexture, which remembers only
textures currently awaited by retained draw items;
collectRecordedUploads consumes notifications once
per frame; collectAffectedObjects unions waiting
object localIds without dropping pending entries;
clearObject/clear reset.

iOS audit @ebaf8c0b: no PendingTexture/pendingTexture/
awaitedTexture/collectAffected seam (code search
empty; TextureIndex hits are appearance/preload).
Landed PendingTextureUploadIndex in
TextureUploadBudgetPolicy.swift (Int64 localId, the
iOS-dominant form) + XCTest x3 mirroring the Android
goldens (outside-drain notify, unrelated ignored,
consume-once, clear resets).

Host wiring queued: Filament Metal texture cache
reports successful uploads, retained-draw pass
collects per frame and clearObjects patched items,
scene teardown/context loss clears. Audio c1b33db6
still owed. UNVERIFIED-ON-APPLE (no Xcode here).

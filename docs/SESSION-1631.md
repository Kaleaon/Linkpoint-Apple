# Session 1631 - land c810 session-cleanup generation guard

CI: 124abe1e + f93ff111 lint checks FAILURE (known debt), builds not yet reported at audit; 7a5c1e03 macOS + device SUCCESS, guardrails FAILURE, simulator in progress, visionOS infra FAILURE.

Outfit-copy audit: LibraryOutfitCopyPolicy execution is core work, not shell. Android 1aa7509a lives in core ViewerSession (library auto-copy before wear, AIS purge + remove rollback); linkpoint-base main (0b8f2c71) has no wearOutfitFolder, no library-copy, and no purge verb, and the iOS snapshot has no library-folder identification (Inventory.swift paste-gate comment). Inventing shell-side execution or a library gate would diverge from core, so the 3 unwired symbols stay queued on base exposing library-copy creation + purge; ceiling unchanged, no fake caller.

Landed instead the staged c810 contract with wiring: SessionCleanupGenerationPolicy + 6 XCTest + pbxproj (A1B2C3D4E5F6900E/D, C47047047047900A/B). SessionBridge owns the policy: login() beginConnect supersedes earlier cleanup, login success markConnected, core disconnected edge + clearLiveSessionState markDisconnected. The foreground dead-session verdict (onSessionDisconnected) is gated: skipped while a newer login is connecting or the core is connected again, else markDisconnected + shouldRunDisconnectCleanup before notice + clear. onSwitchSavedAccount clears reconnect state only when shouldClearAccountStateOnGridSwitch allows (never while connected; intentional connected alt-switch still goes through logout + login). Explicit logout/cancel clears stay ungated.

UNVERIFIED-ON-APPLE (no Xcode; disk 50 GB below floor, in-memory only).

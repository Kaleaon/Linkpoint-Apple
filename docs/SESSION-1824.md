# Session 1824 (iOS): rez-session deselect seam

CI e8d0568b and 8860e475 all three workflows completed/failure (standing class). Android ed66fcb3..24f901a1 ahead35 Stitch train (desktop-chrome localization, media3 briefing, lifecycle migration) -- no iOS contract taken; the queued 13c99ecc net contract remains queued.

Landed the deselect seam owed since s1821: `StudioPlanRezSessionSupplier` gains injected `needsDeselect` / `deselectObject` closures (defaults false / no-op), dispatched after `applyPrim` only when the signal is true, mirroring Android `StudioPlanRezzer` kt:1741-1743 @24f901a1 (deselect after apply; signal true for create-selected matches kt:2072-2073 and inspected fallback matches kt:2075-2079). iOS has no deselect bridge verb and its candidate seam (`rootLocalIds`) carries no create-selected update flag, so nothing is deselected unwired -- the scene-adapter caller supplies the real signal and verb when it lands; no protocol behaviour invented. One XCTest: apply/deselect interleaving across two prims, only the flagged prim deselected.

Still owed: scene-adapter caller building suppliers from live store/scene (entry unwired, incl. real deselect signal/verb), local-texture promotion, Android 13c99ecc https/caps contract, on-device. UNVERIFIED-ON-APPLE (no Xcode here). Mirror out: mac deselect seam at gate.

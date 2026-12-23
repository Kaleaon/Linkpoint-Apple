# Mirror cycle 975 (iOS leg)

Apple 77c899d1..94354c77 verified origin: s1839 local-texture
promotion refusal no-op (3fddc7d8) + s1840 multi-face promotion
wire dispatch (94354c77), genuine iOS-origin, not duplicated.
Android 910ba578..3ff35a5f is one icon-migration commit, no iOS
contract.

Landed the c974 staged plan-level promotion sequencer
(`StudioPlanLocalTexturePromotion`, appended to
DockedPanelHostViews.swift beside StudioPlanRezSessionSupplier so
the pbxproj source set is untouched): sequential first-reference
order deduped, upload then promote per id, synthetic/equal server
id never promoted (registry guard mirrored), failure stops with
mayRez false and completed mappings stay promoted, remaining()
gives the retry set, empty is notNeeded. 4 XCTest appended to
BuildStudioPrimAndGizmoTests.

Still owed: rez caller wiring replacing the fail-closed path
(quote -> run -> rewrite plan refs -> rez), plan ref rewrite,
deselect verb+signal (base verb first), scene adapter hooks.

UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror out: macOS
plan promotion sequencing owed at the mac gate, in macOS
parameters (multi-window, menu bar), never copied.

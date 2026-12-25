# Mirror cycle 1056 (iOS)

Target: newest Android delta 5e7a8ab4..ba299c6d
(creative-studio breakpoint refinement 7ad0d53d +
overlay archetype reclassifications; rest test/CI/
style). Apple head f6933154 (s1942 split-unify);
CI f6933154 all completed/failure standing.

iOS audit: no AdaptiveSheet/creativeStudio/
SheetArchetype seam. Landed
AdaptiveSheetArchetypePolicy in
Linkpoint/SheetPaneTitlePolicy.swift: compact-height
bottom-sheet gate, standard/world-HUD/content-reader/
creative-studio archetypes with the refined studio
breakpoints (centered min(640, 85%) single-column
600..<840, trailing min(680, 75%) two-column
840..<1024, centered 860 >=1024), safe-pane clamp
dropping two-column below 600, garbage sanitised.
XCTest appended to CockpitDragDropHostTests.

Host wiring owed: per-sheet archetype assignment
(persona/backup/pose creative-studio, thumbnail
content-reader), presentation rendering with safe
areas, content-reader look-measure clamp, world-HUD
transparent scrim. Tablet chrome 43da7d8d and
split/dual-pane/compact-height host wiring remain
queued.

Verification: swift_balance ([], 0) both files,
python replica 10/10, trailing whitespace 0,
readback at landed commit. UNVERIFIED-ON-APPLE
(no Xcode). Mac seam owed at staged-only gate,
with desktop parameters, never this copy.

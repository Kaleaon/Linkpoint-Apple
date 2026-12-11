# Build-manifest integrity audit — iOS (mirror cycle 450, STAGED)

Origin: macOS pbxproj duplicate-ID defect (fileRef ...12E shared by
AdaptiveQuality.swift + ChatModernisationSessionAdapter.swift, cycle
339). iOS translation, not a copy: audited
Linkpoint/Linkpoint.xcodeproj/project.pbxproj in ~/workspace/linkpoint-apple
(iphoneos, IPHONEOS_DEPLOYMENT_TARGET 17.0, TARGETED_DEVICE_FAMILY
"1,2", Swift 5.0; 89,405 bytes / 1,160 lines; IDs are 16-hex
A1B2C3D4E5F6xxxx, unlike Xcode-default 24-hex).

## Findings (vectors 18/18 PASS, read-only audit)
- CLEAN on the mac defect class: 377 defined objects (178
  PBXFileReference, 175 PBXBuildFile, 24 others), ZERO duplicate
  object IDs, zero dangling references (937 ID tokens, all defined),
  zero orphan definitions, no buildFile sharing a fileRef, no
  duplicate fileRef paths. Sources phases: app 158 + tests 15 = 173,
  exactly the 173 Swift fileRefs; every referenced Swift file exists
  on disk.
- DEFECT (different shape): 4 Swift sources on disk are missing from
  the Xcode project entirely — PhotoTools.swift (16,610 B),
  PhotoToolsView.swift (13,889 B), Poser.swift (34,506 B),
  PoserView.swift (19,831 B), all U-53 photo-studio. App disk Swift
  = 162 vs 158 in Sources. They are NOT in Package.swift's exclude
  list, so SwiftPM auto-discovers them while the Xcode app target
  silently omits them — the U-53 feature is absent from the shipped
  app target even though it compiles under swift test. No in-project
  caller of PoserView(/PhotoToolsView( was found, so this is a
  silent feature omission, not a known link failure. Package.swift
  itself is correctly excluded from the project.
- KNOWN-PENDING, not new: Frameworks/linkpoint_base.xcframework
  fileRef (...00D1) has no file on disk (Frameworks/ holds only
  .gitkeep) — base XCFramework not yet built/dropped in; U-67.
- Max ID suffix 0x2B3; staged fix allocates 0x2B4-0x2BB (verified free).

## Staged fix
Precise pbxproj patch in LANDING-NOTE.md (8 new objects + 4 group
children + 4 app Sources entries), plus BuildManifestIntegrityPolicy
.swift + XCTest mirror pinning uniqueness/dangling/missing-source
invariants so the mac defect class cannot land here unnoticed.
Gaps: G-450-1 s896 landing; G-450-2 caller wiring for the U-53 sheets
once in-target (touch/safe-area presentation, iOS parameters);
G-450-3 linkpoint_base.xcframework drop-in; G-450-4 Xcode proof.
No Xcode — Apple proof pending, UNVERIFIED-ON-APPLE.

# Mirror cycle 945 (iOS)

Target (a): Apple e37351be..7f3fb637 ahead2/0 - s1799
flight-exit vertical clear (77717901, Android 23557ab5)
and s1800 always-show-friends ARC exemption (7f3fb637,
Android e6374d72). Both genuine iOS-origin mirrors,
already landed; nothing duplicated. CI 7f3fb637 at probe:
Lint completed/failure (standing class), Swift Lint
pending, Appetize queued.

Landed queued c944 stage: shape-import effective-sex
filtering (Android 8d4010f5) in BodyShapeEditorPolicy -
ShapeSliderSpec.sex (defaulted nil), matchesAvatarSex
verbatim matchesSex, genderCategory (IDX_MALE 31/id 80,
fallback Body), effectiveIsMale/effectiveSexChanges
(unchecking gender category keeps current sex, banner
follows effective change), effectiveChangedByCategory
(shapeCategories order, empty omitted),
filterImportedParamsByCategories (selected + effective-
sex only, empty selection empty). 4 XCTest.

Disclosed gaps: base slider table does not populate sex
yet (nil = both, no-op until then); iOS XML import sheet
does not exist, so no touch/single-window consumption
yet; c943 wizard closures stage still queued.
UNVERIFIED-ON-APPLE (no Xcode; balance + replica only).

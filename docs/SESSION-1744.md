# Session 1744 - Press 520 reading measure caller

CI: e192d20e pending/queued x3; 83365bd5 Lint
completed/failure, Appetize + Swift Lint cancelled
(standing). Android 2b906fe6..34db3e7f ahead204
mostly Stitch merges/theme/CI/GLES; no new bounded
iOS contract taken from that range.

Landed queued Press measure Android b604bd00.
SemanticLookPrimitivesPolicy.contentColumn carried
the 520 pt Press measure since cycle 544 with tests,
but no chat surface consumed it. ChatReadingMeasure-
Modifier (SharedChatComponents) resolves
theme.layout.semanticLook through contentColumn:
Press caps and centres at 520 pt, packs without a
measure stay full width, and the cap is inert at
iPhone widths. Applied to the shared IM/group/
detached transcript and composer, and to the local
chat transcript and composerArea in ChatScreenView
(composer padding inside the measure, so composer
text aligns with transcript rows). iOS has no
jump-to-bottom pill or separate conference surface
to constrain; none was invented. 3 XCTest pin the
pack-to-measure path. UNVERIFIED-ON-APPLE (no
Xcode here).

# Session 1869 (iOS): telemetry ARC summary aggregate

Lands the mirror cycle 998 staged chunk. Android
5763cf99..95b6e7de carried the telemetry ARC summary
(SceneDiagnostics.kt AvatarComplexitySummary.fromReports
+ AvatarComplexity.isHeavy); session 1868 took the
split-specular head commit, cycle 998 staged this
aggregate, and this session re-audited at 93b388a4
before landing: AvatarComplexityCalculator.swift has
AvatarComplexityReport + constants but no summary, no
report-level isHeavy, no top-heaviest ordering
(AvatarComplexitySummaryCard is a SwiftUI view, not the
aggregate).

Landed: AvatarComplexityEntry + AvatarComplexitySummary
appended to Linkpoint/AvatarComplexityCalculator.swift
(no pbxproj change) with fromReports semantics verbatim
Android — nil iff no nearby and no self reports, total
sums max(score, 0), jelly/over-limit counts via isHeavy
(crasher spike OR positive limit exceeded), top-heaviest
score descending then avatarId string ascending, top
limit clamped >= 0 with default 5, isSelf by avatarId
match — plus AvatarComplexityCalculator.isHeavy(report:)
distinct from isHeavyAttachment. Three XCTests appended
to AvatarComplexityCalculatorTests.swift.

CI at session start: 93b388a4 Lint failure standing,
Appetize / Swift Lint queued; 30323f76 all three failed.
Android delta since 95b6e7de: one genuine commit,
363989aa refuse null/BoM/invisible terrain material and
texture ids — owed next chunk, not duplicated here.

UNVERIFIED-ON-APPLE (no Xcode); disk 51 GB below the
55 GB floor, source-only, no downloads. Still owed:
terrain sentinel iOS audit (363989aa), diagnostics-sheet
caller wiring for this summary, bump-core API
reconciliation, world/Places mount HopHudHostView +
HopPanelHostView, hop deep-link/QR, deselect base-first,
scene hooks, on-device.

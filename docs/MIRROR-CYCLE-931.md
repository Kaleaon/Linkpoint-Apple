# Mirror cycle 931 (iOS) - studio-plan wizard sheet

Apple 6a5cf783..dcd99c3d is s1782's desktop chrome
host (genuine iOS-origin, not re-landed). Android
b49dea25..91fa27ef ahead 2 is verbatim
GroupsScreen/InventoryScreen extraction only, no
iOS contract. CI dcd99c3d Lint + Swift Lint
completed/failure, Appetize queued (standing
class); 6a5cf783 all completed/failure.

Landed the owed studio-plan wizard sheet:
`StudioPlanWizardLabels` (LocalizedStrings.swift,
Android strings_world.xml copy, plural pairs,
blocker/phase/outcome message builders over the
c924 wizard policy) and
`RezStudioPlanWizardSheetView`
(DockedPanelHostViews.swift) translated from
RezStudioPlanWizardDialog.kt @91fa27ef: picker /
preflight / textures / progress / outcome sections
in policy precedence, `.fileImporter` with
security-scoped read + `StudioPlanCodec.parse`,
picker effects via `StudioPlanPickerPolicy`,
quote/rez/cancel as caller closures,
`interactiveDismissDisabled` while running,
44pt targets, Android testTags as accessibility
identifiers. 1 XCTest (labels).

Owed: app-root adoption (live preflight snapshot,
quote + rez coordinator closures, Build tab entry),
chrome host app-root adoption, scene
adapter/hooks, on-device.
UNVERIFIED-ON-APPLE (no Xcode; balance + replica).

# Mirror cycle 929 (iOS) - Desktop floaters host view

Apple 8b98ec97..a35a987a (s1778 floater host seam +
s1779 composition seam) verified genuine against
Android DesktopFloatersHost.kt; Android 7a1827ee..
79ed6e15 is one GroupDetailItems extraction, no iOS
contract. CI a35a987a + 7952eeff Lint / Swift Lint /
Appetize all completed/failure (standing class).

Defect found verifying: s1779's composition entry
`DesktopFloaterEntry` in LayoutModel.swift collided
with s1775's View-menu/taskbar pill entry of the same
name in SemanticLookPrimitivesPolicy.swift -- two
top-level types, one name, invalid redeclaration.
Renamed the composition entry to
`DesktopFloaterHostEntry` (5 references, LayoutModel
only; pill entry and its tests untouched).

Landed the owed SwiftUI host wiring appended to
DockedPanelHostViews.swift: `DesktopFloatersHostView`
renders composition.visible at resolved rects in z
order with 44pt title-bar shade/minimise/close
targets, title-bar drag and bottom-trailing resize
committing through enforceFloaterRect, tap-to-focus,
shaded collapse to the title bar, and the minimised
restore tray (policy identifiers/metrics verbatim).
Caller owns layout state, content builder, title
localisation, and content routing. Modal overlay,
menu-bar/taskbar views, Root wiring still owed.
UNVERIFIED-ON-APPLE.

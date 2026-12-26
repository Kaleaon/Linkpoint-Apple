# Mirror cycle 1074 (iOS leg)

Android 575aa526..9472e7e8 is a 93-commit merge
train: the :viewer-host module extraction, CI
workflow splits, the compressed tablet rail
unify (60f20b47), and RecentPeople nil-UUID
test tags (c481a28f). Apple b1827b06..1b8b240a
is s1968 (ContactSetsViews set-id identifiers),
the origin delta for the other legs.

Audit: c481a28f is already covered on iOS --
s1962 routed the three RecentPeopleView row
identifiers through personIdentifier, the
detail panel identifiers are static
(recent_detail_*_button, no id to collide),
and GridSearchView carries no person row
identifiers. The genuine uncovered contract is
60f20b47: compressed rail items stay a centered
vertical column (leading chrome, icon, label,
trailing chrome) with the label at full inner
rail width, instead of flipping horizontal.

Landed CompressedRailItemLayoutPolicy in
SheetPaneTitlePolicy.swift: slot order,
vertical-column and full-width-label invariants
in both states, default icon 18pt compressed /
20pt otherwise (shell overrides preserved),
label cap 2 lines, vertical spacing (compressed
0 default, uncompressed micro spacing, garbage
resolves to centered 0), and shared-helper
horizontal padding (2pt compressed, micro
spacing otherwise), with XCTest. iOS parameters:
touch, single-window, safe-area rail; no macOS
window copy. Host wiring -- a compression state
feeding the DesignPackShells railItem hosts --
stays owed, never faked. UNVERIFIED-ON-APPLE
(no Xcode in this sandbox).

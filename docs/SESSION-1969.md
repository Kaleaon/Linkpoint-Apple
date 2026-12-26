# Session 1969 (iOS)

CI: 183f155f Lint workflows completed/failure
(standing), Swift queued, Appetize pending;
1b8b240a cancelled x2 + Lint failure. Android
9472e7e8..9f9f7d38 is a 630-commit merge train;
took PR #5143 (hairline tab hover + segmented
bar): `shouldDrawInteractiveBorderForTabStyle`
suppresses the four-sided interactive hover/
press border for borderless SegStyle.TEXT /
PIVOT and for retro/skeuomorph beveled chrome
(fill-only state overlays), the segmented
selector's interactive state is wired through
the same predicate, and ThemedChip never draws
the border (overlay re-shaped to hairline
tokens).

iOS audit at 183f155f: SegStyle already mirrors
Android (fill/pivot/text, SemanticLookPrimitives
Policy.swift) and InteractiveBorderStrokePolicy
(c1069) covers stroke colour, but no draw/no-
draw gate exists (search drawBorder: 0).

Landed TabInteractiveBorderPolicy in
Theme.swift: surface dispatch (tab and
segmentedItem share the fill-only, no-bevel
gate; chip never strokes), with XCTest sweeping
every style/bevel combination. iOS parameters:
hover is pointer-only (iPad trackpad/mouse),
the same gate governs the touch press overlay;
single window, safe-area chrome, no macOS
window copy. Host wiring -- tab/segmented/chip
hosts consulting the gate before stroking
their overlay, chip hairline shape -- stays
owed, never faked. UNVERIFIED-ON-APPLE (no
Xcode in this sandbox).

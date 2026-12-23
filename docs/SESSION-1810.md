# Session 1810 (iOS) - chamfered floater shapes + Stargate tactical frame

CI: 8f912c7f queued/pending x3; fcdbc520 Lint
failure, Appetize/Swift Lint cancelled (standing
class). Android 8e0c7ed4..51ddcbb7 ahead12: keepalive
reconnect backoff (d32692ca, queued) + chamfered
floater tokens / Stargate tactical frame (02a7f0c9,
taken here; iOS had zero chamfer/tactical handling).

Chunk: SheetChromePlan gains isStargateTacticalFrame
(navChrome == .stargateCommand, Android verbatim),
panelShapeKind + actionButtonShapeKind
(rectangle/rounded/cutCorner/pill, Android
precedence: bevel/titlebar rectangle, sweep rounded
panel + pill action, zero radius rectangle, CHAMFER
cut corner), tacticalChamferSize (shaded 4 / else 6),
tacticalShowChevronNotches (unshaded, width >= 240),
tacticalAccentIsPrimary (active/focused). plan()
gains defaulted navChrome/isShaded/panelWidthPt;
SheetChromeModifier passes theme.layout.navChrome
(width/shaded unknown for a system sheet, so
chevrons stay off there -- disclosed). iOS stargate
has no canonical look yet (soft fallback), so
tactical implies chamfer in the plan -- disclosed
deviation from Android's card-keyed shape.
Consumer: dismiss label outlined branch renders
ChamferedRectangleShape (new, cut clamped to half
the shorter side) when actionButtonShapeKind is
.cutCorner; panel shape/tactical frame remain
plan-only on iOS (system sheet owns panel shape).

Tests: 3 XCTest. swift_balance + python replica.
UNVERIFIED-ON-APPLE (no Xcode).
Catch-up: keepalive reconnect backoff mirror,
catalog resolver wiring, catalog-vs-wire index
audit, hover signed-metres, wizard rootView, scene
adapter/hooks, export/import xcstrings, on-device.
Mirror out: macOS chamfer/tactical at its gate.

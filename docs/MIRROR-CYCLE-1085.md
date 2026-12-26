# Mirror cycle 1085 (iOS) — borderStroke control-width floor

Android dc7a0d1c..3d863901 (58 commits, merge train).
dc7a0d1c was already mirrored by session 1981. Genuine
contract taken: 2248411f, `ResolvedLook.borderStroke`
gains `enforceMinWidth = true`: a non-transparent
interactive border is clamped to at least
`controlBorderWidth` (`layout.borderWidth` coerced to
>= 1 dp, >= 2 dp high contrast), so it cannot collapse
to 0 dp in borderless packs; callers dropping their raw
`layout.borderWidth` overrides. Other genuine arms
(HUD overlay border alpha 3ccb4b4e, Zen floaters
ba2bfc4f, tablet chat inspector 102a5a7f, adaptive
sheet height e0f244df, water fog 9aa1b237) queued.

iOS audit at b8e1e4e3: no `borderStroke` constructor;
`effectiveCardBorderWidth` floors only high contrast
(2 pt), normal mode returns the pack width verbatim —
two packs ship borderWidth 0, two 0.75. Interactive
hosts using the raw width: the account-hub alt-switcher
row (0-width outline in borderless packs), the adaptive
fallback tab (floored at 1, missing the HC 2 pt arm,
inactive `.clear` stroke not distinguished), and the
virtual joystick rings (floored at 1, missing HC).

Landed: `LinkpointTheme.controlBorderWidth` and
`borderStrokeWidth(requested:isTransparent:
enforceMinWidth:)` in Theme.swift (transparent and
opt-out strokes verbatim, non-finite requests resolve
to 0 before the floor), wired into those three touch
hosts; joystick stroke multipliers unchanged. XCTest
`testBorderStrokeWidthFloor1085` over every layout pack.

Deliberately not floored: non-interactive card borders
(`effectiveCardBorderWidth`, MoreHub cardBorder nil at
0), the adaptive rail/header separator hairline
(max(borderWidth, 0.5)), and the Metro top-pivot tile
0.5 pt hairline — the `enforceMinWidth: false` arm
exists for exactly that case. Remaining interactive
hosts still spelling their own `max(borderWidth, 1)`
are catch-up, as are the queued Android arms above,
segmented/chip tab-border hosts, SeeAVs, badge
grouping, background-notification host, on-device.
Mac border-floor seam owed at the gate, staged-only.
UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).

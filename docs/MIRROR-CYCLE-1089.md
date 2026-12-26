# Mirror cycle 1089 (iOS) - avatar hover/bounds extraction

Android 59a72fb7..0a6567a1 (ahead 1): refactor(core) extract
avatar hover/bounds helpers from shape handler -
AvatarHoverBounds.kt (clampAvatarHoverZ,
resolveAvatarBoundingSize) + AvatarHoverBoundsTest, handler
delegates. Hover here is avatar hover height, not pointer
hover, so no hover gesture is invented for touch.

iOS audit at 19c6d681 (s1986 Zen landed 703537fd mid-leg,
no hover overlap, not duplicated; s1984/s1985 segmented/
additive and c1088 try-on revert 19c6d681 untouched):
HoverHeightSyncPolicy already had touch-entry clampedHover
([-3, 3], nil-reject), resolvedHover, and AgentSetAppearance
boundingSize (scene first, computed sanity-checked), but no
clampAvatarHoverZ / active selection / self bounding-size
resolution (code-search 0). Android bounds are -2/+2
(MIN/MAX_HOVER_HEIGHT), narrower than the iOS slider range.

Landed in HoverHeightSyncPolicy (existing file, no pbxproj):
activeHoverMin/Max (-2/+2), clampAvatarHoverZ (non-finite
reads as no hover), activeAvatarHoverZ (local override over
appearance hover over 0, then clamped), and
resolveAvatarBoundingSize (computed-from-params verbatim when
count > 0 with scene closure never consulted, else sane scene
scale, else (0.45, 0.6, 1.75) default). iOS parameters: touch
slider/stepper/long-press/VoiceOver entry keeps nil-rejecting
clampedHover so a garbage gesture keeps the current value;
the new clamp is the active/read path only. XCTest mirrors
AvatarHoverBoundsTest plus selection/short-circuit. Baseline
entries added for the new unreachable symbols.

Defects flagged, not copied or silently fixed: iOS touch
entry still allows +/-3 m while the active path clamps to
+/-2 m (Android setter also clamps +/-2; slider-range
reconciliation owed, design/Firestorm call); computed size is
trusted verbatim per Android (an insane computed size passes
through); resolvedHoverLimit (3) still disagrees with its
[-2, 2] doc comment; host wiring (override/appearance
producers, computeAvatarSize equivalent) owed.

UNVERIFIED-ON-APPLE (no Xcode here; replica + balance only).

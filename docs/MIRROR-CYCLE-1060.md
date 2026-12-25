# Mirror cycle 1060 — state-block host wiring (iOS)

Verified-already: s1948 9b1d7be7 landed
StateBlockScrollPolicy (Android 9ceb8180
wave31: own vertical scroll only when
scrollable AND bounded finite height;
unbounded/lazy-list host = intrinsic height,
parent owns scroll, garbage = unbounded).

This cycle advances the queued state-block
host surface: StateBlockScrollHostPolicy in
ProgressTrackTokensPolicy.swift. Hosts declare
boundedSheet / lazyListRow / unknown instead
of passing a raw height; lazy-list and
unknown hosts are unbounded by declaration, so
a stray finite measurement cannot re-enable a
nested ScrollView. A bounded sheet host's
effective height is measured minus bottom
safe-area inset minus keyboard height (iOS
single-window parameters; shell owns safe
areas/keyboard). Garbage insets count as
zero; effective height <= 0 is unbounded.
Scroll indicators, height cap, scroll
gesture, and the VoiceOver adjustable action
exist only when the block own-scrolls.

Host call sites still owed: state-block
surfaces declare their context and apply the
plan; radar/entity-header/crush/quick-actions
hosts, camera-HUD/archetype/split/dual-pane/
compact-height/pie/group-perm/legacy-bake/
cold-start host wiring, on-device.
UNVERIFIED-ON-APPLE (Linux, no Xcode):
swift_balance, Python replica, readback.
Mac state-block host seam owed at the
staged-only gate with desktop parameters,
never this copy.

# Session 1695 (iOS) - HUD posture disclosure

CI f8ef0724/ceda81d8: Swift Lint + ShellCheck failure
class, Appetize pending/cancelled. Apple head
unchanged f8ef0724; Android b2df7412..e1587293 is
verify-only (benchmark sampling, soak trim), no
shell contract.

Landed mirror c860 stage: HudPostureDisclosurePolicy
(Android 624b7af2 HUD clusters, posture slice) into
HudOverlayLayoutPolicy.swift + 4 XCTest. Standing
default collapses to one >=44pt expander, expanded
shows vertical row + Sit chip, flying auto-expands
vertical with no expander/Sit, seated shows Sit
without expander, ground-sitting hides Sit.

Disclosed: iOS has no live Jump/Crouch/Sit cluster
view yet (WorldMovementPad = D-pad + run toggle;
postureExpanded/world_posture 0 hits before this
land), so no view was invented to wire. Cluster
view + world_posture_controls_cd /
world_quick_prefs_always_run catalog x11 owed with
that view. Coverage-fraction/tablet-800/joystick-96
parts of 624b7af2 not taken (iOS slot architecture
differs). UNVERIFIED-ON-APPLE.

# Mirror cycle 861 (iOS) - HUD posture cluster wiring

Apple ceda81d8..84e8e324 is s1694 declutter slice 5
(f8ef0724) + s1695 HUD posture policy (84e8e324),
iOS-origin contract out; declutter-5 and the c860
stage are landed, not duplicated. Android
b2df7412..e1587293 is verify-only (benchmark/soak),
no shell contract.

Advanced the s1695 remainder: the posture policy now
drives the live bottom-end cluster. Standing default
collapses Jump/Crouch/Sit behind one >=48pt posture
expander chip (world_posture_expander); expanded
shows the vertical row (Jump/Crouch labels standing,
Up/Down flying, same pressed up/down dispatch) and
a Sit chip (world_posture_sit_chip) wired to the
host sitOnGround/standUp actions. Flying
auto-expands with no expander/Sit; seated shows
Stand without expander; ground-sitting hides Sit.
Host feeds isSeated/isGroundSitting from
movementLocomotion in syncFromStore.

Disclosed: world_posture_controls_cd /
world_quick_prefs_always_run catalog x11 still owed
(expander label follows this cluster's existing
English zoom/HUD labels; Sit/Stand reuse localized
keys). Coverage-fraction/tablet-800/joystick-96
parts of Android 624b7af2 not taken (iOS slot
architecture differs). UNVERIFIED-ON-APPLE.

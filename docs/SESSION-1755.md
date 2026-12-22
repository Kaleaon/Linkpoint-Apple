# Session 1755 - Pose Stand sheet reconciliation

Apple head unchanged 785e5500 (s1754 Pose Stand
catalog); CI 785e5500 Lint completed/failure,
Appetize + Swift Lint queued; 5cd65588 all
failure standing class. Android 960af1ab..c5f13fdb
ahead 1: WorldToolAndSessionEffects extraction
refactor only, no iOS contract. Android
PoseStandControlCard read live @c5f13fdb (On/Off
pill, AO Paused badge, optional Auto-Stand switch,
7 stance chips with world_pose_stand_stance_*).

Reconciled the two pose-stand surfaces instead of
mounting a second one: the Android stances (s1751)
and the older ClientAoPoseStandPreset catalog are
the same Firestorm poses -- 7 of 11 presets match a
stance exactly on animation UUID and firestormKey.
PoseStandStance.preset / preset.stance is that
single bridge (2 XCTest: every stance round-trips,
the 4 legs-together/sitting presets are unmapped
iOS extras). PoseStandSheetView remains the ONE
surface driving AgentAnimation via
ClientAoSessionAdapter; it now binds
PoseStandLabels.localized (title, On/Off, AO Paused
badge, Auto-Stand, stance chip names for mapped
presets), persists pose_stand_auto_stand through
the Auto-Stand toggle and pose_stand_selected_stance
when a mapped preset is picked (selection persists
offline too; start/stop still fails closed offline),
and shows the persisted stance as selected while
inactive, matching Android's always-selected chip.

Still owed, disclosed: Shape Studio auto-activation
consuming autoStand (controller onBodyShapeStudio*
has no caller yet), HUD AO hint surface, region/
disconnect release wiring, on-device proof.

UNVERIFIED-ON-APPLE (no Xcode; disk 53 GB below
the 55 GB floor, source-only).

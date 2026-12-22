# Session 1751 — Pose Stand controller (iOS)

Android parity: e3a4ba89dd15d7ec5af795a197382aa6b379561b
"feat: add built-in client-side Pose Stand with stance
selector and AO auto-pause" (core PoseStandController.kt
+ PoseStandControllerTest.kt, read live this session).

Landed: Swift port appended to
Linkpoint/PoseRiggedUnifyPolicy.swift — PoseStandStance
(7 Firestorm posestand.xml stances, verbatim ids /
display names / short labels / firestorm keys /
animation UUIDs, fromId falling back to T-Pose),
PoseStandState, PoseStandTransition, and
PoseStandController with activate (AO snapshot +
auto-pause, deduped non-stand animation stops,
offline local preview), deactivate (stop + AO
restore), selectStance, setAutoStand, Body Shape
Studio open/close auto-stand, region change,
disconnect, and manual-AO snapshot clearing.
8 XCTest in PoseRiggedUnifyPolicyTests.swift mirroring
the Android cases.

Owed next: caller/UI wiring (control card, stance
selector), prefs pose_stand_auto_stand /
pose_stand_selected_stance, world_pose_stand_* keys
x11, AgentAnimation + client-AO dispatch binding,
local preview renderer hook. UNVERIFIED-ON-APPLE
(Linux sandbox, no Xcode; disk below floor,
source-only).

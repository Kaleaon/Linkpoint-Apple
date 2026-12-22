# Mirror cycle 909 — iOS leg

2026-12-22 ~03:25 CST. Origin leg: Apple
1aeb2d01..babc5c10 verified live (compare ahead 2 /
behind 0): s1752 245db2f5 landed the c908
GridPlatform stage, s1753 babc5c10 landed
GridCapabilityProfile — both iOS-origin,
verified-already, nothing duplicated. The c908
stage is therefore LANDED (by s1752), not re-landed
here. CI babc5c10 queued/pending x3 at leg start.

## Landed this cycle

Pose Stand preferences + labels seam, appended to
Linkpoint/PoseRiggedUnifyPolicy.swift beside the
s1751 PoseStandController, tests in
PoseRiggedUnifyPolicyTests.swift:

- PoseStandPreferencesStore: app-private
  UserDefaults (sandbox, no iCloud sync, foreground
  only) under the exact Android pref keys
  pose_stand_auto_stand / pose_stand_selected_stance
  (viewer/data/Prefs.kt, read live). Missing keys
  load as Android defaults (off / T-Pose); unknown
  stance ids fall back to T-Pose via fromId.
  save(state:) persists only the durable fields;
  makeController() seeds a controller from prefs.
- PoseStandLabels: the 13 Android
  world_pose_stand_* strings (values/strings_world
  .xml, English-only on Android — no locale
  variants yet) verbatim, per-field degradation for
  blank/raw-key localized lookups, %1$s -> %@
  conversion, placeholder-count guard on the HUD AO
  hint template. Stance labels equal the existing
  shortLabels, which match Android verbatim.

iOS parameters: touch single-window sheet is the
intended mount; no sheet is mounted in this chunk.

## Owed / defects disclosed

- Sheet mount + AgentAnimation/AO dispatch caller
  still owed, and must reconcile with the older
  ClientAoPoseStandPreset sheet
  (AvatarHealthSheetView pose_stand_* identifiers):
  two pose-stand surfaces must not both drive
  AgentAnimation. That reconciliation is its own
  chunk; this seam deliberately wires neither.
- Localizable.xcstrings world_pose_stand_* entries
  (x11, English verbatim until Android localizes)
  still owed; labels degrade to English until then.
- UNVERIFIED-ON-APPLE (no Xcode; disk 53 GB below
  the 55 GB floor, source-only).

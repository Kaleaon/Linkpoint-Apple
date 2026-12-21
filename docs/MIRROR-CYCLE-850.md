# Mirror cycle 850 (iOS): per-cluster HUD visibility

Apple 7ed559c6..1cad6a3d was iOS-origin (s1680
upload_mic catalog, Stitch merges incl. PR #501 mic
sheet; s1681 aa2cd717 wired the sheet) -- verified
already, nothing to mirror in. Android
382c0ad3..8cdf35fa queued item taken: 2679861b Zen /
per-cluster 2D HUD visibility (HudClusterVisibility
had 0 iOS hits).

Landed: HudClusterVisibilitySettings + policy keys /
decode + English labels (Android hud_visibility_*
verbatim) appended to HudOverlayLayoutPolicy.swift;
Quick-Prefs HUD section gains six 44 pt toggles +
Show All HUD, persisted to UserDefaults under the
Android keys (legacy minimap/performance keys
preserved). Show All restores primary clusters only;
Performance toggle follows Android semantics
(enable -> render stats if none on; disable -> all
three off).

Queued: gate live cockpit clusters on the flags,
hud_visibility_* catalog x11, restore chip when
primary clusters hidden, Chat Intelligence i18n
aeaafdbe, tombstones 7792cb5c, BoM face counts
368ae107, MCP full-control slice, BuildStudio
1436e802, declutter-12, on-device.
UNVERIFIED-ON-APPLE (no Xcode).

# Session 2049 (iOS): RLVa @showinv=n gesture lock

Android 8c03489f enforced the inventory lock across
GesturesScreen, WorldGesturesSheet and the gesture
editors; iOS gated only the inventory workspace, so
the Gestures manager, the in-world quick-play sheet
and GestureEditorSheetView still showed inventory
gestures, read the inventory snapshot and fetched
gesture assets under `@showinv=n`.

Landed: RlvaGestureInventoryGatePolicy in
RlvaSharedFolderPolicy.swift (locked only while RLVa
enabled and canOpenInventory() false; fetch
suppression; pending-editor-launch clearing;
emergency controls always available; surface
identifiers matching the Android test tags
gestures_rlva_locked / world_gestures_rlva_locked /
gesture_editor_rlva_locked) plus host wiring:
RlvaInventoryLockedSectionView (blocked notice +
emergency clear / disable, 44pt) replaces the
manager, quick-play and editor content while locked;
reload/create/load paths suppress inventory reads
and asset fetches; a lock arriving mid-session drops
the pending editor launch and closes the manager
sheet from quick-play; toolbar refresh/new/preview/
save disable while locked. Unlocking (clear, disable
or @showinv=y) restores the surfaces and reloads.

UNVERIFIED-ON-APPLE (no Xcode on this host).

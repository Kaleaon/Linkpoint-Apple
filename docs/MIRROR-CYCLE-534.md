# Mirror cycle 534 — iOS leg

Origin: Android PR #370 "Split world tools into dockable
viewport and flat modal sheet hosts" (merge
f342236a2f2bed6162186dde506cda40664b8666, head 8cf88b10,
17 files +1056/-769). Apple head at start 4e015409 — the
Apple-loop fix for cycle 533's test import (conditional
LinkpointCore/Linkpoint, 1 file +4/-0, parent e839597e),
verified not this target and not a duplicate; this leg
chains onto it. No prior iOS world-tool host-routing
contract; DockedPanelHostViews, ThemedToolChrome,
HudMeasuredSlotPolicy (528) and UnifiedShapeEditorPolicy
(531) credited.

Semantics: live visual editors (Body Shape, Phototools,
EEP, Poser, Build Studio) route to a non-modal
bottom-docked viewport host — no scrim, upper-viewport
touch passes to the renderer, single host drag pill
36x4, bottom padding 12, width capped 560, max height
max(0.56H, 240); utility drawers (Tools Menu, Quick
Prefs, AO, Voice Mixer, RLVa Audit, Lovense) route to a
flat modal sheet host. Exactly one tool/host at a time;
zen/pick/snapshot suspend hosting while retaining the
selection. Hosted panels are embedded-flat (no outer
surface/border/shadow/outer padding; header, pane title,
header focus, scrollable body retained; close-label
override). Fixed 420-460 caps removed; bodies scrollable
and host-bounded. Docked tools collapse via a 48pt
header toggle ("Collapse/Expand tool panel"). Docked,
modal, camera-controls, shared-media and places surfaces
all take keyboard + bottom-safe-area insets. System
dialog max height max(0.65H, 240), 480 unknown fallback.

Landed: `Linkpoint/WorldToolHostPolicy.swift` +
`LinkpointTests/WorldToolHostPolicyTests.swift`
(18 XCTest, conditional LinkpointCore import per
4e015409) + pbxproj C534 IDs + this doc. API-only
landing (local checkout untouched, execution-risk
precedent).

iOS translation: docked host is a bottom safe-area inset
overlay above the home indicator, not a SwiftUI .sheet
(modal, would block orbit gestures); utility tools use a
real .sheet with detents + system grabber; keyboard
avoidance via keyboard layout guide / safe-area keyboard
inset; collapse state per-tool SceneStorage; touch
targets >= 44pt (origin 48 kept).

Origin defects recorded, not copied: chat bar hidden by
presentationMode alone while the dock was suspended
(here: only when the dock is actually visible); dock max
height overflowing short landscape / ignoring keyboard
and safe area (here: clamped to available); voice mixer
presenting an empty modal sheet when the split cockpit
owns it (here: explicit suspension); EEP docked without
a collapse toggle (here: every docked tool collapsible);
standalone drawers unbounded after cap removal (here:
always host-bounded); decorative drag pill with no
gesture/semantics (here: accessibility-hidden, toggle is
the control); system-dialog 480 fallback exceeding a
known small window (here: clamped when height known).
SharedMediaSheet's ~1000-line reindent churn and the
origin's source-text tests were not copied.

Catch-up: G-534-1 live wiring (WorldToolsMenu/tool state
-> host resolution, docked overlay + modal .sheet hosts,
embedded chrome in ThemedToolChrome, collapse toggles,
keyboard/safe-area insets on all five surfaces);
G-534-2 CLOSED: landed c7a0aa0148ac74c0aded0a066e4714220579c484
(tree bea010516301d3ab4cbb7e58b2ccb84f652e46f3, parent 4e015409);
Appetize run 49121859259 completed/SUCCESS, steps 1-16
(step 8 SwiftPM, step 12 zip, step 14 LinkpointTests
14:42-14:50Z, steps 15/16 upload) — compile+simulator-test
verified. Live wiring G-534-1 and on-device proof remain.
UNVERIFIED-ON-APPLE (device). Base untouched (U-67; tool
classification/host geometry are shared-core candidates).

# Mirror cycle 521 — iOS — Android PR #346 rebind-dialog input forwarding

Landed in Apple session 1176 (2026-12-13) after the session lock cleared; originally staged, not landed: Apple session 1173 START 2026-12-13
~01:50 CST was in flight (no completion line) at leg start,
so per the session-lock rule this slice lives in
`hidden_files/c521-stage/` and no locked file (STATE.md,
heads.py, Apple remote) was touched. Apple head verified
read-only via PAT: 88c9bc89e199b134da3d7c8ccac2304b1e15bfef
(moved from brief's efee40d4 by s1172's AccountFileStore
case-collision fix — not raced). Landing: chain onto the
then-fresh Linkpoint-Apple head, add the two Swift files +
this doc as docs/MIRROR-CYCLE-521.md, pbxproj C521 cloned
lines (dup-ID sweep), re-read head immediately before
PATCH, verify tree/parent/content, update STATE + tracking
goal_a00b6e7ea298. UNVERIFIED-ON-APPLE, Appetize owed.

PR #346: merge df87b300202b885ca9e08582f07ba0193891f95e
(head 012447e65502e30abc82ca4f8c548ef01aa49f10, base
4d6b9f65d89ce55e1e03776508bd6e72abe76e0c), read exactly via
PAT gh.py. Rebind slice: MainActivity.kt +6 (generic-motion
forwarding in wrapKeyInterceptingWindowCallback),
ControlsSettingsScreen.kt +36 (find DialogWindowProvider
window, DisposableEffect wraps its callback forwarding key +
generic motion to host.worldInput, identity-guarded restore
on dispose, null-window skip),
KeyInterceptingWindowCallbackTest.kt +43/-2. The merge also
carries VoiceController.kt +39/-9 from a branch commit
("Fix VoiceController mirrorJob race") — not part of the
rebind slice, not mirrored here; flag for its own queue
check. Root cause was Android-specific: Material 3
AlertDialog gets a separate dialog Window whose callback
bypassed MainActivity's interception.

iOS slice: `RebindDialogInputForwardingPolicy` pure decision
surface + 12 XCTest. iOS has no second dialog window, so the
translation splits by input family: gamepad needs no
forwarding host (GCController is process-global;
WorldHardwareInputAdapter started at SessionBridge init —
credited), hardware keyboard needs the in-sheet
WorldHardwareKeyCaptureView first-responder host (credited).
New contract pinned: capture vs delegate routing (Esc
cancel on first key-down only, Tab/modifier-only delegate,
Enter/Space delegate only when a dialog button is focused,
gamepad button forwards regardless of button focus, axes
swallowed so they cannot drive the world behind the modal),
conflict-alert ownership (keyboard delegates, gamepad
swallowed), inactive-app ignore, identity-guarded
install/restore, first-responder ownership. Defects in the
current iOS shell this names for wiring, not copied:
capture sheet onDisappear clears captureListener
unconditionally (stale sheet can clobber a newer capture —
Android's identity guard prevents exactly this);
updateUIViewController re-steals first responder on every
SwiftUI update, fighting Tab-focused dialog buttons.
Credited: WorldInputController capture gates,
WorldInputSettings capture sheet/WorldRebindCapture,
WorldHardwareKeyCaptureView/Mapper, adapter GC forwarding.
No forwarding policy existed (grep: no
RebindDialogInputForwarding).

Catch-up: G-521-1 live wiring (owner token in capture
sheet install/onDisappear, responder-steal gate in
updateUIViewController, route() consultation where the
sheet/host dispatch); G-521-2 Appetize verdict; G-521-3
VoiceController branch-commit queue check (Android-side
provenance, not iOS). Policy-only, no live wiring claimed.
Disk 64 GB.

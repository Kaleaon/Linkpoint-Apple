# Session 1761 -- Pose Stand offline local preview

CI: c753a0e2 Lint + Swift Lint completed/failure
(standing class), Appetize queued; fb8adc78 all
failure. Android 6ab1686d..4dd54464 ahead1
WorldViewportFocus extraction refactor only, no iOS
contract.

Defect found: the Pose Stand local preview was
unreachable. Android PoseStandController (read live
@4dd54464) activates/selects offline with
connected=false -- zero AgentAnimation updates, the
stance animationId as local preview. iOS ported the
controller (s1751) and dispatcher effects (c910/
s1756) and the adapter records poseStandPreviewId,
but startPoseStand/selectPoseStandPreset guarded
offline out entirely and always activated with
connected=true, and no surface read the preview id.

Landed PoseStandLocalPreviewPolicy (preview id
reverse-maps to stance; sheet row visible only
while disconnected so a stale id after reconnect
never claims a preview; toggle enabled offline only
for a mapped stance or to stop an active stand).
Adapter: start/select mapped presets offline route
activate/selectStance(connected=false) through the
s1756 dispatcher -- no animation packets, preview
id recorded, AO snapshot/pause/restore unchanged;
mapped->unmapped offline keeps the preview instead
of releasing it into a fail-closed start; the 4
unmapped legacy presets stay fail-closed offline.
Sheet: toggle uses the policy, and a local-preview
row (existing shell.docked.poser_local_preview_badge
x11 + localized stance label, pose_stand_local_preview)
shows the previewed stance. Stop already deactivated
with the computed connected flag and clears preview.

Honest gap: renderer consumption of
poseStandPreviewId (applying the stance animation
to the self avatar) is still owed; the sheet row
states the preview selection, it does not claim the
avatar is posed. 4 XCTest. UNVERIFIED-ON-APPLE.

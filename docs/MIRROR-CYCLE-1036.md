# Mirror cycle 1036 (iOS)

Android fc6406bf..16cc41cf is one test-only commit
pinning built-in animation variant UUIDs, pose
priority, and speed thresholds. s1916 53cbb687
verified as Apple head; CI pending/queued x3.

iOS audit at 53cbb687: no AvatarMotionPose,
classify, inferFlightState, or isGroundSitting(ids)
seam (code search empty); only the airborne
suppressor set carried some of the same UUIDs.

Landed AvatarMotionPose + AvatarAnimationPosePolicy
in MovementDispatch.swift: public UUID constants,
exact sitGroundIds, isGroundSitting, classify
(ground-sit > sit > fly > hover > fall > jump >
crouch > run > walk; stand variants fall through
to strict >3.6/>0.25 speed), and inferFlightState
(true fly/hover, false grounded, nil empty/custom).
Pure policy for the touch shell's active-animation
feed; host wiring not claimed. UNVERIFIED-ON-APPLE
(no Xcode here).

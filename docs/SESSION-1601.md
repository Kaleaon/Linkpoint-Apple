# Session 1601 - PoseRigged test coordinator API

CI audit: a1bd2816 Lint workflows SUCCESS (s1600 Torso
allowlist held), Appetize pending at audit. 7fac71a8
(mirror c790): Swift Lint FAILURE pre-existing, Lint
workflows FAILURE was the Torso localization lint s1600
fixed; Appetize guardrails FAILURE the same 2 errors,
visionOS unknown-platform infra, device + simulator in
progress at audit, macOS FAILURE with the next test layer:
PoseRiggedUnifyPolicyTests 6 errors - trackAvatar and
setSelfPoserOverrides do not exist on AvatarPoseCoordinator,
trackAnimesh label is sculptKind: not sculpt:. b4a4c629
simulator: SwiftPM 4649/0, then Xcode test build failed
only on the TypingPeerExpiryPolicyTests LinkpointCore
import s1599 fixed. fd97cbca Lint SUCCESS, Appetize
cancelled (superseded). Android head unchanged 037a55b8.

Landed: the coordinator test rewritten to the real API in
RenderBackendSelector.swift - state(for:) tracks avatars,
trackedAvatarIds, selfPoserOverrides setter dirties every
tracked state (observed via overridesDirty), identical
re-assign after notePoseStepped clears dirty is a no-op,
trackAnimesh(localId:sculptKind:). The test sits inside
#if !canImport(LinkpointCore), so SwiftPM simulator runs
never compiled it; macOS/device builds do. Replica of the
dirty/no-op contract PASS, swift_balance ([],0).
UNVERIFIED-ON-APPLE (no Xcode).

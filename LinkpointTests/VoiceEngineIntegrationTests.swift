import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class VoiceEngineIntegrationTests: XCTestCase {
    // MARK: - Resolved contract pins & active-call background audio decision

    func testVoiceEngineAndAdapterPinsAreResolved() {
        XCTAssertEqual(VoiceEngineContract.backgroundAudioDecision, "active-call-audio")
        XCTAssertNotEqual(VoiceEngineContract.factoryInitTodo, "first-engine-build")
        XCTAssertNotEqual(VoiceEngineContract.audioDeviceModuleTodo, "first-engine-build")
        XCTAssertNotEqual(VoiceEngineContract.apmHookTodo, "first-engine-build")
        XCTAssertNotEqual(VoiceEngineContract.perParticipantVolumeTodo, "first-engine-build")

        XCTAssertNotEqual(WebRtcAdapterContract.iosSdkVersionTodo, "first-engine-build")
        XCTAssertNotEqual(WebRtcAdapterContract.factoryInitTodo, "first-engine-build")
        XCTAssertNotEqual(WebRtcAdapterContract.audioDeviceModuleTodo, "first-engine-build")
        XCTAssertNotEqual(WebRtcAdapterContract.apmHookTodo, "first-engine-build")

        XCTAssertEqual(
            WebRtcAdapterContract.requiredContinualGatheringPolicy,
            VoiceParityPolicy.RtcConfig.continualGatheringPolicy
        )
        XCTAssertEqual(WebRtcAdapterContract.requiredContinualGatheringPolicy, "gatherContinually")
        XCTAssertEqual(WebRtcAdapterContract.requiredBundlePolicy, "maxBundle")
        XCTAssertEqual(WebRtcAdapterContract.requiredRtcpMuxPolicy, "require")
        XCTAssertEqual(WebRtcAdapterContract.requiredSdpSemantics, "unifiedPlan")
    }

    // MARK: - VoiceProcessingSettingsValue -> WebRTC audio source constraints

    func testVoiceProcessingConstraintMapping() {
        let defaultConstraints = VoiceProcessingConstraintMapper.audioSourceConstraints(for: .default)
        XCTAssertEqual(defaultConstraints[WebRtcAdapterContract.apmConstraintEchoCancellation], "true")
        XCTAssertEqual(defaultConstraints[WebRtcAdapterContract.apmConstraintAutoGainControl], "true")
        XCTAssertEqual(defaultConstraints[WebRtcAdapterContract.apmConstraintNoiseSuppression], "true")
        XCTAssertEqual(defaultConstraints[WebRtcAdapterContract.apmConstraintHighpassFilter], "true")

        let nsOff = VoiceProcessingSettingsValue(
            echoCancellation: false,
            automaticGainControl: false,
            noiseSuppressionLevel: VoiceProcessingSettingsValue.nsNone
        )
        let offConstraints = VoiceProcessingConstraintMapper.audioSourceConstraints(for: nsOff)
        XCTAssertEqual(offConstraints[WebRtcAdapterContract.apmConstraintEchoCancellation], "false")
        XCTAssertEqual(offConstraints[WebRtcAdapterContract.apmConstraintAutoGainControl], "false")
        XCTAssertEqual(offConstraints[WebRtcAdapterContract.apmConstraintNoiseSuppression], "false")
        // High-pass filter is always true per VoiceParityPolicy.
        XCTAssertEqual(offConstraints[WebRtcAdapterContract.apmConstraintHighpassFilter], "true")

        let offerConstraints = VoiceProcessingConstraintMapper.offerConstraints()
        XCTAssertEqual(offerConstraints["OfferToReceiveAudio"], "true")
        XCTAssertEqual(offerConstraints["OfferToReceiveVideo"], "false")
    }

    // MARK: - TURN cache & at-most-once ICE retry

    func testCoordinatorTurnCacheAndSingleIceRetry() {
        let coordinator = VoiceParityCoordinator()
        let initial = coordinator.beginJoin(spec: .local(parcelLocalId: 4), gridKey: "agni")
        XCTAssertEqual(initial.count, 3)
        XCTAssertFalse(coordinator.startedWithCachedIceServers)

        let turn = [
            VoiceParityPolicy.IceServer(
                urls: ["turn:relay.agni.secondlife.io:3478?transport=udp"],
                username: "u1",
                credential: "c1"
            ),
        ]
        let provAction = coordinator.noteProvisionedIceServers(turn)
        XCTAssertTrue(provAction.cache)
        XCTAssertTrue(provAction.updateBeforeRemote)

        // First ICE failure triggers exactly one retry.
        XCTAssertTrue(coordinator.consumeIceFailureRetryIfAllowed(sessionIsCurrent: true))
        // Second ICE failure does NOT loop.
        XCTAssertFalse(coordinator.consumeIceFailureRetryIfAllowed(sessionIsCurrent: true))

        // Retry join starts with the cached TURN server.
        let retryServers = coordinator.beginJoin(
            spec: .local(parcelLocalId: 4),
            gridKey: "agni",
            isIceRetry: true
        )
        XCTAssertEqual(retryServers, turn)
        XCTAssertTrue(coordinator.startedWithCachedIceServers)
        XCTAssertFalse(coordinator.consumeIceFailureRetryIfAllowed(sessionIsCurrent: true))

        // Disconnect clears cached ICE servers.
        coordinator.onDisconnect()
        XCTAssertTrue(coordinator.cachedProvisionedIceServers.isEmpty)
    }

    // MARK: - Parcel / region auto-rejoin & foreground-only background suspension

    func testCoordinatorAutoRejoinAndBackgroundSuspendResume() {
        let coordinator = VoiceParityCoordinator()
        _ = coordinator.beginJoin(spec: .local(parcelLocalId: 10), gridKey: "agni")
        coordinator.noteConnected(channelUri: "sip:parcel-10")
        XCTAssertTrue(coordinator.spatialJoinDesired)

        // Crossing into a new region leaves spatial voice while preserving intent.
        XCTAssertEqual(coordinator.onRegionEntered(), .leaveSpatialKeepIntent)
        XCTAssertTrue(coordinator.spatialJoinDesired)

        // Parcel refresh while SimulatorFeatures is unknown stashes the parcel.
        let stashed = coordinator.onParcelRefreshed(
            parcelLocalId: 22,
            channelUri: "sip:parcel-22",
            voiceServerType: "webrtc",
            availability: .unknown,
            sessionConnected: false
        )
        XCTAssertEqual(stashed, .ignore)
        XCTAssertEqual(coordinator.pendingParcel?.parcelLocalId, 22)

        // Once availability resolves to WebRTC, the stashed parcel triggers joinLocal.
        let drained = coordinator.onAvailabilityUpdated(.webRtc, sessionConnected: false)
        XCTAssertEqual(drained, .joinLocal(parcelLocalId: 22))

        _ = coordinator.beginJoin(spec: .local(parcelLocalId: 22), gridKey: "agni")
        coordinator.noteConnected(channelUri: "sip:parcel-22")

        // Moving to background suspends active peer connection while keeping spatial rejoin intent.
        XCTAssertTrue(coordinator.onBackgroundSuspend())
        XCTAssertTrue(coordinator.spatialJoinDesired)
        XCTAssertNil(coordinator.activeSpec)

        // Returning to foreground signals automatic spatial rejoin once.
        XCTAssertTrue(coordinator.onForegroundResume())
        XCTAssertFalse(coordinator.onForegroundResume())

        // Explicit user leave clears spatial rejoin intent.
        coordinator.onUserLeave()
        XCTAssertFalse(coordinator.spatialJoinDesired)
    }

    func testCoordinatorGroupAndSpatialBackgroundCallDropAutoRejoin() {
        let coordinator = VoiceParityCoordinator()
        let groupTarget = VoiceParityCoordinator.GroupCallTarget(
            groupId: "11111111-1111-1111-1111-111111111111",
            groupName: "Builders Group"
        )
        _ = coordinator.beginJoin(
            spec: .multiagent,
            gridKey: "agni",
            groupTarget: groupTarget
        )
        coordinator.noteConnected(channelUri: "sip:group-1")
        XCTAssertEqual(coordinator.activeGroupTarget, groupTarget)

        // If an interruption or network drop ends a backgrounded group call,
        // rejoin intent is preserved for foreground recovery.
        let droppedGroup = coordinator.onBackgroundCallDropped()
        XCTAssertEqual(droppedGroup, .group(groupTarget))
        XCTAssertNil(coordinator.activeSpec)
        XCTAssertTrue(coordinator.suspendedForBackground)

        // Returning to foreground consumes the group rejoin target once.
        XCTAssertEqual(coordinator.consumeForegroundRejoinTarget(), .group(groupTarget))
        XCTAssertNil(coordinator.consumeForegroundRejoinTarget())

        // Rejoining group and explicitly leaving clears group rejoin intent.
        _ = coordinator.beginJoin(
            spec: .multiagent,
            gridKey: "agni",
            groupTarget: groupTarget
        )
        coordinator.onUserLeave()
        XCTAssertNil(coordinator.activeGroupTarget)
        XCTAssertNil(coordinator.onBackgroundCallDropped())
        XCTAssertNil(coordinator.consumeForegroundRejoinTarget())

        // Spatial call drop while backgrounded preserves the parcel rejoin target.
        _ = coordinator.beginJoin(spec: .local(parcelLocalId: 42), gridKey: "agni")
        coordinator.noteConnected(channelUri: "sip:parcel-42")
        XCTAssertEqual(coordinator.onBackgroundCallDropped(), .spatial(parcelLocalId: 42))
        XCTAssertEqual(coordinator.consumeForegroundRejoinTarget(), .spatial(parcelLocalId: 42))
        XCTAssertNil(coordinator.consumeForegroundRejoinTarget())

        // Disconnect clears all spatial and group rejoin intent.
        _ = coordinator.beginJoin(
            spec: .multiagent,
            gridKey: "agni",
            groupTarget: groupTarget
        )
        coordinator.onDisconnect()
        XCTAssertNil(coordinator.activeGroupTarget)
        XCTAssertNil(coordinator.pendingBackgroundRejoin)
        XCTAssertFalse(coordinator.spatialJoinDesired)
    }

    func testCoordinatorExplicitSetMutedForCallKit() {
        let coordinator = VoiceParityCoordinator()
        XCTAssertFalse(coordinator.setPushToTalk(true))
        XCTAssertTrue(coordinator.pushToTalkActive)

        XCTAssertTrue(coordinator.setMuted(true))
        XCTAssertTrue(coordinator.microphoneMuted)
        XCTAssertFalse(coordinator.microphoneEnabled)
        XCTAssertFalse(coordinator.pushToTalkActive)

        XCTAssertFalse(coordinator.setMuted(false))
        XCTAssertFalse(coordinator.microphoneMuted)
        XCTAssertTrue(coordinator.microphoneEnabled)
    }

    // MARK: - Reactive mute, listen-only, moderator mute & push-to-talk

    func testCoordinatorMutePushToTalkAndModeratorMute() {
        let coordinator = VoiceParityCoordinator()
        XCTAssertFalse(coordinator.microphoneMuted)
        XCTAssertTrue(coordinator.microphoneEnabled)

        XCTAssertTrue(coordinator.toggleMute())
        XCTAssertTrue(coordinator.microphoneMuted)
        XCTAssertFalse(coordinator.microphoneEnabled)

        // Push-to-talk unmutes while held and mutes on release.
        XCTAssertFalse(coordinator.setPushToTalk(true))
        XCTAssertTrue(coordinator.pushToTalkActive)
        XCTAssertTrue(coordinator.setPushToTalk(false))
        XCTAssertFalse(coordinator.pushToTalkActive)

        // Moderator mute cuts mic; moderator unmute NEVER auto-unmutes locally.
        XCTAssertFalse(coordinator.toggleMute()) // unmuted
        XCTAssertTrue(coordinator.applyModeratorMute(true))
        XCTAssertTrue(coordinator.microphoneMuted)
        XCTAssertTrue(coordinator.applyModeratorMute(false))
        XCTAssertTrue(coordinator.microphoneMuted)

        // Listen-only forces muted == true.
        XCTAssertFalse(coordinator.toggleMute())
        XCTAssertTrue(coordinator.applyListenOnlyMute())
        XCTAssertTrue(coordinator.microphoneMuted)
    }

    func testCoordinatorPushToTalkGuardrails() {
        let coordinator = VoiceParityCoordinator()
        XCTAssertTrue(coordinator.canUsePushToTalk)

        // Pressing PTT unmutes; releasing mutes.
        XCTAssertFalse(coordinator.setPushToTalk(true))
        XCTAssertTrue(coordinator.pushToTalkActive)
        XCTAssertFalse(coordinator.microphoneMuted)
        XCTAssertTrue(coordinator.setPushToTalk(false))
        XCTAssertFalse(coordinator.pushToTalkActive)
        XCTAssertTrue(coordinator.microphoneMuted)

        // Listen-only blocks PTT and toggleMute from unmuting.
        XCTAssertTrue(coordinator.applyListenOnlyMute())
        XCTAssertFalse(coordinator.canUsePushToTalk)
        XCTAssertTrue(coordinator.setPushToTalk(true))
        XCTAssertFalse(coordinator.pushToTalkActive)
        XCTAssertTrue(coordinator.microphoneMuted)
        XCTAssertTrue(coordinator.toggleMute())
        XCTAssertTrue(coordinator.microphoneMuted)

        // Clearing listen-only restores PTT eligibility without auto-unmuting.
        XCTAssertTrue(coordinator.setListenOnly(false))
        XCTAssertTrue(coordinator.canUsePushToTalk)
        XCTAssertTrue(coordinator.microphoneMuted)

        // Moderator mute cuts active PTT and blocks re-engaging PTT.
        XCTAssertFalse(coordinator.setPushToTalk(true))
        XCTAssertTrue(coordinator.pushToTalkActive)
        XCTAssertTrue(coordinator.applyModeratorMute(true))
        XCTAssertFalse(coordinator.pushToTalkActive)
        XCTAssertTrue(coordinator.microphoneMuted)
        XCTAssertFalse(coordinator.canUsePushToTalk)
        XCTAssertTrue(coordinator.setPushToTalk(true))
        XCTAssertFalse(coordinator.pushToTalkActive)
        XCTAssertTrue(coordinator.microphoneMuted)

        // Moderator unmute never auto-unmutes locally, but permits explicit user action.
        XCTAssertTrue(coordinator.applyModeratorMute(false))
        XCTAssertTrue(coordinator.microphoneMuted)
        XCTAssertTrue(coordinator.canUsePushToTalk)
        XCTAssertFalse(coordinator.setPushToTalk(true))
        XCTAssertTrue(coordinator.pushToTalkActive)

        // Audio interruption resets PTT and keeps mic muted even after interruption ends.
        XCTAssertTrue(coordinator.onAudioInterruption(true))
        XCTAssertFalse(coordinator.pushToTalkActive)
        XCTAssertTrue(coordinator.microphoneMuted)
        XCTAssertTrue(coordinator.onAudioInterruption(false))
        XCTAssertFalse(coordinator.pushToTalkActive)
        XCTAssertTrue(coordinator.microphoneMuted)

        // Background suspension resets PTT and mutes the microphone.
        XCTAssertFalse(coordinator.setPushToTalk(true))
        XCTAssertTrue(coordinator.pushToTalkActive)
        _ = coordinator.onBackgroundSuspend()
        XCTAssertFalse(coordinator.pushToTalkActive)
        XCTAssertTrue(coordinator.microphoneMuted)
    }

    // MARK: - 10 Hz spatial pose deduplication

    func testCoordinatorSpatialFrameDeduplication() {
        let coordinator = VoiceParityCoordinator()
        let pos = VoiceParityPolicy.Vec3(x: 128, y: 128, z: 24)
        let first = coordinator.nextSpatialFrame(
            regionHandle: 0,
            avatarPos: pos,
            regionPos: pos,
            bodyYawRadians: 0,
            earsAtCamera: false,
            cameraEye: nil,
            cameraForward: nil
        )
        XCTAssertNotNil(first)

        // Identical pose is deduplicated and not resent.
        let duplicate = coordinator.nextSpatialFrame(
            regionHandle: 0,
            avatarPos: pos,
            regionPos: pos,
            bodyYawRadians: 0,
            earsAtCamera: false,
            cameraEye: nil,
            cameraForward: nil
        )
        XCTAssertNil(duplicate)

        // Moving avatar emits a fresh spatial frame.
        let moved = coordinator.nextSpatialFrame(
            regionHandle: 0,
            avatarPos: VoiceParityPolicy.Vec3(x: 129, y: 128, z: 24),
            regionPos: pos,
            bodyYawRadians: 0,
            earsAtCamera: false,
            cameraEye: nil,
            cameraForward: nil
        )
        XCTAssertNotNil(moved)
    }
}

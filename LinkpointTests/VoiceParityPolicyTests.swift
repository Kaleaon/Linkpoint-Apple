// Mirror cycle 419 iOS leg (STAGED) — XCTest mirror of the
// Android PR62 facb66d0 voice-parity contract. Apple proof
// pending: no Xcode in this sandbox; these run at landing.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class VoiceParityPolicyTests: XCTestCase {
    typealias P = VoiceParityPolicy

    func testSpatialEncodingMatchesAndroidVectors() {
        let handle = (Int64(256_000) << 32) | Int64(512_000)
        XCTAssertEqual(
            P.GlobalPos.fromRegionHandle(handle, localX: 128.5, localY: 64.25, localZ: 22.0),
            P.GlobalPos(x: 25_612_850, y: 51_206_425, z: 2_200)
        )
        XCTAssertEqual(P.Heading.fromYaw(0), P.Heading(x: 0, y: 0, z: 0, w: 100))
        XCTAssertEqual(
            P.Heading.fromYaw(Float.pi / 2), P.Heading(x: 0, y: 0, z: 71, w: 71)
        )
        XCTAssertEqual(P.Heading.fromForward(1, 0, 0), .identity)
        XCTAssertEqual(P.Heading.fromForward(0, 0, 0), .identity)
        XCTAssertEqual(P.spatialTickMs, 100)
    }

    func testListenerSelectionAndDedupe() {
        let avatar = P.Vec3(x: 10, y: 20, z: 30)
        let cam = P.spatialFrame(
            regionHandle: 0, avatarPos: avatar, regionPos: nil,
            bodyYawRadians: 0, earsAtCamera: true,
            cameraEye: P.Vec3(x: 1, y: 2, z: 3),
            cameraForward: P.Vec3(x: 1, y: 0, z: 0)
        )
        XCTAssertEqual(cam?.listenerPos, P.GlobalPos(x: 100, y: 200, z: 300))
        let selfListener = P.spatialFrame(
            regionHandle: 0, avatarPos: avatar, regionPos: nil,
            bodyYawRadians: 0, earsAtCamera: false,
            cameraEye: P.Vec3(x: 1, y: 2, z: 3),
            cameraForward: P.Vec3(x: 1, y: 0, z: 0)
        )
        XCTAssertEqual(selfListener?.listenerPos, selfListener?.speakerPos)
        XCTAssertNil(P.spatialFrame(
            regionHandle: 0, avatarPos: nil, regionPos: nil,
            bodyYawRadians: 0, earsAtCamera: false,
            cameraEye: nil, cameraForward: nil
        ))
        XCTAssertFalse(P.shouldSendSpatial(previous: cam, next: cam!))
        XCTAssertTrue(P.shouldSendSpatial(previous: cam, next: selfListener!))
    }

    func testTurnCacheAndRetryOnce() {
        let turn = [P.IceServer(
            urls: ["turn:relay.secondlife.io:3478?transport=udp"],
            username: "turn-user", credential: "turn-pass"
        )]
        let stun = [P.IceServer(urls: ["stun:server.example:3478"], username: nil, credential: nil)]
        XCTAssertEqual(P.initialIceServers(cached: [], gridDefaults: stun), stun)
        XCTAssertEqual(P.initialIceServers(cached: turn, gridDefaults: stun), turn)
        XCTAssertTrue(P.provisionedIceAction(servers: turn).cache)
        XCTAssertTrue(P.provisionedIceAction(servers: turn).updateBeforeRemote)
        XCTAssertFalse(P.provisionedIceAction(servers: []).cache)
        XCTAssertEqual(turn[0].builderUsername, "turn-user")
        XCTAssertNil(P.IceServer(urls: [], username: "", credential: "").builderUsername)
        XCTAssertTrue(P.shouldRetryIce(
            isIceRetry: false, startedWithCachedIceServers: false,
            cachedNow: turn, sessionIsCurrent: true, retryAlreadyTriggered: false
        ))
        XCTAssertFalse(P.shouldRetryIce(
            isIceRetry: true, startedWithCachedIceServers: false,
            cachedNow: turn, sessionIsCurrent: true, retryAlreadyTriggered: false
        ))
        XCTAssertFalse(P.shouldRetryIce(
            isIceRetry: false, startedWithCachedIceServers: true,
            cachedNow: turn, sessionIsCurrent: true, retryAlreadyTriggered: false
        ))
        XCTAssertFalse(P.shouldUpdateIceServers(peerClosed: true, servers: turn))
        XCTAssertFalse(P.shouldUpdateIceServers(peerClosed: false, servers: []))
        XCTAssertEqual(P.RtcConfig.continualGatheringPolicy, "gatherContinually")
    }

    func testAutoRejoinDecisions() {
        XCTAssertEqual(P.regionEntryAction(activeSpec: .multiagent), .preserveMultiagent)
        XCTAssertEqual(
            P.regionEntryAction(activeSpec: .local(parcelLocalId: 10)),
            .leaveSpatialKeepIntent
        )
        XCTAssertEqual(
            P.parcelRefreshAction(
                activeSpec: nil, spatialJoinDesired: true, availability: .unknown
            ),
            .stashPendingUntilFeatures
        )
        XCTAssertEqual(
            P.parcelRefreshAction(
                activeSpec: .multiagent, spatialJoinDesired: true, availability: .webRtc
            ),
            .infoOnly
        )
        XCTAssertEqual(
            P.applyParcelAction(
                generationCurrent: true, spatialJoinDesired: true,
                activeSpec: .local(parcelLocalId: 1), channelUri: "sip:parcel-1",
                voiceServerType: "webrtc", parcelLocalId: 1,
                sessionConnected: true, activeChannelUri: "sip:parcel-1"
            ),
            .alreadyOnChannel
        )
        XCTAssertEqual(
            P.applyParcelAction(
                generationCurrent: true, spatialJoinDesired: true,
                activeSpec: .local(parcelLocalId: 2), channelUri: "",
                voiceServerType: "webrtc", parcelLocalId: 3,
                sessionConnected: true, activeChannelUri: "sip:parcel-2"
            ),
            .leaveLocalKeepIntent
        )
        XCTAssertEqual(
            P.applyParcelAction(
                generationCurrent: true, spatialJoinDesired: true,
                activeSpec: nil, channelUri: "sip:parcel-4",
                voiceServerType: "", parcelLocalId: 0,
                sessionConnected: false, activeChannelUri: nil
            ),
            .joinLocal(parcelLocalId: nil)
        )
        XCTAssertTrue(P.userLeave.clearsSpatialIntent)
        XCTAssertFalse(P.internalLeave.clearsSpatialIntent)
        XCTAssertTrue(P.disconnect.clearsCachedIceServers)
    }

    func testReactiveMute() {
        XCTAssertFalse(P.initialMicrophoneMuted)
        XCTAssertTrue(P.toggledMute(current: false))
        XCTAssertFalse(P.microphoneEnabled(muted: true))
        XCTAssertTrue(P.muteAfterModeratorEvent(current: false, moderatorMuted: true))
        // Moderator unmute never unmutes locally.
        XCTAssertTrue(P.muteAfterModeratorEvent(current: true, moderatorMuted: false))
        XCTAssertFalse(P.muteAfterModeratorEvent(current: false, moderatorMuted: false))
    }

    func testProcessingTrackSwap() {
        let proc = P.Processing(
            echoCancellation: true, automaticGainControl: false, noiseSuppressionLevel: 0
        )
        XCTAssertFalse(proc.noiseSuppressionOn)
        XCTAssertTrue(proc.highpassFilter)
        XCTAssertEqual(
            P.trackSwapAction(peerClosed: false, hasSender: false, swapSucceeded: true),
            .noOpClosedOrListenOnly
        )
        XCTAssertEqual(
            P.trackSwapAction(peerClosed: false, hasSender: true, swapSucceeded: true),
            .swapDisposeOld
        )
        XCTAssertEqual(
            P.trackSwapAction(peerClosed: false, hasSender: true, swapSucceeded: false),
            .keepOldDisposeNew
        )
        XCTAssertEqual(P.audioTrackId, "ARDAMSa0")
        XCTAssertEqual(P.audioStreamId, "ARDAMS")
    }

    // Mirror cycle 847: mic recorder typed failures
    // (Android 6049d9a1). Raw platform errors never surface.
    func testMicTypedFailuresPassThrough() {
        XCTAssertEqual(
            MicRecorderFailurePolicy.captureDisplayMessage(
                for: MicRecorderLocalizedError.readFailed(code: -3, message: "read -3"),
                unavailableMessage: "unavailable"
            ),
            "read -3"
        )
        XCTAssertEqual(
            MicRecorderFailurePolicy.captureDisplayMessage(
                for: MicRecorderLocalizedError.emptyCapture(message: "empty"),
                unavailableMessage: "unavailable"
            ),
            "empty"
        )
        XCTAssertEqual(
            MicRecorderFailurePolicy.playbackDisplayMessage(
                for: MicRecorderLocalizedError.playbackFailed(message: "playback"),
                playbackFailedMessage: "failed"
            ),
            "playback"
        )
    }

    func testMicRawFailuresBecomeGeneric() {
        let raw = NSError(
            domain: "AVFoundationErrorDomain", code: -50,
            userInfo: [NSLocalizedDescriptionKey: "raw platform english"]
        )
        XCTAssertEqual(
            MicRecorderFailurePolicy.captureDisplayMessage(
                for: raw, unavailableMessage: "unavailable"
            ),
            "unavailable"
        )
        XCTAssertEqual(
            MicRecorderFailurePolicy.playbackDisplayMessage(
                for: raw, playbackFailedMessage: "failed"
            ),
            "failed"
        )
    }

    func testMicEncodeAlwaysGenericAndCancellationSilent() {
        XCTAssertEqual(
            MicRecorderFailurePolicy.encodeDisplayMessage(
                for: MicRecorderLocalizedError.localized(reason: "typed"),
                encodeFailedMessage: "encode failed"
            ),
            "encode failed"
        )
        XCTAssertNil(MicRecorderFailurePolicy.captureDisplayMessage(
            for: CancellationError(), unavailableMessage: "unavailable"
        ))
        XCTAssertNil(MicRecorderFailurePolicy.playbackDisplayMessage(
            for: CancellationError(), playbackFailedMessage: "failed"
        ))
        XCTAssertNil(MicRecorderFailurePolicy.encodeDisplayMessage(
            for: CancellationError(), encodeFailedMessage: "encode failed"
        ))
        XCTAssertNil(MicRecorderFailurePolicy.captureDisplayMessage(
            for: nil, unavailableMessage: "unavailable"
        ))
    }

    func testMicBlankTypedReasonFallsBack() {
        XCTAssertEqual(
            MicRecorderFailurePolicy.captureDisplayMessage(
                for: MicRecorderLocalizedError.localized(reason: "  "),
                unavailableMessage: "unavailable"
            ),
            "unavailable"
        )
    }
}

final class MicRecorderShellPolicyTests: XCTestCase {
    private typealias P = MicRecorderShellPolicy

    func testPermissionPaths() {
        XCTAssertEqual(P.reduce(P.State(), .startTapped(permissionGranted: nil)).phase,
                       .requestingPermission)
        XCTAssertEqual(P.reduce(P.State(phase: .requestingPermission),
                                .permissionResolved(granted: false)).phase,
                       .failed(.permissionDenied))
        XCTAssertEqual(P.reduce(P.State(), .startTapped(permissionGranted: false)).phase,
                       .failed(.permissionDenied))
    }

    func testEmptyAndValidStop() {
        XCTAssertEqual(P.reduce(P.State(phase: .recording, capturedSeconds: 0.2),
                                .stopTapped).phase, .failed(.emptyCapture))
        XCTAssertEqual(P.reduce(P.State(phase: .recording, capturedSeconds: 3),
                                .stopTapped).phase, .reviewing)
    }

    func testInterruptionAndBackgroundFinalize() {
        let rec = P.State(phase: .recording, capturedSeconds: 5)
        XCTAssertEqual(P.reduce(rec, .interruptionBegan).phase, .pausedInterrupted)
        XCTAssertEqual(P.reduce(rec, .enteredBackground).phase, .reviewing)
        let paused = P.State(phase: .pausedInterrupted, capturedSeconds: 5)
        XCTAssertEqual(P.reduce(paused, .interruptionEnded(shouldResume: false)).phase,
                       .reviewing)
        XCTAssertEqual(P.reduce(paused, .interruptionEnded(shouldResume: true)).phase,
                       .recording)
    }

    func testCapAndUpload() {
        let near = P.State(phase: .recording, capturedSeconds: 29)
        let capped = P.reduce(near, .tick(seconds: 10))
        XCTAssertEqual(capped.phase, .reviewing)
        XCTAssertEqual(capped.capturedSeconds, P.maximumCaptureSeconds)
        let review = P.State(phase: .reviewing, capturedSeconds: 5)
        XCTAssertEqual(P.reduce(review, .uploadTapped).phase, .uploading)
        XCTAssertEqual(P.reduce(P.State(phase: .uploading, capturedSeconds: 5),
                                .uploadFinished(success: false)).phase,
                       .failed(.uploadFailed))
    }

    func testCancelResetsAndStrayEventsIgnored() {
        XCTAssertEqual(P.reduce(P.State(phase: .recording, capturedSeconds: 9),
                                .cancelTapped), P.State())
        XCTAssertEqual(P.reduce(P.State(), .uploadTapped).phase, .idle)
    }
}

final class MicRecorderLabelsTests: XCTestCase {
    func testEnglishDefaultsAndCapParity() {
        let labels = MicRecorderLabels.english
        XCTAssertEqual(labels.dialogTitle, "Record Sound Clip")
        XCTAssertEqual(labels.elapsed, "%1$.1fs / 30.0s")
        XCTAssertEqual(labels.elapsedText(capturedSeconds: 3),
                       "3.0s / 30.0s")
        XCTAssertEqual(labels.countdownText(remainingSeconds: 2.5),
                       "-2.5s")
        XCTAssertEqual(labels.readFailedText(code: 7),
                       "Microphone read failed (error 7).")
        // Android hint/elapsed state a 30s SL/OpenSim maximum.
        XCTAssertEqual(
            MicRecorderShellPolicy.maximumCaptureSeconds, 30
        )
    }

    func testResolveDegradesPerField() {
        let labels = MicRecorderLabels.resolve { key in
            switch key.rawValue {
            case "upload_mic_dialog_title":
                return "Soundclip aufnehmen"
            case "upload_mic_elapsed":
                return "%1$@ / 30.0s"
            case "upload_mic_read_failed":
                return "Mikrofon-Lesefehler (Fehler %1$lld)."
            default:
                return key.rawValue
            }
        }
        XCTAssertEqual(labels.dialogTitle, "Soundclip aufnehmen")
        XCTAssertEqual(labels.elapsed, "%1$.1fs / 30.0s")
        XCTAssertEqual(labels.readFailedText(code: 3),
                       "Mikrofon-Lesefehler (Fehler 3).")
        XCTAssertEqual(labels.start, "Start Recording")
        XCTAssertEqual(labels.stop, "Stop")
    }
}

final class MicRecorderSheetWiringTests: XCTestCase {
    func testRawFailuresResolveToLocalizedGenericLabels() {
        let labels = MicRecorderLabels.english
        let raw = NSError(domain: "AVAudioEngine", code: -1)
        XCTAssertEqual(
            MicRecorderFailurePolicy.captureDisplayMessage(
                for: raw, unavailableMessage: labels.unavailable
            ),
            labels.unavailable
        )
        XCTAssertEqual(
            MicRecorderFailurePolicy.playbackDisplayMessage(
                for: raw,
                playbackFailedMessage: labels.playbackFailed
            ),
            labels.playbackFailed
        )
    }

    func testEmptyCaptureFloorAndRetakeLabel() {
        XCTAssertEqual(
            MicRecorderShellPolicy.minimumCaptureSeconds, 0.5
        )
        XCTAssertFalse(
            MicRecorderLabels.english.emptyCapture.isEmpty
        )
        XCTAssertEqual(MicRecorderLabels.english.retake, "Retake")
        XCTAssertEqual(
            MicRecorderLabels.english.countdownText(
                remainingSeconds: 12.34
            ),
            "-12.3s"
        )
    }
}

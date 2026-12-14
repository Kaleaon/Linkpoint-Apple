import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CameraXrAndVoiceTests: XCTestCase {
    // MARK: - Camera Presets & LEAP Dispatch (U-61)

    func testCameraPresetsBuiltInsSerializationAndLeapDispatch() {
        XCTAssertEqual(CameraPresetValue.builtIns.count, 6)
        let settings = CameraPresetSettingsValue.default
        XCTAssertEqual(settings.activeName, "Rear View")

        let custom = CameraPresetValue(
            name: "Cinema Wide",
            cameraOffset: CameraVec3(x: -4.0, y: 0.5, z: 1.2),
            focusOffset: CameraVec3(x: 1.0, y: 0.0, z: 1.0),
            fovRadians: 1.1,
            offsetScale: 1.0,
            zoomFraction: 0.85
        )
        let updated = settings.withCustom(custom)
        let serialized = updated.serialize()
        let parsed = CameraPresetSettingsValue.parse(serialized)
        XCTAssertEqual(parsed.presetByName("Cinema Wide")?.name, "Cinema Wide")

        let state = updated.resolve(avatarPosition: CameraVec3(x: 128, y: 128, z: 25), avatarRotation: .identity)
        let reply = LeapCameraReply.dispatch(api: "LLAgent", op: "getCamera", state: state)
        XCTAssertNotNil(reply)
        XCTAssertEqual(reply?.position.count, 3)
        XCTAssertNil(LeapCameraReply.dispatch(api: "OtherAPI", op: "getCamera", state: state))
    }

    // MARK: - Director Sampler & Persistence (U-66)

    func testDirectorTrackSamplingAndPersistenceRejectsNumericBooleans() throws {
        let kf0 = DirectorKeyframeValue(
            id: "kf-0",
            timeSeconds: 0.0,
            position: CameraVec3(x: 100, y: 100, z: 30),
            rotation: .identity,
            durationSeconds: 4.0
        )
        let kf1 = DirectorKeyframeValue(
            id: "kf-1",
            timeSeconds: 4.0,
            position: CameraVec3(x: 120, y: 100, z: 30),
            rotation: .identity,
            durationSeconds: 4.0
        )
        let track = DirectorTrackValue(
            name: "Flyover",
            keyframes: [kf0, kf1],
            evenSpeed: true,
            smoothStartEnd: false
        )
        XCTAssertTrue(track.isValid())

        let mid = DirectorSampler.sampleAt(track: track, timeSeconds: 2.0)
        XCTAssertNotNil(mid)
        XCTAssertEqual(mid!.position.x, 110.0, accuracy: 1e-4)

        let json = try XCTUnwrap(DirectorPersistence.saveTrackJSON(track))
        let roundTrip = try XCTUnwrap(DirectorPersistence.loadTrackJSON(json))
        XCTAssertEqual(roundTrip.name, "Flyover")
        XCTAssertTrue(roundTrip.evenSpeed)
        XCTAssertEqual(roundTrip.keyframes.count, 2)

        // Verify JSON boolean vs number discrimination:
        // numeric `1` for `even_speed` must NOT parse as `true`, and boolean `true`
        // for a numeric coordinate must reject the keyframe rather than coerce to 1.0.
        let numericBoolJson = """
        {
          "format": "linkpoint-director",
          "version": 1,
          "name": "StrictTypes",
          "even_speed": 1,
          "keyframes": [
            { "id": "a", "time": 0.0, "position": [10, 20, 30], "rotation": [0, 0, 0, 1], "duration": 2.0 },
            { "id": "b", "time": 2.0, "position": [20, 20, 30], "rotation": [0, 0, 0, 1], "duration": 2.0 }
          ]
        }
        """
        let strictParsed = try XCTUnwrap(DirectorPersistence.loadTrackJSON(numericBoolJson))
        XCTAssertFalse(strictParsed.evenSpeed)

        let booleanCoordJson = """
        {
          "format": "linkpoint-director",
          "version": 1,
          "name": "BadCoords",
          "keyframes": [
            { "id": "a", "time": 0.0, "position": [true, 20, 30], "rotation": [0, 0, 0, 1], "duration": 2.0 },
            { "id": "b", "time": 2.0, "position": [20, 20, 30], "rotation": [0, 0, 0, 1], "duration": 2.0 }
          ]
        }
        """
        XCTAssertNil(DirectorPersistence.loadTrackJSON(booleanCoordJson))
    }

    // MARK: - XR Camera Rig & Session Controller (U-33 / Cycle 71–73)

    func testXrCameraRigNormalizesScaledQuaternionsAndProjectsStereoEyes() {
        // Cycle 73 T12: scaled 90-deg yaw quaternion (0, 0, 2s, 2s) must normalize first and rotate +X -> +Y.
        let s = 0.5.squareRoot()
        let scaledYaw = [0.0, 0.0, 2.0 * s, 2.0 * s]
        let rotated = XrCameraRig.rotateVector(scaledYaw, [1.0, 0.0, 0.0])
        XCTAssertEqual(rotated[0], 0.0, accuracy: 1e-9)
        XCTAssertEqual(rotated[1], 1.0, accuracy: 1e-9)
        XCTAssertEqual(rotated[2], 0.0, accuracy: 1e-9)

        let unitLeft = XrCameraRig.eyeView(
            headPosition: [128.0, 128.0, 25.0],
            headOrientation: [0.0, 0.0, s, s],
            eye: .left
        )
        let scaledLeft = XrCameraRig.eyeView(
            headPosition: [128.0, 128.0, 25.0],
            headOrientation: scaledYaw,
            eye: .left
        )
        for i in 0 ..< 3 {
            XCTAssertEqual(unitLeft.eye[i], scaledLeft.eye[i], accuracy: 1e-9)
            XCTAssertEqual(unitLeft.target[i], scaledLeft.target[i], accuracy: 1e-9)
            XCTAssertEqual(unitLeft.up[i], scaledLeft.up[i], accuracy: 1e-9)
        }
    }

    func testXrCameraRigStereoEyeHandednessAndZeroIPD() {
        let head = [128.0, 128.0, 25.0]
        let ipd = 0.064
        let halfIpd = ipd / 2.0

        // Identity orientation (+X forward, +Z up): forward x up = -Y (right),
        // so left eye is at +Y and right eye is at -Y.
        let identity = [0.0, 0.0, 0.0, 1.0]
        let idLeft = XrCameraRig.eyeView(headPosition: head, headOrientation: identity, eye: .left, ipdMeters: ipd)
        let idRight = XrCameraRig.eyeView(headPosition: head, headOrientation: identity, eye: .right, ipdMeters: ipd)
        XCTAssertEqual(idLeft.eye[0], head[0], accuracy: 1e-9)
        XCTAssertEqual(idLeft.eye[1], head[1] + halfIpd, accuracy: 1e-9)
        XCTAssertEqual(idLeft.eye[2], head[2], accuracy: 1e-9)
        XCTAssertEqual(idRight.eye[0], head[0], accuracy: 1e-9)
        XCTAssertEqual(idRight.eye[1], head[1] - halfIpd, accuracy: 1e-9)
        XCTAssertEqual(idRight.eye[2], head[2], accuracy: 1e-9)

        // +90 degree yaw (+Y forward, +Z up): forward x up = +X (right),
        // so left eye is at -X and right eye is at +X.
        let s = 0.5.squareRoot()
        let yaw90 = [0.0, 0.0, s, s]
        let yawLeft = XrCameraRig.eyeView(headPosition: head, headOrientation: yaw90, eye: .left, ipdMeters: ipd)
        let yawRight = XrCameraRig.eyeView(headPosition: head, headOrientation: yaw90, eye: .right, ipdMeters: ipd)
        XCTAssertEqual(yawLeft.eye[0], head[0] - halfIpd, accuracy: 1e-9)
        XCTAssertEqual(yawLeft.eye[1], head[1], accuracy: 1e-9)
        XCTAssertEqual(yawLeft.eye[2], head[2], accuracy: 1e-9)
        XCTAssertEqual(yawRight.eye[0], head[0] + halfIpd, accuracy: 1e-9)
        XCTAssertEqual(yawRight.eye[1], head[1], accuracy: 1e-9)
        XCTAssertEqual(yawRight.eye[2], head[2], accuracy: 1e-9)

        // Zero IPD returns identical left and right eye positions at headPosition.
        let zeroLeft = XrCameraRig.eyeView(headPosition: head, headOrientation: identity, eye: .left, ipdMeters: 0.0)
        let zeroRight = XrCameraRig.eyeView(headPosition: head, headOrientation: identity, eye: .right, ipdMeters: 0.0)
        for i in 0 ..< 3 {
            XCTAssertEqual(zeroLeft.eye[i], head[i], accuracy: 1e-9)
            XCTAssertEqual(zeroRight.eye[i], head[i], accuracy: 1e-9)
        }
        XCTAssertEqual(zeroLeft, zeroRight)
    }

    func testXrSessionControllerLifecycleTransitions() {
        let absentController = XrSessionController(probe: NoRuntimeXrProbe())
        XCTAssertEqual(absentController.state, .idle)
        absentController.probeRuntime()
        XCTAssertEqual(absentController.state, .noRuntime)
        absentController.reset()
        XCTAssertEqual(absentController.state, .idle)

        struct StubPresentProbe: XrRuntimeProbe {
            func probe() -> XrProbeResult { .present(runtimeName: "VisionOS Mock Runtime") }
        }
        let controller = XrSessionController(probe: StubPresentProbe())
        controller.probeRuntime()
        XCTAssertEqual(controller.state, .ready)
        XCTAssertEqual(controller.runtimeName, "VisionOS Mock Runtime")
        controller.beginSession()
        XCTAssertEqual(controller.state, .sessionRunning)
        controller.endSession()
        XCTAssertEqual(controller.state, .sessionStopped)
        controller.reset()
        XCTAssertEqual(controller.state, .idle)
        XCTAssertNil(controller.runtimeName)
    }

    // MARK: - Voice APM, Moderation & WebRTC Contracts (U-32 / U-62)

    func testVoiceApmConfigModerationAndWebRtcContracts() {
        let defaultApm = VoiceApmConfig.fromSettings(.default)
        XCTAssertTrue(defaultApm.echoCancellerEnabled)
        XCTAssertTrue(defaultApm.gainController2Enabled)
        XCTAssertTrue(defaultApm.noiseSuppressionEnabled)
        XCTAssertEqual(defaultApm.noiseSuppressionLevel, .veryHigh)
        XCTAssertEqual(defaultApm.sampleRateHz, 48_000)
        XCTAssertEqual(defaultApm.channels, 2)

        let disabledNs = VoiceProcessingSettingsValue(
            echoCancellation: false,
            automaticGainControl: false,
            noiseSuppressionLevel: 0
        )
        let disabledApm = VoiceApmConfig.fromSettings(disabledNs)
        XCTAssertFalse(disabledApm.echoCancellerEnabled)
        XCTAssertFalse(disabledApm.noiseSuppressionEnabled)
        XCTAssertNil(disabledApm.noiseSuppressionLevel)

        XCTAssertEqual(WebRtcAdapterContract.requiredBundlePolicy, VoiceEngineContract.requiredBundlePolicy)
        XCTAssertEqual(WebRtcAdapterContract.dataChannelLabel, "SLData")
        XCTAssertEqual(WebRtcAdapterContract.creationOrder, ["createDataChannel", "addMicrophoneTrack", "createOffer"])

        XCTAssertEqual(
            TrustRankValue.forAvatar(ageDays: 400, isFriend: true, sharedGroupCount: 0, locallyBlockedOrMuted: false),
            .trustedUser
        )
        XCTAssertEqual(
            TrustRankValue.forAvatar(ageDays: 400, isFriend: true, sharedGroupCount: 2, locallyBlockedOrMuted: true),
            .nuisance
        )

        XCTAssertFalse(VoiceCallState.idle.isActive)
        XCTAssertTrue(VoiceCallState.connecting.isActive)
        XCTAssertTrue(VoiceCallState.connected.isActive)
        XCTAssertTrue(VoiceCallState.closing.isActive)
        XCTAssertFalse(VoiceCallState.closed.isActive)
        XCTAssertFalse(VoiceCallState.failed("timeout").isActive)
        XCTAssertEqual(VoiceCallState.connected.statusText, "Voice call: connected")
        XCTAssertEqual(VoiceCallState.failed("timeout").statusText, "Voice call failed: timeout")
    }

    // MARK: - Multiplatform Bridge & visionOS XR Pose Seam

    @MainActor
    func testPlatformBridgeIdentityAndDisplayScale() {
        #if os(visionOS)
            XCTAssertEqual(PlatformBridge.platformName, "visionOS")
        #elseif os(iOS)
            XCTAssertEqual(PlatformBridge.platformName, "iOS")
        #elseif os(macOS)
            XCTAssertEqual(PlatformBridge.platformName, "macOS")
        #endif
        XCTAssertGreaterThan(PlatformBridge.displayScale, 0.0)
        XCTAssertFalse(PlatformBridge.platformVersionString.isEmpty)
    }

    func testXrRuntimeProbeFactoryAndHeadPoseConversion() throws {
        let probe = XrRuntimeProbeFactory.makeDefault()
        #if os(visionOS)
            if case .present(let name) = try probe.probe() {
                XCTAssertFalse(name.isEmpty)
            } else {
                XCTFail("Expected VisionOsXrRuntimeProbe to report present on visionOS")
            }
        #else
            if case .absent = try probe.probe() {} else {
                XCTFail("expected .absent probe result")
            }
        #endif

        // Identity 4x4 column-major transform in ARKit Y-up space (-Z forward, +Y up)
        // maps to SL Z-up (+X forward, +Z up) at origin.
        let identityColumns: [[Double]] = [
            [1, 0, 0, 0],
            [0, 1, 0, 0],
            [0, 0, 1, 0],
            [1.0, 2.0, -3.0, 1.0],
        ]
        let pose = XrCameraRig.headPoseFromYUpTransform(identityColumns)
        // Position mapping: xSL = -zYUp = 3.0, ySL = -xYUp = -1.0, zSL = yYUp = 2.0
        XCTAssertEqual(pose.position[0], 3.0, accuracy: 1e-9)
        XCTAssertEqual(pose.position[1], -1.0, accuracy: 1e-9)
        XCTAssertEqual(pose.position[2], 2.0, accuracy: 1e-9)
        let qLen = (pose.orientation[0] * pose.orientation[0]
            + pose.orientation[1] * pose.orientation[1]
            + pose.orientation[2] * pose.orientation[2]
            + pose.orientation[3] * pose.orientation[3]).squareRoot()
        XCTAssertEqual(qLen, 1.0, accuracy: 1e-9)

        struct StubPresentProbe: XrRuntimeProbe {
            func probe() -> XrProbeResult { .present(runtimeName: "visionOS Test Runtime") }
        }
        let controller = XrSessionController(probe: StubPresentProbe())
        controller.probeRuntime()
        controller.beginSession()
        var callbackCount = 0
        controller.onHeadPoseUpdated = { _, _ in callbackCount += 1 }
        controller.updateHeadPose(position: pose.position, orientation: pose.orientation)
        XCTAssertEqual(callbackCount, 1)
        XCTAssertEqual(controller.latestHeadPosition, pose.position)
        let eyes = controller.currentEyeViews(ipdMeters: 0.064)
        XCTAssertNotEqual(eyes.left.eye, eyes.right.eye)
        controller.endSession()
    }
}

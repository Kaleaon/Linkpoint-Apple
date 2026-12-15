STATUS 200
import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class PolicyWiringIntegrationTests: XCTestCase {
    func testFilamentWorldPipelineSkipsBlacklistedObjectsAndDescendants() {
        let store = SceneStore()
        let pipeline = FilamentWorldPipeline(sceneStore: store)
        let blacklist = AssetBlacklistStore()

        let selfAvatarId = UUID()
        let otherAvatarId = UUID()
        let rootPrimId = UUID()
        let childPrimId = UUID()

        store.upsertBatch([
            SceneCullObject(
                localId: 1,
                fullId: selfAvatarId,
                isAvatar: true,
                parentId: nil,
                attachmentPoint: nil,
                isHud: false,
                position: SIMD3<Float>(128, 128, 22),
                rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
                scale: SIMD3<Float>(0.5, 0.5, 1.8),
                sculptKind: .prim
            ),
            SceneCullObject(
                localId: 2,
                fullId: otherAvatarId,
                isAvatar: true,
                parentId: nil,
                attachmentPoint: nil,
                isHud: false,
                position: SIMD3<Float>(130, 128, 22),
                rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
                scale: SIMD3<Float>(0.5, 0.5, 1.8),
                sculptKind: .prim
            ),
            SceneCullObject(
                localId: 10,
                fullId: rootPrimId,
                isAvatar: false,
                parentId: nil,
                attachmentPoint: nil,
                isHud: false,
                position: SIMD3<Float>(132, 128, 22),
                rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
                scale: SIMD3<Float>(1, 1, 1),
                sculptKind: .prim
            ),
            SceneCullObject(
                localId: 11,
                fullId: childPrimId,
                isAvatar: false,
                parentId: 10,
                attachmentPoint: nil,
                isHud: false,
                position: SIMD3<Float>(132, 129, 22),
                rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
                scale: SIMD3<Float>(0.5, 0.5, 0.5),
                sculptKind: .prim
            ),
        ])

        // Self-avatar guard must reject selfAvatarId.
        XCTAssertFalse(blacklist.addTemporary(
            AssetBlacklistEntry(
                id: selfAvatarId,
                name: "Self",
                type: .avatar,
                regionName: "Sandbox",
                timestampMs: 1_000
            ),
            selfAvatarId: selfAvatarId
        ))

        // Blacklisting the root prim must skip both root (10) and linked child (11).
        XCTAssertTrue(blacklist.addTemporary(
            AssetBlacklistEntry(
                id: rootPrimId,
                name: "Lag Cube",
                type: .object,
                regionName: "Sandbox",
                timestampMs: 2_000
            ),
            selfAvatarId: selfAvatarId
        ))

        let output = pipeline.stepFrame(
            timestampSec: 1.0,
            camera: SIMD3<Float>(128, 122, 24),
            drawDistanceMeters: 128,
            lodFactor: 1.0,
            culler: nil,
            selfLocalId: 1,
            assetBlacklistStore: blacklist,
            selfAvatarId: selfAvatarId,
            uploadTextureToGpu: { _, _ in false }
        )

        let drawnIds = Set(output.culling.candidates.map(\.object.localId))
        XCTAssertTrue(drawnIds.contains(1))
        XCTAssertTrue(drawnIds.contains(2))
        XCTAssertFalse(drawnIds.contains(10))
        XCTAssertFalse(drawnIds.contains(11))
    }

    @MainActor
    func testBackgroundSessionControllerPopulatesDirectReplyExtrasForImAndGroup() {
        let suiteName = "PolicyWiringIntegrationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var posted: [BackgroundSessionNotificationPayload] = []
        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            postNotification: { posted.append($0) },
            currentConnectionState: { .connected }
        )
        var settings = BackgroundSessionPolicy.Settings()
        settings.notifyImGroup = true
        controller.updateSettings(settings)
        controller.recordConnectedLogin(gridKey: "agni", name: "Alice Resident", secret: "pw")
        controller.handleSceneActivityChanged(.background)

        // Prime initial watermarks (login history must not notify).
        controller.evaluateIncomingMessages(
            chatEntries: [],
            groupEntriesByGroup: [:],
            groupNames: [:]
        )

        let peerId = UUID()
        let groupId = UUID()
        controller.evaluateIncomingMessages(
            chatEntries: [
                BackgroundSessionChatInput(
                    id: 101,
                    kind: .im,
                    outgoing: false,
                    fromName: "Bob Resident",
                    text: "Hello from SL",
                    sessionKey: peerId.uuidString
                ),
            ],
            groupEntriesByGroup: [
                groupId.uuidString: [
                    BackgroundSessionGroupInput(
                        id: 202,
                        groupID: groupId.uuidString,
                        outgoing: false,
                        fromName: "Carol Resident",
                        text: "Group update"
                    ),
                ],
            ],
            groupNames: [groupId.uuidString: "Builders"]
        )

        XCTAssertEqual(posted.count, 2)
        let imPayload = posted.first { $0.categoryIdentifier == ChatDirectReplyPolicy.categoryPrivateIm }
        let groupPayload = posted.first { $0.categoryIdentifier == ChatDirectReplyPolicy.categoryGroupChat }
        XCTAssertNotNil(imPayload)
        XCTAssertNotNil(groupPayload)

        if let imPayload {
            let parsed = ChatDirectReplyPolicy.parse(userInfo: imPayload.userInfo, rawReplyText: "On my way!")
            XCTAssertEqual(parsed?.replyText, "On my way!")
            XCTAssertEqual(parsed?.target, .privateIm(peerId: peerId, sessionId: nil, peerName: "Bob Resident"))
        }
        if let groupPayload {
            let parsed = ChatDirectReplyPolicy.parse(userInfo: groupPayload.userInfo, rawReplyText: "Thanks!")
            XCTAssertEqual(parsed?.replyText, "Thanks!")
            XCTAssertEqual(parsed?.target, .groupChat(groupId: groupId, groupName: "Builders"))
        }
    }

    func testCameraRigCouplingStateAndWorldCameraMathWireSitCameraTransitions() {
        var state = CameraRigCouplingState()
        let avatarPos = SIMD3<Float>(128, 128, 22)

        state.applySitCamera(
            eyeOffset: CameraVec3(x: 0, y: -4, z: 1.5),
            atOffset: CameraVec3(x: 0, y: 0, z: 0.5),
            forceMouselook: false
        )
        XCTAssertNotNil(state.sitOverride)

        let sitPose = WorldCameraMath.resolveCameraPose(
            cameraState: state,
            avatarPosition: avatarPos,
            hoverHeight: 0,
            fovDegrees: 60
        )
        XCTAssertEqual(sitPose.eye.x, 128, accuracy: 0.01)
        XCTAssertEqual(sitPose.eye.y, 124, accuracy: 0.01)
        XCTAssertEqual(sitPose.eye.z, 23.5, accuracy: 0.01)
        XCTAssertEqual(sitPose.center.z, 22.5, accuracy: 0.01)

        // Deliberate orbit transition clears sit override and produces announcement.
        state.orbit(deltaYaw: 0.25, deltaPitch: 0)
        XCTAssertNil(state.sitOverride)
        XCTAssertNotNil(state.lastSitCameraAnnouncement)
    }

    func testSplitCockpitHeaderPolicyReopenAndAreaSearchRouting() {
        let reopen = SplitCockpitHeaderPolicy.reopenPlan(
            isZen: false,
            availableWidth: 1024,
            cockpitEnabled: false
        )
        XCTAssertTrue(reopen.visible)
        XCTAssertGreaterThanOrEqual(reopen.minTarget, 48)
        XCTAssertEqual(
            SplitCockpitHeaderPolicy.areaSearchRoute(cockpitDocked: true, hasPaneOpener: true),
            .dockedPane(.objects)
        )
        XCTAssertEqual(
            SplitCockpitHeaderPolicy.areaSearchRoute(cockpitDocked: false, hasPaneOpener: true),
            .moreDestination("AREA_SEARCH")
        )
        XCTAssertTrue(SplitCockpitHeaderPolicy.pipBoyTelemetryVisible(isWide: true, keyboardVisible: false))
        XCTAssertFalse(SplitCockpitHeaderPolicy.pipBoyTelemetryVisible(isWide: true, keyboardVisible: true))
    }

    func testAudioFocusArbiterReconcilesMicrophoneMuteOnSuspensionAndRecovery() {
        var arbiter = AudioFocusArbiter()
        _ = arbiter.requestVoice(owner: "webrtc_voice")
        XCTAssertFalse(arbiter.voiceSuspended)

        _ = arbiter.interruptionBegan()
        XCTAssertTrue(arbiter.voiceSuspended)
        XCTAssertTrue(AudioFocusPolicy.reconciledMicrophoneMuted(
            suspended: arbiter.voiceSuspended,
            listenOnly: false,
            moderatorMuted: false,
            hasMicrophoneCapture: true,
            connected: true,
            pttEnabled: false,
            pttActive: false,
            openMicMuted: false
        ))

        // Interruption ended without shouldResume stays suspended until explicit recovery.
        _ = arbiter.interruptionEnded(shouldResume: false)
        XCTAssertTrue(arbiter.voiceSuspended)

        _ = arbiter.explicitRecovery()
        XCTAssertFalse(arbiter.voiceSuspended)
        XCTAssertFalse(AudioFocusPolicy.reconciledMicrophoneMuted(
            suspended: arbiter.voiceSuspended,
            listenOnly: false,
            moderatorMuted: false,
            hasMicrophoneCapture: true,
            connected: true,
            pttEnabled: false,
            pttActive: false,
            openMicMuted: false
        ))
        // Moderator mute must remain muted even after focus recovery.
        XCTAssertTrue(AudioFocusPolicy.reconciledMicrophoneMuted(
            suspended: arbiter.voiceSuspended,
            listenOnly: false,
            moderatorMuted: true,
            hasMicrophoneCapture: true,
            connected: true,
            pttEnabled: false,
            pttActive: false,
            openMicMuted: false
        ))
    }
}


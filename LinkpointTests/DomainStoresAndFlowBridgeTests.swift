import Foundation
import SwiftUI
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests for the decomposed `@MainActor @Observable` domain stores,
/// `FlowBridge` / `FlowSubscriptionBag` reactive adapters, and typed
/// `.pendingBase` capability gateways.
@MainActor
final class DomainStoresAndFlowBridgeTests: XCTestCase {
    // MARK: - FlowBridge & FlowSubscriptionBag

    func testFlowBridgeCollectsAsyncStreamAndCancelsDeterministically() async {
        let bag = FlowSubscriptionBag()
        var received: [Int] = []
        let expectation = expectation(description: "received 3 stream values")

        var continuation: AsyncStream<Int>.Continuation!
        let stream = AsyncStream<Int> { cont in
            continuation = cont
        }

        let sub = FlowBridge.collect(stream, in: bag) { value in
            received.append(value)
            if received.count == 3 {
                expectation.fulfill()
            }
        }
        XCTAssertFalse(sub.isCancelled)
        XCTAssertEqual(bag.activeCount, 1)

        continuation.yield(10)
        continuation.yield(20)
        continuation.yield(30)
        await fulfillment(of: [expectation], timeout: 2.0)

        XCTAssertEqual(received, [10, 20, 30])

        bag.cancelAll()
        XCTAssertTrue(sub.isCancelled)
        XCTAssertEqual(bag.activeCount, 0)

        // Values yielded after cancellation must not be delivered.
        continuation.yield(40)
        continuation.finish()
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(received, [10, 20, 30])
    }

    func testCancellationFlagIsIdempotentAndThreadSafe() {
        let flag = CancellationFlag()
        XCTAssertFalse(flag.isCancelled)
        flag.cancel()
        XCTAssertTrue(flag.isCancelled)
        flag.cancel()
        XCTAssertTrue(flag.isCancelled)
    }

    func testFlowBridgeDeliversBackgroundEmissionsOnMainActor() async {
        let bag = FlowSubscriptionBag()
        let expected = ["alpha", "beta", "gamma"]
        var received: [String] = []
        var deliveredOnMainThread: [Bool] = []
        let allDelivered = expectation(description: "background emissions delivered on MainActor")

        var continuation: AsyncStream<String>.Continuation!
        let stream = AsyncStream<String> { cont in
            continuation = cont
        }

        FlowBridge.collect(stream, in: bag) { value in
            MainActor.assertIsolated()
            received.append(value)
            deliveredOnMainThread.append(Thread.isMainThread)
            if received.count == expected.count {
                allDelivered.fulfill()
            }
        }

        let producer = Task.detached(priority: .utility) {
            for item in expected {
                continuation.yield(item)
            }
        }
        await producer.value
        await fulfillment(of: [allDelivered], timeout: 2.0)

        XCTAssertEqual(received, expected)
        XCTAssertEqual(deliveredOnMainThread, [true, true, true])

        bag.cancelAll()
        continuation.finish()
    }

    // MARK: - VoiceStore (VoiceController.events & Moderator Mute)

    func testVoiceStoreUpdatesSelfModeratorMutedNoticeImmediatelyFromEventStream() async {
        let store = VoiceStore()
        let bag = FlowSubscriptionBag()
        let mutedExpectation = expectation(description: "self moderator mute notice published")
        let unmutedExpectation = expectation(description: "self moderator unmute notice published")

        var continuation: AsyncStream<Bool>.Continuation!
        let events = AsyncStream<Bool> { cont in
            continuation = cont
        }

        // Subscribe before session connect (mirroring SessionBridge.connect ordering).
        FlowBridge.collect(events, in: bag) { muted in
            store.noteSelfModeratorMuted(muted)
            if muted {
                mutedExpectation.fulfill()
            } else {
                unmutedExpectation.fulfill()
            }
        }

        XCTAssertNil(store.selfModeratorMutedNotice)

        continuation.yield(true)
        await fulfillment(of: [mutedExpectation], timeout: 2.0)
        XCTAssertEqual(store.selfModeratorMutedNotice, SelfModeratorMuteBanner.line(muted: true))

        continuation.yield(false)
        await fulfillment(of: [unmutedExpectation], timeout: 2.0)
        XCTAssertEqual(store.selfModeratorMutedNotice, SelfModeratorMuteBanner.line(muted: false))

        store.dismissSelfModeratorMuteNotice()
        XCTAssertNil(store.selfModeratorMutedNotice)

        bag.cancelAll()
        continuation.finish()
    }

    func testVoiceStoreResetsSessionBoundStateOnLogout() {
        let store = VoiceStore()
        store.bindSession(gridKey: "agni", name: "Test Resident")
        store.applyVoiceAvailability(.webRTC)
        store.noteSelfModeratorMuted(true)

        XCTAssertEqual(store.voiceAvailability, .webRTC)
        XCTAssertNotNil(store.selfModeratorMutedNotice)
        store.resetForLogout()

        XCTAssertNil(store.selfModeratorMutedNotice)
        XCTAssertEqual(store.voiceParticipants.count, 0)
        XCTAssertFalse(store.isVoiceModerator)
        XCTAssertEqual(store.voiceAvailability, .unknown)
    }

    // MARK: - TeleportStore & CameraDirectorStore Coordination

    func testTeleportStoreCompletionAutomaticallyStopsDirectorPlayback() {
        let teleportStore = TeleportStore()
        let cameraStore = CameraDirectorStore()
        teleportStore.bindSession(gridKey: "agni", name: "Test Resident")
        cameraStore.bindSession(gridKey: "agni", name: "Test Resident")

        var completedCount = 0
        teleportStore.onTeleportCompleted = { [weak cameraStore] in
            completedCount += 1
            cameraStore?.directorEndForTeleport()
        }

        // Create a valid 2-keyframe track and start Director playback.
        XCTAssertTrue(cameraStore.directorNewTrack(name: "tp-stop-test"))
        cameraStore.applyCoreCameraState(CameraStateValue(
            position: CameraVec3(x: 128, y: 128, z: 25),
            rotation: .identity,
            focus: CameraVec3(x: 132, y: 128, z: 25),
            fovRadians: 1.047,
            mode: .thirdPerson
        ))
        XCTAssertTrue(cameraStore.directorCaptureKeyframe())
        cameraStore.applyCoreCameraState(CameraStateValue(
            position: CameraVec3(x: 138, y: 128, z: 30),
            rotation: .identity,
            focus: CameraVec3(x: 142, y: 128, z: 30),
            fovRadians: 1.047,
            mode: .thirdPerson
        ))
        XCTAssertTrue(cameraStore.directorCaptureKeyframe())
        XCTAssertTrue(cameraStore.directorPlay(loop: false))
        XCTAssertNotEqual(cameraStore.directorPlaybackState, .idle)

        // Start teleport and stream live core progression through completion.
        let started = teleportStore.startTeleportSession(destination: "Sandbox")
        let contacting = TeleportSessionState(
            active: true,
            destination: "Sandbox",
            phase: .contacting,
            stepPercent: 40,
            statusText: "Contacting region",
            startedAt: started.startedAt,
            attemptId: started.attemptId
        )
        teleportStore.applyCoreTeleportSession(contacting)
        XCTAssertEqual(completedCount, 0)
        XCTAssertNotEqual(cameraStore.directorPlaybackState, .idle)

        let completed = TeleportSessionState(
            active: false,
            destination: "Sandbox",
            phase: .completed,
            stepPercent: 100,
            statusText: "Arrived",
            startedAt: started.startedAt,
            completedAt: Date(),
            attemptId: started.attemptId
        )
        teleportStore.applyCoreTeleportSession(completed)

        XCTAssertEqual(completedCount, 1)
        XCTAssertEqual(cameraStore.directorPlaybackState, .idle)
    }

    func testTeleportStoreResetsSessionStateOnLogout() {
        let store = TeleportStore()
        store.bindSession(gridKey: "agni", name: "Test Resident")
        _ = store.startTeleportSession(destination: "Home")
        XCTAssertNotNil(store.teleportSession)

        store.resetForLogout()
        XCTAssertNil(store.teleportSession)
        XCTAssertNil(store.pendingTeleportPrompt)
    }

    // MARK: - Typed .pendingBase Capability Gateways

    func testPendingBaseRecordingConsentGatewayReportsPendingBase() {
        let gateway = PendingBaseRecordingConsentGateway()
        XCTAssertEqual(gateway.capabilityStatus, .pendingBase)

        let disconnected = gateway.pushRecordingConsent(true, hasSession: false)
        XCTAssertEqual(disconnected, .noSession)

        let connected = gateway.pushRecordingConsent(true, hasSession: true)
        XCTAssertEqual(connected, .pendingBase)
        XCTAssertTrue(gateway.nearbyRecordingConsent(hasSession: true).isEmpty)

        // VoiceStore delegates to the injected gateway without hiding .pendingBase.
        let voiceStore = VoiceStore(recordingConsentGateway: gateway)
        voiceStore.bindSession(gridKey: "agni", name: "Test Resident")
        XCTAssertEqual(voiceStore.recordingConsentCapabilityStatus, .pendingBase)
        XCTAssertEqual(voiceStore.pushRecordingConsent(), .pendingBase)
    }

    func testPendingBaseMotionInterpolationGatewayReportsPendingBase() {
        let gateway = PendingBaseMotionInterpolationGateway()
        XCTAssertEqual(gateway.capabilityStatus, .pendingBase)
        XCTAssertEqual(gateway.requestMotionTick(hasSession: false), .noSession)
        XCTAssertEqual(gateway.requestMotionTick(hasSession: true), .pendingBase)

        let renderingStore = RenderingSettingsStore(motionGateway: gateway)
        renderingStore.bindSession(gridKey: "agni", name: "Test Resident")
        XCTAssertEqual(renderingStore.motionCapabilityStatus, .pendingBase)
        XCTAssertEqual(renderingStore.requestMotionTick(), .pendingBase)
    }

    func testPendingBaseAssetStreamingGatewayReportsPendingBase() {
        let gateway = PendingBaseAssetStreamingGateway()
        XCTAssertEqual(gateway.capabilityStatus, .pendingBase)
        XCTAssertEqual(gateway.requestStreamingTick(hasSession: false), .noSession)
        XCTAssertEqual(gateway.requestStreamingTick(hasSession: true), .pendingBase)
        XCTAssertEqual(
            gateway.fetchTextureNow(id: "", noAssetFetch: false, hasSession: true),
            .invalidArgument
        )
        XCTAssertEqual(
            gateway.fetchTextureNow(id: "00000000-0000-0000-0000-000000000001", noAssetFetch: true, hasSession: true),
            .gateOn
        )
        XCTAssertEqual(
            gateway.fetchTextureNow(id: "00000000-0000-0000-0000-000000000001", noAssetFetch: false, hasSession: true),
            .unsupported
        )

        let renderingStore = RenderingSettingsStore(streamingGateway: gateway)
        renderingStore.bindSession(gridKey: "agni", name: "Test Resident")
        XCTAssertEqual(renderingStore.streamingCapabilityStatus, .pendingBase)
        XCTAssertEqual(renderingStore.requestStreamingTick(), .pendingBase)
    }

    func testCustomLiveGatewayCanBeInjectedBehindCapabilityProtocols() {
        struct LiveRecordingConsentGateway: RecordingConsentGateway {
            var capabilityStatus: CapabilityAvailability { .available }
            func pushRecordingConsent(_ consent: Bool, hasSession: Bool) -> RecordingConsentPushResult {
                hasSession ? .pushed : .noSession
            }

            func nearbyRecordingConsent(hasSession: Bool) -> [NearbyAvatarConsent] { [] }
        }

        let voiceStore = VoiceStore(recordingConsentGateway: LiveRecordingConsentGateway())
        voiceStore.bindSession(gridKey: "agni", name: "Test Resident")
        XCTAssertEqual(voiceStore.recordingConsentCapabilityStatus, .available)
        XCTAssertEqual(voiceStore.pushRecordingConsent(), .pushed)
    }

    // MARK: - SessionLifecycleStore (scenePhase Resync & Logout)

    func testScenePhaseActiveInvokesResyncCallback() {
        let suiteName = "DomainStoresAndFlowBridgeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SessionLifecycleStore(defaults: defaults)
        var resyncCalls = 0
        store.onSceneBecameActive = { resyncCalls += 1 }

        store.scenePhaseChanged(.background)
        XCTAssertEqual(resyncCalls, 0)

        store.updateState(.connected(ConnectedSession(
            agentId: UUID().uuidString,
            sessionId: "sess-1234",
            displayName: "Test Resident",
            regionName: "Sandbox"
        )))
        store.scenePhaseChanged(.active)
        XCTAssertEqual(resyncCalls, 1)

        store.scenePhaseChanged(.inactive)
        XCTAssertEqual(resyncCalls, 1)
    }

    func testCommerceInventoryStoreCapabilitiesUpdateReactivelyAndClearOnLogout() {
        let store = CommerceInventoryStore()
        XCTAssertFalse(store.hasUploadCapability)

        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: UUID())
        store.applyCapabilities(["NewFileAgentInventory": "https://sim.example/cap/upload"])
        XCTAssertTrue(store.hasUploadCapability)
        XCTAssertEqual(store.uploadCapabilityUrl, "https://sim.example/cap/upload")

        store.resetForLogout()
        XCTAssertFalse(store.hasUploadCapability)
        XCTAssertNil(store.uploadCapabilityUrl)
        XCTAssertNil(store.lindenBalance)
        XCTAssertNil(store.paymentTarget)
    }
}

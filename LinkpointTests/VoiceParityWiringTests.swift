// VoiceParityWiringTests.swift — pure-Swift unit tests for voice parity
// wiring across VoiceProcessingConstraintMapper, VoiceStore, and
// VoiceParityCoordinator.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
final class VoiceParityWiringTests: XCTestCase {
    func testOfferConstraintsIceRestartFlag() {
        let standard = VoiceProcessingConstraintMapper.offerConstraints()
        XCTAssertEqual(standard["OfferToReceiveAudio"], "true")
        XCTAssertEqual(standard["OfferToReceiveVideo"], "false")
        XCTAssertNil(standard["IceRestart"])

        let restart = VoiceProcessingConstraintMapper.offerConstraints(iceRestart: true)
        XCTAssertEqual(restart["OfferToReceiveAudio"], "true")
        XCTAssertEqual(restart["OfferToReceiveVideo"], "false")
        XCTAssertEqual(restart["IceRestart"], "true")
    }

    func testVoiceStoreIncomingCallSignalingCapabilityBindingAndReset() {
        let store = VoiceStore()
        XCTAssertFalse(store.supportsIncomingVoiceCallSignaling)

        store.applySupportsIncomingVoiceCallSignaling(true)
        XCTAssertTrue(store.supportsIncomingVoiceCallSignaling)

        let sessionId = UUID()
        let invite = IncomingVoiceCall482(
            callId: sessionId.uuidString,
            sessionId: sessionId,
            callerName: "Ada",
            sessionName: "Builders Group",
            isGroupCall: true,
            receivedAtMonotonic: 100.0
        )
        _ = store.receiveIncomingVoiceCall(invite)
        XCTAssertEqual(store.ringingIncomingCall, invite)

        var acceptedCallId: String?
        store.onAcceptIncomingVoiceCall = { callId in
            acceptedCallId = callId
        }
        store.requestAcceptIncomingVoiceCall(callId: invite.callId)
        XCTAssertEqual(acceptedCallId, invite.callId)

        var rejectedCallId: String?
        store.onRejectIncomingVoiceCall = { callId in
            rejectedCallId = callId
        }
        store.requestRejectIncomingVoiceCall(callId: invite.callId)
        XCTAssertEqual(rejectedCallId, invite.callId)

        store.syncRingingIncomingCall(nil)
        XCTAssertNil(store.ringingIncomingCall)

        store.resetForLogout()
        XCTAssertFalse(store.supportsIncomingVoiceCallSignaling)
        XCTAssertNil(store.ringingIncomingCall)
        XCTAssertFalse(store.isIceRestartInFlight)
    }

    func testVoiceStoreReconnectShellSurfaceAndActionDelegation() {
        let store = VoiceStore()
        XCTAssertEqual(store.reconnectShellSurface.touchTargetPt, 48)
        XCTAssertFalse(store.reconnectShellSurface.reconnectEnabled)
        XCTAssertFalse(store.reconnectShellSurface.announceOncePerEpisode)

        store.updateVoiceSessionState(.connected)
        XCTAssertTrue(store.reconnectShellSurface.reconnectEnabled)

        store.applyIceRestartInFlight(true)
        XCTAssertFalse(store.reconnectShellSurface.reconnectEnabled)

        store.applyIceRestartInFlight(false)
        store.applyVoiceScenePhase(.background)
        XCTAssertFalse(store.reconnectShellSurface.reconnectEnabled)

        store.applyVoiceScenePhase(.active)
        XCTAssertTrue(store.reconnectShellSurface.reconnectEnabled)

        var reconnectTapped = false
        store.onReconnectVoice = {
            reconnectTapped = true
        }
        store.reconnectVoice()
        XCTAssertTrue(reconnectTapped)
    }

    func testVoiceParityCoordinatorPreservesMultiagentTargetAcrossRegionEntry() {
        let coordinator = VoiceParityCoordinator()
        let groupId = "11111111-2222-3333-4444-555555555555"
        let target = VoiceParityCoordinator.GroupCallTarget(
            groupId: groupId,
            groupName: "Builders"
        )
        _ = coordinator.beginJoin(
            spec: .multiagent(
                channelUri: "sip:group@voice.example",
                channelCredentials: "secret-cred"
            ),
            gridKey: "agni",
            groupTarget: target
        )

        XCTAssertEqual(coordinator.activeGroupTarget, target)
        XCTAssertFalse(coordinator.spatialJoinDesired)
        XCTAssertEqual(coordinator.onRegionEntered(), .keepMultiagent)
        XCTAssertEqual(coordinator.activeGroupTarget, target)
    }
}

// XCTest goldens for VoiceDetachPolicy.swift (mirror
// cycle 537, Android PR #381 detachActiveSession slice).
// UNVERIFIED-ON-APPLE: no Xcode on this VM; goldens
// cross-checked by python replica.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class VoiceDetachPolicyTests: XCTestCase {
    private func attachedGate(
        pttEnabled: Bool = false, openMicMuted: Bool = false
    ) -> (VoiceDetachGate, VoiceMirrorIdentity) {
        let gate = VoiceDetachGate(
            pttEnabled: pttEnabled, openMicMuted: openMicMuted
        )
        let id = gate.attach(
            sessionId: "s1", spec: "local",
            channelUri: "sip:parcel@example", label: "Parcel",
            isSpatial: true, participantIds: ["a", "b"],
            iceRetryTaskId: 10, mirrorTaskIds: [20, 21]
        )!
        gate.setIntent(
            spatialJoinDesired: true, pendingParcel: "p1",
            pendingMultiagent: nil
        )
        return (gate, id)
    }

    func testDisconnectDetachesSynchronouslyLeaveAsync() {
        let (gate, id) = attachedGate()
        let out = gate.detachForDisconnect(preserveIntent: false)
        XCTAssertEqual(out.detached, id)
        XCTAssertFalse(out.refusedStale)
        // State is already detached before leave() runs.
        XCTAssertNil(out.snapshot.identity)
        XCTAssertNil(out.snapshot.activeSpec)
        XCTAssertNil(out.snapshot.activeChannelUri)
        XCTAssertFalse(out.snapshot.isSpatialChannel)
        XCTAssertTrue(out.snapshot.isIdle)
        XCTAssertTrue(out.snapshot.participantIds.isEmpty)
        XCTAssertTrue(out.snapshot.knownParticipantIds.isEmpty)
        XCTAssertEqual(out.effects, [
            .cancelIceRetry(taskId: 10),
            .cancelMirrorTasks(taskIds: [20, 21]),
            .leaveSession(id, mode: .fireAndForget),
        ])
    }

    func testDisconnectClearIntentDropsRejoinAndLabel() {
        let (gate, _) = attachedGate()
        let out = gate.detachForDisconnect(preserveIntent: false)
        XCTAssertFalse(out.snapshot.spatialJoinDesired)
        XCTAssertNil(out.snapshot.pendingParcelForRejoin)
        XCTAssertNil(out.snapshot.pendingMultiagentForRejoin)
        XCTAssertNil(out.snapshot.activeCallLabel)
    }

    func testDisconnectPreserveIntentKeepsRejoinAndLabel() {
        let (gate, _) = attachedGate()
        let out = gate.detachForDisconnect(preserveIntent: true)
        XCTAssertTrue(out.snapshot.spatialJoinDesired)
        XCTAssertEqual(out.snapshot.pendingParcelForRejoin, "p1")
        XCTAssertEqual(out.snapshot.activeCallLabel, "Parcel")
        XCTAssertNil(out.snapshot.identity)
    }

    func testNoSessionDetachNoLeaveButNormalises() {
        let gate = VoiceDetachGate(pttEnabled: true, openMicMuted: false)
        let out = gate.detachForDisconnect(preserveIntent: false)
        XCTAssertNil(out.detached)
        XCTAssertTrue(out.effects.isEmpty)
        XCTAssertTrue(out.snapshot.isIdle)
        XCTAssertTrue(out.snapshot.participantIds.isEmpty)
        XCTAssertTrue(out.snapshot.microphoneMuted) // PTT on
    }

    func testDetachIsIdempotent() {
        let (gate, _) = attachedGate()
        _ = gate.detachForDisconnect(preserveIntent: false)
        let again = gate.detachForDisconnect(preserveIntent: false)
        XCTAssertNil(again.detached)
        XCTAssertTrue(again.effects.isEmpty)
    }

    func testStaleDisconnectRefusedNewSessionKept() {
        let (gate, old) = attachedGate()
        _ = gate.detachForDisconnect(preserveIntent: true)
        let new = gate.attach(
            sessionId: "s1", spec: "local", channelUri: nil,
            label: "Parcel", isSpatial: true
        )!
        XCTAssertNotEqual(old, new) // ABA: same id, new gen
        let out = gate.detachForDisconnect(
            preserveIntent: false, expected: old
        )
        XCTAssertTrue(out.refusedStale)
        XCTAssertNil(out.detached)
        XCTAssertTrue(out.effects.isEmpty)
        XCTAssertEqual(out.snapshot.identity, new)
        XCTAssertFalse(out.snapshot.isIdle)
    }

    func testLeaveSelfCancelGuardIceRetryCaller() {
        let (gate, id) = attachedGate()
        let out = gate.beginLeave(callerTaskId: 10)
        XCTAssertEqual(out.detached, id)
        XCTAssertEqual(out.effects, [
            .iceRetrySelfDetach(taskId: 10),
            .cancelMirrorTasks(taskIds: [20, 21]),
            .leaveSession(id, mode: .awaited),
        ])
        XCTAssertNil(out.snapshot.iceRetryTaskId)
        XCTAssertFalse(out.snapshot.spatialJoinDesired)
    }

    func testLeaveMirrorCallerRetainedOthersCancelled() {
        let (gate, id) = attachedGate()
        let out = gate.beginLeave(callerTaskId: 21)
        XCTAssertEqual(out.effects, [
            .cancelIceRetry(taskId: 10),
            .cancelMirrorTasks(taskIds: [20]),
            .mirrorCallerRetained(taskId: 21),
            .leaveSession(id, mode: .awaited),
        ])
    }

    func testMutedRecomputePttVsOpenMic() {
        let (pttGate, _) = attachedGate(
            pttEnabled: true, openMicMuted: false
        )
        XCTAssertTrue(pttGate.beginLeave(callerTaskId: nil)
            .snapshot.microphoneMuted)
        let (openGate, _) = attachedGate(
            pttEnabled: false, openMicMuted: true
        )
        XCTAssertTrue(openGate.beginLeave(callerTaskId: nil)
            .snapshot.microphoneMuted)
        let (liveGate, _) = attachedGate(
            pttEnabled: false, openMicMuted: false
        )
        XCTAssertFalse(liveGate.beginLeave(callerTaskId: nil)
            .snapshot.microphoneMuted)
    }

    func testFinishLeaveStillDetachedReasserts() {
        let (gate, id) = attachedGate()
        _ = gate.beginLeave(callerTaskId: nil)
        XCTAssertTrue(gate.finishLeave(
            id, clearSpatialIntent: true, result: .succeeded
        ))
        let snap = gate.currentSnapshot()
        XCTAssertTrue(snap.isIdle)
        XCTAssertTrue(snap.participantIds.isEmpty)
        XCTAssertNil(snap.activeCallLabel)
    }

    func testFinishLeaveDoesNotClobberNewSession() {
        let (gate, old) = attachedGate()
        _ = gate.beginLeave(callerTaskId: nil)
        let new = gate.attach(
            sessionId: "s2", spec: "multiagent", channelUri: nil,
            label: "Call", isSpatial: false,
            participantIds: ["c"]
        )!
        XCTAssertFalse(gate.finishLeave(
            old, clearSpatialIntent: true, result: .succeeded
        ))
        let snap = gate.currentSnapshot()
        XCTAssertEqual(snap.identity, new)
        XCTAssertEqual(snap.participantIds, ["c"])
        XCTAssertEqual(snap.activeCallLabel, "Call")
        XCTAssertFalse(snap.isIdle)
    }

    func testFinishLeaveFailureAndCancelledStillReset() {
        let (gate, id) = attachedGate()
        _ = gate.beginLeave(callerTaskId: nil)
        XCTAssertTrue(gate.finishLeave(
            id, clearSpatialIntent: true, result: .failed
        ))
        let (gate2, id2) = attachedGate()
        _ = gate2.beginLeave(callerTaskId: nil)
        XCTAssertTrue(gate2.finishLeave(
            id2, clearSpatialIntent: true, result: .cancelled
        ))
        XCTAssertTrue(gate2.currentSnapshot().isIdle)
    }

    func testVoiceParityCoordinatorDetachHostIntegration() {
        let coordinator = VoiceParityCoordinator()
        _ = coordinator.beginJoin(spec: .local(parcelLocalId: 42), gridKey: "secondlife")
        guard let firstId = coordinator.activeDetachIdentity else {
            XCTFail("Expected beginJoin to attach a detach identity")
            return
        }
        XCTAssertFalse(coordinator.detachGate.currentSnapshot().isIdle)

        // Stale identity disconnect must be refused without clearing the active session.
        let staleId = VoiceMirrorIdentity(sessionId: "stale", spec: "local")
        let refused = coordinator.detachForDisconnect(preserveIntent: false, expected: staleId)
        XCTAssertTrue(refused.refusedStale)
        XCTAssertEqual(coordinator.activeDetachIdentity, firstId)
        XCTAssertNotNil(coordinator.activeSpec)

        // Matching identity disconnect detaches synchronously and clears active spec.
        let detached = coordinator.detachForDisconnect(preserveIntent: true, expected: firstId)
        XCTAssertFalse(detached.refusedStale)
        XCTAssertEqual(detached.detached, firstId)
        XCTAssertNil(coordinator.activeDetachIdentity)
        XCTAssertNil(coordinator.activeSpec)
        XCTAssertTrue(coordinator.detachGate.currentSnapshot().isIdle)

        // Rejoining and calling onUserLeave clears spatial intent and detaches cleanly.
        _ = coordinator.beginJoin(spec: .local(parcelLocalId: 42), gridKey: "secondlife")
        XCTAssertNotNil(coordinator.activeDetachIdentity)
        coordinator.onUserLeave()
        XCTAssertNil(coordinator.activeDetachIdentity)
        XCTAssertFalse(coordinator.spatialJoinDesired)
        XCTAssertTrue(coordinator.detachGate.currentSnapshot().isIdle)
        XCTAssertFalse(coordinator.finishDetachedLeave(
            staleId, clearSpatialIntent: true, result: .succeeded
        ))
    }
}

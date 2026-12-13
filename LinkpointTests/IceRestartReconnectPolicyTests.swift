// XCTest goldens for IceRestartReconnectPolicy.swift
// (mirror cycle 546, Android PR #371 WebRTC ICE-restart
// renegotiation + grid-aware voice reconnect; macOS
// cycle 545 e617dd9b is behaviour reference only).
// UNVERIFIED-ON-APPLE: no Xcode on this VM; goldens
// cross-checked by python replica.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class IceRestartReconnectPolicyTests: XCTestCase {
    private typealias P = IceRestartReconnectPolicy

    func testExactConstants() {
        XCTAssertEqual(P.trickleFlushIntervalMs, 150)
        XCTAssertEqual(P.iceDisconnectGraceMs, 5_000)
        XCTAssertEqual(P.iceGatheringTimeoutMs, 15_000)
        XCTAssertEqual(P.preservedIntentWindowMs, 600_000)
        XCTAssertEqual(P.voiceServerType, "webrtc")
        XCTAssertEqual(P.signalingCap, "VoiceSignalingRequest")
        XCTAssertEqual(P.reconnectTouchTargetPt, 48)
    }

    func testGridTransitions() {
        XCTAssertEqual(P.gridTransition(previous: nil, next: " Agni "),
                       .initialAdopt(next: "agni"))
        XCTAssertEqual(P.gridTransition(previous: "AGNI", next: " agni"),
                       .sameGridPreserve(key: "agni"))
        XCTAssertEqual(P.gridTransition(previous: "agni", next: "Beta"),
                       .crossGridReset(previous: "agni", next: "beta"))
        XCTAssertEqual(P.gridTransition(previous: "agni", next: "  "),
                       .rejectedBlankTarget(previous: "agni"))
        XCTAssertEqual(P.gridTransition(previous: nil, next: nil),
                       .rejectedBlankTarget(previous: nil))
    }

    func testIntentOutcomes() {
        for kind in [P.TeardownKind.eventQueueGoneExhausted,
                     .sameGridReconnect] {
            let o = P.intentOutcome(kind)
            XCTAssertTrue(o.preserveRejoinIntent)
            XCTAssertTrue(o.preserveChannelLabel)
            XCTAssertTrue(o.preserveMultiagentCall)
            XCTAssertTrue(o.clearPendingOutgoing)
        }
        for kind in [P.TeardownKind.explicitLogout,
                     .manualLeaveVoice, .crossGridSwitch] {
            let o = P.intentOutcome(kind)
            XCTAssertFalse(o.preserveRejoinIntent)
            XCTAssertFalse(o.preserveChannelLabel)
            XCTAssertFalse(o.preserveMultiagentCall)
            XCTAssertTrue(o.clearPendingOutgoing)
        }
    }

    func testPreservedIntentWindowAndGrid() {
        XCTAssertTrue(P.preservedIntentUsable(
            preservedAtMs: 1_000, nowMs: 601_000,
            preservedGrid: "Agni", reconnectGrid: "agni"
        ))
        XCTAssertFalse(P.preservedIntentUsable(
            preservedAtMs: 1_000, nowMs: 601_001,
            preservedGrid: "agni", reconnectGrid: "agni"
        ))
        XCTAssertFalse(P.preservedIntentUsable(
            preservedAtMs: 1_000, nowMs: 2_000,
            preservedGrid: "agni", reconnectGrid: "beta"
        ))
        XCTAssertFalse(P.preservedIntentUsable(
            preservedAtMs: 2_000, nowMs: 1_000,
            preservedGrid: "agni", reconnectGrid: "agni"
        ))
    }

    func testSchedulerCoalescesAndDropsRecoveredFollowUp() {
        var s = P.Scheduler()
        XCTAssertEqual(s.request(state: .connected, scene: .active,
                                 audioInterrupted: false),
                       .startAttempt(epoch: 1))
        XCTAssertEqual(s.request(state: .connected, scene: .active,
                                 audioInterrupted: false),
                       .coalescedIntoInFlight(epoch: 1))
        XCTAssertNil(s.finish(epoch: 1, iceReconnected: true,
                              state: .connected, scene: .active,
                              audioInterrupted: false))
        XCTAssertEqual(s.request(state: .connecting, scene: .active,
                                 audioInterrupted: false),
                       .ignoredNotConnected(state: .connecting))
    }

    func testSchedulerFollowUpOnlyWhenStillDisconnected() {
        var s = P.Scheduler()
        _ = s.request(state: .connected, scene: .active,
                      audioInterrupted: false)
        _ = s.request(state: .connected, scene: .active,
                      audioInterrupted: false)
        XCTAssertEqual(s.finish(epoch: 1, iceReconnected: false,
                                state: .connected, scene: .active,
                                audioInterrupted: false),
                       .startAttempt(epoch: 2))
        XCTAssertTrue(s.isCurrent(epoch: 2, peerMatches: true))
        XCTAssertFalse(s.isCurrent(epoch: 1, peerMatches: true))
        XCTAssertFalse(s.isCurrent(epoch: 2, peerMatches: false))
        XCTAssertNil(s.finish(epoch: 1, iceReconnected: false,
                              state: .connected, scene: .active,
                              audioInterrupted: false))
    }

    func testSchedulerDefersInBackgroundAndInterruption() {
        var s = P.Scheduler()
        XCTAssertEqual(s.request(state: .connected, scene: .background,
                                 audioInterrupted: false),
                       .deferredUntilForeground)
        XCTAssertEqual(s.request(state: .connected, scene: .active,
                                 audioInterrupted: true),
                       .deferredUntilForeground)
        XCTAssertEqual(s.resumeDeferred(state: .connected, scene: .active,
                                        audioInterrupted: false,
                                        iceReconnected: false),
                       .startAttempt(epoch: 1))
        var t = P.Scheduler()
        _ = t.request(state: .connected, scene: .inactive,
                      audioInterrupted: false)
        XCTAssertNil(t.resumeDeferred(state: .connected, scene: .active,
                                      audioInterrupted: false,
                                      iceReconnected: true))
        XCTAssertFalse(t.deferredRequested)
    }

    func testRestartSequenceOrder() {
        XCTAssertEqual(P.restartSequence.count, 14)
        XCTAssertEqual(P.restartSequence.first, .startGraceTimer)
        XCTAssertEqual(P.restartSequence.last, .restartGraceTimer)
        let clear = P.restartSequence.firstIndex(of: .clearStalePendingCandidates)
        let offer = P.restartSequence.firstIndex(of: .createOfferIceRestart)
        XCTAssertNotNil(clear)
        XCTAssertNotNil(offer)
        XCTAssertLessThan(clear!, offer!)
    }

    func testEligibilityAndReofferValidation() {
        XCTAssertEqual(P.eligibility(.init(
            state: .connected, remoteDescriptionSet: true,
            viewerSession: "s", signalingCapUrl: "https://x"
        )),
        .eligible)
        XCTAssertEqual(P.eligibility(.init(
            state: .idle, remoteDescriptionSet: true,
            viewerSession: "s", signalingCapUrl: "https://x"
        )),
        .notConnected)
        XCTAssertEqual(P.eligibility(.init(
            state: .connected, remoteDescriptionSet: false,
            viewerSession: "s", signalingCapUrl: "https://x"
        )),
        .remoteDescriptionNotSet)
        XCTAssertEqual(P.eligibility(.init(
            state: .connected, remoteDescriptionSet: true,
            viewerSession: " ", signalingCapUrl: "https://x"
        )),
        .escalate(.missingViewerSession))
        XCTAssertEqual(P.eligibility(.init(
            state: .connected, remoteDescriptionSet: true,
            viewerSession: "s", signalingCapUrl: nil
        )),
        .escalate(.missingSignalingCap))
        let fields = P.reofferFields(viewerSession: " s ",
                                     mungedOfferSdp: "v=0")
        XCTAssertEqual(fields?.viewerSession, "s")
        XCTAssertEqual(fields?.voiceServerType, "webrtc")
        XCTAssertEqual(fields?.jsepType, "offer")
        XCTAssertNil(P.reofferFields(viewerSession: " ",
                                     mungedOfferSdp: "v=0"))
        XCTAssertNil(P.validateAnswer(type: "answer", sdp: "v=0"))
        XCTAssertEqual(P.validateAnswer(type: "offer", sdp: "v=0"),
                       .answerWrongType("offer"))
        XCTAssertEqual(P.validateAnswer(type: "answer", sdp: " "),
                       .answerRejectedOrBlank)
    }

    func testBoundedTrickleAndEscalation() {
        XCTAssertEqual(P.effectiveGatheringTimeoutMs(requested: 0), 15_000)
        XCTAssertEqual(P.effectiveGatheringTimeoutMs(requested: -5), 15_000)
        XCTAssertEqual(P.trickleOutcome(gatheringComplete: true,
                                        elapsedMs: 99_999,
                                        requestedTimeoutMs: 0),
                       .gatheringComplete)
        XCTAssertEqual(P.trickleOutcome(gatheringComplete: false,
                                        elapsedMs: 15_000,
                                        requestedTimeoutMs: 0),
                       .gatheringTimedOut)
        XCTAssertEqual(P.trickleOutcome(gatheringComplete: false,
                                        elapsedMs: 14_999,
                                        requestedTimeoutMs: 15_000),
                       .keepPolling)
        let kept = P.PreservedUserState(
            microphoneMuted: true, pushToTalkEnabled: true,
            listenOnly: false, perPeerVolumes: ["a": 0.5]
        )
        XCTAssertEqual(P.escalation(for: .graceExpired, cancelled: false,
                                    preserving: kept),
                       .reprovisionPreserving(kept))
        XCTAssertEqual(P.escalation(for: .graceExpired, cancelled: true,
                                    preserving: kept),
                       .propagateCancellation)
        XCTAssertNil(P.escalation(for: nil, cancelled: false,
                                  preserving: kept))
    }

    func testIosShellSurfaceTouchAndScene() {
        let live = P.shellSurface(state: .connected,
                                  restartInFlight: false, scene: .active)
        XCTAssertEqual(live.reconnectTitle, "Reconnect Voice")
        XCTAssertTrue(live.reconnectEnabled)
        XCTAssertEqual(live.touchTargetPt, 48)
        XCTAssertTrue(live.respectsSafeArea)
        XCTAssertEqual(live.statusText, "Voice connected")
        let busy = P.shellSurface(state: .connected,
                                  restartInFlight: true, scene: .active)
        XCTAssertFalse(busy.reconnectEnabled)
        XCTAssertEqual(busy.statusText, "Voice reconnecting…")
        XCTAssertTrue(busy.announceOncePerEpisode)
        let bg = P.shellSurface(state: .connected,
                                restartInFlight: true, scene: .background)
        XCTAssertFalse(bg.reconnectEnabled)
        XCTAssertFalse(bg.announceOncePerEpisode)
        XCTAssertEqual(P.shellSurface(state: .failed,
                                      restartInFlight: false,
                                      scene: .active).statusText,
                       "Voice disconnected")
    }
}

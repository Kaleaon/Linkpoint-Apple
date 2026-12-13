// XCTest goldens for VoiceControllerMirrorPolicy.swift
// (mirror cycle 527, Android ba3b8bc1 PR #346 + #387 ninth
// channel). UNVERIFIED-ON-APPLE: no Xcode on this VM;
// goldens cross-checked by python replica.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class VoiceControllerMirrorPolicyTests: XCTestCase {
    func testNineChannels() {
        XCTAssertEqual(VoiceMirrorChannel.allCases.count, 9)
        XCTAssertTrue(
            VoiceMirrorChannel.allCases.contains(.audioSessionSuspended)
        )
    }

    func testCommitAcceptsCurrentAndRejectsStaleSequence() {
        let gate = VoiceMirrorGate()
        let id = gate.beginSession(sessionId: "s1")!
        XCTAssertTrue(gate.commit(id, channel: .state, sequence: 1))
        XCTAssertFalse(gate.commit(id, channel: .state, sequence: 1))
        XCTAssertFalse(gate.commit(id, channel: .state, sequence: 0))
        XCTAssertTrue(gate.commit(id, channel: .state, sequence: 2))
        // Sequences are per-channel.
        XCTAssertTrue(gate.commit(id, channel: .failure, sequence: 1))
    }

    func testNewSessionDropsOldIdentityImmediately() {
        let gate = VoiceMirrorGate()
        let old = gate.beginSession(sessionId: "s1")!
        let new = gate.beginSession(sessionId: "s2")!
        XCTAssertFalse(gate.isCurrent(old))
        XCTAssertFalse(gate.commit(old, channel: .events, sequence: 99))
        XCTAssertTrue(gate.commit(new, channel: .events, sequence: 1))
    }

    func testAbaSameSessionIdNewGeneration() {
        let gate = VoiceMirrorGate()
        let first = gate.beginSession(sessionId: "s1")!
        XCTAssertEqual(gate.teardown(first) { _ in true }, .joined)
        let second = gate.beginSession(sessionId: "s1")!
        XCTAssertNotEqual(first, second)
        XCTAssertGreaterThan(second.generation, first.generation)
        XCTAssertFalse(gate.commit(first, channel: .state, sequence: 5))
        XCTAssertTrue(gate.commit(second, channel: .state, sequence: 1))
    }

    func testTeardownClearsBeforeJoin() {
        let gate = VoiceMirrorGate()
        let id = gate.beginSession(sessionId: "s1")!
        var commitDuringJoin: Bool?
        let outcome = gate.teardown(id) { _ in
            commitDuringJoin = gate.commit(id, channel: .state, sequence: 7)
            return true
        }
        XCTAssertEqual(outcome, .joined)
        XCTAssertEqual(commitDuringJoin, false)
    }

    func testJoinTimeoutQuarantines() {
        let gate = VoiceMirrorGate()
        let id = gate.beginSession(sessionId: "s1")!
        var seenTimeout: Int?
        let outcome = gate.teardown(id) { ms in
            seenTimeout = ms
            return false
        }
        XCTAssertEqual(outcome, .quarantined)
        XCTAssertEqual(seenTimeout, 250)
        XCTAssertTrue(gate.isQuarantined(id))
        XCTAssertFalse(gate.commit(id, channel: .state, sequence: 1))
        // Same sessionId rejoins under a fresh generation.
        let again = gate.beginSession(sessionId: "s1")!
        XCTAssertTrue(gate.commit(again, channel: .state, sequence: 1))
    }

    func testTeardownNotCurrent() {
        let gate = VoiceMirrorGate()
        let id = gate.beginSession(sessionId: "s1")!
        _ = gate.beginSession(sessionId: "s2")
        XCTAssertEqual(gate.teardown(id) { _ in true }, .notCurrent)
    }

    func testParcelVoiceNilClears() {
        let gate = VoiceMirrorGate()
        let id = gate.beginSession(sessionId: "s1")!
        XCTAssertTrue(gate.commitParcelVoice(
            id, sequence: 1, channelUri: "sip:parcel@example"
        ))
        XCTAssertEqual(gate.currentChannelUri(), "sip:parcel@example")
        XCTAssertTrue(gate.commitParcelVoice(
            id, sequence: 2, channelUri: nil
        ))
        XCTAssertNil(gate.currentChannelUri())
        XCTAssertTrue(gate.commitParcelVoice(
            id, sequence: 3, channelUri: ""
        ))
        XCTAssertNil(gate.currentChannelUri())
    }

    func testPttPressRelease() {
        let ptt = PttRearmGate()
        XCTAssertTrue(ptt.press())
        XCTAssertTrue(ptt.isActive)
        XCTAssertTrue(ptt.press()) // repeat press while held
        ptt.release()
        XCTAssertFalse(ptt.isActive)
        XCTAssertTrue(ptt.press())
    }

    func testPttCutRequiresReleaseAndFreshPress() {
        let ptt = PttRearmGate()
        XCTAssertTrue(ptt.press())
        ptt.cut()
        XCTAssertFalse(ptt.isActive)
        XCTAssertFalse(ptt.press()) // still held, no silent rearm
        ptt.release()
        XCTAssertTrue(ptt.press())
    }

    func testPttCutWhileNotHeld() {
        let ptt = PttRearmGate()
        ptt.cut()
        XCTAssertTrue(ptt.press())
    }
}

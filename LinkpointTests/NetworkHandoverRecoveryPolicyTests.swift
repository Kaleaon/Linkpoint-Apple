// XCTest mirror of NetworkHandoverRecoveryVectors.py (cycle
// 424, STAGED). Apple proof pending — no Xcode on this VM.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class NetworkHandoverRecoveryPolicyTests: XCTestCase {
    typealias P = NetworkHandoverRecoveryPolicy

    func testGenerationBumpsOnlyOnRestoreOrHandover() {
        var g = P.NetworkGeneration()
        g.setOnline(true); XCTAssertEqual(g.generation, 0)
        g.setOnline(false); XCTAssertEqual(g.generation, 0)
        g.setOnline(true); XCTAssertEqual(g.generation, 1)
        g.notifyHandover()
        XCTAssertTrue(g.isOnline); XCTAssertEqual(g.generation, 2)
    }

    func testStaleInterfaceOfflineIsIgnored() {
        var t = P.InterfaceTracker()
        XCTAssertEqual(t.apply(.init(interfaceID: "wifi", online: true)), .online)
        XCTAssertEqual(t.apply(.init(interfaceID: "cell", online: true)), .handover)
        XCTAssertEqual(t.handoverCount, 1)
        XCTAssertEqual(t.apply(.init(interfaceID: "wifi", online: false)),
                       .ignoreStaleOffline)
        XCTAssertTrue(t.monitor.isOnline)
        XCTAssertEqual(t.apply(.init(interfaceID: "cell", online: false)),
                       .markOffline)
        XCTAssertEqual(t.apply(.init(interfaceID: "wifi", online: true)), .online)
        XCTAssertEqual(t.handoverCount, 2)
    }

    func testGenerationReactionDefersInBackground() {
        XCTAssertEqual(P.generationReaction(
            newGeneration: 2, lastGeneration: 1, isOnline: true,
            state: .connected, appIsActive: true
        ), .rebindNow)
        XCTAssertEqual(P.generationReaction(
            newGeneration: 2, lastGeneration: 1, isOnline: true,
            state: .connected, appIsActive: false
        ), .deferUntilActive)
        XCTAssertEqual(P.generationReaction(
            newGeneration: 1, lastGeneration: 1, isOnline: true,
            state: .connected, appIsActive: true
        ), .ignore)
    }

    func testEventQueueSteps() {
        XCTAssertEqual(P.eventQueueStep(status: 200, failures: 0, isOnline: false),
                       .waitForOnline)
        XCTAssertEqual(P.eventQueueStep(status: 404, failures: 0, isOnline: true),
                       .exit(.gone404))
        for status in [499, 502, 503, 504] {
            XCTAssertEqual(P.eventQueueStep(status: status, failures: 7,
                                            isOnline: true), .heldPollContinue)
        }
        XCTAssertEqual(P.eventQueueStep(status: nil, failures: 0, isOnline: true),
                       .transientFailure(backoffMs: 1_000))
        XCTAssertEqual(P.eventQueueStep(status: nil, failures: 14, isOnline: true),
                       .exit(.maxFailures))
        XCTAssertFalse(P.capRefreshDecision(goneRefreshes: 4).refresh)
        XCTAssertEqual(P.capRefreshDecision(goneRefreshes: 3).delayMs, 3_000)
    }

    func testCancellableLoginAndTeleport() {
        XCTAssertTrue(P.cancelLoginTearsDownSession(state: .connecting))
        XCTAssertFalse(P.cancelLoginTearsDownSession(state: .connected))
        XCTAssertFalse(P.cancelConnectionActs(state: .disconnected))
        XCTAssertFalse(P.logoutCompletionTearsDown(
            isCurrentLogout: false, state: .loggingOut
        ))
        XCTAssertEqual(P.loginTimeoutError(), .timedOut(seconds: 45))
        XCTAssertTrue(P.teleportDeadlineFires(
            cancelled: false, askedAtMs: 100, attemptMatches: true,
            phase: .contacting
        ))
        XCTAssertFalse(P.teleportDeadlineFires(
            cancelled: true, askedAtMs: 100, attemptMatches: true,
            phase: .contacting
        ))
        XCTAssertFalse(P.teleportProgressAccepted(
            hasSession: true, cancelled: true, requireActive: true
        ))
        XCTAssertEqual(P.preparingPercent(currentPercent: 40), 65)
        XCTAssertEqual(P.preparingPercent(currentPercent: 90), 90)
    }

    func testWatchdogAndRebindGates() {
        XCTAssertEqual(P.watchdogAction(hasRecovery: false, isOnline: true,
                                        state: .reconnecting), .disconnectNow)
        XCTAssertEqual(P.watchdogAction(hasRecovery: true, isOnline: false,
                                        state: .reconnecting), .waitForOnline)
        XCTAssertEqual(P.watchdogAction(hasRecovery: true, isOnline: true,
                                        state: .reconnecting), .probeRebind)
        XCTAssertTrue(P.canRebindTransport(state: .connected,
                                           hasRootCircuit: true,
                                           rootRebindOK: true))
        XCTAssertFalse(P.canRebindCircuit(closed: true))
        let fields = P.startPingCheckFields(pingID: 0x1FF, oldestUnacked: -1)
        XCTAssertEqual(fields.pingID, 255)
        XCTAssertEqual(fields.oldestUnacked, 4_294_967_295)
    }

    func testDisconnectNoticeAndReconnectGate() {
        let notice = P.DisconnectNotice(reason: "Connection lost",
                                        regionName: "Ahern", timestampMs: 0)
        XCTAssertEqual(notice.formattedDetail(), "Connection lost in Ahern.")
        XCTAssertEqual(notice.reconnectLabel, "Reconnect to Ahern")
        let blank = P.DisconnectNotice(reason: " ", regionName: nil,
                                       timestampMs: 0)
        XCTAssertEqual(blank.formattedDetail(),
                       "The simulator stopped responding.")
        XCTAssertEqual(blank.reconnectLabel, "Reconnect")
        XCTAssertFalse(P.shouldRecordDisconnectNotice(userInitiatedLogout: true))
        XCTAssertTrue(P.canReconnect(working: false, name: "Joe Resident",
                                     password: "x", tosAccepted: true))
        XCTAssertFalse(P.canReconnect(working: false, name: "Joe Resident",
                                      password: "x", tosAccepted: false))
    }

    func testKickedDisconnectBannerIsAcknowledgeOnly() {
        let kicked = P.disconnectBannerActions(
            kicked: true, hasRetainedChat: true
        )
        XCTAssertFalse(kicked.showReconnect)
        XCTAssertFalse(kicked.showDismiss)
        XCTAssertTrue(kicked.showAcknowledge)
        XCTAssertFalse(kicked.showViewChat)

        let dropped = P.disconnectBannerActions(
            kicked: false, hasRetainedChat: true
        )
        XCTAssertTrue(dropped.showReconnect)
        XCTAssertTrue(dropped.showDismiss)
        XCTAssertFalse(dropped.showAcknowledge)
        XCTAssertTrue(dropped.showViewChat)
        XCTAssertFalse(
            P.disconnectBannerActions(
                kicked: false, hasRetainedChat: false
            ).showViewChat
        )

        let plain = P.DisconnectNotice(
            reason: "Connection lost", regionName: nil, timestampMs: 0
        )
        XCTAssertFalse(plain.kicked)
        XCTAssertEqual(plain.bannerMessage, "Connection lost.")
        XCTAssertEqual(plain.primaryBannerLabel, "Reconnect")

        let kickedNotice = P.DisconnectNotice(
            reason: "Kicked from region", regionName: "Ahern",
            timestampMs: 0, kicked: true
        )
        XCTAssertTrue(kickedNotice.kicked)
        XCTAssertEqual(
            kickedNotice.bannerMessage,
            "You were disconnected. Kicked from region in Ahern."
        )
        XCTAssertEqual(kickedNotice.primaryBannerLabel, "Acknowledge")
    }

    func testLocalizedDisconnectNoticeStrings() {
        let strings = P.DisconnectNoticeStrings(
            defaultReason: "Keine Antwort",
            kickedTitle: "Du wurdest getrennt",
            acknowledgeLabel: "Verstanden",
            reconnectLabel: "Erneut verbinden",
            reconnectToRegionTemplate: "Erneut mit {region} verbinden",
            detailInRegionTemplate: "{detail} in {region}."
        )
        let dropped = P.DisconnectNotice(
            reason: " ", regionName: "Ahern", timestampMs: 0
        )
        XCTAssertEqual(
            dropped.localizedBannerMessage(strings: strings),
            "Keine Antwort in Ahern."
        )
        XCTAssertEqual(
            dropped.localizedPrimaryBannerLabel(strings: strings),
            "Erneut mit Ahern verbinden"
        )
        let kicked = P.DisconnectNotice(
            reason: "Kicked", regionName: nil,
            timestampMs: 0, kicked: true
        )
        XCTAssertEqual(
            kicked.localizedBannerMessage(strings: strings),
            "Du wurdest getrennt. Kicked."
        )
        XCTAssertEqual(
            kicked.localizedPrimaryBannerLabel(strings: strings),
            "Verstanden"
        )
        // English defaults keep the exact policy strings.
        XCTAssertEqual(
            kicked.bannerMessage,
            kicked.localizedBannerMessage(
                strings: P.DisconnectNoticeStrings()
            )
        )
        XCTAssertEqual(
            dropped.primaryBannerLabel,
            dropped.localizedPrimaryBannerLabel(
                strings: P.DisconnectNoticeStrings()
            )
        )
    }

    func testRetainedChatSnapshot() {
        typealias Line = P.RetainedChatLine
        let snapshot = P.retainedChatSnapshot(lines: [
            Line(
                channel: .group, entryId: 3, fromName: "Maya",
                text: "group line", outgoing: false,
                timestampMs: 3_000
            ),
            Line(
                channel: .local, entryId: 1, fromName: "Maya",
                text: "local line", outgoing: false,
                timestampMs: 1_000
            ),
            Line(
                channel: .im, entryId: 2, fromName: "Jules",
                text: "  ", outgoing: true, timestampMs: 2_000
            ),
            Line(
                channel: .local, entryId: 4, fromName: "System",
                text: "Region connection lost.",
                outgoing: false, timestampMs: 3_000
            ),
        ])
        // Chronological across channels, blank dropped,
        // same-timestamp local ahead of group.
        XCTAssertEqual(
            snapshot.lines.map(\.text),
            ["local line", "Region connection lost.", "group line"]
        )
        XCTAssertFalse(snapshot.isEmpty)
        XCTAssertTrue(
            P.retainedChatSnapshot(lines: []).isEmpty
        )
        // Identity carries the channel: equal entry ids in
        // different channels stay distinct rows.
        XCTAssertNotEqual(
            Line(
                channel: .local, entryId: 7, fromName: "A",
                text: "x", outgoing: false, timestampMs: 0
            ).id,
            Line(
                channel: .group, entryId: 7, fromName: "A",
                text: "x", outgoing: false, timestampMs: 0
            ).id
        )
    }

    func testRedaction() {
        for key in ["seedCapability", "sessionId", "circuit_code",
                    "capabilityUrl", "password"] {
            XCTAssertTrue(P.isSensitiveKey(key), key)
        }
        XCTAssertFalse(P.isSensitiveKey("region"))
        XCTAssertEqual(P.sanitize(["region": nil])["region"], "null")
        XCTAssertEqual(P.sanitize(["token": "abc"])["token"], "[REDACTED]")
    }
}

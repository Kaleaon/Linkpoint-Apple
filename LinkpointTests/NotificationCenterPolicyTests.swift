// Mirror cycle 434 (iOS, STAGED): XCTest mirror of Android PR76
// f8a07de4 tests. UNVERIFIED-ON-APPLE (no Xcode).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class NotificationCenterPolicyTests: XCTestCase {
    typealias P = NotificationCenterPolicy

    func testWireIDs() {
        XCTAssertEqual(P.alertMessageLow, 134)
        XCTAssertEqual(P.agentAlertMessageLow, 135)
        XCTAssertEqual(P.loadURLLow, 194)
        XCTAssertEqual(P.imMessageBox, 1)
        XCTAssertEqual(P.imGotoURL, 28)
        XCTAssertEqual(P.imFromTaskAsAlert, 31)
        XCTAssertEqual(P.imTypingStart, 41)
        XCTAssertEqual(P.imTypingStop, 42)
    }

    func testLoadURLValidator() {
        XCTAssertEqual(P.validateLoadURL("https://marketplace.secondlife.com/orders?id=42"),
                       .valid(url: "https://marketplace.secondlife.com/orders?id=42",
                              scheme: "https", host: "marketplace.secondlife.com"))
        XCTAssertEqual(P.validateLoadURL("  http://example.org/x  "),
                       .valid(url: "http://example.org/x", scheme: "http", host: "example.org"))
        XCTAssertEqual(P.validateLoadURL(nil), .rejected(reason: "Empty URL"))
        XCTAssertEqual(P.validateLoadURL("   "), .rejected(reason: "Empty URL"))
        XCTAssertEqual(P.validateLoadURL("javascript:alert(1)"),
                       .rejected(reason: "Unsupported scheme 'javascript' (only https and http are allowed)"))
        XCTAssertEqual(P.validateLoadURL("secondlife:///app/agent/x/about"),
                       .rejected(reason: "Unsupported scheme 'secondlife' (only https and http are allowed)"))
        XCTAssertEqual(P.validateLoadURL("example.com/path"),
                       .rejected(reason: "Missing URL scheme"))
        XCTAssertEqual(P.validateLoadURL("https:///path"),
                       .rejected(reason: "URL must include a destination host"))
        XCTAssertEqual(P.validateLoadURL("https://exa mple.com"),
                       .rejected(reason: "URL contains invalid whitespace or control characters"))
    }

    func testGotoURLPayload() {
        let bucket = Array("https://example.org/a\0\0".utf8)
        let fromBucket = P.parseGotoURLPayload(message: " Visit ", binaryBucket: bucket)
        XCTAssertEqual(fromBucket.prompt, "Visit")
        XCTAssertEqual(fromBucket.url, "https://example.org/a")
        let fromMessage = P.parseGotoURLPayload(
            message: "Go to https://example.org/b.", binaryBucket: []
        )
        XCTAssertEqual(fromMessage.url, "https://example.org/b")
        XCTAssertEqual(fromMessage.prompt, "Go to")
        let none = P.parseGotoURLPayload(message: " hello ", binaryBucket: [])
        XCTAssertEqual(none.prompt, "hello"); XCTAssertEqual(none.url, "")
    }

    func testScriptPermissionCaution() {
        XCTAssertTrue(P.isDebitRequest(questions: 0x0002))
        XCTAssertTrue(P.requiresCaution(questions: 0x80000))
        XCTAssertFalse(P.requiresCaution(questions: 0x0010))
        XCTAssertEqual(P.permissionLabels(questions: 0x0002 | 0x0010),
                       ["Debit L$", "Animate Avatar"])
        XCTAssertEqual(P.permissionLabels(questions: 0x80000), ["Transfer L$ (Elevated)"])
        XCTAssertEqual(P.permissionLabels(questions: 0), ["Script Permission (0x0)"])
        XCTAssertEqual(P.scriptAnswerBits(questions: 0x12, grant: true), 0x12)
        XCTAssertEqual(P.scriptAnswerBits(questions: 0x12, grant: false), 0)
        XCTAssertEqual(P.cautionTitle(questions: 0x0002), "L$ Debit Permission Warning")
        XCTAssertEqual(P.cautionTitle(questions: 0x80000), "Elevated Script Permission Warning")
        XCTAssertTrue(P.scriptAuditMessage(objectName: "Vendor", objectOwner: "Owner",
                                           questions: 0x0002, grant: false)
                .hasPrefix("[Script Security Audit] Denied Debit L$"))
        XCTAssertTrue(P.scriptAuditMessage(objectName: "", objectOwner: "",
                                           questions: 0x0010, grant: true)
                .hasPrefix("[Script Permissions] Granted Animate Avatar for Scripted Object (Owner: Unknown)"))
    }

    func testFeedMutationsAndCap() {
        let a = P.alertRecord(nextId: 1, nowMs: 100, message: " Restart ",
                              modal: false)!
        XCTAssertEqual(a.title, "Simulator Alert"); XCTAssertEqual(a.body, "Restart")
        XCTAssertNil(P.alertRecord(nextId: 2, nowMs: 100, message: "  ", modal: true))
        var list = P.add(a, to: [])
        list = P.add(a, to: list)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(P.unreadCount(list), 1)
        list = P.markRead(id: a.id, in: list)
        XCTAssertEqual(list[0].status, .read)
        list = P.dismiss(id: a.id, in: list)
        XCTAssertEqual(list[0].status, .dismissed)
        XCTAssertEqual(list[0].resolutionSummary, "Dismissed")
        XCTAssertEqual(P.clearRead(list).count, 0)
        let many = (0 ..< 250).map {
            NotificationRecord(id: "n\($0)", category: .alerts,
                               kind: .simulatorAlert, title: "T", timestampMs: Int64($0))
        }
        XCTAssertEqual(P.capped(PersistedNotifications(items: many)).items.count, 200)
        XCTAssertNil(P.decode(""))
        XCTAssertNil(P.decode("not json"))
        let roundTrip = P.decode(P.encode(PersistedNotifications(
            items: [a], doNotDisturb: true
        ))!)
        XCTAssertEqual(roundTrip?.items.first?.id, a.id)
        XCTAssertEqual(roundTrip?.doNotDisturb, true)
        XCTAssertEqual(P.storageKey(agentId: "abc"), "notifications_abc")
    }

    func testRecordsAndExpiry() {
        let link = P.webLinkRecord(nextId: 3, nowMs: 200, objectName: "",
                                   objectId: P.nullUUIDString, message: " hi ",
                                   url: " https://example.org/x ")
        XCTAssertEqual(link.subtitle, "Scripted Object")
        XCTAssertEqual(link.host, "example.org")
        XCTAssertNil(link.senderId)
        XCTAssertFalse(link.sessionBound)
        let bad = P.webLinkRecord(nextId: 4, nowMs: 200, objectName: "Obj",
                                  objectId: "id-1", message: "",
                                  url: "javascript:alert(1)")
        XCTAssertNil(bad.host)
        let perm = P.scriptPermissionRecord(nextId: 5, nowMs: 300, taskId: "t",
                                            itemId: "i", objectName: "Vendor",
                                            objectOwner: "Owner", questions: 0x0002,
                                            receivedAt: 250)
        XCTAssertEqual(perm.title, "L$ Debit Permission Warning")
        XCTAssertTrue(perm.requiresCaution); XCTAssertTrue(perm.sessionBound)
        XCTAssertEqual(perm.timestampMs, 250)
        XCTAssertEqual(perm.referenceId, "perm:t:i:2")
        let expired = P.expireSessionBound([perm, link], summary: "Expired (previous session)")
        XCTAssertEqual(expired[0].status, .expired)
        XCTAssertEqual(expired[1].status, .unread)
        let resolved = P.resolveByReference(referenceId: "perm:t:i:2",
                                            status: .resolved, summary: "Denied",
                                            in: [perm])
        XCTAssertEqual(resolved[0].resolutionSummary, "Denied")
        let lure = P.offerRecord(offerId: "o1", nowMs: 400, kind: .lure,
                                 fromName: "Ari", text: "", senderId: "s1")
        XCTAssertTrue(lure.sessionBound)
        XCTAssertEqual(lure.body, "Ari offered you a teleport.")
        let group = P.offerRecord(offerId: "o2", nowMs: 400, kind: .groupInvitation,
                                  fromName: "Ari", text: "", senderId: "g1",
                                  groupName: "Builders", membershipFee: 100)
        XCTAssertFalse(group.sessionBound)
        XCTAssertEqual(group.body, "Invited by Ari · Fee: L$100")
    }

    func testDrawerDNDAndTyping() {
        XCTAssertNil(P.badgeLabel(unread: 0))
        XCTAssertEqual(P.badgeLabel(unread: 7), "7")
        XCTAssertEqual(P.badgeLabel(unread: 150), "99+")
        XCTAssertEqual(P.bellAccessibilityLabel(unread: 2, hasCaution: true,
                                                doNotDisturb: true),
                       "Notifications, 2 unread, security warning pending, Do Not Disturb enabled")
        XCTAssertFalse(P.showOffersBanner(doNotDisturb: true, zen: false))
        XCTAssertTrue(P.showCautionModal(hasCautionPrompt: true))
        XCTAssertFalse(P.showScriptPermissionBanner(hasPrompt: true,
                                                    hasCautionPrompt: false,
                                                    doNotDisturb: true, zen: false))
        XCTAssertEqual(P.emptyStateLabel(tab: .links), "No notifications in Links")
        var peers = P.typingPeers([], dialog: 41, from: "peer", fromGroup: false)
        XCTAssertEqual(peers, ["peer"])
        peers = P.typingPeers(peers, dialog: 42, from: "peer", fromGroup: false)
        XCTAssertTrue(peers.isEmpty)
        peers = P.typingPeers(["peer"], dialog: 0, from: "peer", fromGroup: false)
        XCTAssertTrue(peers.isEmpty)
        XCTAssertEqual(P.typingIndicatorLabel(name: "Ari"), "Ari is typing…")
        XCTAssertFalse(P.offerBlockable(isGroupInvitation: true,
                                        fromAgentId: "x", selfId: "me"))
        XCTAssertFalse(P.offerBlockable(isGroupInvitation: false,
                                        fromAgentId: "me", selfId: "me"))
        XCTAssertTrue(P.offerBlockable(isGroupInvitation: false,
                                       fromAgentId: "x", selfId: "me"))
    }

    func testResolveTargetDialogAndDismissNonHeadDialog() {
        struct StubDialog: Equatable {
            let id: String
        }

        let dialogs = [StubDialog(id: "d1"), StubDialog(id: "d2"), StubDialog(id: "d3")]

        // Targeted non-head dialog resolves directly instead of returning queue head.
        XCTAssertEqual(
            P.resolveTargetDialog(in: dialogs, targetId: "d2", id: \.id),
            StubDialog(id: "d2")
        )
        // Nil or missing targetId falls back to queue head.
        XCTAssertEqual(
            P.resolveTargetDialog(in: dialogs, targetId: nil, id: \.id),
            StubDialog(id: "d1")
        )
        XCTAssertEqual(
            P.resolveTargetDialog(in: dialogs, targetId: "missing", id: \.id),
            StubDialog(id: "d1")
        )
        XCTAssertNil(
            P.resolveTargetDialog(in: [StubDialog](), targetId: "d2", id: \.id)
        )

        // Dismissing a non-head dialog matches only that ID and never falls back to head.
        XCTAssertEqual(
            P.dialogToDismiss(in: dialogs, dismissedId: "d2", id: \.id),
            StubDialog(id: "d2")
        )
        XCTAssertNil(
            P.dialogToDismiss(in: dialogs, dismissedId: "already-answered", id: \.id)
        )
    }
}

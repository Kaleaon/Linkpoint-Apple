// XCTest goldens for ChatDirectReplyPolicy.swift
// (mirror cycle 532, Android PR #381 RemoteInput inline
// direct-reply, merge 3bb6ed93). UNVERIFIED-ON-APPLE:
// no Xcode on this VM; goldens cross-checked by python
// replica.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ChatDirectReplyPolicyTests: XCTestCase {
    final class LogBox { var entries: [String] = [] }

    private let peer = UUID(
        uuidString: "11111111-2222-3333-4444-555555555555"
    )!
    private let session = UUID(
        uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    )!
    private let group = UUID(
        uuidString: "99999999-8888-7777-6666-555555555555"
    )!

    private func imRequest(
        peerId: UUID? = nil, sessionId: UUID? = nil
    ) -> ChatDirectReplyRequest {
        ChatDirectReplyRequest(
            target: .privateIm(
                peerId: peerId, sessionId: sessionId,
                peerName: "Alice Resident"
            ),
            replyText: "On my way", notificationId: 2100,
            channelId: "private_im",
            groupKey: "linkpoint.messages"
        )
    }

    func testSanitizeTrimsAndRejectsBlank() {
        XCTAssertEqual(
            ChatDirectReplyPolicy.sanitizeReplyText(
                "  hello \n"
            ), "hello"
        )
        XCTAssertNil(
            ChatDirectReplyPolicy.sanitizeReplyText("   ")
        )
        XCTAssertNil(
            ChatDirectReplyPolicy.sanitizeReplyText(nil)
        )
        XCTAssertEqual(
            ChatDirectReplyPolicy.keyTextReply,
            "key_direct_reply_text"
        )
    }

    func testReplyActionNeverOpensApp() {
        XCTAssertFalse(
            ChatDirectReplyPolicy.replyActionOpensApp
        )
        XCTAssertTrue(
            ChatDirectReplyPolicy.allowsGeneratedReplies
        )
        XCTAssertNotEqual(
            ChatDirectReplyPolicy.categoryPrivateIm,
            ChatDirectReplyPolicy.categoryGroupChat
        )
    }

    func testExtrasRoundTripPrivateIm() {
        let target = ChatDirectReplyTarget.privateIm(
            peerId: peer, sessionId: session,
            peerName: "Alice Resident"
        )
        let map = ChatDirectReplyPolicy.extras(
            target: target, notificationId: 2100,
            channelId: "private_im", groupKey: "g"
        )
        let parsed = ChatDirectReplyPolicy.parse(
            userInfo: map, rawReplyText: " hi "
        )
        XCTAssertEqual(parsed?.target, target)
        XCTAssertEqual(parsed?.replyText, "hi")
        XCTAssertEqual(parsed?.notificationId, 2100)
        XCTAssertEqual(parsed?.channelId, "private_im")
        XCTAssertEqual(parsed?.groupKey, "g")
    }

    func testExtrasRoundTripGroupAndDefaults() {
        let target = ChatDirectReplyTarget.groupChat(
            groupId: group, groupName: "Builders"
        )
        var map = ChatDirectReplyPolicy.extras(
            target: target, notificationId: -1,
            channelId: "  ", groupKey: ""
        )
        map[ChatDirectReplyPolicy.extraNotificationId] = "-1"
        let parsed = ChatDirectReplyPolicy.parse(
            userInfo: map, rawReplyText: "yo"
        )
        XCTAssertEqual(parsed?.target, target)
        XCTAssertEqual(parsed?.channelId, "group_chat")
        XCTAssertEqual(
            parsed?.groupKey,
            ChatDirectReplyPolicy.defaultGroupKey
        )
        XCTAssertGreaterThanOrEqual(
            parsed?.notificationId ?? 0,
            ChatDirectReplyPolicy
                .fallbackNotificationIdBase
        )
        // Deterministic fallback id.
        XCTAssertEqual(
            parsed?.notificationId,
            ChatDirectReplyPolicy.parse(
                userInfo: map, rawReplyText: "yo"
            )?
                .notificationId
        )
    }

    func testParseRejectsInvalidTargetsAndBlankReply() {
        XCTAssertNil(ChatDirectReplyPolicy.parse(
            userInfo: [
                ChatDirectReplyPolicy.extraTargetType:
                    "private_im",
            ], rawReplyText: "hi"
        ))
        XCTAssertNil(ChatDirectReplyPolicy.parse(
            userInfo: [
                ChatDirectReplyPolicy.extraTargetType:
                    "group_chat",
                ChatDirectReplyPolicy.extraGroupId: "nope",
            ], rawReplyText: "hi"
        ))
        XCTAssertNil(ChatDirectReplyPolicy.parse(
            userInfo: [
                ChatDirectReplyPolicy.extraTargetType:
                    "local_chat",
            ], rawReplyText: "hi"
        ))
        let valid = ChatDirectReplyPolicy.extras(
            target: .groupChat(groupId: group, groupName: "B"),
            notificationId: 1, channelId: "group_chat",
            groupKey: "g"
        )
        XCTAssertNil(ChatDirectReplyPolicy.parse(
            userInfo: valid, rawReplyText: "  "
        ))
    }

    func testChannelAndGroupKeyTrimmed() {
        var map = ChatDirectReplyPolicy.extras(
            target: .privateIm(
                peerId: peer, sessionId: nil, peerName: "A"
            ),
            notificationId: 5, channelId: " private_im ",
            groupKey: " msgs "
        )
        map[ChatDirectReplyPolicy.extraChannelId] =
            " private_im "
        let parsed = ChatDirectReplyPolicy.parse(
            userInfo: map, rawReplyText: "hi"
        )
        XCTAssertEqual(parsed?.channelId, "private_im")
        XCTAssertEqual(parsed?.groupKey, "msgs")
    }

    func testConversationKeyAndTitleFallbacks() {
        XCTAssertEqual(
            ChatDirectReplyTarget.privateIm(
                peerId: peer, sessionId: session,
                peerName: " "
            ).conversationKey,
            "im:11111111-2222-3333-4444-555555555555"
        )
        XCTAssertEqual(
            ChatDirectReplyTarget.groupChat(
                groupId: group, groupName: ""
            )
            .conversationKey,
            "group:99999999-8888-7777-6666-555555555555"
        )
        XCTAssertNil(
            ChatDirectReplyTarget.privateIm(
                peerId: nil, sessionId: nil, peerName: "A"
            )
            .conversationKey
        )
        XCTAssertEqual(
            ChatDirectReplyTarget.privateIm(
                peerId: peer, sessionId: nil, peerName: " "
            )
            .conversationTitle(
                residentFallback: "Resident",
                groupFallback: "Group"
            ),
            "Resident"
        )
    }

    func testRequestCodeDeterministicAndInRange() {
        let a = ChatDirectReplyPolicy.requestCode(
            target: .privateIm(
                peerId: peer, sessionId: session,
                peerName: "A"
            ),
            notificationId: 2100
        )
        let b = ChatDirectReplyPolicy.requestCode(
            target: .privateIm(
                peerId: peer, sessionId: session,
                peerName: "A"
            ),
            notificationId: 2100
        )
        XCTAssertEqual(a, b)
        XCTAssertGreaterThanOrEqual(
            a, ChatDirectReplyPolicy.requestCodeOffset
        )
        XCTAssertLessThan(
            a, ChatDirectReplyPolicy.requestCodeOffset
                + ChatDirectReplyPolicy.requestCodeSpan
        )
    }

    func testReplyTargetEligibility() {
        XCTAssertNotNil(ChatDirectReplyPolicy.replyTarget(
            channelId: "private_im",
            destination: "private_im",
            targetId: peer, title: "Alice"
        ))
        XCTAssertNotNil(ChatDirectReplyPolicy.replyTarget(
            channelId: "group_chat",
            destination: "group_chat",
            targetId: group, title: "Builders"
        ))
        // Mismatched destination: no reply action.
        XCTAssertNil(ChatDirectReplyPolicy.replyTarget(
            channelId: "group_chat",
            destination: "private_im",
            targetId: group, title: "Builders"
        ))
        XCTAssertNil(ChatDirectReplyPolicy.replyTarget(
            channelId: "local_chat",
            destination: "local_chat",
            targetId: peer, title: "Local"
        ))
        XCTAssertNil(ChatDirectReplyPolicy.replyTarget(
            channelId: "private_im",
            destination: "private_im",
            targetId: nil, title: "Alice"
        ))
    }

    private struct SendError: Error {}

    private func dispatcher(
        connected: Bool = true,
        resolve: @escaping (UUID) -> UUID? = { _ in nil },
        sendIm: @escaping (UUID, String, String?) throws
            -> Void = { _, _, _ in },
        sendGroup: @escaping (UUID, String) throws -> Void
            = { _, _ in },
        blockedNotice: @escaping (UUID) -> String?
            = { _ in nil },
        log: LogBox
    ) -> ChatDirectReplyDispatcher {
        ChatDirectReplyDispatcher(
            isConnected: { connected },
            resolvePeerIdForSession: resolve,
            sendPrivateIm: sendIm,
            sendGroupChat: sendGroup,
            onReplySent: { _ in log.entries.append("sent") },
            onReplyDisconnected: { _ in
                log.entries.append("disconnected")
            },
            onReplyUnresolved: { _ in
                log.entries.append("unresolved")
            },
            imSendBlockedNotice: blockedNotice,
            onReplyBlocked: { _, notice in
                log.entries.append("blocked:" + notice)
            }
        )
    }

    func testDispatchPrivateImDirectAndSessionLookup() {
        let log = LogBox()
        var sent: [(UUID, String, String?)] = []
        let d = dispatcher(
            resolve: { $0 == self.session ? self.peer : nil },
            sendIm: { sent.append(($0, $1, $2)) },
            log: log
        )
        XCTAssertEqual(
            d.dispatch(imRequest(peerId: peer)),
            .sent(imRequest(peerId: peer))
        )
        XCTAssertEqual(
            d.dispatch(imRequest(sessionId: session)),
            .sent(imRequest(sessionId: session))
        )
        XCTAssertEqual(sent.count, 2)
        XCTAssertEqual(sent[0].0, peer)
        XCTAssertEqual(sent[1].0, peer)
        XCTAssertEqual(sent[0].2, "Alice Resident")
        XCTAssertEqual(log.entries, ["sent", "sent"])
    }

    func testDispatchUnresolvedStillCallsBack() {
        let log = LogBox()
        let d = dispatcher(log: log)
        let req = imRequest(sessionId: session)
        XCTAssertEqual(d.dispatch(req), .unresolved(req))
        XCTAssertEqual(log.entries, ["unresolved"])
    }

    func testDispatchGroupChat() {
        let log = LogBox()
        var sent: [(UUID, String)] = []
        let d = dispatcher(
            sendGroup: { sent.append(($0, $1)) }, log: log
        )
        let req = ChatDirectReplyRequest(
            target: .groupChat(
                groupId: group, groupName: "Builders"
            ),
            replyText: "hi all", notificationId: 2101,
            channelId: "group_chat", groupKey: "g"
        )
        XCTAssertEqual(d.dispatch(req), .sent(req))
        XCTAssertEqual(sent.first?.0, group)
        XCTAssertEqual(sent.first?.1, "hi all")
        XCTAssertEqual(log.entries, ["sent"])
    }

    func testDispatchDisconnectedAndSendError() {
        let log = LogBox()
        let offline = dispatcher(connected: false, log: log)
        let req = imRequest(peerId: peer)
        XCTAssertEqual(
            offline.dispatch(req), .disconnected(req)
        )
        let failing = dispatcher(
            sendIm: { _, _, _ in throw SendError() },
            log: log
        )
        XCTAssertEqual(
            failing.dispatch(req), .disconnected(req)
        )
        XCTAssertEqual(log.entries, ["disconnected", "disconnected"])
        XCTAssertEqual(offline.dispatch(nil), .ignored)
        XCTAssertEqual(log.entries.count, 2)
    }

    func testDispatchBlockedImNoticeAndGroupUngated() {
        // Session 1479: a 1:1 reply under `@sendim=n` is a
        // blocked outcome carrying the restriction notice
        // (never disconnected wording), the send is not
        // attempted, a per-target exception (nil notice)
        // sends normally, and group chat is never gated.
        let notice = "Sending IMs is blocked by an RLVa "
            + "restriction (@sendim)."
        let log = LogBox()
        var sendCount = 0
        let blocked = dispatcher(
            sendIm: { _, _, _ in sendCount += 1 },
            blockedNotice: { id in
                id == self.peer ? notice : nil
            },
            log: log
        )
        let req = imRequest(peerId: peer)
        XCTAssertEqual(
            blocked.dispatch(req),
            .blocked(req, notice: notice)
        )
        XCTAssertEqual(sendCount, 0)
        XCTAssertEqual(log.entries, ["blocked:" + notice])
        let excepted = dispatcher(
            sendIm: { _, _, _ in sendCount += 1 },
            blockedNotice: { _ in nil },
            log: log
        )
        XCTAssertEqual(excepted.dispatch(req), .sent(req))
        XCTAssertEqual(sendCount, 1)
        let groupReq = ChatDirectReplyRequest(
            target: .groupChat(
                groupId: group, groupName: "Builders"
            ),
            replyText: "hi all", notificationId: 2101,
            channelId: "group_chat", groupKey: "g"
        )
        let groupDispatcher = dispatcher(
            blockedNotice: { _ in notice },
            log: log
        )
        XCTAssertEqual(
            groupDispatcher.dispatch(groupReq),
            .sent(groupReq)
        )
        let plan = ChatDirectReplyPolicy.blockedUpdatePlan(
            request: req, residentFallback: "Resident",
            groupFallback: "Group", notice: notice
        )
        XCTAssertEqual(plan.body, notice)
        XCTAssertNil(plan.bodyLocalizationKey)
        XCTAssertFalse(plan.deepLink.reconnect)
        XCTAssertEqual(
            plan.categoryIdentifier,
            ChatDirectReplyPolicy.categoryPrivateIm
        )
    }

    func testOutgoingReplyDoesNotInflateUnread() {
        var convo = ChatDirectReplyConversation()
        convo.totalUnreadCount = 3
        XCTAssertTrue(convo.recordOutgoingReply(
            senderName: " ", selfFallback: "You",
            text: "  on my way ", timestampMs: 2000
        ))
        XCTAssertEqual(convo.totalUnreadCount, 3)
        XCTAssertEqual(convo.lines.count, 1)
        XCTAssertEqual(convo.lines[0].senderName, "You")
        XCTAssertTrue(convo.lines[0].outgoing)
        XCTAssertFalse(convo.recordOutgoingReply(
            senderName: "You", selfFallback: "You",
            text: "   ", timestampMs: 3000
        ))
        for i in 0 ..< 12 {
            convo.recordOutgoingReply(
                senderName: "You", selfFallback: "You",
                text: "line \(i)", timestampMs: Int64(i)
            )
        }
        XCTAssertEqual(
            convo.lines.count,
            ChatDirectReplyPolicy.maxInboxLines
        )
    }

    func testSentAndDisconnectedUpdatePlans() {
        let req = imRequest(peerId: peer)
        let sent = ChatDirectReplyPolicy.sentUpdatePlan(
            request: req, residentFallback: "Resident",
            groupFallback: "Group"
        )
        XCTAssertEqual(sent.notificationId, 2100)
        XCTAssertEqual(
            sent.threadIdentifier,
            "im:11111111-2222-3333-4444-555555555555"
        )
        XCTAssertEqual(
            sent.categoryIdentifier,
            ChatDirectReplyPolicy.categoryPrivateIm
        )
        XCTAssertTrue(sent.onlyAlertOnce)
        XCTAssertFalse(sent.deepLink.reconnect)
        let failed = ChatDirectReplyPolicy
            .disconnectedUpdatePlan(
                request: req, residentFallback: "Resident",
                groupFallback: "Group",
                failureBody: "Reply not sent"
            )
        XCTAssertEqual(
            failed.categoryIdentifier,
            ChatDirectReplyPolicy.categoryDisconnected
        )
        XCTAssertTrue(failed.deepLink.reconnect)
        XCTAssertEqual(
            failed.bodyLocalizationKey,
            ChatDirectReplyPolicy.disconnectedTextKey
        )
        XCTAssertEqual(failed.deepLink.targetId, peer)
    }

    func testReconnectDecisionAndFlagParsing() {
        XCTAssertEqual(
            chatDirectReplyReconnectDecision(
                state: .reconnecting, reconnect: true
            ),
            .retryActiveRecovery
        )
        XCTAssertEqual(
            chatDirectReplyReconnectDecision(
                state: .disconnected, reconnect: true
            ),
            .resetIfExhaustedAndSchedule
        )
        XCTAssertEqual(
            chatDirectReplyReconnectDecision(
                state: .connected, reconnect: true
            ), .none
        )
        XCTAssertEqual(
            chatDirectReplyReconnectDecision(
                state: .disconnected, reconnect: false
            ),
            .none
        )
        XCTAssertTrue(
            ChatDirectReplyPolicy.parseReconnectFlag("TRUE")
        )
        XCTAssertFalse(
            ChatDirectReplyPolicy.parseReconnectFlag("yes")
        )
        XCTAssertFalse(
            ChatDirectReplyPolicy.parseReconnectFlag(nil)
        )
    }
}

// Session 1979: nil UUID is no identity for direct
// reply targets (Android a84184e1).
final class ChatDirectReplyNilUuid1979Tests: XCTestCase {
    private let nilId = "00000000-0000-0000-0000-000000000000"

    func testNilUuidDirectReply1979() {
        XCTAssertNil(ChatDirectReplyPolicy.parse(
            userInfo: [
                ChatDirectReplyPolicy.extraTargetType:
                    "private_im",
                ChatDirectReplyPolicy.extraPeerId: nilId,
            ], rawReplyText: "hi"))
        XCTAssertNil(ChatDirectReplyPolicy.parse(
            userInfo: [
                ChatDirectReplyPolicy.extraTargetType:
                    "group_chat",
                ChatDirectReplyPolicy.extraGroupId:
                    nilId.uppercased(),
            ], rawReplyText: "hi"))
        // Nil peer beside a real session still resolves
        // to the session; partial-zero peer is kept.
        let session = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
        let parsed = ChatDirectReplyPolicy.parse(
            userInfo: [
                ChatDirectReplyPolicy.extraTargetType:
                    "private_im",
                ChatDirectReplyPolicy.extraPeerId: nilId,
                ChatDirectReplyPolicy.extraSessionId: session,
            ], rawReplyText: "hi")
        XCTAssertEqual(
            parsed?.target,
            .privateIm(
                peerId: nil,
                sessionId: UUID(uuidString: session),
                peerName: ""))
        let partial = "00000000-0000-0000-0000-000000000001"
        XCTAssertNotNil(ChatDirectReplyPolicy.replyTarget(
            channelId: "private_im",
            destination: "private_im",
            targetId: UUID(uuidString: partial),
            title: "Alice"))
        XCTAssertNil(ChatDirectReplyPolicy.replyTarget(
            channelId: "private_im",
            destination: "private_im",
            targetId: UUID(uuidString: nilId),
            title: "Alice"))
        XCTAssertNil(ChatDirectReplyPolicy.replyTarget(
            channelId: "group_chat",
            destination: "group_chat",
            targetId: UUID(uuidString: nilId),
            title: "Builders"))
    }
}

final class ChatDetailMessageSelectionPolicyTests: XCTestCase {
    private let me = UUID(
        uuidString: "00000000-0000-0000-0000-0000000000aa")!
    private let peer = UUID(
        uuidString: "11111111-2222-3333-4444-555555555555")!
    private let derived = UUID(
        uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
    private let conf = UUID(
        uuidString: "22222222-3333-4444-5555-666666666666")!
    private let group = UUID(
        uuidString: "99999999-8888-7777-6666-555555555555")!

    private func entry(
        _ kind: ChatDetailMessageInput.Kind,
        _ session: UUID?, _ text: String
    ) -> ChatDetailMessageInput {
        ChatDetailMessageInput(kind: kind, sessionId: session,
                               fromName: "A", text: text,
                               timestampMs: 1)
    }

    private func select(
        _ selection: ChatDetailSelection,
        chat: [ChatDetailMessageInput],
        selfId: UUID?,
        limit: Int = ChatDetailMessageSelectionPolicy
            .defaultMessageLimit
    ) -> [String] {
        ChatDetailMessageSelectionPolicy.select(
            selection: selection, chat: chat,
            conferenceChat: [conf: (0..<10).map {
                ChatDetailMessage(fromName: "C",
                                  text: "c\($0)",
                                  timestampMs: Int64($0))
            }],
            groupChat: [group: [
                ChatDetailMessage(fromName: "G", text: "g1",
                                  timestampMs: 1)]],
            selfId: selfId,
            imSessionId: { _, _ in self.derived },
            maxMessages: limit).map(\.text)
    }

    func testLocalReadsLocalAndObjectImOnly() {
        let chat = [entry(.local, nil, "l1"),
                    entry(.im, derived, "i1"),
                    entry(.objectIm, nil, "o1"),
                    entry(.other, nil, "x"),
                    entry(.local, nil, "l2")]
        XCTAssertEqual(select(.local, chat: chat, selfId: me),
                       ["l1", "o1", "l2"])
        XCTAssertEqual(
            select(.local, chat: chat, selfId: me, limit: 2),
            ["o1", "l2"])
    }

    func testImUsesDerivedSessionThenPeerFallback() {
        let chat = [entry(.im, derived, "derived"),
                    entry(.im, peer, "peerkey"),
                    entry(.local, nil, "l")]
        let sel = ChatDetailSelection.im(peerId: peer,
                                         peerName: "P")
        XCTAssertEqual(select(sel, chat: chat, selfId: me),
                       ["derived"])
        XCTAssertEqual(select(sel, chat: chat, selfId: nil),
                       ["peerkey"])
    }

    func testConferenceAndGroupReadKeyedStreams() {
        let chat = [entry(.im, conf, "mixed-conf"),
                    entry(.im, group, "mixed-group")]
        XCTAssertEqual(
            select(.conference(sessionId: conf, name: "C"),
                   chat: chat, selfId: me),
            (2..<10).map { "c\($0)" })
        XCTAssertEqual(
            select(.group(groupId: group, groupName: "G"),
                   chat: chat, selfId: me), ["g1"])
        XCTAssertEqual(
            select(.conference(sessionId: peer, name: "C"),
                   chat: chat, selfId: me), [])
    }

    func testNonPositiveLimitAndDraftKeys() {
        let chat = [entry(.local, nil, "l")]
        XCTAssertEqual(
            select(.local, chat: chat, selfId: me, limit: 0),
            [])
        XCTAssertEqual(
            select(.local, chat: chat, selfId: me, limit: -3),
            [])
        XCTAssertEqual(ChatDetailSelection.local.draftStorageKey,
                       "local")
        XCTAssertEqual(
            ChatDetailSelection.im(peerId: peer, peerName: "P")
                .draftStorageKey,
            "im:11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(
            ChatDetailSelection.group(groupId: group,
                                      groupName: "G")
                .draftStorageKey,
            "group:99999999-8888-7777-6666-555555555555")
    }
}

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

    @MainActor
    func testLiveScriptAndLoadUrlOffersMapWithoutDuplicatesOnReemission() {
        let store = SocialChatStore()
        var liveWebLinkNotifications: [NotificationRecord] = []
        store.onLiveWebLinkNotification = { record in
            liveWebLinkNotifications.append(record)
        }

        let scriptOffer = LiveScriptPermissionOffer(
            offerId: "offer-perm-1",
            taskId: "11111111-1111-1111-1111-111111111111",
            itemId: "22222222-2222-2222-2222-222222222222",
            objectName: "Dance Ball",
            objectOwner: "Host Resident",
            questions: 0x0010
        )
        let urlOffer = LiveLoadUrlOffer(
            offerId: "offer-url-1",
            objectName: "Info Kiosk",
            objectId: "33333333-3333-3333-3333-333333333333",
            message: "Read the event guide",
            url: "https://example.com/guide"
        )

        // First emission maps both offers into SocialChatStore.
        let firstCreated = store.applyLiveScriptAndUrlOffers(
            scriptPermissions: [scriptOffer],
            loadUrls: [urlOffer],
            nowMs: 1_700_000_000_000
        )
        XCTAssertEqual(store.pendingScriptPermissions.count, 1)
        XCTAssertEqual(store.pendingScriptPermissions.first?.id, scriptOffer.promptId)
        XCTAssertEqual(store.pendingScriptPermissions.first?.objectName, "Dance Ball")
        XCTAssertEqual(store.pendingScriptPermissions.first?.objectOwner, "Host Resident")
        XCTAssertEqual(firstCreated.count, 1)
        XCTAssertEqual(firstCreated.values.first, "offer-url-1")
        XCTAssertEqual(liveWebLinkNotifications.count, 1)
        XCTAssertEqual(store.notifications.filter { $0.kind == .scriptPermission }.count, 1)
        XCTAssertEqual(store.notifications.filter { $0.kind == .webLink }.count, 1)

        // Re-emission of the same active offers (e.g. unrelated offer changed) must not duplicate.
        let secondCreated = store.applyLiveScriptAndUrlOffers(
            scriptPermissions: [scriptOffer],
            loadUrls: [urlOffer],
            nowMs: 1_700_000_001_000
        )
        XCTAssertTrue(secondCreated.isEmpty)
        XCTAssertEqual(store.pendingScriptPermissions.count, 1)
        XCTAssertEqual(liveWebLinkNotifications.count, 1)
        XCTAssertEqual(store.notifications.filter { $0.kind == .scriptPermission }.count, 1)
        XCTAssertEqual(store.notifications.filter { $0.kind == .webLink }.count, 1)

        // A new LoadURL offer arriving alongside the existing offers adds only the new one.
        let urlOffer2 = LiveLoadUrlOffer(
            offerId: "offer-url-2",
            objectName: "Vendor",
            objectId: "44444444-4444-4444-4444-444444444444",
            message: "Marketplace listing",
            url: "https://example.com/shop"
        )
        let thirdCreated = store.applyLiveScriptAndUrlOffers(
            scriptPermissions: [scriptOffer],
            loadUrls: [urlOffer, urlOffer2],
            nowMs: 1_700_000_002_000
        )
        XCTAssertEqual(thirdCreated.count, 1)
        XCTAssertEqual(thirdCreated.values.first, "offer-url-2")
        XCTAssertEqual(liveWebLinkNotifications.count, 2)
        XCTAssertEqual(store.notifications.filter { $0.kind == .webLink }.count, 2)
    }

    @MainActor
    func testScriptPermissionGrantDenyAndLocalDismissAfterTransportFailure() {
        let store = SocialChatStore()
        var recordedReplies: [(promptId: String, answerBits: Int, wireId: UInt32)] = []
        store.onAnswerScriptPermission = { prompt, answerBits, wireId in
            recordedReplies.append((prompt.id, answerBits, wireId))
            return .sent(wireId: wireId, answerBits: answerBits)
        }

        // 1. Grant sends ScriptAnswerYes (0xFFFF0084) with requested bits, logs audit, and clears prompt.
        let grantOffer = LiveScriptPermissionOffer(
            offerId: "offer-grant",
            taskId: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
            itemId: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
            objectName: "Pose Stand",
            objectOwner: "Creator",
            questions: 0x0010
        )
        store.applyLiveScriptAndUrlOffers(scriptPermissions: [grantOffer], loadUrls: [], nowMs: 1000)
        guard let grantPrompt = store.pendingScriptPermissions.first else {
            return XCTFail("Expected pending script permission prompt")
        }
        let grantOutcome = store.answerScriptPermission(grantPrompt, grant: true, sceneActive: true)
        XCTAssertEqual(grantOutcome, .sent(wireId: 0xFFFF_0084, answerBits: 0x0010))
        XCTAssertEqual(recordedReplies.last?.wireId, 0xFFFF_0084)
        XCTAssertEqual(recordedReplies.last?.answerBits, 0x0010)
        XCTAssertTrue(store.pendingScriptPermissions.isEmpty)
        XCTAssertEqual(store.scriptPermissionAuditLog.count, 1)
        XCTAssertNil(store.scriptPermissionErrorMessage)

        // 2. Deny sends ScriptAnswerYes (0xFFFF0084) with 0 bits, logs audit, and clears prompt.
        let denyOffer = LiveScriptPermissionOffer(
            offerId: "offer-deny",
            taskId: "cccccccc-cccc-cccc-cccc-cccccccccccc",
            itemId: "dddddddd-dddd-dddd-dddd-dddddddddddd",
            objectName: "Debit Vendor",
            objectOwner: "Merchant",
            questions: P.permDebit
        )
        store.applyLiveScriptAndUrlOffers(scriptPermissions: [denyOffer], loadUrls: [], nowMs: 2000)
        guard let denyPrompt = store.pendingScriptPermissions.first else {
            return XCTFail("Expected debit script permission prompt")
        }
        let denyOutcome = store.answerScriptPermission(denyPrompt, grant: false, sceneActive: true)
        XCTAssertEqual(denyOutcome, .sent(wireId: 0xFFFF_0084, answerBits: 0))
        XCTAssertEqual(recordedReplies.last?.wireId, 0xFFFF_0084)
        XCTAssertEqual(recordedReplies.last?.answerBits, 0)
        XCTAssertTrue(store.pendingScriptPermissions.isEmpty)
        XCTAssertEqual(store.scriptPermissionAuditLog.count, 2)

        // 3. Transport failure sets error banner, keeps prompt pending, and allows local dismissal without granting.
        store.onAnswerScriptPermission = { _, _, _ in
            .failed("Not connected to simulator.")
        }
        let failedOffer = LiveScriptPermissionOffer(
            offerId: "offer-fail",
            taskId: "eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee",
            itemId: "ffffffff-ffff-ffff-ffff-ffffffffffff",
            objectName: "Vehicle HUD",
            objectOwner: "Driver",
            questions: 0x0004
        )
        store.applyLiveScriptAndUrlOffers(scriptPermissions: [failedOffer], loadUrls: [], nowMs: 3000)
        guard let failedPrompt = store.pendingScriptPermissions.first else {
            return XCTFail("Expected failed script permission prompt")
        }
        let failOutcome = store.answerScriptPermission(failedPrompt, grant: false, sceneActive: true)
        XCTAssertEqual(failOutcome, .failed("Not connected to simulator."))
        XCTAssertEqual(store.scriptPermissionErrorMessage, "Not connected to simulator.")
        XCTAssertEqual(store.pendingScriptPermissions.count, 1)
        XCTAssertEqual(store.scriptPermissionAuditLog.count, 2)

        store.dismissScriptPermissionLocally(failedPrompt)
        XCTAssertNil(store.scriptPermissionErrorMessage)
        XCTAssertTrue(store.pendingScriptPermissions.isEmpty)
        XCTAssertEqual(store.scriptPermissionAuditLog.count, 2)
        let dismissedNotif = store.notifications.first { $0.referenceId == failedPrompt.referenceId }
        XCTAssertEqual(dismissedNotif?.status, .dismissed)
    }

    func testPatchedBaseCapabilitiesReportLiveNotificationAndRevocationSupport() {
        let patchedBaseSelectors: Set<String> = [
            "offers",
            "acceptOfferOffer:",
            "declineOfferOffer:",
            "revokePermissions",
            "forceScriptControlRelease",
        ]
        let caps = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { patchedBaseSelectors.contains($0) },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(caps.liveLoadUrl)
        XCTAssertTrue(caps.liveScriptQuestion)
        XCTAssertTrue(caps.revokeScriptPermissions)
        XCTAssertTrue(caps.forceScriptControlRelease)
        XCTAssertTrue(caps.supportsLiveNotificationProtocols)
    }

    // MARK: - NotificationBellAndCalendarChooserLabels (session 1670)

    func testNotificationBellAndCalendarChooserLabels() {
        let english =
            NotificationBellAndCalendarChooserLabels.english
        XCTAssertEqual(
            english.bellLabel(
                unread: 0, hasCaution: false,
                doNotDisturb: false
            ),
            "Notifications"
        )
        XCTAssertEqual(
            english.bellLabel(
                unread: 2, hasCaution: true,
                doNotDisturb: true
            ),
            "Notifications, 2 unread, "
                + "security warning pending, "
                + "Do Not Disturb enabled"
        )
        XCTAssertEqual(english.saveEventChooserTitle, "Save event")
        XCTAssertEqual(
            P.bellAccessibilityLabel(
                unread: 2, hasCaution: true,
                doNotDisturb: true
            ),
            english.bellLabel(
                unread: 2, hasCaution: true,
                doNotDisturb: true
            )
        )
        let german =
            NotificationBellAndCalendarChooserLabels
                .resolve { key in
                    if key == L10n.Shell.Notifications.title {
                        return "Mitteilungen"
                    }
                    if key
                        == L10n.Shell.Notifications.bellUnreadCd {
                        return "%1$lld ungelesen"
                    }
                    if key
                        == L10n.Shell.Notifications
                        .bellSecurityWarningCd {
                        return "Sicherheitswarnung ausstehend"
                    }
                    if key
                        == L10n.Shell.Notifications
                        .bellDoNotDisturbCd {
                        return "Nicht st\u{00F6}ren aktiviert"
                    }
                    if key
                        == L10n.Shell.Calendar
                        .saveEventChooserTitle {
                        return "Termin speichern"
                    }
                    return key.rawValue
                }
        XCTAssertEqual(
            german.bellLabel(
                unread: 3, hasCaution: false,
                doNotDisturb: false
            ),
            "Mitteilungen, 3 ungelesen"
        )
        XCTAssertEqual(
            german.saveEventChooserTitle, "Termin speichern"
        )
        // Raw-key / placeholder-broken values degrade.
        let broken =
            NotificationBellAndCalendarChooserLabels
                .resolve { key in
                    key
                        == L10n.Shell.Notifications.bellUnreadCd
                        ? "ungelesen"
                        : key.rawValue
                }
        XCTAssertEqual(broken, .english)
        for key in [
            L10n.Shell.Notifications.bellDoNotDisturbCd,
            L10n.Shell.Notifications.bellSecurityWarningCd,
            L10n.Shell.Notifications.bellUnreadCd,
        ] {
            XCTAssertTrue(
                L10n.Shell.Notifications.allKeys.contains(key)
            )
        }
        XCTAssertTrue(
            L10n.Shell.Calendar.allKeys.contains(
                L10n.Shell.Calendar.saveEventChooserTitle
            )
        )
    }
}

final class ScriptCautionAndGroupNoticeLabelsTests: XCTestCase {
    func testEnglishAnnouncementAndFallback() {
        let labels = ScriptCautionAndGroupNoticeLabels.english
        XCTAssertEqual(
            labels.announcement(
                title: "Allow script to take your L$?",
                object: "Tip Jar", owner: "Kal",
                body: "Only allow trusted owners."
            ),
            "Allow script to take your L$? from Tip Jar, "
                + "owner Kal. Only allow trusted owners."
        )
        XCTAssertEqual(
            labels.groupNoticeSourceLabel(title: "  "),
            "Group Notice"
        )
        XCTAssertEqual(
            labels.groupNoticeSourceLabel(title: "Party"),
            "Party"
        )
    }

    func testLocalizedResolveAndLiteralArgs() {
        let german = ScriptCautionAndGroupNoticeLabels
            .resolve { key in
                if key == L10n.Shell.Notifications
                    .scriptCautionAnnouncement {
                    return "%1$@ von %2$@, "
                        + "Eigent\u{00FC}mer %3$@. %4$@"
                }
                if key == L10n.Shell.Notifications
                    .groupNoticeFallback {
                    return "Gruppenmitteilung"
                }
                return key.rawValue
            }
        XCTAssertEqual(
            german.announcement(
                title: "%2$@", object: "Objekt",
                owner: "Kal", body: "Warnung"
            ),
            "%2$@ von Objekt, Eigent\u{00FC}mer Kal. Warnung"
        )
        XCTAssertEqual(
            german.groupNoticeSourceLabel(title: ""),
            "Gruppenmitteilung"
        )
    }

    func testBrokenValuesDegradeToEnglish() {
        let broken = ScriptCautionAndGroupNoticeLabels
            .resolve { key in
                key == L10n.Shell.Notifications
                    .scriptCautionAnnouncement
                    ? "%1$@ from %2$@"
                    : key.rawValue
            }
        XCTAssertEqual(broken, .english)
        for key in [
            L10n.Shell.Notifications
                .scriptCautionAnnouncement,
            L10n.Shell.Notifications.groupNoticeFallback,
        ] {
            XCTAssertTrue(
                L10n.Shell.Notifications.allKeys.contains(key)
            )
        }
    }

    // Session 1974 (Android 4dd19a0c): a nil/blank/
    // non-UUID notification sender or session carries
    // no identity, so profile/callback actions stay
    // hidden; stored sender ids drop nil/blank in any
    // case and keep real/legacy values exact.
    func testNotificationIdentity1974() {
        let nilId = P.nullUUIDString
        let real = "123e4567-e89b-12d3-a456-426614174000"
        XCTAssertNil(P.identityUUID(nilId))
        XCTAssertNil(P.identityUUID(nilId.uppercased()))
        XCTAssertNil(P.identityUUID(nil))
        XCTAssertNil(P.identityUUID(""))
        XCTAssertNil(P.identityUUID("  "))
        XCTAssertNil(P.identityUUID("not-a-uuid"))
        XCTAssertEqual(P.identityUUID(real)?.uuidString.lowercased(), real)
        XCTAssertEqual(
            P.identityUUID("00000000-0000-0000-0000-000000000001")?
                .uuidString.lowercased(),
            "00000000-0000-0000-0000-000000000001")
        XCTAssertEqual(
            P.identityUUID(" " + real + " ")?.uuidString.lowercased(),
            real)
        XCTAssertNil(P.storedSenderId(nilId))
        XCTAssertNil(P.storedSenderId(nilId.uppercased()))
        XCTAssertNil(P.storedSenderId(""))
        XCTAssertNil(P.storedSenderId("  "))
        XCTAssertNil(P.storedSenderId(nil))
        XCTAssertEqual(P.storedSenderId(real), real)
        XCTAssertEqual(P.storedSenderId("legacy-key"), "legacy-key")
        let link = P.webLinkRecord(
            nextId: 9, nowMs: 900, objectName: "Obj",
            objectId: nilId.uppercased(), message: "",
            url: "https://example.org/x")
        XCTAssertNil(link.senderId)
        XCTAssertFalse(P.offerBlockable(
            isGroupInvitation: false,
            fromAgentId: nilId.uppercased(), selfId: "me"))
        XCTAssertFalse(P.offerBlockable(
            isGroupInvitation: false,
            fromAgentId: "  ", selfId: "me"))
        XCTAssertTrue(P.offerBlockable(
            isGroupInvitation: false,
            fromAgentId: "x", selfId: "me"))
        XCTAssertTrue(P.typingPeers(
            [], dialog: 41, from: nilId.uppercased(),
            fromGroup: false).isEmpty)
        XCTAssertEqual(P.typingPeers(
            [], dialog: 41, from: "peer",
            fromGroup: false), ["peer"])
    }

    // Session 1978 (Android 7dfaf4c8): persisted
    // notification sender ids sanitise on both encode
    // and decode -- nil/blank/unparseable restore as
    // nil, real and partial-zero ids canonical.
    func testPersistedSenderIdSanitised1978() {
        let nilId = P.nullUUIDString
        let partialZero = "00000000-0000-0000-0000-000000000001"
        func record(_ id: String, _ sender: String?) -> NotificationRecord {
            NotificationRecord(
                id: id, category: .alerts, kind: .simulatorAlert,
                title: "T", timestampMs: 1000, senderId: sender)
        }
        let encoded = P.encode(PersistedNotifications(items: [
            record("a", nilId),
            record("b", " " + nilId + " "),
            record("c", "legacy-group"),
            record("d", partialZero),
            record("e", "123E4567-E89B-12D3-A456-426614174000"),
        ]))!
        XCTAssertFalse(encoded.contains(nilId))
        let restored = P.decode(encoded)!.items
        XCTAssertNil(restored[0].senderId)
        XCTAssertNil(restored[1].senderId)
        XCTAssertNil(restored[2].senderId)
        XCTAssertEqual(restored[3].senderId, partialZero)
        XCTAssertEqual(
            restored[4].senderId,
            "123e4567-e89b-12d3-a456-426614174000")
        // Legacy payloads written before the gate
        // sanitise on decode.
        let legacy = "{\"items\":[{\"id\":\"alert:2\","
            + "\"category\":\"ALERTS\","
            + "\"kind\":\"SIMULATOR_ALERT\","
            + "\"title\":\"Old\",\"subtitle\":\"\","
            + "\"body\":\"\",\"timestampMs\":1000,"
            + "\"status\":\"UNREAD\","
            + "\"requiresCaution\":false,\"modal\":false,"
            + "\"senderId\":\"" + nilId + "\","
            + "\"senderIsObject\":false,"
            + "\"sessionBound\":false}],"
            + "\"doNotDisturb\":false}"
        XCTAssertNil(P.decode(legacy)!.items.first?.senderId)
        XCTAssertNil(P.persistedSenderId(""))
        XCTAssertNil(P.persistedSenderId(nil))
    }
}

// Mirror cycle 1084 (Android caa09829): background
// companion alerts classify group notices, offers and
// payments through the foreground classifier rules.
final class BackgroundAlertClassification1084Tests:
    XCTestCase {
    typealias P = NotificationCenterPolicy
    private let group = "11111111-1111-1111-1111-111111111111"
    private let sender = "22222222-2222-2222-2222-222222222222"

    func testClassificationChannelsAndSenders() {
        let notice = P.classifyGroupNoticeBackground(
            groupId: group)
        XCTAssertEqual(notice.channel, .groupChat)
        XCTAssertEqual(notice.senderId, group)
        XCTAssertTrue(notice.respectDoNotDisturb)
        XCTAssertNil(P.classifyGroupNoticeBackground(
            groupId: P.nullUUIDString).senderId)
        XCTAssertEqual(
            P.classifyOfferBackground(
                kind: .inventoryOffer,
                fromAgentId: sender).channel,
            .inventoryOffers)
        for kind in [P.OfferKind.lure, .teleportRequest,
                     .friend, .groupInvitation] {
            XCTAssertEqual(
                P.classifyOfferBackground(
                    kind: kind, fromAgentId: sender).channel,
                .worldAlerts)
        }
    }

    func testPaymentClassificationMatrix() {
        let received = P.classifyPaymentNoticeBackground(
            status: .received, direction: .incoming,
            targetId: sender)
        XCTAssertEqual(received?.channel, .inventoryOffers)
        XCTAssertEqual(received?.senderId, sender)
        XCTAssertEqual(received?.respectDoNotDisturb, true)
        // Outgoing received notices are not mute-filtered
        // on the payee.
        XCTAssertNil(P.classifyPaymentNoticeBackground(
            status: .received, direction: .outgoing,
            targetId: sender)?.senderId)
        let confirmed = P.classifyPaymentNoticeBackground(
            status: .confirmed, direction: .outgoing,
            targetId: sender)
        XCTAssertEqual(confirmed?.channel, .inventoryOffers)
        XCTAssertNil(confirmed?.senderId)
        XCTAssertEqual(confirmed?.respectDoNotDisturb, false)
        XCTAssertNil(P.classifyPaymentNoticeBackground(
            status: .sent, direction: .outgoing,
            targetId: sender))
        XCTAssertNil(P.classifyPaymentNoticeBackground(
            status: .failed, direction: .outgoing,
            targetId: sender))
    }

    func testDeliveryGate() {
        let received = P.classifyPaymentNoticeBackground(
            status: .received, direction: .incoming,
            targetId: sender)!
        let confirmed = P.classifyPaymentNoticeBackground(
            status: .confirmed, direction: .outgoing,
            targetId: sender)!
        func gate(
            _ c: P.BackgroundAlertClassification,
            fg: Bool = false, notify: Bool = true,
            dnd: Bool = false,
            muted: Set<String> = []
        ) -> Bool {
            P.shouldDeliverBackgroundAlert(
                c, appInForeground: fg,
                notifyChannelEnabled: notify,
                doNotDisturb: dnd, mutedIds: muted)
        }
        XCTAssertTrue(gate(received))
        XCTAssertFalse(gate(received, fg: true))
        XCTAssertFalse(gate(received, notify: false))
        // DND suppresses RECEIVED, never CONFIRMED.
        XCTAssertFalse(gate(received, dnd: true))
        XCTAssertTrue(gate(confirmed, dnd: true))
        XCTAssertFalse(gate(confirmed, fg: true, dnd: true))
        // Muted sender drops, any UUID case; confirmed
        // has no sender to mute.
        XCTAssertFalse(gate(
            received, muted: [sender.uppercased()]))
        XCTAssertTrue(gate(confirmed, muted: [sender]))
        // Muted group drops its group notice.
        let notice = P.classifyGroupNoticeBackground(
            groupId: group)
        XCTAssertFalse(gate(notice, muted: [group]))
        XCTAssertTrue(gate(notice, muted: [sender]))
    }

    func testPaymentNoticeLine() {
        XCTAssertEqual(
            P.paymentNoticeLine(
                direction: .incoming, amount: 250,
                targetName: "Ada", description: "",
                simulatorMessage: ""),
            "L$250 received from Ada")
        XCTAssertEqual(
            P.paymentNoticeLine(
                direction: .outgoing, amount: 40,
                targetName: "Bo", description: "rent\ndue",
                simulatorMessage: "ignored"),
            "L$40 paid to Bo \u2014 rent due")
        // Detail falls back to the simulator message;
        // dash / hidden names fall back to Resident.
        XCTAssertEqual(
            P.paymentNoticeLine(
                direction: .incoming, amount: 5,
                targetName: "\u2014", description: "  ",
                simulatorMessage: "tip"),
            "L$5 received from Resident \u2014 tip")
        XCTAssertEqual(
            P.paymentNoticeLine(
                direction: .incoming, amount: 5,
                targetName: "Ada", description: "",
                simulatorMessage: "", canShowNames: false),
            "L$5 received from Resident")
        XCTAssertEqual(
            P.paymentNoticeLine(
                direction: .system, amount: 100,
                targetName: "", description: "stipend",
                simulatorMessage: ""),
            "Payment update (L$100) \u2014 stipend")
        XCTAssertEqual(
            P.paymentNoticeLine(
                direction: .system, amount: 0,
                targetName: "", description: "",
                simulatorMessage: "weekly stipend"),
            "weekly stipend")
        XCTAssertEqual(
            P.paymentNoticeLine(
                direction: .system, amount: 0,
                targetName: "", description: "",
                simulatorMessage: ""),
            "Payment update")
    }
}

final class RlvaOfferNameRedactionPolicyTests: XCTestCase {
    typealias R = RlvaOfferNameRedactionPolicy

    private func record(
        subtitle: String,
        subtype: NotificationOfferSubtype?,
        senderIsObject: Bool = false,
        kind: NotificationKind = .offer
    ) -> NotificationRecord {
        NotificationRecord(
            id: "n1", category: .actionable, kind: kind,
            title: "Offer", subtitle: subtitle,
            timestampMs: 1_000, senderIsObject: senderIsObject,
            offerSubtype: subtype)
    }

    func testOfferSenderRedaction() {
        XCTAssertEqual(R.offerDisplaySender(
            fromName: "Alice Resident",
            isTaskInventoryOffer: false, hideNames: true,
            anonymousResidentLabel: "A resident"), "A resident")
        XCTAssertEqual(R.offerDisplaySender(
            fromName: "Alice Resident",
            isTaskInventoryOffer: false, hideNames: false,
            anonymousResidentLabel: "A resident"),
            "Alice Resident")
        XCTAssertEqual(R.offerDisplaySender(
            fromName: "   ",
            isTaskInventoryOffer: false, hideNames: false,
            anonymousResidentLabel: "A resident"), "—")
        // Task/object offers keep the giver prim name.
        XCTAssertEqual(R.offerDisplaySender(
            fromName: "Prize Vendor",
            isTaskInventoryOffer: true, hideNames: true,
            anonymousResidentLabel: "A resident"),
            "Prize Vendor")
    }

    func testNotificationSubtitleRedaction() {
        for subtype in [NotificationOfferSubtype.inventory,
                        .lure, .teleportRequest, .friend] {
            let item = record(subtitle: "Bob Resident",
                              subtype: subtype)
            XCTAssertEqual(R.notificationCardSubtitle(
                record: item, hideNames: true,
                anonymousResidentLabel: "A resident"),
                "A resident")
            XCTAssertEqual(R.notificationCardSubtitle(
                record: item, hideNames: false,
                anonymousResidentLabel: "A resident"),
                "Bob Resident")
        }
        // Object sender, group, conference and legacy
        // subtype-less records are never redacted.
        XCTAssertEqual(R.notificationCardSubtitle(
            record: record(subtitle: "Giver Prim",
                           subtype: .inventory,
                           senderIsObject: true),
            hideNames: true,
            anonymousResidentLabel: "A resident"),
            "Giver Prim")
        XCTAssertEqual(R.notificationCardSubtitle(
            record: record(subtitle: "Builders Guild",
                           subtype: .groupInvitation),
            hideNames: true,
            anonymousResidentLabel: "A resident"),
            "Builders Guild")
        XCTAssertEqual(R.notificationCardSubtitle(
            record: record(subtitle: "Event Sync",
                           subtype: .conferenceInvitation),
            hideNames: true,
            anonymousResidentLabel: "A resident"),
            "Event Sync")
        XCTAssertEqual(R.notificationCardSubtitle(
            record: record(subtitle: "Bob Resident",
                           subtype: nil),
            hideNames: true,
            anonymousResidentLabel: "A resident"),
            "Bob Resident")
        // Blank subtitle stays blank; non-offer kinds too.
        XCTAssertEqual(R.notificationCardSubtitle(
            record: record(subtitle: "", subtype: .inventory),
            hideNames: true,
            anonymousResidentLabel: "A resident"), "")
        XCTAssertEqual(R.notificationCardSubtitle(
            record: record(subtitle: "Bob Resident",
                           subtype: .inventory,
                           kind: .scriptDialog),
            hideNames: true,
            anonymousResidentLabel: "A resident"),
            "Bob Resident")
    }

    func testOfferRecordStampsSubtypeAndLegacyDecodes() throws {
        let item = NotificationCenterPolicy.offerRecord(
            offerId: "o1", nowMs: 2_000, kind: .inventoryOffer,
            fromName: "Alice Resident", text: "Gift Box",
            senderId: nil, isTaskOffer: false)
        XCTAssertEqual(item.offerSubtype, .inventory)
        XCTAssertFalse(item.senderIsObject)
        let group = NotificationCenterPolicy.offerRecord(
            offerId: "o2", nowMs: 2_000, kind: .groupInvitation,
            fromName: "Alice Resident", text: "",
            senderId: nil, groupName: "Builders Guild")
        XCTAssertEqual(group.offerSubtype, .groupInvitation)
        // Records persisted before s2045 have no subtype key
        // and must still decode, as nil.
        let legacy = """
        {"id":"n0","category":"ACTIONABLE","kind":"OFFER",        "title":"Offer","subtitle":"Bob","body":"",        "timestampMs":1000,"status":"UNREAD",        "requiresCaution":false,"modal":false,        "senderIsObject":false,"sessionBound":false}
        """
        let decoded = try JSONDecoder().decode(
            NotificationRecord.self,
            from: Data(legacy.utf8))
        XCTAssertNil(decoded.offerSubtype)
        XCTAssertEqual(decoded.subtitle, "Bob")
    }
}

final class ReconnectWatermarkPolicyTests: XCTestCase {
    typealias W = ReconnectRestoreWatermark
    typealias P = ReconnectWatermarkPolicy

    func testFromSnapshotMaxima() {
        let group = UUID()
        let histOnly = UUID()
        let conf = UUID()
        let notice = UUID()
        let wm = W.fromSnapshot(
            imChat: [WatermarkChatEntry(id: 10),
                     WatermarkChatEntry(id: 99,
                                        isHistorical: true)],
            groupChat: [
                group: [WatermarkChatEntry(id: 20),
                        WatermarkChatEntry(id: 21,
                                           isHistorical: true)],
                histOnly: [WatermarkChatEntry(
                    id: 5, isHistorical: true)],
            ],
            conferenceChat: [
                conf: [WatermarkChatEntry(id: 30),
                       WatermarkChatEntry(id: 31,
                                          isHistorical: true)],
            ],
            noticeIds: [notice, notice])
        XCTAssertEqual(wm.maxChatId, 10)
        XCTAssertEqual(wm.maxGroupChatIds[group], 20)
        XCTAssertNil(wm.maxGroupChatIds[histOnly])
        // Conference maxima include historical entries.
        XCTAssertEqual(wm.maxConferenceChatIds[conf], 31)
        XCTAssertEqual(wm.restoredNoticeIds, [notice])
        XCTAssertEqual(W.fromSnapshot(
            imChat: [], groupChat: [:],
            conferenceChat: [:], noticeIds: []), .empty)
        XCTAssertEqual(W.empty.maxChatId, -1)
    }

    func testRestoredEntriesStaySilentNewOnesFire() {
        // Android vectors: restored 10/20/30, fresh
        // 11/21/31 alert, restored ids do not.
        let group = UUID()
        let conf = UUID()
        let wm = W(maxChatId: 10,
                   maxGroupChatIds: [group: 20],
                   maxConferenceChatIds: [conf: 30])
        let chatMark = P.effectiveLastSoundedChatId(
            current: Int64.min, watermark: wm)
        XCTAssertEqual(chatMark, 10)
        XCTAssertFalse(P.shouldAlert(
            entryId: 10, effectiveLastSoundedId: chatMark))
        XCTAssertTrue(P.shouldAlert(
            entryId: 11, effectiveLastSoundedId: chatMark))
        let groupMark = P.effectiveLastSoundedChannelId(
            current: nil, restored: wm.maxGroupChatIds[group])
        XCTAssertEqual(groupMark, 20)
        XCTAssertFalse(P.shouldAlert(
            entryId: 20, effectiveLastSoundedId: groupMark))
        XCTAssertTrue(P.shouldAlert(
            entryId: 21, effectiveLastSoundedId: groupMark))
        let confMark = P.effectiveLastSoundedChannelId(
            current: 25, restored: wm.maxConferenceChatIds[conf])
        XCTAssertEqual(confMark, 30)
        XCTAssertTrue(P.shouldAlert(
            entryId: 31, effectiveLastSoundedId: confMark))
        // EMPTY never rewinds an observer already ahead.
        XCTAssertEqual(P.effectiveLastSoundedChatId(
            current: 42, watermark: .empty), 42)
        XCTAssertEqual(P.effectiveLastSoundedChannelId(
            current: 42, restored: nil), 42)
        XCTAssertEqual(P.effectiveLastSoundedChannelId(
            current: nil, restored: nil), Int64.min)
    }

    func testNoticeSeedingAndEmissionVerdicts() {
        let restored = UUID()
        let fresh = UUID()
        let wm = W(restoredNoticeIds: [restored])
        let seen = P.seededSeenNoticeIds(seen: [], watermark: wm)
        XCTAssertFalse(P.shouldProcessNotice(
            id: restored, seen: seen))
        XCTAssertTrue(P.shouldProcessNotice(id: fresh, seen: seen))
        XCTAssertEqual(P.noticeEmissionVerdict(
            isEmpty: true, isFirstEmission: true),
            .clearSeenAndSkip)
        XCTAssertEqual(P.noticeEmissionVerdict(
            isEmpty: false, isFirstEmission: true),
            .seedSeenAndSkip)
        XCTAssertEqual(P.noticeEmissionVerdict(
            isEmpty: false, isFirstEmission: false),
            .processNew)
    }

    func testNoticeLogShape() {
        let group = UUID()
        XCTAssertEqual(P.noticeChannelKey(groupId: group),
                       "group_" + group.uuidString.lowercased())
        XCTAssertEqual(P.noticeGroupLabel("Builders"), "Builders")
        XCTAssertEqual(P.noticeGroupLabel(""), "Group")
        XCTAssertEqual(P.noticeGroupLabel("—"), "Group")
        XCTAssertEqual(P.noticeLogText(
            subject: " Meetup ", body: " Details "),
            "[Notice] Meetup — Details")
        XCTAssertEqual(P.noticeLogText(subject: "", body: "Body"),
                       "Body")
        XCTAssertEqual(P.noticeLogText(subject: "Hi", body: " "),
                       "[Notice] Hi")
        XCTAssertEqual(P.noticeLogText(subject: " ", body: ""), "")
    }
}

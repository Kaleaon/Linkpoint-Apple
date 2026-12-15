import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests for `ChatInputValidationPolicy`, `GroupInviteNameResolver`,
/// `SocialChatStore` paid offer confirmation gating, group-name resolution
/// priority order, and stale-offer cleanup.
@MainActor
final class ChatFeedbackAndPaidOfferTests: XCTestCase {
    // MARK: - ChatInputValidationPolicy

    func testChannelValidationAcceptsValidInt32Values() {
        XCTAssertEqual(ChatInputValidationPolicy.validateChannel("0"), .valid(0))
        XCTAssertEqual(ChatInputValidationPolicy.validateChannel("1"), .valid(1))
        XCTAssertEqual(ChatInputValidationPolicy.validateChannel("-42"), .valid(-42))
        XCTAssertEqual(ChatInputValidationPolicy.validateChannel("  99  "), .valid(99))
        XCTAssertEqual(ChatInputValidationPolicy.validateChannel("+7"), .valid(7))
        XCTAssertEqual(
            ChatInputValidationPolicy.validateChannel("\(Int32.min)"),
            .valid(Int32.min)
        )
        XCTAssertEqual(
            ChatInputValidationPolicy.validateChannel("\(Int32.max)"),
            .valid(Int32.max)
        )
        XCTAssertNil(ChatInputValidationPolicy.validationMessage(for: "-42"))
        XCTAssertEqual(ChatInputValidationPolicy.parsedChannel("  -42 "), -42)
    }

    func testChannelValidationRejectsEmptyNonNumericAndOutOfRangeValues() {
        XCTAssertEqual(ChatInputValidationPolicy.validateChannel(""), .empty)
        XCTAssertEqual(ChatInputValidationPolicy.validateChannel("   \n\t  "), .empty)
        XCTAssertNotNil(ChatInputValidationPolicy.validationMessage(for: ""))
        XCTAssertNil(ChatInputValidationPolicy.parsedChannel(""))

        XCTAssertEqual(ChatInputValidationPolicy.validateChannel("abc"), .invalidFormat)
        XCTAssertEqual(ChatInputValidationPolicy.validateChannel("12.5"), .invalidFormat)
        XCTAssertEqual(ChatInputValidationPolicy.validateChannel("-"), .invalidFormat)
        XCTAssertEqual(ChatInputValidationPolicy.validateChannel("1 2"), .invalidFormat)
        XCTAssertNotNil(ChatInputValidationPolicy.validationMessage(for: "abc"))

        let aboveMax = String(Int64(Int32.max) + 1)
        let belowMin = String(Int64(Int32.min) - 1)
        XCTAssertEqual(ChatInputValidationPolicy.validateChannel(aboveMax), .outOfRange)
        XCTAssertEqual(ChatInputValidationPolicy.validateChannel(belowMin), .outOfRange)
        XCTAssertNotNil(ChatInputValidationPolicy.validationMessage(for: aboveMax))
        XCTAssertNil(ChatInputValidationPolicy.parsedChannel(aboveMax))
    }

    // MARK: - SocialChatStore Paid Offer Confirmation Gating

    func testRequestAcceptPendingOfferGatesPaidGroupInviteAndConfirmsCleanly() {
        let store = SocialChatStore()
        var acceptedOffers: [PendingOfferRow] = []
        store.onAcceptPendingOffer = { acceptedOffers.append($0) }

        let offerId = UUID()
        let groupId = UUID()
        let roleId = UUID()
        let paidInvite = PendingOfferRow.groupInvite(
            id: offerId,
            fromId: groupId,
            fromName: "Alice Resident",
            text: "You have been invited to join 'Builders Guild'.",
            fee: 250,
            roleId: roleId,
            transactionId: nil,
            offline: false
        )
        store.applyPendingOffers([paidInvite])

        store.requestAcceptPendingOffer(paidInvite)
        XCTAssertEqual(store.pendingPaidOfferConfirmation, paidInvite)
        XCTAssertTrue(acceptedOffers.isEmpty, "Paid group invite must not accept before confirmation")

        store.confirmPendingPaidOffer()
        XCTAssertNil(store.pendingPaidOfferConfirmation)
        XCTAssertEqual(acceptedOffers, [paidInvite])
    }

    func testCancelPendingPaidOfferClearsConfirmationWithoutAccepting() {
        let store = SocialChatStore()
        var acceptedOffers: [PendingOfferRow] = []
        store.onAcceptPendingOffer = { acceptedOffers.append($0) }

        let paidInvite = PendingOfferRow.groupInvite(
            id: UUID(),
            fromId: UUID(),
            fromName: "Bob",
            text: "Join us!",
            fee: 50,
            roleId: UUID(),
            transactionId: nil,
            offline: false
        )
        store.applyPendingOffers([paidInvite])
        store.requestAcceptPendingOffer(paidInvite)
        XCTAssertEqual(store.pendingPaidOfferConfirmation, paidInvite)

        store.cancelPendingPaidOffer()
        XCTAssertNil(store.pendingPaidOfferConfirmation)
        XCTAssertTrue(acceptedOffers.isEmpty)
    }

    func testRequestAcceptPendingOfferRoutesFreeOffersDirectly() {
        let store = SocialChatStore()
        var acceptedOffers: [PendingOfferRow] = []
        store.onAcceptPendingOffer = { acceptedOffers.append($0) }

        let freeGroup = PendingOfferRow.groupInvite(
            id: UUID(),
            fromId: UUID(),
            fromName: "Alice",
            text: "Free group",
            fee: 0,
            roleId: UUID(),
            transactionId: nil,
            offline: false
        )
        let lure = PendingOfferRow.lure(id: UUID(), fromId: UUID(), fromName: "Bob", text: "TP")
        let friend = PendingOfferRow.friend(id: UUID(), fromId: UUID(), fromName: "Cara", text: "Hi")
        let inv = PendingOfferRow.inventory(
            id: UUID(),
            fromId: UUID(),
            fromName: "Dan",
            text: "Gift",
            assetType: 6,
            objectId: UUID(),
            fromTask: false
        )

        for offer in [freeGroup, lure, friend, inv] {
            store.requestAcceptPendingOffer(offer)
            XCTAssertNil(store.pendingPaidOfferConfirmation)
        }
        XCTAssertEqual(acceptedOffers, [freeGroup, lure, friend, inv])
    }

    // MARK: - Stale Offer Cleanup

    func testStaleOfferCleanupDismissesPendingPaidOfferConfirmation() {
        let store = SocialChatStore()
        let paidInvite = PendingOfferRow.groupInvite(
            id: UUID(),
            fromId: UUID(),
            fromName: "Alice",
            text: "Join 'Sky Builders'",
            fee: 100,
            roleId: UUID(),
            transactionId: nil,
            offline: false
        )
        let otherOffer = PendingOfferRow.lure(id: UUID(), fromId: UUID(), fromName: "Bob", text: "TP")

        store.applyPendingOffers([paidInvite, otherOffer])
        store.requestAcceptPendingOffer(paidInvite)
        XCTAssertEqual(store.pendingPaidOfferConfirmation, paidInvite)

        // Offer expires / disappears from live offers list.
        store.applyPendingOffers([otherOffer])
        XCTAssertNil(store.pendingPaidOfferConfirmation)

        // Declining a staged offer also clears confirmation state.
        store.applyPendingOffers([paidInvite])
        store.requestAcceptPendingOffer(paidInvite)
        XCTAssertEqual(store.pendingPaidOfferConfirmation, paidInvite)
        store.declinePendingOffer(paidInvite)
        XCTAssertNil(store.pendingPaidOfferConfirmation)
    }

    // MARK: - Group Name Resolution Priority & Notification Sync

    func testResolveGroupNamePriorityOrderAndFallback() {
        let store = SocialChatStore()
        let groupId = UUID()

        // 5. Fallback when no sources know the group (never a dash placeholder).
        XCTAssertEqual(store.resolveGroupName(for: groupId, inviteText: nil), "Invited group")
        XCTAssertEqual(store.resolveGroupName(for: groupId, inviteText: "Come hang out!"), "Invited group")

        // 4. Parsed invite text when unjoined.
        XCTAssertEqual(
            store.resolveGroupName(for: groupId, inviteText: "You have been invited to join 'Builders Guild'."),
            "Builders Guild"
        )
        XCTAssertEqual(
            store.resolveGroupName(for: groupId, inviteText: "You have been invited to join Creators Hub (L$50)"),
            "Creators Hub"
        )

        // 3. Group notice name beats parsed invite text (and ignores "—" placeholders).
        let dashNotice = GroupNoticeRow(
            id: UUID(),
            groupId: groupId,
            groupName: "—",
            fromName: "Officer",
            subject: "Event",
            body: "Tonight",
            timestampMs: 1_000,
            hasAttachment: false,
            attachmentAssetType: nil,
            attachmentName: nil,
            attachmentState: .available
        )
        store.applyGroupNotices([dashNotice])
        XCTAssertEqual(store.resolveGroupName(for: groupId, inviteText: nil), "Invited group")

        let namedNotice = GroupNoticeRow(
            id: UUID(),
            groupId: groupId,
            groupName: "Notice Group Name",
            fromName: "Officer",
            subject: "Event",
            body: "Tonight",
            timestampMs: 2_000,
            hasAttachment: false,
            attachmentAssetType: nil,
            attachmentName: nil,
            attachmentState: .available
        )
        store.applyGroupNotices([namedNotice])
        XCTAssertEqual(
            store.resolveGroupName(for: groupId, inviteText: "You have been invited to join 'Builders Guild'."),
            "Notice Group Name"
        )

        // 2. Explicit cache hook (`noteResolvedGroupName` / CommerceInventoryStore callback) beats notices.
        let commerce = CommerceInventoryStore()
        commerce.onGroupNameResolved = { id, name in
            store.noteResolvedGroupName(groupId: id, name: name)
        }
        commerce.noteGroupName(groupId: groupId, name: "Commerce Cached Group")
        XCTAssertEqual(
            store.resolveGroupName(for: groupId, inviteText: "You have been invited to join 'Builders Guild'."),
            "Commerce Cached Group"
        )

        // 1. Active group membership takes highest priority.
        store.applyGroupMemberships([
            GroupMembership(id: groupId, name: "Official Membership Group", acceptNotices: true),
        ])
        XCTAssertEqual(
            store.resolveGroupName(for: groupId, inviteText: "You have been invited to join 'Builders Guild'."),
            "Official Membership Group"
        )
    }

    func testSyncLiveOffersUsesResolvedGroupNameOrFallbackInNotificationSubtitle() {
        let store = SocialChatStore()
        let knownGroupId = UUID()
        let unknownGroupId = UUID()
        store.noteResolvedGroupName(groupId: knownGroupId, name: "Artisan Collective")

        let knownOffer = PendingOfferRow.groupInvite(
            id: UUID(),
            fromId: knownGroupId,
            fromName: "Alice",
            text: "Welcome!",
            fee: 100,
            roleId: UUID(),
            transactionId: nil,
            offline: false
        )
        let unknownOffer = PendingOfferRow.groupInvite(
            id: UUID(),
            fromId: unknownGroupId,
            fromName: "Bob",
            text: "Come join us!",
            fee: 25,
            roleId: UUID(),
            transactionId: nil,
            offline: false
        )

        store.applyPendingOffers([knownOffer, unknownOffer])
        store.syncLiveOffersAndDialogsToNotifications(nowMs: 1_700_000_000_000)

        let knownRecord = store.notifications.first { $0.referenceId == knownOffer.id.uuidString }
        let unknownRecord = store.notifications.first { $0.referenceId == unknownOffer.id.uuidString }

        XCTAssertEqual(knownRecord?.subtitle, "Artisan Collective")
        XCTAssertEqual(unknownRecord?.subtitle, "Invited group")
    }
}

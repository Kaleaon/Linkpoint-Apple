import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class GroupChatParticipantModerationTests: XCTestCase {
    // MARK: - GP_SESSION_MODERATOR Power Bit

    func testSessionModeratorPowerBitMatchesSecondLifeSpec() {
        XCTAssertEqual(GroupAdminPowers.sessionModerator, 1 << 37)
        XCTAssertEqual(GroupMembership.sessionModeratorPowerBit, 1 << 37)
        XCTAssertEqual(GroupAdminPowers.sessionModerator, UInt64(VoiceModerationFlags.sessionModerator))

        let groupId = UUID()
        let regularMember = GroupMembership(
            id: groupId,
            name: "Builders",
            acceptNotices: true,
            powers: GroupAdminPowers.inviteMembers | GroupAdminPowers.sendNotices
        )
        XCTAssertFalse(regularMember.canModerateChat)

        let moderator = GroupMembership(
            id: groupId,
            name: "Builders",
            acceptNotices: true,
            powers: GroupAdminPowers.sessionModerator
        )
        XCTAssertTrue(moderator.canModerateChat)
    }

    // MARK: - LLSD XML Moderation Payload Encoding

    func testEncodeChatSessionModerationPerParticipantPayloads() {
        let sessionId = UUID()
        let targetId = UUID()

        let muteTextData = LlsdXmlCodec.encodeChatSessionModeration(
            sessionId: sessionId,
            action: .muteText,
            targetAgentId: targetId
        )
        let muteTextXml = muteTextData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        XCTAssertTrue(muteTextXml.contains("<key>method</key><string>mute update</string>"))
        XCTAssertTrue(muteTextXml.contains("<key>session-id</key><uuid>\(sessionId.uuidString.lowercased())</uuid>"))
        XCTAssertTrue(muteTextXml.contains("<key>agent_id</key><uuid>\(targetId.uuidString.lowercased())</uuid>"))
        XCTAssertTrue(muteTextXml.contains("<key>mute_info</key><map><key>text</key><boolean>true</boolean></map>"))

        let allowVoiceData = LlsdXmlCodec.encodeChatSessionModeration(
            sessionId: sessionId,
            action: .allowVoice,
            targetAgentId: targetId
        )
        let allowVoiceXml = allowVoiceData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        XCTAssertTrue(allowVoiceXml.contains("<key>method</key><string>mute update</string>"))
        XCTAssertTrue(allowVoiceXml.contains("<key>mute_info</key><map><key>voice</key><boolean>false</boolean></map>"))

        // Single-participant actions must fail encoding when targetAgentId is nil.
        XCTAssertNil(
            LlsdXmlCodec.encodeChatSessionModeration(
                sessionId: sessionId,
                action: .muteText,
                targetAgentId: nil
            )
        )
    }

    func testEncodeChatSessionModerationSessionWidePayloads() {
        let sessionId = UUID()

        let muteAllVoiceData = LlsdXmlCodec.encodeChatSessionModeration(
            sessionId: sessionId,
            action: .muteAllVoice,
            targetAgentId: nil
        )
        let muteAllVoiceXml = muteAllVoiceData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        XCTAssertTrue(muteAllVoiceXml.contains("<key>method</key><string>session update</string>"))
        XCTAssertTrue(muteAllVoiceXml.contains("<key>session-id</key><uuid>\(sessionId.uuidString.lowercased())</uuid>"))
        XCTAssertTrue(muteAllVoiceXml.contains("<key>update_info</key><map><key>moderated_mode</key><map><key>voice</key><boolean>true</boolean></map></map>"))

        let allowAllTextData = LlsdXmlCodec.encodeChatSessionModeration(
            sessionId: sessionId,
            action: .allowAllText,
            targetAgentId: nil
        )
        let allowAllTextXml = allowAllTextData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        XCTAssertTrue(allowAllTextXml.contains("<key>method</key><string>session update</string>"))
        XCTAssertTrue(allowAllTextXml.contains("<key>moderated_mode</key><map><key>text</key><boolean>false</boolean></map>"))
    }

    // MARK: - LiveGroupChatModerationGateway Security & HTTP

    func testLiveGatewayRejectsInvalidAndPrivateUrlsUnderPublicOnlyPolicy() async {
        let sessionId = UUID()
        let targetId = UUID()
        var loaderCalled = false

        for invalidUrl in [
            "http://simhost.agni.lindenlab.com:12046/cap/abc",
            "https://127.0.0.1:12046/cap/abc",
            "https://192.168.1.25/cap/abc",
            "not a url",
            "",
        ] {
            let gateway = LiveGroupChatModerationGateway(
                capabilityUrlProvider: { invalidUrl },
                endpointPolicyProvider: { .publicOnly },
                hasSessionProvider: { true },
                dataLoader: { _ in
                    loaderCalled = true
                    return (Data(), 200)
                }
            )
            XCTAssertEqual(gateway.capabilityStatus, .unavailable, "Expected unavailable for \(invalidUrl)")
            let outcome = await gateway.moderate(
                sessionId: sessionId,
                action: .muteText,
                targetAgentId: targetId,
                targetDisplayName: "Spammer",
                hasSession: true
            )
            if case .unavailable = outcome {
                // Expected
            } else {
                XCTFail("Expected .unavailable for \(invalidUrl), got \(outcome)")
            }
        }
        XCTAssertFalse(loaderCalled)
    }

    func testLiveGatewayPostsValidatedLlsdXmlAndReportsSuccessOrFailure() async {
        let sessionId = UUID()
        let targetId = UUID()
        var capturedRequest: URLRequest?

        let gateway = LiveGroupChatModerationGateway(
            capabilityUrlProvider: { "https://simhost.agni.lindenlab.com:12046/cap/chat-session-req" },
            endpointPolicyProvider: { .publicOnly },
            hasSessionProvider: { true },
            dataLoader: { request in
                capturedRequest = request
                return (Data("<llsd><map><key>success</key><boolean>true</boolean></map></llsd>".utf8), 200)
            }
        )

        XCTAssertEqual(gateway.capabilityStatus, .available)
        let outcome = await gateway.moderate(
            sessionId: sessionId,
            action: .muteText,
            targetAgentId: targetId,
            targetDisplayName: "Rowdy Resident",
            hasSession: true
        )

        XCTAssertEqual(outcome, .succeeded("Muted text for Rowdy Resident."))
        XCTAssertEqual(capturedRequest?.httpMethod, "POST")
        XCTAssertEqual(capturedRequest?.value(forHTTPHeaderField: "Content-Type"), LlsdXmlCodec.llsdXmlContentType)
        XCTAssertEqual(capturedRequest?.httpShouldHandleCookies, false)
        let bodyString = capturedRequest?.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        XCTAssertTrue(bodyString.contains("<key>method</key><string>mute update</string>"))
        XCTAssertTrue(bodyString.contains(targetId.uuidString.lowercased()))

        let failingGateway = LiveGroupChatModerationGateway(
            capabilityUrlProvider: { "https://simhost.agni.lindenlab.com:12046/cap/chat-session-req" },
            endpointPolicyProvider: { .publicOnly },
            hasSessionProvider: { true },
            dataLoader: { _ in
                (Data("<llsd><map><key>error</key><string>Not a moderator</string></map></llsd>".utf8), 403)
            }
        )
        let failedOutcome = await failingGateway.moderate(
            sessionId: sessionId,
            action: .muteAllVoice,
            targetAgentId: nil,
            targetDisplayName: nil,
            hasSession: true
        )
        XCTAssertEqual(failedOutcome, .failed("Moderation failed (403): Not a moderator"))
    }

    // MARK: - Fallback Roster Merging & RLVa Name Anonymization

    func testFallbackRosterMergesChatSpeakersOnlineMembersAndVoiceSpeakers() {
        let groupId = UUID()
        let speakerId = UUID()
        let onlineOfficerId = UUID()
        let offlineMemberId = UUID()
        let voiceSpeakerId = UUID()

        let chatEntries = [
            GroupChatEntry(
                id: 1,
                groupId: groupId,
                fromId: speakerId,
                fromName: "Alice Chatter",
                text: "Hello group",
                outgoing: false,
                timestampMs: 1_000,
                offline: false,
                history: false,
                isMention: false
            ),
        ]
        let members = [
            GroupMemberRow(
                id: onlineOfficerId,
                groupId: groupId,
                name: "Bob Officer",
                onlineStatus: "Online",
                isOnline: true,
                agentPowers: GroupAdminPowers.sessionModerator
            ),
            GroupMemberRow(
                id: offlineMemberId,
                groupId: groupId,
                name: "Offline Resident",
                onlineStatus: "2026-01-01",
                isOnline: false
            ),
        ]
        let voiceRows = [
            VoiceParticipantRow(
                id: voiceSpeakerId.uuidString,
                displayName: "Cara Speaker",
                level: 0.7,
                speaking: true,
                muted: false
            ),
        ]

        let fallback = GroupSessionParticipantRoster.merge(
            sessionId: groupId,
            liveParticipants: nil,
            chatEntries: chatEntries,
            onlineGroupMembers: members,
            voiceParticipants: voiceRows
        )

        XCTAssertEqual(fallback.source, .derivedFallback)
        XCTAssertNotNil(fallback.source.statusNote)
        XCTAssertEqual(fallback.rows.count, 3)
        // Speaking participant sorts first, then moderator, then alphabetical.
        XCTAssertEqual(fallback.rows[0].id, voiceSpeakerId)
        XCTAssertTrue(fallback.rows[0].isSpeaking)
        XCTAssertEqual(fallback.rows[1].id, onlineOfficerId)
        XCTAssertTrue(fallback.rows[1].isModerator)
        XCTAssertEqual(fallback.rows[2].id, speakerId)
        XCTAssertFalse(fallback.rows.contains { $0.id == offlineMemberId })

        // RLVa @shownames=n anonymizes remote participants while preserving self.
        XCTAssertEqual(fallback.rows[2].resolvedDisplayName(hideResidentNames: true, isSelf: false), "Resident")
        XCTAssertEqual(fallback.rows[2].resolvedDisplayName(hideResidentNames: true, isSelf: true), "Alice Chatter")
        XCTAssertEqual(fallback.rows[2].resolvedDisplayName(hideResidentNames: false, isSelf: false), "Alice Chatter")
    }

    // MARK: - Moderator Gating & SocialChatStore Integration

    @MainActor
    func testModeratorGatingHidesActionsForNonModeratorsAndAllowsOfficers() async {
        let store = SocialChatStore()
        let selfId = UUID()
        let groupId = UUID()
        let conferenceId = UUID()
        let spammerId = UUID()

        store.bindSession(gridKey: "agni", name: "Local Officer", agentId: selfId.uuidString)
        store.applyGroupMemberships([
            GroupMembership(
                id: groupId,
                name: "Moderated Group",
                acceptNotices: true,
                powers: GroupAdminPowers.none
            ),
        ])

        var gatewayCalls = 0
        store.groupChatModerationGateway = LiveGroupChatModerationGateway(
            capabilityUrlProvider: { "https://simhost.agni.lindenlab.com:12046/cap/chat" },
            endpointPolicyProvider: { .publicOnly },
            hasSessionProvider: { true },
            dataLoader: { _ in
                gatewayCalls += 1
                return (Data(), 200)
            }
        )

        // Regular member: moderator controls hidden, moderation call rejected locally.
        XCTAssertFalse(store.canModerateSession(sessionId: groupId, isConference: false))
        XCTAssertTrue(GroupChatModerationRules.perParticipantActions(canModerate: false).isEmpty)
        XCTAssertTrue(GroupChatModerationRules.sessionWideActions(canModerate: false).isEmpty)
        let denied = await store.moderateSession(
            sessionId: groupId,
            isConference: false,
            action: .muteText,
            targetAgentId: spammerId,
            targetDisplayName: "Spammer"
        )
        XCTAssertTrue(denied.isError)
        XCTAssertEqual(gatewayCalls, 0)

        // Grant GP_SESSION_MODERATOR: officer can moderate group chat.
        store.applyGroupMemberships([
            GroupMembership(
                id: groupId,
                name: "Moderated Group",
                acceptNotices: true,
                powers: GroupAdminPowers.sessionModerator
            ),
        ])
        XCTAssertTrue(store.canModerateSession(sessionId: groupId, isConference: false))
        XCTAssertEqual(GroupChatModerationRules.perParticipantActions(canModerate: true).count, 4)
        XCTAssertEqual(GroupChatModerationRules.sessionWideActions(canModerate: true).count, 4)

        let allowed = await store.moderateSession(
            sessionId: groupId,
            isConference: false,
            action: .muteText,
            targetAgentId: spammerId,
            targetDisplayName: "Spammer"
        )
        XCTAssertEqual(allowed, .succeeded("Muted text for Spammer."))
        XCTAssertEqual(gatewayCalls, 1)
        XCTAssertEqual(store.moderationStatusBySession[groupId]?.message, "Muted text for Spammer.")
        XCTAssertEqual(store.moderationStatusBySession[groupId]?.isError, false)

        // Conference IM: non-moderator until live roster marks local agent as moderator.
        XCTAssertFalse(store.canModerateSession(sessionId: conferenceId, isConference: true))
        store.applySessionParticipants(
            [
                GroupSessionParticipantRow(id: selfId, displayName: "Local Officer", isModerator: true),
                GroupSessionParticipantRow(id: spammerId, displayName: "Spammer"),
            ],
            for: conferenceId,
            isLive: true
        )
        XCTAssertTrue(store.canModerateSession(sessionId: conferenceId, isConference: true))
    }
}

final class AssetTypeLabelsTests: XCTestCase {
    func testEnglishLabelsByteIdentical() {
        let labels = AssetTypeLabels.english
        XCTAssertEqual(labels.label(for: 0), "Texture")
        XCTAssertEqual(labels.label(for: 1), "Sound")
        XCTAssertEqual(
            labels.label(for: 2), "Calling Card"
        )
        XCTAssertEqual(labels.label(for: 3), "Landmark")
        XCTAssertEqual(labels.label(for: 5), "Clothing")
        XCTAssertEqual(labels.label(for: 6), "Object")
        XCTAssertEqual(labels.label(for: 7), "Notecard")
        XCTAssertEqual(labels.label(for: 8), "Folder")
        XCTAssertEqual(labels.label(for: 10), "Script")
        XCTAssertEqual(labels.label(for: 11), "Script")
        XCTAssertEqual(labels.label(for: 13), "Body Part")
        XCTAssertEqual(labels.label(for: 20), "Animation")
        XCTAssertEqual(labels.label(for: 21), "Gesture")
        XCTAssertEqual(labels.label(for: 49), "Mesh")
        XCTAssertEqual(labels.label(for: 56), "Settings")
        XCTAssertEqual(labels.label(for: 57), "Material")
    }

    func testUnknownCodesFallBackToItem() {
        let labels = AssetTypeLabels.english
        XCTAssertEqual(labels.label(for: -1), "Item")
        XCTAssertEqual(labels.label(for: 4), "Item")
        XCTAssertEqual(labels.label(for: 99), "Item")
    }

    func testResolveDegradesPerField() {
        let labels = AssetTypeLabels.resolve { key in
            switch key {
            case L10n.Shell.NotecardAssetType.object:
                return "Objekt"
            case L10n.Shell.NotecardAssetType.script:
                return "  "
            default:
                return key.rawValue
            }
        }
        XCTAssertEqual(labels.label(for: 6), "Objekt")
        XCTAssertEqual(labels.label(for: 10), "Script")
        XCTAssertEqual(labels.label(for: 0), "Texture")
        XCTAssertEqual(labels.label(for: 99), "Item")
    }
}

final class InventoryAssetTypeLabelsTests: XCTestCase {
    func testInventoryEnglishLabels() {
        let labels = AssetTypeLabels.english
        XCTAssertEqual(labels.inventoryLabel(for: 6), "Object")
        XCTAssertEqual(labels.inventoryLabel(for: 8), "Folder")
        XCTAssertEqual(labels.inventoryLabel(for: 11), "Script")
        XCTAssertEqual(labels.inventoryLabel(for: 24), "Link")
        XCTAssertEqual(
            labels.inventoryLabel(for: 25), "Folder link"
        )
        XCTAssertEqual(
            labels.inventoryLabel(for: 57), "Material"
        )
        XCTAssertEqual(
            labels.inventoryLabel(for: 99), "Item (99)"
        )
        XCTAssertEqual(
            labels.inventoryLabel(for: -1), "Item (-1)"
        )
    }

    func testLinkSuffixLabel() {
        let labels = AssetTypeLabels.english
        XCTAssertEqual(
            labels.linkLabel(effectiveAssetType: 6),
            "Object link"
        )
        XCTAssertEqual(
            labels.linkLabel(effectiveAssetType: 24), "Link"
        )
    }

    func testInventoryTemplatesDegradePerField() {
        let labels = AssetTypeLabels.resolve { key in
            switch key.rawValue {
            case "inventory_asset_type_link": return "Lien"
            case "inventory_asset_type_item_with_code":
                return "no placeholder"
            case "inventory_asset_type_link_suffix":
                return "Lien : %1$@ %1$@"
            default: return key.rawValue
            }
        }
        XCTAssertEqual(labels.inventoryLabel(for: 24), "Lien")
        XCTAssertEqual(
            labels.inventoryLabel(for: 99), "Item (99)"
        )
        XCTAssertEqual(
            labels.linkLabel(effectiveAssetType: 6),
            "Object link"
        )
    }
}

final class ContentsInventoryPickerLabelsTests: XCTestCase {
    func testEnglishMatchesInventoryLabel() {
        XCTAssertEqual(
            ContentsInventoryPickerLabels.typeLabel(
                assetType: 10
            ), "Script"
        )
        XCTAssertEqual(
            ContentsInventoryPickerLabels.typeLabel(
                assetType: 11
            ), "Script"
        )
        XCTAssertEqual(
            ContentsInventoryPickerLabels.typeLabel(
                assetType: 7
            ), "Notecard"
        )
        XCTAssertEqual(
            ContentsInventoryPickerLabels.typeLabel(
                assetType: 24
            ), "Link"
        )
        XCTAssertEqual(
            ContentsInventoryPickerLabels.typeLabel(
                assetType: 99
            ), "Item (99)"
        )
    }

    func testLocalizedLabelsFlowThrough() {
        var labels = AssetTypeLabels.english
        labels.script = "Skript"
        labels.itemWithCode = "Artikel (%1$lld)"
        XCTAssertEqual(
            ContentsInventoryPickerLabels.typeLabel(
                assetType: 11, labels: labels
            ), "Skript"
        )
        XCTAssertEqual(
            ContentsInventoryPickerLabels.typeLabel(
                assetType: 42, labels: labels
            ),
            "Artikel (42)"
        )
    }
}

/// Mirror cycle 979: live-roster eject gating
/// (Android 1381afec) -- group only, never self,
/// `GP_MEMBER_EJECT` required, hidden while pending.
final class GroupRosterEjectPolicyTests: XCTestCase {
    func testEjectGatingGrid() {
        for isConference in [false, true] {
            for isSelf in [false, true] {
                for canEject in [false, true] {
                    for isPending in [false, true] {
                        XCTAssertEqual(
                            GroupRosterEjectPolicy
                                .canShowEject(
                                    isConference: isConference,
                                    isSelf: isSelf,
                                    canEjectMembers: canEject,
                                    isPending: isPending
                                ),
                            !isConference && !isSelf
                                && canEject && !isPending
                        )
                    }
                }
            }
        }
    }
}

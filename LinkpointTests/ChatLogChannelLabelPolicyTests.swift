import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ChatLogChannelLabelPolicyTests: XCTestCase {
    private let german: [String: String] = [
        ChatLogChannelLabelPolicy.allKey: "Alle",
        "chatlog.channel_all_channels": "Alle Kanäle",
        "chatlog.channel_all_count": "Alle ({count})",
        ChatLogChannelLabelPolicy.authorYouKey: "Du",
    ]

    func testAllChipCountLocalized() {
        XCTAssertEqual(
            ChatLogChannelLabelPolicy.chipTitle(
                channelKey: ChatLogStore.channelAll,
                storedLabel: "All", totalCount: 42
            ) { german[$0] ?? $0 },
            "Alle (42)"
        )
    }

    func testRealChannelLabelVerbatim() {
        XCTAssertEqual(
            ChatLogChannelLabelPolicy.chipTitle(
                channelKey: "im_bob", storedLabel: "IM · Bob",
                totalCount: 42
            ) { german[$0] ?? $0 },
            "IM · Bob"
        )
    }

    func testSelectedAllChannelsLocalized() {
        XCTAssertEqual(
            ChatLogChannelLabelPolicy.selectedLabel(
                channelKey: ChatLogStore.channelAll,
                storedLabel: "All"
            ) { german[$0] ?? $0 },
            "Alle Kanäle"
        )
    }

    func testSelectedRealChannelFallsBackToKey() {
        XCTAssertEqual(
            ChatLogChannelLabelPolicy.selectedLabel(
                channelKey: "group_g", storedLabel: ""
            ) { german[$0] ?? $0 },
            "group_g"
        )
    }

    func testOutgoingAuthorLocalizedIncomingVerbatim() {
        XCTAssertEqual(
            ChatLogChannelLabelPolicy.exportAuthor(
                outgoing: true, senderName: "Me"
            ) { german[$0] ?? $0 },
            "Du"
        )
        XCTAssertEqual(
            ChatLogChannelLabelPolicy.exportAuthor(
                outgoing: false, senderName: "Alice"
            ) { german[$0] ?? $0 },
            "Alice"
        )
    }

    func testBlankAndRawKeyDegradeToEnglish() {
        XCTAssertEqual(
            ChatLogChannelLabelPolicy.resolve(
                key: "chatlog.channel_all_channels"
            ) { _ in "  " },
            "All Channels"
        )
        XCTAssertEqual(
            ChatLogChannelLabelPolicy.chipTitle(
                channelKey: ChatLogStore.channelAll,
                storedLabel: "All", totalCount: -3
            ) { $0 },
            "All (0)"
        )
    }
}

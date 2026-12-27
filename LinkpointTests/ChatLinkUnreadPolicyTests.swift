// Mirror cycle 485 (iOS): behaviour tests for the PR #276
// inline chat-link + read-cursor policy. Mirrors Android
// ChatLinkParserTest / ChatReadCursorTest assertions without
// its source-string contracts. UNVERIFIED-ON-APPLE.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ChatLinkUnreadPolicyTests: XCTestCase {
    func testDetectsSecondlifeSlAndHopSlurls() {
        let text = "Meet at secondlife://Ahern/128/128/30 or "
            + "sl://Sandbox%20Cordova/64/64/25 or "
            + "hop://hg.osgrid.org:80/Wright%20Plaza/128/128/23"
        let spans = InlineChatLinkParser.parse(text)
        XCTAssertEqual(spans.count, 3)
        XCTAssertEqual(spans[0].kind, .slurl)
        XCTAssertEqual(spans[0].rawText, "secondlife://Ahern/128/128/30")
        XCTAssertEqual(spans[0].slurl?.region, "Ahern")
        XCTAssertEqual(spans[0].slurl?.x, 128)
        XCTAssertEqual(spans[0].slurl?.y, 128)
        XCTAssertEqual(spans[0].slurl?.z, 30)
        XCTAssertEqual(spans[1].slurl?.region, "Sandbox Cordova")
        XCTAssertEqual(spans[2].slurl?.region, "Wright Plaza")
        XCTAssertEqual(spans[2].slurl?.gridHost, "hg.osgrid.org:80")
        for span in spans {
            let slice = (text as NSString).substring(with: NSRange(
                location: span.utf16Start,
                length: span.utf16EndExclusive - span.utf16Start
            ))
            XCTAssertEqual(slice, span.rawText)
        }
    }

    func testDetectsWebMapSlurlsWithAndWithoutScheme() {
        let text = "Links: https://maps.secondlife.com/secondlife/Ahern/10/20/30, "
            + "http://slurl.com/secondlife/Morris/40/50/60, and "
            + "maps.secondlife.com/secondlife/Dore/12/34/56."
        let spans = InlineChatLinkParser.parse(text)
        XCTAssertEqual(spans.count, 3)
        XCTAssertTrue(spans.allSatisfy { $0.kind == .slurl })
        XCTAssertEqual(spans[0].slurl?.region, "Ahern")
        XCTAssertEqual(spans[1].slurl?.region, "Morris")
        XCTAssertEqual(spans[2].slurl?.region, "Dore")
        XCTAssertEqual(spans[2].url,
                       "https://maps.secondlife.com/secondlife/Dore/12/34/56")
        XCTAssertEqual(spans[2].rawText,
                       "maps.secondlife.com/secondlife/Dore/12/34/56")
    }

    func testDetectsHttpAndHttpsWebUrlsSeparateFromSlurls() {
        let text = "Docs at https://community.secondlife.com/forums/ "
            + "and http://example.org/guide?page=2#top!"
        let spans = InlineChatLinkParser.parse(text)
        XCTAssertEqual(spans.count, 2)
        XCTAssertEqual(spans[0].kind, .web)
        XCTAssertEqual(spans[0].url, "https://community.secondlife.com/forums/")
        XCTAssertNil(spans[0].slurl)
        XCTAssertEqual(spans[1].kind, .web)
        XCTAssertEqual(spans[1].url, "http://example.org/guide?page=2#top")
    }

    func testStripsTrailingPunctuationWithoutBreakingBalancedParens() {
        let text = "See (secondlife://Ahern/128/128/30), "
            + "[https://example.com/path], "
            + "https://en.wikipedia.org/wiki/Second_Life_(game)!, and "
            + "https://example.org/faq?a=1?"
        let spans = InlineChatLinkParser.parse(text)
        XCTAssertEqual(spans.count, 4)
        XCTAssertEqual(spans[0].rawText, "secondlife://Ahern/128/128/30")
        XCTAssertEqual(spans[0].slurl?.z, 30)
        XCTAssertEqual(spans[1].rawText, "https://example.com/path")
        XCTAssertEqual(spans[2].rawText,
                       "https://en.wikipedia.org/wiki/Second_Life_(game)")
        XCTAssertEqual(spans[3].rawText, "https://example.org/faq?a=1")
    }

    func testIgnoresPlainTextMalformedAndMidWordSchemes() {
        XCTAssertTrue(InlineChatLinkParser.parse("").isEmpty)
        XCTAssertTrue(InlineChatLinkParser
            .parse("Just normal chat with Ahern/128/128/30.").isEmpty)
        XCTAssertTrue(InlineChatLinkParser
            .parse("Broken secondlife:// and https:// alone").isEmpty)
        XCTAssertTrue(InlineChatLinkParser
            .parse("javascript:alert(1) mailto:test@example.com").isEmpty)
        // Android's regex matches this mid-word; iOS requires a
        // boundary (defect not copied).
        XCTAssertTrue(InlineChatLinkParser
            .parse("xhttps://example.org/path").isEmpty)
    }

    func testTapRoutesAndCautionRecord() {
        let spans = InlineChatLinkParser.parse(
            "Meet at secondlife://Ahern/128/128/30! Guide: https://community.secondlife.com."
        )
        XCTAssertEqual(spans.count, 2)
        XCTAssertEqual(InlineChatLinkParser.tapRoute(for: spans[0]),
                       .slurlConfirmation(url: "secondlife://Ahern/128/128/30"))
        XCTAssertEqual(InlineChatLinkParser.tapRoute(for: spans[1]),
                       .webCaution(url: "https://community.secondlife.com",
                                   host: "community.secondlife.com"))
        let record = InlineChatLinkParser.webCautionRecord(
            span: spans[1], senderName: " Alice ", body: "Guide",
            nextId: 7, nowMs: 1000
        )
        XCTAssertEqual(record?.id, "chat_link:7:1000")
        XCTAssertEqual(record?.title, "Web link in chat")
        XCTAssertEqual(record?.subtitle, "Alice")
        XCTAssertEqual(record?.status, .unread)
        XCTAssertEqual(record?.requiresCaution, true)
        XCTAssertEqual(record?.host, "community.secondlife.com")
        // SLURL spans and invalid web spans get no caution record.
        XCTAssertNil(InlineChatLinkParser.webCautionRecord(
            span: spans[0], senderName: nil, body: "",
            nextId: 8, nowMs: 1000
        ))
        let invalid = InlineChatLinkSpan(
            utf16Start: 0, utf16EndExclusive: 8, rawText: "https://",
            url: "https://", kind: .web, slurl: nil
        )
        XCTAssertNil(InlineChatLinkParser.webCautionRecord(
            span: invalid, senderName: nil, body: "",
            nextId: 9, nowMs: 1000
        ))
        XCTAssertNil(InlineChatLinkParser.tapRoute(for: invalid))
        XCTAssertEqual(InlineChatLinkParser.minimumTapTargetPoints, 44)
    }

    func testWebLinkCautionTitleLabelsDegradeAndLocalize() {
        // Mirror cycle 815 (Android ae0ffcbd): English default
        // pins the pre-existing title; blank/raw-key degrade.
        XCTAssertEqual(ChatWebLinkLabels.english.title(),
                       "Web link in chat")
        XCTAssertEqual(ChatWebLinkLabels(webLinkInChat: "  ")
            .title(), "Web link in chat")
        XCTAssertEqual(ChatWebLinkLabels(
            webLinkInChat: "shell.notifications.web_link_in_chat"
        ).title(), "Web link in chat")
        XCTAssertEqual(ChatWebLinkLabels(
            webLinkInChat: "Weblink im Chat"
        ).title(), "Weblink im Chat")
        let spans = InlineChatLinkParser.parse(
            "Guide: https://community.secondlife.com."
        )
        let record = InlineChatLinkParser.webCautionRecord(
            span: spans[0], senderName: "Alice", body: "Guide",
            nextId: 11, nowMs: 2000,
            labels: ChatWebLinkLabels(
                webLinkInChat: "Weblink im Chat"
            )
        )
        XCTAssertEqual(record?.title, "Weblink im Chat")
    }

    func testReadCursorsTrackChannelsAndExcludeOutgoingSelfMutedSystem() {
        let selfId = UUID()
        let alice = UUID()
        let bob = UUID()
        let muted = UUID()
        let group = UUID()
        func entry(_ id: Int64, _ channel: ChatUnreadChannel,
                   outgoing: Bool = false, sender: UUID?,
                   counts: Bool = true) -> ChatUnreadEntry {
            ChatUnreadEntry(id: id, channel: channel,
                            outgoing: outgoing, senderId: sender,
                            countsTowardUnread: counts)
        }
        var entries: [ChatUnreadEntry] = [
            entry(1, .local, sender: nil, counts: false),
            entry(2, .local, sender: alice),
            entry(3, .local, outgoing: true, sender: selfId),
            entry(4, .local, sender: selfId),
            entry(5, .im(sessionId: alice), sender: alice),
            entry(6, .im(sessionId: alice), sender: alice),
            entry(7, .im(sessionId: bob), sender: bob),
            entry(8, .im(sessionId: muted), sender: muted),
            entry(9, .group(groupId: group), sender: alice),
            entry(10, .group(groupId: group), sender: bob),
        ]
        var cursors = ChatReadCursorState()
        cursors.registerNonUnreadLocal(id: 1)
        var counts = cursors.counts(entries: entries, selfId: selfId,
                                    mutedIds: [muted])
        XCTAssertEqual(counts.localCount, 1)
        XCTAssertEqual(counts.imCounts[alice], 2)
        XCTAssertEqual(counts.imCounts[bob], 1)
        XCTAssertNil(counts.imCounts[muted])
        XCTAssertEqual(counts.imTotal, 3)
        XCTAssertEqual(counts.groupTotal, 2)
        XCTAssertEqual(counts.totalCount, 6)

        cursors.markImRead(sessionId: alice, entries: entries)
        counts = cursors.counts(entries: entries, selfId: selfId,
                                mutedIds: [muted])
        XCTAssertEqual(counts.localCount, 1)
        XCTAssertEqual(counts.imTotal, 1)
        XCTAssertNil(counts.imCounts[alice])

        // Muting Bob retroactively removes his unread (parity),
        // including his group message: local 1 + group 1 = 2.
        counts = cursors.counts(entries: entries, selfId: selfId,
                                mutedIds: [muted, bob])
        XCTAssertEqual(counts.imTotal, 0)
        XCTAssertEqual(counts.totalCount, 2)

        cursors.markGroupRead(groupId: group, entries: entries)
        cursors.markLocalRead(entries: entries)
        counts = cursors.counts(entries: entries, selfId: selfId,
                                mutedIds: [muted])
        XCTAssertEqual(counts.totalCount, 1)

        // A new Alice IM past her cursor counts again; cursors
        // never move backward.
        entries.append(entry(11, .im(sessionId: alice), sender: alice))
        cursors.advanceIm(sessionId: alice, to: 1)
        counts = cursors.counts(entries: entries, selfId: selfId,
                                mutedIds: [muted])
        XCTAssertEqual(counts.imCounts[alice], 1)
        XCTAssertEqual(counts.totalCount, 2)

        cursors.markAllImsRead(entries: entries)
        cursors.markAllGroupsRead(entries: entries)
        counts = cursors.counts(entries: entries, selfId: selfId,
                                mutedIds: [muted])
        XCTAssertEqual(counts.totalCount, 0)
        XCTAssertNil(counts.tabBadgeText)

        cursors.reset()
        XCTAssertEqual(cursors.localCursorId, 0)
        XCTAssertTrue(cursors.imCursorIds.isEmpty)
    }

    func testBadgeTextCapsAndHides() {
        XCTAssertNil(ChatUnreadCounts485.badgeText(for: 0))
        XCTAssertNil(ChatUnreadCounts485.badgeText(for: -1))
        XCTAssertEqual(ChatUnreadCounts485.badgeText(for: 1), "1")
        XCTAssertEqual(ChatUnreadCounts485.badgeText(for: 99), "99")
        XCTAssertEqual(ChatUnreadCounts485.badgeText(for: 100), "99+")
        var counts = ChatUnreadCounts485()
        counts.localCount = 60
        counts.imCounts[UUID()] = 50
        XCTAssertEqual(counts.totalCount, 110)
        XCTAssertEqual(counts.tabBadgeText, "99+")
    }

    // s2021: Android 4f9d9589 calibrated badge fill.
    func testShellTabBadgeSurfaceS2021() {
        typealias P = ShellTabBadgeSurfacePolicy
        // Glossy pack + glass on (Android test setup):
        // verdict is still the opaque calibrated fill.
        let glossy = P.verdict(
            count: 1, microSpacingPt: 4,
            glassEffectsEnabled: true,
            decorativeSurfaceTreatment: true)
        XCTAssertTrue(glossy.isVisible)
        XCTAssertEqual(glossy.badgeText, "1")
        XCTAssertEqual(glossy.fillAlpha, 1)
        XCTAssertFalse(glossy.appliesSurfaceTreatment)
        XCTAssertEqual(glossy.tonalElevationPt, 0)
        XCTAssertEqual(glossy.shadowElevationPt, 0)
        XCTAssertEqual(glossy.minWidthPt, 16)
        XCTAssertEqual(glossy.minHeightPt, 16)
        XCTAssertEqual(glossy.horizontalPaddingPt, 4)
        XCTAssertEqual(glossy.verticalPaddingPt, 1)
        // Glass/treatment inputs never change rendering.
        let plain = P.verdict(
            count: 1, microSpacingPt: 4,
            glassEffectsEnabled: false,
            decorativeSurfaceTreatment: false)
        XCTAssertEqual(glossy, plain)
        // Hidden at zero/negative; text caps at 99+.
        XCTAssertFalse(P.verdict(
            count: 0, microSpacingPt: 4,
            glassEffectsEnabled: true,
            decorativeSurfaceTreatment: true).isVisible)
        XCTAssertNil(P.verdict(
            count: -2, microSpacingPt: 4,
            glassEffectsEnabled: false,
            decorativeSurfaceTreatment: false).badgeText)
        XCTAssertEqual(P.verdict(
            count: 100, microSpacingPt: 4,
            glassEffectsEnabled: false,
            decorativeSurfaceTreatment: false).badgeText, "99+")
        // Garbage microSpacing sanitises, minimum holds.
        for bad in [Double.nan, .infinity, -4] {
            let v = P.verdict(
                count: 3, microSpacingPt: bad,
                glassEffectsEnabled: true,
                decorativeSurfaceTreatment: true)
            XCTAssertEqual(v.horizontalPaddingPt, 0)
            XCTAssertEqual(v.minWidthPt, 16)
            XCTAssertEqual(v.fillAlpha, 1)
        }
    }
}

final class ShellTabBadgeClearance1127Tests: XCTestCase {
    private typealias Policy = ShellTabBadgeClearancePolicy

    func testCompactIconEndClearanceAndroidVectors() {
        // Android 89797bdf CyberpunkShell test vectors.
        let single = Policy.clearance(
            fontScale: 1, iconSizePt: 16, badgeCount: 3)
        XCTAssertEqual(single.topPt, 5)
        XCTAssertEqual(single.endPt, 16)
        let twoDigit = Policy.clearance(
            fontScale: 1, iconSizePt: 16, badgeCount: 42)
        XCTAssertEqual(twoDigit.topPt, 5)
        XCTAssertEqual(twoDigit.endPt, 21)
        let overflow = Policy.clearance(
            fontScale: 1, iconSizePt: 16, badgeCount: 120)
        XCTAssertEqual(overflow.topPt, 5)
        XCTAssertEqual(overflow.endPt, 26)
        let scaled15 = Policy.clearance(
            fontScale: 1.5, iconSizePt: 16, badgeCount: 120)
        XCTAssertEqual(scaled15.endPt, 31.2, accuracy: 0.0001)
        XCTAssertLessThanOrEqual(scaled15.endPt, 32)
        let scaled20 = Policy.clearance(
            fontScale: 2, iconSizePt: 16, badgeCount: 120)
        XCTAssertEqual(scaled20.endPt, 32)
    }

    func testNonCompactIconsKeepBaseEndClearance() {
        XCTAssertEqual(Policy.clearance(
            fontScale: 1.5, iconSizePt: 20,
            badgeCount: 120).endPt, 8)
        XCTAssertEqual(Policy.clearance(
            fontScale: 1, iconSizePt: 18,
            badgeCount: 120).endPt, 8)
        // Top clearance still grows with font scale.
        XCTAssertEqual(Policy.clearance(
            fontScale: 1.5, iconSizePt: 20,
            badgeCount: 120).topPt, 9)
        XCTAssertEqual(Policy.clearance(
            fontScale: 2, iconSizePt: 20,
            badgeCount: 120).topPt, 13)
    }

    func testGarbageInputsFailToAndroidDefaults() {
        for badScale in [Double.nan, .infinity, 0.5] {
            let c = Policy.clearance(
                fontScale: badScale, iconSizePt: 16,
                badgeCount: 3)
            XCTAssertEqual(c.topPt, 5)
            XCTAssertEqual(c.endPt, 16)
        }
        // NaN icon size is not compact (Android comparison).
        XCTAssertEqual(Policy.clearance(
            fontScale: 1, iconSizePt: .nan,
            badgeCount: 120).endPt, 8)
    }

    func testBadgedIconOffsetWinampCentredOthersShift() {
        XCTAssertEqual(Policy.badgedIconXOffsetPt(
            badgeCount: 3, isRightToLeft: false), -17)
        XCTAssertEqual(Policy.badgedIconXOffsetPt(
            badgeCount: 3, isRightToLeft: true), 17)
        // Winamp passes 0: icon stays centred, both ways.
        for rtl in [false, true] {
            XCTAssertEqual(Policy.badgedIconXOffsetPt(
                badgeCount: 3,
                configuredStartOffsetPt:
                    Policy.winampBadgedIconStartOffsetPt,
                isRightToLeft: rtl), 0)
        }
        XCTAssertEqual(Policy.badgedIconXOffsetPt(
            badgeCount: 0, isRightToLeft: false), 0)
        XCTAssertEqual(Policy.badgedIconXOffsetPt(
            badgeCount: 3,
            configuredStartOffsetPt: .nan,
            isRightToLeft: false), 0)
    }
}

final class ShellTabBadgeHostLayoutPolicyTests: XCTestCase {
    private typealias Policy = ShellTabBadgeHostLayoutPolicy

    func testHiddenBadgeReservesNothing() {
        let layout = Policy.layout(
            badgeCount: 0, iconSizePt: 16,
            microSpacingPt: 4, isRightToLeft: false)
        XCTAssertFalse(layout.isBadgeVisible)
        XCTAssertNil(layout.badgeText)
        XCTAssertEqual(layout.topClearancePt, 0)
        XCTAssertEqual(layout.endClearancePt, 0)
        XCTAssertEqual(layout.iconXOffsetPt, 0)
        XCTAssertEqual(layout.minTouchTargetPt, 44)
    }

    func testCompactVisibleBadgeComposesClearance() {
        let layout = Policy.layout(
            badgeCount: 120, iconSizePt: 16,
            microSpacingPt: 4, isRightToLeft: false)
        XCTAssertTrue(layout.isBadgeVisible)
        XCTAssertEqual(layout.badgeText, "99+")
        XCTAssertEqual(layout.topClearancePt, 5)
        XCTAssertEqual(layout.endClearancePt, 26)
        XCTAssertEqual(layout.iconXOffsetPt, -17)
        XCTAssertEqual(layout.badgeMinWidthPt, 16)
        XCTAssertEqual(layout.badgeMinHeightPt, 16)
        XCTAssertEqual(layout.badgeHorizontalPaddingPt, 4)
        XCTAssertEqual(layout.badgeVerticalPaddingPt, 1)
        XCTAssertEqual(layout.fillAlpha, 1)
    }

    func testWinampCentredAndRtlShiftFlips() {
        let winamp = Policy.layout(
            badgeCount: 3, iconSizePt: 16,
            microSpacingPt: 4,
            configuredStartOffsetPt:
                ShellTabBadgeClearancePolicy
                    .winampBadgedIconStartOffsetPt,
            isRightToLeft: true)
        XCTAssertEqual(winamp.iconXOffsetPt, 0)
        XCTAssertEqual(winamp.endClearancePt, 16)
        let rtl = Policy.layout(
            badgeCount: 3, iconSizePt: 20,
            microSpacingPt: .nan, isRightToLeft: true)
        XCTAssertEqual(rtl.iconXOffsetPt, 17)
        XCTAssertEqual(rtl.endClearancePt, 8)
        XCTAssertEqual(rtl.badgeHorizontalPaddingPt, 0)
    }
}

// Mirror cycle 497 (iOS): Android PR #268 live regions +
// non-modal panel focus policy vectors.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize owed.

import XCTest

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LiveRegionsPanelFocusPolicyTests: XCTestCase {
    private let groupId = UUID(uuidString: "00000000-0000-0000-0000-0000000000aa")!
    private let otherGroupId = UUID(uuidString: "00000000-0000-0000-0000-0000000000bb")!
    private let senderId = UUID(uuidString: "00000000-0000-0000-0000-0000000000cc")!
    private let mutedId = UUID(uuidString: "00000000-0000-0000-0000-0000000000dd")!

    private func groupEntry(
        id: Int64, group: UUID? = nil, from: String = "Alice",
        fromId: UUID? = nil, text: String, outgoing: Bool = false
    ) -> GroupChatEntry {
        GroupChatEntry(
            id: id, groupId: group ?? groupId, fromId: fromId,
            fromName: from, text: text, outgoing: outgoing,
            timestampMs: id * 1_000, offline: false,
            history: false, isMention: false
        )
    }

    private func chatEntry(
        id: Int64, from: String = "Bob", text: String,
        outgoing: Bool = false
    ) -> AccessibleChatEntry {
        AccessibleChatEntry(
            id: id, kind: .local, fromName: from, fromId: senderId,
            text: text, outgoing: outgoing, chatType: 1
        )
    }

    func testGroupFormatExactCopy() {
        XCTAssertEqual(
            LiveRegionsPanelFocusPolicy.formatCoalescedGroupChatAnnouncement(entries: []),
            ""
        )
        XCTAssertEqual(
            LiveRegionsPanelFocusPolicy.formatCoalescedGroupChatAnnouncement(
                entries: [groupEntry(id: 1, text: "hi")],
                groupNames: [groupId: "Builders"]
            ),
            "Incoming in Builders from Alice: hi"
        )
        XCTAssertEqual(
            LiveRegionsPanelFocusPolicy.formatCoalescedGroupChatAnnouncement(
                entries: [groupEntry(id: 1, text: "hi")]
            ),
            "Incoming group message from Alice: hi"
        )
        XCTAssertEqual(
            LiveRegionsPanelFocusPolicy.formatCoalescedGroupChatAnnouncement(
                entries: [groupEntry(id: 1, text: "a"),
                          groupEntry(id: 2, from: "  ", text: "b")],
                groupNames: [groupId: "  "]
            ),
            "2 new group messages. Latest from Unknown: b"
        )
        XCTAssertEqual(
            LiveRegionsPanelFocusPolicy.formatCoalescedGroupChatAnnouncement(
                entries: [groupEntry(id: 1, text: "a"),
                          groupEntry(id: 2, text: "b")],
                groupNames: [groupId: "Builders"]
            ),
            "2 new group messages. Latest in Builders from Alice: b"
        )
    }

    func testGroupCoalescerBaselineFilterBurstSuppress() {
        let coalescer = LiveRegionChatCoalescer(throttleMs: 1_500)
        // Baseline scrollback never spoken.
        XCTAssertFalse(coalescer.ingestGroupChat(
            [groupEntry(id: 1, text: "old")], groupNames: [groupId: "Builders"]
        ))
        XCTAssertNil(coalescer.flush(nowMs: 1_000))
        // Outgoing, muted, whitespace-only filtered.
        XCTAssertFalse(coalescer.ingestGroupChat(
            [groupEntry(id: 2, text: "mine", outgoing: true),
             groupEntry(id: 3, fromId: mutedId, text: "muted"),
             groupEntry(id: 4, text: "   ")],
            groupNames: [groupId: "Builders"], mutedIds: [mutedId]
        ))
        XCTAssertNil(coalescer.flush(nowMs: 1_200))
        // First incoming speaks; burst inside throttle waits.
        XCTAssertTrue(coalescer.ingestGroupChat(
            [groupEntry(id: 5, text: "hello")], groupNames: [groupId: "Builders"]
        ))
        XCTAssertEqual(coalescer.flush(nowMs: 2_000),
                       "Incoming in Builders from Alice: hello")
        XCTAssertTrue(coalescer.ingestGroupChat(
            [groupEntry(id: 6, text: "one"), groupEntry(id: 7, text: "two")],
            groupNames: [groupId: "Builders"]
        ))
        XCTAssertNil(coalescer.flush(nowMs: 2_600))
        XCTAssertEqual(coalescer.flush(nowMs: 3_500),
                       "2 new group messages. Latest in Builders from Alice: two")
        // Suppressed arrivals advance the mark, never replay.
        XCTAssertFalse(coalescer.ingestGroupChat(
            [groupEntry(id: 8, text: "while reading")],
            groupNames: [groupId: "Builders"], suppress: true
        ))
        XCTAssertFalse(coalescer.ingestGroupChat(
            [groupEntry(id: 8, text: "while reading")],
            groupNames: [groupId: "Builders"]
        ))
        XCTAssertNil(coalescer.flush(nowMs: 6_000))
        // Per-group marks: other group baseline is independent
        // only on first group ingest overall; a new group with
        // a fresh id still queues after initialization.
        XCTAssertTrue(coalescer.ingestGroupChat(
            [groupEntry(id: 1, group: otherGroupId, text: "elsewhere")]
        ))
        XCTAssertEqual(coalescer.flush(nowMs: 7_000),
                       "Incoming group message from Alice: elsewhere")
    }

    func testSuppressDropsOnlyOwnChannelAndDiscardPending() {
        let coalescer = LiveRegionChatCoalescer(throttleMs: 1_500)
        XCTAssertFalse(coalescer.ingest([chatEntry(id: 1, text: "old")]))
        XCTAssertFalse(coalescer.ingestGroupChat([groupEntry(id: 1, text: "old")]))
        XCTAssertTrue(coalescer.ingestGroupChat([groupEntry(id: 2, text: "kept")]))
        // Chat suppress must not drop queued group speech.
        XCTAssertFalse(coalescer.ingest(
            [chatEntry(id: 2, text: "suppressed")], suppress: true
        ))
        XCTAssertTrue(coalescer.hasPending)
        XCTAssertEqual(coalescer.flush(nowMs: 1_000),
                       "Incoming group message from Alice: kept")
        // discardPending clears without resetting marks.
        XCTAssertTrue(coalescer.ingest([chatEntry(id: 3, text: "queued")]))
        coalescer.discardPending()
        XCTAssertFalse(coalescer.hasPending)
        XCTAssertNil(coalescer.flush(nowMs: 2_000))
        XCTAssertFalse(coalescer.ingest([chatEntry(id: 3, text: "queued")]))
    }

    func testMixedSnapshotBurstFormat() {
        let coalescer = LiveRegionChatCoalescer(throttleMs: 1_500)
        _ = coalescer.ingest([chatEntry(id: 1, text: "old")])
        _ = coalescer.ingestGroupChat([groupEntry(id: 1, text: "old")])
        XCTAssertTrue(coalescer.ingest([chatEntry(id: 2, text: "local hi")]))
        XCTAssertTrue(coalescer.ingestGroupChat(
            [groupEntry(id: 2, from: "Carol", text: "group hi")]
        ))
        XCTAssertEqual(coalescer.flush(nowMs: 1_000),
                       "2 new messages. Latest from Carol: group hi")
    }

    func testAutoPilotTrackerTransitionsOnly() {
        let tracker = AutoPilotAnnouncementTracker()
        XCTAssertNil(tracker.onTransition(
            AutoPilotAnnouncementHelper.snapshot(for: .idle)
        ))
        let walking = AutoPilotState.walkingTo(
            label: "Plaza", targetX: 10.4, targetY: 20.6,
            targetZ: 0, distanceMetres: 30
        )
        XCTAssertEqual(tracker.onTransition(
            AutoPilotAnnouncementHelper.snapshot(for: walking)
        ),
        "Walking to Plaza")
        // Distance tick: same key, no re-speech.
        let tick = AutoPilotState.walkingTo(
            label: "Plaza", targetX: 10.4, targetY: 20.6,
            targetZ: 0, distanceMetres: 12
        )
        XCTAssertNil(tracker.onTransition(
            AutoPilotAnnouncementHelper.snapshot(for: tick)
        ))
        XCTAssertEqual(tracker.onTransition(
            AutoPilotAnnouncementHelper.snapshot(for: .idle)
        ),
        "Arrived at Plaza")
        XCTAssertNil(tracker.onTransition(
            AutoPilotAnnouncementHelper.snapshot(for: .idle)
        ))
        // Following, then stop.
        XCTAssertEqual(tracker.onTransition(
            AutoPilotAnnouncementHelper.snapshot(for: .following(
                targetId: senderId, targetName: "Alice", distanceMetres: 5
            ))
        ),
        "Following Alice")
        XCTAssertEqual(tracker.onTransition(
            AutoPilotAnnouncementHelper.snapshot(for: .idle)
        ),
        "Auto-Pilot stopped")
        // Waypoint wins; blank label falls back to coords.
        let waypoint = AutoPilotAnnouncementHelper.snapshot(
            waypointLabel: " ", waypointX: 3.6, waypointY: 4.4,
            autoPilotState: .idle
        )
        XCTAssertEqual(waypoint.activeAnnouncement,
                       "Walking to waypoint (4, 4)")
        XCTAssertEqual(tracker.onTransition(waypoint),
                       "Walking to waypoint (4, 4)")
        XCTAssertEqual(tracker.onTransition(
            AutoPilotAnnouncementHelper.snapshot(
                waypointLabel: nil, waypointX: nil, waypointY: nil,
                autoPilotState: .idle
            )
        ),
        "Waypoint navigation ended")
    }

    func testAutoPilotLocalizedLabelsAndDegradation() {
        // Mirror cycle 830: custom templates render literally;
        // a `%` in the name is never a specifier.
        var labels = AutoPilotAnnouncementLabels.english
        labels.walkingTo = "Gehe zu %1$@"
        labels.arrived = "Angekommen: %1$@"
        labels.stopped = "Auto-Pilot gestoppt"
        let walking = AutoPilotState.walkingTo(
            label: "Plaza %1$@", targetX: 1, targetY: 2,
            targetZ: 0, distanceMetres: 3
        )
        let snap = AutoPilotAnnouncementHelper.snapshot(
            for: walking, labels: labels
        )
        XCTAssertEqual(snap.activeAnnouncement, "Gehe zu Plaza %1$@")
        XCTAssertEqual(snap.stoppedAnnouncement, "Angekommen: Plaza %1$@")
        let tracker = AutoPilotAnnouncementTracker(labels: labels)
        _ = tracker.onTransition(AutoPilotAnnouncementHelper.snapshot(
            for: .following(
                targetId: senderId, targetName: "Alice",
                distanceMetres: 5
            ),
            labels: labels
        ))
        XCTAssertEqual(tracker.onTransition(
            AutoPilotAnnouncementHelper.snapshot(
                for: .idle, labels: labels
            )
        ), "Auto-Pilot gestoppt")
        // Degradation: raw keys / placeholder-less named /
        // stray % fall back to English, keeping the name.
        let degraded = AutoPilotAnnouncementLabels.resolve { key in
            key.rawValue
        }
        XCTAssertEqual(degraded, .english)
        let stray = AutoPilotAnnouncementLabels.resolve { _ in
            "Walking %d"
        }
        XCTAssertEqual(stray, .english)
        // Android %1$s spelling is accepted and normalized.
        let legacy = AutoPilotAnnouncementLabels.resolve { key in
            key == L10n.Shell.Minimap.autopilotAnnounceWalkingTo
                ? "Walking to %1$s" : key.rawValue
        }
        XCTAssertEqual(legacy.walkingTo, "Walking to %1$@")
        XCTAssertEqual(legacy.stopped, "Auto-Pilot stopped")
    }

    func testMcpExpiryTrackerSingleWarning() {
        let tracker = McpApprovalExpiryTracker()
        XCTAssertNil(tracker.onTick(remainingSec: 30, toolTitle: "Send Chat"))
        XCTAssertNil(tracker.onTick(remainingSec: 11, toolTitle: "Send Chat"))
        XCTAssertEqual(tracker.onTick(remainingSec: 10, toolTitle: "Send Chat"),
                       "10 seconds remaining to approve or deny Send Chat.")
        for sec in [9, 5, 1, 0] as [Int64] {
            XCTAssertNil(tracker.onTick(remainingSec: sec, toolTitle: "Send Chat"))
        }
        XCTAssertEqual(McpHudAnnouncementDefaults.formatKillSwitchAlert(),
                       "MCP emergency kill switch engaged. All agent actions halted.")
        XCTAssertEqual(McpHudAnnouncementDefaults.formatPendingCountStatus(pendingCount: 0),
                       "No pending MCP approvals.")
        XCTAssertEqual(McpHudAnnouncementDefaults.formatPendingCountStatus(pendingCount: 1),
                       "1 pending MCP approval.")
        XCTAssertEqual(McpHudAnnouncementDefaults.formatPendingCountStatus(pendingCount: 4),
                       "4 pending MCP approvals.")
        XCTAssertEqual(
            McpHudAnnouncementDefaults.formatExpiryWarningAnnouncement(
                toolTitle: "X", remainingSec: 0
            ),
            "1 seconds remaining to approve or deny X."
        )
    }

    func testSlashDispatchResultSemantics() {
        XCTAssertFalse(SlashCommandDispatchResult.ignored.clearInput)
        XCTAssertTrue(SlashCommandDispatchResult.chatSent.clearInput)
        XCTAssertTrue(SlashCommandDispatchResult.status(message: "ok").clearInput)
        XCTAssertFalse(SlashCommandDispatchResult.error(message: "nope").clearInput)
        XCTAssertTrue(SlashCommandDispatchResult.error(
            message: "nope", clearInput: true
        ).clearInput)
        XCTAssertEqual(SlashCommandDispatchResult.status(message: "ok").announcement.kind,
                       .polite)
        XCTAssertEqual(SlashCommandDispatchResult.error(message: "nope").announcement.kind,
                       .assertive)
        XCTAssertEqual(SlashCommandDispatchResult.ignored.announcement.kind, .none)
        XCTAssertNil(LiveRegionsPanelFocusPolicy.transitionAnnouncement("  "))
        XCTAssertEqual(LiveRegionsPanelFocusPolicy.transitionAnnouncement("Arrived"),
                       "Arrived")
    }

    func testNonModalPanelFocusDecision() {
        var policy = NonModalPanelFocusPolicy()
        XCTAssertEqual(policy.panelMounted(panelId: "drawer", focusKey: "a"),
                       .transfer(panelId: "drawer"))
        XCTAssertEqual(policy.panelMounted(panelId: "drawer", focusKey: "a"),
                       .none)
        XCTAssertEqual(policy.panelMounted(panelId: "drawer", focusKey: "b"),
                       .transfer(panelId: "drawer"))
        XCTAssertEqual(policy.panelDisposed(
            panelId: "other", restoreElementId: "chip",
            restoreTargetPresent: true
        ), .none)
        XCTAssertEqual(policy.panelDisposed(
            panelId: "drawer", restoreElementId: "chip",
            restoreTargetPresent: true
        ), .restore(elementId: "chip"))
        // No transfer -> no restore; missing target -> no restore.
        XCTAssertEqual(policy.panelDisposed(
            panelId: "drawer", restoreElementId: "chip",
            restoreTargetPresent: true
        ), .none)
        _ = policy.panelMounted(panelId: "drawer", focusKey: "c")
        XCTAssertEqual(policy.panelDisposed(
            panelId: "drawer", restoreElementId: "chip",
            restoreTargetPresent: false
        ), .none)
    }

    func testAccessibleControlsDefaultsLiveRegionHostIntegration() {
        let groupId = UUID()
        let entry = GroupChatEntry(
            id: 1,
            groupId: groupId,
            fromId: UUID(),
            fromName: "Alice",
            text: "Ready for launch",
            outgoing: false,
            timestampMs: 1_000,
            offline: false,
            history: false,
            isMention: false
        )
        let formatted = AccessibleControlsDefaults.formatCoalescedGroupChatAnnouncement(
            entries: [entry],
            groupNames: [groupId: "Builders"]
        )
        XCTAssertEqual(
            formatted,
            LiveRegionsPanelFocusPolicy.formatCoalescedGroupChatAnnouncement(
                entries: [entry],
                groupNames: [groupId: "Builders"]
            )
        )
        XCTAssertNil(AccessibleControlsDefaults.transitionPoliteAnnouncement("   "))
        XCTAssertEqual(
            AccessibleControlsDefaults.transitionPoliteAnnouncement("  Panel opened  "),
            "Panel opened"
        )
    }
}

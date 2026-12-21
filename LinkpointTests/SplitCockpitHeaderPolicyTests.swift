// XCTest goldens for SplitCockpitHeaderPolicy.swift
// (mirror cycle 548, Android PR #353 split cockpit
// routing / badges / voice status / shell chrome).
// UNVERIFIED-ON-APPLE: no Xcode on this VM; goldens
// cross-checked by python replica. Appetize owed.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SplitCockpitHeaderPolicyTests: XCTestCase {
    private typealias P = SplitCockpitHeaderPolicy

    func testPaneOrderLabelsAndIdentifiers() {
        XCTAssertEqual(P.Pane.allCases.map(\.rawValue),
                       ["chat", "people", "inventory", "map",
                        "search", "outfits", "voice", "objects",
                        "parcel", "regionEstate", "sound"])
        XCTAssertEqual(P.Pane.search.label, "Search")
        XCTAssertEqual(P.Pane.objects.tabIdentifier,
                       "split_pane_tab_objects")
        XCTAssertEqual(P.Pane.chat.badgeIdentifier,
                       "split_pane_tab_badge_chat")
    }

    func testSearchIsGridSearchObjectsIsAreaSearch() {
        XCTAssertEqual(P.destination(for: .search), .gridSearch)
        XCTAssertEqual(P.destination(for: .objects), .areaSearch)
        XCTAssertEqual(P.destination(for: .chat), .chat)
        XCTAssertEqual(P.destination(for: .people), .peopleHub)
        XCTAssertEqual(P.destination(for: .voice), .voiceControls)
        XCTAssertEqual(P.bodyPadding(for: .voice), 10)
        XCTAssertEqual(P.bodyPadding(for: .objects), 10)
        XCTAssertEqual(P.bodyPadding(for: .search), 0)
    }

    func testAreaSearchChipRouting() {
        XCTAssertEqual(
            P.areaSearchRoute(cockpitDocked: true,
                              hasPaneOpener: true),
            .dockedPane(.objects)
        )
        XCTAssertEqual(
            P.areaSearchRoute(cockpitDocked: false,
                              hasPaneOpener: true),
            .moreDestination("AREA_SEARCH")
        )
        XCTAssertEqual(
            P.areaSearchRoute(cockpitDocked: true,
                              hasPaneOpener: false),
            .moreDestination("AREA_SEARCH")
        )
    }

    func testBadgeCountOnlyChatAndPeople() {
        XCTAssertEqual(P.badgeCount(for: .chat, chatUnread: 3,
                                    peopleUnread: 1), 3)
        XCTAssertEqual(P.badgeCount(for: .people, chatUnread: 3,
                                    peopleUnread: 1), 1)
        XCTAssertEqual(P.badgeCount(for: .search, chatUnread: 3,
                                    peopleUnread: 1), 0)
        XCTAssertEqual(P.badgeCount(for: .objects, chatUnread: 3,
                                    peopleUnread: 1), 0)
        XCTAssertEqual(P.badgeCount(for: .chat, chatUnread: 0,
                                    peopleUnread: 0), 0)
        XCTAssertEqual(P.badgeCount(for: .chat, chatUnread: -2,
                                    peopleUnread: 0), 0)
    }

    func testBadgeLabelCapsAt99Plus() {
        XCTAssertNil(P.badgeLabel(count: 0))
        XCTAssertNil(P.badgeLabel(count: -1))
        XCTAssertEqual(P.badgeLabel(count: 1), "1")
        XCTAssertEqual(P.badgeLabel(count: 99), "99")
        XCTAssertEqual(P.badgeLabel(count: 100), "99+")
    }

    func testBadgePlanAccessibilityAndColors() {
        let sel = P.badgePlan(for: .chat, chatUnread: 3,
                              peopleUnread: 0, isSelected: true)
        XCTAssertTrue(sel.visible)
        XCTAssertEqual(sel.label, "3")
        XCTAssertEqual(sel.accessibilityValue, "3 unread")
        XCTAssertTrue(sel.usesSelectedColors)
        XCTAssertTrue(sel.pillHiddenFromAccessibility)
        XCTAssertEqual(sel.minSize, 16)
        XCTAssertTrue(P.chipHasTrailingBadge(sel))
        let none = P.badgePlan(for: .map, chatUnread: 3,
                               peopleUnread: 3, isSelected: false)
        XCTAssertFalse(none.visible)
        XCTAssertNil(none.accessibilityValue)
        XCTAssertFalse(P.chipHasTrailingBadge(none))
    }

    func testReopenPlanGating() {
        XCTAssertTrue(P.reopenPlan(isZen: false,
                                   availableWidth: 840,
                                   cockpitEnabled: false).visible)
        XCTAssertFalse(P.reopenPlan(isZen: false,
                                    availableWidth: 839,
                                    cockpitEnabled: false).visible)
        XCTAssertFalse(P.reopenPlan(isZen: true,
                                    availableWidth: 1200,
                                    cockpitEnabled: false).visible)
        XCTAssertFalse(P.reopenPlan(isZen: false,
                                    availableWidth: 1200,
                                    cockpitEnabled: true).visible)
        let plan = P.reopenPlan(isZen: false, availableWidth: 1200,
                                cockpitEnabled: false)
        XCTAssertEqual(plan.label, "Cockpit")
        XCTAssertEqual(plan.accessibilityLabel,
                       "Open split-screen cockpit")
        XCTAssertEqual(plan.identifier, "split_cockpit_expand")
        XCTAssertEqual(plan.minTarget, 48)
        XCTAssertTrue(plan.themed)
    }

    func testVoiceLabelStatePrecedence() {
        XCTAssertEqual(P.voiceLabel(.init(state: .idle)), "Voice")
        XCTAssertEqual(P.voiceLabel(.init(state: .closed)), "Voice")
        XCTAssertEqual(P.voiceLabel(.init(state: .connecting)),
                       "Joining…")
        XCTAssertEqual(P.voiceLabel(.init(state: .closing)),
                       "Leaving…")
        XCTAssertEqual(P.voiceLabel(.init(state: .failed)),
                       "Voice Err")
        XCTAssertEqual(P.voiceLabel(.init(state: .connected)),
                       "Live")
        XCTAssertEqual(P.voiceLabel(.init(
            state: .connected, microphoneMuted: true
        )), "Muted")
        XCTAssertEqual(P.voiceLabel(.init(
            state: .connected, speakingCount: 2,
            microphoneMuted: true
        )), "Live (2)")
        XCTAssertEqual(P.voiceLabel(.init(
            state: .connected, speakingCount: 2,
            pttEnabled: true
        )), "PTT")
        XCTAssertEqual(P.voiceLabel(.init(
            state: .connected, listenOnly: true,
            pttEnabled: true
        )), "Listen")
        XCTAssertEqual(P.voiceLabel(.init(
            state: .connected, listenOnly: true,
            moderatorMuted: true
        )), "Mod Muted")
        XCTAssertEqual(P.voiceLabel(.init(
            state: .connected, moderatorMuted: true,
            activeCallLabel: "  Call with Ann "
        )),
        "Call with Ann")
        XCTAssertEqual(P.voiceLabel(.init(
            state: .connected, activeCallLabel: "   "
        )), "Live")
    }

    func testVoiceIconAndTone() {
        XCTAssertEqual(P.voiceIcon(.init(state: .connected)), .mic)
        XCTAssertEqual(P.voiceIcon(.init(
            state: .connected, microphoneMuted: true
        )), .micOff)
        XCTAssertEqual(P.voiceIcon(.init(
            state: .connected, microphoneMuted: true,
            activeCallLabel: "Ann"
        )), .call)
        XCTAssertEqual(P.voiceIcon(.init(state: .connecting)),
                       .connecting)
        XCTAssertEqual(P.voiceIcon(.init(state: .failed)), .idle)
        XCTAssertEqual(P.voiceTone(.init(state: .connected)), .live)
        XCTAssertEqual(P.voiceTone(.init(
            state: .connected, pttEnabled: true,
            pttActive: true
        )), .live)
        XCTAssertEqual(P.voiceTone(.init(
            state: .connected, listenOnly: true
        )), .neutral)
        XCTAssertEqual(P.voiceTone(.init(state: .failed)), .failed)
        XCTAssertEqual(P.voiceTone(.init(state: .idle)), .neutral)
    }

    func testVoiceHeaderPlacementExactlyOne() {
        let inputs = P.VoiceInputs(state: .connected)
        XCTAssertEqual(P.voiceHeaderPlan(
            hostPresent: false, collapseSecondary: false,
            inputs: inputs
        ).placement, .none)
        XCTAssertEqual(P.voiceHeaderPlan(
            hostPresent: false, collapseSecondary: true,
            inputs: inputs
        ).placement, .none)
        let inline = P.voiceHeaderPlan(
            hostPresent: true, collapseSecondary: false,
            inputs: inputs
        )
        XCTAssertEqual(inline.placement, .inlineButton)
        XCTAssertEqual(inline.buttonIdentifier,
                       "topbar_voice_status_button")
        XCTAssertEqual(inline.accessibilityLabel, "Voice controls")
        XCTAssertEqual(inline.accessibilityValue, "Live")
        XCTAssertEqual(inline.minTarget, 48)
        let menu = P.voiceHeaderPlan(
            hostPresent: true, collapseSecondary: true,
            inputs: inputs
        )
        XCTAssertEqual(menu.placement, .overflowMenuItem)
        XCTAssertEqual(menu.menuItemLabel, "Voice (Live)")
        XCTAssertEqual(menu.menuItemIdentifier,
                       "topbar_voice_status_menu_item")
        XCTAssertEqual(menu.sheetIdentifier,
                       "topbar_voice_controls_sheet")
        XCTAssertTrue(menu.sheetLargeDetentOnly)
    }

    func testVoiceSheetLifecycle() {
        XCTAssertTrue(P.voiceSheetStaysOpen(hostPresent: true,
                                            sceneActive: false))
        XCTAssertFalse(P.voiceSheetStaysOpen(hostPresent: false,
                                             sceneActive: true))
    }

    func testShellChromePlans() {
        XCTAssertTrue(P.pipBoyTelemetryVisible(
            isWide: true, keyboardVisible: false
        ))
        XCTAssertTrue(P.pipBoyTelemetryVisible(
            isWide: false, keyboardVisible: false
        ))
        XCTAssertFalse(P.pipBoyTelemetryVisible(
            isWide: true, keyboardVisible: true
        ))
        XCTAssertEqual(P.pipBoyTelemetryIdentifier,
                       "shell_pipboy_telemetry_bar")
        let menu = P.win95MenuBarTextPlan
        XCTAssertTrue(menu.flexibleWidth)
        XCTAssertEqual(menu.maxLines, 1)
        XCTAssertTrue(menu.truncatesTail)
        XCTAssertTrue(menu.yieldsToHeaderActions)
        XCTAssertEqual(menu.minWidth, 0)
    }

    func testPaneSystemImagesNonEmptyForAllTenPanes() {
        for pane in P.Pane.allCases {
            XCTAssertFalse(pane.systemImage.isEmpty, "Missing SF Symbol for \(pane.rawValue)")
        }
    }

    func testVoiceInputsMappingAndClamping() {
        let mapped = P.voiceInputs(
            sessionState: .connected,
            speakingCount: -3,
            microphoneMuted: false,
            listenOnly: false,
            moderatorMuted: false,
            pttEnabled: false,
            pttActive: true,
            activeCallLabel: "Parcel Voice"
        )
        XCTAssertEqual(mapped.state, .connected)
        XCTAssertEqual(mapped.speakingCount, 0)
        XCTAssertTrue(mapped.pttActive)
        XCTAssertEqual(P.voiceLabel(mapped), "Parcel Voice")
        XCTAssertEqual(P.voiceState(from: .failed), .failed)
        XCTAssertEqual(P.voiceState(from: .closing), .closing)
        XCTAssertEqual(P.voiceState(from: .connecting), .connecting)
        XCTAssertEqual(P.voiceState(from: .closed), .closed)
        XCTAssertEqual(P.voiceState(from: .idle), .idle)
    }

    func testMakeShellContextForwardsVoiceHeaderState() {
        let voiceInputs = P.VoiceInputs(state: .connected, speakingCount: 2)
        var shell = AppContentShellInputs(title: "Sandbox", subtitle: "Resident", balance: "L$ 500")
        shell.voiceHostPresent = true
        shell.collapseSecondaryHeaderActions = true
        shell.voiceInputs = voiceInputs

        let context = AppContentDispatcher.makeShellContext(
            shell: shell,
            selectedTab: .world,
            isWide: false,
            presenceStatus: .online
        )
        XCTAssertTrue(context.voiceHostPresent)
        XCTAssertTrue(context.collapseSecondaryHeaderActions)
        XCTAssertEqual(context.voiceInputs, voiceInputs)
    }
}

// MARK: - SidePaneOptInPolicy (mirror cycle 845)

final class SidePaneOptInPolicyTests: XCTestCase {
    func testCollapsedByDefaultAndToggle() {
        XCTAssertFalse(SidePaneOptInPolicy.defaultVisible)
        XCTAssertTrue(SidePaneOptInPolicy.toggled(false))
        XCTAssertFalse(SidePaneOptInPolicy.toggled(true))
    }

    func testCompactWidthHasNoRailOrPane() {
        XCTAssertFalse(SidePaneOptInPolicy.railShown(isRegularWidth: false))
        XCTAssertTrue(SidePaneOptInPolicy.railShown(isRegularWidth: true))
        XCTAssertFalse(SidePaneOptInPolicy.paneShown(
            visible: true, isRegularWidth: false
        ))
        XCTAssertTrue(SidePaneOptInPolicy.paneShown(
            visible: true, isRegularWidth: true
        ))
        XCTAssertFalse(SidePaneOptInPolicy.paneShown(
            visible: false, isRegularWidth: true
        ))
    }

    func testCyclingOnlyWhileVisible() {
        XCTAssertTrue(SidePaneOptInPolicy.paneCyclingAllowed(
            visible: true, isRegularWidth: true
        ))
        XCTAssertFalse(SidePaneOptInPolicy.paneCyclingAllowed(
            visible: false, isRegularWidth: true
        ))
        XCTAssertFalse(SidePaneOptInPolicy.paneCyclingAllowed(
            visible: true, isRegularWidth: false
        ))
    }

    func testToggleLabelAndChevron() {
        XCTAssertEqual(
            SidePaneOptInPolicy.toggleLabelKey(visible: false).rawValue,
            "shell.side_pane_show"
        )
        XCTAssertEqual(
            SidePaneOptInPolicy.toggleLabelKey(visible: true).rawValue,
            "shell.side_pane_hide"
        )
        XCTAssertEqual(
            SidePaneOptInPolicy.toggleSystemImage(visible: false),
            "chevron.backward"
        )
        XCTAssertEqual(
            SidePaneOptInPolicy.toggleSystemImage(visible: true),
            "chevron.forward"
        )
        XCTAssertEqual(SidePaneOptInPolicy.toggleRailWidth, 48)
        XCTAssertEqual(SidePaneOptInPolicy.toggleIdentifier,
                       "non_world_side_pane_toggle")
    }
}

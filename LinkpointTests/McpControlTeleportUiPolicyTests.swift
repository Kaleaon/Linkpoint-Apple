// McpControlTeleportUiPolicyTests.swift — STAGED cycle 447 (iOS).
// Depends on cycle-445 McpAccessScope/McpPermissionProfile/
// McpRelayProtocol. Apple proof pending (no Xcode).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class McpControlTeleportUiPolicyTests: XCTestCase {
    func testDisplayUrlPerScope() {
        XCTAssertEqual(McpControlCenterPolicy.primaryDisplayUrl(
            scope: .internetRelay, relayUrlStored: "", publicUrlStored: "",
            runningEndpointUrl: nil, runningPublicEndpointUrl: nil, port: 8765
        ),
        "wss://your-relay.example.com/mcp-relay")
        XCTAssertEqual(McpControlCenterPolicy.primaryDisplayUrl(
            scope: .remotePublic, relayUrlStored: "",
            publicUrlStored: "https://t.example.com/mcp",
            runningEndpointUrl: nil,
            runningPublicEndpointUrl: "https://live.example.com/mcp", port: 8765
        ),
        "https://live.example.com/mcp")
        XCTAssertEqual(McpControlCenterPolicy.primaryDisplayUrl(
            scope: .lan, relayUrlStored: "", publicUrlStored: "",
            runningEndpointUrl: nil, runningPublicEndpointUrl: nil, port: 8765
        ),
        "http://0.0.0.0:8765/mcp")
        XCTAssertEqual(McpControlCenterPolicy.primaryDisplayUrl(
            scope: .loopback, relayUrlStored: "", publicUrlStored: "",
            runningEndpointUrl: nil, runningPublicEndpointUrl: nil, port: 8765
        ),
        "http://127.0.0.1:8765/mcp")
    }

    func testScopePickerAndStatus() {
        XCTAssertEqual(McpControlCenterPolicy.scopeOrder.count, 4)
        XCTAssertEqual(McpControlCenterPolicy.scopeTag(.remotePublic),
                       "mcp_scope_remote_public")
        XCTAssertTrue(McpControlCenterPolicy
            .showsInternetSecurityBanner(.internetRelay))
        XCTAssertFalse(McpControlCenterPolicy
            .showsInternetSecurityBanner(.lan))
        XCTAssertEqual(McpControlCenterPolicy.statusSummary(
            .running(scope: .internetRelay), relayStatusText: "Connected"
        ),
        "Running · Internet WSS Relay (Connected)")
        XCTAssertEqual(McpControlCenterPolicy.statusSummary(
            .stopped, relayStatusText: ""
        ),
        "Stopped · Toggle on to control & test Linkpoint via MCP")
    }

    func testUrlFieldStates() {
        let blank = McpControlCenterPolicy.publicFieldState(input: "", port: 8765)
        XCTAssertFalse(blank.isError)
        XCTAssertEqual(blank.supportingText,
                       "Point your reverse proxy/tunnel at 127.0.0.1:8765")
        let relayBlank = McpControlCenterPolicy.relayFieldState(
            input: "", relayStatusText: "Off"
        )
        XCTAssertEqual(relayBlank.supportingText,
                       "Connects outbound via TLS WebSocket to bypass carrier CGNAT/NAT.")
    }

    func testTeleportAge() {
        let now: Int64 = 10_000_000_000
        XCTAssertEqual(TeleportHistoryDropdownPolicy
            .formatRecentTeleportAge(timestampMs: 0, nowMs: now), "")
        XCTAssertEqual(TeleportHistoryDropdownPolicy
            .formatRecentTeleportAge(timestampMs: now - 30_000, nowMs: now),
            "Just now")
        XCTAssertEqual(TeleportHistoryDropdownPolicy
            .formatRecentTeleportAge(timestampMs: now - 5 * 60_000, nowMs: now),
            "5m ago")
        XCTAssertEqual(TeleportHistoryDropdownPolicy
            .formatRecentTeleportAge(timestampMs: now - 3_600_000, nowMs: now),
            "1h ago")
        XCTAssertEqual(TeleportHistoryDropdownPolicy
            .formatRecentTeleportAge(
                timestampMs: now - 72 * 3_600_000, nowMs: now
            ), "3d ago")
    }

    func testHistoryFilterMerge() {
        let a = TeleportHistoryEntry(regionName: "Haven", regionHandle: 100,
                                     x: 128.9, y: 64.2, z: 22, timestampMs: 300)
        XCTAssertEqual(a.coordinatesLabel, "(128, 64, 22)")
        XCTAssertEqual(a.displayLabel, "Haven (128, 64, 22)")
        XCTAssertTrue(a.matchesQuery("haven/128"))
        let merged = TeleportHistoryFilter.mergeRecent(
            incoming: [a],
            existing: [TeleportHistoryEntry(
                regionName: "SameSpot", regionHandle: 100,
                x: 129.9, y: 64.2, z: 22, timestampMs: 200
            )]
        )
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(TeleportHistoryFilter.defaultMaxRecent, 32)
        XCTAssertEqual(TeleportHistoryFilter.filter([a], query: "haven 128").count, 1)
        XCTAssertEqual(TeleportHistoryFilter.filter([a], query: "haven 999").count, 0)
    }

    func testBannerPolicy() {
        XCTAssertFalse(TeleportBannerPolicy.shouldShowBanner(
            hasState: true, mode: .silentLocal, phase: .other
        ))
        XCTAssertTrue(TeleportBannerPolicy.shouldShowBanner(
            hasState: true, mode: .silentLocal, phase: .failed
        ))
        XCTAssertEqual(TeleportBannerPolicy.enterFadeDurationMs, 200)
        XCTAssertEqual(TeleportBannerPolicy.exitFadeDurationMs, 260)
        XCTAssertEqual(TeleportBannerPolicy.enterTransition(reducedMotion: true),
                       .none)
        XCTAssertEqual(TeleportBannerPolicy.progressAnimationMs(reducedMotion: false),
                       220)
    }

    func testRootNavAndSplit() {
        XCTAssertTrue(RootMcpNavPolicy.inOwnMcpCard(
            disconnected: true, startupOverlay: "MCP_AGENT",
            activeTab: nil, activeMore: nil
        ))
        XCTAssertFalse(RootMcpNavPolicy.showsApprovalOverlay(
            pendingCount: 2, inOwnMcpCard: true
        ))
        XCTAssertEqual(RootMcpNavPolicy.resolveTabRequest(
            "world", knownTabs: ["CHAT", "WORLD"]
        ), "WORLD")
        XCTAssertTrue(RootMcpNavPolicy.useSplitCockpit(
            isWorldTab: true, isZen: false, width: 840, enabled: true
        ))
        XCTAssertFalse(RootMcpNavPolicy.useSplitCockpit(
            isWorldTab: true, isZen: false, width: 839, enabled: true
        ))
        XCTAssertFalse(RootMcpNavPolicy.useSplitCockpit(
            isWorldTab: false, isZen: false, width: 1024, enabled: true
        ))
        XCTAssertFalse(RootMcpNavPolicy.useSplitCockpit(
            isWorldTab: true, isZen: true, width: 1024, enabled: true
        ))
        XCTAssertFalse(RootMcpNavPolicy.useSplitCockpit(
            isWorldTab: true, isZen: false, width: 1024, enabled: false
        ))

        XCTAssertTrue(RootMcpNavPolicy.showsSplitExpand(
            isWorldTab: true, isZen: false, width: 840, enabled: false
        ))
        XCTAssertFalse(RootMcpNavPolicy.showsSplitExpand(
            isWorldTab: true, isZen: false, width: 840, enabled: true
        ))
        XCTAssertFalse(RootMcpNavPolicy.showsSplitExpand(
            isWorldTab: true, isZen: false, width: 839, enabled: false
        ))
        XCTAssertFalse(RootMcpNavPolicy.showsSplitExpand(
            isWorldTab: true, isZen: true, width: 1024, enabled: false
        ))
        XCTAssertFalse(RootMcpNavPolicy.showsSplitExpand(
            isWorldTab: false, isZen: false, width: 1024, enabled: false
        ))

        // ba2bfc4f: floaters host stays mounted in Zen (no zen
        // input); only tab / pocket / split mode gate it.
        XCTAssertTrue(RootMcpNavPolicy.useDesktopFloaters(
            isWorldTab: true, pocketModeEnabled: false,
            isDesktopFloatersMode: true
        ))
        XCTAssertFalse(RootMcpNavPolicy.useDesktopFloaters(
            isWorldTab: false, pocketModeEnabled: false,
            isDesktopFloatersMode: true
        ))
        XCTAssertFalse(RootMcpNavPolicy.useDesktopFloaters(
            isWorldTab: true, pocketModeEnabled: true,
            isDesktopFloatersMode: true
        ))
        XCTAssertFalse(RootMcpNavPolicy.useDesktopFloaters(
            isWorldTab: true, pocketModeEnabled: false,
            isDesktopFloatersMode: false
        ))
        // More modal suppressed in Zen, restored on exit.
        XCTAssertTrue(RootMcpNavPolicy.shouldShowDesktopMoreModal(
            desktopMoreModalOpen: true, isZen: false
        ))
        XCTAssertFalse(RootMcpNavPolicy.shouldShowDesktopMoreModal(
            desktopMoreModalOpen: true, isZen: true
        ))
        XCTAssertFalse(RootMcpNavPolicy.shouldShowDesktopMoreModal(
            desktopMoreModalOpen: false, isZen: false
        ))
        XCTAssertFalse(RootMcpNavPolicy.shouldShowDesktopMoreModal(
            desktopMoreModalOpen: false, isZen: true
        ))
    }

    func testPrefsPolicy() {
        XCTAssertEqual(McpPrefsPolicy.parseAccessScope(
            saved: "INTERNET_RELAY", lanEnabled: false
        ), .internetRelay)
        XCTAssertEqual(McpPrefsPolicy.parseAccessScope(
            saved: nil, lanEnabled: true
        ), .lan)
        XCTAssertEqual(McpPrefsPolicy.parseAccessScope(
            saved: "BOGUS", lanEnabled: false
        ), .loopback)
        XCTAssertTrue(McpPrefsPolicy.lanFlag(for: .remotePublic))
        XCTAssertFalse(McpPrefsPolicy.lanFlag(for: .internetRelay))
        XCTAssertEqual(McpPrefsPolicy.storedUrl("  https://x.example.com  "),
                       "https://x.example.com")
    }

    func testCodecRoundTrip() {
        let e = TeleportHistoryEntry(regionName: "A|B", regionHandle: 100,
                                     x: 128, y: 64.5, z: 22, timestampMs: 5000)
        let encoded = RecentTeleportCodec.encode([e])
        XCTAssertEqual(encoded, "A\\pB|100|128.0|64.5|22.0|5000")
        XCTAssertEqual(RecentTeleportCodec.decode(encoded).first?.regionName, "A|B")
        XCTAssertTrue(RecentTeleportCodec.decode(nil).isEmpty)
        XCTAssertTrue(RecentTeleportCodec.decode("short|1").isEmpty)
    }

    func testAssetLabelsAndTap() {
        XCTAssertEqual(InventoryActionPolicy.assetTypeLabel(24), "Link")
        XCTAssertEqual(InventoryActionPolicy.assetTypeLabel(25), "Folder link")
        XCTAssertEqual(InventoryActionPolicy.assetTypeLabel(49), "Mesh")
        XCTAssertEqual(InventoryActionPolicy.assetTypeLabel(56), "Settings")
        XCTAssertEqual(InventoryActionPolicy.assetTypeLabel(57), "Material")
        let notecardId = UUID()
        let noteLinkId = UUID()
        let texLinkId = UUID()
        let missingId = UUID()
        let notecard = WearableResolutionPolicy.Item(id: notecardId, assetType: 7)
        let noteLink = WearableResolutionPolicy.Item(
            id: noteLinkId, assetType: 24, invType: 7, assetId: notecardId
        )
        let texLink = WearableResolutionPolicy.Item(
            id: texLinkId, assetType: 24, invType: 0, assetId: missingId
        )
        let items = [notecard, noteLink, texLink]
        XCTAssertEqual(InventoryActionPolicy.assetTypeLabel(
            items: items, item: noteLink
        ), "Notecard link")
        XCTAssertEqual(InventoryActionPolicy.primaryTapDecision(
            items: items, item: noteLink
        ), .openNotecardReader)
        XCTAssertEqual(InventoryActionPolicy.primaryTapDecision(
            items: items, item: texLink
        ), .openActionSheet)
    }

    func testNavTouches() {
        XCTAssertEqual(McpNavTouchPolicy.backTarget(overlay: "MCP_AGENT"), "NONE")
        XCTAssertEqual(McpNavTouchPolicy.resolveOverlayRequest("mcp_agent"),
                       "MCP_AGENT")
        XCTAssertEqual(McpNavTouchPolicy.outfitSummary(
            wearableCount: 3, bomCount: 1, hiddenClassicSlots: 2
        ),
        "3 wearables (1 BoM layers) · 2 classic slot(s) BoM-active")
        XCTAssertEqual(McpNavTouchPolicy.breadcrumbTakeCount(
            limit: 30, maxBreadcrumbs: 100, available: 50
        ), 30)
    }

    func testMcpControlCenterLocalizedLabelsAndDegradation() {
        let german: [String: String] = [
            L10n.Shell.Mcp.controlCenterAppliedPreset.rawValue:
                "Voreinstellung angewendet: %1$@",
            L10n.Shell.Mcp.controlCenterStatusFailed.rawValue:
                "Fehlgeschlagen: %1$@",
            L10n.Shell.Mcp.controlCenterStatusRunning.rawValue:
                "Läuft · %1$@",
            L10n.Shell.Mcp.controlCenterStatusRunningRelay.rawValue:
                "Läuft · %1$@ (%2$@)",
            L10n.Shell.Mcp.controlCenterStatusStarting.rawValue:
                "MCP-Server wird gestartet...",
            L10n.Shell.Mcp.controlCenterStatusStopped.rawValue:
                "Gestoppt · Einschalten",
        ]
        let labels = McpControlCenterLabels.resolve {
            german[$0.rawValue] ?? $0.rawValue
        }
        XCTAssertEqual(
            McpControlCenterPolicy.statusSummary(
                .running(scope: .internetRelay),
                relayStatusText: "Verbunden",
                labels: labels
            ),
            "Läuft · Internet WSS Relay (Verbunden)"
        )
        XCTAssertEqual(
            McpControlCenterPolicy.statusSummary(
                .starting, relayStatusText: "", labels: labels
            ),
            "MCP-Server wird gestartet..."
        )
        XCTAssertEqual(
            McpControlCenterPolicy.statusSummary(
                .failed(message: "boom"),
                relayStatusText: "",
                labels: labels
            ),
            "Fehlgeschlagen: boom"
        )
        XCTAssertEqual(
            labels.appliedPresetNotice(profileLabel: "%1$@"),
            "Voreinstellung angewendet: %1$@"
        )
        // Blank, raw-key, placeholder-less, and stray-%
        // templates degrade per field to English.
        let degraded = McpControlCenterLabels.resolve { key in
            switch key {
            case L10n.Shell.Mcp.controlCenterStatusRunning:
                return "Running without placeholder"
            case L10n.Shell.Mcp.controlCenterStatusStarting:
                return "  "
            case L10n.Shell.Mcp.controlCenterStatusStopped:
                return "Stopped 100%"
            default:
                return key.rawValue
            }
        }
        XCTAssertEqual(degraded, .english)
        XCTAssertEqual(
            McpControlCenterPolicy.statusSummary(
                .stopped, relayStatusText: "", labels: degraded
            ),
            "Stopped · Toggle on to control & test "
                + "Linkpoint via MCP"
        )
        let profile = McpControlCenterPolicy.profileOrder[0]
        XCTAssertTrue(
            McpControlCenterPolicy.profileAppliedNotice(profile)
                .hasPrefix("Applied preset: ")
        )
    }

    func testMcpHudLocalizedLabelsAndDegradation() {
        let german: [String: String] = [
            L10n.Shell.Mcp.hudAnnounceApprovalRequest.rawValue:
                "Agentenanfrage: %1$@ will %2$@ (%3$@) ausführen. "
                + "Läuft in %4$lld Sekunden ab.",
            L10n.Shell.Mcp.hudAnnounceExpiryWarning.rawValue:
                "%1$lld Sekunden übrig für %2$@.",
            L10n.Shell.Mcp.hudAnnouncePendingMany.rawValue:
                "%1$lld ausstehende MCP-Freigaben.",
            L10n.Shell.Mcp.hudChipHalted.rawValue:
                "MCP angehalten",
            L10n.Shell.Mcp.hudChipKill.rawValue: "MCP stoppen",
            L10n.Shell.Mcp.hudChipKillCount.rawValue:
                "MCP stoppen (%1$lld)",
            L10n.Shell.Mcp.hudChipKillDescription.rawValue:
                "MCP-Notaus-Schalter",
        ]
        let labels = McpHudLabels.resolve {
            german[$0.rawValue] ?? $0.rawValue
        }
        XCTAssertEqual(
            labels.approvalRequest(
                clientName: "%2$@",
                toolTitle: "teleport",
                categoryLabel: "World",
                remainingSeconds: -5
            ),
            "Agentenanfrage: %2$@ will teleport (World) "
                + "ausführen. Läuft in 0 Sekunden ab."
        )
        XCTAssertEqual(
            labels.expiryWarning(
                toolTitle: "teleport", remainingSeconds: 0
            ),
            "1 Sekunden übrig für teleport."
        )
        XCTAssertEqual(
            labels.pendingCountStatus(0),
            "No pending MCP approvals."
        )
        XCTAssertEqual(
            labels.pendingCountStatus(1),
            "1 pending MCP approval."
        )
        XCTAssertEqual(
            labels.pendingCountStatus(3),
            "3 ausstehende MCP-Freigaben."
        )
        XCTAssertEqual(
            labels.chipLabel(
                killSwitchEngaged: false, pendingCount: 2
            ),
            "MCP stoppen (2)"
        )
        XCTAssertEqual(
            labels.chipLabel(
                killSwitchEngaged: true, pendingCount: 2
            ),
            "MCP angehalten"
        )
        XCTAssertEqual(
            labels.chipDescription(killSwitchEngaged: false),
            "MCP-Notaus-Schalter"
        )
        // Blank, raw-key, placeholder-less, and stray-%
        // templates degrade per field to English.
        let degraded = McpHudLabels.resolve { key in
            switch key {
            case L10n.Shell.Mcp.hudAnnouncePendingMany:
                return "Many pending"
            case L10n.Shell.Mcp.hudChipKill:
                return "  "
            case L10n.Shell.Mcp.hudChipHalted:
                return "Halted 100%"
            default:
                return key.rawValue
            }
        }
        XCTAssertEqual(degraded, .english)
    }
}

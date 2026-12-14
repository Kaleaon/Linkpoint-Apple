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

    func testLinkResolution() {
        let notecard = InventoryLinkItem(id: "n1", assetType: 7)
        let noteLink = InventoryLinkItem(id: "l1", assetType: 24, invType: 7,
                                         assetId: "n1")
        let clothLink = InventoryLinkItem(id: "l2", assetType: 24, invType: 18,
                                          assetId: "missing", flags: 14)
        let items = [notecard, noteLink, clothLink]
        XCTAssertEqual(InventoryLinkResolution.resolveItem(items, noteLink).id, "n1")
        XCTAssertEqual(InventoryLinkResolution.linkTargetId(items, clothLink),
                       "missing")
        XCTAssertEqual(InventoryLinkResolution.effectiveAssetType(items, clothLink), 5)
        XCTAssertEqual(InventoryLinkResolution.resolveWearableCode(items, clothLink), 14)
    }

    func testAssetLabelsAndTap() {
        XCTAssertEqual(InventoryActionPolicy.assetTypeLabel(24), "Link")
        XCTAssertEqual(InventoryActionPolicy.assetTypeLabel(25), "Folder link")
        XCTAssertEqual(InventoryActionPolicy.assetTypeLabel(49), "Mesh")
        XCTAssertEqual(InventoryActionPolicy.assetTypeLabel(56), "Settings")
        XCTAssertEqual(InventoryActionPolicy.assetTypeLabel(57), "Material")
        let notecard = InventoryLinkItem(id: "n1", assetType: 7)
        let noteLink = InventoryLinkItem(id: "l1", assetType: 24, invType: 7,
                                         assetId: "n1")
        let texLink = InventoryLinkItem(id: "l3", assetType: 24, invType: 0,
                                        assetId: "missing")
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
}

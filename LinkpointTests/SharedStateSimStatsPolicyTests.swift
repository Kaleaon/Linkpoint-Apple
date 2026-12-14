// Mirror cycle 567 — XCTest mirror of Android PR #540
// (merge 7cbeceea) remainder: shared state kit, SimStats
// telemetry, Transactions logic, LocalGrid account/OAR
// plans, CACHE/NOTICES/PROFILE routes, translated to the
// iOS policy. Not executed here: no Xcode on this VM —
// UNVERIFIED-ON-APPLE, Appetize owed (G-567-2).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SharedStateSimStatsPolicyTests: XCTestCase {
    private typealias Policy = SharedStateSimStatsPolicy

    // MARK: State kit

    func testStateBlockKindsSymbolsAndAnnouncements() {
        XCTAssertEqual(StateBlockKind.allCases.count, 5)
        XCTAssertEqual(StateBlockKind.empty.symbolName, "tray")
        XCTAssertEqual(
            StateBlockKind.offline.symbolName, "cloud.slash"
        )
        XCTAssertTrue(StateBlockKind.error.announcesAssertively)
        XCTAssertFalse(StateBlockKind.empty.announcesAssertively)
        XCTAssertFalse(
            StateBlockKind.loading.announcesAssertively
        )
        XCTAssertEqual(
            StateBlockKind.error.accessibilityIdentifier,
            "linkpoint_state_block_error"
        )
    }

    func testClampProgressRejectsNonFinite() {
        XCTAssertNil(Policy.clampProgress(nil))
        XCTAssertNil(Policy.clampProgress(.nan))
        XCTAssertNil(Policy.clampProgress(.infinity))
        XCTAssertEqual(Policy.clampProgress(-0.5), 0)
        XCTAssertEqual(Policy.clampProgress(1.5), 1)
        XCTAssertEqual(Policy.clampProgress(0.25), 0.25)
    }

    func testStateBlockPlanValidationAndIosParameters() {
        let blank = Policy.stateBlockPlan(
            kind: .empty, title: nil, message: "  ",
            progress: nil, diagnosticLog: nil,
            primaryActionLabel: nil, hasPrimaryHandler: false,
            secondaryActionLabel: nil, hasSecondaryHandler: false,
            reduceMotion: false, sceneActive: true
        )
        XCTAssertEqual(blank, .failure(.blankMessage))

        let orphan = Policy.stateBlockPlan(
            kind: .error, title: nil, message: "Failed",
            progress: nil, diagnosticLog: nil,
            primaryActionLabel: "Retry", hasPrimaryHandler: false,
            secondaryActionLabel: nil, hasSecondaryHandler: false,
            reduceMotion: false, sceneActive: true
        )
        XCTAssertEqual(
            orphan, .failure(.actionLabelWithoutHandler)
        )

        let ok = Policy.stateBlockPlan(
            kind: .loading, title: " Loading ", message: "Wait",
            progress: .nan, diagnosticLog: " log ",
            primaryActionLabel: nil, hasPrimaryHandler: false,
            secondaryActionLabel: nil, hasSecondaryHandler: false,
            reduceMotion: true, sceneActive: true
        )
        guard case .success(let plan) = ok else {
            return XCTFail("expected success")
        }
        XCTAssertNil(plan.progress)
        XCTAssertTrue(plan.showsIndeterminateLoader)
        XCTAssertFalse(plan.shimmerEnabled)
        XCTAssertEqual(plan.minimumCtaHeightPt, 44)
        XCTAssertEqual(plan.maximumContentWidthPt, 520)
        XCTAssertEqual(plan.title, "Loading")
        XCTAssertEqual(plan.diagnosticLog, "log")
    }

    func testSkeletonTreeIndentCycles() {
        XCTAssertEqual(Policy.skeletonTreeIndentPt(rowIndex: 0), 0)
        XCTAssertEqual(Policy.skeletonTreeIndentPt(rowIndex: 1), 16)
        XCTAssertEqual(Policy.skeletonTreeIndentPt(rowIndex: 2), 32)
        XCTAssertEqual(Policy.skeletonTreeIndentPt(rowIndex: 3), 0)
        XCTAssertEqual(SkeletonKind.allCases.count, 3)
    }

    // MARK: SimStats

    func testDecodeSimStatsDropsNonFiniteAndTruncates() {
        XCTAssertNil(Policy.decodeSimStats(
            regionWords: [1, 2, 3], statBlocks: [],
            declaredStatCount: 0
        ))
        let packet = Policy.decodeSimStats(
            regionWords: [256, 512, 7, 15000],
            statBlocks: [
                (id: 1, value: 44.5),
                (id: 0, value: .nan),
                (id: 13, value: 12),
                (id: 1, value: 45),
            ],
            declaredStatCount: 4
        )
        XCTAssertEqual(packet?.regionX, 256)
        XCTAssertEqual(packet?.objectCapacity, 15000)
        XCTAssertEqual(packet?.stats[1], 45)
        XCTAssertNil(packet?.stats[0])
        XCTAssertEqual(packet?.stats[13], 12)
        XCTAssertEqual(Policy.simStatsMessageLowId, 140)
    }

    func testWindowedPacketLossNotLifetime() {
        let prev = Policy.CircuitCounters(
            sent: 10_000, resent: 500, lost: 0
        )
        let current = Policy.CircuitCounters(
            sent: 10_100, resent: 501, lost: 1
        )
        // Window: 2/100 = 2%, not the lifetime ~5%.
        XCTAssertEqual(
            Policy.windowedPacketLossRatio(
                previous: prev, current: current
            ),
            0.02
        )
        XCTAssertNil(Policy.windowedPacketLossRatio(
            previous: nil, current: current
        ))
        XCTAssertNil(Policy.windowedPacketLossRatio(
            previous: current, current: current
        ))
        XCTAssertNil(Policy.windowedPacketLossRatio(
            previous: current,
            current: Policy.CircuitCounters(
                sent: 5, resent: 0, lost: 0
            )
        ))
    }

    private func packet(
        regionX: UInt32 = 256, regionY: UInt32 = 512,
        stats: [Int: Double]
    ) -> Policy.SimStatsPacket {
        Policy.SimStatsPacket(
            regionX: regionX, regionY: regionY,
            regionFlags: 0, objectCapacity: 15000, stats: stats
        )
    }

    func testReduceTelemetryThrottleRegionAndSceneGates() {
        let stats: [Int: Double] = [1: 44, 0: 0.98]
        let wrong = Policy.reduceTelemetry(
            packet: packet(regionX: 999, stats: stats),
            currentRegionX: 256, currentRegionY: 512,
            previous: nil, lastEmitAtMs: 0, nowMs: 10_000,
            pingRttMs: 40, packetLossRatio: 0.01,
            sceneActive: true
        )
        XCTAssertEqual(wrong, .failure(.wrongRegion))

        let background = Policy.reduceTelemetry(
            packet: packet(stats: stats),
            currentRegionX: 256, currentRegionY: 512,
            previous: nil, lastEmitAtMs: 0, nowMs: 10_000,
            pingRttMs: 40, packetLossRatio: 0.01,
            sceneActive: false
        )
        XCTAssertEqual(background, .failure(.sceneNotActive))

        let throttled = Policy.reduceTelemetry(
            packet: packet(stats: stats),
            currentRegionX: 256, currentRegionY: 512,
            previous: nil, lastEmitAtMs: 9_500, nowMs: 10_000,
            pingRttMs: 40, packetLossRatio: 0.01,
            sceneActive: true
        )
        XCTAssertEqual(throttled, .failure(.throttled))

        let regressed = Policy.reduceTelemetry(
            packet: packet(stats: stats),
            currentRegionX: 256, currentRegionY: 512,
            previous: nil, lastEmitAtMs: 11_000, nowMs: 10_000,
            pingRttMs: 40, packetLossRatio: 0.01,
            sceneActive: true
        )
        XCTAssertEqual(regressed, .failure(.clockRegression))
    }

    func testReduceTelemetrySanitisesAndFreshness() {
        let result = Policy.reduceTelemetry(
            packet: packet(stats: [
                1: -5, 0: 1.7, 2: .infinity, 13: -3, 15: 42.9,
            ]),
            currentRegionX: 256, currentRegionY: 512,
            previous: nil, lastEmitAtMs: 0, nowMs: 10_000,
            pingRttMs: -1, packetLossRatio: .nan,
            sceneActive: true
        )
        guard case .success(let snap) = result else {
            return XCTFail("expected success")
        }
        XCTAssertEqual(snap.simFps, 0)
        XCTAssertEqual(snap.timeDilation, 1)
        XCTAssertNil(snap.physicsFps)
        XCTAssertEqual(snap.activeAgents, 0)
        XCTAssertEqual(snap.activeScripts, 42)
        XCTAssertNil(snap.pingRttMs)
        XCTAssertNil(snap.packetLossRatio)
        XCTAssertTrue(snap.isLive(nowMs: 15_000))
        XCTAssertFalse(snap.isLive(nowMs: 15_001))
        XCTAssertTrue(
            snap.formatSnapshot(regionName: "Home", nowMs: 99_000)
                .hasSuffix("| Stale")
        )
        XCTAssertFalse(
            snap.formatSnapshot(regionName: "Home", nowMs: 11_000)
                .contains("Stale")
        )
    }

    func testStaleFieldsAreNotCarriedForward() {
        let old = Policy.SimTelemetrySnapshot(
            simFps: 44, timeDilation: 0.9, physicsFps: 40,
            pingRttMs: 30, packetLossRatio: 0,
            activeAgents: 5, activeScripts: 9,
            updatedAtMs: 1_000
        )
        let result = Policy.reduceTelemetry(
            packet: packet(stats: [1: 45]),
            currentRegionX: 256, currentRegionY: 512,
            previous: old, lastEmitAtMs: 1_000, nowMs: 60_000,
            pingRttMs: nil, packetLossRatio: nil,
            sceneActive: true
        )
        guard case .success(let snap) = result else {
            return XCTFail("expected success")
        }
        XCTAssertEqual(snap.simFps, 45)
        XCTAssertNil(snap.timeDilation)
        XCTAssertNil(snap.pingRttMs)
        XCTAssertNil(snap.activeAgents)
    }

    func testFormatSnapshotUnknownsAreEmDash() {
        let snap = Policy.SimTelemetrySnapshot(
            simFps: nil, timeDilation: nil, physicsFps: nil,
            pingRttMs: nil, packetLossRatio: nil,
            activeAgents: nil, activeScripts: nil,
            updatedAtMs: 0
        )
        XCTAssertEqual(
            snap.formatSnapshot(regionName: nil, nowMs: 1_000),
            "Region: — | Sim FPS: — | Time Dilation: —"
                + " | Ping RTT: — | Packet Loss: —"
        )
        XCTAssertEqual(Policy.telemetryTileTitles.count, 4)
    }

    // MARK: Transactions

    private func notice(
        direction: Policy.TransactionDirection,
        status: Policy.TransactionStatus = .completed,
        amount: Int64, target: String = "Alice Resident"
    ) -> Policy.TransactionNotice {
        Policy.TransactionNotice(
            id: UUID(
                uuidString: "AAAAAAAA-0000-0000-0000-000000000001"
            )!,
            direction: direction, status: status,
            amount: amount, targetName: target, ownerName: nil,
            description: "Tip", simulatorMessage: "",
            timestampMs: 0, balanceAfter: 1_250
        )
    }

    func testTransactionsTabsSearchAndTotals() {
        let notices = [
            notice(direction: .incoming, amount: 500),
            notice(direction: .outgoing, amount: 200,
                   target: "Bob Resident"),
            notice(direction: .outgoing, status: .failed,
                   amount: 999),
            notice(direction: .system, amount: 50),
        ]
        XCTAssertEqual(
            Policy.filterTransactions(
                notices, tab: .payments, query: ""
            ).count, 2
        )
        XCTAssertEqual(
            Policy.filterTransactions(
                notices, tab: .receipts, query: ""
            ).count, 1
        )
        XCTAssertEqual(
            Policy.filterTransactions(
                notices, tab: .all, query: "bob"
            ).count, 1
        )
        let totals = Policy.computeTotals(notices)
        XCTAssertEqual(totals.inflow, 500)
        XCTAssertEqual(totals.outflow, 200)
        XCTAssertEqual(
            Policy.lindexBuyUrl,
            "https://secondlife.com/my/lindex/buy.php"
        )
        XCTAssertFalse(
            Policy.transactionsActionsEnabled(connected: false)
                .send
        )
        XCTAssertTrue(
            Policy.transactionsActionsEnabled(connected: true)
                .buyExternalHandoff
        )
    }

    func testReceiptFormat() {
        let text = Policy.formatReceiptText(
            notice(direction: .outgoing, amount: 200),
            timestampText: "2026-12-14 04:00:00"
        )
        XCTAssertTrue(text.contains("Amount: -L$ 200"))
        XCTAssertTrue(text.contains("Balance After: L$ 1250"))
        XCTAssertTrue(text.contains("Details: Tip"))
        let system = Policy.formatReceiptText(
            notice(direction: .system, amount: 0),
            timestampText: "t"
        )
        XCTAssertTrue(system.contains("Amount: L$ —"))
    }

    // MARK: Local grid accounts

    func testLocalAccountParseNeverExposesHash() {
        let id = "11111111-2222-3333-4444-555555555555"
        let root = "22222222-3333-4444-5555-666666666666"
        let legacy = Policy.parseLocalAccountLine(
            "\(id)|\(root)|Alice|Resident"
        )
        XCTAssertEqual(legacy?.fullName, "Alice Resident")
        XCTAssertEqual(legacy?.hasCustomPassword, false)
        let extended = Policy.parseLocalAccountLine(
            "\(id)|\(root)|Alice|Resident|$1$deadbeef"
        )
        XCTAssertEqual(extended?.hasCustomPassword, true)
        XCTAssertNil(Policy.parseLocalAccountLine("garbage"))
        XCTAssertNil(Policy.parseLocalAccountLine(
            "not-a-uuid|\(root)|Alice|Resident"
        ))
    }

    func testMalformedAccountLinesAreQuarantinedNotDeleted() {
        let id = "11111111-2222-3333-4444-555555555555"
        let root = "22222222-3333-4444-5555-666666666666"
        let plan = Policy.planLocalAccountFile(lines: [
            "\(id)|\(root)|Zed|Resident",
            "broken line kept verbatim",
            "",
            "\(id)|\(root)|Alice|Resident|hash",
        ])
        XCTAssertEqual(plan.accounts.map(\.firstName),
                       ["Alice", "Zed"])
        XCTAssertEqual(plan.quarantinedLines,
                       ["broken line kept verbatim"])
    }

    func testLocalAccountCreateAndResetValidation() {
        let created = Policy.validateCreateLocalAccount(
            firstName: " Al ice ", lastName: "",
            existingKeys: []
        )
        guard case .success(let value) = created else {
            return XCTFail("expected success")
        }
        XCTAssertEqual(value.first, "Alice")
        XCTAssertEqual(value.last, "Visitor")
        XCTAssertEqual(value.key, "alice visitor")
        let duplicate = Policy.validateCreateLocalAccount(
            firstName: "Alice", lastName: "Visitor",
            existingKeys: ["alice visitor"]
        )
        if case .failure(let rejection) = duplicate {
            XCTAssertEqual(rejection, .alreadyExists)
        } else {
            XCTFail("expected alreadyExists failure")
        }
        XCTAssertEqual(
            Policy.validateResetLocalPassword(
                firstName: "Alice", lastName: "Visitor",
                newPassword: "  ",
                existingKeys: ["alice visitor"]
            ),
            .failure(.blankPassword)
        )
        XCTAssertEqual(
            Policy.validateResetLocalPassword(
                firstName: "Nobody", lastName: "Here",
                newPassword: "secret",
                existingKeys: ["alice visitor"]
            ),
            .failure(.notFound)
        )
    }

    // MARK: OAR

    func testXmlEntityRoundTrip() {
        let name = "Tom & Jerry <3 \"quoted\" 'apos'"
        XCTAssertEqual(
            Policy.decodeXmlEntities(Policy.escapeXml(name)), name
        )
        XCTAssertEqual(
            Policy.decodeXmlEntities("A &#65; &#x42; &unknown;"),
            "A A B &unknown;"
        )
        XCTAssertEqual(
            Policy.decodeXmlEntities("plain & simple"),
            "plain & simple"
        )
    }

    func testOarExportEntriesAndEntryGate() {
        let prim = Policy.LocalScenePrim(
            localId: 100, name: "My Prim!", x: 128, y: 128,
            z: 21, scaleX: 1, scaleY: 1, scaleZ: 1
        )
        let entries = Policy.oarExportEntries(
            regionName: "Home Region", prims: [prim],
            primUuids: [UUID(
                uuidString: "AAAAAAAA-0000-0000-0000-000000000001"
            )!]
        )
        XCTAssertEqual(entries[0], "archive.xml")
        XCTAssertEqual(entries[1], "settings/Home_Region.xml")
        XCTAssertTrue(entries[2].hasPrefix("objects/My_Prim__1_"))
        XCTAssertEqual(
            Policy.validateOarEntry(
                name: "../evil.xml", declaredSize: 10
            ),
            .pathTraversal
        )
        XCTAssertEqual(
            Policy.validateOarEntry(
                name: "/etc/passwd", declaredSize: 10
            ),
            .absolutePath
        )
        XCTAssertEqual(
            Policy.validateOarEntry(
                name: "objects/a.xml",
                declaredSize: Policy.oarMaxEntryBytes + 1
            ),
            .entryTooLarge
        )
    }

    func testSanitizeImportedPrimClampsAndDecodes() {
        let prim = Policy.sanitizeImportedPrim(
            localId: 100, rawName: "Tom &amp; Jerry",
            x: 999, y: .nan, z: nil,
            scaleX: 0, scaleY: 100, scaleZ: .infinity
        )
        XCTAssertEqual(prim.name, "Tom & Jerry")
        XCTAssertEqual(prim.x, 256)
        XCTAssertEqual(prim.y, 128)
        XCTAssertEqual(prim.z, Policy.oarTerrainHeight + 1)
        XCTAssertEqual(prim.scaleX, 0.05)
        XCTAssertEqual(prim.scaleY, 64)
        XCTAssertEqual(prim.scaleZ, 1)
    }

    // MARK: Routes

    func testParityRoutesAndTabs() {
        XCTAssertEqual(
            Policy.resolveMoreSubViewKey(
                activeMoreSubscreen: "CACHE"
            ), "SCREEN_CACHE"
        )
        XCTAssertEqual(
            Policy.resolveMoreSubViewKey(
                activeMoreSubscreen: "NOTICES"
            ), "SCREEN_NOTICES"
        )
        XCTAssertEqual(
            Policy.resolveMoreSubViewKey(
                activeMoreSubscreen: "PROFILE"
            ), "SCREEN_PROFILE"
        )
        XCTAssertNil(Policy.resolveMoreSubViewKey(
            activeMoreSubscreen: "NOPE"
        ))
        XCTAssertNil(Policy.resolveMoreSubViewKey(
            activeMoreSubscreen: nil
        ))
        XCTAssertEqual(Policy.OfflineGridTab.allCases.count, 4)
        XCTAssertEqual(Policy.NoticesTab.allCases.count, 2)
        XCTAssertTrue(Policy.cacheClearRequiresConfirmation(
            bucketCount: 3, clearAll: true
        ))
        XCTAssertFalse(Policy.cacheClearRequiresConfirmation(
            bucketCount: 3, clearAll: false
        ))
        XCTAssertTrue(Policy.parityScreensSingleWindow)
        XCTAssertEqual(Policy.parityScreenRowHeightPt, 44)
    }

    // MARK: NOTICES / PROFILE content (cycle 577)

    func testProfileAndNoticesTabResolution() {
        XCTAssertEqual(
            Policy.resolveProfileTab(stored: nil),
            Policy.TabResolution(
                tab: Policy.ProfileTab.secondLife,
                recognised: true
            )
        )
        XCTAssertEqual(
            Policy.resolveProfileTab(stored: "picks").tab,
            .picks
        )
        let staleProfile = Policy.resolveProfileTab(
            stored: "1st_life"
        )
        XCTAssertEqual(staleProfile.tab, .secondLife)
        XCTAssertFalse(staleProfile.recognised)
        XCTAssertEqual(
            Policy.ProfileTab.secondLife.rawValue, "2nd_life"
        )
        XCTAssertEqual(
            Policy.ProfileTab.picks.accessibilityIdentifier,
            "profile_tab_picks"
        )
        XCTAssertEqual(
            Policy.resolveNoticesTab(stored: nil).tab, .im
        )
        XCTAssertEqual(
            Policy.resolveNoticesTab(stored: "system").tab,
            .system
        )
        let staleNotices = Policy.resolveNoticesTab(
            stored: "group"
        )
        XCTAssertEqual(staleNotices.tab, .im)
        XCTAssertFalse(staleNotices.recognised)
        XCTAssertEqual(
            Policy.noticesTabIdentifier(.system),
            "notices_tab_system"
        )
        XCTAssertEqual(Policy.parityPanelMaxWidthPt, 760)
    }

    func testMoreRoutePlacementAndCacheReuse() {
        XCTAssertEqual(
            Policy.moreRoutePlacement(routeKey: "PROFILE"),
            .avatarCreation
        )
        XCTAssertEqual(
            Policy.moreRoutePlacement(routeKey: "NOTICES"),
            .worldSocial
        )
        XCTAssertEqual(
            Policy.moreRoutePlacement(routeKey: "CACHE"),
            .viewerSystem
        )
        XCTAssertNil(
            Policy.moreRoutePlacement(routeKey: "SETTINGS")
        )
        XCTAssertTrue(Policy.cacheScreenReusesStorageSettings)
        XCTAssertEqual(Policy.cacheScreenIdentifier,
                       "cache_screen")
    }

    func testNoticesKindPartitionAndEmptyState() {
        XCTAssertEqual(
            Policy.noticesKinds(for: .im),
            [.offer, .webLink]
        )
        XCTAssertEqual(
            Policy.noticesKinds(for: .system),
            [.simulatorAlert, .scriptDialog,
             .scriptPermission]
        )
        let records = [
            NotificationRecord(
                id: "1", category: .actionable, kind: .offer,
                title: "Offer", timestampMs: 1
            ),
            NotificationRecord(
                id: "2", category: .alerts,
                kind: .simulatorAlert, title: "",
                subtitle: "Sim", timestampMs: 2,
                status: .read
            ),
            NotificationRecord(
                id: "3", category: .links, kind: .webLink,
                title: "Link", timestampMs: 3,
                status: .read
            ),
        ]
        XCTAssertEqual(
            Policy.filterNotices(records, tab: .im)
                .map(\.id), ["1", "3"]
        )
        XCTAssertEqual(
            Policy.filterNotices(records, tab: .system)
                .map(\.id), ["2"]
        )
        XCTAssertTrue(Policy.groupNoticesVisible(
            tab: .system
        ))
        XCTAssertFalse(Policy.groupNoticesVisible(tab: .im))
        XCTAssertTrue(Policy.noticesShowsEmptyState(
            tab: .im, filteredCount: 0, groupNoticeCount: 5
        ))
        XCTAssertFalse(Policy.noticesShowsEmptyState(
            tab: .system, filteredCount: 0,
            groupNoticeCount: 5
        ))
        XCTAssertTrue(Policy.noticesShowsEmptyState(
            tab: .system, filteredCount: 0,
            groupNoticeCount: 0
        ))
        XCTAssertFalse(Policy.noticesShowsEmptyState(
            tab: .im, filteredCount: 1, groupNoticeCount: 0
        ))
        XCTAssertEqual(
            Policy.noticesEmptyMessageKey(tab: .system),
            "notices_empty_system"
        )
        XCTAssertTrue(
            Policy.noticesMarkAllReadVisible(records)
        )
        XCTAssertFalse(Policy.noticesMarkAllReadVisible(
            Array(records.dropFirst())
        ))
        let row = Policy.noticeRowDisplay(records[1])
        XCTAssertEqual(row.title, "—")
        XCTAssertEqual(row.subtitle, "Sim")
        XCTAssertNil(row.body)
        XCTAssertFalse(row.emphasised)
        XCTAssertTrue(
            Policy.noticeRowDisplay(records[0]).emphasised
        )
    }

    func testGroupNoticeDisplayFallbacks() {
        let notice = Policy.GroupNoticeSummary(
            id: "g1", subject: "  ", groupName: "Builders",
            senderName: "", body: " Meet at noon "
        )
        XCTAssertEqual(notice.displaySubject, "Builders")
        XCTAssertEqual(notice.displayMeta, "Builders · —")
        XCTAssertEqual(notice.displayBody, "Meet at noon")
        let bare = Policy.GroupNoticeSummary(
            id: "g2", subject: "", groupName: "",
            senderName: "Ada", body: ""
        )
        XCTAssertEqual(bare.displaySubject, "—")
        XCTAssertEqual(bare.displayMeta, "— · Ada")
        XCTAssertNil(bare.displayBody)
    }

    func testProfileContentAndDisplayPlans() {
        XCTAssertEqual(
            Policy.profileFetchPlan(hasSelfId: true),
            Policy.ProfileFetchPlan(
                requestProfile: true, requestPicks: true
            )
        )
        XCTAssertEqual(
            Policy.profileFetchPlan(hasSelfId: false),
            Policy.ProfileFetchPlan(
                requestProfile: false, requestPicks: false
            )
        )
        XCTAssertEqual(
            Policy.profileContentPlan(
                tab: .picks, isLoading: true, pickCount: 3
            ),
            .loadingSkeleton
        )
        XCTAssertEqual(
            Policy.profileContentPlan(
                tab: .secondLife, isLoading: true,
                pickCount: 0
            ), .loadingSkeleton
        )
        XCTAssertEqual(
            Policy.profileContentPlan(
                tab: .picks, isLoading: false, pickCount: 0
            ),
            .picksEmpty
        )
        XCTAssertEqual(
            Policy.profileContentPlan(
                tab: .picks, isLoading: false, pickCount: 2
            ),
            .picksList
        )
        XCTAssertEqual(
            Policy.profileContentPlan(
                tab: .secondLife, isLoading: false,
                pickCount: 0
            ), .secondLifeDetail
        )
        let display = Policy.profileDisplay(
            bornOn: " 2006-01-01 ", about: nil,
            profileUrl: "https://example.com/me"
        )
        XCTAssertEqual(display.bornOn, "2006-01-01")
        XCTAssertEqual(display.about, "—")
        XCTAssertTrue(display.profileUrlIsOpenable)
        let hostile = Policy.profileDisplay(
            bornOn: nil, about: "Hi",
            profileUrl: "javascript:alert(1)"
        )
        XCTAssertEqual(hostile.bornOn, "—")
        XCTAssertFalse(hostile.profileUrlIsOpenable)
        XCTAssertNil(Policy.profileDisplay(
            bornOn: nil, about: nil, profileUrl: "  "
        )
        .profileUrl)
        XCTAssertEqual(
            Policy.pickRowDisplay(name: " ", pickId: "abc"),
            Policy.PickRowDisplay(
                name: "—", subtitle: "abc"
            )
        )
        XCTAssertEqual(Policy.profileScreenIdentifier,
                       "profile_screen")
        XCTAssertEqual(Policy.profileOpenEditorIdentifier,
                       "profile_open_editor_btn")
    }

    // MARK: Cycle 578 D645/C.17 freshness + stale state

    func testStaleIsFourthDistinctStateBlockKind() {
        let kinds: [StateBlockKind] = [.loading, .empty, .error, .stale]
        XCTAssertEqual(Set(kinds.map(\.rawValue)).count, 4)
        XCTAssertEqual(Set(kinds.map(\.symbolName)).count, 4)
        XCTAssertEqual(
            Set(kinds.map(\.accessibilityIdentifier)).count, 4
        )
        XCTAssertFalse(StateBlockKind.stale.announcesAssertively)
        XCTAssertTrue(StateBlockKind.error.announcesAssertively)
        // Offline stays its own kind, not folded into stale.
        XCTAssertNotEqual(StateBlockKind.offline, .stale)
    }

    func testSimStatsFreshnessLiveCarriesAgeAndSource() {
        let snap = Policy.SimTelemetrySnapshot(
            simFps: 44.8, timeDilation: 0.998, physicsFps: nil,
            pingRttMs: 48, packetLossRatio: 0.0002,
            activeAgents: nil, activeScripts: nil,
            updatedAtMs: 10_000
        )
        let plan = Policy.simStatsFreshnessPlan(
            snapshot: snap, nowMs: 12_000, lastUpdateText: "ignored"
        )
        XCTAssertEqual(plan.freshness, .live)
        XCTAssertEqual(plan.ageText, "updated 2s ago")
        XCTAssertEqual(plan.sourceLabel, "SimStats (Low 140)")
        XCTAssertNil(plan.lastUpdateText)
        XCTAssertEqual(plan.colourRole, .ok)
        XCTAssertFalse(plan.figuresAreHistory)
        XCTAssertNil(plan.stateBlockKind)
        XCTAssertTrue(plan.statusLine.contains("Live"))
    }

    func testSimStatsFreshnessStaleShowsDateNoOkColour() {
        let snap = Policy.SimTelemetrySnapshot(
            simFps: 44.8, timeDilation: 0.998, physicsFps: nil,
            pingRttMs: 48, packetLossRatio: nil,
            activeAgents: nil, activeScripts: nil,
            updatedAtMs: 10_000
        )
        let plan = Policy.simStatsFreshnessPlan(
            snapshot: snap, nowMs: 10_000 + 3_600_000,
            lastUpdateText: "Dec 14, 2026, 9:00 AM"
        )
        XCTAssertEqual(plan.freshness, .stale)
        XCTAssertEqual(plan.lastUpdateText, "Dec 14, 2026, 9:00 AM")
        XCTAssertEqual(plan.colourRole, .muted)
        XCTAssertTrue(plan.figuresAreHistory)
        XCTAssertEqual(plan.stateBlockKind, .stale)
        XCTAssertTrue(plan.statusLine.contains("last update"))
        XCTAssertTrue(plan.statusLine.contains("history"))
        // Missing date text falls back to age, never omitted.
        let fallback = Policy.simStatsFreshnessPlan(
            snapshot: snap, nowMs: 10_000 + 120_000,
            lastUpdateText: "  "
        )
        XCTAssertEqual(fallback.lastUpdateText, "updated 2m ago")
        XCTAssertEqual(fallback.colourRole, .muted)
        let text = Policy.formatSnapshotWithFreshness(
            snapshot: snap, regionName: "Da Boom",
            nowMs: 10_000 + 3_600_000,
            lastUpdateText: "Dec 14, 2026, 9:00 AM"
        )
        XCTAssertTrue(text.contains("Stale"))
        XCTAssertTrue(text.contains("Dec 14, 2026"))
        XCTAssertFalse(text.contains("Live \u{00B7}"))
    }

    func testSimStatsFreshnessNeverReceivedIsEmptyNotStale() {
        let plan = Policy.simStatsFreshnessPlan(
            snapshot: nil, nowMs: 12_000, lastUpdateText: nil
        )
        XCTAssertEqual(plan.freshness, .neverReceived)
        XCTAssertNil(plan.ageText)
        XCTAssertNil(plan.lastUpdateText)
        XCTAssertEqual(plan.colourRole, .muted)
        XCTAssertEqual(plan.stateBlockKind, .empty)
        XCTAssertEqual(Policy.simStatsAgeText(ageMs: -5),
                       "updated 0s ago")
        XCTAssertEqual(Policy.simStatsAgeText(ageMs: 3_660_000),
                       "updated 1h ago")
    }
}

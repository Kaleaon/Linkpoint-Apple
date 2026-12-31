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

    func testReceiptLocalizedLabelsAndDegradation() {
        let german = Policy.ReceiptLabels.resolve { key in
            switch key {
            case L10n.Transactions.receiptAmount:
                return "Betrag: %1$s"
            case L10n.Transactions.receiptClipLabel:
                return "L$-Transaktionsbeleg"
            default:
                return key.rawValue
            }
        }
        XCTAssertEqual(german.amount, "Betrag: %1$@")
        XCTAssertEqual(german.clipLabel, "L$-Transaktionsbeleg")
        // Raw-key misses degrade per field to English.
        XCTAssertEqual(
            german.transactionId, "Transaction ID: %1$@"
        )
        let text = Policy.formatReceiptText(
            notice(direction: .outgoing, amount: 200),
            timestampText: "2026-12-14 04:00:00",
            labels: german
        )
        XCTAssertTrue(text.contains("Betrag: -L$ 200"))
        XCTAssertTrue(text.contains("Balance After: L$ 1250"))
        // Placeholder-less / stray-% templates never drop a
        // value: they degrade to the English template.
        let broken = Policy.ReceiptLabels.resolve { key in
            key == L10n.Transactions.receiptDetails
                ? "Details ohne Platzhalter"
                : "100% \(key.rawValue)"
        }
        XCTAssertEqual(broken.details, "Details: %1$@")
        XCTAssertEqual(
            broken.render(broken.details, "Tip %1$@"),
            "Details: Tip %1$@"
        )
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
            Policy.escapeXml(name),
            XmlSupportPolicy.escapeXml(name, escapeQuotes: true)
        )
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

    // MARK: - Live SimStats Coordinator, Store Wiring & Diagnostics Formatting (G-567-1)

    func testSimStatsCoordinatorIngestsWindowedLossAndRejectsRegionAndBackground() {
        var coordinator = SimStatsTelemetryCoordinator()
        // Region handle encoding (regionX = 256, regionY = 512)
        let handle = Int64(bitPattern: (UInt64(256) << 32) | UInt64(512))
        XCTAssertTrue(coordinator.setCurrentRegion(handle: handle))
        XCTAssertEqual(coordinator.currentRegionX, 256)
        XCTAssertEqual(coordinator.currentRegionY, 512)

        // Wrong region rejected
        let wrongRegion = coordinator.ingestPacket(
            regionWords: [999, 512, 0, 15_000],
            statBlocks: [(id: 1, value: 44.0), (id: 0, value: 0.99)],
            declaredStatCount: 2,
            pingRttMs: 42,
            circuitCounters: Policy.CircuitCounters(sent: 100, resent: 1, lost: 0),
            nowMs: 10_000,
            sceneActive: true
        )
        XCTAssertEqual(wrongRegion, .failure(.wrongRegion))
        XCTAssertNil(coordinator.latestSnapshot)

        // Backgrounded (sceneActive == false) rejected
        let background = coordinator.ingestPacket(
            regionWords: [256, 512, 0, 15_000],
            statBlocks: [(id: 1, value: 44.0), (id: 0, value: 0.99)],
            declaredStatCount: 2,
            pingRttMs: 42,
            circuitCounters: Policy.CircuitCounters(sent: 100, resent: 1, lost: 0),
            nowMs: 10_000,
            sceneActive: false
        )
        XCTAssertEqual(background, .failure(.sceneNotActive))
        XCTAssertNil(coordinator.latestSnapshot)

        // First live packet establishes counter baseline (packetLossRatio nil on baseline)
        let first = coordinator.ingestPacket(
            regionWords: [256, 512, 0, 15_000],
            statBlocks: [(id: 1, value: 45.0), (id: 0, value: 1.0)],
            declaredStatCount: 2,
            pingRttMs: 48,
            circuitCounters: Policy.CircuitCounters(sent: 10_000, resent: 500, lost: 0),
            nowMs: 10_000,
            sceneActive: true
        )
        guard case .success(let snap1) = first else {
            return XCTFail("Expected first SimStats packet to succeed")
        }
        XCTAssertEqual(snap1.simFps, 45.0)
        XCTAssertEqual(snap1.timeDilation, 1.0)
        XCTAssertEqual(snap1.pingRttMs, 48)
        XCTAssertNil(snap1.packetLossRatio)

        // Throttled within 1 Hz window (< 1_000 ms)
        let throttled = coordinator.ingestPacket(
            regionWords: [256, 512, 0, 15_000],
            statBlocks: [(id: 1, value: 44.0)],
            declaredStatCount: 1,
            pingRttMs: 50,
            circuitCounters: Policy.CircuitCounters(sent: 10_050, resent: 501, lost: 0),
            nowMs: 10_500,
            sceneActive: true
        )
        XCTAssertEqual(throttled, .failure(.throttled))

        // Second packet >= 1_000 ms later computes windowed packet loss (2/100 = 2.0%), not lifetime (~5%)
        let second = coordinator.ingestPacket(
            regionWords: [256, 512, 0, 15_000],
            statBlocks: [(id: 1, value: 22.0), (id: 0, value: 0.50)],
            declaredStatCount: 2,
            pingRttMs: 320,
            circuitCounters: Policy.CircuitCounters(sent: 10_100, resent: 501, lost: 1),
            nowMs: 11_000,
            sceneActive: true
        )
        guard case .success(let snap2) = second else {
            return XCTFail("Expected second SimStats packet to succeed")
        }
        XCTAssertEqual(snap2.simFps, 22.0)
        XCTAssertEqual(snap2.timeDilation, 0.50)
        XCTAssertEqual(snap2.pingRttMs, 320)
        XCTAssertEqual(snap2.packetLossRatio ?? -1, 0.02, accuracy: 0.0001)
    }

    @MainActor
    func testRenderingSettingsStoreSimTelemetryFreshnessRegionChangeAndLogout() {
        let store = RenderingSettingsStore()
        XCTAssertNil(store.simTelemetrySnapshot)
        XCTAssertEqual(store.simStatsFreshnessPlan.freshness, .neverReceived)
        XCTAssertEqual(store.simStatsFreshnessPlan.colourRole, .muted)

        store.setSimTelemetryRegion(regionX: 256, regionY: 512)
        let result = store.ingestSimStats(
            regionWords: [256, 512, 0, 15_000],
            statBlocks: [(id: 1, value: 44.8), (id: 0, value: 0.99)],
            declaredStatCount: 2,
            pingRttMs: 55,
            circuitCounters: Policy.CircuitCounters(sent: 100, resent: 0, lost: 0),
            nowMs: 20_000,
            sceneActive: true
        )
        guard case .success = result else {
            return XCTFail("Expected store ingestion to succeed")
        }
        XCTAssertNotNil(store.simTelemetrySnapshot)
        XCTAssertEqual(store.simStatsFreshnessPlan.freshness, .live)
        XCTAssertEqual(store.simStatsFreshnessPlan.colourRole, .ok)

        // Freshness transitions to stale after telemetryFreshnessWindowMs (5_000 ms)
        let stalePlan = store.refreshSimStatsFreshness(
            nowMs: 20_000 + Policy.telemetryFreshnessWindowMs + 1,
            lastUpdateText: "10:00:20 AM"
        )
        XCTAssertEqual(stalePlan.freshness, .stale)
        XCTAssertEqual(stalePlan.colourRole, .muted)
        XCTAssertTrue(stalePlan.figuresAreHistory)
        XCTAssertTrue(stalePlan.statusLine.contains("Stale"))
        XCTAssertTrue(stalePlan.statusLine.contains("10:00:20 AM"))

        // Region change clears stale simulator telemetry immediately
        store.setSimTelemetryRegion(regionX: 768, regionY: 1_024)
        XCTAssertNil(store.simTelemetrySnapshot)
        XCTAssertEqual(store.simStatsFreshnessPlan.freshness, .neverReceived)
        XCTAssertEqual(store.simStatsFreshnessPlan.colourRole, .muted)

        // Ingest in new region, then logout clears immediately
        _ = store.ingestSimStats(
            regionWords: [768, 1_024, 0, 15_000],
            statBlocks: [(id: 1, value: 45.0), (id: 0, value: 1.0)],
            declaredStatCount: 2,
            pingRttMs: 40,
            nowMs: 30_000,
            sceneActive: true
        )
        XCTAssertNotNil(store.simTelemetrySnapshot)
        store.resetForLogout()
        XCTAssertNil(store.simTelemetrySnapshot)
        XCTAssertEqual(store.simStatsFreshnessPlan.freshness, .neverReceived)
    }

    func testDiagnosticsSummaryLinesLiveStaleAndRedactedExport() {
        let liveSnap = Policy.SimTelemetrySnapshot(
            simFps: 44.5,
            timeDilation: 0.98,
            physicsFps: 44.0,
            pingRttMs: 64,
            packetLossRatio: 0.015,
            activeAgents: 12,
            activeScripts: 240,
            updatedAtMs: 100_000
        )

        let liveLines = diagnosticsSummaryLines(
            version: "2.0.0",
            gridKey: "agni",
            regionName: "Ahern",
            pendingReports: 0,
            pendingCrashes: 0,
            cacheLimitMb: 512,
            logLineCount: 10,
            logCapacity: 300,
            simTelemetry: liveSnap,
            simTelemetryNowMs: 102_000
        )
        let liveSimLine = liveLines[6]
        XCTAssertFalse(liveSimLine.contains("Not available in this build."))
        XCTAssertTrue(liveSimLine.contains("Sim FPS: 44.5"))
        XCTAssertTrue(liveSimLine.contains("Time Dilation: 0.98"))
        XCTAssertTrue(liveSimLine.contains("Ping RTT: 64 ms"))
        XCTAssertTrue(liveSimLine.contains("Packet Loss: 1.5%"))
        XCTAssertTrue(liveSimLine.contains("Live \u{00B7} updated 2s ago \u{00B7} SimStats (Low 140)"))

        let staleLines = diagnosticsSummaryLines(
            version: "2.0.0",
            gridKey: "agni",
            regionName: "Ahern",
            pendingReports: 0,
            pendingCrashes: 0,
            cacheLimitMb: 512,
            logLineCount: 10,
            logCapacity: 300,
            simTelemetry: liveSnap,
            simTelemetryNowMs: 110_000,
            simTelemetryLastUpdateText: "10:01:40 AM"
        )
        let staleSimLine = staleLines[6]
        XCTAssertTrue(staleSimLine.contains("Stale"))
        XCTAssertTrue(staleSimLine.contains("10:01:40 AM"))
        XCTAssertTrue(staleSimLine.contains("figures are history"))
        XCTAssertFalse(staleSimLine.contains("Live \u{00B7}"))

        let emptyLines = diagnosticsSummaryLines(
            version: "2.0.0",
            gridKey: "agni",
            regionName: "",
            pendingReports: 0,
            pendingCrashes: 0,
            cacheLimitMb: 512,
            logLineCount: 0,
            logCapacity: 300
        )
        XCTAssertFalse(emptyLines[6].contains("Not available in this build."))
        XCTAssertTrue(emptyLines[6].contains("No SimStats received yet"))

        let snapshotExport = diagnosticsTelemetrySnapshotExportText(
            snapshot: liveSnap,
            regionName: "Ahern",
            nowMs: 102_000
        )
        XCTAssertEqual(
            snapshotExport,
            ReportRedactor.redact(
                Policy.formatSnapshotWithFreshness(
                    snapshot: liveSnap,
                    regionName: "Ahern",
                    nowMs: 102_000,
                    lastUpdateText: nil
                )
            )
        )
    }

    func testPlatformAppLabelAndDiagnosticsSummaryHeader() {
        XCTAssertEqual(Policy.platformAppLabel(platformName: "macOS"), "Linkpoint macOS")
        XCTAssertEqual(Policy.platformAppLabel(platformName: "iOS"), "Linkpoint iOS")
        XCTAssertEqual(Policy.platformAppLabel(platformName: "visionOS"), "Linkpoint visionOS")
        XCTAssertEqual(Policy.platformAppLabel(platformName: "Apple"), "Linkpoint iOS")

        let macLines = diagnosticsSummaryLines(
            version: "2.1.0",
            gridKey: "agni",
            regionName: "Ahern",
            pendingReports: 0,
            pendingCrashes: 0,
            cacheLimitMb: 512,
            logLineCount: 4,
            logCapacity: 300,
            platformLabel: Policy.platformAppLabel(platformName: "macOS")
        )
        XCTAssertEqual(macLines.first, "Linkpoint macOS v2.1.0 — Diagnostics")

        let iosLines = diagnosticsSummaryLines(
            version: "2.1.0",
            gridKey: "agni",
            regionName: "Ahern",
            pendingReports: 0,
            pendingCrashes: 0,
            cacheLimitMb: 512,
            logLineCount: 4,
            logCapacity: 300,
            platformLabel: Policy.platformAppLabel(platformName: "iOS")
        )
        XCTAssertEqual(iosLines.first, "Linkpoint iOS v2.1.0 — Diagnostics")
    }

    func testAboutSystemInfoExportConnectedDisconnectedCacheAndRedaction() {
        let liveSnap = Policy.SimTelemetrySnapshot(
            simFps: 44.5,
            timeDilation: 0.98,
            physicsFps: 44.0,
            pingRttMs: 64,
            packetLossRatio: 0.015,
            activeAgents: 12,
            activeScripts: 240,
            updatedAtMs: 100_000
        )

        let connectedText = aboutSystemInfoExportText(
            version: "2.1.0",
            deviceDescription: "Mac (macOS Version 15.3)",
            rendererStatus: "Filament (Metal · Apple M3)",
            drawDistanceMeters: 128,
            gridKey: "agni",
            regionName: "Ahern",
            avatarPosition: (x: 128.4, y: 64.6, z: 25.1),
            simTelemetry: liveSnap,
            simTelemetryNowMs: 102_000,
            cacheBytesUsed: 256 * AssetCacheManager.bytesPerMib,
            cacheLimitMb: 1_024,
            pendingReports: 2,
            pendingCrashes: 1,
            platformLabel: Policy.platformAppLabel(platformName: "macOS")
        )
        XCTAssertTrue(connectedText.contains("Linkpoint macOS v2.1.0"))
        XCTAssertTrue(connectedText.contains("Device: Mac (macOS Version 15.3)"))
        XCTAssertTrue(connectedText.contains("Renderer: Filament (Metal · Apple M3)"))
        XCTAssertTrue(connectedText.contains("Draw distance: 128 m"))
        XCTAssertTrue(connectedText.contains("Grid: agni"))
        XCTAssertTrue(connectedText.contains("Region: Ahern (128, 65, 25)"))
        XCTAssertTrue(connectedText.contains("Simulator telemetry:"))
        XCTAssertTrue(connectedText.contains("Sim FPS: 44.5"))
        XCTAssertTrue(connectedText.contains("Live \u{00B7} updated 2s ago \u{00B7} SimStats (Low 140)"))
        XCTAssertTrue(connectedText.contains("Asset cache: 256.0 MB used of 1 GB"))
        XCTAssertTrue(connectedText.contains("Queued bug reports: 2 (crash reports: 1)"))

        // Disconnected state omits coordinates even if supplied, uses honest nil telemetry
        // status, and reports only the configured cache limit when cacheOverview is nil.
        let disconnectedText = aboutSystemInfoExportText(
            version: "2.1.0",
            deviceDescription: "iPhone (iOS 18.2)",
            rendererStatus: "Filament (Metal)",
            drawDistanceMeters: 96,
            gridKey: "agni",
            regionName: "  ",
            avatarPosition: (x: 128, y: 128, z: 25),
            simTelemetry: nil,
            simTelemetryNowMs: 102_000,
            cacheBytesUsed: nil,
            cacheLimitMb: 512,
            pendingReports: 0,
            pendingCrashes: 0,
            platformLabel: Policy.platformAppLabel(platformName: "iOS")
        )
        XCTAssertTrue(disconnectedText.contains("Linkpoint iOS v2.1.0"))
        XCTAssertTrue(disconnectedText.contains("Region: not connected"))
        XCTAssertFalse(disconnectedText.contains("(128, 128, 25)"))
        XCTAssertTrue(disconnectedText.contains("Simulator telemetry: No SimStats received yet"))
        XCTAssertTrue(disconnectedText.contains("Asset cache: limit 512 MB"))
        XCTAssertFalse(disconnectedText.contains("0 B used"))

        // Non-finite coordinates fall back cleanly to region name without coordinates.
        let nonFiniteText = aboutSystemInfoExportText(
            version: "2.1.0",
            deviceDescription: "Mac (macOS Version 15.3)",
            rendererStatus: "Filament (Metal)",
            drawDistanceMeters: 64,
            gridKey: "agni",
            regionName: "Ahern",
            avatarPosition: (x: Double.nan, y: 128, z: 25),
            cacheBytesUsed: nil,
            cacheLimitMb: 512,
            pendingReports: 0,
            pendingCrashes: 0,
            platformLabel: Policy.platformAppLabel(platformName: "macOS")
        )
        XCTAssertTrue(nonFiniteText.contains("Region: Ahern\n"))

        // Redaction scrubs capability URLs and bearer tokens from the About bundle.
        let redactedText = aboutSystemInfoExportText(
            version: "2.1.0",
            deviceDescription: "Mac (macOS Version 15.3)",
            rendererStatus: "Bearer super_secret_token_999",
            drawDistanceMeters: 128,
            gridKey: "https://sim.example.invalid:12043/cap/00000000-0000-0000-0000-000000000001",
            regionName: "Ahern",
            cacheBytesUsed: nil,
            cacheLimitMb: 512,
            pendingReports: 0,
            pendingCrashes: 0
        )
        XCTAssertFalse(redactedText.contains("super_secret_token_999"))
        XCTAssertFalse(redactedText.contains("00000000-0000-0000-0000-000000000001"))
        XCTAssertTrue(redactedText.contains("REDACTED"))
    }
}

// MARK: - Mirror cycle 832 labels

extension SharedStateSimStatsPolicyTests {
    func testUploadDecodeAndTaskCopyLabelsAndDegradation() {
        let german = UploadDecodeAndTaskCopyLabels.resolve { key in
            switch key {
            case L10n.Shell.Upload.errorDecodeImageFile:
                return "Bilddatei \"%1$s\" konnte nicht dekodiert werden."
            case L10n.Shell.Upload.errorSelectedFileEmpty:
                return "Die ausgewählte Datei ist leer oder nicht lesbar."
            default:
                return key.rawValue
            }
        }
        XCTAssertEqual(
            german.decodeImageError(fileName: "a.png"),
            "Bilddatei \"a.png\" konnte nicht dekodiert werden."
        )
        XCTAssertEqual(
            german.selectedFileEmpty,
            "Die ausgewählte Datei ist leer oder nicht lesbar."
        )
        // Raw-key misses degrade per field to English.
        XCTAssertEqual(
            german.copyNoPermissionReason(itemName: "Vendor Item"),
            "You do not have permission to copy \"Vendor Item\" from this object."
        )
        XCTAssertEqual(
            german.copyNotArrivedReason(itemName: "Props"),
            "\"Props\" did not arrive in Inventory before timeout."
        )
        // Placeholder-less / stray-% templates never drop
        // the name: they degrade to the English template,
        // and rendering never rescans an inserted name.
        let broken = UploadDecodeAndTaskCopyLabels.resolve { key in
            key == L10n.Shell.World.unpackCopyNoCopyPermission
                ? "Keine Kopierberechtigung"
                : "100%% \(key.rawValue)"
        }
        XCTAssertEqual(
            broken.copyNoCopyPermissionReason(itemName: "Tip %1$@"),
            "\"Tip %1$@\" does not have copy permission."
        )
        XCTAssertEqual(
            broken.selectedFileEmpty,
            "Selected file is empty or unreadable."
        )
    }

    // MARK: - Mesh packaging quote error (session 1721)

    func testMeshPackagingIncompleteLabel() {
        XCTAssertEqual(
            UploadDecodeAndTaskCopyLabels.english
                .meshPackagingIncomplete,
            "Mesh packaging incomplete"
        )
        let german = UploadDecodeAndTaskCopyLabels.resolve { key in
            key == L10n.Shell.Upload.errorMeshPackagingIncomplete
                ? "Mesh-Verpackung unvollständig"
                : key.rawValue
        }
        XCTAssertEqual(
            german.meshPackagingIncomplete,
            "Mesh-Verpackung unvollständig"
        )
        // Other fields still degrade per field to English.
        XCTAssertEqual(
            german.selectedFileEmpty,
            "Selected file is empty or unreadable."
        )
    }

    func testMeshPackagingIncompleteDegradation() {
        for broken in ["", "  ", "100% fertig",
                       "shell.upload.error_mesh_packaging_incomplete",
                       "commerce_upload_error_mesh_packaging_incomplete"] {
            let labels = UploadDecodeAndTaskCopyLabels.resolve { _ in
                broken
            }
            XCTAssertEqual(
                labels.meshPackagingIncomplete,
                "Mesh packaging incomplete",
                "broken value: \(broken)"
            )
        }
    }

    // MARK: - UploadDefaultAndThumbnailAssetLabels (session 1668)

    func testUploadDefaultAndThumbnailAssetLabels() {
        let english = UploadDefaultAndThumbnailAssetLabels.english
        XCTAssertEqual(english.defaultAssetName, "Uploaded Asset")
        XCTAssertEqual(
            english.defaultAssetDescription,
            "Uploaded from Linkpoint"
        )
        XCTAssertEqual(
            english.thumbnailName(targetName: "Agni"),
            "Agni Thumbnail"
        )
        XCTAssertEqual(
            english.thumbnailName(targetName: "  "),
            "Thumbnail"
        )
        XCTAssertEqual(
            english.thumbnailDescription(targetName: "Agni"),
            "Thumbnail for Agni"
        )
        XCTAssertEqual(
            english.thumbnailName(
                targetName: String(repeating: "x", count: 80)
            ).count,
            63
        )
        let german = UploadDefaultAndThumbnailAssetLabels
            .resolve { key in
                if key == L10n.Shell.Upload.defaultAssetName {
                    return "Hochgeladenes Asset"
                }
                if key
                    == L10n.Shell.Upload.defaultAssetDescription {
                    return "Von Linkpoint hochgeladen"
                }
                if key == L10n.Shell.Thumbnail.uploadAssetName {
                    return "%1$@ Miniaturansicht"
                }
                if key
                    == L10n.Shell.Thumbnail.uploadAssetDescription {
                    return "Miniaturansicht f\u{00FC}r %1$@"
                }
                return key.rawValue
            }
        XCTAssertEqual(
            german.thumbnailName(targetName: "Agni"),
            "Agni Miniaturansicht"
        )
        XCTAssertEqual(
            german.thumbnailName(targetName: ""),
            "Miniaturansicht"
        )
        XCTAssertTrue(
            german.thumbnailDescription(targetName: "Agni")
                .hasPrefix("Miniaturansicht f")
        )
        // Placeholder-less / raw-key values degrade to
        // English; rendering never rescans an inserted name.
        let broken = UploadDefaultAndThumbnailAssetLabels
            .resolve { key in
                key == L10n.Shell.Thumbnail.uploadAssetName
                    ? "Miniaturansicht" : key.rawValue
            }
        XCTAssertEqual(broken, .english)
        XCTAssertEqual(
            english.thumbnailName(targetName: "Tip %1$@"),
            "Tip %1$@ Thumbnail"
        )
        for key in [
            L10n.Shell.Upload.defaultAssetName,
            L10n.Shell.Upload.defaultAssetDescription,
        ] {
            XCTAssertTrue(L10n.Shell.Upload.allKeys.contains(key))
        }
        for key in [
            L10n.Shell.Thumbnail.uploadAssetName,
            L10n.Shell.Thumbnail.uploadAssetDescription,
        ] {
            XCTAssertTrue(
                L10n.Shell.Thumbnail.allKeys.contains(key)
            )
        }
    }

    // MARK: - InventoryClipboardPasteAndTextureClipLabels (session 1669)

    func testInventoryClipboardPasteAndTextureClipLabels() {
        let english =
            InventoryClipboardPasteAndTextureClipLabels.english
        XCTAssertEqual(english.pasteFailed, "Could not paste")
        XCTAssertEqual(
            english.pasteAsLinkFailed,
            "Could not paste as link"
        )
        XCTAssertEqual(
            english.textureUuidClipLabel, "Texture UUID"
        )
        XCTAssertEqual(
            english.pasteFailureMessage(detail: "  "),
            "Could not paste"
        )
        XCTAssertEqual(
            english.pasteFailureMessage(
                detail: "Could not paste"
            ),
            "Could not paste"
        )
        XCTAssertEqual(
            english.pasteFailureMessage(detail: "No session"),
            "Could not paste: No session"
        )
        XCTAssertEqual(
            english.pasteAsLinkFailureMessage(detail: ""),
            "Could not paste as link"
        )
        let german =
            InventoryClipboardPasteAndTextureClipLabels
                .resolve { key in
                    if key
                        == L10n.Shell.InventoryExt
                        .clipboardPasteFailed {
                        return "Einf\u{00FC}gen fehlgeschlagen"
                    }
                    if key
                        == L10n.Shell.InventoryExt
                        .clipboardPasteAsLinkFailed {
                        return "Als Link einf\u{00FC}gen "
                            + "fehlgeschlagen"
                    }
                    if key
                        == L10n.Shell.InventoryExt
                        .textureUuidClipLabel {
                        return "Textur-UUID"
                    }
                    return key.rawValue
                }
        XCTAssertEqual(german.textureUuidClipLabel, "Textur-UUID")
        XCTAssertTrue(
            german.pasteFailureMessage(detail: "x")
                .hasSuffix(": x")
        )
        // Raw-key / placeholder-bearing values degrade.
        let broken =
            InventoryClipboardPasteAndTextureClipLabels
                .resolve { key in
                    key
                        == L10n.Shell.InventoryExt
                        .clipboardPasteFailed
                        ? "Konnte %1$@ nicht einf\u{00FC}gen"
                        : key.rawValue
                }
        XCTAssertEqual(broken, .english)
        for key in [
            L10n.Shell.InventoryExt.clipboardPasteFailed,
            L10n.Shell.InventoryExt.clipboardPasteAsLinkFailed,
            L10n.Shell.InventoryExt.textureUuidClipLabel,
        ] {
            XCTAssertTrue(
                L10n.Shell.InventoryExt.allKeys.contains(key)
            )
        }
    }
}

// MARK: - ProfileClassifiedAndUuidClipLabels (session 1675)

final class ProfileClassifiedAndUuidClipLabelsTests: XCTestCase {
    func testEnglishDefaultsAndBlankTitleFallback() {
        let labels = ProfileClassifiedAndUuidClipLabels.english
        XCTAssertEqual(labels.classifiedDefaultTitle, "Classified Ad")
        XCTAssertEqual(labels.residentUuidClipLabel, "Resident UUID")
        XCTAssertEqual(labels.classifiedTitle(input: ""), "Classified Ad")
        XCTAssertEqual(labels.classifiedTitle(input: "  \n "), "Classified Ad")
        XCTAssertEqual(labels.classifiedTitle(input: "  My Shop  "), "My Shop")
    }

    func testLocalizedResolveAndDegradation() {
        let de = ProfileClassifiedAndUuidClipLabels.resolve { key in
            key == L10n.Profile.classifiedDefaultTitle
                ? "Kleinanzeige" : "Bewohner-UUID"
        }
        XCTAssertEqual(de.classifiedDefaultTitle, "Kleinanzeige")
        XCTAssertEqual(de.residentUuidClipLabel, "Bewohner-UUID")
        XCTAssertEqual(de.classifiedTitle(input: " "), "Kleinanzeige")
        for bad in ["", "profile.classified_default_title",
                    "social_profile_classified_ad_default_title",
                    "Bad %1$@", "Bad\u{0007}Title"] {
            let degraded = ProfileClassifiedAndUuidClipLabels.resolve { _ in bad }
            XCTAssertEqual(degraded.classifiedDefaultTitle, "Classified Ad")
            XCTAssertEqual(degraded.residentUuidClipLabel, "Resident UUID")
        }
    }

    func testCatalogKeys() {
        XCTAssertEqual(
            L10n.Profile.classifiedDefaultTitle.rawValue,
            "profile.classified_default_title"
        )
        XCTAssertEqual(
            L10n.Profile.residentUuidClipLabel.rawValue,
            "profile.resident_uuid_clip_label"
        )
        XCTAssertTrue(L10n.Profile.allKeys.contains(
            L10n.Profile.classifiedDefaultTitle
        ))
        XCTAssertTrue(L10n.Profile.allKeys.contains(
            L10n.Profile.residentUuidClipLabel
        ))
    }
}

// MARK: - OarImportOpenFailureLabels (session 1722)

final class OarImportOpenFailureLabelsTests: XCTestCase {
    func testEnglishDefault() {
        XCTAssertEqual(
            OarImportOpenFailureLabels.english.openFailed,
            "Unable to open selected OAR archive"
        )
    }

    func testLocalizedResolveAndDegradation() {
        let de = OarImportOpenFailureLabels.resolve { key in
            key == L10n.OfflineGrid.oarImportOpenFailed
                ? "Ausgew\u{00E4}hltes OAR-Archiv konnte "
                + "nicht ge\u{00F6}ffnet werden"
                : key.rawValue
        }
        XCTAssertTrue(de.openFailed.hasPrefix("Ausgew"))
        XCTAssertTrue(de.openFailed.hasSuffix("werden"))
        for bad in ["", "offlinegrid.oar_import_open_failed",
                    "shell_dest_oar_import_open_failed",
                    "Bad %1$@", "Bad\u{0007}Title"] {
            let degraded =
                OarImportOpenFailureLabels.resolve { _ in bad }
            XCTAssertEqual(degraded, .english)
        }
        XCTAssertEqual(
            L10n.OfflineGrid.oarImportOpenFailed.rawValue,
            "offlinegrid.oar_import_open_failed"
        )
        XCTAssertTrue(L10n.OfflineGrid.allKeys.contains(
            L10n.OfflineGrid.oarImportOpenFailed
        ))
    }
}

// MARK: - UploadPipelineStateLabels (session 1724)

final class UploadPipelineStateLabelsTests: XCTestCase {
    func testEnglishDefaultsAndStateOrder() {
        let labels = UploadPipelineStateLabels.english
        XCTAssertEqual(labels.completed, "Completed")
        XCTAssertEqual(labels.inProgress, "In progress")
        XCTAssertEqual(labels.pending, "Pending")
        // Android when-order: done wins over active.
        XCTAssertEqual(
            labels.state(done: true, active: true),
            "Completed"
        )
        XCTAssertEqual(
            labels.state(done: true, active: false),
            "Completed"
        )
        XCTAssertEqual(
            labels.state(done: false, active: true),
            "In progress"
        )
        XCTAssertEqual(
            labels.state(done: false, active: false),
            "Pending"
        )
        XCTAssertEqual(labels.pillValue(active: true),
                       "Completed")
        XCTAssertEqual(labels.pillValue(active: false),
                       "Pending")
    }

    func testResolveLocalizesAndDegradesPerField() {
        let de = UploadPipelineStateLabels.resolve { key in
            switch key {
            case L10n.Shell.Upload.pipelineStateCompleted:
                return "Abgeschlossen"
            case L10n.Shell.Upload.pipelineStatePending:
                return "Ausstehend"
            default:
                return key.rawValue
            }
        }
        XCTAssertEqual(de.completed, "Abgeschlossen")
        XCTAssertEqual(de.pending, "Ausstehend")
        // Unresolved in-progress degrades to English only.
        XCTAssertEqual(de.inProgress, "In progress")
        for bad in ["", "shell.upload.pipeline_state_pending",
                    "upload_pipeline_state_pending",
                    "Bad %1$@", "Bad\u{0007}State"] {
            let degraded =
                UploadPipelineStateLabels.resolve { _ in bad }
            XCTAssertEqual(degraded, .english)
        }
    }

    func testTypedKeysAndAllKeys() {
        XCTAssertEqual(
            L10n.Shell.Upload.pipelineStateCompleted.rawValue,
            "shell.upload.pipeline_state_completed"
        )
        XCTAssertEqual(
            L10n.Shell.Upload.pipelineStateInProgress.rawValue,
            "shell.upload.pipeline_state_in_progress"
        )
        XCTAssertEqual(
            L10n.Shell.Upload.pipelineStatePending.rawValue,
            "shell.upload.pipeline_state_pending"
        )
        for key in [L10n.Shell.Upload.pipelineStateCompleted,
                    L10n.Shell.Upload.pipelineStateInProgress,
                    L10n.Shell.Upload.pipelineStatePending] {
            XCTAssertTrue(
                L10n.Shell.Upload.allKeys.contains(key)
            )
        }
    }
}

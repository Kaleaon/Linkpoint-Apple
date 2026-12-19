import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 681: Android PR #1245 L$ spend guardrails.
final class LindenSpendGuardrailPolicyTests: XCTestCase {
    // 2025-12-25 12:00:00 UTC.
    let nowMs: Int64 = 1_766_664_000_000
    let utc = TimeZone(secondsFromGMT: 0)!
    let target = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!

    func notice(
        id: Int64 = 1,
        direction: PaymentDirection = .outgoing,
        status: PaymentStatus = .sent,
        targetId: UUID? = nil,
        targetName: String = "Resident",
        amount: Int = 100,
        timestampMs: Int64? = nil
    ) -> PaymentNotice {
        PaymentNotice(
            id: id, direction: direction, status: status,
            targetId: targetId, targetName: targetName, isResident: true,
            ownerName: nil, amount: amount, description: "",
            simulatorMessage: "", balanceAfter: nil,
            timestampMs: timestampMs ?? nowMs
        )
    }

    func testConfigClampsAndJsonRoundTrips() {
        let config = LindenSpendGuardrailConfig(
            dailyCapLinden: -5, singlePaymentThresholdLinden: 99_000_000,
            mode: .hardBlock, duplicateWindowSeconds: 99_999
        ).clamped()
        XCTAssertEqual(config.dailyCapLinden, 0)
        XCTAssertEqual(config.singlePaymentThresholdLinden, 10_000_000)
        XCTAssertEqual(config.duplicateWindowSeconds, 3_600)
        XCTAssertEqual(LindenSpendGuardrailConfig.fromJson(config.toJson()), config)
        XCTAssertEqual(LindenSpendGuardrailConfig.fromJson(nil), LindenSpendGuardrailConfig())
        XCTAssertEqual(LindenSpendGuardrailConfig.fromJson("not json"), LindenSpendGuardrailConfig())
        XCTAssertEqual(SpendGuardrailMode.fromWireName(" hard_block "), .hardBlock)
        XCTAssertEqual(SpendGuardrailMode.fromWireName("bogus"), .softWarning)
    }

    func testConfigFromJsonRejectsBooleansAndSaturatesHugeValues() {
        // JSON booleans bridge to NSNumber: true must not invent a
        // 1 L$ cap or a 1 s duplicate window; absent keys keep the
        // documented fallbacks (0 = disabled, 60 s window).
        let booleans = LindenSpendGuardrailConfig.fromJson(
            "{\"daily_cap_linden\":true,"
                + "\"single_payment_threshold_linden\":false,"
                + "\"duplicate_window_seconds\":true}"
        )
        XCTAssertEqual(booleans.dailyCapLinden, 0)
        XCTAssertEqual(booleans.singlePaymentThresholdLinden, 0)
        XCTAssertEqual(
            booleans.duplicateWindowSeconds,
            LindenSpendGuardrailConfig.defaultDuplicateWindowSeconds
        )
        // A huge persisted cap saturates and clamps to the maximum
        // instead of truncating negative and disabling the guard.
        let huge = LindenSpendGuardrailConfig.fromJson(
            "{\"daily_cap_linden\":1e30,"
                + "\"single_payment_threshold_linden\":1e30,"
                + "\"duplicate_window_seconds\":1e30}"
        )
        XCTAssertEqual(
            huge.dailyCapLinden, LindenSpendGuardrailConfig.maxLindenLimit
        )
        XCTAssertEqual(
            huge.singlePaymentThresholdLinden,
            LindenSpendGuardrailConfig.maxLindenLimit
        )
        XCTAssertEqual(
            huge.duplicateWindowSeconds,
            LindenSpendGuardrailConfig.maxDuplicateWindowSeconds
        )
        // Genuine 0/1 numbers and fractional truncation are unchanged.
        let genuine = LindenSpendGuardrailConfig.fromJson(
            "{\"daily_cap_linden\":1,"
                + "\"single_payment_threshold_linden\":0,"
                + "\"duplicate_window_seconds\":42.9}"
        )
        XCTAssertEqual(genuine.dailyCapLinden, 1)
        XCTAssertEqual(genuine.singlePaymentThresholdLinden, 0)
        XCTAssertEqual(genuine.duplicateWindowSeconds, 42)
    }

    func testTodayOutflowExcludesFailedIncomingAndOtherDays() {
        let dayMs: Int64 = 86_400_000
        let notices = [
            notice(id: 1, amount: 100),
            notice(id: 2, status: .failed, amount: 500),
            notice(id: 3, direction: .incoming, amount: 700),
            notice(id: 4, amount: 300, timestampMs: nowMs - dayMs),
            notice(id: 5, amount: -50),
        ]
        XCTAssertEqual(
            LindenSpendGuardrailEvaluator.computeTodayOutflow(notices: notices, nowMs: nowMs, timeZone: utc),
            100
        )
    }

    func testDailyCapSoftWarnsAndHardBlocks() {
        let ledger = [notice(amount: 900)]
        let soft = LindenSpendGuardrailEvaluator.evaluate(
            amount: 200, targetId: target, targetName: "Resident", ledger: ledger,
            config: LindenSpendGuardrailConfig(dailyCapLinden: 1_000),
            checkDuplicate: false, nowMs: nowMs, timeZone: utc
        )
        XCTAssertTrue(soft.exceedsDailyCap)
        XCTAssertFalse(soft.isHardBlocked)
        XCTAssertTrue(soft.requiresExplicitConfirmation)
        XCTAssertEqual(soft.projectedDailyOutflowLinden, 1_100)
        let hard = LindenSpendGuardrailEvaluator.evaluate(
            amount: 200, targetId: target, targetName: "Resident", ledger: ledger,
            config: LindenSpendGuardrailConfig(dailyCapLinden: 1_000, mode: .hardBlock),
            checkDuplicate: false, nowMs: nowMs, timeZone: utc
        )
        XCTAssertTrue(hard.isHardBlocked)
        XCTAssertFalse(hard.requiresExplicitConfirmation)
        // Exactly at the cap does not exceed it.
        let atCap = LindenSpendGuardrailEvaluator.evaluate(
            amount: 100, targetId: target, targetName: "Resident", ledger: ledger,
            config: LindenSpendGuardrailConfig(dailyCapLinden: 1_000),
            checkDuplicate: false, nowMs: nowMs, timeZone: utc
        )
        XCTAssertFalse(atCap.hasAnyAlert)
    }

    func testSinglePaymentThresholdIsInclusive() {
        let evaluation = LindenSpendGuardrailEvaluator.evaluate(
            amount: 500, targetId: target, targetName: "Resident", ledger: [],
            config: LindenSpendGuardrailConfig(singlePaymentThresholdLinden: 500),
            checkDuplicate: false, nowMs: nowMs, timeZone: utc
        )
        XCTAssertTrue(evaluation.exceedsSinglePaymentThreshold)
        XCTAssertTrue(evaluation.requiresExplicitConfirmation)
    }

    func testRecentDuplicateByIdNameAndWindow() {
        let ledger = [
            notice(id: 1, targetId: target, amount: 250, timestampMs: nowMs - 30_000),
            notice(id: 2, targetId: target, amount: 250, timestampMs: nowMs - 10_000),
            notice(id: 3, status: .failed, targetId: target, amount: 250, timestampMs: nowMs - 5_000),
        ]
        let duplicate = LindenSpendGuardrailEvaluator.findRecentDuplicate(
            notices: ledger, targetId: target, targetName: "Other",
            amount: 250, windowSeconds: 60, nowMs: nowMs
        )
        XCTAssertEqual(duplicate?.id, 2)
        // Outside the window, disabled window, and wrong amount miss.
        XCTAssertNil(LindenSpendGuardrailEvaluator.findRecentDuplicate(
            notices: ledger, targetId: target, targetName: "Resident",
            amount: 250, windowSeconds: 5, nowMs: nowMs
        ))
        XCTAssertNil(LindenSpendGuardrailEvaluator.findRecentDuplicate(
            notices: ledger, targetId: target, targetName: "Resident",
            amount: 250, windowSeconds: 0, nowMs: nowMs
        ))
        // Name fallback is case-insensitive when UUIDs are absent.
        let byName = LindenSpendGuardrailEvaluator.findRecentDuplicate(
            notices: [notice(id: 9, targetName: "  resident ", amount: 250)],
            targetId: nil, targetName: "Resident",
            amount: 250, windowSeconds: 60, nowMs: nowMs
        )
        XCTAssertEqual(byName?.id, 9)
    }

    func testDuplicateAloneRequiresConfirmationEvenHardMode() {
        let evaluation = LindenSpendGuardrailEvaluator.evaluate(
            amount: 250, targetId: target, targetName: "Resident",
            ledger: [notice(targetId: target, amount: 250)],
            config: LindenSpendGuardrailConfig(mode: .hardBlock),
            nowMs: nowMs, timeZone: utc
        )
        XCTAssertFalse(evaluation.isHardBlocked)
        XCTAssertTrue(evaluation.requiresExplicitConfirmation)
        XCTAssertTrue(evaluation.hasAnyAlert)
    }

    // Mirror cycle 682: sheet gate + per-account persistence.

    func testSheetGateHardBlockSoftAckAndDuplicateAlone() {
        let ledger = [notice(amount: 900)]
        let hard = LindenSpendGuardrailEvaluator.evaluate(
            amount: 200, targetId: target, targetName: "Resident",
            ledger: ledger,
            config: LindenSpendGuardrailConfig(dailyCapLinden: 1_000, mode: .hardBlock),
            checkDuplicate: false, nowMs: nowMs, timeZone: utc
        )
        XCTAssertFalse(SpendGuardrailSheetGate(evaluation: hard, acknowledged: true).canSend)
        XCTAssertNotNil(SpendGuardrailSheetGate(evaluation: hard, acknowledged: true).blockedMessage)
        let soft = LindenSpendGuardrailEvaluator.evaluate(
            amount: 200, targetId: target, targetName: "Resident",
            ledger: ledger,
            config: LindenSpendGuardrailConfig(dailyCapLinden: 1_000),
            checkDuplicate: false, nowMs: nowMs, timeZone: utc
        )
        XCTAssertFalse(SpendGuardrailSheetGate(evaluation: soft, acknowledged: false).canSend)
        XCTAssertTrue(SpendGuardrailSheetGate(evaluation: soft, acknowledged: true).canSend)
        XCTAssertNil(SpendGuardrailSheetGate(evaluation: soft, acknowledged: true).blockedMessage)
        // Duplicate alone never hard-blocks, even in hard mode:
        // acknowledgement alone re-enables sending.
        let duplicate = LindenSpendGuardrailEvaluator.evaluate(
            amount: 250, targetId: target, targetName: "Resident",
            ledger: [notice(targetId: target, amount: 250)],
            config: LindenSpendGuardrailConfig(mode: .hardBlock),
            nowMs: nowMs, timeZone: utc
        )
        XCTAssertFalse(SpendGuardrailSheetGate(evaluation: duplicate, acknowledged: false).canSend)
        XCTAssertTrue(SpendGuardrailSheetGate(evaluation: duplicate, acknowledged: true).canSend)
        // Clear evaluation sends without acknowledgement.
        let clear = LindenSpendGuardrailEvaluator.evaluate(
            amount: 10, targetId: target, targetName: "Resident",
            ledger: [], config: LindenSpendGuardrailConfig(),
            nowMs: nowMs, timeZone: utc
        )
        XCTAssertTrue(SpendGuardrailSheetGate(evaluation: clear, acknowledged: false).canSend)
        XCTAssertTrue(SpendGuardrailSheetGate(evaluation: clear, acknowledged: false).bannerMessages.isEmpty)
    }

    func testSheetGateBannerMessagesCoverEachGuardrail() {
        let evaluation = LindenSpendGuardrailEvaluator.evaluate(
            amount: 500, targetId: target, targetName: "Resident",
            ledger: [
                notice(id: 1, amount: 900),
                notice(id: 2, targetId: target, amount: 500),
            ],
            config: LindenSpendGuardrailConfig(
                dailyCapLinden: 1_000,
                singlePaymentThresholdLinden: 500,
                duplicateWindowSeconds: 90
            ),
            nowMs: nowMs, timeZone: utc
        )
        let messages = SpendGuardrailSheetGate(
            evaluation: evaluation, acknowledged: false
        ).bannerMessages
        XCTAssertEqual(messages.count, 3)
        XCTAssertTrue(messages[0].contains("L$ 1900"))
        XCTAssertTrue(messages[0].contains("L$ 1000"))
        XCTAssertTrue(messages[0].contains("L$ 1400 already sent"))
        XCTAssertTrue(messages[1].contains("single-payment"))
        XCTAssertTrue(messages[2].contains("duplicate"))
        XCTAssertTrue(messages[2].contains("90 seconds"))
    }

    func testStoreRoundTripsPerAccountAndDefaultsWhenUnscoped() {
        let suite = "linkpoint.test.spendGuardrails682"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let config = LindenSpendGuardrailConfig(
            dailyCapLinden: 2_000, singlePaymentThresholdLinden: 750,
            mode: .hardBlock, duplicateWindowSeconds: 120
        )
        LindenSpendGuardrailStore.save(
            config, gridKey: "agni", name: "Resident One", defaults: defaults
        )
        XCTAssertEqual(
            LindenSpendGuardrailStore.load(
                gridKey: "agni", name: "Resident One", defaults: defaults
            ),
            config
        )
        // Another account and an unscoped load both get defaults.
        XCTAssertEqual(
            LindenSpendGuardrailStore.load(
                gridKey: "agni", name: "Other Resident", defaults: defaults
            ),
            LindenSpendGuardrailConfig()
        )
        XCTAssertEqual(
            LindenSpendGuardrailStore.load(
                gridKey: nil, name: nil, defaults: defaults
            ),
            LindenSpendGuardrailConfig()
        )
        // Unscoped save is a no-op, never a shared global config.
        LindenSpendGuardrailStore.save(
            config, gridKey: "  ", name: "", defaults: defaults
        )
        XCTAssertNil(LindenSpendGuardrailStore.accountScope(gridKey: " ", name: "x"))
        XCTAssertEqual(
            LindenSpendGuardrailStore.accountScope(
                gridKey: " agni ", name: " Resident One "
            )?.name,
            "Resident One"
        )
    }

    func testRemainingDailyAllowanceAndParsingHelpers() {
        XCTAssertNil(
            LindenSpendGuardrailStore.remainingDailyAllowance(
                dailyCapLinden: 0,
                todayOutflowLinden: 250
            )
        )
        XCTAssertEqual(
            LindenSpendGuardrailStore.remainingDailyAllowance(
                dailyCapLinden: 1_000,
                todayOutflowLinden: 350
            ),
            650
        )
        XCTAssertEqual(
            LindenSpendGuardrailStore.remainingDailyAllowance(
                dailyCapLinden: 1_000,
                todayOutflowLinden: 1_500
            ),
            0
        )
        XCTAssertEqual(LindenSpendGuardrailStore.parseNonNegativeInt(""), 0)
        XCTAssertEqual(LindenSpendGuardrailStore.parseNonNegativeInt("  "), 0)
        XCTAssertEqual(LindenSpendGuardrailStore.parseNonNegativeInt("1,250"), 1_250)
        XCTAssertEqual(LindenSpendGuardrailStore.parseNonNegativeInt("-50"), 0)
        XCTAssertEqual(LindenSpendGuardrailStore.parseNonNegativeInt("abc", fallback: 60), 60)
    }

    func testLedgerStorePersistsPerAccountPrunesOldDaysAndCapsRecords() {
        let suite = "linkpoint.test.spendLedgerStore"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let dayMs: Int64 = 86_400_000
        let entries = [
            LindenSpendLedgerEntry(
                id: -1,
                timestampMs: nowMs - 1_000,
                amount: 150,
                targetId: target,
                targetName: "Resident One"
            ),
            LindenSpendLedgerEntry(
                id: -2,
                timestampMs: nowMs - dayMs,
                amount: 200,
                targetId: target,
                targetName: "Yesterday"
            ),
            LindenSpendLedgerEntry(
                id: -3,
                timestampMs: nowMs - (3 * dayMs),
                amount: 999,
                targetId: target,
                targetName: "Three Days Ago"
            ),
            LindenSpendLedgerEntry(
                id: -4,
                timestampMs: nowMs,
                amount: 0,
                targetId: target,
                targetName: "Zero Amount"
            ),
        ]

        LindenSpendLedgerStore.save(
            entries,
            gridKey: "agni",
            name: "Alice Resident",
            nowMs: nowMs,
            timeZone: utc,
            defaults: defaults
        )

        let loadedAlice = LindenSpendLedgerStore.load(
            gridKey: "agni",
            name: "Alice Resident",
            nowMs: nowMs,
            timeZone: utc,
            defaults: defaults
        )
        XCTAssertEqual(loadedAlice.map(\.id), [-1, -2])

        // Account isolation and unscoped no-op.
        let loadedBob = LindenSpendLedgerStore.load(
            gridKey: "agni",
            name: "Bob Resident",
            nowMs: nowMs,
            timeZone: utc,
            defaults: defaults
        )
        XCTAssertTrue(loadedBob.isEmpty)
        XCTAssertTrue(
            LindenSpendLedgerStore.load(
                gridKey: nil,
                name: nil,
                nowMs: nowMs,
                timeZone: utc,
                defaults: defaults
            ).isEmpty
        )
        LindenSpendLedgerStore.save(
            entries,
            gridKey: " ",
            name: "",
            nowMs: nowMs,
            timeZone: utc,
            defaults: defaults
        )

        // Cap at maxEntries (200), keeping newest records.
        let overflowCount = LindenSpendLedgerStore.maxEntries + 35
        let overflow: [LindenSpendLedgerEntry] = (1 ... overflowCount).map { idx in
            let ageMs = Int64(overflowCount - idx) * 100
            return LindenSpendLedgerEntry(
                id: Int64(idx),
                timestampMs: nowMs - ageMs,
                amount: 10,
                targetId: target,
                targetName: "Vendor \(idx)"
            )
        }
        let pruned = LindenSpendLedgerStore.prune(overflow, nowMs: nowMs, timeZone: utc)
        XCTAssertEqual(pruned.count, LindenSpendLedgerStore.maxEntries)
        XCTAssertEqual(pruned.first?.id, Int64(overflowCount))
        XCTAssertEqual(pruned.last?.id, 36)
    }

    func testLedgerStoreDeduplicatesOptimisticSendAgainstSimulatorHistory() {
        let localFirst = LindenSpendLedgerEntry(
            id: -1,
            timestampMs: nowMs - 15_000,
            amount: 250,
            targetId: target,
            targetName: "Resident One"
        )
        let localSecond = LindenSpendLedgerEntry(
            id: -2,
            timestampMs: nowMs - 5_000,
            amount: 250,
            targetId: target,
            targetName: "Resident One"
        )
        let simFirst = LindenSpendLedgerEntry(
            id: 501,
            timestampMs: nowMs - 13_000,
            amount: 250,
            targetId: target,
            targetName: "Resident One"
        )

        // First simulator confirmation replaces only the closest optimistic send.
        let afterFirstSync = LindenSpendLedgerStore.reconcile(
            existing: [localFirst, localSecond],
            incoming: [simFirst],
            nowMs: nowMs,
            timeZone: utc
        )
        XCTAssertEqual(afterFirstSync.count, 2)
        XCTAssertEqual(
            LindenSpendGuardrailEvaluator.computeTodayOutflow(
                notices: afterFirstSync.map { $0.toPaymentNotice() },
                nowMs: nowMs,
                timeZone: utc
            ),
            500
        )

        // Repeated simulator sync with the same positive ID never double-counts.
        let afterRepeatSync = LindenSpendLedgerStore.reconcile(
            existing: afterFirstSync,
            incoming: [simFirst],
            nowMs: nowMs,
            timeZone: utc
        )
        XCTAssertEqual(afterRepeatSync.count, 2)
        XCTAssertEqual(
            LindenSpendGuardrailEvaluator.computeTodayOutflow(
                notices: afterRepeatSync.map { $0.toPaymentNotice() },
                nowMs: nowMs,
                timeZone: utc
            ),
            500
        )

        // Second simulator confirmation reconciles the remaining optimistic send.
        let simSecond = LindenSpendLedgerEntry(
            id: 502,
            timestampMs: nowMs - 4_000,
            amount: 250,
            targetId: target,
            targetName: "Resident One"
        )
        let afterSecondSync = LindenSpendLedgerStore.reconcile(
            existing: afterRepeatSync,
            incoming: [simFirst, simSecond],
            nowMs: nowMs,
            timeZone: utc
        )
        XCTAssertEqual(afterSecondSync.map(\.id).sorted(), [501, 502])
        XCTAssertEqual(
            LindenSpendGuardrailEvaluator.computeTodayOutflow(
                notices: afterSecondSync.map { $0.toPaymentNotice() },
                nowMs: nowMs,
                timeZone: utc
            ),
            500
        )
    }

    @MainActor
    func testCommerceInventoryStoreHydratesPreservesAcrossClearAndRecordsBuyObject() async {
        let suite = "linkpoint.test.commerceSpendLedger"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let fixedNowMs = nowMs
        let store = CommerceInventoryStore()
        store.spendLedgerDefaults = defaults
        store.spendLedgerClockMs = { fixedNowMs }
        store.bindSession(gridKey: "opensim", name: "Alice Resident", agentId: UUID())
        store.applyLindenBalance(2_000)
        store.onPayResident = { _, _, _ in }
        store.onBuyObject = { _, _, _, _, _ in .sent(destinationFolderId: UUID(), notice: nil) }

        let payResult = store.submitConfirmedPayment(
            target: .resident(id: target, name: "Vendor Owner"),
            amount: 300,
            isResident: true,
            ownerName: nil,
            description: "Tip",
            usingCustomInput: true,
            payPrice: nil
        )
        if case .sent = payResult {
            // Expected
        } else {
            XCTFail("Expected confirmed payment to succeed")
        }

        let objectId = UUID()
        let buyResult = await store.buyObject(
            objectId: objectId,
            localId: 42,
            saleType: 2,
            salePrice: 200,
            objectName: "Mesh Jacket"
        )
        if case .sent = buyResult {
            // Expected
        } else {
            XCTFail("Expected buyObject to succeed")
        }
        XCTAssertEqual(store.todaySpendOutflowLinden(nowMs: fixedNowMs, timeZone: utc), 500)

        // Incoming simulator history matching the L$300 transfer must not double-count.
        store.applyTransactionHistoryRecords([
            PaymentTransactionRecord(
                id: 9001,
                incoming: false,
                success: true,
                amount: 300,
                transactionType: PaymentValidator.transGift,
                counterpartId: target,
                counterpartIsGroup: false,
                itemDescription: "Tip",
                balanceAfter: 1_700,
                timestampMs: fixedNowMs + 1_000
            ),
        ])
        XCTAssertEqual(store.todaySpendOutflowLinden(nowMs: fixedNowMs, timeZone: utc), 500)

        // clearPaymentState (reconnect) preserves today's persisted spend.
        store.clearPaymentState()
        XCTAssertTrue(store.paymentNotices.isEmpty)
        XCTAssertEqual(store.todaySpendOutflowLinden(nowMs: fixedNowMs, timeZone: utc), 500)

        // Logout clears in-memory state; switching to Bob shows L$0; re-logging Alice restores L$500.
        store.resetForLogout()
        XCTAssertEqual(store.todaySpendOutflowLinden(nowMs: fixedNowMs, timeZone: utc), 0)

        store.bindSession(gridKey: "opensim", name: "Bob Resident", agentId: UUID())
        XCTAssertEqual(store.todaySpendOutflowLinden(nowMs: fixedNowMs, timeZone: utc), 0)

        let restartedStore = CommerceInventoryStore()
        restartedStore.spendLedgerDefaults = defaults
        restartedStore.spendLedgerClockMs = { fixedNowMs }
        restartedStore.bindSession(gridKey: "opensim", name: "Alice Resident", agentId: UUID())
        XCTAssertEqual(restartedStore.todaySpendOutflowLinden(nowMs: fixedNowMs, timeZone: utc), 500)
    }
}

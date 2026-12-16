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
}

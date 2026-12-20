import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests for `LindenSpendGateCoordinator`, `BuyLindenShortfallPolicy.paidGroupInviteOffer`,
/// and `CommerceInventoryStore.recordExternalOutgoingSpend`.
final class LindenSpendGateCoordinatorTests: XCTestCase {
    // 2025-12-25 12:00:00 UTC.
    private let fixedNowMs: Int64 = 1_766_664_000_000
    private let utc = TimeZone(secondsFromGMT: 0)!
    private let targetId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!

    private func outgoingNotice(
        id: Int64 = 1,
        amount: Int,
        targetId: UUID? = nil,
        targetName: String = "Vendor",
        timestampMs: Int64? = nil
    ) -> PaymentNotice {
        PaymentNotice(
            id: id,
            direction: .outgoing,
            status: .sent,
            targetId: targetId,
            targetName: targetName,
            isResident: false,
            ownerName: nil,
            amount: amount,
            description: "",
            simulatorMessage: "",
            balanceAfter: nil,
            timestampMs: timestampMs ?? fixedNowMs
        )
    }

    @MainActor
    func testBalanceValidationBlocksUnknownAndInsufficientWhenRequired() async {
        let coordinator = LindenSpendGateCoordinator(
            loadBiometricPreference: { BiometricPaymentGatePreference(enabled: false, thresholdLinden: 100) },
            biometricCapability: { .available },
            authenticateBiometric: { _ in .succeeded },
            nowMsProvider: { self.fixedNowMs },
            timeZone: utc
        )

        // Paid group join / buy land / payment require known balance.
        let unknownRequest = LindenSpendGateRequest(
            amountLinden: 250,
            currentBalance: nil,
            targetId: targetId,
            targetName: "Builders Group",
            ledger: [],
            config: LindenSpendGuardrailConfig(),
            acknowledged: false,
            requireKnownBalance: true
        )
        let unknownEval = coordinator.evaluate(unknownRequest)
        XCTAssertEqual(unknownEval.balanceStatus, .unknownBalance)
        XCTAssertFalse(unknownEval.canSubmit)
        let unknownOutcome = await coordinator.authorize(unknownRequest)
        if case .blocked(let message) = unknownOutcome {
            XCTAssertTrue(message.contains("unavailable"))
        } else {
            XCTFail("Expected .blocked for unknown balance, got \(unknownOutcome)")
        }

        // Insufficient balance blocks submission and reports shortfall.
        let shortRequest = LindenSpendGateRequest(
            amountLinden: 250,
            currentBalance: 100,
            targetId: targetId,
            targetName: "Builders Group",
            ledger: [],
            config: LindenSpendGuardrailConfig(),
            acknowledged: false,
            requireKnownBalance: true
        )
        let shortEval = coordinator.evaluate(shortRequest)
        XCTAssertEqual(shortEval.balanceStatus, .insufficient(available: 100, required: 250))
        XCTAssertEqual(shortEval.balanceStatus.shortfall, 150)
        XCTAssertFalse(shortEval.canSubmit)
        let shortOutcome = await coordinator.authorize(shortRequest)
        if case .blocked(let message) = shortOutcome {
            XCTAssertTrue(message.contains("Insufficient balance"))
        } else {
            XCTFail("Expected .blocked for insufficient balance, got \(shortOutcome)")
        }

        // Object buy allows unknown balance locally when requireKnownBalance is false.
        let objectUnknownRequest = LindenSpendGateRequest(
            amountLinden: 250,
            currentBalance: nil,
            targetId: targetId,
            targetName: "Mesh Jacket",
            ledger: [],
            config: LindenSpendGuardrailConfig(),
            acknowledged: false,
            requireKnownBalance: false
        )
        XCTAssertEqual(coordinator.evaluate(objectUnknownRequest).balanceStatus, .sufficient)
        let objectOutcome = await coordinator.authorize(objectUnknownRequest)
        XCTAssertEqual(objectOutcome, .authorized)
    }

    @MainActor
    func testHardBlockAndSoftWarningGuardrailsBlockUntilSatisfied() async {
        var authPromptCount = 0
        let coordinator = LindenSpendGateCoordinator(
            loadBiometricPreference: { BiometricPaymentGatePreference(enabled: true, thresholdLinden: 100) },
            biometricCapability: { .available },
            authenticateBiometric: { _ in
                authPromptCount += 1
                return .succeeded
            },
            nowMsProvider: { self.fixedNowMs },
            timeZone: utc
        )

        let ledger = [outgoingNotice(amount: 900)]
        let hardConfig = LindenSpendGuardrailConfig(dailyCapLinden: 1_000, mode: .hardBlock)
        let hardRequest = LindenSpendGateRequest(
            amountLinden: 200,
            currentBalance: 5_000,
            targetId: targetId,
            targetName: "Parcel Alpha",
            ledger: ledger,
            config: hardConfig,
            acknowledged: true,
            checkDuplicate: false
        )
        XCTAssertFalse(coordinator.evaluate(hardRequest).canSubmit)
        let hardOutcome = await coordinator.authorize(hardRequest)
        if case .blocked = hardOutcome {
            XCTAssertEqual(authPromptCount, 0, "Hard-blocked guardrail must stop before prompting biometrics")
        } else {
            XCTFail("Expected .blocked for hard-blocked guardrail, got \(hardOutcome)")
        }

        let softConfig = LindenSpendGuardrailConfig(dailyCapLinden: 1_000, mode: .softWarning)
        let unacknowledgedRequest = LindenSpendGateRequest(
            amountLinden: 200,
            currentBalance: 5_000,
            targetId: targetId,
            targetName: "Parcel Alpha",
            ledger: ledger,
            config: softConfig,
            acknowledged: false,
            checkDuplicate: false
        )
        XCTAssertFalse(coordinator.evaluate(unacknowledgedRequest).canSubmit)
        let unackOutcome = await coordinator.authorize(unacknowledgedRequest)
        if case .blocked = unackOutcome {
            XCTAssertEqual(authPromptCount, 0)
        } else {
            XCTFail("Expected .blocked for unacknowledged warning, got \(unackOutcome)")
        }

        let acknowledgedRequest = LindenSpendGateRequest(
            amountLinden: 200,
            currentBalance: 5_000,
            targetId: targetId,
            targetName: "Parcel Alpha",
            ledger: ledger,
            config: softConfig,
            acknowledged: true,
            checkDuplicate: false
        )
        XCTAssertTrue(coordinator.evaluate(acknowledgedRequest).canSubmit)
        let ackOutcome = await coordinator.authorize(acknowledgedRequest)
        XCTAssertEqual(ackOutcome, .authorized)
        XCTAssertEqual(authPromptCount, 1)
    }

    @MainActor
    func testBiometricCancellationFailureAndUnenrolledFallback() async {
        // Cancellation aborts submission with an inline message.
        let cancellingCoordinator = LindenSpendGateCoordinator(
            loadBiometricPreference: { BiometricPaymentGatePreference(enabled: true, thresholdLinden: 100) },
            biometricCapability: { .available },
            authenticateBiometric: { _ in .cancelled },
            nowMsProvider: { self.fixedNowMs },
            timeZone: utc
        )
        let request = LindenSpendGateRequest(
            amountLinden: 150,
            currentBalance: 1_000,
            targetId: targetId,
            targetName: "Mesh Lamp",
            ledger: [],
            config: LindenSpendGuardrailConfig(),
            acknowledged: false
        )
        XCTAssertTrue(cancellingCoordinator.evaluate(request).requiresBiometricPrompt)
        let cancelledOutcome = await cancellingCoordinator.authorize(request)
        if case .cancelled(let message) = cancelledOutcome {
            XCTAssertTrue(message.contains("cancelled"))
        } else {
            XCTFail("Expected .cancelled, got \(cancelledOutcome)")
        }
        XCTAssertFalse(cancellingCoordinator.isAuthorizing)

        // Biometric failure returns .failed with error detail.
        let failingCoordinator = LindenSpendGateCoordinator(
            loadBiometricPreference: { BiometricPaymentGatePreference(enabled: true, thresholdLinden: 100) },
            biometricCapability: { .available },
            authenticateBiometric: { _ in .failed("Biometry is locked out.") },
            nowMsProvider: { self.fixedNowMs },
            timeZone: utc
        )
        let failedOutcome = await failingCoordinator.authorize(request)
        XCTAssertEqual(failedOutcome, .failed("Biometric confirmation failed: Biometry is locked out."))

        // Unenrolled device preserves clean fallback so user is never dead-ended.
        let unenrolledCoordinator = LindenSpendGateCoordinator(
            loadBiometricPreference: { BiometricPaymentGatePreference(enabled: true, thresholdLinden: 100) },
            biometricCapability: { .noneEnrolled },
            authenticateBiometric: { _ in
                XCTFail("Should not invoke prompt when device has no enrolled biometrics")
                return .cancelled
            },
            nowMsProvider: { self.fixedNowMs },
            timeZone: utc
        )
        let fallbackEval = unenrolledCoordinator.evaluate(request)
        XCTAssertEqual(fallbackEval.biometricDecision, .fallbackUnavailable(.noneEnrolled))
        XCTAssertFalse(fallbackEval.requiresBiometricPrompt)
        let fallbackOutcome = await unenrolledCoordinator.authorize(request)
        XCTAssertEqual(fallbackOutcome, .authorized)
    }

    @MainActor
    func testInvalidateDuringBiometricAuthDropsStaleCallback() async {
        var resumeAuth: CheckedContinuation<BiometricPaymentAuthResult, Never>?
        let coordinator = LindenSpendGateCoordinator(
            loadBiometricPreference: { BiometricPaymentGatePreference(enabled: true, thresholdLinden: 50) },
            biometricCapability: { .available },
            authenticateBiometric: { _ in
                await withCheckedContinuation { continuation in
                    resumeAuth = continuation
                }
            },
            nowMsProvider: { self.fixedNowMs },
            timeZone: utc
        )

        let request = LindenSpendGateRequest(
            amountLinden: 500,
            currentBalance: 2_000,
            targetId: targetId,
            targetName: "Sunset Parcel",
            ledger: [],
            config: LindenSpendGuardrailConfig(),
            acknowledged: false
        )

        let task = Task { @MainActor in
            await coordinator.authorize(request)
        }

        // Wait until the coordinator enters the biometric prompt.
        for _ in 0 ..< 20 where resumeAuth == nil {
            await Task.yield()
        }
        XCTAssertNotNil(resumeAuth)
        XCTAssertTrue(coordinator.isAuthorizing)

        // Sheet dismisses while biometric prompt is still up.
        coordinator.invalidate()
        XCTAssertFalse(coordinator.isAuthorizing)

        // Late biometric success arrives after dismissal — must be dropped as .stale.
        resumeAuth?.resume(returning: .succeeded)
        let outcome = await task.value
        XCTAssertEqual(outcome, .stale)
    }

    @MainActor
    func testRecordExternalOutgoingSpendUpdatesPersistedLedgerAndDailyOutflow() {
        let suite = "linkpoint.test.externalOutgoingSpend.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let fixedNow = fixedNowMs
        let store = CommerceInventoryStore()
        store.spendLedgerDefaults = defaults
        store.spendLedgerClockMs = { fixedNow }
        store.bindSession(gridKey: "agni", name: "Dana Resident", agentId: UUID())
        XCTAssertEqual(store.todaySpendOutflowLinden(nowMs: fixedNow, timeZone: utc), 0)

        // Confirmed land purchase records outflow immediately.
        store.recordExternalOutgoingSpend(
            amount: 1_200,
            targetId: nil,
            targetName: "Oceanfront Parcel",
            isResident: false,
            timestampMs: fixedNow
        )
        XCTAssertEqual(store.todaySpendOutflowLinden(nowMs: fixedNow, timeZone: utc), 1_200)
        XCTAssertEqual(store.persistedSpendLedger.count, 1)

        // Confirmed paid group join adds to today's cumulative outflow.
        let groupId = UUID()
        store.recordExternalOutgoingSpend(
            amount: 350,
            targetId: groupId,
            targetName: "Creators Guild",
            isResident: false,
            timestampMs: fixedNow + 5_000
        )
        XCTAssertEqual(store.todaySpendOutflowLinden(nowMs: fixedNow, timeZone: utc), 1_550)
        XCTAssertEqual(store.persistedSpendLedger.count, 2)

        // Non-positive amounts are ignored.
        store.recordExternalOutgoingSpend(
            amount: 0,
            targetId: groupId,
            targetName: "Free Group",
            isResident: false,
            timestampMs: fixedNow + 6_000
        )
        XCTAssertEqual(store.persistedSpendLedger.count, 2)

        // Persisted ledger survives store restart for the same account.
        let reloaded = CommerceInventoryStore()
        reloaded.spendLedgerDefaults = defaults
        reloaded.spendLedgerClockMs = { fixedNow }
        reloaded.bindSession(gridKey: "agni", name: "Dana Resident", agentId: UUID())
        XCTAssertEqual(reloaded.todaySpendOutflowLinden(nowMs: fixedNow, timeZone: utc), 1_550)
    }

    func testPaidGroupInviteShortfallOffer() {
        let validURL = "https://secondlife.com/my/lindex/buy.php"
        let offer = BuyLindenShortfallPolicy.paidGroupInviteOffer(
            fee: 250,
            balance: 100,
            rawBuyCurrencyURL: validURL
        )
        XCTAssertNotNil(offer)
        XCTAssertEqual(offer?.placement, .paidGroupInviteShortfall)
        XCTAssertEqual(offer?.accessibilityIdentifier, "paid_group_invite_buy_l_button")

        // Sufficient balance or unknown balance produces no shortfall offer.
        XCTAssertNil(BuyLindenShortfallPolicy.paidGroupInviteOffer(
            fee: 250,
            balance: 250,
            rawBuyCurrencyURL: validURL
        ))
        XCTAssertNil(BuyLindenShortfallPolicy.paidGroupInviteOffer(
            fee: 250,
            balance: nil,
            rawBuyCurrencyURL: validURL
        ))
        XCTAssertNil(BuyLindenShortfallPolicy.paidGroupInviteOffer(
            fee: 250,
            balance: 100,
            rawBuyCurrencyURL: nil
        ))
    }
}

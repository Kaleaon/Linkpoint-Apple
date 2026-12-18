import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LindenPaymentHistoryTests: XCTestCase {
    // 2026-06-15 12:00:00 UTC
    private let fixedNowMs: Int64 = 1_781_524_800_000
    private let dayMs: Int64 = 86_400_000
    private let utc = TimeZone(secondsFromGMT: 0)!

    private func makeTempFileStore() -> (AccountFileStore, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-payment-history-test-\(UUID().uuidString)", isDirectory: true)
        let store = AccountFileStore(
            category: LindenPaymentHistoryStore.category,
            sanitizationPolicy: LindenPaymentHistoryStore.sanitizationPolicy,
            rootDirectory: root
        )
        return (store, root)
    }

    private func makeNotice(
        id: Int64,
        direction: PaymentDirection = .outgoing,
        status: PaymentStatus = .confirmed,
        targetId: UUID? = UUID(),
        targetName: String = "Vendor Resident",
        isResident: Bool = true,
        ownerName: String? = nil,
        amount: Int = 100,
        description: String = "Purchase",
        simulatorMessage: String = "",
        balanceAfter: Int? = 900,
        timestampMs: Int64? = nil
    ) -> PaymentNotice {
        PaymentNotice(
            id: id,
            direction: direction,
            status: status,
            targetId: targetId,
            targetName: targetName,
            isResident: isResident,
            ownerName: ownerName,
            amount: amount,
            description: description,
            simulatorMessage: simulatorMessage,
            balanceAfter: balanceAfter,
            timestampMs: timestampMs ?? fixedNowMs
        )
    }

    // MARK: - Persistence Round-Trips & Account/Grid Isolation

    func testPersistenceRoundTripsIncomingOutgoingAndSystemNotices() {
        let (fileStore, tempRoot) = makeTempFileStore()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let residentId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let objectId = UUID(uuidString: "66666666-7777-8888-9999-aaaaaaaaaaaa")!

        let notices = [
            makeNotice(
                id: 103,
                direction: .incoming,
                status: .received,
                targetId: residentId,
                targetName: "Buyer Resident",
                isResident: true,
                amount: 450,
                description: "Mesh jacket sale",
                balanceAfter: 1_450,
                timestampMs: fixedNowMs
            ),
            makeNotice(
                id: 102,
                direction: .outgoing,
                status: .confirmed,
                targetId: objectId,
                targetName: "Coffee Vendor",
                isResident: false,
                ownerName: "Barista Resident",
                amount: 50,
                description: "Latte",
                balanceAfter: 1_000,
                timestampMs: fixedNowMs - 60_000
            ),
            makeNotice(
                id: 101,
                direction: .system,
                status: .received,
                targetId: nil,
                targetName: "Weekly Stipend",
                isResident: false,
                amount: 300,
                description: "Weekly Stipend",
                balanceAfter: 1_050,
                timestampMs: fixedNowMs - 120_000
            ),
        ]

        XCTAssertTrue(
            LindenPaymentHistoryStore.save(
                notices,
                gridKey: "opensim",
                name: "Alice Resident",
                nowMs: fixedNowMs,
                timeZone: utc,
                fileStore: fileStore
            )
        )

        let loaded = LindenPaymentHistoryStore.load(
            gridKey: "opensim",
            name: "Alice Resident",
            nowMs: fixedNowMs,
            timeZone: utc,
            fileStore: fileStore
        )
        XCTAssertEqual(loaded, notices)
    }

    func testAccountAndGridIsolationAndPathSanitization() {
        let (fileStore, tempRoot) = makeTempFileStore()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let aliceAgni = [makeNotice(id: 1, targetName: "Alice Agni", amount: 100)]
        let bobAgni = [makeNotice(id: 2, targetName: "Bob Agni", amount: 200)]
        let aliceOsgrid = [makeNotice(id: 3, targetName: "Alice OSGrid", amount: 300)]

        XCTAssertTrue(
            LindenPaymentHistoryStore.save(
                aliceAgni,
                gridKey: "agni",
                name: "Alice Resident",
                nowMs: fixedNowMs,
                timeZone: utc,
                fileStore: fileStore
            )
        )
        XCTAssertTrue(
            LindenPaymentHistoryStore.save(
                bobAgni,
                gridKey: "agni",
                name: "Bob Resident",
                nowMs: fixedNowMs,
                timeZone: utc,
                fileStore: fileStore
            )
        )
        XCTAssertTrue(
            LindenPaymentHistoryStore.save(
                aliceOsgrid,
                gridKey: "osgrid",
                name: "Alice Resident",
                nowMs: fixedNowMs,
                timeZone: utc,
                fileStore: fileStore
            )
        )

        XCTAssertEqual(
            LindenPaymentHistoryStore.load(
                gridKey: "agni",
                name: "Alice Resident",
                nowMs: fixedNowMs,
                timeZone: utc,
                fileStore: fileStore
            ),
            aliceAgni
        )
        XCTAssertEqual(
            LindenPaymentHistoryStore.load(
                gridKey: "agni",
                name: "Bob Resident",
                nowMs: fixedNowMs,
                timeZone: utc,
                fileStore: fileStore
            ),
            bobAgni
        )
        XCTAssertEqual(
            LindenPaymentHistoryStore.load(
                gridKey: "osgrid",
                name: "Alice Resident",
                nowMs: fixedNowMs,
                timeZone: utc,
                fileStore: fileStore
            ),
            aliceOsgrid
        )

        // Blank scope never writes or loads a shared fallback bucket.
        XCTAssertFalse(
            LindenPaymentHistoryStore.save(
                aliceAgni,
                gridKey: "  ",
                name: "Alice Resident",
                nowMs: fixedNowMs,
                timeZone: utc,
                fileStore: fileStore
            )
        )
        XCTAssertTrue(
            LindenPaymentHistoryStore.load(
                gridKey: "agni",
                name: "",
                nowMs: fixedNowMs,
                timeZone: utc,
                fileStore: fileStore
            ).isEmpty
        )

        // Path traversal characters stay strictly contained under the category directory.
        let categoryDir = fileStore.categoryDirectory()!
        let traversalURL = fileStore.fileURL(
            fileName: LindenPaymentHistoryStore.fileName,
            gridKey: "../../etc",
            name: "../passwd\\evil"
        )
        XCTAssertNotNil(traversalURL)
        XCTAssertTrue(AccountFileStore.isContained(traversalURL!, within: categoryDir))
    }

    // MARK: - Reconciliation & Retention Pruning

    func testReconcileDeduplicatesOptimisticSendAndPreservesMetadata() {
        let vendorId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let optimistic = makeNotice(
            id: -1,
            direction: .outgoing,
            status: .sent,
            targetId: vendorId,
            targetName: "Coffee Vendor",
            isResident: false,
            ownerName: "Barista Resident",
            amount: 250,
            description: "Espresso",
            balanceAfter: 750,
            timestampMs: fixedNowMs
        )
        let incomingConfirmed = makeNotice(
            id: 5001,
            direction: .outgoing,
            status: .confirmed,
            targetId: vendorId,
            targetName: "",
            isResident: false,
            ownerName: nil,
            amount: 250,
            description: "",
            balanceAfter: 745,
            timestampMs: fixedNowMs + 2_000
        )

        let reconciled = LindenPaymentHistoryStore.reconcile(
            existing: [optimistic],
            incoming: [incomingConfirmed],
            nowMs: fixedNowMs + 2_000,
            timeZone: utc
        )
        XCTAssertEqual(reconciled.count, 1)
        XCTAssertEqual(reconciled[0].id, 5001)
        XCTAssertEqual(reconciled[0].status, .confirmed)
        XCTAssertEqual(reconciled[0].targetName, "Coffee Vendor")
        XCTAssertEqual(reconciled[0].ownerName, "Barista Resident")
        XCTAssertEqual(reconciled[0].description, "Espresso")
        XCTAssertEqual(reconciled[0].balanceAfter, 745)

        // Repeat simulator delivery with the same positive ID updates in place without duplicating.
        let repeated = LindenPaymentHistoryStore.reconcile(
            existing: reconciled,
            incoming: [incomingConfirmed],
            nowMs: fixedNowMs + 3_000,
            timeZone: utc
        )
        XCTAssertEqual(repeated.count, 1)
        XCTAssertEqual(repeated[0].id, 5001)
    }

    func testRetentionPrunesOlderThan90DaysAndCapsAt1000Entries() {
        let withinWindow = makeNotice(id: 1, timestampMs: fixedNowMs - 89 * dayMs)
        let tooOld = makeNotice(id: 2, timestampMs: fixedNowMs - 91 * dayMs)
        let prunedByAge = LindenPaymentHistoryStore.prune(
            [withinWindow, tooOld],
            nowMs: fixedNowMs,
            timeZone: utc
        )
        XCTAssertEqual(prunedByAge.map(\.id), [1])

        let bulk: [PaymentNotice] = (1 ... 1_050).map { index in
            makeNotice(
                id: Int64(index),
                amount: index,
                timestampMs: fixedNowMs - Int64(1_050 - index) * 1_000
            )
        }
        let capped = LindenPaymentHistoryStore.prune(bulk, nowMs: fixedNowMs, timeZone: utc)
        XCTAssertEqual(capped.count, LindenPaymentHistoryStore.maxEntries)
        XCTAssertEqual(capped.first?.id, 1_050)
        XCTAssertEqual(capped.last?.id, 51)
    }

    // MARK: - CommerceInventoryStore Lifecycle Integration

    @MainActor
    func testCommerceInventoryStoreHydratesPreservesOnLogoutAndIsolatesAccounts() {
        let (fileStore, tempRoot) = makeTempFileStore()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let suiteName = "linkpoint.payment.history.lifecycle.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let vendorId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let buyerId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

        let store = CommerceInventoryStore()
        store.spendLedgerDefaults = defaults
        store.spendLedgerClockMs = { self.fixedNowMs }
        store.paymentHistoryFileStore = fileStore
        store.bindSession(gridKey: "opensim", name: "Alice Resident", agentId: UUID())
        store.applyLindenBalance(1_000)
        store.onPayResident = { _, _, _ in }

        let submitResult = store.submitConfirmedPayment(
            target: .resident(id: vendorId, name: "Vendor Resident"),
            amount: 200,
            isResident: true,
            ownerName: nil,
            description: "Store rent",
            usingCustomInput: true,
            payPrice: nil
        )
        guard case .sent = submitResult else {
            XCTFail("Expected confirmed payment to send")
            return
        }
        XCTAssertEqual(store.paymentNotices.count, 1)
        XCTAssertEqual(store.paymentNotices[0].status, .sent)

        // Simulator confirms outgoing send and delivers an incoming sale + system stipend.
        store.applyKnownAgentNames([
            vendorId: "Vendor Resident",
            buyerId: "Buyer Resident",
        ])
        store.applyTransactionHistoryRecords([
            PaymentTransactionRecord(
                id: 8001,
                incoming: false,
                success: true,
                amount: 200,
                transactionType: PaymentValidator.transGift,
                counterpartId: vendorId,
                counterpartIsGroup: false,
                itemDescription: "Store rent",
                balanceAfter: 800,
                timestampMs: fixedNowMs + 1_000
            ),
            PaymentTransactionRecord(
                id: 8002,
                incoming: true,
                success: true,
                amount: 500,
                transactionType: PaymentValidator.transGift,
                counterpartId: buyerId,
                counterpartIsGroup: false,
                itemDescription: "Jacket purchase",
                balanceAfter: 1_300,
                timestampMs: fixedNowMs + 2_000
            ),
            PaymentTransactionRecord(
                id: 8003,
                incoming: true,
                success: true,
                amount: 300,
                transactionType: PaymentValidator.transGift,
                counterpartId: nil,
                counterpartIsGroup: false,
                itemDescription: "Weekly Stipend",
                balanceAfter: 1_600,
                timestampMs: fixedNowMs + 3_000
            ),
        ])

        XCTAssertEqual(store.paymentNotices.count, 3)
        XCTAssertEqual(store.paymentNotices.map(\.id), [8003, 8002, 8001])
        XCTAssertEqual(store.paymentNotices[2].status, .confirmed)
        XCTAssertEqual(store.paymentNotices[2].balanceAfter, 800)

        // clearPaymentState and resetForLogout clear in-memory notices but preserve disk file.
        store.clearPaymentState()
        XCTAssertTrue(store.paymentNotices.isEmpty)
        store.resetForLogout()
        XCTAssertTrue(store.paymentNotices.isEmpty)

        // Logging into a different account sees zero rows from Alice.
        store.bindSession(gridKey: "opensim", name: "Bob Resident", agentId: UUID())
        XCTAssertTrue(store.paymentNotices.isEmpty)

        // Re-logging into Alice restores all 3 persisted transactions immediately.
        store.resetForLogout()
        store.bindSession(gridKey: "opensim", name: "Alice Resident", agentId: UUID())
        XCTAssertEqual(store.paymentNotices.map(\.id), [8003, 8002, 8001])
        XCTAssertEqual(store.paymentNotices.map(\.direction), [.system, .incoming, .outgoing])

        // Spend guardrail ledger still reflects today's L$200 outgoing spend without double-counting.
        XCTAssertEqual(store.todaySpendOutflowLinden(nowMs: fixedNowMs, timeZone: utc), 200)
    }

    // MARK: - Filtering & Totals

    func testFilteringAndTotalsCalculations() {
        let notices = [
            makeNotice(
                id: 1,
                direction: .incoming,
                status: .received,
                targetName: "Alice Buyer",
                amount: 500,
                description: "Skybox sale"
            ),
            makeNotice(
                id: 2,
                direction: .outgoing,
                status: .confirmed,
                targetName: "Rent Box",
                amount: 150,
                description: "Weekly tier"
            ),
            makeNotice(
                id: 3,
                direction: .outgoing,
                status: .failed,
                targetName: "Broken Vendor",
                amount: 999,
                description: "",
                simulatorMessage: "Insufficient funds"
            ),
            makeNotice(
                id: 4,
                direction: .system,
                status: .received,
                targetId: nil,
                targetName: "Stipend",
                amount: 300,
                description: "Stipend"
            ),
        ]

        // All notices: Received = 500, Paid = 150 (failed 999 and system 300 excluded), Net = +350.
        let allTotals = PaymentHistoryLogic.totals(for: notices)
        XCTAssertEqual(allTotals.receivedLinden, 500)
        XCTAssertEqual(allTotals.paidLinden, 150)
        XCTAssertEqual(allTotals.netLinden, 350)
        XCTAssertEqual(PaymentHistoryLogic.formatSignedNetLinden(allTotals.netLinden), "+L$ 350")
        XCTAssertEqual(PaymentHistoryLogic.formatSignedNetLinden(-40), "-L$ 40")
        XCTAssertEqual(PaymentHistoryLogic.formatSignedNetLinden(0), "L$ 0")

        // Direction chip: Incoming
        let incomingOnly = PaymentHistoryLogic.filter(
            notices,
            using: PaymentHistoryFilter(direction: .incoming)
        )
        XCTAssertEqual(incomingOnly.map(\.id), [1])
        XCTAssertEqual(PaymentHistoryLogic.totals(for: incomingOnly), PaymentHistoryTotals(receivedLinden: 500, paidLinden: 0))

        // Direction chip: Outgoing
        let outgoingOnly = PaymentHistoryLogic.filter(
            notices,
            using: PaymentHistoryFilter(direction: .outgoing)
        )
        XCTAssertEqual(outgoingOnly.map(\.id), [2, 3])
        XCTAssertEqual(PaymentHistoryLogic.totals(for: outgoingOnly), PaymentHistoryTotals(receivedLinden: 0, paidLinden: 150))

        // Direction chip: System
        let systemOnly = PaymentHistoryLogic.filter(
            notices,
            using: PaymentHistoryFilter(direction: .system)
        )
        XCTAssertEqual(systemOnly.map(\.id), [4])

        // Failed-only toggle
        let failedOnly = PaymentHistoryLogic.filter(
            notices,
            using: PaymentHistoryFilter(failedOnly: true)
        )
        XCTAssertEqual(failedOnly.map(\.id), [3])
        XCTAssertEqual(PaymentHistoryLogic.totals(for: failedOnly), PaymentHistoryTotals(receivedLinden: 0, paidLinden: 0))

        // Search matching counterpart, description, and simulatorMessage (case-insensitive)
        XCTAssertEqual(
            PaymentHistoryLogic.filter(notices, using: PaymentHistoryFilter(searchQuery: "alice")).map(\.id),
            [1]
        )
        XCTAssertEqual(
            PaymentHistoryLogic.filter(notices, using: PaymentHistoryFilter(searchQuery: "TIER")).map(\.id),
            [2]
        )
        XCTAssertEqual(
            PaymentHistoryLogic.filter(notices, using: PaymentHistoryFilter(searchQuery: "insufficient")).map(\.id),
            [3]
        )
    }

    // MARK: - RFC 4180 CSV Export & Formula Escaping

    func testCSVExportFormatsColumnsAndEscapesQuotesCommasNewlinesAndFormulas() {
        let notices = [
            makeNotice(
                id: 10,
                direction: .incoming,
                status: .received,
                targetName: "Buyer, \"VIP\"",
                amount: 250,
                description: "Line 1\nLine 2",
                balanceAfter: 1_250,
                timestampMs: fixedNowMs
            ),
            makeNotice(
                id: 11,
                direction: .outgoing,
                status: .confirmed,
                targetName: "=HYPERLINK(\"http://evil\")",
                amount: 75,
                description: "+SUM(A1:A2)",
                balanceAfter: 1_175,
                timestampMs: fixedNowMs - 60_000
            ),
            makeNotice(
                id: 12,
                direction: .outgoing,
                status: .failed,
                targetName: "-1+1",
                amount: 40,
                description: "",
                simulatorMessage: "@CMD",
                balanceAfter: nil,
                timestampMs: fixedNowMs - 120_000
            ),
        ]

        let csv = PaymentHistoryCSVExporter.exportCSV(notices: notices)
        let expected = [
            PaymentHistoryCSVExporter.headerRow,
            "2026-06-15T12:00:00Z,incoming,received,\"Buyer, \"\"VIP\"\"\",250,1250,\"Line 1\nLine 2\"",
            "2026-06-15T11:59:00Z,outgoing,confirmed,\"'=HYPERLINK(\"\"http://evil\"\")\",-75,1175,'+SUM(A1:A2)",
            "2026-06-15T11:58:00Z,outgoing,failed,'-1+1,-40,,'@CMD",
        ].joined(separator: "\r\n") + "\r\n"

        XCTAssertEqual(csv, expected)
        XCTAssertEqual(PaymentHistoryCSVExporter.neutralizeFormulaPrefix(" =1+1"), "' =1+1")
        XCTAssertEqual(PaymentHistoryCSVExporter.neutralizeFormulaPrefix("\t=1+1"), "'\t=1+1")
        XCTAssertEqual(PaymentHistoryCSVExporter.neutralizeFormulaPrefix("Normal Resident"), "Normal Resident")
    }
}

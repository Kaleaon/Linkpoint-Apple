import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class GroupLandMoneyTests: XCTestCase {
    private struct TestError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    // MARK: - Power Bit & Membership Contribution

    func testAccountingAccountablePowerBitAndMembershipGating() {
        XCTAssertEqual(GroupAdminPowers.accountingAccountable, 1 << 40)
        XCTAssertEqual(GroupMembership.accountingAccountablePowerBit, 1 << 40)

        let groupId = UUID()
        let regularMember = GroupMembership(
            id: groupId,
            name: "Builders",
            acceptNotices: true,
            powers: 0,
            contribution: 512
        )
        XCTAssertFalse(regularMember.canViewAccounting)
        XCTAssertEqual(regularMember.contribution, 512)

        let accountant = GroupMembership(
            id: groupId,
            name: "Builders",
            acceptNotices: true,
            powers: GroupAdminPowers.accountingAccountable,
            contribution: -100
        )
        XCTAssertTrue(accountant.canViewAccounting)
        XCTAssertEqual(accountant.contribution, 0)
    }

    // MARK: - GroupOwnedParcelRow Coordinates & Display

    func testGroupOwnedParcelRowConvertsGlobalCoordinatesToLocalDisplay() {
        let groupId = UUID()
        // Region origin (1000 * 256, 1000 * 256) + local (128, 64, 25)
        let parcel = GroupOwnedParcelRow(
            ownerId: groupId,
            name: "  Main Sandbox  ",
            description: "Public build area",
            actualArea: 4096,
            billableArea: 4096,
            flags: 0,
            globalX: 256_128.0,
            globalY: 256_064.0,
            globalZ: 25.0,
            simName: "  Ahern  ",
            snapshotId: nil,
            dwell: 12.5,
            price: 0
        )

        XCTAssertEqual(parcel.name, "Main Sandbox")
        XCTAssertEqual(parcel.simName, "Ahern")
        XCTAssertEqual(parcel.actualArea, 4096)
        XCTAssertTrue(parcel.directoryCoords.hasPosition)
        XCTAssertEqual(Int(parcel.directoryCoords.localX), 128)
        XCTAssertEqual(Int(parcel.directoryCoords.localY), 64)
        XCTAssertEqual(Int(parcel.directoryCoords.localZ), 25)
        XCTAssertEqual(parcel.locationDisplay, "Ahern (128, 64, 25)")

        let zeroCoordsParcel = GroupOwnedParcelRow(
            ownerId: groupId,
            name: "Unknown Spot",
            actualArea: -16,
            globalX: 0,
            globalY: 0,
            globalZ: 0,
            simName: "Sandbox"
        )
        XCTAssertEqual(zeroCoordsParcel.actualArea, 0)
        XCTAssertFalse(zeroCoordsParcel.directoryCoords.hasPosition)
        XCTAssertEqual(zeroCoordsParcel.locationDisplay, "Sandbox")
    }

    // MARK: - GroupLandQuotaSummary

    func testGroupLandQuotaSummaryComputesAvailableAndOverLimitDeficit() {
        let groupId = UUID()
        let parcels = [
            GroupOwnedParcelRow(ownerId: groupId, name: "North", actualArea: 1024),
            GroupOwnedParcelRow(ownerId: groupId, name: "South", actualArea: 2048),
        ]
        let members = [
            GroupMemberRow(
                id: UUID(),
                groupId: groupId,
                name: "Alice",
                title: "Owner",
                onlineStatus: "Online",
                isOnline: true,
                contribution: 2048,
                agentPowers: GroupAdminPowers.accountingAccountable,
                isOwner: true
            ),
            GroupMemberRow(
                id: UUID(),
                groupId: groupId,
                name: "Bob",
                title: "Member",
                onlineStatus: "Offline",
                isOnline: false,
                contribution: 2048,
                agentPowers: 0,
                isOwner: false
            ),
        ]
        let membership = GroupMembership(
            id: groupId,
            name: "Builders",
            acceptNotices: true,
            powers: GroupAdminPowers.accountingAccountable,
            contribution: 2048
        )

        let healthy = GroupLandQuotaSummary.compute(
            parcels: parcels,
            members: members,
            membership: membership,
            maxAvailableContribution: 4096
        )
        XCTAssertEqual(healthy.totalLandInUse, 3072)
        XCTAssertEqual(healthy.totalContribution, 4096)
        XCTAssertEqual(healthy.yourContribution, 2048)
        XCTAssertEqual(healthy.landAvailable, 1024)
        XCTAssertFalse(healthy.isOverLimit)
        XCTAssertEqual(healthy.overLimitDeficit, 0)
        XCTAssertEqual(healthy.maxAvailableContribution, 4096)

        let overLimitParcels = [
            GroupOwnedParcelRow(ownerId: groupId, name: "Huge Parcel", actualArea: 6144),
        ]
        let overLimit = GroupLandQuotaSummary.compute(
            parcels: overLimitParcels,
            members: members,
            membership: membership,
            maxAvailableContribution: nil
        )
        XCTAssertEqual(overLimit.totalLandInUse, 6144)
        XCTAssertEqual(overLimit.totalContribution, 4096)
        XCTAssertEqual(overLimit.landAvailable, 0)
        XCTAssertTrue(overLimit.isOverLimit)
        XCTAssertEqual(overLimit.overLimitDeficit, 2048)
    }

    // MARK: - GroupContributionValidation

    func testGroupContributionValidationEnforcesBoundsAndFormatting() {
        if case .invalid = GroupContributionValidation.validate(rawText: "", maxAvailableContribution: 1024) {
            // Expected
        } else {
            XCTFail("Empty string must be rejected")
        }

        if case .invalid = GroupContributionValidation.validate(rawText: "abc", maxAvailableContribution: 1024) {
            // Expected
        } else {
            XCTFail("Non-numeric text must be rejected")
        }

        if case .invalid = GroupContributionValidation.validate(rawText: "-512", maxAvailableContribution: 1024) {
            // Expected
        } else {
            XCTFail("Negative contribution must be rejected")
        }

        if case .invalid = GroupContributionValidation.validate(rawText: "2048", maxAvailableContribution: 1024) {
            // Expected
        } else {
            XCTFail("Contribution above maxAvailableContribution must be rejected")
        }

        if case .invalid = GroupContributionValidation.validate(
            rawText: "\(GroupContributionValidation.absoluteUpperBound + 1)",
            maxAvailableContribution: nil
        ) {
            // Expected
        } else {
            XCTFail("Contribution above absoluteUpperBound must be rejected")
        }

        XCTAssertEqual(
            GroupContributionValidation.validate(rawText: "  0  ", maxAvailableContribution: 1024),
            .valid(0)
        )
        XCTAssertEqual(
            GroupContributionValidation.validate(rawText: "1024", maxAvailableContribution: 1024),
            .valid(1024)
        )
        XCTAssertEqual(
            GroupContributionValidation.validate(rawText: "4096", maxAvailableContribution: nil),
            .valid(4096)
        )
    }

    // MARK: - Accounting Snapshot Calculations

    func testGroupAccountSnapshotsComputeTotalsAndNetBalance() {
        let groupId = UUID()
        let summary = GroupAccountSummarySnapshot(
            groupId: groupId,
            intervalDays: 7,
            currentInterval: 0,
            startDate: "2026-12-14",
            balance: 1500,
            totalCredits: 2200,
            totalDebits: 700,
            objectTaxCurrent: 10,
            lightTaxCurrent: 5,
            landTaxCurrent: 20,
            groupTaxCurrent: 15,
            parcelDirFeeCurrent: 30,
            objectTaxEstimate: 12,
            lightTaxEstimate: 6,
            landTaxEstimate: 24,
            groupTaxEstimate: 18,
            parcelDirFeeEstimate: 30,
            nonExemptMembers: 4,
            lastTaxDate: "2026-12-08",
            taxDate: "2026-12-15"
        )
        XCTAssertEqual(summary.currentTotalTax, 80)
        XCTAssertEqual(summary.estimatedTotalTax, 90)
        XCTAssertEqual(summary.netBalance, 1500)

        let details = GroupAccountDetailsSnapshot(
            groupId: groupId,
            intervalDays: 7,
            currentInterval: 0,
            startDate: "2026-12-14",
            items: [
                GroupAccountDetailRow(description: "Parcel Directory Fee", amount: -30),
                GroupAccountDetailRow(description: "Object Sale", amount: 500),
            ]
        )
        XCTAssertEqual(details.totalAmount, 470)

        let transactions = GroupAccountTransactionsSnapshot(
            groupId: groupId,
            intervalDays: 7,
            currentInterval: 0,
            startDate: "2026-12-14",
            items: [
                GroupAccountTransactionRow(
                    time: "2026-12-14 10:00",
                    user: "Buyer One",
                    typeCode: 5008,
                    item: "Mesh Chair",
                    amount: 250
                ),
                GroupAccountTransactionRow(
                    time: "2026-12-14 11:00",
                    user: "Buyer Two",
                    typeCode: 5008,
                    item: "Mesh Table",
                    amount: 350
                ),
            ]
        )
        XCTAssertEqual(transactions.totalAmount, 600)
    }

    // MARK: - LinkpointBaseCapabilities

    func testCapabilitiesExposeGroupLandAndAccountingFlags() {
        let defaultCaps = LinkpointBaseCapabilities()
        XCTAssertFalse(defaultCaps.groupLandParcels)
        XCTAssertFalse(defaultCaps.groupLandContribution)
        XCTAssertFalse(defaultCaps.groupAccounting)

        let liveCaps = LinkpointBaseCapabilities.allLive
        XCTAssertTrue(liveCaps.groupLandParcels)
        XCTAssertTrue(liveCaps.groupLandContribution)
        XCTAssertTrue(liveCaps.groupAccounting)
    }

    // MARK: - SocialChatStore Flows

    func testStoreRefreshGroupOwnedParcelsSuccessFailureRetainsCacheAndLogoutClears() async {
        await MainActor.run {
            let store = SocialChatStore()
            let groupId = UUID()
            store.applyGroupMemberships([
                GroupMembership(
                    id: groupId,
                    name: "Land Group",
                    acceptNotices: true,
                    powers: GroupAdminPowers.accountingAccountable,
                    contribution: 512
                ),
            ])

            // Offline
            var offlineOutcome: GroupAdminActionOutcome?
            store.refreshGroupOwnedParcels(groupId: groupId) { offlineOutcome = $0 }
            if case .offline = offlineOutcome {
                // Expected
            } else {
                XCTFail("Expected .offline when session is inactive")
            }

            store.bindSession(gridKey: "test-grid", name: "Tester")

            // Unsupported when handler is nil
            var unsupportedOutcome: GroupAdminActionOutcome?
            store.refreshGroupOwnedParcels(groupId: groupId) { unsupportedOutcome = $0 }
            if case .unsupported = unsupportedOutcome {
                // Expected
            } else {
                XCTFail("Expected .unsupported when handler is nil")
            }
            XCTAssertFalse(store.supportsGroupLandParcels)

            // Success populates cache
            let cachedParcel = GroupOwnedParcelRow(
                ownerId: groupId,
                name: "Clubhouse",
                actualArea: 1024,
                simName: "Ahern"
            )
            store.applyMuteCapabilities(.allLive)
            store.onRequestGroupOwnedParcels = { _, done in
                done(.success([cachedParcel]))
            }
            XCTAssertTrue(store.supportsGroupLandParcels)
            XCTAssertTrue(store.supportsGroupLandContribution)

            var successOutcome: GroupAdminActionOutcome?
            store.refreshGroupOwnedParcels(groupId: groupId) { successOutcome = $0 }
            if case .succeeded = successOutcome {
                // Expected
            } else {
                XCTFail("Expected .succeeded on parcel refresh")
            }
            XCTAssertEqual(store.groupOwnedParcelsByGroup[groupId], [cachedParcel])
            XCTAssertNil(store.groupLandErrorByGroup[groupId])

            // Failure preserves cached parcels and sets error
            store.onRequestGroupOwnedParcels = { _, done in
                done(.failure(TestError(message: "Region timeout")))
            }
            var failureOutcome: GroupAdminActionOutcome?
            store.refreshGroupOwnedParcels(groupId: groupId) { failureOutcome = $0 }
            if case .failed = failureOutcome {
                // Expected
            } else {
                XCTFail("Expected .failed on parcel refresh error")
            }
            XCTAssertEqual(store.groupOwnedParcelsByGroup[groupId], [cachedParcel])
            XCTAssertEqual(store.groupLandErrorByGroup[groupId], "Region timeout")

            // Logout clears all land state
            store.resetForLogout()
            XCTAssertTrue(store.groupOwnedParcelsByGroup.isEmpty)
            XCTAssertTrue(store.groupLandErrorByGroup.isEmpty)
        }
    }

    func testStoreSetGroupContributionValidatesAndUpdatesLocalMembership() async {
        await MainActor.run {
            let store = SocialChatStore()
            let groupId = UUID()
            store.bindSession(gridKey: "test-grid", name: "Tester")
            store.applyGroupMemberships([
                GroupMembership(
                    id: groupId,
                    name: "Land Group",
                    acceptNotices: true,
                    powers: 0,
                    contribution: 512
                ),
            ])
            store.applyGroupMaxLandContribution(2048, for: groupId)

            // Invalid input rejected before handler
            var invalidOutcome: GroupAdminActionOutcome?
            store.setGroupContribution(groupId: groupId, rawContributionText: "4096") {
                invalidOutcome = $0
            }
            if case .invalidInput = invalidOutcome {
                // Expected
            } else {
                XCTFail("Expected .invalidInput when exceeding max available quota")
            }

            // Valid update updates local membership contribution
            var submittedContribution: Int?
            store.onSetGroupContribution = { _, contribution, done in
                submittedContribution = contribution
                done(.success(()))
            }
            var successOutcome: GroupAdminActionOutcome?
            store.setGroupContribution(groupId: groupId, rawContributionText: "1024") {
                successOutcome = $0
            }
            if case .succeeded = successOutcome {
                // Expected
            } else {
                XCTFail("Expected .succeeded on valid contribution update")
            }
            XCTAssertEqual(submittedContribution, 1024)
            XCTAssertEqual(store.membership(for: groupId)?.contribution, 1024)
            XCTAssertEqual(store.groupLandQuotaSummary(for: groupId).yourContribution, 1024)
        }
    }

    func testStoreAccountingEndpointsGateOnPermissionAndLoadSnapshots() async {
        await MainActor.run {
            let store = SocialChatStore()
            let groupId = UUID()
            store.bindSession(gridKey: "test-grid", name: "Tester")
            store.applyGroupMemberships([
                GroupMembership(
                    id: groupId,
                    name: "Finance Group",
                    acceptNotices: true,
                    powers: 0,
                    contribution: 0
                ),
            ])

            // Without GP_ACCOUNTING_ACCOUNTABLE, all 3 endpoints return .unauthorized
            var summaryOutcome: GroupAdminActionOutcome?
            var detailsOutcome: GroupAdminActionOutcome?
            var txOutcome: GroupAdminActionOutcome?
            store.refreshGroupAccountSummary(groupId: groupId) { summaryOutcome = $0 }
            store.refreshGroupAccountDetails(groupId: groupId) { detailsOutcome = $0 }
            store.refreshGroupAccountTransactions(groupId: groupId) { txOutcome = $0 }
            if case .unauthorized = summaryOutcome {} else { XCTFail("Summary should require accounting permission") }
            if case .unauthorized = detailsOutcome {} else { XCTFail("Details should require accounting permission") }
            if case .unauthorized = txOutcome {} else { XCTFail("Transactions should require accounting permission") }

            // Grant accounting permission and wire handlers
            store.applyGroupMemberships([
                GroupMembership(
                    id: groupId,
                    name: "Finance Group",
                    acceptNotices: true,
                    powers: GroupAdminPowers.accountingAccountable,
                    contribution: 0
                ),
            ])

            let expectedSummary = GroupAccountSummarySnapshot(
                groupId: groupId,
                intervalDays: 7,
                currentInterval: 1,
                startDate: "2026-12-07",
                balance: 500,
                totalCredits: 800,
                totalDebits: 300,
                objectTaxCurrent: 0,
                lightTaxCurrent: 0,
                landTaxCurrent: 0,
                groupTaxCurrent: 0,
                parcelDirFeeCurrent: 30,
                objectTaxEstimate: 0,
                lightTaxEstimate: 0,
                landTaxEstimate: 0,
                groupTaxEstimate: 0,
                parcelDirFeeEstimate: 30,
                nonExemptMembers: 2,
                lastTaxDate: "2026-12-01",
                taxDate: "2026-12-08"
            )
            let expectedDetails = GroupAccountDetailsSnapshot(
                groupId: groupId,
                intervalDays: 7,
                currentInterval: 1,
                startDate: "2026-12-07",
                items: [GroupAccountDetailRow(description: "Parcel Directory Fee", amount: -30)]
            )
            let expectedTransactions = GroupAccountTransactionsSnapshot(
                groupId: groupId,
                intervalDays: 7,
                currentInterval: 1,
                startDate: "2026-12-07",
                items: [
                    GroupAccountTransactionRow(
                        time: "2026-12-09 12:00",
                        user: "Resident A",
                        typeCode: 5008,
                        item: "Texture Pack",
                        amount: 100
                    ),
                ]
            )

            store.applyMuteCapabilities(.allLive)
            store.onRequestGroupAccountSummary = { _, _, _, done in done(.success(expectedSummary)) }
            store.onRequestGroupAccountDetails = { _, _, _, done in done(.success(expectedDetails)) }
            store.onRequestGroupAccountTransactions = { _, _, _, done in done(.success(expectedTransactions)) }
            XCTAssertTrue(store.supportsGroupAccounting)

            store.refreshGroupAccountSummary(groupId: groupId, intervalDays: 7, currentInterval: 1) { summaryOutcome = $0 }
            store.refreshGroupAccountDetails(groupId: groupId, intervalDays: 7, currentInterval: 1) { detailsOutcome = $0 }
            store.refreshGroupAccountTransactions(groupId: groupId, intervalDays: 7, currentInterval: 1) { txOutcome = $0 }

            if case .succeeded = summaryOutcome {} else { XCTFail("Summary should succeed") }
            if case .succeeded = detailsOutcome {} else { XCTFail("Details should succeed") }
            if case .succeeded = txOutcome {} else { XCTFail("Transactions should succeed") }
            XCTAssertEqual(store.groupAccountSummaryByGroup[groupId], expectedSummary)
            XCTAssertEqual(store.groupAccountDetailsByGroup[groupId], expectedDetails)
            XCTAssertEqual(store.groupAccountTransactionsByGroup[groupId], expectedTransactions)

            // Leaving the group clears its Land & L$ state
            store.onLeaveGroup = { _, done in done(.success(())) }
            store.leaveGroup(groupId: groupId)
            XCTAssertNil(store.groupAccountSummaryByGroup[groupId])
            XCTAssertNil(store.groupAccountDetailsByGroup[groupId])
            XCTAssertNil(store.groupAccountTransactionsByGroup[groupId])
        }
    }
}

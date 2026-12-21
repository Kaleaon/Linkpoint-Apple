// ParcelObjectOwnersTests.swift — Unit tests for ParcelObjectOwnerEntry,
// ParcelObjectOwnersReplyReducer, ParcelReturnObjectsMode.selectedOwners gating,
// ParcelReturnObjectsSelectorRouter RT_LIST non-fallback, and TeleportStore
// Object Owners refresh/return workflows.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ParcelObjectOwnersTests: XCTestCase {
    // MARK: - Model Sorting & Multi-Packet Reply Merging

    func testReplyReducerFiltersEmptyParcelSentinelAndMergesMultiPacketRows() {
        let zeroId = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
        let aliceId = UUID()
        let groupId = UUID()
        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        let t2 = Date(timeIntervalSince1970: 1_700_005_000)

        let emptyParcel = ParcelObjectOwnersReplyReducer.merge([
            ParcelObjectOwnerEntry(ownerId: zeroId, isGroupOwned: false, objectCount: 0),
        ])
        XCTAssertEqual(emptyParcel, [])

        let merged = ParcelObjectOwnersReplyReducer.merge([
            ParcelObjectOwnerEntry(
                ownerId: aliceId,
                isGroupOwned: false,
                objectCount: 4,
                mostRecentTimestamp: t1,
                displayName: "Alice"
            ),
            ParcelObjectOwnerEntry(
                ownerId: groupId,
                isGroupOwned: true,
                objectCount: 12,
                mostRecentTimestamp: t1,
                displayName: "Builders"
            ),
            ParcelObjectOwnerEntry(
                ownerId: aliceId,
                isGroupOwned: false,
                objectCount: 6,
                mostRecentTimestamp: t2,
                displayName: ""
            ),
        ])

        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0].ownerId, aliceId)
        XCTAssertEqual(merged[0].objectCount, 10)
        XCTAssertEqual(merged[0].mostRecentTimestamp, t2)
        XCTAssertEqual(merged[0].displayName, "Alice")
        XCTAssertEqual(merged[1].ownerId, groupId)
        XCTAssertEqual(merged[1].isGroupOwned, true)
        XCTAssertEqual(merged[1].objectCount, 12)
    }

    func testSortingByCountNameAndTimestamp() {
        let a = ParcelObjectOwnerEntry(
            ownerId: UUID(),
            objectCount: 5,
            mostRecentTimestamp: Date(timeIntervalSince1970: 300),
            displayName: "Zara"
        )
        let b = ParcelObjectOwnerEntry(
            ownerId: UUID(),
            objectCount: 20,
            mostRecentTimestamp: Date(timeIntervalSince1970: 100),
            displayName: "Bob"
        )
        let c = ParcelObjectOwnerEntry(
            ownerId: UUID(),
            objectCount: 10,
            mostRecentTimestamp: Date(timeIntervalSince1970: 200),
            displayName: "Alice"
        )

        XCTAssertEqual(ParcelObjectOwnerEntry.sorted([a, b, c], by: .count).map(\.displayName), ["Bob", "Alice", "Zara"])
        XCTAssertEqual(ParcelObjectOwnerEntry.sorted([a, b, c], by: .name).map(\.displayName), ["Alice", "Bob", "Zara"])
        XCTAssertEqual(ParcelObjectOwnerEntry.sorted([a, b, c], by: .timestamp).map(\.displayName), ["Zara", "Alice", "Bob"])
    }

    // MARK: - Selected Owners Gating

    func testSelectedOwnersModeAndPerEntryRequiredActions() {
        let groupId = UUID()
        let parcelOwnerId = UUID()
        let visitorId = UUID()
        let groupParcel = ParcelAdminParcel(
            localId: 12,
            ownerId: groupId,
            groupId: groupId,
            isGroupOwned: true
        )
        let personalParcel = ParcelAdminParcel(
            localId: 14,
            ownerId: parcelOwnerId,
            groupId: groupId,
            isGroupOwned: false
        )

        XCTAssertEqual(ParcelReturnObjectsMode.selectedOwners.requiredAction, .returnNonGroup)

        let groupOwnedEntry = ParcelObjectOwnerEntry(ownerId: groupId, isGroupOwned: true, objectCount: 8)
        let visitorEntry = ParcelObjectOwnerEntry(ownerId: visitorId, isGroupOwned: false, objectCount: 3)
        let ownerEntry = ParcelObjectOwnerEntry(ownerId: parcelOwnerId, isGroupOwned: false, objectCount: 15)

        XCTAssertEqual(groupOwnedEntry.requiredReturnAction(for: groupParcel), .returnGroupOwned)
        XCTAssertEqual(visitorEntry.requiredReturnAction(for: groupParcel), .returnNonGroup)
        XCTAssertEqual(ownerEntry.requiredReturnAction(for: personalParcel), .returnGroupSet)
    }

    func testPendingBaseGatewayEnforcesSelectedOwnersAuthorizationBeforeUnsupported() async {
        let gateway = PendingBaseParcelAdminGateway()
        let groupId = UUID()
        let officerId = UUID()
        let visitorId = UUID()
        let parcel = ParcelAdminParcel(
            localId: 7,
            ownerId: groupId,
            groupId: groupId,
            isGroupOwned: true
        )

        // Officer with ONLY landReturnNonGroup can target non-group owners (hits .unsupported)
        // but is rejected with .notAuthorized when the selection includes group-owned objects.
        let nonGroupOfficer = ParcelAdminAuthorityContext(
            parcel: parcel,
            selfId: officerId,
            groups: [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landReturnNonGroup.rawValue)]
        )
        let nonGroupReq = ParcelReturnObjectsRequest(
            parcelLocalId: 7,
            mode: .selectedOwners,
            ownerIds: [visitorId],
            requiredActions: [.returnNonGroup]
        )
        if case .unsupported = gateway.returnParcelObjects(nonGroupReq, authority: nonGroupOfficer, hasSession: true) {
            // Expected
        } else {
            XCTFail("Authorized officer should reach .unsupported on pending base")
        }

        let mixedReq = ParcelReturnObjectsRequest(
            parcelLocalId: 7,
            mode: .selectedOwners,
            ownerIds: [visitorId, groupId],
            requiredActions: [.returnNonGroup, .returnGroupOwned]
        )
        XCTAssertEqual(
            gateway.returnParcelObjects(mixedReq, authority: nonGroupOfficer, hasSession: true),
            .notAuthorized
        )

        let ownersOutcome = await gateway.requestParcelObjectOwners(parcelLocalId: 7, hasSession: true)
        if case .unsupported = ownersOutcome {
            // Expected
        } else {
            XCTFail("Expected .unsupported for requestParcelObjectOwners on pending base")
        }
    }

    // MARK: - Selector Probing & RT_LIST Non-Fallback

    func testCapabilitiesProbeAndSelectorRouterNeverFallbackToBlanketReturn() {
        let ownerId = UUID()
        let targetedReq = ParcelReturnObjectsRequest(
            parcelLocalId: 99,
            mode: .selectedOwners,
            ownerIds: [ownerId]
        )

        // Older linkpoint-base with ONLY blanket returnParcelObjectsLocalId:returnType:
        let legacySelectors: Set<String> = [
            "returnParcelObjectsLocalId:returnType:",
        ]
        let legacyCaps = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { legacySelectors.contains($0) },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(legacyCaps.returnParcelObjects)
        XCTAssertFalse(legacyCaps.parcelObjectOwners)
        XCTAssertFalse(legacyCaps.returnParcelObjectsByOwner)

        let legacyPlan = ParcelReturnObjectsSelectorRouter.returnPlan(for: targetedReq) {
            legacySelectors.contains($0)
        }
        if case .unsupported = legacyPlan {
            // Must return .unsupported, never .blanket!
        } else {
            XCTFail("Expected .unsupported when RT_LIST selector is absent, got \(legacyPlan)")
        }

        let legacyOwnersPlan = ParcelReturnObjectsSelectorRouter.objectOwnersQueryPlan {
            legacySelectors.contains($0)
        }
        if case .unsupported = legacyOwnersPlan {
            // Expected
        } else {
            XCTFail("Expected .unsupported when ParcelObjectOwnersRequest selector is absent")
        }

        // Newer linkpoint-base exporting RT_LIST and ParcelObjectOwnersRequest selectors
        let modernSelectors: Set<String> = [
            "returnParcelObjectsLocalId:returnType:",
            "returnParcelObjectsLocalId:returnType:ownerIds:",
            "requestParcelObjectOwnersLocalId:timeoutMs:completionHandler:",
        ]
        let modernCaps = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { modernSelectors.contains($0) },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(modernCaps.parcelObjectOwners)
        XCTAssertTrue(modernCaps.returnParcelObjectsByOwner)

        let modernPlan = ParcelReturnObjectsSelectorRouter.returnPlan(for: targetedReq) {
            modernSelectors.contains($0)
        }
        XCTAssertEqual(
            modernPlan,
            .targetedWithReturnType(
                selector: "returnParcelObjectsLocalId:returnType:ownerIds:",
                returnType: 1 << 4
            )
        )

        let modernOwnersPlan = ParcelReturnObjectsSelectorRouter.objectOwnersQueryPlan {
            modernSelectors.contains($0)
        }
        XCTAssertEqual(
            modernOwnersPlan,
            .withTimeout(selector: "requestParcelObjectOwnersLocalId:timeoutMs:completionHandler:")
        )

        // Empty owner list is always rejected cleanly
        let emptyReq = ParcelReturnObjectsRequest(
            parcelLocalId: 99,
            mode: .selectedOwners,
            ownerIds: []
        )
        XCTAssertEqual(
            ParcelReturnObjectsSelectorRouter.returnPlan(for: emptyReq) { modernSelectors.contains($0) },
            .invalidEmptyOwnerList
        )
    }

    // MARK: - TeleportStore End-to-End Object Owners Workflow

    func testTeleportStoreRefreshAndPerOwnerReturnRespectsGatingAndCapabilities() async {
        await MainActor.run {
            // Run inside MainActor below via async helper
        }
        await runTeleportStoreObjectOwnersScenario()
    }

    @MainActor
    private func runTeleportStoreObjectOwnersScenario() async {
        let store = TeleportStore()
        let groupId = UUID()
        let officerId = UUID()
        let visitorId = UUID()
        let parcel = ParcelSnapshot(
            localId: 55,
            name: "Community Plaza",
            ownerId: groupId,
            groupId: groupId,
            isGroupOwned: true
        )
        store.setSessionConnected(true)
        store.applyParcelInfo(parcel)

        // 1. Older build without capabilities returns .unsupported cleanly.
        store.applyParcelCapabilities(.none)
        let unsupportedRefresh = await store.refreshParcelObjectOwners()
        if case .unsupported = unsupportedRefresh {
            // Expected
        } else {
            XCTFail("Expected .unsupported refresh when parcelObjectOwners capability is false")
        }

        // 2. Enable object owners + RT_LIST capabilities and load + resolve names.
        var caps = LinkpointBaseCapabilities.none
        caps.parcelObjectOwners = true
        caps.returnParcelObjectsByOwner = true
        store.applyParcelCapabilities(caps)

        var fetchCount = 0
        store.requestParcelObjectOwnersHandler = { localId in
            XCTAssertEqual(localId, 55)
            fetchCount += 1
            if fetchCount == 1 {
                return .loaded([
                    ParcelObjectOwnerEntry(ownerId: visitorId, isGroupOwned: false, objectCount: 9),
                    ParcelObjectOwnerEntry(ownerId: groupId, isGroupOwned: true, objectCount: 25),
                ])
            }
            return .loaded([
                ParcelObjectOwnerEntry(ownerId: groupId, isGroupOwned: true, objectCount: 25),
            ])
        }
        store.resolveParcelObjectOwnerNamesHandler = { entries in
            entries.map { entry in
                var copy = entry
                copy.displayName = entry.isGroupOwned ? "Plaza Group" : "Visitor Resident"
                return copy
            }
        }

        let loadedOutcome = await store.refreshParcelObjectOwners()
        if case .loaded(let loaded) = loadedOutcome {
            XCTAssertEqual(loaded.count, 2)
            XCTAssertEqual(store.parcelObjectOwners.first?.displayName, "Visitor Resident")
            XCTAssertEqual(store.parcelObjectOwners.last?.displayName, "Plaza Group")
        } else {
            XCTFail("Expected .loaded outcome, got \(loadedOutcome)")
        }

        // 3. Officer with ONLY landReturnNonGroup cannot return group-owned objects.
        var capturedRequests: [ParcelReturnObjectsRequest] = []
        store.returnParcelObjectsHandler = { request, _ in
            capturedRequests.append(request)
            return .sent
        }
        let nonGroupOnlyGroups = [
            ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landReturnNonGroup.rawValue),
        ]
        let deniedGroupReturn = await store.returnParcelObjects(
            forOwnerIds: [groupId],
            selfId: officerId,
            groups: nonGroupOnlyGroups
        )
        XCTAssertEqual(deniedGroupReturn, .notAuthorized)
        XCTAssertEqual(capturedRequests.count, 0)

        // 4. Same officer CAN return visitor's non-group objects via RT_LIST, then refreshes owners.
        let allowedVisitorReturn = await store.returnParcelObjects(
            forOwnerIds: [visitorId],
            selfId: officerId,
            groups: nonGroupOnlyGroups
        )
        XCTAssertEqual(allowedVisitorReturn, .sent)
        XCTAssertEqual(capturedRequests.count, 1)
        XCTAssertEqual(capturedRequests[0].mode, .selectedOwners)
        XCTAssertEqual(capturedRequests[0].ownerIds, [visitorId])
        XCTAssertEqual(capturedRequests[0].requiredActions, [.returnNonGroup])
        XCTAssertEqual(fetchCount, 2)
        XCTAssertEqual(store.parcelObjectOwners.count, 1)
        XCTAssertEqual(store.parcelObjectOwners[0].ownerId, groupId)

        // 5. Switching to another parcel clears cached owners.
        store.applyParcelInfo(ParcelSnapshot(localId: 56, name: "Next Parcel", ownerId: officerId))
        XCTAssertTrue(store.parcelObjectOwners.isEmpty)
    }
}

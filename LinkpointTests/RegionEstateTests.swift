import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class RegionEstateTests: XCTestCase {
    // MARK: - Authority gating

    func testAuthorityRoleResolutionHierarchy() {
        let ownerId = UUID()
        let otherId = UUID()

        let godlike = RegionEstateAuthorityContext(
            selfId: otherId,
            estateOwnerId: ownerId,
            isEstateManager: false,
            isGodlike: true
        )
        XCTAssertEqual(godlike.role, .godlike)
        XCTAssertTrue(godlike.canAdministerRegion)
        XCTAssertTrue(godlike.canPerform(.manageEstateManagers))

        let owner = RegionEstateAuthorityContext(
            selfId: ownerId,
            estateOwnerId: ownerId,
            isEstateManager: false,
            isGodlike: false
        )
        XCTAssertEqual(owner.role, .estateOwner)
        XCTAssertTrue(owner.canAdministerRegion)
        XCTAssertTrue(owner.canPerform(.manageEstateManagers))

        let manager = RegionEstateAuthorityContext(
            selfId: otherId,
            estateOwnerId: ownerId,
            isEstateManager: true,
            isGodlike: false
        )
        XCTAssertEqual(manager.role, .estateManager)
        XCTAssertTrue(manager.canAdministerRegion)
        XCTAssertFalse(manager.canPerform(.manageEstateManagers))
        XCTAssertTrue(manager.canPerform(.manageAllowedResidents))
        XCTAssertTrue(manager.canPerform(.manageAllowedGroups))
        XCTAssertTrue(manager.canPerform(.manageBannedResidents))
        XCTAssertTrue(manager.canPerform(.toggleDisableScripts))
        XCTAssertTrue(manager.canPerform(.toggleDisableCollisions))
        XCTAssertTrue(manager.canPerform(.toggleDisablePhysics))
        XCTAssertTrue(manager.canPerform(.scheduleRestart))
        XCTAssertTrue(manager.canPerform(.cancelRestart))
        XCTAssertTrue(manager.canPerform(.sendEstateMessage))
        XCTAssertTrue(manager.canPerform(.kickResident))
        XCTAssertTrue(manager.canPerform(.kickAllResidents))
        XCTAssertTrue(manager.canPerform(.queryTopObjects))
        XCTAssertTrue(manager.canPerform(.returnTopObject))
        XCTAssertTrue(manager.canPerform(.returnTopObjectsByOwner))

        let resident = RegionEstateAuthorityContext(
            selfId: otherId,
            estateOwnerId: ownerId,
            isEstateManager: false,
            isGodlike: false
        )
        XCTAssertEqual(resident.role, .resident)
        XCTAssertFalse(resident.canAdministerRegion)
        XCTAssertTrue(resident.canPerform(.refreshCovenant))
        for action in RegionEstateAction.allCases where action != .refreshCovenant {
            XCTAssertFalse(resident.canPerform(action), "Resident should not be able to perform \(action)")
        }
    }

    // MARK: - Debug flags bitmask round-trip

    func testRegionDebugFlagsBitmaskMapping() {
        let mask: UInt64 = (1 << 11) | (1 << 14)
        let flags = RegionDebugFlags(rawRegionFlags: mask)
        XCTAssertTrue(flags.disableScripts)
        XCTAssertFalse(flags.disableCollisions)
        XCTAssertTrue(flags.disablePhysics)

        let clear = RegionDebugFlags(rawRegionFlags: 0)
        XCTAssertFalse(clear.disableScripts)
        XCTAssertFalse(clear.disableCollisions)
        XCTAssertFalse(clear.disablePhysics)
    }

    // MARK: - Destructive confirmation policy & params

    func testDestructiveConfirmationRules() {
        XCTAssertTrue(RegionEstatePolicy.requiresConfirmation(for: .toggleDisableScripts))
        XCTAssertTrue(RegionEstatePolicy.requiresConfirmation(for: .toggleDisablePhysics))
        XCTAssertTrue(RegionEstatePolicy.requiresConfirmation(for: .scheduleRestart))
        XCTAssertTrue(RegionEstatePolicy.requiresConfirmation(for: .kickResident))
        XCTAssertTrue(RegionEstatePolicy.requiresConfirmation(for: .kickAllResidents))
        XCTAssertTrue(RegionEstatePolicy.requiresConfirmation(for: .returnTopObject))
        XCTAssertTrue(RegionEstatePolicy.requiresConfirmation(for: .returnTopObjectsByOwner))

        XCTAssertFalse(RegionEstatePolicy.requiresConfirmation(for: .toggleDisableCollisions))
        XCTAssertFalse(RegionEstatePolicy.requiresConfirmation(for: .cancelRestart))
        XCTAssertFalse(RegionEstatePolicy.requiresConfirmation(for: .sendEstateMessage))
        XCTAssertFalse(RegionEstatePolicy.requiresConfirmation(for: .queryTopObjects))
        XCTAssertFalse(RegionEstatePolicy.requiresConfirmation(for: .refreshCovenant))
    }

    func testEstateOwnerMessageParamBuilders() {
        let debugParams = RegionEstatePolicy.debugFlagsParams(
            flags: RegionDebugFlags(disableScripts: true, disableCollisions: false, disablePhysics: true)
        )
        XCTAssertEqual(debugParams, ["1", "0", "1"])

        XCTAssertEqual(RegionEstatePolicy.restartParams(delaySeconds: 0), ["restart", "15"])
        XCTAssertEqual(RegionEstatePolicy.restartParams(delaySeconds: 120), ["restart", "120"])
        XCTAssertEqual(RegionEstatePolicy.restartParams(delaySeconds: 99_999), ["restart", "7200"])
        XCTAssertEqual(RegionEstatePolicy.cancelRestartParams(), ["restart", "-1"])
        XCTAssertEqual(
            RegionEstatePolicy.estateMessageParams(senderName: "Owner", message: "  Rebooting  "),
            ["Owner", "Rebooting"]
        )

        let agentId = UUID()
        let targetId = UUID()
        XCTAssertEqual(
            RegionEstatePolicy.accessDeltaParams(
                agentId: agentId,
                kind: .allowedResidents,
                add: true,
                targetId: targetId
            ),
            [agentId.uuidString.lowercased(), "4", targetId.uuidString.lowercased()]
        )
        XCTAssertEqual(
            RegionEstatePolicy.accessDeltaParams(
                agentId: agentId,
                kind: .estateManagers,
                add: false,
                targetId: targetId
            ),
            [agentId.uuidString.lowercased(), "512", targetId.uuidString.lowercased()]
        )
    }

    // MARK: - Top Objects filter & sort

    func testTopObjectsFilterAndSort() {
        let a = TopObjectEntry(
            taskId: UUID(),
            localId: 101,
            name: "Zebra Script",
            ownerName: "Bob",
            score: 1.5,
            locationX: 10,
            locationY: 20,
            locationZ: 30
        )
        let b = TopObjectEntry(
            taskId: UUID(),
            localId: 102,
            name: "Alpha Collider",
            ownerName: "Alice",
            score: 4.2,
            locationX: 40,
            locationY: 50,
            locationZ: 60
        )

        let byScore = RegionEstatePolicy.filterAndSortTopObjects([a, b], query: "", sortOrder: .scoreDescending)
        XCTAssertEqual(byScore.map(\.localId), [102, 101])

        let byName = RegionEstatePolicy.filterAndSortTopObjects([a, b], query: "", sortOrder: .nameAscending)
        XCTAssertEqual(byName.map(\.localId), [102, 101])

        let byOwner = RegionEstatePolicy.filterAndSortTopObjects([a, b], query: "", sortOrder: .ownerAscending)
        XCTAssertEqual(byOwner.map(\.localId), [102, 101])

        let filtered = RegionEstatePolicy.filterAndSortTopObjects([a, b], query: "bob", sortOrder: .scoreDescending)
        XCTAssertEqual(filtered.map(\.localId), [101])

        XCTAssertEqual(RegionEstatePolicy.formattedLocation(for: a), "(10, 20, 30)")
        XCTAssertEqual(RegionEstatePolicy.formattedScore(for: a, kind: .topScripts), "1.500 ms")
        XCTAssertEqual(RegionEstatePolicy.formattedScore(for: b, kind: .topColliders), "4.20")
    }

    // MARK: - Capability probing

    func testCapabilityProbingDetectsRegionEstateSelectors() {
        let fullCaps = LinkpointBaseCapabilities.probe(respondsTo: { sel in
            sel == "requestRegionInfoTimeoutMs:completionHandler:"
                || sel == "sendEstateOwnerMessageMethod:invoice:params:"
                || sel == "requestLandStatReportType:filter:timeoutMs:completionHandler:"
        })
        XCTAssertTrue(fullCaps.requestRegionInfo)
        XCTAssertTrue(fullCaps.estateOwnerMessage)
        XCTAssertTrue(fullCaps.landStatTopObjects)
        XCTAssertTrue(fullCaps.supportsRegionEstateAny)

        let emptyCaps = LinkpointBaseCapabilities.probe(respondsTo: { _ in false })
        XCTAssertFalse(emptyCaps.requestRegionInfo)
        XCTAssertFalse(emptyCaps.estateOwnerMessage)
        XCTAssertFalse(emptyCaps.landStatTopObjects)
        XCTAssertFalse(emptyCaps.supportsRegionEstateAny)
    }

    // MARK: - Pending gateway fallback

    func testPendingGatewayReturnsUnsupportedAndNotAuthorized() async {
        let gateway = PendingBaseRegionEstateGateway()
        XCTAssertEqual(gateway.capabilityStatus, .pendingBase)

        let infoOutcome = await gateway.requestRegionInfo(hasSession: true)
        if case .unsupported = infoOutcome {} else {
            XCTFail("Expected .unsupported for pending region info")
        }

        let residentAuth = RegionEstateAuthorityContext(
            selfId: UUID(),
            estateOwnerId: UUID(),
            isEstateManager: false,
            isGodlike: false
        )
        let denied = gateway.sendEstateOwnerMessage(
            method: "restart",
            params: ["restart", "120"],
            authority: residentAuth,
            requiredAction: .scheduleRestart,
            hasSession: true
        )
        XCTAssertEqual(denied, .notAuthorized)

        let managerAuth = RegionEstateAuthorityContext(
            selfId: UUID(),
            estateOwnerId: UUID(),
            isEstateManager: true,
            isGodlike: false
        )
        let unsupported = gateway.sendEstateOwnerMessage(
            method: "restart",
            params: ["restart", "120"],
            authority: managerAuth,
            requiredAction: .scheduleRestart,
            hasSession: true
        )
        if case .unsupported = unsupported {} else {
            XCTFail("Expected .unsupported for authorized pending command")
        }
    }

    // MARK: - TeleportStore integration

    @MainActor
    func testTeleportStoreRegionEstateAuthorityAndMutations() async throws {
        let ownerId = UUID()
        let store = TeleportStore()
        store.applyRegionAuthority(
            estateOwnerId: ownerId,
            isEstateManager: false,
            isGodlike: false
        )
        let authority = store.regionEstateAuthority(selfId: ownerId)
        XCTAssertEqual(authority.role, .estateOwner)

        var sentCommands: [(String, [String], RegionEstateAction)] = []
        store.requestRegionInfoHandler = {
            .loaded(RegionEstateInfoSnapshot(
                regionName: "Test Sim",
                estateName: "Test Estate",
                estateId: 42,
                simAccess: 21,
                maxAgents: 50,
                billableFactor: 1.0,
                objectBonusFactor: 1.0,
                waterHeight: 20.0,
                debugFlags: RegionDebugFlags(disableScripts: false, disableCollisions: false, disablePhysics: false)
            ))
        }
        store.sendEstateOwnerMessageHandler = { method, params, _, action in
            sentCommands.append((method, params, action))
            return .sent
        }
        let sampleTaskId = UUID()
        store.requestTopObjectsHandler = { _, _, _ in
            .loaded([
                TopObjectEntry(
                    taskId: sampleTaskId,
                    localId: 500,
                    name: "Heavy Script",
                    ownerName: "Owner",
                    score: 9.5,
                    locationX: 128,
                    locationY: 128,
                    locationZ: 25
                ),
            ])
        }
        store.returnTopObjectsHandler = { _, _, _ in .sent }

        _ = await store.refreshRegionEstateInfo()
        XCTAssertEqual(store.regionEstateInfo?.regionName, "Test Sim")
        XCTAssertEqual(store.regionEstateInfo?.estateId, 42)

        let debugOutcome = store.setRegionDebugFlags(
            RegionDebugFlags(disableScripts: true, disableCollisions: false, disablePhysics: false),
            authority: authority,
            requiredAction: .toggleDisableScripts
        )
        XCTAssertEqual(debugOutcome, .sent)
        XCTAssertEqual(store.regionEstateInfo?.debugFlags.disableScripts, true)

        XCTAssertEqual(store.scheduleRegionRestart(delaySeconds: 120, authority: authority), .sent)
        XCTAssertEqual(store.regionEstateInfo?.restartPending, true)
        XCTAssertEqual(store.cancelRegionRestart(authority: authority), .sent)
        XCTAssertEqual(store.regionEstateInfo?.restartPending, false)
        XCTAssertEqual(
            store.sendEstateMessage(senderName: "Owner", message: "Server maintenance", authority: authority),
            .sent
        )
        XCTAssertEqual(store.kickResidentFromEstate(residentId: UUID(), authority: authority), .sent)
        XCTAssertEqual(store.kickAllResidentsFromEstate(authority: authority), .sent)

        let member = EstateAccessEntry(id: UUID(), displayName: "Alice")
        XCTAssertEqual(
            store.updateEstateAccessEntry(
                agentId: ownerId,
                entry: member,
                kind: .allowedResidents,
                add: true,
                authority: authority
            ),
            .sent
        )
        XCTAssertEqual(store.estateAccessLists.entries(for: .allowedResidents).count, 1)
        XCTAssertEqual(
            store.updateEstateAccessEntry(
                agentId: ownerId,
                entry: member,
                kind: .allowedResidents,
                add: false,
                authority: authority
            ),
            .sent
        )
        XCTAssertTrue(store.estateAccessLists.entries(for: .allowedResidents).isEmpty)

        _ = await store.requestTopObjects(kind: .topScripts, filter: "", authority: authority)
        XCTAssertEqual(store.topObjectsEntries.count, 1)
        XCTAssertEqual(store.topObjectsEntries.first?.taskId, sampleTaskId)

        let entry = try XCTUnwrap(store.topObjectsEntries.first)
        store.setTopObjectBeacon(entry)
        XCTAssertEqual(store.topObjectsBeaconTarget?.taskId, sampleTaskId)
        store.setTopObjectBeacon(nil)
        XCTAssertNil(store.topObjectsBeaconTarget)

        XCTAssertEqual(store.returnTopObject(entry, authority: authority), .sent)
        XCTAssertGreaterThanOrEqual(sentCommands.count, 7)

        // Logout clears all Region & Estate state.
        store.resetForLogout()
        XCTAssertNil(store.regionEstateInfo)
        XCTAssertTrue(store.topObjectsEntries.isEmpty)
        XCTAssertTrue(store.estateAccessLists.entries(for: .allowedResidents).isEmpty)
    }

    @MainActor
    func testTeleportStoreRejectsUnauthorizedResidentMutations() {
        let store = TeleportStore()
        store.applyRegionAuthority(
            estateOwnerId: UUID(),
            isEstateManager: false,
            isGodlike: false
        )
        let resident = store.regionEstateAuthority(selfId: UUID())
        XCTAssertEqual(resident.role, .resident)

        var invoked = false
        store.sendEstateOwnerMessageHandler = { _, _, _, _ in
            invoked = true
            return .sent
        }

        XCTAssertEqual(store.scheduleRegionRestart(delaySeconds: 60, authority: resident), .notAuthorized)
        XCTAssertEqual(store.kickAllResidentsFromEstate(authority: resident), .notAuthorized)
        XCTAssertEqual(
            store.sendEstateMessage(senderName: "Resident", message: "Hello", authority: resident),
            .notAuthorized
        )
        XCTAssertFalse(invoked)
    }

    // MARK: - Navigation & docked panel registration

    func testNavigationAndPanelRegistrations() {
        XCTAssertEqual(MoreScreen.regionEstate.route, .regionEstate)
        XCTAssertEqual(MoreScreen.regionEstate.section, .worldAndAssets)
        XCTAssertEqual(SplitCockpitHeaderPolicy.destination(for: .regionEstate), .regionEstate)
        XCTAssertNotNil(LpLayoutModel.def("region_estate"))
        XCTAssertEqual(LpLayoutModel.def("region_estate")?.availability, .wired)
    }
}

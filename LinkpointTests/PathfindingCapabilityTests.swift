// PathfindingCapabilityTests.swift — SwiftPM unit tests verifying pure-Swift
// Pathfinding LLSD XML codecs, EndpointSecurityPolicy capability filtering,
// HTTP 404/410 capability expiry, event-queue notifications, fail-closed
// capability flags, linkset filtering, character CPU sorting, and estate
// authority gating.

import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private actor PathfindingTestRequestLog {
    struct RecordedRequest: Sendable {
        let url: String
        let method: String
        let body: Data?
    }

    private(set) var requests: [RecordedRequest] = []
    private(set) var goneCapabilities: [(key: String, url: String)] = []

    func record(request: URLRequest) {
        requests.append(
            RecordedRequest(
                url: request.url?.absoluteString ?? "",
                method: request.httpMethod ?? "",
                body: request.httpBody
            )
        )
    }

    func recordGone(key: String, url: String) {
        goneCapabilities.append((key: key, url: url))
    }
}

final class PathfindingCapabilityTests: XCTestCase {
    // MARK: - LLSD XML Encoding & Decoding

    func testEncodeNavMeshRebuildCommandProducesCanonicalLlsdXml() {
        let data = PathfindingLlsdCodec.encodeNavMeshRebuildCommand()
        let xml = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(xml.contains("<llsd><map><key>command</key><string>rebuild</string></map></llsd>"))
    }

    func testParseNavMeshStatusFromCapabilityAndEventQueuePayloads() {
        let capXml = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>status</key><string>dirty</string>
            <key>version</key><integer>7</integer>
            <key>region_id</key><uuid>11111111-2222-3333-4444-555555555555</uuid>
        </map></llsd>
        """.utf8)
        let capSnapshot = PathfindingLlsdCodec.parseNavMeshStatus(capXml)
        XCTAssertEqual(capSnapshot?.status, .dirty)
        XCTAssertEqual(capSnapshot?.version, 7)
        XCTAssertEqual(capSnapshot?.regionId, UUID(uuidString: "11111111-2222-3333-4444-555555555555"))

        let eventQueueXml = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>message</key><string>NavMeshStatusUpdate</string>
            <key>body</key><map>
                <key>status</key><string>rebuilding</string>
                <key>version</key><integer>8</integer>
            </map>
        </map></llsd>
        """.utf8)
        let eventSnapshot = PathfindingLlsdCodec.parseNavMeshStatus(eventQueueXml)
        XCTAssertEqual(eventSnapshot?.status, .rebuilding)
        XCTAssertEqual(eventSnapshot?.version, 8)
    }

    func testParseAgentStateFromCapabilityAndEventQueuePayloads() {
        let xml = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>body</key><map>
                <key>can_modify_navmesh</key><boolean>1</boolean>
                <key>can_modify_terrain</key><boolean>0</boolean>
            </map>
        </map></llsd>
        """.utf8)
        let state = PathfindingLlsdCodec.parseAgentState(xml)
        XCTAssertEqual(state, PathfindingAgentState(canModifyNavMesh: true, canModifyTerrain: false))
    }

    func testEncodeAndParseLinksetsAndTerrainWalkability() {
        let id = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let update = PathfindingLinksetUpdate(
            objectId: id,
            useType: .staticObstacle,
            coefficients: PathfindingWalkabilityCoefficients(a: 120, b: -5, c: 50, d: 80)
        )
        let encoded = PathfindingLlsdCodec.encodeLinksetPropertiesUpdate([update])
        let parsed = PathfindingLlsdCodec.parseLinksetRecords(encoded)
        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed.first?.id, id)
        XCTAssertEqual(parsed.first?.useType, .staticObstacle)
        XCTAssertEqual(
            parsed.first?.coefficients,
            PathfindingWalkabilityCoefficients(a: 100, b: 0, c: 50, d: 80)
        )

        let terrainEncoded = PathfindingLlsdCodec.encodeTerrainWalkabilityUpdate(
            PathfindingWalkabilityCoefficients(a: 90, b: 80, c: 70, d: 60)
        )
        let terrainParsed = PathfindingLlsdCodec.parseTerrainWalkability(terrainEncoded)
        XCTAssertEqual(terrainParsed, PathfindingWalkabilityCoefficients(a: 90, b: 80, c: 70, d: 60))
    }

    func testMergeRegionObjectsAndNavMeshProperties() {
        let id = UUID(uuidString: "12345678-1234-1234-1234-123456789abc")!
        let regionXml = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>\(id.uuidString.lowercased())</key><map>
                <key>name</key><string>Stone Bridge</string>
                <key>description</key><string>Main walkway</string>
                <key>owner_name</key><string>Builder One</string>
                <key>landimpact</key><integer>12</integer>
                <key>pos</key><array><real>128.4</real><real>64.2</real><real>22.0</real></array>
            </map>
        </map></llsd>
        """.utf8)
        let navXml = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>\(id.uuidString.lowercased())</key><map>
                <key>type</key><integer>0</integer>
                <key>a</key><integer>95</integer>
                <key>b</key><integer>85</integer>
                <key>c</key><integer>75</integer>
                <key>d</key><integer>65</integer>
                <key>modifiable</key><boolean>1</boolean>
            </map>
        </map></llsd>
        """.utf8)

        let merged = PathfindingLlsdCodec.mergeLinksets(
            regionObjects: PathfindingLlsdCodec.parseLinksetRecords(regionXml),
            navMeshProperties: PathfindingLlsdCodec.parseLinksetRecords(navXml)
        )
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].name, "Stone Bridge")
        XCTAssertEqual(merged[0].descriptionText, "Main walkway")
        XCTAssertEqual(merged[0].useType, .walkable)
        XCTAssertEqual(merged[0].coefficients, PathfindingWalkabilityCoefficients(a: 95, b: 85, c: 75, d: 65))
        XCTAssertEqual(merged[0].positionX, 128.4, accuracy: 0.01)
    }

    func testParseAndSortCharactersByCpuDescending() {
        let lowId = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let highId = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let xml = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>\(lowId.uuidString.lowercased())</key><map>
                <key>name</key><string>Idle Cat</string>
                <key>owner_name</key><string>Alice</string>
                <key>cpu_time</key><real>0.125</real>
                <key>pos</key><array><real>10</real><real>20</real><real>30</real></array>
            </map>
            <key>\(highId.uuidString.lowercased())</key><map>
                <key>name</key><string>Patrol Guard</string>
                <key>owner_name</key><string>Bob</string>
                <key>cpu_time</key><real>1.75</real>
                <key>pos</key><array><real>40</real><real>50</real><real>25</real></array>
            </map>
        </map></llsd>
        """.utf8)

        let parsed = PathfindingLlsdCodec.parseCharacterProperties(xml)
        XCTAssertEqual(parsed.map(\.name), ["Patrol Guard", "Idle Cat"])
        XCTAssertEqual(PathfindingPolicy.formattedCpuTime(parsed[0].cpuTimeMs), "1.750 ms")
        XCTAssertEqual(
            PathfindingPolicy.formattedPosition(x: parsed[0].positionX, y: parsed[0].positionY, z: parsed[0].positionZ),
            "(40, 50, 25)"
        )
    }

    // MARK: - Capability URL Security Filtering

    func testCapabilityUrlFilteringRejectsInsecureAndPrivateUrlsOnPublicPolicy() {
        let caps: [String: String] = [
            PathfindingCapabilityKey.navMeshGenerationStatus: "https://sim1.agni.lindenlab.com:12043/cap/navmesh",
            PathfindingCapabilityKey.objectNavMeshProperties: "http://sim1.agni.lindenlab.com:12043/cap/insecure",
            PathfindingCapabilityKey.characterProperties: "https://127.0.0.1:9000/cap/loopback",
            PathfindingCapabilityKey.agentState: "https://169.254.169.254/latest/meta-data",
            "UnrelatedCap": "https://sim1.agni.lindenlab.com:12043/cap/other",
        ]

        let publicFiltered = PathfindingLlsdCodec.filteredPathfindingCapabilities(
            from: caps,
            policy: .publicOnly
        )
        XCTAssertEqual(publicFiltered.keys.sorted(), [PathfindingCapabilityKey.navMeshGenerationStatus])

        let localFiltered = PathfindingLlsdCodec.filteredPathfindingCapabilities(
            from: caps,
            policy: .allowLocal
        )
        XCTAssertNotNil(localFiltered[PathfindingCapabilityKey.navMeshGenerationStatus])
        XCTAssertNotNil(localFiltered[PathfindingCapabilityKey.characterProperties])
        XCTAssertNil(localFiltered[PathfindingCapabilityKey.objectNavMeshProperties])
        XCTAssertNil(localFiltered[PathfindingCapabilityKey.agentState])
    }

    // MARK: - HTTP 404 & 410 Capability Expiry

    func testGatewayForgetsCapabilityOnHttp404And410() async {
        for statusCode in [404, 410] {
            let log = PathfindingTestRequestLog()
            let capUrl = "https://sim1.agni.lindenlab.com:12043/cap/navmesh-\(statusCode)"
            let gateway = LivePathfindingCapabilityGateway(
                capabilitiesProvider: {
                    [PathfindingCapabilityKey.navMeshGenerationStatus: capUrl]
                },
                endpointPolicyProvider: { .publicOnly },
                onCapabilityGone: { key, url in
                    await log.recordGone(key: key, url: url)
                },
                dataLoader: { request in
                    await log.record(request: request)
                    return (Data(), statusCode)
                }
            )

            let outcome = await gateway.fetchNavMeshStatus(hasSession: true)
            if case .capabilityGone(let error) = outcome {
                XCTAssertEqual(error.status, statusCode)
            } else {
                XCTFail("Expected .capabilityGone for HTTP \(statusCode), got \(outcome)")
            }

            let gone = await log.goneCapabilities
            XCTAssertEqual(gone.count, 1)
            XCTAssertEqual(gone.first?.key, PathfindingCapabilityKey.navMeshGenerationStatus)
            XCTAssertEqual(gone.first?.url, capUrl)
        }
    }

    // MARK: - Estate Authority Gating & Rebuild Command

    func testRebakeRequiresEstateAuthorityAndPostsRebuildCommand() async {
        let log = PathfindingTestRequestLog()
        let capUrl = "https://sim1.agni.lindenlab.com:12043/cap/navmesh"
        let gateway = LivePathfindingCapabilityGateway(
            capabilitiesProvider: {
                [PathfindingCapabilityKey.navMeshGenerationStatus: capUrl]
            },
            endpointPolicyProvider: { .publicOnly },
            dataLoader: { request in
                await log.record(request: request)
                let responseXml = Data("""
                <?xml version="1.0" encoding="UTF-8"?>
                <llsd><map><key>status</key><string>rebuilding</string><key>version</key><integer>9</integer></map></llsd>
                """.utf8)
                return (responseXml, 200)
            }
        )

        let resident = RegionEstateAuthorityContext(
            selfId: UUID(),
            estateOwnerId: UUID(),
            isEstateManager: false,
            isGodlike: false
        )
        XCTAssertFalse(resident.canAdministerRegion)
        XCTAssertFalse(resident.canPerform(.rebakeNavMesh))
        XCTAssertTrue(RegionEstatePolicy.requiresConfirmation(for: .rebakeNavMesh))

        let denied = await gateway.requestNavMeshRebuild(authority: resident, hasSession: true)
        XCTAssertEqual(denied, .notAuthorized)
        let deniedRequests = await log.requests
        XCTAssertTrue(deniedRequests.isEmpty)

        let manager = RegionEstateAuthorityContext(
            selfId: UUID(),
            estateOwnerId: UUID(),
            isEstateManager: true,
            isGodlike: false
        )
        XCTAssertTrue(manager.canPerform(.rebakeNavMesh))

        let allowed = await gateway.requestNavMeshRebuild(authority: manager, hasSession: true)
        XCTAssertEqual(allowed, .live(PathfindingNavMeshSnapshot(status: .rebuilding, version: 9)))
        let sentRequests = await log.requests
        XCTAssertEqual(sentRequests.count, 1)
        XCTAssertEqual(sentRequests[0].method, "POST")
        XCTAssertEqual(sentRequests[0].url, capUrl)
        let bodyString = String(decoding: sentRequests[0].body ?? Data(), as: UTF8.self)
        XCTAssertTrue(bodyString.contains("<key>command</key><string>rebuild</string>"))
    }

    // MARK: - Fail-Closed Capabilities & Linkset Filtering

    func testLinkpointBaseCapabilitiesDefaultsFailClosed() {
        let caps = LinkpointBaseCapabilities.none
        XCTAssertFalse(caps.retrieveNavMeshSrc)
        XCTAssertFalse(caps.navMeshGenerationStatus)
        XCTAssertFalse(caps.regionObjects)
        XCTAssertFalse(caps.objectNavMeshProperties)
        XCTAssertFalse(caps.terrainNavMeshProperties)
        XCTAssertFalse(caps.characterProperties)
        XCTAssertFalse(caps.agentState)
        XCTAssertFalse(caps.supportsPathfindingAny)
        XCTAssertFalse(caps.supportsPathfindingRebake)

        let updated = caps.withPathfindingCapabilities(
            [
                PathfindingCapabilityKey.navMeshGenerationStatus: "https://sim1.agni.lindenlab.com/cap/nav",
                PathfindingCapabilityKey.objectNavMeshProperties: "http://sim1.agni.lindenlab.com/cap/insecure",
            ],
            policy: .publicOnly
        )
        XCTAssertTrue(updated.navMeshGenerationStatus)
        XCTAssertFalse(updated.objectNavMeshProperties)
        XCTAssertTrue(updated.supportsPathfindingAny)
        XCTAssertTrue(updated.supportsPathfindingRebake)
    }

    func testLinksetFilteringByNameDescriptionAndUseType() {
        let records = [
            PathfindingLinksetRecord(
                id: UUID(),
                name: "Courtyard Floor",
                descriptionText: "Marble plaza",
                useType: .walkable
            ),
            PathfindingLinksetRecord(
                id: UUID(),
                name: "Castle Wall",
                descriptionText: "North boundary",
                useType: .staticObstacle
            ),
            PathfindingLinksetRecord(
                id: UUID(),
                name: "Lava Pit",
                descriptionText: "No AI entry",
                useType: .exclusionVolume
            ),
        ]

        let byType = PathfindingPolicy.filterLinksets(
            records,
            filter: PathfindingLinksetFilter(query: "", useType: .staticObstacle)
        )
        XCTAssertEqual(byType.map(\.name), ["Castle Wall"])

        let byDescription = PathfindingPolicy.filterLinksets(
            records,
            filter: PathfindingLinksetFilter(query: "marble", useType: nil)
        )
        XCTAssertEqual(byDescription.map(\.name), ["Courtyard Floor"])
    }

    func testPathfindingStoreHandlesEventQueueAndUnavailableStates() async {
        await MainActor.run {
            let store = PathfindingStore()
            XCTAssertEqual(store.capabilityAvailability, .unavailable)

            store.applyCapabilities(
                [PathfindingCapabilityKey.navMeshGenerationStatus: "https://sim1.agni.lindenlab.com/cap/nav"],
                policy: .publicOnly,
                hasSession: false
            )
            XCTAssertEqual(store.capabilityAvailability, .unavailable)

            store.applyCapabilities(
                [PathfindingCapabilityKey.navMeshGenerationStatus: "https://sim1.agni.lindenlab.com/cap/nav"],
                policy: .publicOnly,
                hasSession: true
            )
            XCTAssertEqual(store.capabilityAvailability, .available)
            XCTAssertTrue(store.hasNavMeshStatusCapability)

            let navEvent = Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <llsd><map><key>body</key><map><key>status</key><string>ok</string><key>version</key><integer>12</integer></map></map></llsd>
            """.utf8)
            XCTAssertTrue(store.handleNavMeshStatusUpdateEvent(navEvent))
            XCTAssertEqual(store.navMeshSnapshot?.status, .ok)
            XCTAssertEqual(store.navMeshSnapshot?.version, 12)

            let agentEvent = Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <llsd><map><key>body</key><map><key>can_modify_navmesh</key><boolean>1</boolean><key>can_modify_terrain</key><boolean>1</boolean></map></map></llsd>
            """.utf8)
            XCTAssertTrue(store.handleAgentStateUpdateEvent(agentEvent))
            XCTAssertEqual(store.agentState, PathfindingAgentState(canModifyNavMesh: true, canModifyTerrain: true))

            store.resetForSessionChange()
            XCTAssertEqual(store.capabilityAvailability, .unavailable)
            XCTAssertNil(store.navMeshSnapshot)
            XCTAssertNil(store.agentState)
        }
    }

    func testNavigationEntryPointsForPathfinding() {
        XCTAssertEqual(MoreScreen.pathfinding.route, .pathfinding)
        XCTAssertEqual(MoreScreen.pathfinding.section, .worldAndAssets)
        XCTAssertEqual(WorldToolsMenuItem.pathfinding.testTag, "world_pathfinding_chip")
        XCTAssertEqual(WorldToolsMenuItem.pathfinding.label, "Pathfinding")

        let resolution = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .pathfinding,
            selectedPick: nil,
            canOpenEepEditor: false
        )
        XCTAssertEqual(resolution.action, .presentPathfindingSheet)
    }
}

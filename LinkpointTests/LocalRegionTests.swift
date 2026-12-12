import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 180 — Android PR #23 ("Add on-device local
/// region simulator", merge b9b7629c, parents e70ddb41 +
/// 1b814082): the simulator's rules at the iOS shell edge.
///
/// The trunk tests mirrored here (LocalGridServerTest.kt):
/// - `xmlRpcMethodCallsCanBeParsedAndAnswered` — the
///   login method name + struct shape (the XML-RPC
///   parse/respond halves are BF-180-3; these tests pin
///   the values the shell must agree on: ports, region,
///   grid-info).
/// - `localLoginCreatesStableResidentAndPersistsIt` — the
///   resident's agent id and inventory root are
///   deterministic per name and survive a restart (the
///   persistence itself is the engine's; these tests pin
///   the derivation so the shell and the host agree).
/// - `lanInviteCodeProtectsLoginAndUdpStreamsRegion` —
///   the invite code gates login, the UDP handshake
///   streams a flat 24 m terrain and the 4 starter prims,
///   movement steps 0.35 m / 1 m with clamping.
///
/// No live sockets here: the iOS shell has no MockGrid
/// and the engine is the next chunk (BF-180-2). These are
/// pure-logic vectors over `LocalRegion`, verified against
/// the Kotlin values computed from the PR #23 compare.
final class LocalRegionTests: XCTestCase {
    // MARK: - Deterministic identity (LocalGridServer.account)

    func testAgentAndInventoryRootIdsAreStablePerResidentName() {
        // Java UUID.nameUUIDFromBytes, pinned from the
        // Android values (Python hashlib cross-check).
        XCTAssertEqual(
            LocalRegion.agentID(first: "Ada", last: "Resident"),
            UUID(uuidString: "004dd551-e2a9-3093-ae0d-64ad15d1b045")
        )
        XCTAssertEqual(
            LocalRegion.inventoryRootID(first: "Ada", last: "Resident"),
            UUID(uuidString: "7c9d82fa-7bbf-3927-bc89-884a72b22988")
        )
        // Case-insensitive: the key is lowercased.
        XCTAssertEqual(
            LocalRegion.agentID(first: "ADA", last: "RESIDENT"),
            LocalRegion.agentID(first: "Ada", last: "Resident")
        )
    }

    func testRegionIdMatchesAndroidCompanion() {
        XCTAssertEqual(
            LocalRegion.regionID,
            UUID(uuidString: "794b2ca3-a1ab-3559-9ed7-7a3767e307bb")
        )
    }

    func testChildFolderIdsMatchAndroidDerivation() {
        let root = LocalRegion.inventoryRootID(first: "Ada", last: "Resident")
        XCTAssertEqual(
            LocalRegion.childFolderID(root: root, name: "Objects"),
            UUID(uuidString: "f7b20c53-262d-35ae-8983-85ed165204e5")
        )
        XCTAssertEqual(
            LocalRegion.childFolderID(root: root, name: "Notecards"),
            UUID(uuidString: "472c62b4-ea68-3ef1-bc4d-e20a24583158")
        )
        XCTAssertEqual(
            LocalRegion.childFolderID(root: root, name: "Textures"),
            UUID(uuidString: "d3428c9a-6f85-39b3-87d8-7c5974e963d4")
        )
    }

    func testAvatarLocalIdMatchesAndroidFormula() {
        // 40 + (leastSignificantBits & 0x7FFF).
        let agent = LocalRegion.agentID(first: "Ada", last: "Resident")
        XCTAssertEqual(LocalRegion.avatarLocalID(agentID: agent), 12397)
    }

    // MARK: - MD5 (nameUUIDFromBytes core)

    func testMd5MatchesKnownVectors() {
        XCTAssertEqual(
            LocalRegion.md5([]).map { String(format: "%02x", $0) }.joined(),
            "d41d8cd98f00b204e9800998ecf8427e"
        )
        XCTAssertEqual(
            LocalRegion.md5(Array("abc".utf8)).map { String(format: "%02x", $0) }.joined(),
            "900150983cd24fb0d6963f7d28e17f72"
        )
        XCTAssertEqual(
            LocalRegion.md5(Array("linkpoint-local:ada resident".utf8)).map { String(format: "%02x", $0) }.joined(),
            "004dd551e2a9d0932e0d64ad15d1b045"
        )
    }

    // MARK: - Names (LocalGridServer.normalizeName)

    func testNormalizeNameKeepsLettersAndTrims() {
        XCTAssertEqual(LocalRegion.normalizeName("Ada", fallback: "Resident"), "Ada")
        XCTAssertEqual(LocalRegion.normalizeName("  A Visitor  ", fallback: "Resident"), "A Visitor")
        XCTAssertEqual(LocalRegion.normalizeName("O'Brien", fallback: "Resident"), "O'Brien")
        XCTAssertEqual(LocalRegion.normalizeName("Ada!@#$%^", fallback: "Resident"), "Ada")
    }

    func testNormalizeNameFallsBackOnBlank() {
        XCTAssertEqual(LocalRegion.normalizeName(nil, fallback: "Resident"), "Resident")
        XCTAssertEqual(LocalRegion.normalizeName("   ", fallback: "Visitor"), "Visitor")
        XCTAssertEqual(LocalRegion.normalizeName("!!!", fallback: "Visitor"), "Visitor")
    }

    func testNormalizeNameCapsAtThirtyOneCharacters() {
        let long = String(repeating: "a", count: 40)
        XCTAssertEqual(LocalRegion.normalizeName(long, fallback: "Resident").count, 31)
    }

    // MARK: - Inventory skeleton + starter items

    func testInventorySkeletonHasRootAndThreeChildren() {
        let root = LocalRegion.inventoryRootID(first: "Ada", last: "Resident")
        let skeleton = LocalRegion.inventorySkeleton(root: root)
        XCTAssertEqual(skeleton.count, 4)
        XCTAssertEqual(skeleton[0].name, "My Inventory")
        XCTAssertEqual(skeleton[0].type, 8)
        XCTAssertEqual(skeleton[0].parentID, UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)))
        XCTAssertEqual(skeleton.map(\.name), ["My Inventory", "Objects", "Notecards", "Textures"])
        XCTAssertEqual(skeleton.map(\.type), [8, 6, 7, 0])
    }

    func testStarterItemsMatchAndroidIds() {
        let root = LocalRegion.inventoryRootID(first: "Ada", last: "Resident")
        let items = LocalRegion.starterItems(root: root)
        XCTAssertEqual(items.map(\.name), ["Starter cube", "Welcome", "Local texture"])
        XCTAssertEqual(items.map(\.type), [6, 7, 0])
        XCTAssertEqual(items[0].itemID, UUID(uuidString: "edb1aef9-23b4-3eca-895d-47af0157c028"))
        XCTAssertEqual(items[1].itemID, UUID(uuidString: "856c2562-adfe-3383-9265-7bc12b09c703"))
        XCTAssertEqual(items[2].itemID, UUID(uuidString: "3b98436c-32e5-3c72-aab2-8899ecd80854"))
    }

    // MARK: - Scene objects + movement (LocalGridServer.SCENE_OBJECTS / movePeer)

    func testSceneObjectsAreFourPrimsAroundSpawn() {
        XCTAssertEqual(LocalRegion.sceneObjects.count, 4)
        XCTAssertEqual(LocalRegion.sceneObjects.map(\.localID), [1, 2, 3, 4])
        XCTAssertEqual(LocalRegion.sceneObjects[0].x, 128)
        XCTAssertEqual(LocalRegion.sceneObjects[0].y, 128)
        XCTAssertEqual(LocalRegion.sceneObjects[0].z, 25)
        XCTAssertEqual(LocalRegion.sceneObjects[1].x, 134)
        XCTAssertEqual(LocalRegion.sceneObjects[1].sizeZ, 3)
    }

    func testMovementStepsWalkAndRun() {
        let walk = LocalRegion.applyMovement(x: 128, y: 128, controls: LocalRegion.controlForward)
        XCTAssertEqual(walk.x, 128.35, accuracy: 0.001)
        XCTAssertEqual(walk.y, 128)
        XCTAssertEqual(walk.z, 25)
        let run = LocalRegion.applyMovement(x: 128, y: 128, controls: LocalRegion.controlForward | LocalRegion.controlRun)
        XCTAssertEqual(run.x, 129, accuracy: 0.001)
    }

    func testMovementClampsToRegionBounds() {
        let far = LocalRegion.applyMovement(x: 255, y: 1, controls: LocalRegion.controlForward | LocalRegion.controlRight)
        XCTAssertEqual(far.x, 255)
        XCTAssertEqual(far.y, 1)
        let near = LocalRegion.applyMovement(x: 1, y: 255, controls: LocalRegion.controlBack | LocalRegion.controlLeft)
        XCTAssertEqual(near.x, 1)
        XCTAssertEqual(near.y, 255)
    }

    // MARK: - Grid surface (Grid.LOCAL / route /get_grid_info)

    func testLocalGridPresetValues() {
        XCTAssertEqual(LocalRegion.gridKey, "local")
        XCTAssertEqual(LocalRegion.legacyMockKey, "mock")
        XCTAssertEqual(LocalRegion.gridLabel, "On-device Local Region")
        XCTAssertEqual(LocalRegion.localLoginURL, "http://127.0.0.1:19000/login")
        XCTAssertEqual(LocalRegion.defaultHTTPPort, 19000)
        XCTAssertEqual(LocalRegion.defaultUDPPort, 19001)
        XCTAssertEqual(LocalRegion.regionName, "Linkpoint Local")
        XCTAssertEqual(LocalRegion.regionX, 1000)
        XCTAssertEqual(LocalRegion.regionY, 1000)
        XCTAssertEqual(LocalRegion.terrainHeight, 24)
        XCTAssertEqual(LocalRegion.waterHeight, 20)
    }

    func testGridInfoXMLMatchesAndroidShape() {
        let xml = LocalRegion.gridInfoXML(host: "127.0.0.1")
        XCTAssertTrue(xml.contains("<gridnick>linkpointlocal</gridnick>"))
        XCTAssertTrue(xml.contains("<gridname>Linkpoint Local</gridname>"))
        XCTAssertTrue(xml.contains("<login>http://127.0.0.1:19000/login</login>"))
        XCTAssertTrue(xml.contains("<welcome></welcome>"))
    }

    func testPrivateLanAddressGating() {
        XCTAssertTrue(LocalRegion.isPrivateLanAddress("10.0.0.5"))
        XCTAssertTrue(LocalRegion.isPrivateLanAddress("172.16.0.9"))
        XCTAssertTrue(LocalRegion.isPrivateLanAddress("172.31.255.1"))
        XCTAssertTrue(LocalRegion.isPrivateLanAddress("192.168.1.20"))
        XCTAssertFalse(LocalRegion.isPrivateLanAddress("172.32.0.1"))
        XCTAssertFalse(LocalRegion.isPrivateLanAddress("8.8.8.8"))
        XCTAssertFalse(LocalRegion.isPrivateLanAddress("127.0.0.1"))
        XCTAssertFalse(LocalRegion.isPrivateLanAddress("not-an-address"))
    }

    // MARK: - Invite code (Prefs.localGridAccessCode)

    func testInviteCodeIsEightDigitsAndDeterministicPerGenerator() {
        var first = FixedRNG(state: 42)
        var second = FixedRNG(state: 42)
        let one = LocalRegionSettings.generateInviteCode(using: &first)
        let two = LocalRegionSettings.generateInviteCode(using: &second)
        XCTAssertEqual(one, two)
        XCTAssertEqual(one.count, 8)
        XCTAssertTrue(one.allSatisfy(\.isNumber))
        var other = FixedRNG(state: 7)
        XCTAssertNotEqual(one, LocalRegionSettings.generateInviteCode(using: &other))
    }
}

/// A fixed-seed generator so the invite-code shape test is
/// deterministic (never the system RNG in a test).
private struct FixedRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

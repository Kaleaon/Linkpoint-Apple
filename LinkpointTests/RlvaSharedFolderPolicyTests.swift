// Mirror cycle 456 (STAGED) — XCTest for
// RlvaSharedFolderPolicy. No Xcode here: Apple proof
// pending, UNVERIFIED-ON-APPLE. Python mirror:
// RlvaSharedFolderVectors.py.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class RlvaSharedFolderPolicyTests: XCTestCase {
    private let obj = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private let obj2 = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

    private func store(_ commands: [(String, String, String)],
                       object: UUID? = nil) -> RlvaRestrictionStore {
        var s = RlvaRestrictionStore(enabled: true)
        for (b, o, p) in commands {
            _ = s.handle(object: object ?? obj, behaviour: b, option: o, param: p)
        }
        return s
    }

    func testNormalizeAndException() {
        XCTAssertEqual(RlvaRestrictionStore.normalizeOption(" /Outfits/Red/ "),
                       "outfits/red")
        let sender = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        var s = store([("tplure", "", "n")])
        XCTAssertFalse(s.canAcceptTeleportLure(senderId: sender))
        _ = s.handle(object: obj, behaviour: "tplure",
                     option: sender.uuidString, param: "add")
        XCTAssertTrue(s.canAcceptTeleportLure(senderId: sender))
        XCTAssertFalse(s.canAcceptTeleportLure(senderId: obj2))
        s.enabled = false
        XCTAssertTrue(s.canAcceptTeleportLure())
    }

    func testAttachDetachEffectMatrix() {
        var s = RlvaRestrictionStore(enabled: true)
        XCTAssertEqual(s.handle(object: obj, behaviour: "attach",
                                option: "a/b", param: "FORCE"),
                       [.attachSharedFolder(subPath: "a/b", recursive: false,
                                            replaceExisting: true)])
        XCTAssertEqual(s.handle(object: obj, behaviour: "attachallover",
                                option: "a", param: "force"),
                       [.attachSharedFolder(subPath: "a", recursive: true,
                                            replaceExisting: false)])
        XCTAssertEqual(s.handle(object: obj, behaviour: "detachall",
                                option: "a", param: "force"),
                       [.detachSharedFolder(subPath: "a", recursive: true)])
        XCTAssertEqual(s.handle(object: obj, behaviour: "findfolder",
                                option: "red&&dress", param: "42"),
                       [.findSharedFolder(channel: 42, criteria: "red&&dress")])
        XCTAssertTrue(s.handle(object: obj, behaviour: "findfolder",
                               option: "x", param: "0").isEmpty)
        // Non-force attach records a folder lock, not an effect.
        XCTAssertTrue(s.handle(object: obj, behaviour: "attachall",
                               option: "Locked", param: "n").isEmpty)
        XCTAssertFalse(s.canAttachSharedFolder("locked/sub"))
        XCTAssertTrue(s.canAttachSharedFolder("other"))
        XCTAssertTrue(s.isFolderLocked("locked"))
    }

    func testFolderLocksAncestorsAndSharedWear() {
        let s = store([("sharedwear", "outfits", "n"),
                       ("detach", "outfits/red", "n")])
        XCTAssertFalse(s.canAttachSharedFolder("outfits/red/dress"))
        XCTAssertFalse(s.canDetachSharedFolder("outfits/red"))
        XCTAssertTrue(s.canDetachSharedFolder("outfits/blue"))
        let bare = store([("sharedunwear", "", "n")])
        XCTAssertFalse(bare.canDetachSharedFolder("anything"))
        XCTAssertTrue(bare.canAttachSharedFolder("anything"))
    }

    func testVisionSphere() {
        var s = store([("setsphere", "2/8", "n"),
                       ("setsphere_valuemin", "0.2", "force"),
                       ("setsphere_tint", "1/0.5/0", "n"),
                       ("setsphere_mode", "9", "add")])
        let sphere = s.visionSphereState()
        XCTAssertTrue(sphere.active)
        XCTAssertEqual(sphere.distMinMeters, 2)
        XCTAssertEqual(sphere.distMaxMeters, 8)
        XCTAssertEqual(sphere.mode, 2)
        XCTAssertEqual(sphere.overlayAlpha(cameraDistanceMeters: 2), 0.2,
                       accuracy: 0.0001)
        XCTAssertEqual(sphere.overlayAlpha(cameraDistanceMeters: 5), 0.6,
                       accuracy: 0.0001)
        XCTAssertEqual(RlvaVisionSphereState.inactive
            .overlayAlpha(cameraDistanceMeters: 5), 0)
        _ = s.handle(object: obj, behaviour: "setsphere", option: "", param: "y")
        XCTAssertFalse(s.visionSphereState().active)
        // Bad param never activates a param-only sphere config
        // into the aggregate (no setsphere restriction key).
        let orphan = store([("setsphere_distmax", "3", "y")])
        XCTAssertFalse(orphan.visionSphereState().active)
    }

    func testCameraLimitsAndClamp() {
        let s = store([("camdistmin", "3", "n"), ("camzoommin", "5", "n"),
                       ("camdistmax", "20", "n"), ("camzoommax", "12", "n"),
                       ("camdistmax", "-1", "n")])
        XCTAssertEqual(s.minCameraDistanceMeters(), 5)
        XCTAssertEqual(s.maxCameraDistanceMeters(), 12)
        XCTAssertEqual(RlvaCameraClampPolicy.clamp(
            2, minLimit: 5, maxLimit: 12, rigMin: 0.5, rigMax: 64
        ), 5)
        XCTAssertEqual(RlvaCameraClampPolicy.clamp(
            30, minLimit: 5, maxLimit: 12, rigMin: 0.5, rigMax: 64
        ), 12)
        // Floor above ceiling: min collapses to ceiling.
        XCTAssertEqual(RlvaCameraClampPolicy.clamp(
            9, minLimit: 20, maxLimit: 12, rigMin: 0.5, rigMax: 64
        ), 12)
        XCTAssertFalse(RlvaCameraClampPolicy.allowsMouselookEntry(
            minLimit: 5, rigMin: 0.5
        ))
        XCTAssertNil(RlvaCameraClampPolicy.mouselookExitDistance(
            minLimit: nil, maxLimit: 0.05, rigMin: 0.5, rigMax: 64
        ))
        XCTAssertEqual(RlvaCameraClampPolicy.mouselookExitDistance(
            minLimit: 5, maxLimit: 12, rigMin: 0.5, rigMax: 64
        ), 5)
    }

    private func fixture() -> (InventorySnapshot, [String: UUID]) {
        let root = UUID(), rlv = UUID(), outfits = UUID()
        let red = UUID(), dot = UUID(), blue = UUID()
        func folder(_ id: UUID, _ parent: UUID?, _ name: String)
            -> InventoryFolderInfo {
            InventoryFolderInfo(id: id, parentId: parent, name: name,
                                typeDefault: -1, version: 1)
        }
        let shirt = UUID(), pants = UUID(), hat = UUID()
        func item(_ id: UUID, _ parent: UUID, _ type: Int) -> InventoryItemInfo {
            InventoryItemInfo(id: id, parentId: parent, name: "i",
                              assetType: type, description: "", assetId: nil)
        }
        let inv = InventorySnapshot(
            rootId: root,
            folders: [root: folder(root, nil, "My Inventory"),
                      rlv: folder(rlv, root, "#rlv"),
                      outfits: folder(outfits, rlv, "Outfits"),
                      red: folder(red, outfits, "Red Dress"),
                      blue: folder(blue, outfits, "Blue"),
                      dot: folder(dot, outfits, ".hidden")],
            items: [outfits: [item(shirt, outfits, 5)],
                    red: [item(pants, red, 5), item(hat, red, 6)]],
            loaded: []
        )
        return (inv, ["shirt": shirt, "pants": pants, "hat": hat,
                      "outfits": outfits, "red": red])
    }

    func testSharedFolderTreeAndMasks() {
        let (inv, ids) = fixture()
        XCTAssertNotNil(RlvaSharedFolderPolicy.resolve(in: inv, subPath: ""))
        XCTAssertNotNil(RlvaSharedFolderPolicy.resolve(
            in: inv, subPath: "outfits/red dress"
        ))
        XCTAssertNil(RlvaSharedFolderPolicy.resolve(
            in: inv, subPath: "outfits/.hidden"
        ))
        XCTAssertNil(RlvaSharedFolderPolicy.resolve(in: inv, subPath: "nope"))
        XCTAssertEqual(RlvaSharedFolderPolicy.queryReply(
            in: inv, subPath: "outfits", includeWornState: false,
            wornItemIds: []
        ), "Blue,Red Dress")
        // Outfits: direct shirt unworn (1), descendants pants+hat
        // one worn (2) -> 12. Blue empty 00, Red direct some 20.
        XCTAssertEqual(RlvaSharedFolderPolicy.queryReply(
            in: inv, subPath: "outfits", includeWornState: true,
            wornItemIds: [ids["pants"]!]
        ), "|12,Blue|00,Red Dress|20")
        XCTAssertEqual(RlvaSharedFolderPolicy.findPath(
            in: inv, criteria: "outfits&&red"
        ), "Outfits/Red Dress")
        XCTAssertEqual(RlvaSharedFolderPolicy.findPath(
            in: inv, criteria: "hidden"
        ), "")
        let collected = RlvaSharedFolderPolicy.collectItems(
            in: inv, subPath: "outfits", recursive: true
        )
        XCTAssertEqual(collected.map(\.path),
                       ["outfits", "outfits/red dress", "outfits/red dress"])
        XCTAssertEqual(RlvaSharedFolderPolicy.collectItems(
            in: inv, subPath: "outfits", recursive: false
        ).count, 1)
    }

    func testUiGatesAndTouch() {
        let s = store([("showinv", "", "n"), ("showworldmap", "", "n"),
                       ("setenv", "", "n"), ("showloc", "", "n")])
        let d = RlvaUiGateDecision.decide(store: s)
        XCTAssertTrue(d.inventoryLocked && d.worldMapLocked)
        XCTAssertTrue(d.environmentLocked && d.hideLocation)
        XCTAssertTrue(d.emergencyControlsAvailable)
        var off = s; off.enabled = false
        XCTAssertFalse(RlvaUiGateDecision.decide(store: off).inventoryLocked)
        XCTAssertTrue(RlvaUiGateDecision.touchAllowed(
            maxTouchMeters: 2, isHudOrSelfAttached: true, distanceMeters: 99
        ))
        XCTAssertFalse(RlvaUiGateDecision.touchAllowed(
            maxTouchMeters: 2, isHudOrSelfAttached: false, distanceMeters: 2.1
        ))
        XCTAssertTrue(RlvaUiGateDecision.touchAllowed(
            maxTouchMeters: 2, isHudOrSelfAttached: false, distanceMeters: 2.0005
        ))
        XCTAssertEqual(RlvaUiGateDecision.attachmentPoint(replaceExisting: true), 0)
        XCTAssertEqual(RlvaUiGateDecision.attachmentPoint(replaceExisting: false), 0x80)
    }

    func testClearAndReleaseDropSphere() {
        var s = store([("setsphere", "", "n"), ("fly", "", "n")])
        XCTAssertTrue(s.visionSphereState().active)
        _ = s.handle(object: obj, behaviour: "clear", option: "", param: "force")
        XCTAssertFalse(s.visionSphereState().active)
        XCTAssertFalse(s.isRestricted("fly"))
        var s2 = store([("setsphere", "4", "n")])
        XCTAssertEqual(s2.visionSphereState().distMaxMeters, 4)
        s2.releaseObject(obj)
        XCTAssertFalse(s2.visionSphereState().active)
    }

    func testOutfitAndDetachGatesDefaultAllowWhenDisabledAndBlockWhenEnabled() {
        var s = RlvaRestrictionStore()
        // Disabled RLVa allows everything even if restrictions are added.
        _ = s.handle(object: obj, behaviour: "addoutfit", option: "", param: "n")
        _ = s.handle(object: obj, behaviour: "remoutfit", option: "shirt", param: "n")
        _ = s.handle(object: obj, behaviour: "detach", option: "", param: "n")
        XCTAssertTrue(s.canAddOutfit(layer: "shirt"))
        XCTAssertTrue(s.canRemoveOutfit(layer: "shirt"))
        XCTAssertTrue(s.canDetach())
        XCTAssertTrue(s.canModifyOutfit())

        // Enabling RLVa activates global & per-layer blocks.
        s.enabled = true
        XCTAssertFalse(s.canAddOutfit(layer: "shirt"))
        XCTAssertFalse(s.canAddOutfit(layer: nil))
        XCTAssertFalse(s.canRemoveOutfit(layer: "shirt"))
        XCTAssertTrue(s.canRemoveOutfit(layer: "pants"))
        XCTAssertFalse(s.canDetach())
        XCTAssertFalse(s.canModifyOutfit())

        // RlvaOutfitGateBox mirrors store updates and resets cleanly.
        let box = RlvaOutfitGateBox()
        XCTAssertTrue(box.canAddOutfit(layer: "shirt"))
        box.update(s)
        XCTAssertFalse(box.canAddOutfit(layer: "shirt"))
        XCTAssertFalse(box.canRemoveOutfit(layer: "shirt"))
        XCTAssertTrue(box.canRemoveOutfit(layer: "pants"))
        XCTAssertFalse(box.canDetach())
        box.reset()
        XCTAssertTrue(box.canAddOutfit(layer: "shirt"))
        XCTAssertTrue(box.canRemoveOutfit(layer: "shirt"))
        XCTAssertTrue(box.canDetach())
    }
}

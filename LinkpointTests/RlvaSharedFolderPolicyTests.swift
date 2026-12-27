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

    func testHudShowAndTouchGates() {
        let hudA = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        let hudB = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
        var s = RlvaRestrictionStore()
        _ = s.handle(object: obj, behaviour: "showhud", option: "", param: "n")
        _ = s.handle(object: obj, behaviour: "touchhud", option: "", param: "n")
        XCTAssertTrue(s.canShowHud() && s.canTouchHud() && s.canTouchHud(hudObjectId: hudA))
        s.enabled = true
        XCTAssertFalse(s.canShowHud())
        XCTAssertFalse(s.canTouchHud())
        _ = s.handle(object: obj2, behaviour: "touchhud",
                     option: hudA.uuidString, param: "add")
        XCTAssertFalse(s.canTouchHud(hudObjectId: hudA))
        var d = RlvaUiGateDecision.decide(store: s)
        XCTAssertTrue(d.hudHidden && !d.hudTouchLocked)
        _ = s.handle(object: obj, behaviour: "showhud", option: "", param: "y")
        XCTAssertTrue(s.canShowHud())
        XCTAssertFalse(s.canTouchHud())
        XCTAssertTrue(s.canTouchHud(hudObjectId: hudA))
        XCTAssertFalse(s.canTouchHud(hudObjectId: hudB))
        d = RlvaUiGateDecision.decide(store: s)
        XCTAssertTrue(!d.hudHidden && d.hudTouchLocked)
        _ = s.handle(object: obj2, behaviour: "touchhud",
                     option: hudA.uuidString, param: "rem")
        XCTAssertFalse(s.canTouchHud(hudObjectId: hudA))
        _ = s.handle(object: obj, behaviour: "clear", option: "", param: "force")
        XCTAssertTrue(s.canTouchHud() && s.canTouchHud(hudObjectId: hudA))
        _ = s.handle(object: obj, behaviour: "touchall", option: "", param: "n")
        XCTAssertTrue(s.canShowHud())
        XCTAssertFalse(s.canTouchHud(hudObjectId: hudA))
        _ = s.handle(object: obj2, behaviour: "touchhud",
                     option: hudA.uuidString, param: "add")
        XCTAssertTrue(s.canTouchHud(hudObjectId: hudA))
        XCTAssertFalse(s.canTouchHud(hudObjectId: hudB))
        s.releaseObject(obj)
        XCTAssertTrue(s.canTouchHud(hudObjectId: hudB))
    }

    func testHudTouchBlockedNotice() {
        let hudA = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        let hudB = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
        var s = RlvaRestrictionStore()
        _ = s.handle(object: obj, behaviour: "touchhud", option: "", param: "n")
        XCTAssertNil(RlvaUiGateDecision.hudTouchBlockedNotice(
            store: s, hudObjectId: hudA
        ))
        s.enabled = true
        XCTAssertTrue(RlvaUiGateDecision.hudTouchBlockedNotice(
            store: s, hudObjectId: hudA
        )?.contains("@touchhud") == true)
        _ = s.handle(object: obj2, behaviour: "touchhud",
                     option: hudA.uuidString, param: "add")
        XCTAssertNil(RlvaUiGateDecision.hudTouchBlockedNotice(
            store: s, hudObjectId: hudA
        ))
        XCTAssertNotNil(RlvaUiGateDecision.hudTouchBlockedNotice(
            store: s, hudObjectId: hudB
        ))
        XCTAssertNotNil(RlvaUiGateDecision.hudTouchBlockedNotice(
            store: s, hudObjectId: nil
        ))
        _ = s.handle(object: obj, behaviour: "showhud", option: "", param: "n")
        XCTAssertTrue(RlvaUiGateDecision.hudTouchBlockedNotice(
            store: s, hudObjectId: hudA
        )?.contains("@showhud") == true)
        _ = s.handle(object: obj, behaviour: "clear", option: "", param: "force")
        XCTAssertNil(RlvaUiGateDecision.hudTouchBlockedNotice(
            store: s, hudObjectId: hudA
        ))
    }

    func testWorldTouchBlockedNotice() {
        let hudA = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        var s = RlvaRestrictionStore()
        _ = s.handle(object: obj, behaviour: "touchall", option: "", param: "n")
        XCTAssertNil(RlvaUiGateDecision.worldTouchBlockedNotice(store: s))
        s.enabled = true
        XCTAssertFalse(s.canTouchWorldObject())
        XCTAssertTrue(RlvaUiGateDecision.worldTouchBlockedNotice(
            store: s
        )?.contains("@touchall") == true)
        // A per-HUD exception excepts that HUD, never world objects.
        _ = s.handle(object: obj2, behaviour: "touchhud",
                     option: hudA.uuidString, param: "add")
        XCTAssertTrue(s.canTouchHud(hudObjectId: hudA))
        XCTAssertFalse(s.canTouchWorldObject())
        // HUD-only locks never block world objects.
        _ = s.handle(object: obj, behaviour: "touchall", option: "", param: "y")
        _ = s.handle(object: obj, behaviour: "touchhud", option: "", param: "n")
        _ = s.handle(object: obj, behaviour: "showhud", option: "", param: "n")
        XCTAssertTrue(s.canTouchWorldObject())
        XCTAssertNil(RlvaUiGateDecision.worldTouchBlockedNotice(store: s))
    }

    func testReceiveImGateAndNotice() {
        let senderA = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!
        let senderB = UUID(uuidString: "66666666-6666-6666-6666-666666666666")!
        var s = RlvaRestrictionStore()
        _ = s.handle(object: obj, behaviour: "recvim", option: "", param: "n")
        // Disabled RLVa receives everything.
        XCTAssertTrue(s.canReceiveIm(senderId: senderA))
        XCTAssertNil(RlvaUiGateDecision.receiveImBlockedNotice(
            store: s, senderId: senderA
        ))
        XCTAssertFalse(RlvaUiGateDecision.decide(store: s).imReceiveBlocked)
        s.enabled = true
        XCTAssertFalse(s.canReceiveIm(senderId: senderA))
        XCTAssertTrue(RlvaUiGateDecision.decide(store: s).imReceiveBlocked)
        XCTAssertTrue(RlvaUiGateDecision.receiveImBlockedNotice(
            store: s, senderId: senderA
        )?.contains("@recvim") == true)
        XCTAssertNotNil(RlvaUiGateDecision.receiveImBlockedNotice(
            store: s, senderId: nil
        ))
        // A per-sender exception receives normally; others stay blocked.
        _ = s.handle(object: obj2, behaviour: "recvim",
                     option: senderA.uuidString, param: "add")
        XCTAssertTrue(s.canReceiveIm(senderId: senderA))
        XCTAssertNil(RlvaUiGateDecision.receiveImBlockedNotice(
            store: s, senderId: senderA
        ))
        XCTAssertFalse(s.canReceiveIm(senderId: senderB))
        // Lifting the lock restores receiving for everyone.
        _ = s.handle(object: obj, behaviour: "recvim", option: "", param: "y")
        XCTAssertTrue(s.canReceiveIm(senderId: senderB))
        XCTAssertFalse(RlvaUiGateDecision.decide(store: s).imReceiveBlocked)
        XCTAssertNil(RlvaUiGateDecision.receiveImBlockedNotice(
            store: s, senderId: senderB
        ))
    }

    func testTeleportLureGateAndNotice() {
        let senderA = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!
        let senderB = UUID(uuidString: "66666666-6666-6666-6666-666666666666")!
        var s = RlvaRestrictionStore()
        _ = s.handle(object: obj, behaviour: "tplure", option: "", param: "n")
        // Disabled RLVa accepts every lure.
        XCTAssertTrue(s.canAcceptTeleportLure(senderId: senderA))
        XCTAssertNil(RlvaUiGateDecision.teleportLureBlockedNotice(
            store: s, senderId: senderA
        ))
        XCTAssertFalse(RlvaUiGateDecision.decide(
            store: s, lureSenderId: senderA
        ).lureAcceptBlocked)
        s.enabled = true
        XCTAssertFalse(s.canAcceptTeleportLure(senderId: senderA))
        XCTAssertTrue(RlvaUiGateDecision.decide(
            store: s, lureSenderId: senderA
        ).lureAcceptBlocked)
        XCTAssertEqual(
            RlvaUiGateDecision.teleportLureBlockedNoticeKey(
                store: s, senderId: senderA
            ),
            L10n.Shell.Rlva.teleportLureBlockedNotice
        )
        XCTAssertTrue(RlvaUiGateDecision.teleportLureBlockedNotice(
            store: s, senderId: senderA
        )?.contains("@tplure") == true)
        XCTAssertNotNil(RlvaUiGateDecision.teleportLureBlockedNotice(
            store: s, senderId: nil
        ))
        // Locale form resolves through the catalog key.
        let en = Locale(identifier: "en")
        XCTAssertEqual(
            RlvaUiGateDecision.teleportLureBlockedNotice(
                store: s, senderId: senderA, locale: en
            ),
            L10n.Shell.Rlva.teleportLureBlockedNotice.localized(in: en)
        )
        // Per-sender exception accepts; others stay blocked.
        _ = s.handle(object: obj2, behaviour: "tplure",
                     option: senderA.uuidString, param: "add")
        XCTAssertTrue(s.canAcceptTeleportLure(senderId: senderA))
        XCTAssertNil(RlvaUiGateDecision.teleportLureBlockedNotice(
            store: s, senderId: senderA
        ))
        XCTAssertFalse(s.canAcceptTeleportLure(senderId: senderB))
        // Lifting the lock restores accepting for everyone.
        _ = s.handle(object: obj, behaviour: "tplure", option: "", param: "y")
        XCTAssertTrue(s.canAcceptTeleportLure(senderId: senderB))
        XCTAssertNil(RlvaUiGateDecision.teleportLureBlockedNotice(
            store: s, senderId: senderB
        ))
    }

    func testSendImGateAndNotice() {
        let targetA = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!
        let targetB = UUID(uuidString: "66666666-6666-6666-6666-666666666666")!
        var s = RlvaRestrictionStore()
        _ = s.handle(object: obj, behaviour: "sendim", option: "", param: "n")
        // Disabled RLVa sends everything.
        XCTAssertTrue(s.canSendIm(targetId: targetA))
        XCTAssertNil(RlvaUiGateDecision.sendImBlockedNotice(
            store: s, targetId: targetA
        ))
        XCTAssertFalse(RlvaUiGateDecision.decide(store: s).imSendBlocked)
        s.enabled = true
        XCTAssertFalse(s.canSendIm(targetId: targetA))
        XCTAssertTrue(RlvaUiGateDecision.decide(store: s).imSendBlocked)
        XCTAssertTrue(RlvaUiGateDecision.sendImBlockedNotice(
            store: s, targetId: targetA
        )?.contains("@sendim") == true)
        XCTAssertNotNil(RlvaUiGateDecision.sendImBlockedNotice(
            store: s, targetId: nil
        ))
        // A per-target exception sends normally; others stay blocked.
        _ = s.handle(object: obj2, behaviour: "sendim",
                     option: targetA.uuidString, param: "add")
        XCTAssertTrue(s.canSendIm(targetId: targetA))
        XCTAssertNil(RlvaUiGateDecision.sendImBlockedNotice(
            store: s, targetId: targetA
        ))
        XCTAssertFalse(s.canSendIm(targetId: targetB))
        // Lifting the lock restores sending for everyone.
        _ = s.handle(object: obj, behaviour: "sendim", option: "", param: "y")
        XCTAssertTrue(s.canSendIm(targetId: targetB))
        XCTAssertFalse(RlvaUiGateDecision.decide(store: s).imSendBlocked)
        XCTAssertNil(RlvaUiGateDecision.sendImBlockedNotice(
            store: s, targetId: targetB
        ))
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

    func testOwnerSayParserHandlesCommaSeparatedDirectivesAndRejectsNonRlvaChat() {
        XCTAssertEqual(
            RlvaCommandParser.parseOwnerSay("@getinv:Outfits=1234"),
            [RlvaParsedCommand(behaviour: "getinv", option: "Outfits", param: "1234")]
        )
        XCTAssertEqual(
            RlvaCommandParser.parseOwnerSay("@tplure=n,showinv=n,setsphere:2/8=n,clear"),
            [
                RlvaParsedCommand(behaviour: "tplure", option: "", param: "n"),
                RlvaParsedCommand(behaviour: "showinv", option: "", param: "n"),
                RlvaParsedCommand(behaviour: "setsphere", option: "2/8", param: "n"),
                RlvaParsedCommand(behaviour: "clear", option: "", param: ""),
            ]
        )
        XCTAssertEqual(
            RlvaCommandParser.parseOwnerSay("  @findfolder:dress&&red=2345  "),
            [RlvaParsedCommand(behaviour: "findfolder", option: "dress&&red", param: "2345")]
        )
        XCTAssertTrue(RlvaCommandParser.parseOwnerSay("Hello world").isEmpty)
        XCTAssertTrue(RlvaCommandParser.parseOwnerSay("@Alice hello there!").isEmpty)
        XCTAssertTrue(RlvaCommandParser.parseOwnerSay("@").isEmpty)
        XCTAssertTrue(RlvaCommandParser.parseOwnerSay("@bad behaviour=n").isEmpty)
        XCTAssertTrue(RlvaCommandParser.parseOwnerSay("@showinv=").isEmpty)
    }

    func testGetInvAndGetInvWornStoreEffects() {
        var s = RlvaRestrictionStore(enabled: true)
        XCTAssertEqual(
            s.handle(object: obj, behaviour: "getinv", option: "Outfits", param: "1234"),
            [.querySharedFolder(channel: 1234, subPath: "Outfits", includeWornState: false)]
        )
        XCTAssertEqual(
            s.handle(object: obj, behaviour: "getinvworn", option: "Outfits", param: "1234"),
            [.querySharedFolder(channel: 1234, subPath: "Outfits", includeWornState: true)]
        )
        XCTAssertTrue(
            s.handle(object: obj, behaviour: "getinv", option: "Outfits", param: "0").isEmpty
        )
        XCTAssertTrue(
            s.handle(object: obj, behaviour: "getinvworn", option: "Outfits", param: "-1").isEmpty
        )
    }

    private func makeRichSharedFolderInventory() -> (
        snapshot: InventorySnapshot,
        shirtId: UUID,
        shirtLinkId: UUID,
        shapeId: UUID,
        pantsId: UUID,
        hatId: UUID,
        noStripCollarId: UUID
    ) {
        let rootId = UUID()
        let rlvId = UUID()
        let outfitsId = UUID()
        let casualId = UUID()
        let subId = UUID()
        let redDressId = UUID()
        let hiddenId = UUID()
        let clothingFolderId = UUID()
        let cofId = UUID()

        func folder(
            _ id: UUID,
            _ parent: UUID?,
            _ name: String,
            typeDefault: Int = -1
        ) -> InventoryFolderInfo {
            InventoryFolderInfo(
                id: id,
                parentId: parent,
                name: name,
                typeDefault: typeDefault,
                version: 1
            )
        }

        let shirtId = UUID()
        let shirtLinkId = UUID()
        let shapeId = UUID()
        let pantsId = UUID()
        let hatId = UUID()
        let noStripCollarId = UUID()
        let cofHatLinkId = UUID()

        let shirtItem = InventoryItemInfo(
            id: shirtId,
            parentId: clothingFolderId,
            name: "Casual Shirt",
            assetType: WearableResolutionPolicy.assetClothing,
            description: "",
            assetId: UUID(),
            invType: WearableResolutionPolicy.invTypeWearable,
            flags: WearableResolutionPolicy.Slot.shirt.code
        )
        let shirtLink = InventoryItemInfo(
            id: shirtLinkId,
            parentId: casualId,
            name: "Casual Shirt",
            assetType: WearableResolutionPolicy.assetLink,
            description: "",
            assetId: shirtId
        )
        let shapeItem = InventoryItemInfo(
            id: shapeId,
            parentId: casualId,
            name: "Avatar Shape",
            assetType: WearableResolutionPolicy.assetBodyPart,
            description: "",
            assetId: UUID(),
            invType: WearableResolutionPolicy.invTypeWearable,
            flags: WearableResolutionPolicy.Slot.shape.code
        )
        let hatItem = InventoryItemInfo(
            id: hatId,
            parentId: casualId,
            name: "Sun Hat",
            assetType: WearableResolutionPolicy.assetObject,
            description: "",
            assetId: UUID()
        )
        let noStripCollar = InventoryItemInfo(
            id: noStripCollarId,
            parentId: casualId,
            name: "Collar (nostrip)",
            assetType: WearableResolutionPolicy.assetObject,
            description: "",
            assetId: UUID()
        )
        let pantsItem = InventoryItemInfo(
            id: pantsId,
            parentId: subId,
            name: "Jeans",
            assetType: WearableResolutionPolicy.assetClothing,
            description: "",
            assetId: UUID(),
            invType: WearableResolutionPolicy.invTypeWearable,
            flags: WearableResolutionPolicy.Slot.pants.code
        )
        let cofHatLink = InventoryItemInfo(
            id: cofHatLinkId,
            parentId: cofId,
            name: "Sun Hat",
            assetType: WearableResolutionPolicy.assetLink,
            description: "",
            assetId: hatId
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: folder(rootId, nil, "My Inventory"),
                rlvId: folder(rlvId, rootId, "#RLV"),
                outfitsId: folder(outfitsId, rlvId, "Outfits"),
                casualId: folder(casualId, outfitsId, "Casual"),
                subId: folder(subId, casualId, "Sub"),
                redDressId: folder(redDressId, outfitsId, "Red Dress"),
                hiddenId: folder(hiddenId, outfitsId, ".hidden"),
                clothingFolderId: folder(clothingFolderId, rootId, "Clothing"),
                cofId: folder(
                    cofId,
                    rootId,
                    "Current Outfit",
                    typeDefault: AgentWearablesFoundationPolicy.ftCurrentOutfit
                ),
            ],
            items: [
                clothingFolderId: [shirtItem],
                casualId: [shirtLink, shapeItem, hatItem, noStripCollar],
                subId: [pantsItem],
                cofId: [cofHatLink],
            ],
            loaded: [rootId, rlvId, outfitsId, casualId, subId, redDressId, hiddenId, clothingFolderId, cofId]
        )

        return (snapshot, shirtId, shirtLinkId, shapeId, pantsId, hatId, noStripCollarId)
    }

    @MainActor
    func testCommerceStoreDisabledIgnoresOwnerSayAndQueryRepliesUseRealLinksAndWornState() {
        let store = CommerceInventoryStore()
        let fixture = makeRichSharedFolderInventory()
        store.applyInventorySnapshot(fixture.snapshot)
        store.applyWornWearables(
            [
                InboundWearableEntry(
                    slotCode: WearableResolutionPolicy.Slot.shirt.code,
                    itemId: fixture.shirtId,
                    assetId: UUID(),
                    name: "Casual Shirt"
                ),
            ],
            serial: 2
        )

        var replies: [(Int, String)] = []
        store.onSendRlvaChatReply = { channel, text in
            replies.append((channel, text))
        }

        // Disabled by default: ignores owner-say commands and restricts nothing.
        XCTAssertFalse(store.rlvaRestrictions.enabled)
        XCTAssertFalse(
            store.handleIncomingRlvaOwnerSay(
                objectId: obj,
                text: "@showinv=n,getinv:Outfits=1234"
            )
        )
        XCTAssertTrue(replies.isEmpty)
        XCTAssertTrue(store.rlvaRestrictions.byObject.isEmpty)

        // Enabling RLVa activates intake and syncs RlvaOutfitGateBox.
        store.setRlvaEnabled(true)
        XCTAssertTrue(store.rlvaRestrictions.enabled)

        // Non-RLVa chat is not intercepted.
        XCTAssertFalse(store.handleIncomingRlvaOwnerSay(objectId: obj, text: "@Alice hello"))

        // @getinv excludes .hidden folders.
        XCTAssertTrue(store.handleIncomingRlvaOwnerSay(objectId: obj, text: "@getinv:Outfits=1234"))
        XCTAssertEqual(replies.last?.0, 1234)
        XCTAssertEqual(replies.last?.1, "Casual,Red Dress")

        // @getinvworn resolves AT_LINK shirt (worn via WearablesController),
        // Sun Hat (worn via COF), shape (unworn), excludes (nostrip) collar,
        // and counts Sub/Jeans (unworn descendant).
        XCTAssertTrue(store.handleIncomingRlvaOwnerSay(objectId: obj, text: "@getinvworn:Outfits=1234"))
        XCTAssertEqual(replies.last?.0, 1234)
        XCTAssertEqual(replies.last?.1, "|02,Casual|21,Red Dress|00")

        // @findfolder matches case-insensitively with && keywords and ignores .hidden.
        XCTAssertTrue(store.handleIncomingRlvaOwnerSay(objectId: obj, text: "@findfolder:dress&&red=2345"))
        XCTAssertEqual(replies.last?.0, 2345)
        XCTAssertEqual(replies.last?.1, "Outfits/Red Dress")

        XCTAssertTrue(store.handleIncomingRlvaOwnerSay(objectId: obj, text: "@findfolder:hidden=2345"))
        XCTAssertEqual(replies.last?.0, 2345)
        XCTAssertEqual(replies.last?.1, "")
    }

    @MainActor
    func testCommerceStoreAttachAndDetachDispatchRespectsLocksBodyPartsAndNoStrip() {
        let store = CommerceInventoryStore()
        let fixture = makeRichSharedFolderInventory()
        store.applyInventorySnapshot(fixture.snapshot)
        store.setRlvaEnabled(true)

        var wornCalls: [UUID] = []
        var attachedCalls: [(UUID, Int)] = []
        var takenOffSlots: [Int] = []
        var detachedCalls: [UUID] = []

        store.onWearInventoryItem = { itemId in
            wornCalls.append(itemId)
            return true
        }
        store.onAttachInventoryItemLive = { itemId, attachPoint in
            attachedCalls.append((itemId, attachPoint))
            return true
        }
        store.onTakeOffWearable = { slotCode in
            takenOffSlots.append(slotCode)
            return true
        }
        store.onDetachInventoryItem = { itemId in
            detachedCalls.append(itemId)
            return true
        }

        // @attachall resolves links, wears wearables, and attaches objects with replace=0.
        XCTAssertTrue(
            store.handleIncomingRlvaOwnerSay(objectId: obj, text: "@attachall:Outfits/Casual=force")
        )
        XCTAssertEqual(wornCalls, [fixture.shirtId, fixture.shapeId, fixture.pantsId])
        XCTAssertEqual(attachedCalls.map(\.0), [fixture.hatId, fixture.noStripCollarId])
        XCTAssertEqual(attachedCalls.map(\.1), [0, 0])

        // @attachallover attaches objects with add-over=0x80.
        wornCalls.removeAll()
        attachedCalls.removeAll()
        XCTAssertTrue(
            store.handleIncomingRlvaOwnerSay(objectId: obj, text: "@attachallover:Outfits/Casual=force")
        )
        XCTAssertEqual(attachedCalls.map(\.1), [0x80, 0x80])

        // @detach removes clothing & normal attachment, skips body part (shape) and (nostrip) collar.
        XCTAssertTrue(
            store.handleIncomingRlvaOwnerSay(objectId: obj, text: "@detach:Outfits/Casual=force")
        )
        XCTAssertEqual(takenOffSlots, [WearableResolutionPolicy.Slot.shirt.code])
        XCTAssertEqual(detachedCalls, [fixture.hatId])

        // Folder lock (@attach:Outfits/Casual=n) blocks subsequent scripted attach.
        wornCalls.removeAll()
        attachedCalls.removeAll()
        XCTAssertTrue(
            store.handleIncomingRlvaOwnerSay(
                objectId: obj,
                text: "@attach:Outfits/Casual=n,attachall:Outfits/Casual=force"
            )
        )
        XCTAssertTrue(wornCalls.isEmpty)
        XCTAssertTrue(attachedCalls.isEmpty)

        // @detach=n and @sharedunwear locks block scripted detach.
        takenOffSlots.removeAll()
        detachedCalls.removeAll()
        XCTAssertTrue(
            store.handleIncomingRlvaOwnerSay(
                objectId: obj,
                text: "@detach=n,sharedunwear:Outfits=n,detachall:Outfits/Casual=force"
            )
        )
        XCTAssertTrue(takenOffSlots.isEmpty)
        XCTAssertTrue(detachedCalls.isEmpty)
        XCTAssertFalse(store.rlvaOutfitGateBox.canDetach())
    }

    @MainActor
    func testEmergencyClearDisableAndLogoutRestoreAllAuditGates() {
        let store = CommerceInventoryStore()
        store.setRlvaEnabled(true)
        XCTAssertTrue(
            store.handleIncomingRlvaOwnerSay(
                objectId: obj,
                text: "@showinv=n,setenv=n,remoutfit:shirt=n,setsphere:2/8=n"
            )
        )

        let lockedSnapshot = WorldViewportActionCoordinator.rlvaAuditSnapshot(
            from: store.rlvaRestrictions
        )
        XCTAssertTrue(lockedSnapshot.enabled)
        XCTAssertEqual(lockedSnapshot.totalRestrictionCount, 4)
        XCTAssertEqual(lockedSnapshot.objectGroups.count, 1)
        XCTAssertTrue(lockedSnapshot.visionSphereActive)
        XCTAssertEqual(lockedSnapshot.gates.first { $0.id == "showinv" }?.allowed, false)
        XCTAssertEqual(lockedSnapshot.gates.first { $0.id == "setenv" }?.allowed, false)
        XCTAssertFalse(store.rlvaOutfitGateBox.canRemoveOutfit(layer: "shirt"))

        // Emergency Clear All restores all gates while keeping RLVa enabled.
        store.clearAllRlvaRestrictions()
        let clearedSnapshot = WorldViewportActionCoordinator.rlvaAuditSnapshot(
            from: store.rlvaRestrictions
        )
        XCTAssertTrue(clearedSnapshot.enabled)
        XCTAssertEqual(clearedSnapshot.totalRestrictionCount, 0)
        XCTAssertTrue(clearedSnapshot.objectGroups.isEmpty)
        XCTAssertFalse(clearedSnapshot.visionSphereActive)
        XCTAssertTrue(clearedSnapshot.gates.allSatisfy(\.allowed))
        XCTAssertTrue(store.rlvaOutfitGateBox.canRemoveOutfit(layer: "shirt"))

        // Disabling RLVa clears all restrictions and vision-sphere state.
        XCTAssertTrue(
            store.handleIncomingRlvaOwnerSay(objectId: obj, text: "@showinv=n,setsphere:1/5=n")
        )
        store.setRlvaEnabled(false)
        let disabledSnapshot = WorldViewportActionCoordinator.rlvaAuditSnapshot(
            from: store.rlvaRestrictions
        )
        XCTAssertFalse(disabledSnapshot.enabled)
        XCTAssertEqual(disabledSnapshot.totalRestrictionCount, 0)
        XCTAssertFalse(disabledSnapshot.visionSphereActive)
        XCTAssertTrue(disabledSnapshot.gates.allSatisfy(\.allowed))

        // Logout clears active restrictions, sphere state, and resets enabled to false.
        store.setRlvaEnabled(true)
        XCTAssertTrue(
            store.handleIncomingRlvaOwnerSay(objectId: obj, text: "@remoutfit:shirt=n,setsphere:1/5=n")
        )
        XCTAssertFalse(store.rlvaOutfitGateBox.canRemoveOutfit(layer: "shirt"))
        store.resetForLogout()
        XCTAssertFalse(store.rlvaRestrictions.enabled)
        XCTAssertTrue(store.rlvaRestrictions.byObject.isEmpty)
        XCTAssertFalse(store.rlvaRestrictions.visionSphereState().active)
        XCTAssertTrue(store.rlvaOutfitGateBox.canRemoveOutfit(layer: "shirt"))
    }

    func testShowInvAndShowWorldMapGateAndNotice() {
        var s = RlvaRestrictionStore()
        _ = s.handle(object: obj, behaviour: "showinv",
                     option: "", param: "n")
        _ = s.handle(object: obj, behaviour: "showworldmap",
                     option: "", param: "n")
        // Disabled RLVa shows everything.
        XCTAssertTrue(s.canOpenInventory())
        XCTAssertTrue(s.canOpenWorldMap())
        XCTAssertNil(RlvaUiGateDecision.inventoryBlockedNotice(store: s))
        XCTAssertNil(RlvaUiGateDecision.worldMapBlockedNotice(store: s))
        XCTAssertFalse(RlvaUiGateDecision.decide(store: s).inventoryLocked)
        XCTAssertFalse(RlvaUiGateDecision.decide(store: s).worldMapLocked)
        s.enabled = true
        XCTAssertFalse(s.canOpenInventory())
        XCTAssertFalse(s.canOpenWorldMap())
        XCTAssertTrue(RlvaUiGateDecision.decide(store: s).inventoryLocked)
        XCTAssertTrue(RlvaUiGateDecision.decide(store: s).worldMapLocked)
        XCTAssertTrue(RlvaUiGateDecision.inventoryBlockedNotice(
            store: s
        )?.contains("@showinv") == true)
        XCTAssertTrue(RlvaUiGateDecision.worldMapBlockedNotice(
            store: s
        )?.contains("@showworldmap") == true)
        // Lifting one lock leaves the other standing.
        _ = s.handle(object: obj, behaviour: "showinv",
                     option: "", param: "y")
        XCTAssertTrue(s.canOpenInventory())
        XCTAssertNil(RlvaUiGateDecision.inventoryBlockedNotice(store: s))
        XCTAssertFalse(s.canOpenWorldMap())
        _ = s.handle(object: obj, behaviour: "showworldmap",
                     option: "", param: "y")
        XCTAssertTrue(s.canOpenWorldMap())
        XCTAssertNil(RlvaUiGateDecision.worldMapBlockedNotice(store: s))
    }

    func testLocalizedBlockedNoticeKeys() {
        // Session 1490: every blocked notice resolves
        // through a typed catalog key; nil stays nil
        // while RLVa is disabled, and @showhud wording
        // still wins over the HUD touch lock.
        var s = RlvaRestrictionStore()
        XCTAssertNil(RlvaUiGateDecision.inventoryBlockedNoticeKey(store: s))
        XCTAssertNil(RlvaUiGateDecision.worldMapBlockedNoticeKey(store: s))
        s = store([("showinv", "", "n"), ("showworldmap", "", "n"),
                   ("showhud", "", "n"), ("touchall", "", "n"),
                   ("sendim", "", "n"), ("recvim", "", "n")])
        XCTAssertEqual(
            RlvaUiGateDecision.inventoryBlockedNoticeKey(store: s),
            L10n.Shell.Rlva.inventoryBlockedNotice
        )
        XCTAssertEqual(
            RlvaUiGateDecision.worldMapBlockedNoticeKey(store: s),
            L10n.Shell.Rlva.worldMapBlockedNotice
        )
        XCTAssertEqual(
            RlvaUiGateDecision.hudTouchBlockedNoticeKey(
                store: s, hudObjectId: nil
            ),
            L10n.Shell.Rlva.hudHiddenNotice
        )
        XCTAssertEqual(
            RlvaUiGateDecision.worldTouchBlockedNoticeKey(store: s),
            L10n.Shell.Rlva.worldTouchBlockedNotice
        )
        XCTAssertEqual(
            RlvaUiGateDecision.sendImBlockedNoticeKey(
                store: s, targetId: nil
            ),
            L10n.Shell.Rlva.sendImBlockedNotice
        )
        XCTAssertEqual(
            RlvaUiGateDecision.receiveImBlockedNoticeKey(
                store: s, senderId: nil
            ),
            L10n.Shell.Rlva.receiveImBlockedNotice
        )
        // No locale passed: exact shipped English.
        XCTAssertEqual(
            RlvaUiGateDecision.inventoryBlockedNotice(store: s),
            "Inventory is hidden by an RLVa restriction (@showinv)."
        )
        // Cycle 734: touch/send-IM hosts pass their
        // environment locale; the string form then
        // resolves through the catalog key.
        let en = Locale(identifier: "en")
        XCTAssertEqual(
            RlvaUiGateDecision.hudTouchBlockedNotice(
                store: s, hudObjectId: nil, locale: en
            ),
            L10n.Shell.Rlva.hudHiddenNotice.localized(in: en)
        )
        XCTAssertEqual(
            RlvaUiGateDecision.worldTouchBlockedNotice(
                store: s, locale: en
            ),
            L10n.Shell.Rlva.worldTouchBlockedNotice
                .localized(in: en)
        )
        XCTAssertEqual(
            RlvaUiGateDecision.sendImBlockedNotice(
                store: s, targetId: nil, locale: en
            ),
            L10n.Shell.Rlva.sendImBlockedNotice.localized(in: en)
        )
        // Session 1491: the receive-IM banner hosts
        // (list global form, thread/detached per-partner
        // form) pass their environment locale the same
        // way; a per-sender exception stays nil even
        // with a locale passed.
        XCTAssertEqual(
            RlvaUiGateDecision.receiveImBlockedNotice(
                store: s, senderId: nil, locale: en
            ),
            L10n.Shell.Rlva.receiveImBlockedNotice.localized(in: en)
        )
        let excepted = UUID(
            uuidString: "55555555-5555-5555-5555-555555555555"
        )!
        _ = s.handle(object: obj2, behaviour: "recvim",
                     option: excepted.uuidString, param: "add")
        XCTAssertNil(
            RlvaUiGateDecision.receiveImBlockedNotice(
                store: s, senderId: excepted, locale: en
            )
        )
        XCTAssertNotNil(
            RlvaUiGateDecision.receiveImBlockedNotice(
                store: s, senderId: nil, locale: en
            )
        )
    }

    func testChatSenderDisplayNameGate() {
        let f = "Resident"
        // Lock off: real names, empty keeps fallback.
        XCTAssertEqual(RlvaUiGateDecision.chatSenderDisplayName(
            "Ada Resident", outgoing: false, isObject: false,
            hideNames: false, fallback: f
        ), "Ada Resident")
        XCTAssertEqual(RlvaUiGateDecision.chatSenderDisplayName(
            "", outgoing: false, isObject: false,
            hideNames: false, fallback: f
        ), f)
        // Lock on: other residents anonymised, self and
        // object senders keep their names.
        XCTAssertEqual(RlvaUiGateDecision.chatSenderDisplayName(
            "Ada Resident", outgoing: false, isObject: false,
            hideNames: true, fallback: f
        ), f)
        XCTAssertEqual(RlvaUiGateDecision.chatSenderDisplayName(
            "Me Myself", outgoing: true, isObject: false,
            hideNames: true, fallback: f
        ), "Me Myself")
        XCTAssertEqual(RlvaUiGateDecision.chatSenderDisplayName(
            "Greeter Object", outgoing: false, isObject: true,
            hideNames: true, fallback: f
        ), "Greeter Object")
    }

    func testShowNamesAndShowLocDisplayGates() {
        var s = RlvaRestrictionStore()
        _ = s.handle(object: obj, behaviour: "shownames",
                     option: "", param: "n")
        _ = s.handle(object: obj, behaviour: "showloc",
                     option: "", param: "n")
        // Disabled RLVa shows everything.
        XCTAssertEqual(RlvaUiGateDecision.displayResidentName(
            "Ada Resident", store: s
        ), "Ada Resident")
        XCTAssertEqual(RlvaUiGateDecision.displayLocationName(
            "Beta", store: s, fallback: "Unknown"
        ), "Beta")
        XCTAssertFalse(RlvaUiGateDecision.decide(store: s).hideNames)
        XCTAssertFalse(RlvaUiGateDecision.decide(store: s).hideLocation)
        s.enabled = true
        XCTAssertFalse(s.canShowNames())
        XCTAssertFalse(s.canShowLocation())
        XCTAssertTrue(RlvaUiGateDecision.decide(store: s).hideNames)
        XCTAssertTrue(RlvaUiGateDecision.decide(store: s).hideLocation)
        XCTAssertNil(RlvaUiGateDecision.displayResidentName(
            "Ada Resident", store: s
        ))
        XCTAssertEqual(RlvaUiGateDecision.displayLocationName(
            "Beta", store: s, fallback: "Unknown"
        ), "Unknown")
        // @shownametags alone keeps names hidden.
        _ = s.handle(object: obj, behaviour: "shownames",
                     option: "", param: "y")
        _ = s.handle(object: obj, behaviour: "shownametags",
                     option: "", param: "n")
        XCTAssertNil(RlvaUiGateDecision.displayResidentName(
            "Ada Resident", store: s
        ))
        // Lifting the locks restores display; blank location
        // names keep the fallback and real names are trimmed.
        _ = s.handle(object: obj, behaviour: "shownametags",
                     option: "", param: "y")
        _ = s.handle(object: obj, behaviour: "showloc",
                     option: "", param: "y")
        XCTAssertEqual(RlvaUiGateDecision.displayResidentName(
            "Ada Resident", store: s
        ), "Ada Resident")
        XCTAssertEqual(RlvaUiGateDecision.displayLocationName(
            "  Beta  ", store: s, fallback: "Unknown"
        ), "Beta")
        XCTAssertEqual(RlvaUiGateDecision.displayLocationName(
            "   ", store: s, fallback: "Unknown"
        ), "Unknown")
        XCTAssertEqual(RlvaUiGateDecision.displayLocationName(
            nil, store: s, fallback: "Unknown"
        ), "Unknown")
    }

    func testTelemetryRegionNameShowlocGate() {
        // Session 1487: diagnostics/help telemetry surfaces
        // printed and exported the real region under
        // @showloc=n. Blank stays blank (callers keep their
        // "not connected" line); a real name under the lock
        // becomes the explicit hidden marker; unlocked names
        // pass through trimmed.
        XCTAssertEqual(RlvaUiGateDecision.telemetryRegionName(
            "  Beta  ", hideLocation: false
        ), "Beta")
        XCTAssertEqual(RlvaUiGateDecision.telemetryRegionName(
            "Beta", hideLocation: true
        ),
        "hidden by an RLVa restriction (@showloc)")
        XCTAssertEqual(RlvaUiGateDecision.telemetryRegionName(
            "   ", hideLocation: true
        ), "")
        XCTAssertEqual(RlvaUiGateDecision.telemetryRegionName(
            "", hideLocation: false
        ), "")
    }

    func testFarTouchLimitAndNotice() {
        // Smallest usable limit wins; negative/non-numeric ignored.
        let s = store([("fartouch", "5", "n"), ("fartouch", "2.5", "n"),
                       ("fartouch", "-1", "n"), ("fartouch", "far", "n")])
        XCTAssertEqual(s.maxTouchDistanceMeters(), 2.5)
        XCTAssertEqual(
            RlvaUiGateDecision.farTouchBlockedNotice(
                maxTouchMeters: s.maxTouchDistanceMeters(), distanceMeters: 4, isHudOrSelfAttached: false
            ),
            "Touch is blocked by RLVa beyond 2.5 m."
        )
        // Within reach, at the epsilon edge, HUD-exempt and
        // unknown-distance touches all proceed.
        XCTAssertNil(RlvaUiGateDecision.farTouchBlockedNotice(
            maxTouchMeters: s.maxTouchDistanceMeters(), distanceMeters: 2.5, isHudOrSelfAttached: false
        ))
        XCTAssertNil(RlvaUiGateDecision.farTouchBlockedNotice(
            maxTouchMeters: s.maxTouchDistanceMeters(), distanceMeters: 99, isHudOrSelfAttached: true
        ))
        XCTAssertNil(RlvaUiGateDecision.farTouchBlockedNotice(
            maxTouchMeters: s.maxTouchDistanceMeters(), distanceMeters: nil, isHudOrSelfAttached: false
        ))
        // No limit set, and RLVa disabled: never blocks.
        let none = store([("touchall", "", "n")])
        XCTAssertNil(none.maxTouchDistanceMeters())
        XCTAssertNil(RlvaUiGateDecision.farTouchBlockedNotice(
            maxTouchMeters: none.maxTouchDistanceMeters(), distanceMeters: 99, isHudOrSelfAttached: false
        ))
        var off = s; off.enabled = false
        XCTAssertNil(off.maxTouchDistanceMeters())
        XCTAssertNil(RlvaUiGateDecision.farTouchBlockedNotice(
            maxTouchMeters: off.maxTouchDistanceMeters(), distanceMeters: 99, isHudOrSelfAttached: false
        ))
    }

    func testFarTouchNoticeLocalized() {
        let s = store([("fartouch", "2.5", "n")])
        // No locale: shipped English, byte-for-byte.
        XCTAssertEqual(
            RlvaUiGateDecision.farTouchBlockedNotice(
                maxTouchMeters: s.maxTouchDistanceMeters(), distanceMeters: 4, isHudOrSelfAttached: false
            ),
            "Touch is blocked by RLVa beyond 2.5 m."
        )
        // Locale form resolves through the catalog key with
        // the limit substituted for {distance}.
        let en = Locale(identifier: "en")
        XCTAssertEqual(
            RlvaUiGateDecision.farTouchBlockedNotice(
                maxTouchMeters: s.maxTouchDistanceMeters(), distanceMeters: 4,
                isHudOrSelfAttached: false, locale: en
            ),
            L10n.Shell.Rlva.farTouchBlockedNotice.formatted(
                in: en, ["distance": "2.5"]
            )
        )
        XCTAssertTrue(L10n.Shell.Rlva.allKeys.contains(
            L10n.Shell.Rlva.farTouchBlockedNotice
        ))
        // Within reach stays nil in the locale form too.
        XCTAssertNil(RlvaUiGateDecision.farTouchBlockedNotice(
            maxTouchMeters: s.maxTouchDistanceMeters(), distanceMeters: 2.5,
            isHudOrSelfAttached: false, locale: en
        ))
    }

    // Session 1792: @recvchat gate (Android
    // RlvaEngine.canReceiveChat + host
    // rlvaCanReceiveChat = !enabled || gate).
    func testRecvChatGateAndDecision() {
        var s = store([("recvchat", "", "n")])
        XCTAssertFalse(s.canReceiveChat())
        XCTAssertFalse(
            RlvaUiGateDecision.decide(store: s)
                .canReceiveChat
        )
        // @recvchat has no name/location term.
        let d = RlvaUiGateDecision.decide(store: s)
        XCTAssertFalse(d.hideNames)
        XCTAssertFalse(d.hideLocation)
        // Release restores.
        _ = s.handle(object: obj, behaviour: "recvchat",
                     option: "", param: "y")
        XCTAssertTrue(s.canReceiveChat())
        XCTAssertTrue(
            RlvaUiGateDecision.decide(store: s)
                .canReceiveChat
        )
    }

    func testRecvChatDecisionWhenRlvaDisabled() {
        var s = store([("recvchat", "", "n")])
        s.enabled = false
        XCTAssertTrue(
            RlvaUiGateDecision.decide(store: s)
                .canReceiveChat
        )
        // Default decision (no decide call) allows.
        let bare = RlvaUiGateDecision(
            inventoryLocked: false,
            worldMapLocked: false,
            hideNames: false,
            hideLocation: false,
            environmentLocked: false,
            lureAcceptBlocked: false
        )
        XCTAssertTrue(bare.canReceiveChat)
        // Privacy Shield copy never rewrites the
        // RLVa chat gate; effective() composes both.
        var on = store([("recvchat", "", "n")])
        on.enabled = true
        let shielded = RlvaUiGateDecision
            .decide(store: on)
            .applyingPrivacyShield(active: true)
        XCTAssertFalse(shielded.canReceiveChat)
        XCTAssertTrue(shielded.hideNames)
    }
}

// MARK: - Mirror cycle 1122 RLVa trust policy tests

final class RlvaTrustPolicy1122Tests: XCTestCase {
    func testFurnitureSafeToCustomClearsNonOwner() {
        let updated = RlvaTrustPolicy.forPreset(.furnitureSafe)
            .withCategoryAllowed(.outfitAndInventory, true)
        XCTAssertEqual(updated.preset, .custom)
        XCTAssertFalse(updated.allowNonOwnerSafeCategories)
        XCTAssertTrue(updated.isCategoryAllowed(.movementAndSit))
        XCTAssertTrue(
            updated.isCategoryAllowed(.outfitAndInventory))
        XCTAssertFalse(updated.isCategoryAllowed(
            .movementAndSit, ownerAuthorized: false))
        XCTAssertFalse(updated.isCategoryAllowed(
            .outfitAndInventory, ownerAuthorized: false))
    }

    func testNonOwnerClampsToFurnitureSafeEvenAllEnabled() {
        let policy = RlvaTrustPolicy(
            preset: .custom,
            allowedCategories: Set(RlvaCommandCategory.allCases),
            allowNonOwnerSafeCategories: true)
        XCTAssertTrue(policy.isCategoryAllowed(
            .movementAndSit, ownerAuthorized: false))
        for category in RlvaCommandCategory.allCases
        where category != .movementAndSit {
            XCTAssertFalse(policy.isCategoryAllowed(
                category, ownerAuthorized: false), "\(category)")
            XCTAssertTrue(policy.isCategoryAllowed(
                category, ownerAuthorized: true), "\(category)")
        }
    }

    func testGetStatusAllOwnerOnlyReleasesExempt() {
        XCTAssertFalse(RlvaTrustPolicy.isPolicyExemptCommand(
            behaviour: "getstatusall", param: "4444",
            ownerAuthorized: false))
        XCTAssertTrue(RlvaTrustPolicy.isPolicyExemptCommand(
            behaviour: " GetStatusAll ", param: "4444",
            ownerAuthorized: true))
        XCTAssertTrue(RlvaTrustPolicy.isPolicyExemptCommand(
            behaviour: "getstatus", param: "4444",
            ownerAuthorized: false))
        XCTAssertTrue(RlvaTrustPolicy.isPolicyExemptCommand(
            behaviour: "unsit", param: "y",
            ownerAuthorized: false))
        XCTAssertTrue(RlvaTrustPolicy.isPolicyExemptCommand(
            behaviour: "detach", param: "rem",
            ownerAuthorized: false))
        XCTAssertFalse(RlvaTrustPolicy.isPolicyExemptCommand(
            behaviour: "detach", param: "force",
            ownerAuthorized: false))
    }

    func testPersistedDecodeFailClosed() {
        let custom = RlvaTrustPolicy.decodedPersisted(
            "CUSTOM|1|MOVEMENT_AND_SIT,OUTFIT_AND_INVENTORY")
        XCTAssertEqual(custom?.preset, .custom)
        XCTAssertEqual(custom?.allowNonOwnerSafeCategories, false)
        XCTAssertEqual(custom?.allowedCategories,
                       [.movementAndSit, .outfitAndInventory])
        let relay = RlvaTrustPolicy.decodedPersisted(
            "ROLEPLAY_RELAY|true|MOVEMENT_AND_SIT,TELEPORT_AND_MAP")
        XCTAssertEqual(relay?.allowNonOwnerSafeCategories, false)
        let furniture = RlvaTrustPolicy.decodedPersisted(
            "FURNITURE_SAFE|1|MOVEMENT_AND_SIT")
        XCTAssertEqual(
            furniture?.allowNonOwnerSafeCategories, true)
        XCTAssertNil(RlvaTrustPolicy.decodedPersisted("  "))
        XCTAssertEqual(
            RlvaTrustPolicy.decodedPersisted("garbage"),
            RlvaTrustPolicy.forPreset(.strictOwnerOnly))
    }

    func testPresetShapesAndRoundTrip() {
        XCTAssertEqual(
            RlvaTrustPolicy.forPreset(.furnitureSafe)
                .allowedCategories, [.movementAndSit])
        XCTAssertFalse(
            RlvaTrustPolicy.forPreset(.roleplayRelay)
                .allowedCategories.contains(.outfitAndInventory))
        let policy = RlvaTrustPolicy.forPreset(.furnitureSafe)
        XCTAssertEqual(policy.persistedString,
                       "FURNITURE_SAFE|1|MOVEMENT_AND_SIT")
        XCTAssertEqual(
            RlvaTrustPolicy.decodedPersisted(
                policy.persistedString), policy)
    }
}

/// Session 2033: targeted `=n` restrictions never collide
/// with `=add` exceptions (Android 2850d7a6
/// RlvaImEnforcementTest restriction/exception storage).
final class RlvaTargetedRestriction2033Tests: XCTestCase {
    private let collar = UUID(
        uuidString: "11111111-1111-1111-1111-111111111111")!
    private let cuff = UUID(
        uuidString: "22222222-2222-2222-2222-222222222222")!
    private let alice = UUID(
        uuidString: "33333333-3333-3333-3333-333333333333")!
    private let bob = UUID(
        uuidString: "44444444-4444-4444-4444-444444444444")!
    private let hud = UUID(
        uuidString: "55555555-5555-5555-5555-555555555555")!

    func testTargetedRestrictionBlocksOnlyThatTarget() {
        var s = RlvaRestrictionStore(enabled: true)
        _ = s.handle(object: collar, behaviour: "sendim",
                     option: alice.uuidString, param: "n")
        _ = s.handle(object: collar, behaviour: "recvim",
                     option: alice.uuidString, param: "n")
        _ = s.handle(object: collar, behaviour: "share",
                     option: alice.uuidString, param: "n")
        _ = s.handle(object: collar, behaviour: "tplure",
                     option: alice.uuidString, param: "n")
        _ = s.handle(object: collar, behaviour: "touchhud",
                     option: hud.uuidString, param: "n")
        XCTAssertFalse(s.canSendIm(targetId: alice))
        XCTAssertTrue(s.canSendIm(targetId: bob))
        XCTAssertTrue(s.canSendIm())
        XCTAssertFalse(s.hasException("sendim", option: alice.uuidString))
        XCTAssertFalse(s.canReceiveIm(senderId: alice))
        XCTAssertTrue(s.canReceiveIm(senderId: bob))
        XCTAssertFalse(s.hasException("recvim", option: alice.uuidString))
        XCTAssertFalse(s.canShare(recipientId: alice))
        XCTAssertTrue(s.canShare(recipientId: bob))
        XCTAssertFalse(s.canAcceptTeleportLure(senderId: alice))
        XCTAssertTrue(s.canAcceptTeleportLure(senderId: bob))
        XCTAssertFalse(s.canTouchHud(hudObjectId: hud))
        XCTAssertTrue(s.canTouchHud(hudObjectId: bob))
    }

    func testBareLockDoesNotTurnTargetedIntoException() {
        var s = RlvaRestrictionStore(enabled: true)
        _ = s.handle(object: collar, behaviour: "sendim",
                     option: alice.uuidString, param: "n")
        _ = s.handle(object: collar, behaviour: "sendim",
                     option: "", param: "n")
        _ = s.handle(object: collar, behaviour: "share",
                     option: alice.uuidString, param: "n")
        _ = s.handle(object: collar, behaviour: "share",
                     option: "", param: "n")
        XCTAssertFalse(s.canSendIm(targetId: alice))
        XCTAssertFalse(s.canSendIm(targetId: bob))
        XCTAssertFalse(s.canShareWithAnyResident())
        // A real =add exception for Bob allows Bob only.
        _ = s.handle(object: cuff, behaviour: "sendim",
                     option: bob.uuidString, param: "add")
        _ = s.handle(object: cuff, behaviour: "share",
                     option: bob.uuidString, param: "add")
        XCTAssertTrue(s.hasException("sendim", option: bob.uuidString))
        XCTAssertTrue(s.canSendIm(targetId: bob))
        XCTAssertFalse(s.canSendIm(targetId: alice))
        XCTAssertFalse(s.canSendIm())
        XCTAssertTrue(s.canShareWithAnyResident())
    }

    func testClearAndReleaseDropExceptionsOnly() {
        var s = RlvaRestrictionStore(enabled: true)
        _ = s.handle(object: collar, behaviour: "sendim",
                     option: "", param: "n")
        _ = s.handle(object: cuff, behaviour: "sendim",
                     option: bob.uuidString, param: "add")
        _ = s.handle(object: cuff, behaviour: "recvim",
                     option: bob.uuidString, param: "add")
        _ = s.handle(object: cuff, behaviour: "clear",
                     option: "sendim", param: "")
        XCTAssertFalse(s.hasException("sendim", option: bob.uuidString))
        XCTAssertTrue(s.hasException("recvim", option: bob.uuidString))
        s.releaseObject(cuff)
        XCTAssertFalse(s.hasException("recvim", option: bob.uuidString))
        // The collar's bare lock survives both.
        XCTAssertFalse(s.canSendIm(targetId: bob))
        s.clearAll()
        XCTAssertTrue(s.canSendIm(targetId: bob))
    }

    func testTargetedReleaseAndDisabledStore() {
        var s = RlvaRestrictionStore(enabled: true)
        _ = s.handle(object: collar, behaviour: "sendim",
                     option: alice.uuidString, param: "n")
        XCTAssertFalse(s.canSendIm(targetId: alice))
        _ = s.handle(object: collar, behaviour: "sendim",
                     option: alice.uuidString, param: "y")
        XCTAssertTrue(s.canSendIm(targetId: alice))
        _ = s.handle(object: collar, behaviour: "sendim",
                     option: alice.uuidString, param: "n")
        s.enabled = false
        XCTAssertTrue(s.canSendIm(targetId: alice))
        XCTAssertFalse(s.hasException("sendim", option: alice.uuidString))
    }

    func testGestureInventoryGateLocksAllSurfaces() {
        // Session 2049 (Android 8c03489f): @showinv=n
        // locks manager, quick-play and editor alike.
        var s = RlvaRestrictionStore()
        _ = s.handle(object: obj, behaviour: "showinv",
                     option: "", param: "n")
        // Disabled RLVa never locks.
        XCTAssertFalse(RlvaGestureInventoryGatePolicy
            .isLocked(store: s))
        s.enabled = true
        XCTAssertTrue(RlvaGestureInventoryGatePolicy
            .isLocked(store: s))
        XCTAssertTrue(RlvaGestureInventoryGatePolicy
            .shouldSuppressInventoryFetch(store: s))
        XCTAssertTrue(RlvaGestureInventoryGatePolicy
            .shouldClearPendingEditorLaunch(store: s))
        XCTAssertTrue(RlvaGestureInventoryGatePolicy
            .emergencyControlsAvailable)
        XCTAssertEqual(
            RlvaGestureInventoryGatePolicy.Surface.manager
                .accessibilityIdentifier,
            "gestures_rlva_locked")
        XCTAssertEqual(
            RlvaGestureInventoryGatePolicy.Surface
                .worldQuickPlay.accessibilityIdentifier,
            "world_gestures_rlva_locked")
        XCTAssertEqual(
            RlvaGestureInventoryGatePolicy.Surface.editor
                .accessibilityIdentifier,
            "gesture_editor_rlva_locked")
        // Lifting the lock unlocks every surface.
        _ = s.handle(object: obj, behaviour: "showinv",
                     option: "", param: "y")
        XCTAssertFalse(RlvaGestureInventoryGatePolicy
            .isLocked(store: s))
        XCTAssertFalse(RlvaGestureInventoryGatePolicy
            .shouldSuppressInventoryFetch(store: s))
        // An unrelated lock does not gate gestures.
        _ = s.handle(object: obj, behaviour: "showworldmap",
                     option: "", param: "n")
        XCTAssertFalse(RlvaGestureInventoryGatePolicy
            .isLocked(store: s))
    }
}

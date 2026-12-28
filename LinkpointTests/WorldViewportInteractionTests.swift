// WorldViewportInteractionTests.swift — Unit tests for WorldChatBarGeometry
// helpers, WorldPickActionResolver, RlvaAuditPolicy, and WorldToolsMenuItem.poser.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WorldViewportInteractionTests: XCTestCase {
    // MARK: - WorldChatBarGeometry & WorldChatRange

    func testWorldChatRangeSpeechRangeMapping() {
        XCTAssertEqual(WorldChatRange.say.speechRange, .say)
        XCTAssertEqual(WorldChatRange.shout.speechRange, .shout)
        XCTAssertEqual(WorldChatRange.whisper.speechRange, .whisper)
        XCTAssertEqual(WorldChatRange.say.speechRange.chatType, WorldChatRange.say.chatType)
        XCTAssertEqual(WorldChatRange.shout.speechRange.chatType, WorldChatRange.shout.chatType)
        XCTAssertEqual(WorldChatRange.whisper.speechRange.chatType, WorldChatRange.whisper.chatType)
    }

    func testWorldChatBarRecentEntriesCapsAtTwelveInChronologicalOrder() {
        let entries: [LocalChatEntry] = (1 ... 18).map { index in
            LocalChatEntry(
                id: Int64(index),
                kind: .local,
                fromId: nil,
                fromName: "Resident \(index)",
                text: "Message \(index)",
                outgoing: false,
                timestampMs: Int64(index * 1000),
                history: false,
                isMention: false
            )
        }

        let recent = WorldChatBarGeometry.recentEntries(from: entries)
        XCTAssertEqual(recent.count, WorldChatBarGeometry.recentLineLimit)
        XCTAssertEqual(recent.first?.id, 7)
        XCTAssertEqual(recent.last?.id, 18)
    }

    func testWorldChatBarDisplaySenderFallbacks() {
        let named = LocalChatEntry(
            id: 1,
            kind: .local,
            fromId: nil,
            fromName: "Ada Lovelace",
            text: "Hello",
            outgoing: false,
            timestampMs: 1,
            history: false,
            isMention: false
        )
        let system = LocalChatEntry(
            id: 2,
            kind: .system,
            fromId: nil,
            fromName: "   ",
            text: "Region notice",
            outgoing: false,
            timestampMs: 2,
            history: false,
            isMention: false
        )
        let unnamedLocal = LocalChatEntry(
            id: 3,
            kind: .local,
            fromId: nil,
            fromName: "",
            text: "Ping",
            outgoing: false,
            timestampMs: 3,
            history: false,
            isMention: false
        )

        XCTAssertEqual(WorldChatBarGeometry.displaySender(for: named), "Ada Lovelace")
        XCTAssertEqual(WorldChatBarGeometry.displaySender(for: system), "System")
        XCTAssertEqual(WorldChatBarGeometry.displaySender(for: unnamedLocal), "Nearby")
    }

    // MARK: - AdaptiveComposerPolicy (Android 15db9287)

    func testChatComposerCollapsesBelow680() {
        // Press 412 pt case from Android: compact.
        XCTAssertTrue(AdaptiveComposerPolicy
            .chatComposerIsCompact(maxWidth: 412, fontScale: 1))
        XCTAssertTrue(AdaptiveComposerPolicy
            .chatComposerIsCompact(maxWidth: 679, fontScale: 1))
        XCTAssertFalse(AdaptiveComposerPolicy
            .chatComposerIsCompact(maxWidth: 680, fontScale: 1))
        XCTAssertFalse(AdaptiveComposerPolicy
            .chatComposerIsCompact(maxWidth: 1024, fontScale: 1))
        // Unmeasured (0) reads compact, never crushes input.
        XCTAssertTrue(AdaptiveComposerPolicy
            .chatComposerIsCompact(maxWidth: 0, fontScale: 1))
    }

    func testCompactSpaceFontScaleAndDefaultThreshold() {
        XCTAssertEqual(
            AdaptiveComposerPolicy
                .defaultCompactWidthThreshold, 400)
        XCTAssertEqual(
            AdaptiveComposerPolicy
                .chatComposerCompactWidthThreshold, 680)
        XCTAssertEqual(
            AdaptiveComposerPolicy.minComposerInputWidth, 160)
        // Default 400 pt threshold, strict below.
        XCTAssertTrue(AdaptiveComposerPolicy.isCompactSpace(
            maxWidth: 399, fontScale: 1))
        XCTAssertFalse(AdaptiveComposerPolicy.isCompactSpace(
            maxWidth: 400, fontScale: 1))
        // Font scale at/above 1.3 collapses at any width;
        // shell scales 1.25 stays inline, 1.50 collapses.
        XCTAssertFalse(AdaptiveComposerPolicy
            .chatComposerIsCompact(
                maxWidth: 1024, fontScale: 1.25))
        XCTAssertTrue(AdaptiveComposerPolicy
            .chatComposerIsCompact(
                maxWidth: 1024, fontScale: 1.3))
        XCTAssertTrue(AdaptiveComposerPolicy
            .chatComposerIsCompact(
                maxWidth: 1024, fontScale: 1.5))
        // Non-finite never collapses on garbage (verbatim).
        XCTAssertFalse(AdaptiveComposerPolicy.isCompactSpace(
            maxWidth: .nan, fontScale: .nan))
    }

    // MARK: - WorldPickActionResolver

    func testObjectPickWithValidUuidResolvesTouchInspectBuildAndObjectPayment() throws {
        let objectUuid = try XCTUnwrap(UUID(uuidString: "11111111-2222-3333-4444-555555555555"))
        let pick = WorldPickResult(
            localId: 42,
            label: "Vendor Kiosk",
            isHudPrim: false,
            isAvatar: false,
            face: 2,
            uv: SIMD2<Float>(0.5, 0.5),
            st: SIMD2<Float>(0.5, 0.5),
            worldPosition: SIMD3<Float>(10, 20, 30),
            distanceMeters: 4.5
        )
        let nearby = [
            TextModeObject(
                localId: 42,
                fullId: objectUuid.uuidString,
                isAvatar: false,
                isAnimeshRoot: false
            ),
        ]

        let resolved = WorldPickActionResolver.resolve(pick: pick, nearbyObjects: nearby)
        XCTAssertFalse(resolved.isAvatar)
        XCTAssertTrue(resolved.showTouch)
        XCTAssertTrue(resolved.showBuild)
        XCTAssertEqual(resolved.object.localId, 42)
        XCTAssertEqual(resolved.object.fullId, objectUuid.uuidString)
        XCTAssertEqual(
            resolved.paymentTarget,
            .inWorldObject(id: objectUuid, name: "Vendor Kiosk", localId: 42, ownerId: nil)
        )
    }

    func testObjectPickWithoutResolvedUuidOmitsPaymentTarget() {
        let pick = WorldPickResult(
            localId: 77,
            label: "Crate",
            isHudPrim: false,
            isAvatar: false,
            face: 0,
            uv: SIMD2<Float>(0, 0),
            st: SIMD2<Float>(0, 0),
            worldPosition: SIMD3<Float>(1, 2, 3),
            distanceMeters: 2.0
        )

        let resolved = WorldPickActionResolver.resolve(pick: pick, nearbyObjects: [])
        XCTAssertFalse(resolved.isAvatar)
        XCTAssertTrue(resolved.showTouch)
        XCTAssertTrue(resolved.showBuild)
        XCTAssertNil(resolved.paymentTarget)
        XCTAssertEqual(resolved.object.localId, 77)
    }

    func testAvatarPickOmitsBuildAndTouchAndRoutesResidentPayment() throws {
        let residentUuid = try XCTUnwrap(UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"))
        let pick = WorldPickResult(
            localId: 99,
            label: "Alex Resident",
            isHudPrim: false,
            isAvatar: true,
            face: 0,
            uv: SIMD2<Float>(0, 0),
            st: SIMD2<Float>(0, 0),
            worldPosition: SIMD3<Float>(5, 6, 7),
            distanceMeters: 3.2
        )
        let nearby = [
            TextModeObject(
                localId: 99,
                fullId: residentUuid.uuidString,
                isAvatar: true,
                isAnimeshRoot: false
            ),
        ]

        let resolved = WorldPickActionResolver.resolve(pick: pick, nearbyObjects: nearby)
        XCTAssertTrue(resolved.isAvatar)
        XCTAssertFalse(resolved.showTouch)
        XCTAssertFalse(resolved.showBuild)
        XCTAssertFalse(resolved.showBuy)
        XCTAssertFalse(resolved.showOpen)
        XCTAssertFalse(resolved.showTake)
        XCTAssertFalse(resolved.showTakeCopy)
        XCTAssertFalse(resolved.showDelete)
        XCTAssertFalse(resolved.needsObjectPropertiesFetch)
        XCTAssertEqual(resolved.paymentTarget, .resident(id: residentUuid, name: "Alex Resident"))
    }

    func testWorldPickActionResolverEvaluatesBuyOpenTakeTakeCopyAndDelete() {
        let selfId = UUID()
        let objectId = UUID()
        let pick = WorldPickResult(
            localId: 501,
            fullId: objectId,
            label: "Gift Box",
            isHudPrim: false,
            isAvatar: false,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(128, 128, 22),
            distanceMeters: 2.0,
            clickAction: WorldClickAction.open.rawValue
        )
        let metadata = WorldObjectMetadata(
            localId: 501,
            fullId: objectId,
            name: "Gift Box",
            ownerId: selfId,
            saleType: 2,
            salePrice: 150,
            baseMask: ObjectTakePolicy.permCopy,
            ownerMask: ObjectTakePolicy.permCopy,
            everyoneMask: 0,
            clickAction: WorldClickAction.open.rawValue
        )
        let capabilities = LinkpointBaseCapabilities(
            objectProperties: true,
            taskInventory: true,
            taskInventoryCopy: true,
            buyObject: true,
            deleteObject: true,
            takeObject: true,
            takeObjectCopy: true
        )

        let resolved = WorldPickActionResolver.resolve(
            pick: pick,
            nearbyObjects: [],
            metadata: metadata,
            hasActiveSession: true,
            capabilities: capabilities,
            selfId: selfId,
            canPreviewPurchase: true,
            canMutateContents: true
        )

        XCTAssertEqual(resolved.clickAction, .open)
        XCTAssertTrue(resolved.isForSale)
        XCTAssertTrue(resolved.showBuy)
        XCTAssertEqual(resolved.formattedBuyLabel, "Buy L$150")
        XCTAssertTrue(resolved.showOpen)
        XCTAssertTrue(resolved.showTake)
        XCTAssertTrue(resolved.showTakeCopy)
        XCTAssertTrue(resolved.showDelete)
        XCTAssertFalse(resolved.needsObjectPropertiesFetch)
    }

    func testWorldPickActionResolverRequestsPropertiesWhenUncachedAndGatesNonOwnerTake() {
        let selfId = UUID()
        let otherOwnerId = UUID()
        let objectId = UUID()
        let pick = WorldPickResult(
            localId: 502,
            fullId: objectId,
            label: "Public Bench",
            isHudPrim: false,
            isAvatar: false,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(128, 128, 22),
            distanceMeters: 2.5
        )

        let uncached = WorldPickActionResolver.resolve(
            pick: pick,
            nearbyObjects: [],
            hasActiveSession: true,
            capabilities: LinkpointBaseCapabilities(takeObject: true, takeObjectCopy: true),
            selfId: selfId
        )
        XCTAssertTrue(uncached.needsObjectPropertiesFetch)
        XCTAssertFalse(uncached.showBuy)
        XCTAssertFalse(uncached.showTake)
        XCTAssertFalse(uncached.showTakeCopy)

        let anyoneCopyMetadata = WorldObjectMetadata(
            localId: 502,
            fullId: objectId,
            name: "Public Bench",
            ownerId: otherOwnerId,
            everyoneMask: ObjectTakePolicy.permCopy
        )
        let resolvedAnyoneCopy = WorldPickActionResolver.resolve(
            pick: pick,
            nearbyObjects: [],
            metadata: anyoneCopyMetadata,
            hasActiveSession: true,
            capabilities: LinkpointBaseCapabilities(takeObject: true, takeObjectCopy: true),
            selfId: selfId
        )
        XCTAssertFalse(resolvedAnyoneCopy.needsObjectPropertiesFetch)
        XCTAssertFalse(resolvedAnyoneCopy.showTake)
        XCTAssertTrue(resolvedAnyoneCopy.showTakeCopy)
    }

    func testWorldPickActionResolverGatesDerenderForObjectsHudDisconnectedAndAvatars() {
        let selfId = UUID()
        let objectId = UUID()
        let residentId = UUID()

        let inWorldObject = WorldPickResult(
            localId: 601,
            fullId: objectId,
            label: "Neon Sign",
            isHudPrim: false,
            isAvatar: false,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(10, 20, 22),
            distanceMeters: 3.0
        )
        let connectedObject = WorldPickActionResolver.resolve(
            pick: inWorldObject,
            nearbyObjects: [],
            hasActiveSession: true
        )
        XCTAssertTrue(connectedObject.showDerender)

        let disconnectedObject = WorldPickActionResolver.resolve(
            pick: inWorldObject,
            nearbyObjects: [],
            hasActiveSession: false
        )
        XCTAssertFalse(disconnectedObject.showDerender)

        let unresolvedUuidObject = WorldPickResult(
            localId: 602,
            fullId: nil,
            label: "Unresolved Prim",
            isHudPrim: false,
            isAvatar: false,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(10, 20, 22),
            distanceMeters: 3.0
        )
        XCTAssertFalse(
            WorldPickActionResolver.resolve(
                pick: unresolvedUuidObject,
                nearbyObjects: [],
                hasActiveSession: true
            ).showDerender
        )

        let hudPrim = WorldPickResult(
            localId: 603,
            fullId: objectId,
            label: "HUD Button",
            isHudPrim: true,
            isAvatar: false,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: .zero,
            distanceMeters: 0.5
        )
        XCTAssertFalse(
            WorldPickActionResolver.resolve(
                pick: hudPrim,
                nearbyObjects: [],
                hasActiveSession: true
            ).showDerender
        )

        let otherAvatar = WorldPickResult(
            localId: 604,
            fullId: residentId,
            label: "Taylor Resident",
            isHudPrim: false,
            isAvatar: true,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(12, 22, 22),
            distanceMeters: 4.0
        )
        let resolvedOtherAvatar = WorldPickActionResolver.resolve(
            pick: otherAvatar,
            nearbyObjects: [],
            hasActiveSession: true,
            avatarContext: WorldPickAvatarContext(signedInAgentId: selfId, isConnected: true)
        )
        XCTAssertFalse(resolvedOtherAvatar.showDerender)
        let derenderAction = resolvedOtherAvatar.avatarActions.first { $0.kind == .derender }
        let blacklistAction = resolvedOtherAvatar.avatarActions.first { $0.kind == .derenderBlacklist }
        XCTAssertEqual(derenderAction?.section, .moderationAndInfo)
        XCTAssertEqual(derenderAction?.isEnabled, true)
        XCTAssertEqual(derenderAction?.isDestructive, false)
        XCTAssertEqual(blacklistAction?.section, .moderationAndInfo)
        XCTAssertEqual(blacklistAction?.isEnabled, true)
        XCTAssertEqual(blacklistAction?.isDestructive, true)

        let selfAvatar = WorldPickResult(
            localId: 605,
            fullId: selfId,
            label: "Local Resident",
            isHudPrim: false,
            isAvatar: true,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(10, 20, 22),
            distanceMeters: 0.5
        )
        let resolvedSelfAvatar = WorldPickActionResolver.resolve(
            pick: selfAvatar,
            nearbyObjects: [],
            hasActiveSession: true,
            avatarContext: WorldPickAvatarContext(signedInAgentId: selfId, isConnected: true)
        )
        XCTAssertFalse(resolvedSelfAvatar.showDerender)
        XCTAssertFalse(resolvedSelfAvatar.avatarActions.contains { $0.kind == .derender })
        XCTAssertFalse(resolvedSelfAvatar.avatarActions.contains { $0.kind == .derenderBlacklist })
    }

    // MARK: - RlvaAuditPolicy

    func testRlvaAuditSnapshotDisabledDefaultsToAllowAll() {
        let store = RlvaRestrictionStore()
        let snapshot = RlvaAuditPolicy.snapshot(from: store)
        XCTAssertFalse(snapshot.enabled)
        XCTAssertEqual(snapshot.totalRestrictionCount, 0)
        XCTAssertTrue(snapshot.objectGroups.isEmpty)
        XCTAssertTrue(snapshot.gates.allSatisfy(\.allowed))
        XCTAssertFalse(snapshot.visionSphereActive)
    }

    func testRlvaAuditSnapshotReflectsActiveRestrictionsAndGates() throws {
        var store = RlvaRestrictionStore()
        store.enabled = true
        let collarId = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-1234567890ab"))
        _ = store.handle(object: collarId, behaviour: "setenv", option: "", param: "n")
        _ = store.handle(object: collarId, behaviour: "showinv", option: "", param: "n")

        let snapshot = RlvaAuditPolicy.snapshot(from: store)
        XCTAssertTrue(snapshot.enabled)
        XCTAssertEqual(snapshot.totalRestrictionCount, 2)
        XCTAssertEqual(snapshot.objectGroups.count, 1)
        XCTAssertEqual(snapshot.objectGroups.first?.id, collarId)
        XCTAssertEqual(snapshot.objectGroups.first?.restrictions, ["setenv", "showinv"])
        XCTAssertEqual(snapshot.gates.first { $0.id == "setenv" }?.allowed, false)
        XCTAssertEqual(snapshot.gates.first { $0.id == "showinv" }?.allowed, false)
        XCTAssertEqual(snapshot.gates.first { $0.id == "showworldmap" }?.allowed, true)
    }

    // MARK: - WorldToolsMenuItem.poser

    func testWorldToolsMenuPoserGatingPreservesRestState() {
        var cockpit = WorldCockpitState()
        XCTAssertFalse(cockpit.poserAvailable)
        XCTAssertFalse(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.poser))

        cockpit.poserAvailable = true
        XCTAssertTrue(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.poser))
        XCTAssertEqual(WorldToolsMenuItem.poser.testTag, "world_poser_chip")
        XCTAssertEqual(WorldToolsMenuItem.poser.label, "Poser")
    }

    // MARK: - CLICK_ACTION_IGNORE pass-through (mirror cycle 1035)

    func testClickActionIgnore1035() {
        typealias Node = WorldClickActionNode
        typealias Policy = WorldClickActionIgnorePolicy
        let ignoreRoot = Node(localId: 803, clickAction: .ignore)
        let child = Node(localId: 804, parentId: 803)
        let seat = Node(localId: 810, clickAction: .ignore)
        let avatar = Node(
            localId: 811, parentId: 810, isAvatar: true,
            clickAction: .ignore
        )
        let worn = Node(localId: 812, parentId: 811)
        let disabled = Node(localId: 805, clickAction: .disabled)
        let nodes = [803: ignoreRoot, 810: seat, 811: avatar]
        let lookup: (Int64) -> Node? = { nodes[$0] }

        // Direct and inherited IGNORE skip; DISABLED blocks.
        XCTAssertTrue(Policy.shouldSkipInPick(
            node: ignoreRoot, lookup: lookup,
            ignoreClickActionIgnore: true))
        XCTAssertTrue(Policy.shouldSkipInPick(
            node: child, lookup: lookup,
            ignoreClickActionIgnore: true))
        XCTAssertFalse(Policy.shouldSkipInPick(
            node: disabled, lookup: lookup,
            ignoreClickActionIgnore: true))
        // Pass-through off (build mode) selects the IGNORE prim.
        XCTAssertFalse(Policy.shouldSkipInPick(
            node: ignoreRoot, lookup: lookup,
            ignoreClickActionIgnore: false))
        // Avatars never skip and never inherit from a seat;
        // a worn prim stops at its avatar parent.
        XCTAssertFalse(Policy.shouldSkipInPick(
            node: avatar, lookup: lookup,
            ignoreClickActionIgnore: true))
        XCTAssertEqual(
            Policy.resolveEffective(node: worn, lookup: lookup),
            .touch)
        // Missing parent: fallback root only when non-avatar
        // and not the node itself.
        let orphan = Node(localId: 900, parentId: 999)
        XCTAssertEqual(
            Policy.resolveEffective(
                node: orphan, lookup: lookup,
                fallbackRoot: ignoreRoot),
            .ignore)
        XCTAssertEqual(
            Policy.resolveEffective(
                node: orphan, lookup: lookup,
                fallbackRoot: avatar),
            .touch)
        XCTAssertEqual(
            Policy.resolveEffective(
                node: orphan, lookup: lookup,
                fallbackRoot: orphan),
            .touch)
        // Mode rule: build selection or build filter disables
        // pass-through; ordinary touch pick enables it.
        XCTAssertTrue(Policy.ignoreClickActionIgnore(
            buildModeSelectionActive: false,
            hasBuildPickFilter: false))
        XCTAssertFalse(Policy.ignoreClickActionIgnore(
            buildModeSelectionActive: true,
            hasBuildPickFilter: false))
        XCTAssertFalse(Policy.ignoreClickActionIgnore(
            buildModeSelectionActive: false,
            hasBuildPickFilter: true))
    }
}

// Session 2018: chat-bar width budget (Android
// 906e9f47 emoji button now counted; numbers are
// Android WorldChatBarWidthBudgetTest verbatim).
final class WorldChatBarWidthBudgetPolicyTests: XCTestCase {
    private typealias Policy = WorldChatBarWidthBudgetPolicy

    func testCountsEveryVisibleControlIncludingEmoji() {
        XCTAssertEqual(Policy.nonCompactButtonCount(
            speechRecognitionAvailable: false,
            showHistoryRecallTrigger: false), 6)
        XCTAssertEqual(Policy.nonCompactButtonCount(
            speechRecognitionAvailable: true,
            showHistoryRecallTrigger: false), 7)
        XCTAssertEqual(Policy.nonCompactButtonCount(
            speechRecognitionAvailable: false,
            showHistoryRecallTrigger: true), 7)
        XCTAssertEqual(Policy.nonCompactButtonCount(
            speechRecognitionAvailable: true,
            showHistoryRecallTrigger: true), 8)
    }

    func testSevenButtonsCompactAt560FitAt620() {
        // Standard 4 pt gap, 44 pt badge + 6 pt spacing.
        XCTAssertEqual(Policy.nonCompactMinWidthPt(
            targetSizePt: 48, itemSpacingPt: 4,
            inlineChromeWidthPt: 50), 590)
        XCTAssertEqual(Policy.nonCompactRemainingInputWidthPt(
            availableWidthPt: 560, targetSizePt: 48,
            itemSpacingPt: 4, inlineChromeWidthPt: 50), 130)
        XCTAssertTrue(Policy.shouldUseCompactForWidthBudget(
            availableWidthPt: 560, targetSizePt: 48,
            itemSpacingPt: 4, inlineChromeWidthPt: 50))
        XCTAssertFalse(Policy.shouldUseCompactForWidthBudget(
            availableWidthPt: 620, targetSizePt: 48,
            itemSpacingPt: 4, inlineChromeWidthPt: 50))
        for scaledTarget in [CGFloat(60), 67.2] {
            XCTAssertTrue(Policy.shouldUseCompactForWidthBudget(
                availableWidthPt: 620,
                targetSizePt: scaledTarget,
                itemSpacingPt: 4, inlineChromeWidthPt: 50))
        }
    }

    func testEightButtonsStayInlineOnTablet() {
        let count = Policy.nonCompactButtonCount(
            speechRecognitionAvailable: true,
            showHistoryRecallTrigger: true)
        for (available, target) in [
            (CGFloat(680), CGFloat(48)),
            (CGFloat(850), CGFloat(60)),
            (CGFloat(952), CGFloat(67.2)),
        ] {
            XCTAssertFalse(Policy.shouldUseCompactForWidthBudget(
                availableWidthPt: available,
                targetSizePt: target, buttonCount: count,
                itemSpacingPt: 4, inlineChromeWidthPt: 50))
        }
    }

    func testGarbageNeverForcesCompact() {
        XCTAssertFalse(Policy.shouldUseCompactForWidthBudget(
            availableWidthPt: 0, targetSizePt: 48,
            itemSpacingPt: 4))
        XCTAssertFalse(Policy.shouldUseCompactForWidthBudget(
            availableWidthPt: .nan, targetSizePt: 48,
            itemSpacingPt: 4))
        XCTAssertEqual(Policy.nonCompactRemainingInputWidthPt(
            availableWidthPt: .infinity, targetSizePt: 48,
            itemSpacingPt: 4), 0)
        // Target below the touch floor resolves up.
        XCTAssertEqual(Policy.nonCompactMinWidthPt(
            targetSizePt: 20, itemSpacingPt: 4,
            inlineChromeWidthPt: 50), 590)
    }

    // MARK: - Targeted Texture Refresh Gating & Collection

    func testWorldPickActionResolverGatesTextureRefreshForObjectsAndAvatars() {
        let objectPick = WorldPickResult(
            localId: 700,
            fullId: UUID(),
            label: "Display Wall",
            isHudPrim: false,
            isAvatar: false,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(10, 10, 22),
            distanceMeters: 2.5
        )
        let connectedObject = WorldPickActionResolver.resolve(
            pick: objectPick,
            nearbyObjects: [],
            hasActiveSession: true
        )
        XCTAssertTrue(connectedObject.showTextureRefresh)

        let offlineObject = WorldPickActionResolver.resolve(
            pick: objectPick,
            nearbyObjects: [],
            hasActiveSession: false
        )
        XCTAssertFalse(offlineObject.showTextureRefresh)

        let selfId = UUID()
        let otherId = UUID()
        let avatarPick = WorldPickResult(
            localId: 701,
            fullId: otherId,
            label: "Alex Resident",
            isHudPrim: false,
            isAvatar: true,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(12, 10, 22),
            distanceMeters: 3.0
        )

        let connectedAvatar = WorldPickActionResolver.resolve(
            pick: avatarPick,
            nearbyObjects: [],
            hasActiveSession: true,
            avatarContext: WorldPickAvatarContext(signedInAgentId: selfId, isConnected: true)
        )
        XCTAssertFalse(connectedAvatar.showTextureRefresh)
        let connectedAvatarRefresh = connectedAvatar.avatarActions.first { $0.kind == .textureRefresh }
        XCTAssertEqual(connectedAvatarRefresh?.isEnabled, true)
        XCTAssertNil(connectedAvatarRefresh?.disabledReason)
        XCTAssertEqual(connectedAvatarRefresh?.l10nKey, L10n.World.actionTextureRefresh.rawValue)

        let offlineAvatar = WorldPickActionResolver.resolve(
            pick: avatarPick,
            nearbyObjects: [],
            hasActiveSession: false,
            avatarContext: WorldPickAvatarContext(signedInAgentId: selfId, isConnected: false)
        )
        let offlineAvatarRefresh = offlineAvatar.avatarActions.first { $0.kind == .textureRefresh }
        XCTAssertEqual(offlineAvatarRefresh?.isEnabled, false)
        XCTAssertNotNil(offlineAvatarRefresh?.disabledReason)

        let selfPick = WorldPickResult(
            localId: 702,
            fullId: selfId,
            label: "Self Resident",
            isHudPrim: false,
            isAvatar: true,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(12, 10, 22),
            distanceMeters: 0.5
        )
        let connectedSelf = WorldPickActionResolver.resolve(
            pick: selfPick,
            nearbyObjects: [],
            hasActiveSession: true,
            avatarContext: WorldPickAvatarContext(signedInAgentId: selfId, isConnected: true)
        )
        XCTAssertTrue(connectedSelf.isSelfAvatar)
        XCTAssertEqual(
            connectedSelf.avatarActions.first { $0.kind == .textureRefresh }?.isEnabled,
            true
        )
    }

    func testWorldTextureRefreshCollectorGathersLinksetFaceAndAvatarTexturesWhileSkippingSentinels() {
        let diffuseRoot = UUID()
        let normalFace0 = UUID()
        let mrFace0 = UUID()
        let emissiveFace0 = UUID()
        let face1Tex = UUID()
        let childSculptTex = UUID()
        let meshSculptAsset = UUID()
        let bakedHead = UUID()
        let attachmentTex = UUID()
        let localTex = UUID(uuidString: "4c504c54-4c54-4002-8000-000000000002")!
        let unrelatedTex = UUID()

        let rootPrim = WorldRenderPrim(
            localId: 10,
            name: "Root",
            position: .zero,
            defaultTextureId: diffuseRoot,
            faceAppearances: [
                0: WorldPrimFaceAppearance(
                    faceIndex: 0,
                    textureId: diffuseRoot,
                    normalTextureId: normalFace0,
                    metallicRoughnessTextureId: mrFace0,
                    emissiveTextureId: emissiveFace0
                ),
                1: WorldPrimFaceAppearance(
                    faceIndex: 1,
                    textureId: face1Tex
                ),
                2: WorldPrimFaceAppearance(
                    faceIndex: 2,
                    textureId: localTex
                ),
                3: WorldPrimFaceAppearance(
                    faceIndex: 3,
                    textureId: AvatarTextureSlots.blankId
                ),
            ]
        )
        let childSculpt = WorldRenderPrim(
            localId: 11,
            name: "Sculpt Child",
            position: .zero,
            parentId: 10,
            sculptAssetId: childSculptTex,
            sculptKind: .sculpt,
            sculptType: 1,
            defaultTextureId: AvatarTextureSlots.nullId
        )
        let childMesh = WorldRenderPrim(
            localId: 12,
            name: "Mesh Child",
            position: .zero,
            parentId: 10,
            sculptAssetId: meshSculptAsset,
            sculptKind: .mesh,
            sculptType: 5
        )
        let unrelatedPrim = WorldRenderPrim(
            localId: 99,
            name: "Unrelated",
            position: .zero,
            defaultTextureId: unrelatedTex
        )

        let avatarId = UUID()
        let avatarPrim = WorldRenderPrim(
            localId: 50,
            name: "Self Avatar",
            position: .zero,
            isAvatar: true,
            fullId: avatarId,
            isSelfAvatar: true
        )
        let wornAttachment = WorldRenderPrim(
            localId: 51,
            name: "Hat",
            position: .zero,
            parentId: 50,
            defaultTextureId: attachmentTex,
            attachmentPoint: 2
        )

        let prims: [Int64: WorldRenderPrim] = [
            10: rootPrim,
            11: childSculpt,
            12: childMesh,
            50: avatarPrim,
            51: wornAttachment,
            99: unrelatedPrim,
        ]

        // Selecting a child collects the entire linkset (excluding mesh sculpt, local, blank, null, unrelated).
        let linksetIds = WorldTextureRefreshCollector.collectObjectTextureIds(
            targetLocalId: 11,
            primsByLocalId: prims
        )
        XCTAssertEqual(
            linksetIds,
            [diffuseRoot, normalFace0, mrFace0, emissiveFace0, face1Tex, childSculptTex]
        )

        // Single face mode collects only that face's maps.
        let face0Ids = WorldTextureRefreshCollector.collectObjectTextureIds(
            targetLocalId: 10,
            primsByLocalId: prims,
            faceIndex: 0
        )
        XCTAssertEqual(face0Ids, [diffuseRoot, normalFace0, mrFace0, emissiveFace0])

        // Single face with only synthetic local texture produces empty set.
        let face2Ids = WorldTextureRefreshCollector.collectObjectTextureIds(
            targetLocalId: 10,
            primsByLocalId: prims,
            faceIndex: 2
        )
        XCTAssertTrue(face2Ids.isEmpty)

        // Avatar collection gathers baked textures + worn attachment textures.
        let avatarIds = WorldTextureRefreshCollector.collectAvatarTextureIds(
            avatarId: avatarId,
            primsByLocalId: prims,
            bakedTextureIds: [AvatarTextureSlots.headBaked: bakedHead]
        )
        XCTAssertEqual(avatarIds, [bakedHead, attachmentTex])
    }
}

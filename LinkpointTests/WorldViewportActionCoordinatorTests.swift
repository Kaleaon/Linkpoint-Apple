// WorldViewportActionCoordinatorTests.swift — Unit tests for
// WorldViewportActionCoordinator, WorldPickResult metadata, CommerceInventoryStore
// sitOnObject, CameraDirectorStore sit-camera mode clearing, and BaseWorldRenderEngine
// direct camera mode switching.

import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WorldViewportActionCoordinatorTests: XCTestCase {
    // MARK: - WorldPickResult Metadata from WorldRenderPrim

    func testRayPickerPropagatesFullIdScriptedAnimeshAndHoverText() {
        let primId = UUID()
        let prim = WorldRenderPrim(
            localId: 42,
            name: "Vendor Kiosk",
            hoverText: "Click to Pay L$50",
            position: SIMD3<Float>(0, 5, 1.5),
            scale: SIMD3<Float>(2, 2, 2),
            isAvatar: false,
            isScripted: true,
            fullId: primId,
            isAnimesh: true
        )
        let pose = WorldEngineCameraPose(
            eye: SIMD3<Float>(0, 0, 1.5),
            center: SIMD3<Float>(0, 5, 1.5),
            up: SIMD3<Float>(0, 0, 1),
            fovDegrees: 60.0
        )

        let hit = WorldSceneRayPicker.pickPrim(
            at: SIMD2<Float>(200, 200),
            viewportSize: SIMD2<Float>(400, 400),
            pose: pose,
            prims: [prim]
        )

        XCTAssertNotNil(hit)
        XCTAssertEqual(hit?.localId, 42)
        XCTAssertEqual(hit?.fullId, primId)
        XCTAssertEqual(hit?.isScripted, true)
        XCTAssertEqual(hit?.isAnimesh, true)
        XCTAssertEqual(hit?.hoverText, "Click to Pay L$50")
    }

    // MARK: - CommerceInventoryStore.sitOnObject

    @MainActor
    func testCommerceInventoryStoreSitOnObjectForwardsToCallback() {
        let store = CommerceInventoryStore()
        let chairId = UUID()
        var capturedId: UUID?
        var capturedLocalId: Int64?

        XCTAssertFalse(store.sitOnObject(objectId: chairId, localId: 101))

        store.onSitOnObject = { objectId, localId in
            capturedId = objectId
            capturedLocalId = localId
            return true
        }

        XCTAssertTrue(store.sitOnObject(objectId: chairId, localId: 101))
        XCTAssertEqual(capturedId, chairId)
        XCTAssertEqual(capturedLocalId, 101)
    }

    // MARK: - World Tools Menu Resolution (Cycle 534)

    func testResolveToolsMenuItemsCoversSearchQuickTouchRlvaPhotoAndEep() {
        let context = WorldToolHostContext()

        let search = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .search,
            selectedPick: nil,
            canOpenEepEditor: true,
            context: context
        )
        XCTAssertEqual(search.action, .presentSearchSheet)

        let quickTouch = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .quickTouch,
            selectedPick: nil,
            canOpenEepEditor: true,
            context: context
        )
        XCTAssertEqual(quickTouch.action, .toggleQuickTouch)

        let rlva = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .rlva,
            selectedPick: nil,
            canOpenEepEditor: true,
            context: context
        )
        XCTAssertEqual(rlva.tool, .rlvaAudit)
        XCTAssertEqual(rlva.hostResolution.host, .modalSheet)
        XCTAssertEqual(rlva.action, .presentRlvaAuditSheet)

        let photo = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .photo,
            selectedPick: nil,
            canOpenEepEditor: true,
            context: context
        )
        XCTAssertEqual(photo.tool, .phototools)
        XCTAssertEqual(photo.hostResolution.host, .dockedViewport)
        XCTAssertEqual(photo.action, .presentSnapshotPreview)

        let eep = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .eepEditor,
            selectedPick: nil,
            canOpenEepEditor: true,
            context: context
        )
        XCTAssertEqual(eep.tool, .eepEditor)
        XCTAssertEqual(eep.hostResolution.host, .dockedViewport)
        XCTAssertEqual(eep.action, .openDockedEepEditor)

        let eepUnavailable = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .eepEditor,
            selectedPick: nil,
            canOpenEepEditor: false,
            context: context
        )
        XCTAssertEqual(eepUnavailable.action, .unavailable)
    }

    func testResolveToolsMenuSuspendsPolicyToolsInZenOrPickContext() {
        let zenContext = WorldToolHostContext(zenMode: true)
        let suspendedRlva = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .rlva,
            selectedPick: nil,
            canOpenEepEditor: true,
            context: zenContext
        )
        XCTAssertEqual(suspendedRlva.action, .suspended(.zenMode))
        XCTAssertEqual(suspendedRlva.hostResolution.host, .none)

        let pickContext = WorldToolHostContext(pickPresent: true)
        let suspendedEep = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .eepEditor,
            selectedPick: nil,
            canOpenEepEditor: true,
            context: pickContext
        )
        XCTAssertEqual(suspendedEep.action, .suspended(.pickPresent))
        XCTAssertEqual(suspendedEep.hostResolution.host, .none)
    }

    // MARK: - Camera Mode Mapping & Sit-Camera Clearing (Cycle 549)

    func testCameraModeRoundTripMappingMatchesCouplingPolicy() {
        let pairs: [(CameraRigMode, CameraModeValue)] = [
            (.follow, .thirdPerson),
            (.mouselook, .mouselook),
            (.freeOrbit, .orbit),
            (.cameraPan, .flycam),
        ]
        for (rigMode, coreMode) in pairs {
            XCTAssertEqual(WorldViewportActionCoordinator.cameraModeValue(from: rigMode), coreMode)
            XCTAssertEqual(WorldViewportActionCoordinator.cameraRigMode(from: coreMode), rigMode)
        }
    }

    func testCameraModeSelectionClearsActiveSitOverrideAcrossAllModes() {
        let activeOverride = SitCameraTransitionPolicy.Override(
            eyeOffset: CameraVec3(x: 0, y: -2.0, z: 1.0),
            atOffset: CameraVec3(x: 0, y: 0, z: 0.5),
            frameOrigin: nil,
            frameRotation: nil
        )

        for target in CameraModeValue.allCases {
            let expectedRig = WorldViewportActionCoordinator.cameraRigMode(from: target)
            let result = WorldViewportActionCoordinator.applyCameraModeSelection(
                target: target,
                currentRigMode: .follow,
                sitOverride: activeOverride
            )
            XCTAssertEqual(result.rigMode, expectedRig)
            XCTAssertEqual(result.cameraModeValue, target)
            XCTAssertNil(result.sitOverride)
            XCTAssertTrue(result.clearedSitOverride)
            XCTAssertEqual(result.hudLabel, expectedRig.label)
            XCTAssertNotNil(result.announcement)
        }

        // Selecting Mouselook while already in Mouselook stays in Mouselook and still clears override.
        let stayMouselook = WorldViewportActionCoordinator.applyCameraModeSelection(
            target: .mouselook,
            currentRigMode: .mouselook,
            sitOverride: activeOverride
        )
        XCTAssertEqual(stayMouselook.rigMode, .mouselook)
        XCTAssertEqual(stayMouselook.cameraModeValue, .mouselook)
        XCTAssertNil(stayMouselook.sitOverride)
        XCTAssertTrue(stayMouselook.clearedSitOverride)
    }

    @MainActor
    func testCameraDirectorStoreSelectModeClearsSitOverrideAndDrivesCoreCamera() {
        let store = CameraDirectorStore()
        store.bindSession(gridKey: "agni", name: "Test Resident")

        var drivenStates: [CameraStateValue] = []
        store.onDriveCoreCamera = { state in
            drivenStates.append(state)
        }

        let sitOverride = SitCameraTransitionPolicy.Override(
            eyeOffset: CameraVec3(x: 1, y: 0, z: 1),
            atOffset: .zero,
            frameOrigin: nil,
            frameRotation: nil
        )
        store.installSitCameraOverride(sitOverride)
        XCTAssertNotNil(store.sitCameraOverride)

        let result = store.selectCameraMode(.orbit)
        XCTAssertEqual(result.rigMode, .freeOrbit)
        XCTAssertEqual(result.cameraModeValue, .orbit)
        XCTAssertTrue(result.clearedSitOverride)
        XCTAssertNil(store.sitCameraOverride)
        XCTAssertEqual(store.cameraState?.mode, .orbit)
        XCTAssertEqual(drivenStates.last?.mode, .orbit)

        let cycleResult = store.cycleCameraMode(from: .freeOrbit)
        XCTAssertEqual(cycleResult.rigMode, .cameraPan)
        XCTAssertEqual(store.cameraState?.mode, .flycam)
        XCTAssertEqual(drivenStates.last?.mode, .flycam)
    }

    func testBaseWorldRenderEngineSetCameraModeUpdatesRigMode() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        engine.setCameraMode(.freeOrbit)
        XCTAssertEqual(engine.cameraState.mode, .freeOrbit)

        engine.setCameraMode(.cameraPan)
        XCTAssertEqual(engine.cameraState.mode, .cameraPan)

        engine.setCameraMode(.mouselook)
        XCTAssertEqual(engine.cameraState.mode, .mouselook)

        engine.setCameraMode(.follow)
        XCTAssertEqual(engine.cameraState.mode, .follow)
    }

    // MARK: - Picked Object Pay, Inspect, Sit, and RLVa Audit Helpers

    func testPaymentTargetAndInspectObjectForPickedPrimAndAvatar() {
        let vendorId = UUID()
        let vendorPick = WorldPickResult(
            localId: 77,
            fullId: vendorId,
            label: "Coffee Vendor",
            isHudPrim: false,
            isAvatar: false,
            isScripted: true,
            isAnimesh: false,
            hoverText: "L$25",
            face: 1,
            uv: SIMD2<Float>(0.5, 0.5),
            st: SIMD2<Float>(0.5, 0.5),
            worldPosition: SIMD3<Float>(10, 10, 22),
            distanceMeters: 2.5
        )

        XCTAssertTrue(WorldViewportActionCoordinator.canSit(on: vendorPick))
        XCTAssertEqual(
            WorldViewportActionCoordinator.paymentTarget(for: vendorPick),
            .inWorldObject(id: vendorId, name: "Coffee Vendor", localId: 77, ownerId: nil)
        )
        let inspectedVendor = WorldViewportActionCoordinator.inspectObject(for: vendorPick)
        XCTAssertEqual(inspectedVendor.localId, 77)
        XCTAssertEqual(inspectedVendor.fullId, vendorId.uuidString)
        XCTAssertFalse(inspectedVendor.isAvatar)
        XCTAssertFalse(inspectedVendor.isAnimeshRoot)

        let missingUuidPick = WorldPickResult(
            localId: 88,
            fullId: nil,
            label: "Unresolved Prim",
            isHudPrim: false,
            isAvatar: false,
            isAnimesh: true,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: .zero,
            distanceMeters: 3.0
        )
        XCTAssertNil(WorldViewportActionCoordinator.paymentTarget(for: missingUuidPick))
        let inspectedAnimesh = WorldViewportActionCoordinator.inspectObject(for: missingUuidPick)
        XCTAssertTrue(inspectedAnimesh.isAnimeshRoot)
        XCTAssertNil(inspectedAnimesh.fullId)

        let avatarId = UUID()
        let avatarPick = WorldPickResult(
            localId: 99,
            fullId: avatarId,
            label: "Alex Resident",
            isHudPrim: false,
            isAvatar: true,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: .zero,
            distanceMeters: 1.8
        )
        XCTAssertFalse(WorldViewportActionCoordinator.canSit(on: avatarPick))
        XCTAssertEqual(
            WorldViewportActionCoordinator.paymentTarget(for: avatarPick),
            .resident(id: avatarId, name: "Alex Resident")
        )
    }

    func testRlvaAuditSnapshotProjectsActiveRestrictions() {
        var store = RlvaRestrictionStore(enabled: true)
        let collarId = UUID()
        _ = store.handle(object: collarId, behaviour: "tplm", option: "", param: "n")
        _ = store.handle(object: collarId, behaviour: "setenv", option: "", param: "n")

        let snapshot = WorldViewportActionCoordinator.rlvaAuditSnapshot(from: store)
        XCTAssertTrue(snapshot.enabled)
        XCTAssertEqual(snapshot.totalRestrictionCount, 2)
        XCTAssertEqual(snapshot.objectGroups.count, 1)
        XCTAssertEqual(snapshot.objectGroups.first?.id, collarId)
        XCTAssertEqual(snapshot.objectGroups.first?.restrictions, ["setenv", "tplm"])
        XCTAssertFalse(snapshot.gates.isEmpty)
    }

    func testResolveToolsMenuActionHandlesPoser() {
        let poser = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .poser,
            selectedPick: nil,
            canOpenEepEditor: true
        )
        XCTAssertEqual(poser.tool, .poser)
        XCTAssertEqual(poser.action, .presentPoserSheet)
    }

    func testResolveToolsMenuBuildStudioPropagatesPickedFullId() {
        let objectId = UUID()
        let pick = WorldPickResult(
            localId: 77,
            fullId: objectId,
            label: "Sculpted Bench",
            isHudPrim: false,
            isAvatar: false,
            face: 2,
            uv: .zero,
            st: .zero,
            worldPosition: .zero,
            distanceMeters: 2.5
        )
        let resolved = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .buildStudio,
            selectedPick: pick,
            canOpenEepEditor: true
        )
        XCTAssertEqual(resolved.tool, .buildStudio)
        XCTAssertEqual(
            resolved.action,
            .presentBuildStudio(
                localId: 77,
                objectId: objectId,
                label: "Sculpted Bench",
                initialFaceIndex: 2
            )
        )

        let unselected = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .buildStudio,
            selectedPick: nil,
            canOpenEepEditor: true
        )
        XCTAssertEqual(
            unselected.action,
            .presentBuildStudio(
                localId: 0,
                objectId: nil,
                label: "Selected Object",
                initialFaceIndex: -1
            )
        )
    }

    // MARK: - Unified Avatar Pick Policy

    func testAvatarPickPolicyReturnsOrderedSocialCameraCommerceAndModerationActions() {
        let selfId = UUID()
        let residentId = UUID()
        let pick = WorldPickResult(
            localId: 120,
            fullId: residentId,
            label: "Maya Resident",
            isHudPrim: false,
            isAvatar: true,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(12, 34, 22),
            distanceMeters: 4.0
        )

        let resolved = WorldPickActionResolver.resolve(
            pick: pick,
            nearbyObjects: [],
            avatarContext: WorldPickAvatarContext(
                signedInAgentId: selfId,
                isFriend: false,
                isMuted: false,
                isConnected: true
            )
        )

        XCTAssertTrue(resolved.isAvatar)
        XCTAssertFalse(resolved.isSelfAvatar)
        XCTAssertFalse(resolved.showTouch)
        XCTAssertFalse(resolved.showBuild)
        XCTAssertEqual(resolved.avatarId, residentId)
        XCTAssertEqual(resolved.paymentTarget, .resident(id: residentId, name: "Maya Resident"))
        XCTAssertEqual(
            resolved.avatarActions.map(\.kind),
            [.profile, .sendIm, .addFriend, .offerTeleport, .pay, .zoomIn, .toggleMute, .inspect]
        )
        XCTAssertTrue(resolved.avatarActions.allSatisfy(\.isEnabled))

        let muteAction = resolved.avatarActions.first { $0.kind == .toggleMute }
        XCTAssertEqual(muteAction?.label, "Mute")
        XCTAssertEqual(muteAction?.isDestructive, true)

        // Friend and muted state updates labels, enabled flag, and destructive flag.
        let friendMutedResolved = WorldPickActionResolver.resolve(
            pick: pick,
            nearbyObjects: [],
            avatarContext: WorldPickAvatarContext(
                signedInAgentId: selfId,
                isFriend: true,
                isMuted: true,
                isConnected: true
            )
        )
        let friendAction = friendMutedResolved.avatarActions.first { $0.kind == .addFriend }
        XCTAssertEqual(friendAction?.label, "Friends")
        XCTAssertEqual(friendAction?.isEnabled, false)
        XCTAssertNotNil(friendAction?.disabledReason)

        let unmuteAction = friendMutedResolved.avatarActions.first { $0.kind == .toggleMute }
        XCTAssertEqual(unmuteAction?.label, "Unmute")
        XCTAssertEqual(unmuteAction?.isDestructive, false)
        XCTAssertEqual(unmuteAction?.isEnabled, true)
    }

    func testAvatarPickPolicyHidesSelfInvalidActionsForSignedInUser() {
        let selfId = UUID()
        let selfPick = WorldPickResult(
            localId: 121,
            fullId: selfId,
            label: "Self Resident",
            isHudPrim: false,
            isAvatar: true,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(5, 5, 22),
            distanceMeters: 0.5
        )

        let resolved = WorldPickActionResolver.resolve(
            pick: selfPick,
            nearbyObjects: [],
            avatarContext: WorldPickAvatarContext(
                signedInAgentId: selfId,
                isFriend: false,
                isMuted: false,
                isConnected: true
            )
        )

        XCTAssertTrue(resolved.isAvatar)
        XCTAssertTrue(resolved.isSelfAvatar)
        XCTAssertNil(resolved.paymentTarget)
        XCTAssertEqual(resolved.avatarActions.map(\.kind), [.profile, .zoomIn, .inspect])
        XCTAssertTrue(resolved.avatarActions.allSatisfy(\.isEnabled))
    }

    func testAvatarPickPolicyDisablesUuidDependentActionsWhenFullIdIsNil() {
        let unresolvedPick = WorldPickResult(
            localId: 122,
            fullId: nil,
            label: "Nearby Resident",
            isHudPrim: false,
            isAvatar: true,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(8, 9, 22),
            distanceMeters: 3.1
        )

        let resolved = WorldPickActionResolver.resolve(
            pick: unresolvedPick,
            nearbyObjects: [],
            avatarContext: WorldPickAvatarContext(
                signedInAgentId: UUID(),
                isFriend: false,
                isMuted: false,
                isConnected: true
            )
        )

        XCTAssertTrue(resolved.isAvatar)
        XCTAssertFalse(resolved.isSelfAvatar)
        XCTAssertNil(resolved.avatarId)
        XCTAssertNil(resolved.paymentTarget)

        for action in resolved.avatarActions {
            switch action.kind {
            case .zoomIn, .inspect:
                XCTAssertTrue(action.isEnabled, "\(action.kind) should remain enabled without UUID")
                XCTAssertNil(action.disabledReason)
            case .profile, .sendIm, .addFriend, .offerTeleport, .pay, .toggleMute:
                XCTAssertFalse(action.isEnabled, "\(action.kind) should be disabled without UUID")
                XCTAssertNotNil(action.disabledReason)
            }
        }
    }

    func testAvatarPickPolicyDisablesNetworkSocialActionsWhenDisconnected() {
        let residentId = UUID()
        let pick = WorldPickResult(
            localId: 123,
            fullId: residentId,
            label: "Offline Target",
            isHudPrim: false,
            isAvatar: true,
            face: 0,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(2, 3, 22),
            distanceMeters: 2.0
        )

        let resolved = WorldPickActionResolver.resolve(
            pick: pick,
            nearbyObjects: [],
            avatarContext: WorldPickAvatarContext(
                signedInAgentId: UUID(),
                isFriend: false,
                isMuted: false,
                isConnected: false
            )
        )

        for action in resolved.avatarActions {
            switch action.kind {
            case .profile, .zoomIn, .inspect:
                XCTAssertTrue(action.isEnabled, "\(action.kind) should remain enabled when disconnected")
            case .sendIm, .addFriend, .offerTeleport, .pay, .toggleMute:
                XCTAssertFalse(action.isEnabled, "\(action.kind) should be disabled when disconnected")
                XCTAssertNotNil(action.disabledReason)
            }
        }
    }

    func testObjectPickPreservesObjectActionsAndLeavesAvatarActionsEmpty() {
        let objectId = UUID()
        let primPick = WorldPickResult(
            localId: 124,
            fullId: objectId,
            label: "Wooden Chair",
            isHudPrim: false,
            isAvatar: false,
            face: 1,
            uv: .zero,
            st: .zero,
            worldPosition: SIMD3<Float>(1, 2, 22),
            distanceMeters: 1.5
        )

        let resolved = WorldPickActionResolver.resolve(
            pick: primPick,
            nearbyObjects: [],
            avatarContext: WorldPickAvatarContext(
                signedInAgentId: UUID(),
                isFriend: false,
                isMuted: false,
                isConnected: true
            )
        )

        XCTAssertFalse(resolved.isAvatar)
        XCTAssertFalse(resolved.isSelfAvatar)
        XCTAssertNil(resolved.avatarId)
        XCTAssertTrue(resolved.showTouch)
        XCTAssertTrue(resolved.showBuild)
        XCTAssertTrue(resolved.avatarActions.isEmpty)
        XCTAssertEqual(
            resolved.paymentTarget,
            .inWorldObject(id: objectId, name: "Wooden Chair", localId: 124, ownerId: nil)
        )
    }

    // MARK: - Camera FocusOn Transition

    func testCameraFocusOnClearsSitOverrideEntersFreeOrbitFramesTargetAndResetsToFollow() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        engine.avatarPosition = SIMD3<Float>(10, 10, 20)
        engine.hoverHeight = 0
        _ = engine.cameraState.applySitCamera(
            eyeOffset: CameraVec3(x: 0, y: -2, z: 1),
            atOffset: CameraVec3(x: 0, y: 0, z: 0.5),
            forceMouselook: false
        )
        XCTAssertNotNil(engine.cameraState.sitOverride)

        let target = SIMD3<Float>(30, 40, 22)
        engine.focusOn(target: target, distance: 2.5)

        XCTAssertEqual(engine.cameraState.mode, .freeOrbit)
        XCTAssertTrue(engine.cameraState.hasFocusTarget)
        XCTAssertEqual(engine.cameraState.focusTarget, CameraVec3(x: 30, y: 40, z: 22))
        XCTAssertNil(engine.cameraState.sitOverride)
        XCTAssertEqual(engine.cameraState.distance, 2.5, accuracy: 0.001)

        let focusedPose = engine.cameraPose
        XCTAssertEqual(focusedPose.center.x, target.x, accuracy: 0.001)
        XCTAssertEqual(focusedPose.center.y, target.y, accuracy: 0.001)
        XCTAssertEqual(focusedPose.center.z, target.z, accuracy: 0.001)
        XCTAssertEqual(simd_distance(focusedPose.eye, focusedPose.center), 2.5, accuracy: 0.01)

        engine.resetCamera()
        XCTAssertEqual(engine.cameraState.mode, .follow)
        XCTAssertFalse(engine.cameraState.hasFocusTarget)
        XCTAssertNil(engine.cameraState.focusTarget)

        let followPose = engine.cameraPose
        XCTAssertEqual(followPose.center.x, engine.avatarPosition.x, accuracy: 0.001)
        XCTAssertEqual(followPose.center.y, engine.avatarPosition.y, accuracy: 0.001)
    }
}

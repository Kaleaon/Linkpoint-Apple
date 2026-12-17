// AvatarHealthTests.swift — Unit tests for Avatar Health modal routing,
// AvatarPoseCoordinator skeleton reset, DockedViewportPolicy modal overlay
// gating, RevokePermissions/ForceScriptControlRelease dispatch, and the
// auto-reset skeleton on stand-up preference.

import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AvatarHealthTests: XCTestCase {
    // MARK: - WorldToolsMenu & WorldViewportActionCoordinator Routing

    func testWorldToolsMenuAvatarHealthMetadataAndVisibility() {
        XCTAssertEqual(WorldToolsMenuItem.avatarHealth.testTag, "world_avatar_health_chip")
        XCTAssertEqual(WorldToolsMenuItem.avatarHealth.label, "Avatar Health")
        XCTAssertEqual(WorldToolsMenuItem.avatarHealth.systemImage, "heart.text.square.fill")
        XCTAssertTrue(WorldToolsMenu.hostSupportedItems.contains(.avatarHealth))

        var cockpit = WorldCockpitState()
        let defaultMenu = WorldToolsMenu(cockpit: cockpit)
        XCTAssertFalse(defaultMenu.visibleItems.contains(.avatarHealth))

        cockpit.avatarHealthAvailable = true
        let enabledMenu = WorldToolsMenu(cockpit: cockpit)
        XCTAssertTrue(enabledMenu.visibleItems.contains(.avatarHealth))
    }

    func testWorldViewportActionCoordinatorRoutesAvatarHealthAsModalSheet() {
        let context = WorldToolHostContext()
        let resolution = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .avatarHealth,
            selectedPick: nil,
            canOpenEepEditor: true,
            context: context
        )
        XCTAssertEqual(resolution.tool, .avatarHealth)
        XCTAssertEqual(resolution.hostResolution.host, .modalSheet)
        XCTAssertNil(resolution.hostResolution.suspension)
        XCTAssertTrue(resolution.hostResolution.scrimShown)
        XCTAssertFalse(resolution.hostResolution.viewportTouchPassesThrough)
        XCTAssertEqual(resolution.action, .presentAvatarHealthSheet)
    }

    func testWorldViewportActionCoordinatorSuspendsAvatarHealthUnderZenMode() {
        var context = WorldToolHostContext()
        context.zenMode = true

        let resolution = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .avatarHealth,
            selectedPick: nil,
            canOpenEepEditor: true,
            context: context
        )
        XCTAssertEqual(resolution.tool, .avatarHealth)
        XCTAssertEqual(resolution.hostResolution.host, .none)
        XCTAssertEqual(resolution.hostResolution.suspension, .zenMode)
        XCTAssertEqual(resolution.action, .suspended(.zenMode))
    }

    // MARK: - DockedViewportPolicy Modal Overlay Gating

    func testDockedWorldToolAvatarHealthGatesWorldInputAsModalSheet() {
        XCTAssertEqual(DockedWorldTool.avatarHealth.hostKind, .modalSheet)
        XCTAssertTrue(DockedWorldTool.avatarHealth.presentsScrim)
        XCTAssertTrue(
            DockedViewportPolicy.overlayOpen(
                activeTool: .avatarHealth,
                cameraControlsExpanded: false
            )
        )

        let plan = DockedViewportPolicy.hardwareInputPlan(
            worldActive: true,
            viewportFocused: true,
            textInputFocused: false,
            activeTool: .avatarHealth,
            cameraControlsExpanded: false
        )
        XCTAssertTrue(plan.overlayOpen)
        XCTAssertFalse(plan.keyboardLocomotionAllowed)
        XCTAssertFalse(plan.gamepadLocomotionAllowed)
        XCTAssertFalse(plan.touchJoystickAllowed)
        XCTAssertTrue(plan.navigationKeysPassThrough)
    }

    // MARK: - AvatarPoseCoordinator Skeleton Reset

    func testAvatarPoseCoordinatorResetSkeletonClearsSelfOverridesAndMarksDirty() {
        let coordinator = AvatarPoseCoordinator()
        let selfId: Int64 = 1001
        let remoteId: Int64 = 2002

        coordinator.updateJointOverrides([
            selfId: ["mPelvis": SIMD3<Float>(0, 0, 0.25)],
            remoteId: ["mPelvis": SIMD3<Float>(0, 0, 0.5)],
        ])
        coordinator.selfPoserOverrides = [
            "mHead": PoserQuat(x: 0.1, y: 0.2, z: 0.3, w: 0.9),
        ]
        coordinator.notePoseStepped(localId: selfId, phaseSeconds: 3.5)
        coordinator.notePoseStepped(localId: remoteId, phaseSeconds: 4.0)

        XCTAssertFalse(coordinator.state(for: selfId).overridesDirty)
        XCTAssertFalse(coordinator.state(for: selfId).jointPosOverrides.isEmpty)
        XCTAssertFalse(coordinator.poserOverrides(isSelf: true).isEmpty)

        let dirtied = coordinator.resetSkeleton(for: selfId)
        XCTAssertEqual(dirtied, [selfId])

        let selfState = coordinator.state(for: selfId)
        XCTAssertTrue(selfState.jointPosOverrides.isEmpty)
        XCTAssertTrue(selfState.overridesDirty)
        XCTAssertEqual(selfState.phaseSeconds, 0)
        XCTAssertTrue(coordinator.poserOverrides(isSelf: true).isEmpty)

        // Remote avatar overrides remain untouched when resetting selfId.
        let remoteState = coordinator.state(for: remoteId)
        XCTAssertEqual(remoteState.jointPosOverrides["mPelvis"], SIMD3<Float>(0, 0, 0.5))
        XCTAssertFalse(remoteState.overridesDirty)
    }

    func testBaseWorldRenderEngineForceSelfSkeletonReskinBumpsRevision() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        engine.updateSelfPoserOverrides([
            "mTorso": PoserQuat(x: 0, y: 0.25, z: 0, w: 0.968),
        ])
        let revisionBefore = engine.selfAvatarRigRevision

        engine.forceSelfSkeletonReskin()

        XCTAssertTrue(engine.selfPoserOverrides.overrides(isSelf: true).isEmpty)
        XCTAssertEqual(engine.selfAvatarRigRevision, revisionBefore &+ 1)
    }

    // MARK: - Revoke Permissions & Release Controls Dispatch

    @MainActor
    func testStopAnimationsAndRevokePermissionsDispatchesLow193AndLow192WhenConnected() {
        let store = CommerceInventoryStore()
        var stopAllCount = 0
        var dispatchedMessages: [ScriptWireIdPolicy.Message] = []

        store.onStopAllAnimations = {
            stopAllCount += 1
        }
        store.onDispatchScriptWireMessage = { message in
            dispatchedMessages.append(message)
            return true
        }

        // Offline returns .offline without invoking network callbacks.
        XCTAssertEqual(store.stopAnimationsAndRevokePermissions(), .offline)
        XCTAssertEqual(stopAllCount, 0)
        XCTAssertTrue(dispatchedMessages.isEmpty)

        // Connected stops animations and dispatches Low 193 & Low 192.
        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: UUID())
        let result = store.stopAnimationsAndRevokePermissions()
        XCTAssertEqual(stopAllCount, 1)
        XCTAssertEqual(
            dispatchedMessages,
            [
                ScriptWireIdPolicy.revokePermissions,
                ScriptWireIdPolicy.forceScriptControlRelease,
            ]
        )
        XCTAssertEqual(
            result,
            .sent(wireIds: [
                ScriptWireIdPolicy.revokePermissions.wireId,
                ScriptWireIdPolicy.forceScriptControlRelease.wireId,
            ])
        )
    }

    @MainActor
    func testStopAnimationsAndRevokePermissionsReportsTransportUnavailableHonestly() {
        let store = CommerceInventoryStore()
        var stopAllCount = 0
        store.onStopAllAnimations = {
            stopAllCount += 1
        }
        store.onDispatchScriptWireMessage = { _ in false }
        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: UUID())

        let result = store.stopAnimationsAndRevokePermissions()
        XCTAssertEqual(stopAllCount, 1)
        XCTAssertEqual(result, .transportUnavailable(stoppedAnimations: true))
    }

    // MARK: - RenderingSettingsStore Reset & Auto-Reset Preference

    @MainActor
    func testRenderingSettingsStoreResetSelfSkeletonAndAutoResetPreference() {
        let store = RenderingSettingsStore()
        let key = RenderingSettingsStore.autoResetSkeletonAfterStandUpDefaultsKey
        let previousValue = UserDefaults.standard.object(forKey: key)
        defer {
            if let previousValue {
                UserDefaults.standard.set(previousValue, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }

        store.setAutoResetSkeletonAfterStandUp(true)
        XCTAssertTrue(store.autoResetSkeletonAfterStandUp)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: key))

        store.setAutoResetSkeletonAfterStandUp(false)
        XCTAssertFalse(store.autoResetSkeletonAfterStandUp)
        XCTAssertFalse(UserDefaults.standard.bool(forKey: key))

        let tokenBefore = store.selfSkeletonResetToken
        store.avatarPoseCoordinator.updateJointOverrides([
            77: ["mHead": SIMD3<Float>(0.1, 0, 0)],
        ])
        store.avatarPoseCoordinator.notePoseStepped(localId: 77, phaseSeconds: 1.0)

        let dirtied = store.resetSelfSkeleton(localId: 77)
        XCTAssertEqual(dirtied, [77])
        XCTAssertEqual(store.selfSkeletonResetToken, tokenBefore &+ 1)
        XCTAssertTrue(store.avatarPoseCoordinator.state(for: 77).overridesDirty)
        XCTAssertTrue(store.avatarPoseCoordinator.state(for: 77).jointPosOverrides.isEmpty)
    }

    // MARK: - SessionToolSheet & L10n Wiring

    func testSessionToolSheetAndLocalizedKeyPresence() {
        XCTAssertEqual(SessionToolSheet.avatarHealth.id, "avatarHealth")
        XCTAssertEqual(L10n.Outfits.resetSkeleton.rawValue, "outfits.reset_skeleton")
    }
}

// DesktopShellControlsTests.swift — Pure-Swift unit tests for macOS desktop
// command routing (`ShellCommandRouter`), `CameraRigCouplingState` &
// `BaseWorldRenderEngine` desktop orbit/pan math, and AppKit right-click vs
// drag threshold disambiguation (`DesktopPointerGestureClassifier`).

#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class DesktopShellControlsTests: XCTestCase {
    // MARK: - ShellCommandRouter Dispatch & Window Routing

    @MainActor
    func testShellCommandRouterDispatchesCommandsAndIncrementsSequence() {
        let router = ShellCommandRouter()
        var openedWindows: [LinkpointDesktopWindow] = []
        router.openWindowHandler = { openedWindows.append($0) }

        XCTAssertNil(router.lastCommand)
        XCTAssertEqual(router.sequence, 0)

        router.send(.openLocalChat)
        XCTAssertEqual(router.lastCommand, .openLocalChat)
        XCTAssertEqual(router.sequence, 1)
        XCTAssertEqual(openedWindows, [.localChat])

        router.send(.openInventory)
        XCTAssertEqual(router.lastCommand, .openInventory)
        XCTAssertEqual(router.sequence, 2)
        XCTAssertEqual(openedWindows, [.localChat, .inventory])

        router.send(.openWorldMap)
        XCTAssertEqual(router.lastCommand, .openWorldMap)
        XCTAssertEqual(router.sequence, 3)
        XCTAssertEqual(openedWindows, [.localChat, .inventory, .worldMap])

        router.send(.cycleCameraMode)
        XCTAssertEqual(router.lastCommand, .cycleCameraMode)
        XCTAssertEqual(router.sequence, 4)
        XCTAssertEqual(openedWindows.count, 3)

        router.send(.setCameraMode(.freeOrbit))
        XCTAssertEqual(router.lastCommand, .setCameraMode(.freeOrbit))
        XCTAssertEqual(router.sequence, 5)

        router.send(.snapCamera(.front))
        XCTAssertEqual(router.lastCommand, .snapCamera(.front))
        XCTAssertEqual(router.sequence, 6)

        router.send(.resetCamera)
        XCTAssertEqual(router.lastCommand, .resetCamera)
        XCTAssertEqual(router.sequence, 7)

        router.send(.sitOnGround)
        XCTAssertEqual(router.lastCommand, .sitOnGround)
        XCTAssertEqual(router.sequence, 8)
        XCTAssertEqual(openedWindows.count, 3)
    }

    @MainActor
    func testShellCommandRouterBuildStudioSelectionOpensBuildWindow() {
        let router = ShellCommandRouter()
        var openedWindows: [LinkpointDesktopWindow] = []
        router.openWindowHandler = { openedWindows.append($0) }

        let objectId = UUID()
        let selection = DesktopBuildStudioSelection(
            localId: 4242,
            objectId: objectId,
            label: "Timber Crate",
            initialFaceIndex: 2
        )
        router.openBuildStudio(for: selection)

        XCTAssertEqual(router.activeBuildStudioSelection, selection)
        XCTAssertEqual(router.lastCommand, .openBuildStudio)
        XCTAssertEqual(router.sequence, 1)
        XCTAssertEqual(openedWindows, [.buildStudio])

        router.selectBuildStudioTarget(nil)
        XCTAssertNil(router.activeBuildStudioSelection)
    }

    @MainActor
    func testDesktopWindowMappingCoversFourDetachableScenesOnly() {
        XCTAssertEqual(ShellCommandRouter.desktopWindow(for: .openLocalChat), .localChat)
        XCTAssertEqual(ShellCommandRouter.desktopWindow(for: .openInventory), .inventory)
        XCTAssertEqual(ShellCommandRouter.desktopWindow(for: .openWorldMap), .worldMap)
        XCTAssertEqual(ShellCommandRouter.desktopWindow(for: .openBuildStudio), .buildStudio)

        XCTAssertNil(ShellCommandRouter.desktopWindow(for: .openSettings))
        XCTAssertNil(ShellCommandRouter.desktopWindow(for: .toggleHud))
        XCTAssertNil(ShellCommandRouter.desktopWindow(for: .toggleWornHuds))
        XCTAssertNil(ShellCommandRouter.desktopWindow(for: .cycleCameraMode))
        XCTAssertNil(ShellCommandRouter.desktopWindow(for: .resetCamera))
        XCTAssertNil(ShellCommandRouter.desktopWindow(for: .openPeople))
        XCTAssertNil(ShellCommandRouter.desktopWindow(for: .openAppearance))
        XCTAssertNil(ShellCommandRouter.desktopWindow(for: .sitOnGround))
        XCTAssertNil(ShellCommandRouter.desktopWindow(for: .standUp))
    }

    @MainActor
    func testToggleWornHudsCommandDispatchesWithoutOpeningWindow() {
        let router = ShellCommandRouter()
        var openedWindows: [LinkpointDesktopWindow] = []
        router.openWindowHandler = { openedWindows.append($0) }

        router.send(.toggleWornHuds)
        XCTAssertEqual(router.lastCommand, .toggleWornHuds)
        XCTAssertEqual(router.sequence, 1)
        XCTAssertTrue(openedWindows.isEmpty)
    }

    // MARK: - CameraRigCouplingState & BaseWorldRenderEngine Desktop Orbit / Pan

    func testCameraRigCouplingDesktopOrbitAndPanMath() {
        var rig = CameraRigCouplingState()
        rig.enterMovementFollow(avatarYaw: 0.5)
        let initialYaw = rig.yaw
        let initialPitch = rig.pitch

        rig.orbit(deltaYaw: 0.3, deltaPitch: 0.2)
        XCTAssertEqual(rig.yaw, CameraRigCouplingPolicy.wrapAngle(initialYaw + 0.3), accuracy: 1e-5)
        // Outside mouselook, positive deltaPitch tilts look up by decreasing stored pitch.
        XCTAssertEqual(rig.pitch, initialPitch - 0.2, accuracy: 1e-5)

        // Non-finite deltas are safely ignored.
        let yawBeforeNaN = rig.yaw
        let pitchBeforeNaN = rig.pitch
        rig.orbit(deltaYaw: .nan, deltaPitch: .infinity)
        XCTAssertEqual(rig.yaw, yawBeforeNaN, accuracy: 1e-5)
        XCTAssertEqual(rig.pitch, pitchBeforeNaN, accuracy: 1e-5)

        // Pan automatically transitions to cameraPan and offsets along right/up basis.
        rig.pan(deltaRight: 1.5, deltaUp: 0.75)
        XCTAssertEqual(rig.mode, .cameraPan)
        XCTAssertEqual(rig.freeOffset.x, sin(rig.yaw) * 1.5, accuracy: 1e-4)
        XCTAssertEqual(rig.freeOffset.y, -cos(rig.yaw) * 1.5, accuracy: 1e-4)
        XCTAssertEqual(rig.freeOffset.z, 0.75, accuracy: 1e-4)

        // Non-finite pan deltas leave offset untouched.
        let offsetBeforeNaN = rig.freeOffset
        rig.pan(deltaRight: .nan, deltaUp: 1.0)
        XCTAssertEqual(rig.freeOffset, offsetBeforeNaN)
    }

    func testWorldRenderEngineDesktopOrbitDecouplesFollowWithoutTurningAvatar() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        let avatarYaw: Float = 0.8
        engine.avatarYaw = avatarYaw
        engine.cameraState.enterMovementFollow(avatarYaw: avatarYaw)

        var coupledYawChanges = 0
        engine.onCoupledAvatarYawChanged = { _ in
            coupledYawChanges += 1
        }

        engine.handleDesktopOrbit(deltaX: -100, deltaY: -50)

        XCTAssertEqual(engine.cameraState.mode, .freeOrbit)
        XCTAssertEqual(engine.avatarYaw, avatarYaw, accuracy: 1e-5)
        XCTAssertEqual(coupledYawChanges, 0)
        XCTAssertGreaterThan(
            abs(CameraRigCouplingPolicy.wrapAngle(engine.cameraState.yaw - avatarYaw)),
            0.5
        )
    }

    func testWorldRenderEngineDesktopPanWorksDirectlyFromFollowMode() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        engine.avatarYaw = 0.0
        engine.cameraState.enterMovementFollow(avatarYaw: 0.0)

        engine.handleDesktopPan(deltaX: -80, deltaY: 60)

        XCTAssertEqual(engine.cameraState.mode, .cameraPan)
        XCTAssertEqual(engine.avatarYaw, 0.0, accuracy: 1e-5)
        XCTAssertTrue(
            abs(engine.cameraState.freeOffset.x) > 1e-4
                || abs(engine.cameraState.freeOffset.y) > 1e-4
        )
        XCTAssertGreaterThan(engine.cameraState.freeOffset.z, 1e-4)
    }

    func testWorldRenderEngineDesktopOrbitAndPanIgnoreZeroAndNonFiniteDeltas() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        engine.cameraState.enterMovementFollow(avatarYaw: 0.25)
        let before = engine.cameraState

        engine.handleDesktopOrbit(deltaX: 0, deltaY: 0)
        engine.handleDesktopOrbit(deltaX: .nan, deltaY: 10)
        engine.handleDesktopPan(deltaX: 0, deltaY: 0)
        engine.handleDesktopPan(deltaX: 10, deltaY: .infinity)

        XCTAssertEqual(engine.cameraState.mode, before.mode)
        XCTAssertEqual(engine.cameraState.yaw, before.yaw, accuracy: 1e-5)
        XCTAssertEqual(engine.cameraState.pitch, before.pitch, accuracy: 1e-5)
        XCTAssertEqual(engine.cameraState.freeOffset, before.freeOffset)
    }

    // MARK: - Pointer Gesture & Right-Click vs Drag Disambiguation

    func testDesktopPointerDragModeClassification() {
        XCTAssertEqual(
            DesktopPointerGestureClassifier.classifyDragMode(button: .left, modifiers: []),
            .worldDrag
        )
        XCTAssertEqual(
            DesktopPointerGestureClassifier.classifyDragMode(button: .left, modifiers: [.option]),
            .cameraOrbit
        )
        XCTAssertEqual(
            DesktopPointerGestureClassifier.classifyDragMode(button: .left, modifiers: [.command, .option]),
            .cameraPan
        )
        XCTAssertEqual(
            DesktopPointerGestureClassifier.classifyDragMode(button: .right, modifiers: []),
            .cameraOrbit
        )
        XCTAssertEqual(
            DesktopPointerGestureClassifier.classifyDragMode(button: .other, modifiers: []),
            .cameraPan
        )
    }

    func testRightClickVersusRightDragThresholdDisambiguation() {
        let down = CGPoint(x: 200, y: 150)
        let threshold = DesktopPointerGestureClassifier.secondaryDragThresholdPt

        // Small jitter within threshold counts as a right-click context menu pick.
        let jitter = CGPoint(x: 203, y: 153)
        XCTAssertFalse(
            DesktopPointerGestureClassifier.exceedsDragThreshold(
                downPoint: down,
                currentPoint: jitter,
                thresholdPt: threshold
            )
        )
        XCTAssertTrue(
            DesktopPointerGestureClassifier.shouldTreatAsClick(
                downPoint: down,
                upPoint: jitter,
                didDrag: false,
                elapsedMs: 120,
                maxClickMs: 500,
                thresholdPt: threshold
            )
        )

        // Movement exceeding threshold switches to orbit drag and suppresses context menu.
        let draggedPoint = CGPoint(x: 205, y: 153)
        XCTAssertTrue(
            DesktopPointerGestureClassifier.exceedsDragThreshold(
                downPoint: down,
                currentPoint: draggedPoint,
                thresholdPt: threshold
            )
        )
        XCTAssertFalse(
            DesktopPointerGestureClassifier.shouldTreatAsClick(
                downPoint: down,
                upPoint: draggedPoint,
                didDrag: false,
                elapsedMs: 120,
                maxClickMs: 500,
                thresholdPt: threshold
            )
        )

        // Returning to origin after dragging still suppresses context menu.
        XCTAssertFalse(
            DesktopPointerGestureClassifier.shouldTreatAsClick(
                downPoint: down,
                upPoint: down,
                didDrag: true,
                elapsedMs: 120,
                maxClickMs: 500,
                thresholdPt: threshold
            )
        )

        // Long press without VoiceOver does not trigger click; VoiceOver allows slow clicks.
        XCTAssertFalse(
            DesktopPointerGestureClassifier.shouldTreatAsClick(
                downPoint: down,
                upPoint: down,
                didDrag: false,
                elapsedMs: 650,
                maxClickMs: 500,
                thresholdPt: threshold,
                isVoiceOverRunning: false
            )
        )
        XCTAssertTrue(
            DesktopPointerGestureClassifier.shouldTreatAsClick(
                downPoint: down,
                upPoint: down,
                didDrag: false,
                elapsedMs: 650,
                maxClickMs: 500,
                thresholdPt: threshold,
                isVoiceOverRunning: true
            )
        )
    }
}

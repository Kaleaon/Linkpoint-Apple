import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WorldHardwareInputAdapterTests: XCTestCase {
    // MARK: - GCExtendedGamepad element → WorldGamepadButton mapping

    func testAllSixteenGamepadElementsMapToExpectedWorldButtons() {
        let expected: [(WorldGamepadElement, WorldGamepadButton)] = [
            (.buttonA, .buttonA),
            (.buttonB, .buttonB),
            (.buttonX, .buttonX),
            (.buttonY, .buttonY),
            (.leftShoulder, .l1),
            (.rightShoulder, .r1),
            (.leftTrigger, .l2),
            (.rightTrigger, .r2),
            (.leftThumbstickButton, .l3),
            (.rightThumbstickButton, .r3),
            (.buttonMenu, .start),
            (.buttonOptions, .select),
            (.dpadUp, .dpadUp),
            (.dpadDown, .dpadDown),
            (.dpadLeft, .dpadLeft),
            (.dpadRight, .dpadRight),
        ]
        XCTAssertEqual(WorldGamepadElement.allCases.count, 16)
        for (element, button) in expected {
            XCTAssertEqual(WorldHardwareInputAdapter.button(for: element), button)
        }
        let mappedSet = Set(WorldGamepadElement.allCases.map { WorldHardwareInputAdapter.button(for: $0) })
        XCTAssertEqual(mappedSet.count, 16)
    }

    func testGamepadDisplayNamePrefersVendorNameOverCategory() {
        XCTAssertEqual(
            WorldHardwareInputAdapter.gamepadDisplayName(
                vendorName: "DualSense Wireless Controller",
                productCategory: "DualSense"
            ),
            "DualSense Wireless Controller"
        )
        XCTAssertEqual(
            WorldHardwareInputAdapter.gamepadDisplayName(
                vendorName: "   ",
                productCategory: "Xbox Wireless Controller"
            ),
            "Xbox Wireless Controller"
        )
        XCTAssertEqual(
            WorldHardwareInputAdapter.gamepadDisplayName(
                vendorName: nil,
                productCategory: ""
            ),
            "Game Controller"
        )
    }

    // MARK: - Analog stick & trigger forwarding

    func testLeftAndRightStickYAxisInvertsFromGameControllerToWorldAxes() {
        let controller = WorldInputController(initialConfig: .default)
        controller.worldActive = true

        let adapter = WorldHardwareInputAdapter(controller: controller)
        // Pushing left stick UP on GCController yields +Y; WorldInputController
        // expects forward > 0 when up is pushed.
        adapter.handleLeftStick(gcX: 0, gcY: 1.0)
        XCTAssertEqual(controller.axes.moveForward, 1.0, accuracy: 0.0001)

        // Pushing right stick UP yields positive lookPitch.
        adapter.handleRightStick(gcX: 0.5, gcY: 1.0)
        XCTAssertGreaterThan(controller.axes.lookYaw, 0)
        XCTAssertEqual(controller.axes.lookPitch, 1.0, accuracy: 0.0001)
    }

    func testTriggersForwardAnalogZoomAndEdgeTriggeredButtons() {
        let controller = WorldInputController(initialConfig: .default)
        controller.worldActive = true
        let adapter = WorldHardwareInputAdapter(controller: controller)

        // Analog right trigger zooms in; left trigger zooms out.
        adapter.handleRightTrigger(value: 0.8, pressed: true)
        XCTAssertGreaterThan(controller.axes.zoomDelta, 0)

        adapter.handleRightTrigger(value: 0.0, pressed: false)
        adapter.handleLeftTrigger(value: 0.8, pressed: true)
        XCTAssertLessThan(controller.axes.zoomDelta, 0)
    }

    // MARK: - Connect / disconnect & stuck-input safety

    func testDisconnectWhileInputsHeldClearsHeldActionsAndZeroesSticks() {
        let controller = WorldInputController(initialConfig: .default)
        controller.worldActive = true
        let adapter = WorldHardwareInputAdapter(controller: controller)

        adapter.handleControllerListChanged(["Xbox Wireless Controller"], disconnected: false)
        XCTAssertEqual(controller.connectedGamepads, ["Xbox Wireless Controller"])
        XCTAssertTrue(controller.axes.hardwareActive)

        // Hold D-pad up + deflect both sticks + hold trigger.
        adapter.handleButtonEvent(.dpadUp, pressed: true)
        adapter.handleLeftStick(gcX: -0.7, gcY: 0.9)
        adapter.handleRightStick(gcX: 0.8, gcY: -0.6)
        adapter.handleRightTrigger(value: 1.0, pressed: true)
        XCTAssertGreaterThan(controller.axes.moveForward, 0)
        XCTAssertGreaterThan(controller.axes.lookYaw, 0)

        // Simulate GCControllerDidDisconnect while inputs are held.
        adapter.handleControllerListChanged([], disconnected: true)

        XCTAssertTrue(controller.connectedGamepads.isEmpty)
        XCTAssertEqual(controller.axes.moveForward, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.moveStrafe, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.moveUp, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.turnYaw, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.lookYaw, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.lookPitch, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.zoomDelta, 0, accuracy: 0.0001)
    }

    func testDisconnectWhileVisualMapperActiveClearsLiveTelemetry() {
        let controller = WorldInputController(initialConfig: .default)
        controller.visualMapperActive = true
        let adapter = WorldHardwareInputAdapter(controller: controller)

        adapter.handleButtonEvent(.buttonA, pressed: true)
        adapter.handleLeftStick(gcX: 0.5, gcY: 0.5)
        XCTAssertTrue(controller.gamepadLive.pressedButtons.contains(.buttonA))
        XCTAssertEqual(controller.gamepadLive.leftStickX, 0.5, accuracy: 0.0001)

        adapter.handleControllerListChanged([], disconnected: true)
        XCTAssertTrue(controller.gamepadLive.pressedButtons.isEmpty)
        XCTAssertEqual(controller.gamepadLive.leftStickX, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.gamepadLive.leftStickY, 0, accuracy: 0.0001)
    }

    // MARK: - Press-to-rebind capture & visualMapperActive isolation

    func testCaptureListenerReceivesGamepadPressesFromAdapter() {
        let controller = WorldInputController(initialConfig: .default)
        let adapter = WorldHardwareInputAdapter(controller: controller)

        var captured: WorldCapturedInput?
        controller.captureListener = { captured = $0 }

        adapter.handleButtonEvent(.buttonY, pressed: true)
        XCTAssertEqual(captured, .gamepad(.buttonY))
    }

    // MARK: - Hardware keyboard mapper

    func testHardwareKeyMapperMapsStandardInputsAndPreservesShiftTabTraversal() {
        XCTAssertEqual(WorldHardwareKeyMapper.worldKey(fromInput: "w"), .w)
        XCTAssertEqual(WorldHardwareKeyMapper.worldKey(fromInput: "W"), .w)
        XCTAssertEqual(WorldHardwareKeyMapper.worldKey(fromInput: " "), .space)
        XCTAssertEqual(WorldHardwareKeyMapper.worldKey(fromInput: "\r"), .enter)
        XCTAssertEqual(WorldHardwareKeyMapper.worldKey(fromInput: "\t"), .tab)
        XCTAssertEqual(WorldHardwareKeyMapper.worldKey(fromInput: "\u{1b}"), .escape)
        XCTAssertEqual(WorldHardwareKeyMapper.worldKey(fromInput: "\u{F700}"), .dpadUp)
        XCTAssertNil(WorldHardwareKeyMapper.worldKey(fromInput: ""))
        XCTAssertNil(WorldHardwareKeyMapper.worldKey(fromInput: nil))

        // Verify Shift+Tab traversal rule stays unconsumed even when viewport is focused.
        let controller = WorldInputController(initialConfig: .default)
        controller.worldActive = true
        controller.viewportFocused = true
        XCTAssertFalse(controller.dispatchKeyDirect(.tab, down: true, shift: true))
    }
}

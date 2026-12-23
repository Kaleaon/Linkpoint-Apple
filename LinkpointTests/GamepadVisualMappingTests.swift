import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Gamepad controller mapping visualizer (Mirror Cycle 123) — the
/// Swift mirror of Android `GamepadVisualMappingTest.kt` at
/// Linkpoint-Android `738b1860` ("feat: add gamepad controller
/// mapping visualizer"). Android KeyEvent codes are never used here:
/// the buttons are `WorldGamepadButton` values and the GCController
/// element mapping is the adapter's pin (O-U74-IOS-3).
final class GamepadVisualMappingTests: XCTestCase {
    // MARK: - V123-1: SL Standard defaults (trunk test 1)

    func testStandardSecondLifeGamepadDefaultsMatchJumpCameraAndMovementControls() {
        let cfg = WorldInputConfig.default
        XCTAssertEqual(cfg.matchingGamepadPreset(), .slStandard)

        // Jumping / Flying / Actions
        XCTAssertEqual(cfg.boundButton(for: .jumpFlyUp), .buttonA)
        XCTAssertEqual(cfg.boundButton(for: .crouchFlyDown), .buttonB)
        XCTAssertEqual(cfg.boundButton(for: .interactReticle), .buttonX)
        XCTAssertEqual(cfg.boundButton(for: .toggleFly), .buttonY)

        // Camera rotation / zoom / mouselook / reset
        XCTAssertEqual(cfg.boundButton(for: .toggleMouselook), .r1)
        XCTAssertEqual(cfg.boundButton(for: .zoomOut), .l2)
        XCTAssertEqual(cfg.boundButton(for: .zoomIn), .r2)
        XCTAssertEqual(cfg.boundButton(for: .resetCamera), .r3)

        // Movement D-pad
        XCTAssertEqual(cfg.boundButton(for: .moveForward), .dpadUp)
        XCTAssertEqual(cfg.boundButton(for: .moveBackward), .dpadDown)
        XCTAssertEqual(cfg.boundButton(for: .turnLeft), .dpadLeft)
        XCTAssertEqual(cfg.boundButton(for: .turnRight), .dpadRight)
    }

    // MARK: - V123-2: rebind reassigns + unbinds cleanly (trunk test 2)

    func testVisualButtonRebindReassignsAndUnbindsCleanly() {
        let initial = WorldInputConfig.default
        XCTAssertEqual(initial.actionForGamepadButton(.buttonA), .jumpFlyUp)
        XCTAssertEqual(initial.actionForGamepadButton(.buttonY), .toggleFly)

        // Rebind physical Pad Y to Jump / Fly Up: clears the previous
        // owner of Y and moves Jump to Y.
        let rebound = initial.withGamepadButtonMapped(.buttonY, newAction: .jumpFlyUp)
        XCTAssertEqual(rebound.actionForGamepadButton(.buttonY), .jumpFlyUp)
        XCTAssertNil(rebound.boundButton(for: .toggleFly),
                     "Previous owner Toggle Fly should no longer hold Pad Y")
        XCTAssertNil(rebound.matchingGamepadPreset(),
                     "Custom config should not match any built-in preset")

        // Unbind Pad Y explicitly.
        let cleared = rebound.withGamepadButtonMapped(.buttonY, newAction: nil)
        XCTAssertNil(cleared.actionForGamepadButton(.buttonY))
        XCTAssertNil(cleared.boundButton(for: .jumpFlyUp))
    }

    // MARK: - V123-3: presets + left-stick mode round-trip (trunk test 3)

    func testGamepadPresetsAndLeftStickModeRoundTripThroughSerialization() {
        let flycam = WorldInputConfig.default.withGamepadPreset(.slCameraOrbit)
        XCTAssertEqual(flycam.matchingGamepadPreset(), .slCameraOrbit)
        XCTAssertEqual(flycam.leftStickMode, .slTurn)
        XCTAssertEqual(flycam.boundButton(for: .orbitLeft), .dpadLeft)
        XCTAssertEqual(flycam.boundButton(for: .orbitRight), .dpadRight)

        let parsed = WorldInputConfig.parse(flycam.serialize())
        XCTAssertEqual(parsed.leftStickMode, .slTurn)
        XCTAssertEqual(parsed.matchingGamepadPreset(), .slCameraOrbit)
        XCTAssertEqual(parsed.boundButton(for: .orbitUp), .dpadUp)
        XCTAssertEqual(parsed.boundButton(for: .sitOrStand), .l1)
    }

    // MARK: - V123-4: catalog covers all 16 controls (trunk test 4)

    func testCatalogCoversAllSixteenPhysicalControlsWithLabels() {
        let buttons = GamepadButtonCatalog.allButtons.map { $0.button }
        XCTAssertEqual(buttons.count, 16)
        XCTAssertEqual(Set(buttons).count, 16)

        for spec in GamepadButtonCatalog.allButtons {
            XCTAssertFalse(spec.shortGlyph.isEmpty)
            XCTAssertFalse(spec.fullName.isEmpty)
            XCTAssertFalse(spec.secondLifeHint.isEmpty)
            XCTAssertNotNil(GamepadButtonCatalog.spec(for: spec.button))
        }

        for action in WorldAction.allCases {
            XCTAssertFalse(WorldInputConfig.shortActionLabel(action).isEmpty)
        }
        XCTAssertEqual(WorldInputConfig.shortActionLabel(nil), "Unbound")
    }

    // MARK: - V123-5: visual-mapper telemetry (trunk test 5)

    func testVisualMapperTelemetryTracksGamepadPressesInSettingsWithoutWorldActive() {
        let controller = WorldInputController(initialConfig: .default)
        controller.worldActive = false
        controller.visualMapperActive = true

        // Pressing physical A updates live diagram highlights without
        // consuming UI navigation.
        XCTAssertFalse(controller.dispatchGamepadButton(.buttonA, down: true))
        XCTAssertTrue(controller.gamepadLive.pressedButtons.contains(.buttonA))
        XCTAssertEqual(controller.gamepadLive.lastButton, .buttonA)

        XCTAssertFalse(controller.dispatchGamepadButton(.buttonA, down: false))
        XCTAssertFalse(controller.gamepadLive.pressedButtons.contains(.buttonA))

        controller.visualMapperActive = false
        XCTAssertTrue(controller.gamepadLive.pressedButtons.isEmpty)
        XCTAssertNil(controller.gamepadLive.lastButton)
    }

    func testVisualMapperActiveIsolatesSticksAndTriggersFromWorldAxes() {
        let controller = WorldInputController(initialConfig: .default)
        controller.worldActive = true
        controller.visualMapperActive = true

        var firedActions: [WorldAction] = []
        controller.onAction = { firedActions.append($0) }

        let adapter = WorldHardwareInputAdapter(controller: controller)
        adapter.handleLeftStick(gcX: 0.6, gcY: 0.8)
        adapter.handleRightStick(gcX: -0.5, gcY: 0.4)
        adapter.handleLeftTrigger(value: 0.7, pressed: true)
        adapter.handleRightTrigger(value: 0.9, pressed: true)

        // Visual mapper receives live stick/trigger telemetry (with Y inverted
        // from GameController's +Y-up into Linkpoint's -Y-up space).
        XCTAssertEqual(controller.gamepadLive.leftStickX, 0.6, accuracy: 0.0001)
        XCTAssertEqual(controller.gamepadLive.leftStickY, -0.8, accuracy: 0.0001)
        XCTAssertEqual(controller.gamepadLive.rightStickX, -0.5, accuracy: 0.0001)
        XCTAssertEqual(controller.gamepadLive.rightStickY, -0.4, accuracy: 0.0001)
        XCTAssertEqual(controller.gamepadLive.leftTrigger, 0.7, accuracy: 0.0001)
        XCTAssertEqual(controller.gamepadLive.rightTrigger, 0.9, accuracy: 0.0001)
        XCTAssertTrue(controller.gamepadLive.pressedButtons.contains(.l2))
        XCTAssertTrue(controller.gamepadLive.pressedButtons.contains(.r2))

        // Sticks and triggers must NOT move the 3D world while visualMapperActive is true.
        XCTAssertEqual(controller.axes.moveForward, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.moveStrafe, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.lookYaw, 0, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.lookPitch, 0, accuracy: 0.0001)
        XCTAssertTrue(firedActions.isEmpty)

        // Closing the visual mapper resets live telemetry cleanly.
        controller.visualMapperActive = false
        XCTAssertEqual(controller.gamepadLive, GamepadLiveState())
    }
}

final class GamepadButtonLabelKeysTests: XCTestCase {
    func testAllDiagramButtonsHaveKeys() {
        for spec in GamepadButtonCatalog.allButtons {
            XCTAssertNotNil(
                GamepadButtonLabelKeys.keys(
                    for: spec.button
                ),
                "\(spec.button)"
            )
        }
        XCTAssertEqual(
            GamepadButtonCatalog.allButtons.count, 16
        )
    }

    func testDpadCenterHasNoKeys() {
        XCTAssertNil(
            GamepadButtonLabelKeys.keys(
                for: .dpadCenter
            )
        )
    }

    func testKeyShapes() {
        XCTAssertEqual(
            GamepadButtonLabelKeys.keys(for: .buttonA)?
                .name.rawValue,
            "settings_controller_button_a"
        )
        XCTAssertEqual(
            GamepadButtonLabelKeys.keys(for: .l3)?
                .hint.rawValue,
            "settings_controller_button_thumbl_sl_hint"
        )
        XCTAssertEqual(
            GamepadButtonLabelKeys.keys(for: .r3)?
                .name.rawValue,
            "settings_controller_button_thumbr"
        )
    }

    func testResolveDegradesToFallback() {
        let key = "settings_controller_button_a"
        XCTAssertEqual(
            GamepadButtonLabelKeys.resolve(
                nil, key: key, fallback: "A / Cross"
            ),
            "A / Cross"
        )
        XCTAssertEqual(
            GamepadButtonLabelKeys.resolve(
                "  ", key: key, fallback: "A / Cross"
            ),
            "A / Cross"
        )
        XCTAssertEqual(
            GamepadButtonLabelKeys.resolve(
                key, key: key, fallback: "A / Cross"
            ),
            "A / Cross"
        )
        XCTAssertEqual(
            GamepadButtonLabelKeys.resolve(
                "A / Croix", key: key,
                fallback: "A / Cross"
            ),
            "A / Croix"
        )
    }
}

final class GamepadHotspotStateLabelsTests: XCTestCase {
    private func resolve(
        _ table: [String: String]
    ) -> (L10nKey) -> String {
        { table[$0.rawValue] ?? $0.rawValue }
    }

    func testQuantizePercent10() {
        XCTAssertEqual(
            GamepadHotspotStateLabels
                .quantizePercent10(0), 0
        )
        XCTAssertEqual(
            GamepadHotspotStateLabels
                .quantizePercent10(0.04), 0
        )
        XCTAssertEqual(
            GamepadHotspotStateLabels
                .quantizePercent10(0.44), 40
        )
        XCTAssertEqual(
            GamepadHotspotStateLabels
                .quantizePercent10(1.4), 100
        )
        XCTAssertEqual(
            GamepadHotspotStateLabels
                .quantizePercent10(.nan), 0
        )
        XCTAssertEqual(
            GamepadHotspotStateLabels
                .quantizeSignedPercent10(-0.44), -40
        )
        XCTAssertEqual(
            GamepadHotspotStateLabels
                .quantizeSignedPercent10(-2), -100
        )
    }

    func testStateValueComposition() {
        let table = [
            "settings_controller_mapping_state_pressed":
                "Appuye",
            "settings_controller_mapping_state_pulled":
                "Tire %1$lld%%",
        ]
        XCTAssertNil(
            GamepadHotspotStateLabels.stateValue(
                pressed: false, analogPull: 0,
                resolve: resolve(table)
            )
        )
        XCTAssertEqual(
            GamepadHotspotStateLabels.stateValue(
                pressed: true, analogPull: 0,
                resolve: resolve(table)
            ),
            "Appuye"
        )
        XCTAssertEqual(
            GamepadHotspotStateLabels.stateValue(
                pressed: true, analogPull: 0.44,
                resolve: resolve(table)
            ),
            "Appuye, Tire 40%"
        )
    }

    func testStateValueDegradesToEnglish() {
        XCTAssertEqual(
            GamepadHotspotStateLabels.stateValue(
                pressed: false, analogPull: 0.9,
                resolve: resolve([:])
            ),
            "Pulled 90%"
        )
        let bad = [
            "settings_controller_mapping_state_pulled":
                "Tire sans jeton",
        ]
        XCTAssertEqual(
            GamepadHotspotStateLabels.stateValue(
                pressed: false, analogPull: 0.5,
                resolve: resolve(bad)
            ),
            "Pulled 50%"
        )
    }

    func testDeflection() {
        let table = [
            "settings_controller_stick_centered":
                "centre",
            "settings_controller_stick_deflection_left":
                "gauche %1$lld%%",
            "settings_controller_stick_deflection_up":
                "haut %1$lld%%",
        ]
        XCTAssertEqual(
            GamepadHotspotStateLabels.deflection(
                x: 0.01, y: -0.02,
                resolve: resolve(table)
            ),
            "centre"
        )
        XCTAssertEqual(
            GamepadHotspotStateLabels.deflection(
                x: -0.44, y: -0.21,
                resolve: resolve(table)
            ),
            "gauche 40%, haut 20%"
        )
        XCTAssertEqual(
            GamepadHotspotStateLabels.deflection(
                x: 0.5, y: 0.5, resolve: resolve([:])
            ),
            "right 50%, down 50%"
        )
    }
}

final class GamepadShortActionLabelsTests: XCTestCase {
    private func resolve(
        _ table: [String: String]
    ) -> (L10nKey) -> String {
        { table[$0.rawValue] ?? $0.rawValue }
    }

    func testShortLabelLocalizedAndDegraded() {
        let table = [
            "settings_controller_action_short_move_forward":
                "Avancer",
            "shell.gamepad.unbound": "Non lie",
        ]
        XCTAssertEqual(
            GamepadShortActionLabels.shortLabel(
                .moveForward, resolve: resolve(table)
            ),
            "Avancer"
        )
        XCTAssertEqual(
            GamepadShortActionLabels.shortLabel(
                .moveBackward, resolve: resolve(table)
            ),
            "Move Back"
        )
        XCTAssertEqual(
            GamepadShortActionLabels.shortLabel(
                nil, resolve: resolve(table)
            ),
            "Non lie"
        )
        XCTAssertEqual(
            GamepadShortActionLabels.shortLabel(
                nil, resolve: resolve([:])
            ),
            "Unbound"
        )
    }

    func testIosOnlyActionsKeepEnglish() {
        XCTAssertNil(GamepadShortActionLabels.key(
            for: .toggleHighlightTransparent
        ))
        XCTAssertNil(GamepadShortActionLabels.key(
            for: .toggleBeacons
        ))
        XCTAssertEqual(
            GamepadShortActionLabels.shortLabel(
                .toggleBeacons, resolve: resolve([:])
            ),
            "Beacons"
        )
        for action in WorldAction.allCases
            where action != .toggleHighlightTransparent
            && action != .toggleBeacons {
            XCTAssertNotNil(
                GamepadShortActionLabels.key(for: action),
                "\(action)"
            )
        }
    }

    func testStickSummaries() {
        let table = [
            "settings_controller_left_stick_move_strafe":
                "Deplacer et strafe",
            "settings_controller_right_stick_camera_rotate":
                "Rotation camera",
            "settings_controller_right_stick_camera_rotate_inverted":
                "Rotation camera (Inv %1$@)",
        ]
        XCTAssertEqual(
            GamepadShortActionLabels.leftStickSummary(
                .slStrafe, resolve: resolve(table)
            ),
            "Deplacer et strafe"
        )
        XCTAssertEqual(
            GamepadShortActionLabels.leftStickSummary(
                .slTurn, resolve: resolve(table)
            ),
            "Move & Turn"
        )
        XCTAssertEqual(
            GamepadShortActionLabels.rightStickSummary(
                invertLookX: false, invertLookY: false,
                resolve: resolve(table)
            ),
            "Rotation camera"
        )
        XCTAssertEqual(
            GamepadShortActionLabels.rightStickSummary(
                invertLookX: true, invertLookY: true,
                resolve: resolve(table)
            ),
            "Rotation camera (Inv X Y)"
        )
        XCTAssertEqual(
            GamepadShortActionLabels.rightStickSummary(
                invertLookX: false, invertLookY: true,
                resolve: resolve([:])
            ),
            "Camera Rotate (Inv Y)"
        )
    }
}

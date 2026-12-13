// Mirror cycle 502 (iOS): Android PR #328 fire-trigger zoom
// suppression. Behaviour tests only; UNVERIFIED-ON-APPLE,
// Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class FireTriggerZoomPolicyTests: XCTestCase {
    typealias P = FireTriggerZoomPolicy

    private func deltas(
        lt: Float = 0, rt: Float = 0,
        zoomIn: WorldGamepadButton? = .r2,
        zoomOut: WorldGamepadButton? = .l2,
        heldIn: Bool = false, heldOut: Bool = false,
        keyboardIn: Bool = false
    ) -> P.ZoomDeltas {
        P.zoomDeltas(
            leftTrigger: lt, rightTrigger: rt,
            zoomInButton: zoomIn, zoomOutButton: zoomOut,
            heldZoomIn: heldIn, heldZoomOut: heldOut,
            keyboardZoomInHeld: keyboardIn
        )
    }

    func testPartialRightTriggerZoomsButIsSuppressedWithoutIt() {
        let d = deltas(rt: 0.35)
        XCTAssertEqual(d.zoomDelta, 0.35, accuracy: 0.0001)
        XCTAssertEqual(d.zoomDeltaWithoutRightTrigger, 0, accuracy: 0.0001)
        XCTAssertFalse(P.rightTriggerPressed(analog: 0.35, digitalHeld: false))
    }

    func testFullRightTriggerPressedAndSuppressed() {
        let d = deltas(rt: 1)
        XCTAssertEqual(d.zoomDelta, 1, accuracy: 0.0001)
        XCTAssertEqual(d.zoomDeltaWithoutRightTrigger, 0, accuracy: 0.0001)
        XCTAssertTrue(P.rightTriggerPressed(analog: 1, digitalHeld: false))
        XCTAssertTrue(P.rightTriggerPressed(analog: 0.55, digitalHeld: false))
        XCTAssertTrue(P.rightTriggerPressed(analog: 0, digitalHeld: true))
    }

    func testLeftTriggerZoomOutSurvivesSuppression() {
        let d = deltas(lt: 1, rt: 1)
        XCTAssertEqual(d.zoomDeltaWithoutRightTrigger, -1, accuracy: 0.0001)
    }

    func testDigitalRightTriggerDoesNotDoubleCount() {
        let d = deltas(rt: 1, heldIn: true)
        XCTAssertEqual(d.zoomDelta, 1, accuracy: 0.0001)
        XCTAssertEqual(d.zoomDeltaWithoutRightTrigger, 0, accuracy: 0.0001)
        let digitalOnly = deltas(heldIn: true)
        XCTAssertEqual(digitalOnly.zoomDelta, 1, accuracy: 0.0001)
        XCTAssertEqual(digitalOnly.zoomDeltaWithoutRightTrigger, 0, accuracy: 0.0001)
    }

    func testKeyboardZoomInSurvivesWhileRightTriggerHeld() {
        let d = deltas(rt: 1, heldIn: true, keyboardIn: true)
        XCTAssertEqual(d.zoomDeltaWithoutRightTrigger, 1, accuracy: 0.0001)
    }

    func testReboundZoomInButtonKeepsZoomWithoutRightTrigger() {
        let d = deltas(zoomIn: .r1, heldIn: true)
        XCTAssertEqual(d.zoomDelta, 1, accuracy: 0.0001)
        XCTAssertEqual(d.zoomDeltaWithoutRightTrigger, 1, accuracy: 0.0001)
        // Trigger no longer bound to zoom: analog pull is inert.
        let inert = deltas(rt: 1, zoomIn: .r1)
        XCTAssertEqual(inert.zoomDelta, 0, accuracy: 0.0001)
    }

    func testHeldZoomOutAndSanitisedTriggers() {
        XCTAssertEqual(deltas(heldOut: true).zoomDeltaWithoutRightTrigger, -1, accuracy: 0.0001)
        let nan = deltas(lt: .nan, rt: .infinity)
        XCTAssertEqual(nan.zoomDelta, 0, accuracy: 0.0001)
        XCTAssertEqual(deltas(rt: 2).zoomDelta, 1, accuracy: 0.0001)
    }

    func testResolveActiveZoomRateSuppressesOnlyWhenTriggerIsFire() {
        XCTAssertEqual(P.resolveActiveZoomRate(
            zoomDelta: 0.85, zoomDeltaWithoutRightTrigger: 0,
            uiZoom: 0, isMouselook: false, scriptButtonCapture: false
        ),
        0.85, accuracy: 0.0001)
        XCTAssertEqual(P.resolveActiveZoomRate(
            zoomDelta: 0.85, zoomDeltaWithoutRightTrigger: 0,
            uiZoom: 0, isMouselook: true, scriptButtonCapture: false
        ),
        0, accuracy: 0.0001)
        XCTAssertEqual(P.resolveActiveZoomRate(
            zoomDelta: 0.85, zoomDeltaWithoutRightTrigger: 0,
            uiZoom: -1, isMouselook: false, scriptButtonCapture: true
        ),
        -1, accuracy: 0.0001)
        XCTAssertEqual(P.resolveActiveZoomRate(
            zoomDelta: 0.1, zoomDeltaWithoutRightTrigger: -0.75,
            uiZoom: 0, isMouselook: true, scriptButtonCapture: false
        ),
        -0.75, accuracy: 0.0001)
        XCTAssertEqual(P.resolveActiveZoomRate(
            zoomDelta: 1, zoomDeltaWithoutRightTrigger: 1,
            uiZoom: 0, isMouselook: false, scriptButtonCapture: true
        ),
        1, accuracy: 0.0001)
    }

    func testPrimaryFireGating() {
        XCTAssertTrue(P.primaryFireActive(
            hardwarePrimaryFire: true, isMouselook: false,
            scriptButtonCapture: false, rightTriggerPressed: false
        ))
        XCTAssertFalse(P.primaryFireActive(
            hardwarePrimaryFire: false, isMouselook: false,
            scriptButtonCapture: false, rightTriggerPressed: true
        ))
        XCTAssertTrue(P.primaryFireActive(
            hardwarePrimaryFire: false, isMouselook: true,
            scriptButtonCapture: false, rightTriggerPressed: true
        ))
        XCTAssertTrue(P.primaryFireActive(
            hardwarePrimaryFire: false, isMouselook: false,
            scriptButtonCapture: true, rightTriggerPressed: true
        ))
        XCTAssertFalse(P.primaryFireActive(
            hardwarePrimaryFire: false, isMouselook: true,
            scriptButtonCapture: false, rightTriggerPressed: false
        ))
    }

    func testFireTouchConsumedForWholeLifetime() {
        XCTAssertEqual(P.fireTouchDecision(phase: .down, isTrackedTouch: true),
                       P.FireTouchDecision(consume: true, pressed: true))
        XCTAssertEqual(P.fireTouchDecision(phase: .moved, isTrackedTouch: true),
                       P.FireTouchDecision(consume: true, pressed: true))
        XCTAssertEqual(P.fireTouchDecision(phase: .up, isTrackedTouch: true),
                       P.FireTouchDecision(consume: true, pressed: false))
        XCTAssertEqual(P.fireTouchDecision(phase: .cancelled, isTrackedTouch: true),
                       P.FireTouchDecision(consume: true, pressed: false))
        for phase in [P.FireTouchPhase.down, .moved, .up, .cancelled] {
            XCTAssertEqual(P.fireTouchDecision(phase: phase, isTrackedTouch: false),
                           P.FireTouchDecision(consume: false, pressed: nil))
        }
        XCTAssertEqual(P.fireButtonMinimumHitTarget, 44)
    }

    func testControllerAxesCarrySuppressedZoomAndTriggerState() {
        let controller = WorldInputController(initialConfig: .default)
        controller.worldActive = true
        _ = controller.setTriggers(left: 0, right: 1)
        XCTAssertEqual(controller.axes.zoomDelta, 1, accuracy: 0.0001)
        XCTAssertEqual(controller.axes.zoomDeltaWithoutRightTrigger, 0, accuracy: 0.0001)
        XCTAssertTrue(controller.axes.rightTriggerPressed)
        _ = controller.setTriggers(left: 1, right: 1)
        XCTAssertEqual(controller.axes.zoomDeltaWithoutRightTrigger, -1, accuracy: 0.0001)
        controller.clearHeld()
        XCTAssertEqual(controller.axes.zoomDelta, 0, accuracy: 0.0001)
        XCTAssertFalse(controller.axes.rightTriggerPressed)
    }
}

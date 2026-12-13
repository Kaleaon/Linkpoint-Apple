// Mirror cycle 502 (iOS): Android PR #328 (merge 56765c9a,
// feature 952f4136) — consume fire-button touches and suppress
// right-trigger zoom while the trigger acts as primary fire.
// Translated to iOS parameters: GCController right trigger
// (WorldGamepadButton.r2), hardware keyboard zoom chords, and a
// touch fire button whose tracked touch is consumed so it never
// falls through to world tap/pinch handling. Pure policy, no
// UIKit; UNVERIFIED-ON-APPLE, Appetize owed.
import Foundation

enum FireTriggerZoomPolicy {
    /// Analog pull at/above which the right trigger counts as
    /// pressed for primary fire (Android `rightTrigger >= 0.55f`).
    static let rightTriggerFireThreshold: Float = 0.55
    /// Hardware zoom at/below this magnitude yields to HUD zoom.
    static let zoomEpsilon: Float = 0.01
    /// HIG minimum hit target for the touch fire button.
    static let fireButtonMinimumHitTarget: Double = 44

    struct ZoomDeltas: Equatable {
        var zoomDelta: Float = 0
        /// Zoom with every right-trigger contribution removed:
        /// left-trigger zoom-out and keyboard / non-R2 zoom-in
        /// survive, so firing never zooms the camera.
        var zoomDeltaWithoutRightTrigger: Float = 0
    }

    private static func sanitisedTrigger(_ value: Float) -> Float {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }

    private static func clamped(_ value: Float) -> Float {
        guard value.isFinite else { return 0 }
        return min(max(value, -1), 1)
    }

    /// Binding-aware zoom axes. Analog triggers only zoom when
    /// actually bound to zoom (rebinding zoom elsewhere frees
    /// the trigger); a held digital zoom action adds a full
    /// step only when its analog trigger is not already
    /// contributing, so digital + analog never double-count.
    /// Keyboard-held zoom-in survives right-trigger suppression
    /// even while R2 is the bound zoom-in button.
    static func zoomDeltas(
        leftTrigger: Float,
        rightTrigger: Float,
        zoomInButton: WorldGamepadButton?,
        zoomOutButton: WorldGamepadButton?,
        heldZoomIn: Bool,
        heldZoomOut: Bool,
        keyboardZoomInHeld: Bool
    ) -> ZoomDeltas {
        let lt = sanitisedTrigger(leftTrigger)
        let rt = sanitisedTrigger(rightTrigger)
        var zoom: Float = 0
        var withoutRightTrigger: Float = 0
        if zoomInButton == .r2 { zoom += rt }
        if zoomOutButton == .l2 {
            zoom -= lt
            withoutRightTrigger -= lt
        }
        if heldZoomIn && (zoomInButton != .r2 || rt <= 0.1) {
            zoom += 1
        }
        if heldZoomIn && (zoomInButton != .r2 || keyboardZoomInHeld) {
            withoutRightTrigger += 1
        }
        if heldZoomOut && (zoomOutButton != .l2 || lt <= 0.1) {
            zoom -= 1
            withoutRightTrigger -= 1
        }
        return ZoomDeltas(
            zoomDelta: clamped(zoom),
            zoomDeltaWithoutRightTrigger: clamped(withoutRightTrigger)
        )
    }

    static func rightTriggerPressed(analog: Float, digitalHeld: Bool) -> Bool {
        digitalHeld || sanitisedTrigger(analog) >= rightTriggerFireThreshold
    }

    /// Primary fire: an explicit hardware fire action always
    /// fires; the right trigger fires only where it means fire
    /// (mouselook or script button capture), never while it is
    /// merely the third-person zoom control.
    static func primaryFireActive(
        hardwarePrimaryFire: Bool,
        isMouselook: Bool,
        scriptButtonCapture: Bool,
        rightTriggerPressed: Bool
    ) -> Bool {
        hardwarePrimaryFire
            || ((isMouselook || scriptButtonCapture) && rightTriggerPressed)
    }

    /// The zoom rate the camera loop applies: in mouselook or
    /// script button capture the right trigger is fire, so its
    /// zoom contribution is suppressed; HUD zoom is the
    /// fallback when hardware zoom is effectively idle.
    static func resolveActiveZoomRate(
        zoomDelta: Float,
        zoomDeltaWithoutRightTrigger: Float,
        uiZoom: Float,
        isMouselook: Bool,
        scriptButtonCapture: Bool
    ) -> Float {
        let hardware = (isMouselook || scriptButtonCapture)
            ? zoomDeltaWithoutRightTrigger
            : zoomDelta
        return abs(hardware) > zoomEpsilon ? clamped(hardware) : clamped(uiZoom)
    }

    enum FireTouchPhase {
        case down
        case moved
        case up
        case cancelled
    }

    struct FireTouchDecision: Equatable {
        /// True when the touch must not reach world handling.
        var consume: Bool
        /// New pressed state, or nil to leave it unchanged.
        var pressed: Bool?
    }

    /// A touch that began on the fire button is consumed for
    /// its whole lifetime (down, every move, up/cancel) so it
    /// cannot also tap, orbit, or pinch the world; other
    /// touches are untouched. Cancellation always releases.
    static func fireTouchDecision(
        phase: FireTouchPhase,
        isTrackedTouch: Bool
    ) -> FireTouchDecision {
        guard isTrackedTouch else {
            return FireTouchDecision(consume: false, pressed: nil)
        }
        switch phase {
        case .down, .moved:
            return FireTouchDecision(consume: true, pressed: true)
        case .up, .cancelled:
            return FireTouchDecision(consume: true, pressed: false)
        }
    }
}

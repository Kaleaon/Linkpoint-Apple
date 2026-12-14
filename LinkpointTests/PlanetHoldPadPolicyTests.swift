// Linkpoint for iOS — planet hold-pad + themed guardrail tests
// (cycle 552). Pins Android PR #574 (merge 1f95026f) in iOS
// parameters. UNVERIFIED-ON-APPLE until Appetize runs them.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class PlanetHoldPadPolicyTests: XCTestCase {
    func testPadCatalogueMatchesAndroidCallSites() {
        XCTAssertEqual(PlanetHoldPad.allCases.count, 8)
        XCTAssertEqual(PlanetHoldPad.turnLeft.glyph, "⟲")
        XCTAssertEqual(PlanetHoldPad.turnLeft.accessibilityLabelDefault, "Turn left")
        XCTAssertEqual(PlanetHoldPad.turnLeft.identifier, "planet_turn_left")
        XCTAssertEqual(PlanetHoldPad.turnLeft.heldValue, 0.03, accuracy: 1e-9)
        XCTAssertEqual(PlanetHoldPad.turnRight.heldValue, -0.03, accuracy: 1e-9)
        XCTAssertEqual(PlanetHoldPad.lookUp.heldValue, 0.02, accuracy: 1e-9)
        XCTAssertEqual(PlanetHoldPad.lookDown.heldValue, -0.02, accuracy: 1e-9)
        XCTAssertEqual(PlanetHoldPad.strafeLeft.heldValue, -1.0, accuracy: 1e-9)
        XCTAssertEqual(PlanetHoldPad.strafeRight.heldValue, 1.0, accuracy: 1e-9)
        XCTAssertEqual(PlanetHoldPad.forward.heldValue, 1.0, accuracy: 1e-9)
        XCTAssertEqual(PlanetHoldPad.back.heldValue, -1.0, accuracy: 1e-9)
        XCTAssertEqual(Set(PlanetHoldPad.allCases.map(\.identifier)).count, 8)
        XCTAssertEqual(PlanetHoldPad.frameWidth, 64)
        XCTAssertEqual(PlanetHoldPad.frameHeight, 56)
    }

    func testOpposingPadsCancelAndReleaseLeavesSurvivor() {
        var state = PlanetHoldPadState()
        _ = state.holdStart(.turnLeft)
        _ = state.holdStart(.turnRight)
        XCTAssertEqual(state.input.yawDelta, 0, accuracy: 1e-9)
        _ = state.holdEnd(.turnLeft)
        // Android zeroes the shared field here; the held pad wins.
        XCTAssertEqual(state.input.yawDelta, -0.03, accuracy: 1e-9)
        _ = state.holdEnd(.turnRight)
        XCTAssertEqual(state.input, PlanetMoveInput())
    }

    func testAccessibleActivatePulses180msThenReleases() {
        var state = PlanetHoldPadState()
        let effect = state.accessibleActivate(.forward)
        guard case let .startPulse(pad, generation, durationMs) = effect else {
            return XCTFail("expected startPulse, got \(effect)")
        }
        XCTAssertEqual(pad, .forward)
        XCTAssertEqual(durationMs, 180)
        XCTAssertTrue(state.isHeld(.forward))
        XCTAssertEqual(state.input.forward, 1.0, accuracy: 1e-9)
        XCTAssertEqual(state.stateDescriptionKey(for: .forward), "planet.held")
        _ = state.pulseFinished(generation: generation)
        XCTAssertFalse(state.isHeld(.forward))
        XCTAssertEqual(state.stateDescriptionKey(for: .forward), "planet.released")
    }

    func testSupersededPulseCannotReleaseNewHold() {
        var state = PlanetHoldPadState()
        let first = state.accessibleActivate(.forward)
        guard case let .startPulse(_, staleGeneration, _) = first else {
            return XCTFail("expected startPulse")
        }
        // Touch hold supersedes the pulse (Android finally-race).
        _ = state.holdStart(.forward)
        _ = state.pulseFinished(generation: staleGeneration)
        XCTAssertTrue(state.isHeld(.forward))
        // Re-activation likewise supersedes the earlier pulse.
        let second = state.accessibleActivate(.forward)
        guard case let .startPulse(_, liveGeneration, _) = second else {
            return XCTFail("expected startPulse")
        }
        _ = state.pulseFinished(generation: staleGeneration)
        XCTAssertTrue(state.isHeld(.forward))
        _ = state.pulseFinished(generation: liveGeneration)
        XCTAssertFalse(state.isHeld(.forward))
    }

    func testHoldEndSupersedesPulseAndIsIdempotent() {
        var state = PlanetHoldPadState()
        let effect = state.accessibleActivate(.strafeLeft)
        guard case let .startPulse(_, generation, _) = effect else {
            return XCTFail("expected startPulse")
        }
        _ = state.holdEnd(.strafeLeft)
        _ = state.holdEnd(.strafeLeft)
        _ = state.pulseFinished(generation: generation)
        XCTAssertEqual(state.input, PlanetMoveInput())
    }

    func testForceReleaseAllClearsEveryAxis() {
        var state = PlanetHoldPadState()
        _ = state.holdStart(.forward)
        _ = state.accessibleActivate(.lookUp)
        _ = state.forceReleaseAll()
        XCTAssertTrue(state.heldPads.isEmpty)
        XCTAssertEqual(state.input, PlanetMoveInput())
    }

    func testThemedCatalogueCovers574Surfaces() {
        XCTAssertEqual(ThemedSurfaceCatalogue.requirements.count, 14)
        let dialogs = ThemedSurfaceCatalogue.requirements
            .filter { $0.kind == .alertDialog }
        XCTAssertEqual(dialogs.count, 8)
        XCTAssertTrue(dialogs.allSatisfy { $0.forbiddenRawComponent == "AlertDialog" })
        XCTAssertEqual(
            ThemedSurfaceCatalogue.requirement(forSurfaceID: "planet.leave")?.variant,
            .outlined
        )
        XCTAssertEqual(
            ThemedSurfaceCatalogue.requirement(forSurfaceID: "planet.jump")?.variant,
            .filled
        )
        XCTAssertEqual(
            ThemedSurfaceCatalogue.requirement(forSurfaceID: "planet.fly")?.variant,
            .outlined
        )
        XCTAssertEqual(
            ThemedSurfaceCatalogue.requirement(
                forSurfaceID: "login.manifold_display_name"
            )?.kind,
            .textField
        )
        XCTAssertNil(ThemedSurfaceCatalogue.requirement(forSurfaceID: "planet.nope"))
    }

    func testGuardrailAuditFlagsOnlyRawCataloguedUsage() {
        let violations = ThemedSurfaceCatalogue.violations(rawUsageBySurface: [
            "group.ban_confirm": "AlertDialog",
            "planet.jump": "Button",
            "planet.leave": "ThemedButton",
            "uncatalogued.surface": "Button",
        ])
        XCTAssertEqual(violations, ["group.ban_confirm", "planet.jump"])
        XCTAssertEqual(ThemedSurfaceCatalogue.violations(rawUsageBySurface: [:]), [])
    }
}

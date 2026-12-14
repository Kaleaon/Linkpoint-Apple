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

    // MARK: - Cycle 555 (D625 total release + polite status)

    private func messages(
        _ effects: [PlanetPadEventEffect]
    ) -> [String] {
        effects.compactMap {
            if case .announce(let announcement) = $0 {
                return announcement.message.enDefault
            }
            return nil
        }
    }

    func testPerPadReleaseTriggersReleaseOnlyThatPad() {
        let triggers: [PlanetPadEvent] = [
            .touchUp(.forward), .touchDragExit(.forward),
            .touchCancel(.forward), .keyUp(.forward),
        ]
        for trigger in triggers {
            var state = PlanetHoldPadState()
            _ = state.handle(.touchDown(.forward))
            _ = state.handle(.touchDown(.turnLeft))
            let effects = state.handle(trigger)
            XCTAssertFalse(state.isHeld(.forward), "\(trigger)")
            XCTAssertTrue(state.isHeld(.turnLeft), "\(trigger)")
            XCTAssertEqual(messages(effects), ["Released: Move forward"])
        }
    }

    func testTotalReleaseTriggersReleaseEveryPad() {
        let triggers: [PlanetPadEvent] = [
            .focusLost, .sceneBackgrounded, .panelClosed, .viewDisposed,
        ]
        for trigger in triggers {
            var state = PlanetHoldPadState()
            _ = state.handle(.touchDown(.forward))
            _ = state.handle(.touchDown(.turnLeft))
            _ = state.handle(.assistiveActivate(.lookUp))
            let effects = state.handle(trigger)
            XCTAssertTrue(state.heldPads.isEmpty, "\(trigger)")
            XCTAssertEqual(state.input, PlanetMoveInput(), "\(trigger)")
            // Catalogue order, not Set order.
            XCTAssertEqual(messages(effects), [
                "Released: Turn left", "Released: Look up",
                "Released: Move forward",
            ], "\(trigger)")
        }
    }

    func testActionPadsReleaseAllAndAnnounceAction() {
        for action in PlanetActionPad.allCases {
            var state = PlanetHoldPadState()
            _ = state.handle(.touchDown(.strafeRight))
            let effects = state.handle(.actionActivated(action))
            XCTAssertTrue(state.heldPads.isEmpty, "\(action)")
            XCTAssertEqual(messages(effects).last,
                           PlanetPadLabelTable.label(for: action).enDefault)
        }
        var state = PlanetHoldPadState()
        _ = state.handle(.touchDown(.forward))
        XCTAssertEqual(
            messages(state.handle(.actionActivated(.jump))),
            ["Released: Move forward", "Jump"]
        )
        XCTAssertEqual(PlanetActionPad.leave.variant, .outlined)
        XCTAssertEqual(PlanetActionPad.fly.variant, .outlined)
        XCTAssertEqual(PlanetActionPad.jump.variant, .filled)
    }

    func testKeyRepeatIgnoredAndDuplicatesSilent() {
        var state = PlanetHoldPadState()
        XCTAssertEqual(messages(state.handle(.keyDown(.forward, isRepeat: false))),
                       ["Held: Move forward"])
        XCTAssertEqual(state.handle(.keyDown(.forward, isRepeat: true)), [])
        XCTAssertEqual(state.handle(.touchDown(.forward)), [])
        XCTAssertTrue(state.isHeld(.forward))
        XCTAssertEqual(messages(state.handle(.keyUp(.forward))),
                       ["Released: Move forward"])
        XCTAssertEqual(state.handle(.keyUp(.forward)), [])
        XCTAssertEqual(state.handle(.touchUp(.forward)), [])
        // A repeat with no initial press never starts a hold.
        XCTAssertEqual(state.handle(.keyDown(.back, isRepeat: true)), [])
        XCTAssertFalse(state.isHeld(.back))
    }

    func testAnnouncementsPoliteAtomicPreexistingRegion() {
        var state = PlanetHoldPadState()
        let effects = state.handle(.touchDown(.turnLeft))
        guard case .announce(let announcement) = effects.first else {
            return XCTFail("expected announcement, got \(effects)")
        }
        XCTAssertEqual(announcement.message.enDefault, "Held: Turn left")
        XCTAssertEqual(announcement.message.key, "planet.status.held")
        XCTAssertEqual(announcement.priority, .polite)
        XCTAssertTrue(announcement.isAtomic)
        XCTAssertTrue(announcement.regionPreexists)
        XCTAssertEqual(announcement.notificationName,
                       "UIAccessibility.Notification.announcement")
        XCTAssertTrue(PlanetPadStatusRegion.existsBeforeFirstChange)
        XCTAssertTrue(PlanetPadStatusRegion.isAtomic)
        XCTAssertEqual(PlanetPadStatusRegion.priority, .polite)
    }

    func testOneLabelTableNamesEveryPadNonBlank() {
        XCTAssertTrue(PlanetPadLabelTable.allEntriesNonBlank)
        XCTAssertEqual(PlanetPadLabelTable.padLabels.count, 8)
        XCTAssertEqual(PlanetPadLabelTable.actionLabels.count, 3)
        for pad in PlanetHoldPad.allCases {
            let label = PlanetPadLabelTable.label(for: pad)
            XCTAssertFalse(label.enDefault.isEmpty, "\(pad)")
            XCTAssertEqual(pad.accessibilityLabelDefault, label.enDefault)
            XCTAssertEqual(pad.accessibilityLabelKey, label.key)
        }
        XCTAssertEqual(PlanetPadLabelTable.heldSublabel.enDefault, "HELD")
        XCTAssertEqual(
            PlanetPadLabelTable.statusMessage(held: false, pad: .back).enDefault,
            "Released: Move backward"
        )
    }

    func testVisibleHeldSublabelAndPressedTrait() {
        var state = PlanetHoldPadState()
        XCTAssertNil(state.visibleHeldSublabel(for: .forward))
        XCTAssertFalse(state.hasPressedTrait(.forward))
        _ = state.handle(.touchDown(.forward))
        XCTAssertEqual(state.visibleHeldSublabel(for: .forward)?.enDefault, "HELD")
        XCTAssertTrue(state.hasPressedTrait(.forward))
        _ = state.handle(.touchCancel(.forward))
        XCTAssertNil(state.visibleHeldSublabel(for: .forward))
        XCTAssertFalse(state.hasPressedTrait(.forward))
    }

    func testAssistivePulseAnnouncesHeldThenReleased() {
        var state = PlanetHoldPadState()
        let effects = state.handle(.assistiveActivate(.strafeLeft))
        XCTAssertEqual(messages(effects), ["Held: Strafe left"])
        var generation = -1
        var durationMs: Int64 = -1
        for effect in effects {
            if case .startPulse(_, let g, let d) = effect {
                generation = g
                durationMs = d
            }
        }
        XCTAssertGreaterThanOrEqual(generation, 0, "expected startPulse in \(effects)")
        XCTAssertEqual(durationMs, 180)
        XCTAssertEqual(
            messages(state.handle(.pulseFinished(generation: generation))),
            ["Released: Strafe left"]
        )
        XCTAssertTrue(state.heldPads.isEmpty)
    }

    func testSupersedingPulseOnOtherPadReleasesIt() {
        var state = PlanetHoldPadState()
        _ = state.handle(.assistiveActivate(.forward))
        // Touching another pad supersedes the pulse; the pulsing
        // pad must not stay held with no finger/timer on it.
        let effects = state.handle(.touchDown(.turnRight))
        XCTAssertFalse(state.isHeld(.forward))
        XCTAssertTrue(state.isHeld(.turnRight))
        XCTAssertEqual(messages(effects),
                       ["Released: Move forward", "Held: Turn right"])
    }

    func testReleaseTriggerClassification() {
        XCTAssertFalse(PlanetPadReleaseTrigger.touchUp.releasesAllPads)
        XCTAssertFalse(PlanetPadReleaseTrigger.touchDragExit.releasesAllPads)
        XCTAssertFalse(PlanetPadReleaseTrigger.touchCancel.releasesAllPads)
        XCTAssertFalse(PlanetPadReleaseTrigger.keyUp.releasesAllPads)
        XCTAssertTrue(PlanetPadReleaseTrigger.focusLoss.releasesAllPads)
        XCTAssertTrue(PlanetPadReleaseTrigger.sceneBackground.releasesAllPads)
        XCTAssertTrue(PlanetPadReleaseTrigger.panelClose.releasesAllPads)
        XCTAssertTrue(PlanetPadReleaseTrigger.viewDispose.releasesAllPads)
        XCTAssertTrue(PlanetPadReleaseTrigger.actionPad.releasesAllPads)
    }
}

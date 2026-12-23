import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 591 (iOS): RLVa run+sit lock vectors
// for Android PR #796 (@alwaysrun/@temprun/@sitground/
// @sittp). UNVERIFIED-ON-APPLE.

final class RlvaRunSitLockPolicyTests: XCTestCase {
    private typealias P = RlvaRunSitLockPolicy

    func testDisabledRlvaAllowsEverything() {
        let r = P.Restrictions(
            enabled: false, alwaysRunLocked: true,
            tempRunLocked: true, sitLocked: true,
            sitGroundLocked: true, unsitLocked: true,
            sitTpKeysByObject: [["sittp"]]
        )
        XCTAssertTrue(r.canAlwaysRun)
        XCTAssertTrue(r.canTempRun)
        XCTAssertTrue(r.canSitGround)
        XCTAssertNil(r.maxSitDistanceMeters)
        XCTAssertEqual(P.auditLabels(restrictions: r), [])
    }

    func testBareSitTpDefaultsToOnePointFive() {
        let r = P.Restrictions(sitTpKeysByObject: [["sittp"]])
        XCTAssertEqual(r.maxSitDistanceMeters, 1.5)
    }

    func testNumericSitTpMinimumWinsAcrossObjects() {
        let r = P.Restrictions(sitTpKeysByObject: [
            ["sittp"], ["sittp:0.8"], ["sittp:3.5"],
        ])
        XCTAssertEqual(r.maxSitDistanceMeters, 0.8)
    }

    func testSitTpZeroAndInvalidDistances() {
        XCTAssertEqual(
            P.Restrictions(sitTpKeysByObject: [["sittp:0"]])
                .maxSitDistanceMeters, 0
        )
        XCTAssertEqual(
            P.Restrictions(sitTpKeysByObject: [
                ["sittp:-2", "sittp:inf", "sittp:abc", "sittp:2.5"],
            ]).maxSitDistanceMeters, 2.5
        )
        XCTAssertNil(
            P.Restrictions(sitTpKeysByObject: [["sittp:-2"]])
                .maxSitDistanceMeters
        )
    }

    func testSetAlwaysRunRejectedWhenLocked() {
        let locked = P.Restrictions(alwaysRunLocked: true)
        XCTAssertEqual(
            P.setAlwaysRunDecision(enabled: true, restrictions: locked),
            .rejectLocked(notice: "Always Run is restricted by RLVa")
        )
        XCTAssertEqual(
            P.setAlwaysRunDecision(enabled: false, restrictions: locked),
            .allow
        )
        XCTAssertEqual(
            P.setAlwaysRunDecision(
                enabled: true, restrictions: P.Restrictions()
            ),
            .allow
        )
    }

    func testEffectiveRunMasking() {
        let noAlways = P.Restrictions(alwaysRunLocked: true)
        XCTAssertFalse(P.effectiveRun(
            alwaysRunPreference: true, transientFast: false,
            restrictions: noAlways
        ))
        XCTAssertTrue(P.effectiveRun(
            alwaysRunPreference: true, transientFast: true,
            restrictions: noAlways
        ))
        let noTemp = P.Restrictions(tempRunLocked: true)
        XCTAssertFalse(P.effectiveRun(
            alwaysRunPreference: false, transientFast: true,
            restrictions: noTemp
        ))
        XCTAssertTrue(P.effectiveRun(
            alwaysRunPreference: true, transientFast: true,
            restrictions: noTemp
        ))
    }

    func testRestrictionArrivalClearsRunAndStripsFast() {
        let state = P.RunState(
            alwaysRunPreference: true, transientRunActive: true,
            fastControls: [.fastAt, .fastLeft, .fastUp],
            isRunning: true
        )
        let t = P.applyRestrictions(
            P.Restrictions(alwaysRunLocked: true, tempRunLocked: true),
            to: state, connected: true, sceneActive: true
        )
        XCTAssertFalse(t.state.alwaysRunPreference)
        XCTAssertFalse(t.state.transientRunActive)
        XCTAssertTrue(t.state.fastControls.isEmpty)
        XCTAssertFalse(t.state.isRunning)
        XCTAssertEqual(t.setAlwaysRunToSync, false)
        XCTAssertTrue(t.sendAgentUpdate)
        XCTAssertFalse(t.deferredUntilSceneActive)
    }

    func testRestrictionArrivalDefersSendsWhileSceneInactive() {
        let state = P.RunState(
            alwaysRunPreference: true, transientRunActive: false,
            fastControls: [.fastAt], isRunning: true
        )
        let t = P.applyRestrictions(
            P.Restrictions(alwaysRunLocked: true),
            to: state, connected: true, sceneActive: false
        )
        XCTAssertFalse(t.state.alwaysRunPreference)
        XCTAssertTrue(t.state.fastControls.isEmpty)
        XCTAssertTrue(t.deferredUntilSceneActive)
    }

    func testMovementMaskingAndAutopilotWalk() {
        let noTemp = P.Restrictions(tempRunLocked: true)
        let m = P.movementDecision(
            fast: true, alwaysRunPreference: false,
            movingHorizontally: true, restrictions: noTemp
        )
        XCTAssertFalse(m.transientRunActive)
        XCTAssertFalse(m.runActive)
        XCTAssertFalse(P.autopilotFast(
            horizontalDistanceMeters: 22, restrictions: noTemp
        ))
        XCTAssertTrue(P.autopilotFast(
            horizontalDistanceMeters: 22,
            restrictions: P.Restrictions()
        ))
        XCTAssertFalse(P.autopilotFast(
            horizontalDistanceMeters: 8,
            restrictions: P.Restrictions()
        ))
    }

    func testSitOnDistanceGateWithEpsilon() {
        let r = P.Restrictions(sitTpKeysByObject: [["sittp"]])
        XCTAssertEqual(
            P.sitOnDecision(
                restrictions: r, avatarDistanceMeters: 1.0,
                isSeated: false
            ), .allow
        )
        XCTAssertEqual(
            P.sitOnDecision(
                restrictions: r, avatarDistanceMeters: 1.501,
                isSeated: false
            ), .allow
        )
        XCTAssertEqual(
            P.sitOnDecision(
                restrictions: r, avatarDistanceMeters: 5.0,
                isSeated: false
            ),
            .blocked(.tooFar(maxMeters: 1.5))
        )
    }

    func testSitOnUnknownDistanceFailsClosed() {
        let r = P.Restrictions(sitTpKeysByObject: [["sittp"]])
        XCTAssertEqual(
            P.sitOnDecision(
                restrictions: r, avatarDistanceMeters: nil,
                isSeated: false
            ),
            .blocked(.unknownDistance(maxMeters: 1.5))
        )
        XCTAssertEqual(
            P.sitOnDecision(
                restrictions: r, avatarDistanceMeters: .nan,
                isSeated: false
            ),
            .blocked(.unknownDistance(maxMeters: 1.5))
        )
    }

    func testForceSitBypassesSitAndSitTpButNotUnsit() {
        let r = P.Restrictions(
            sitLocked: true, unsitLocked: true,
            sitTpKeysByObject: [["sittp"]]
        )
        XCTAssertEqual(
            P.sitOnDecision(
                restrictions: r, avatarDistanceMeters: 50,
                isSeated: false, forceSit: true
            ), .allow
        )
        XCTAssertEqual(
            P.sitOnDecision(
                restrictions: r, avatarDistanceMeters: 50,
                isSeated: true, forceSit: true
            ),
            .blocked(.unsitLocked)
        )
        XCTAssertEqual(
            P.sitOnDecision(
                restrictions: r, avatarDistanceMeters: 1,
                isSeated: false
            ),
            .blocked(.sitLocked)
        )
    }

    func testGroundSitGateOrder() {
        XCTAssertEqual(
            P.sitOnGroundDecision(
                restrictions: P.Restrictions(sitGroundLocked: true),
                isSeatedOrParented: false
            ),
            .blocked(.groundSitLocked)
        )
        XCTAssertEqual(
            P.sitOnGroundDecision(
                restrictions: P.Restrictions(
                    sitLocked: true, sitGroundLocked: true
                ),
                isSeatedOrParented: false
            ),
            .blocked(.sitLocked)
        )
        XCTAssertEqual(
            P.sitOnGroundDecision(
                restrictions: P.Restrictions(unsitLocked: true),
                isSeatedOrParented: true
            ),
            .blocked(.unsitLocked)
        )
        XCTAssertEqual(
            P.sitOnGroundDecision(
                restrictions: P.Restrictions(),
                isSeatedOrParented: false
            ), .allow
        )
    }

    func testTouchUiGatesAndAuditLabels() {
        let r = P.Restrictions(
            alwaysRunLocked: true, tempRunLocked: true,
            sitGroundLocked: true,
            sitTpKeysByObject: [["sittp:0.8"]]
        )
        XCTAssertFalse(P.alwaysRunToggleEnabled(restrictions: r))
        XCTAssertFalse(P.groundSitChipEnabled(restrictions: r))
        XCTAssertFalse(P.joystickRunDetent(
            stickActive: true, runDetent: true, restrictions: r
        ))
        XCTAssertTrue(P.actionSheetSitEnabled(
            restrictions: r, avatarDistanceMeters: 0.5
        ))
        XCTAssertFalse(P.actionSheetSitEnabled(
            restrictions: r, avatarDistanceMeters: 2.0
        ))
        XCTAssertEqual(P.auditLabels(restrictions: r), [
            "Always Run locked", "Sprint locked",
            "Ground sit locked", "Sit \u{2264} 0.8m",
        ])
        XCTAssertTrue(P.emergencyClearAlwaysEnabled)
        XCTAssertTrue(P.disableRlvaAlwaysEnabled)
        XCTAssertEqual(P.minimumTouchTarget, 44)
        XCTAssertEqual(P.localizationKeys.count, 5)
    }
}

// Session 1794: Android 1b736aa3 Sit-chip helpers.
final class SitChipHelper1794Tests: XCTestCase {
    private typealias P = RlvaRunSitLockPolicy

    func testSitChipEnabledTruthTable() {
        let open = P.Restrictions()
        XCTAssertTrue(P.sitChipEnabled(
            isConnected: true, isSeated: false,
            restrictions: open
        ))
        XCTAssertFalse(P.sitChipEnabled(
            isConnected: false, isSeated: false,
            restrictions: open
        ))
        for flags in [(true, false, false),
                      (false, true, false),
                      (false, false, true)] {
            XCTAssertFalse(P.sitChipEnabled(
                isConnected: true, isSeated: false,
                restrictions: open,
                isFlying: flags.0, isFalling: flags.1,
                isJumping: flags.2
            ))
        }
        XCTAssertFalse(P.sitChipEnabled(
            isConnected: true, isSeated: false,
            restrictions: P.Restrictions(
                sitGroundLocked: true
            )
        ))
        XCTAssertFalse(P.sitChipEnabled(
            isConnected: true, isSeated: false,
            restrictions: P.Restrictions(
                sitLocked: true
            )
        ))
        // Seated: Android Sit needs canUnsit too.
        XCTAssertTrue(P.sitChipEnabled(
            isConnected: true, isSeated: true,
            restrictions: open
        ))
        XCTAssertFalse(P.sitChipEnabled(
            isConnected: true, isSeated: true,
            restrictions: P.Restrictions(
                unsitLocked: true
            )
        ))
    }

    func testSitChipRlvaLocked() {
        XCTAssertFalse(P.sitChipRlvaLocked(
            isSeated: false, restrictions: P.Restrictions()
        ))
        XCTAssertTrue(P.sitChipRlvaLocked(
            isSeated: false,
            restrictions: P.Restrictions(
                sitGroundLocked: true
            )
        ))
        XCTAssertTrue(P.sitChipRlvaLocked(
            isSeated: true,
            restrictions: P.Restrictions(
                unsitLocked: true
            )
        ))
        XCTAssertFalse(P.sitChipRlvaLocked(
            isSeated: false,
            restrictions: P.Restrictions(
                unsitLocked: true
            )
        ))
    }

    func testPostureToggleSeatedStandNotTrapped() {
        // Seated toggle stands: sit-ground lock does
        // not disable it, unsit lock does.
        XCTAssertTrue(P.postureChipEnabled(
            isConnected: true, isSeated: true,
            restrictions: P.Restrictions(
                sitGroundLocked: true
            )
        ))
        XCTAssertFalse(P.postureChipRlvaLocked(
            isSeated: true,
            restrictions: P.Restrictions(
                sitGroundLocked: true
            )
        ))
        XCTAssertFalse(P.postureChipEnabled(
            isConnected: true, isSeated: true,
            restrictions: P.Restrictions(
                unsitLocked: true
            )
        ))
        XCTAssertTrue(P.postureChipRlvaLocked(
            isSeated: true,
            restrictions: P.Restrictions(
                unsitLocked: true
            )
        ))
        XCTAssertFalse(P.postureChipEnabled(
            isConnected: false, isSeated: true,
            restrictions: P.Restrictions()
        ))
        // Unseated toggle is the Android Sit chip.
        XCTAssertFalse(P.postureChipEnabled(
            isConnected: true, isSeated: false,
            restrictions: P.Restrictions(),
            isFalling: true
        ))
    }
}

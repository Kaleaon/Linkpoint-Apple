// XCTest goldens for SimulatorConnectionGatePolicy.swift
// (mirror cycle 542, Android PR #374 simulator-controls
// connection-state gating). UNVERIFIED-ON-APPLE: no Xcode on
// this VM; goldens cross-checked by python replica.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SimulatorConnectionGatePolicyTests: XCTestCase {
    private typealias P = SimulatorConnectionGatePolicy
    private typealias State = SimulatorConnectionGatePolicy.ConnectionState

    private let allStates: [State] = [
        .disconnected, .connecting, .connected,
        .reconnecting, .loggingOut,
    ]

    func testOnlyConnectedDispatches() {
        for state in allStates {
            XCTAssertEqual(P.isConnected(state), state == .connected)
            var ran = false
            let outcome = P.run(state: { state }, scene: .active, action: {
                ran = true
            })
            XCTAssertEqual(ran, state == .connected, "\(state)")
            XCTAssertEqual(outcome.didDispatch, state == .connected)
            if state != .connected {
                XCTAssertEqual(
                    outcome, .skippedNotConnected(state: state)
                )
            }
        }
    }

    func testRefusalCallbackAlwaysFires() {
        // Android drops the callback when no message is given;
        // iOS fires it for every refusal, message or not.
        var refusals: [P.Outcome] = []
        _ = P.run(
            state: { .reconnecting }, scene: .active,
            onRefused: { refusals.append($0) },
            action: { XCTFail("must not run") }
        )
        XCTAssertEqual(
            refusals, [.skippedNotConnected(state: .reconnecting)]
        )
    }

    func testRaceDisconnectBecomesRefusalNotCrash() throws {
        var refusals: [P.Outcome] = []
        let outcome = try P.run(
            state: { .connected }, scene: .active,
            onRefused: { refusals.append($0) },
            action: { throw P.SessionError.notConnected }
        )
        XCTAssertEqual(outcome, .raceDisconnected)
        XCTAssertEqual(refusals, [.raceDisconnected])
    }

    func testCancellationPropagates() {
        XCTAssertThrowsError(
            try P.run(state: { .connected }, scene: .active, action: {
                throw CancellationError()
            })
        ) { XCTAssertTrue($0 is CancellationError) }
    }

    func testOtherErrorsPropagate() {
        struct Boom: Error {}
        XCTAssertThrowsError(
            try P.run(state: { .connected }, scene: .active, action: {
                throw Boom()
            })
        ) { XCTAssertTrue($0 is Boom) }
    }

    func testBackgroundSceneDefersEvenWhenConnected() {
        for scene in [P.SceneActivity.inactive, .background] {
            var ran = false
            let outcome = P.run(state: { .connected }, scene: scene, action: {
                ran = true
            })
            XCTAssertFalse(ran)
            XCTAssertEqual(outcome, .deferredNotForeground(scene: scene))
        }
    }

    func testMutatingMatrixAcrossSurfacesAndStates() {
        for surface in P.Surface.allCases {
            for state in allStates {
                let enabled = P.isEnabled(
                    surface: surface, kind: .simulatorMutating,
                    state: state, scene: .active
                )
                XCTAssertEqual(
                    enabled, state == .connected,
                    "\(surface) \(state)"
                )
            }
            // Connected but backgrounded: still gated.
            XCTAssertFalse(P.isEnabled(
                surface: surface, kind: .simulatorMutating,
                state: .connected, scene: .background
            ))
        }
    }

    func testNonMutatingControlsStayLive() {
        // Cached balance, code editing, broadcast input,
        // inspection and dismissal survive every state — the
        // PR #374 keep-live list.
        let kinds: [P.ControlKind] = [
            .localInput, .inspection, .dismissal, .cachedDisplay,
        ]
        for surface in P.Surface.allCases {
            for kind in kinds {
                for state in allStates {
                    XCTAssertTrue(P.isEnabled(
                        surface: surface, kind: kind,
                        state: state, scene: .background
                    ))
                }
            }
        }
    }

    func testBannerNamesActualState() {
        XCTAssertNil(P.banner(state: .connected, scene: .active))
        let reconnecting = P.banner(
            state: .reconnecting, scene: .active
        )
        XCTAssertEqual(reconnecting?.kind, .reconnecting)
        XCTAssertEqual(
            reconnecting?.localizationKey,
            "shell_reconnecting_simulator_notice"
        )
        XCTAssertEqual(
            reconnecting?.fallbackText,
            "Reconnecting to simulator. Simulator actions "
                + "pause until connected."
        )
        XCTAssertEqual(reconnecting?.announcesPolitely, true)
        // Android shows "Reconnecting…" here; iOS must not.
        XCTAssertEqual(
            P.banner(state: .disconnected, scene: .active)?.kind,
            .disconnected
        )
        XCTAssertEqual(
            P.banner(state: .connecting, scene: .active)?.kind,
            .connecting
        )
        XCTAssertEqual(
            P.banner(state: .loggingOut, scene: .active)?.kind,
            .loggingOut
        )
        XCTAssertEqual(
            P.banner(state: .connected, scene: .inactive)?.kind,
            .pausedNotForeground
        )
    }

    func testDisabledHintOnlyForGatedMutating() {
        XCTAssertNil(P.disabledHint(
            kind: .simulatorMutating,
            state: .connected, scene: .active
        ))
        XCTAssertNil(P.disabledHint(
            kind: .localInput, state: .reconnecting, scene: .active
        ))
        XCTAssertEqual(
            P.disabledHint(
                kind: .simulatorMutating,
                state: .reconnecting, scene: .active
            ),
            "Reconnecting to simulator. Simulator actions "
                + "pause until connected."
        )
        XCTAssertNotNil(P.disabledHint(
            kind: .simulatorMutating,
            state: .connected, scene: .background
        ))
    }

    func testLocalMutationOnlyAfterDispatch() throws {
        // LSL running toggle: refused dispatch must not flip
        // local state (PR #374), on skip and on race alike.
        var local = false
        _ = P.runApplyingLocalMutation(
            state: { .reconnecting }, scene: .active,
            action: { XCTFail("must not run") },
            applyLocal: { local = true }
        )
        XCTAssertFalse(local)
        _ = try P.runApplyingLocalMutation(
            state: { .connected }, scene: .active,
            action: { throw P.SessionError.notConnected },
            applyLocal: { local = true }
        )
        XCTAssertFalse(local)
        let outcome = P.runApplyingLocalMutation(
            state: { .connected }, scene: .active,
            action: {}, applyLocal: { local = true }
        )
        XCTAssertEqual(outcome, .dispatched)
        XCTAssertTrue(local)
    }

    func testRefreshOncePerEpochPerSurface() {
        var tracker = P.RefreshEpochTracker()
        XCTAssertFalse(tracker.shouldRefresh(
            surface: .balance, state: .reconnecting, epoch: 3
        ))
        XCTAssertTrue(tracker.shouldRefresh(
            surface: .balance, state: .connected, epoch: 3
        ))
        // Same epoch again (recomposition edge): no duplicate.
        XCTAssertFalse(tracker.shouldRefresh(
            surface: .balance, state: .connected, epoch: 3
        ))
        // Other surface, same epoch: independent.
        XCTAssertTrue(tracker.shouldRefresh(
            surface: .estateTools, state: .connected, epoch: 3
        ))
        // Next connection epoch refreshes again.
        XCTAssertTrue(tracker.shouldRefresh(
            surface: .balance, state: .connected, epoch: 4
        ))
        // Stale epoch never refreshes.
        XCTAssertFalse(tracker.shouldRefresh(
            surface: .balance, state: .connected, epoch: 2
        ))
        XCTAssertFalse(tracker.shouldRefresh(
            surface: .lslEditor, state: .connected, epoch: -1
        ))
        XCTAssertEqual(tracker.lastEpoch(for: .balance), 4)
        XCTAssertNil(tracker.lastEpoch(for: .worldLink))
    }

    func testTouchTargetFloor() {
        XCTAssertEqual(P.minTouchTargetPt, 44)
    }

    func testNotecardEditorSurfaceGatesSaveButKeepsEditingAndDismissalLive() {
        XCTAssertTrue(P.Surface.allCases.contains(.notecardEditor))
        XCTAssertTrue(
            P.isEnabled(
                surface: .notecardEditor,
                kind: .simulatorMutating,
                state: .connected,
                scene: .active
            )
        )
        XCTAssertFalse(
            P.isEnabled(
                surface: .notecardEditor,
                kind: .simulatorMutating,
                state: .reconnecting,
                scene: .active
            )
        )
        XCTAssertFalse(
            P.isEnabled(
                surface: .notecardEditor,
                kind: .simulatorMutating,
                state: .connected,
                scene: .background
            )
        )
        XCTAssertTrue(
            P.isEnabled(
                surface: .notecardEditor,
                kind: .localInput,
                state: .disconnected,
                scene: .background
            )
        )
        XCTAssertTrue(
            P.isEnabled(
                surface: .notecardEditor,
                kind: .dismissal,
                state: .disconnected,
                scene: .background
            )
        )
    }
}

// Mirror cycle 542 (iOS): Android PR #374 (merge 44013776,
// head 9a249e64, parent 8f6955cd, 9f +980/-201) "Gate simulator
// controls on connection state with safe UI action boundary",
// translated to iOS parameters: touch, single-window
// phone/tablet, safe areas owned by the shell, strict scene
// lifecycle. Never a copy of Android/macOS shell code.
//
// Android delta: LinkpointApp stays interactive during
// RECONNECTING, and simulator-mutating calls threw uncaught
// IllegalStateException on the UI thread. PR #374 added
// ConnectedSessionActions.kt (isConnected + runConnectedSession-
// Action + SimulatorReconnectingBanner) and gated four surfaces:
// balance pill/dialog (cached balance still opens, refresh
// gated), Build Studio (mutating controls disabled, local
// inputs/inspection/dismissal kept, linkObjects guarded), LSL
// editor (Running/Reset/Save&Compile disabled, editing/Close
// kept, local running state only on dispatch success), Estate
// tools (mutating + Confirm disabled, broadcast input + Cancel
// kept, covenant request gated). No core ViewerSession API
// changed.
//
// Credited prior iOS work, not duplicated: BackgroundSession-
// Policy.ConnectionState / SceneActivity (reused verbatim below),
// BackgroundGraceReconnect, NetworkHandoverRecoveryPolicy.
// Code search on the local tree: SimulatorConnectionGate /
// runConnected / reconnecting_banner total 0 — genuine gap.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize owed (G-542-2).

import Foundation

enum SimulatorConnectionGatePolicy {
    typealias ConnectionState = BackgroundSessionPolicy.ConnectionState
    typealias SceneActivity = BackgroundSessionPolicy.SceneActivity

    /// The one session error the gate converts into a refusal.
    /// The shell's session adapter throws this (and only this)
    /// when a dispatch races a disconnect; every other error
    /// propagates, exactly as Android rethrows non-
    /// IllegalStateException failures.
    enum SessionError: Error, Equatable {
        case notConnected
    }

    /// Why a dispatch did or did not happen. Android returns a
    /// bare Bool and cannot tell a pre-check skip from a race;
    /// iOS keeps them distinct so the shell can log/telemeter
    /// races without nagging the user twice.
    enum Outcome: Equatable {
        case dispatched
        case skippedNotConnected(state: ConnectionState)
        case raceDisconnected
        case deferredNotForeground(scene: SceneActivity)

        var didDispatch: Bool { self == .dispatched }
    }

    /// The four Android surfaces plus the WorldScreen link
    /// action PR #374 also guarded.
    enum Surface: String, CaseIterable, Equatable {
        case balance
        case buildStudio
        case lslEditor
        case estateTools
        case worldLink
    }

    /// What a control does. Only simulator-mutating controls
    /// gate; PR #374 deliberately keeps the rest live on every
    /// surface (cached balance opens, code editing continues,
    /// broadcast text can be typed, dialogs can be dismissed).
    enum ControlKind: Equatable {
        case simulatorMutating
        case localInput
        case inspection
        case dismissal
        case cachedDisplay
    }

    /// Minimum touch target for gated controls and the banner's
    /// dismiss affordance (iOS HIG); disabled controls keep
    /// their full-size frame so the sheet does not reflow when
    /// the connection returns.
    static let minTouchTargetPt: Double = 44

    static func isConnected(_ state: ConnectionState) -> Bool {
        state == .connected
    }

    /// Control enablement matrix. A simulator-mutating control
    /// is enabled only while connected AND the scene is active:
    /// iOS may suspend the process at any point once it leaves
    /// .active, so a tap queued during an interruption must not
    /// fire a simulator mutation from the background. Every
    /// non-mutating kind stays enabled in every state.
    static func isEnabled(
        surface: Surface, kind: ControlKind,
        state: ConnectionState, scene: SceneActivity
    ) -> Bool {
        _ = surface // matrix is uniform; surface kept for call-site clarity
        guard kind == .simulatorMutating else { return true }
        return isConnected(state) && scene == .active
    }

    /// VoiceOver hint explaining a disabled mutating control;
    /// nil when the control is enabled or not mutating. Android
    /// disables silently apart from the banner; a touch user
    /// exploring by VoiceOver needs the reason on the control.
    static func disabledHint(
        kind: ControlKind,
        state: ConnectionState, scene: SceneActivity
    ) -> String? {
        guard kind == .simulatorMutating else { return nil }
        if !isConnected(state) {
            return banner(state: state, scene: scene)?.fallbackText
        }
        if scene != .active {
            return "Simulator actions pause while the app is not active."
        }
        return nil
    }

    struct Banner: Equatable {
        enum Kind: Equatable {
            case reconnecting
            case connecting
            case disconnected
            case loggingOut
            case pausedNotForeground
        }

        var kind: Kind
        var localizationKey: String
        var fallbackText: String
        /// Polite live-region announcement (Android
        /// linkpointPoliteStatus); never assertive — a reconnect
        /// must not interrupt VoiceOver mid-sentence.
        var announcesPolitely: Bool { true }
    }

    /// Inline banner for a simulator-mutating panel, or nil
    /// when actions are live. Android shows its "Reconnecting…"
    /// banner for every non-connected state, including a plain
    /// disconnect; iOS names the actual state. The shell places
    /// it inside the sheet's safe area, above the controls it
    /// explains, in the single window.
    static func banner(
        state: ConnectionState, scene: SceneActivity
    ) -> Banner? {
        switch state {
        case .connected:
            guard scene != .active else { return nil }
            return Banner(
                kind: .pausedNotForeground,
                localizationKey: "shell_paused_not_foreground_notice",
                fallbackText:
                    "Simulator actions pause while the app is not active.")
        case .reconnecting:
            return Banner(
                kind: .reconnecting,
                localizationKey: "shell_reconnecting_simulator_notice",
                fallbackText:
                    "Reconnecting to simulator. Simulator actions "
                    + "pause until connected.")
        case .connecting:
            return Banner(
                kind: .connecting,
                localizationKey: "shell_connecting_simulator_notice",
                fallbackText:
                    "Connecting to simulator. Simulator actions "
                    + "pause until connected.")
        case .disconnected:
            return Banner(
                kind: .disconnected,
                localizationKey: "shell_disconnected_simulator_notice",
                fallbackText:
                    "Not connected to a simulator. Simulator "
                    + "actions are unavailable.")
        case .loggingOut:
            return Banner(
                kind: .loggingOut,
                localizationKey: "shell_logging_out_simulator_notice",
                fallbackText:
                    "Logging out. Simulator actions are unavailable.")
        }
    }

    /// Safe-dispatch boundary. Pre-checks connection and scene
    /// activity, then runs `action`; a `SessionError
    /// .notConnected` thrown by the action (the check-then-act
    /// race) becomes `.raceDisconnected` instead of a crash.
    /// CancellationError and every other error propagate.
    ///
    /// `onRefused` fires for EVERY refusal. Android invokes its
    /// callback only when a message string is also supplied, so
    /// a caller passing just a callback is silently dropped;
    /// that defect is not copied.
    static func run(
        state: () -> ConnectionState,
        scene: SceneActivity,
        onRefused: ((Outcome) -> Void)? = nil,
        action: () throws -> Void
    ) rethrows -> Outcome {
        let current = state()
        guard isConnected(current) else {
            let outcome = Outcome.skippedNotConnected(state: current)
            onRefused?(outcome)
            return outcome
        }
        guard scene == .active else {
            let outcome = Outcome.deferredNotForeground(scene: scene)
            onRefused?(outcome)
            return outcome
        }
        do {
            try action()
        } catch SessionError.notConnected {
            onRefused?(.raceDisconnected)
            return .raceDisconnected
        }
        return .dispatched
    }

    /// Dispatch plus optimistic local UI state: `applyLocal`
    /// runs only after a successful dispatch, generalising
    /// PR #374's LSL rule (local `running` flips only when the
    /// send succeeds) to every surface, so a refused action
    /// never leaves the sheet showing state the simulator
    /// never received.
    static func runApplyingLocalMutation(
        state: () -> ConnectionState,
        scene: SceneActivity,
        onRefused: ((Outcome) -> Void)? = nil,
        action: () throws -> Void,
        applyLocal: () -> Void
    ) rethrows -> Outcome {
        let outcome = try run(
            state: state, scene: scene,
            onRefused: onRefused, action: action)
        if outcome.didDispatch {
            applyLocal()
        }
        return outcome
    }

    /// Dedupes the refresh-on-connect triggers PR #374 gates
    /// (balance refresh, covenant request, script-running
    /// query, task-inventory fetch). Android keys them on
    /// `LaunchedEffect(isConnected)`, which refires on every
    /// recomposition edge into connected; iOS keys them on the
    /// connection epoch so each surface refreshes at most once
    /// per connection, and a stale epoch never refreshes.
    struct RefreshEpochTracker: Equatable {
        private var lastEpochBySurface: [Surface: Int] = [:]

        init() {}

        mutating func shouldRefresh(
            surface: Surface, state: ConnectionState, epoch: Int
        ) -> Bool {
            guard isConnected(state), epoch >= 0 else { return false }
            if let last = lastEpochBySurface[surface], epoch <= last {
                return false
            }
            lastEpochBySurface[surface] = epoch
            return true
        }

        func lastEpoch(for surface: Surface) -> Int? {
            lastEpochBySurface[surface]
        }
    }
}

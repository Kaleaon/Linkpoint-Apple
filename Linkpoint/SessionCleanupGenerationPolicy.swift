import Foundation

/// Mirror c810 (iOS): Android 6d03a6f5 AO reconnect-race contract,
/// translated to iOS parameters (single-window, strict lifecycle:
/// background suspension can deliver disconnect cleanup late, after
/// a foreground reconnect has already reloaded account state).
///
/// A lagging disconnect / grid-switch cleanup must re-validate
/// supersession at clear time, not only at handler entry. Android
/// used a bare state recheck; this policy uses the stronger
/// generation token the c809 extraction recommended: every new
/// connect attempt bumps the generation, cleanup captured under an
/// older generation is stale and must not wipe the live session
/// (AO profile, appearance draft, pinned outfits, contacts, etc.).
/// If the reconnect later fails, its own disconnect cleanup runs
/// under the current generation and performs the clear then.
public struct SessionCleanupGenerationPolicy: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case disconnected
        case connecting
        case connected
    }

    public private(set) var generation: UInt64
    public private(set) var phase: Phase

    /// Mirror c864 (iOS): Android 32666c2e startup race.
    /// The initial disconnected phase at cold start is not
    /// a disconnect event: no session ever existed, so it
    /// must not clear voice continuity, parcel-audio
    /// continuity, a silenced incoming call, its ringtone,
    /// or its notification. iOS parameters: strict scene
    /// lifecycle can replay the idle/disconnected state on
    /// foregrounding before any connect, and CallKit /
    /// notification dismissal on that replay would kill a
    /// call surface that was never this session's to end.
    /// Only a disconnect after a non-disconnected phase
    /// (connecting or connected) is a real disconnect.
    public private(set) var hasSeenNonDisconnectedPhase: Bool

    public init(generation: UInt64 = 0, phase: Phase = .disconnected) {
        self.generation = generation
        self.phase = phase
        self.hasSeenNonDisconnectedPhase = phase != .disconnected
    }

    /// A new connect attempt supersedes all earlier cleanup.
    public mutating func beginConnect() -> UInt64 {
        generation &+= 1
        phase = .connecting
        hasSeenNonDisconnectedPhase = true
        return generation
    }

    public mutating func markConnected(generation token: UInt64) {
        guard token == generation else { return }
        phase = .connected
        hasSeenNonDisconnectedPhase = true
    }

    public mutating func markDisconnected(generation token: UInt64) {
        guard token == generation else { return }
        phase = .disconnected
    }

    /// Disconnect cleanup may clear transient + account-scoped
    /// state only for the current generation while still
    /// disconnected at clear time. A fast reconnect (connecting or
    /// connected, newer generation) makes it stale: skip, the
    /// connected handler has reloaded account state.
    public func shouldRunDisconnectCleanup(capturedGeneration: UInt64) -> Bool {
        capturedGeneration == generation && phase == .disconnected
    }

    /// Async grid-switch: never clear account-scoped state while
    /// connected (stale job landing after reconnect). Pre-connect
    /// switches (login / enter-world) still clear. An intentional
    /// switch that genuinely changes account/grid scope must
    /// beginConnect() first, bumping the generation, so its own
    /// clear is current-generation and not mistaken for stale.
    public func shouldClearAccountStateOnGridSwitch(
        capturedGeneration: UInt64
    ) -> Bool {
        capturedGeneration == generation && phase != .connected
    }

    /// What a disconnect may clear, per Android 32666c2e.
    /// Voice + parcel-audio continuity survive an
    /// auto-reconnect; the silenced-call / ringtone /
    /// notification clear runs on any real disconnect.
    /// A cold-start disconnected replay clears nothing.
    public struct DisconnectVoiceClearPlan: Equatable, Sendable {
        public var clearVoiceContinuity: Bool
        public var clearParcelAudioContinuity: Bool
        public var clearSilencedIncomingCall: Bool
        public var stopIncomingCallRingtone: Bool
        public var dismissIncomingCallNotification: Bool

        public static let none = DisconnectVoiceClearPlan(
            clearVoiceContinuity: false,
            clearParcelAudioContinuity: false,
            clearSilencedIncomingCall: false,
            stopIncomingCallRingtone: false,
            dismissIncomingCallNotification: false
        )
    }

    public func disconnectVoiceClearPlan(
        capturedGeneration: UInt64,
        willAutoReconnect: Bool
    ) -> DisconnectVoiceClearPlan {
        guard hasSeenNonDisconnectedPhase,
              shouldRunDisconnectCleanup(
                  capturedGeneration: capturedGeneration
              )
        else { return .none }
        return DisconnectVoiceClearPlan(
            clearVoiceContinuity: !willAutoReconnect,
            clearParcelAudioContinuity: !willAutoReconnect,
            clearSilencedIncomingCall: true,
            stopIncomingCallRingtone: true,
            dismissIncomingCallNotification: true
        )
    }
}

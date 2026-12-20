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

    public init(generation: UInt64 = 0, phase: Phase = .disconnected) {
        self.generation = generation
        self.phase = phase
    }

    /// A new connect attempt supersedes all earlier cleanup.
    public mutating func beginConnect() -> UInt64 {
        generation &+= 1
        phase = .connecting
        return generation
    }

    public mutating func markConnected(generation token: UInt64) {
        guard token == generation else { return }
        phase = .connected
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
}

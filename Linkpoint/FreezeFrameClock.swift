// Linkpoint — Shared pure-Swift simulation clock and automatic-unfreeze policy
// for Freeze Frame photography across iOS and macOS.

import Foundation

/// Shared simulation clock and automatic-unfreeze policy used by the 3D world
/// renderer to implement Freeze Frame photography.
///
/// When `frozen` is `true`, `elapsedSeconds` and `envTimeSeconds` remain
/// constant and `advance(dtSeconds:frozen:)` returns `0` so local avatars,
/// Animesh, flexible prims, water surfaces, weather, and particles stay paused
/// while camera controls, EEP sky/sun adjustments, studio lights, shadows, and
/// post-processing remain live.
struct FreezeFrameClock: Equatable, Sendable {
    private(set) var elapsedSeconds: Float = 0
    private(set) var envTimeSeconds: Float = 0
    private var wasFrozen: Bool = false

    /// Advances simulation clocks by `dtSeconds` when `frozen` is `false`.
    /// Returns the effective simulation delta (`0` while frozen).
    mutating func advance(dtSeconds: Float, frozen: Bool) -> Float {
        if frozen {
            wasFrozen = true
            return 0
        }
        let clampedDt: Float = (dtSeconds.isFinite && dtSeconds > 0) ? dtSeconds : 0
        elapsedSeconds += clampedDt
        envTimeSeconds += clampedDt
        return clampedDt
    }

    /// Returns `true` exactly once when transitioning from frozen (`true`) back
    /// to running (`false`), signalling the renderer to force a clean scene
    /// resync for network updates accumulated while frozen.
    mutating func consumeResumeEdge(frozen: Bool) -> Bool {
        if frozen {
            wasFrozen = true
            return false
        }
        if wasFrozen {
            wasFrozen = false
            return true
        }
        return false
    }

    /// Returns `true` when an active Freeze Frame session must be automatically
    /// cleared so the user is never stranded in a paused scene.
    static func shouldAutoUnfreeze(
        regionChanged: Bool = false,
        videoRecordingStarting: Bool = false,
        teleportActive: Bool = false,
        sessionDisconnected: Bool = false
    ) -> Bool {
        regionChanged || videoRecordingStarting || teleportActive || sessionDisconnected
    }
}

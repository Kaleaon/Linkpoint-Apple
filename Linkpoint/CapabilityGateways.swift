// CapabilityGateways.swift — protocol-typed feature gateways for
// unlanded linkpoint-base capabilities (U-67 RecordingConsent,
// U-68 MotionInterpolation, U-69 AssetStreaming).
//
// Each domain store queries its typed capability gateway instead of
// embedding inline `.pendingBase` stubs in live session code. When
// `linkpoint-base` ships a capability, swapping in the live gateway
// implementation activates live behavior automatically with zero UI
// rewrites, while unlanded capabilities continue reporting honest
// `.pendingBase` status without fabricating grid state or frame ticks.

import Foundation

/// Honest availability status reported by a protocol-typed capability
/// gateway.
enum CapabilityAvailability: Equatable, Sendable {
    /// No active session or prerequisite is missing.
    case unavailable
    /// The iOS shell surface is wired, but `linkpoint-base` has not yet
    /// shipped the underlying core capability.
    case pendingBase
    /// The core capability is live and active.
    case available
}

// MARK: - Recording Consent Gateway (U-67)

/// Protocol-typed gateway for the U-67 recording-consent session flag
/// and nearby avatar ride-home snapshot.
protocol RecordingConsentGateway {
    /// Honest capability status for U-67 recording consent.
    var capabilityStatus: CapabilityAvailability { get }

    /// Push the stored consent value (`true` = consent, `false` = opt-out)
    /// into the core session flag once per login or on toggle flip.
    func pushRecordingConsent(_ consent: Bool, hasSession: Bool) -> RecordingConsentPushResult

    /// Read the nearby avatars' recording-consent ride-home snapshot.
    /// Returns an empty array when unlanded (never fabricates rows).
    func nearbyRecordingConsent(hasSession: Bool) -> [NearbyAvatarConsent]
}

/// Default U-67 gateway while B8.17 is unlanded in `linkpoint-base`.
struct PendingBaseRecordingConsentGateway: RecordingConsentGateway {
    var capabilityStatus: CapabilityAvailability { .pendingBase }

    func pushRecordingConsent(_ consent: Bool, hasSession: Bool) -> RecordingConsentPushResult {
        _ = consent
        guard hasSession else { return .noSession }
        return .pendingBase
    }

    func nearbyRecordingConsent(hasSession: Bool) -> [NearbyAvatarConsent] {
        _ = hasSession
        return []
    }
}

// MARK: - Motion Interpolation Gateway (U-68)

/// Protocol-typed gateway for the U-68 per-frame motion interpolation
/// tick and capability flag.
protocol MotionInterpolationGateway {
    /// Honest capability status for U-68 motion interpolation.
    var capabilityStatus: CapabilityAvailability { get }

    /// Mirrors the `motion_interpolation` capabilities key (`false` in M2
    /// while the base claim is unlanded).
    var isAvailable: Bool { get }

    /// Request one per-frame `lp_motion_tick()` from the Filament render loop.
    func requestMotionTick(hasSession: Bool) -> MotionTickResult
}

/// Default U-68 gateway while the U-68 base claim is unlanded in `linkpoint-base`.
struct PendingBaseMotionInterpolationGateway: MotionInterpolationGateway {
    var capabilityStatus: CapabilityAvailability { .pendingBase }

    var isAvailable: Bool { MotionInterpolation.capabilityAvailableInM2 }

    func requestMotionTick(hasSession: Bool) -> MotionTickResult {
        guard hasSession else { return .noSession }
        return .pendingBase
    }
}

// MARK: - Asset Streaming Gateway (U-69)

/// Protocol-typed gateway for the U-69 asset-streaming priority pump,
/// capabilities, and on-demand texture fetch.
protocol AssetStreamingGateway {
    /// Honest capability status for U-69 asset streaming.
    var capabilityStatus: CapabilityAvailability { get }

    /// Streaming capability flags (`lp_streaming_capabilities_json`).
    var capabilities: StreamingCapabilities { get }

    /// Request one per-frame `lp_streaming_tick()` beside `lp_motion_tick()`.
    func requestStreamingTick(hasSession: Bool) -> StreamingTickResult

    /// Request an on-demand texture fetch (`lp_streaming_fetch_now`).
    func fetchTextureNow(id: String, noAssetFetch: Bool, hasSession: Bool) -> OnDemandFetchResult
}

/// Default U-69 gateway while the U-69 priority surface is unlanded in
/// `linkpoint-base`.
struct PendingBaseAssetStreamingGateway: AssetStreamingGateway {
    var capabilityStatus: CapabilityAvailability { .pendingBase }

    var capabilities: StreamingCapabilities { .noneLive }

    func requestStreamingTick(hasSession: Bool) -> StreamingTickResult {
        guard hasSession else { return .noSession }
        return .pendingBase
    }

    func fetchTextureNow(id: String, noAssetFetch: Bool, hasSession: Bool) -> OnDemandFetchResult {
        guard !id.isEmpty else { return .invalidArgument }
        guard !noAssetFetch else { return .gateOn }
        guard hasSession else { return .unsupported }
        return .unsupported
    }
}

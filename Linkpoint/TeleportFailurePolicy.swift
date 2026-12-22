// TeleportFailurePolicy.swift - mirror cycle 612 (iOS).
//
// Mirrors Android PR #851 (merge ae14ae9f; 6fbd5698 + 09a79d41)
// in iOS parameters (touch, single-window, safe areas, app
// lifecycle; never copied from macOS): canonical teleport-
// failure classification (5 new codes invalid_tport,
// no_response, couldnt_start_teleport, too_many_requests,
// no_home plus 8 pre-existing), Android alias sets/messages/
// expectedUserError/prose fragments verbatim, localization
// keys session.teleport.error.<code> with English fallback
// until fr/ja catalog entries land (G-612-1), auto-report
// ineligibility for expected rejections, attempt-guarded
// completed dismiss, and the AgentUpdate snapshot-ordering
// contract (wire send is base-owned on iOS; G-612-2 live
// proof). Raw simulator tokens never reach the touch sheet.
// UNVERIFIED-ON-APPLE (no Xcode in this sandbox).

import Foundation

/// One classified teleport failure, mirroring Android
/// TeleportMessages.ClassifiedFailure plus iOS key/eligibility.
public struct TeleportClassifiedFailure: Equatable, Sendable {
    public let message: String
    public let reasonCode: String?
    public let expectedUserError: Bool
    public init(message: String, reasonCode: String?,
                expectedUserError: Bool) {
        self.message = message
        self.reasonCode = reasonCode
        self.expectedUserError = expectedUserError
    }

    public var localizationKey: String? {
        reasonCode.map { "session.teleport.error." + $0 }
    }

    /// Expected rejections must not file automatic bug reports.
    public var autoReportEligible: Bool { !expectedUserError }
}

public enum TeleportFailurePolicy {
    public static let codeNoHost = "no_host"
    public static let codeInvalidTeleport = "invalid_tport"
    public static let codeLandmarkNotFound = "landmark_not_found"
    public static let codeRegionFull = "region_full"
    public static let codeAccessDenied = "access_denied"
    public static let codeBlocked = "blocked_tport"
    public static let codeMaturityRestricted = "maturity_restricted"
    public static let codePaymentInfoRequired = "payment_info_required"
    public static let codeInProgress = "in_progress"
    public static let codeCancelled = "cancelled"
    public static let codeNoResponse = "no_response"
    public static let codeCouldntStart = "couldnt_start_teleport"
    public static let codeTooManyRequests = "too_many_requests"
    public static let codeNoHome = "no_home"
    public static let allReasonCodes: [String] = [
        codeNoHost, codeInvalidTeleport, codeLandmarkNotFound, codeRegionFull, codeAccessDenied, codeBlocked, codeMaturityRestricted, codePaymentInfoRequired, codeInProgress, codeCancelled, codeNoResponse, codeCouldntStart, codeTooManyRequests, codeNoHome,
    ]
    private static let table: [String: (String, String)] = [
        "no_host": (codeNoHost, "Unable to locate teleport destination. The region may be offline or no longer exists."),
        "cannot_find_destination": (codeNoHost, "Unable to locate teleport destination. The region may be offline or no longer exists."),
        "could_not_find_destination": (codeNoHost, "Unable to locate teleport destination. The region may be offline or no longer exists."),
        "no_destination": (codeNoHost, "Unable to locate teleport destination. The region may be offline or no longer exists."),
        "region_offline": (codeNoHost, "Unable to locate teleport destination. The region may be offline or no longer exists."),
        "region_down": (codeNoHost, "Unable to locate teleport destination. The region may be offline or no longer exists."),
        "teleportnohost": (codeNoHost, "Unable to locate teleport destination. The region may be offline or no longer exists."),
        "invalid_tport": (codeInvalidTeleport, "Problem encountered processing your teleport request. Please try again, or log out and back in if the issue persists."),
        "invalid_teleport": (codeInvalidTeleport, "Problem encountered processing your teleport request. Please try again, or log out and back in if the issue persists."),
        "teleport_invalid": (codeInvalidTeleport, "Problem encountered processing your teleport request. Please try again, or log out and back in if the issue persists."),
        "could_not_find_landmark": (codeLandmarkNotFound, "The landmark destination could not be found."),
        "no_landmark": (codeLandmarkNotFound, "The landmark destination could not be found."),
        "landmark_not_found": (codeLandmarkNotFound, "The landmark destination could not be found."),
        "region_full": (codeRegionFull, "The destination region is full."),
        "destination_full": (codeRegionFull, "The destination region is full."),
        "no_access": (codeAccessDenied, "Access to the teleport destination is restricted."),
        "banned": (codeAccessDenied, "Access to the teleport destination is restricted."),
        "blocked": (codeAccessDenied, "Access to the teleport destination is restricted."),
        "telehub_blocked": (codeAccessDenied, "Access to the teleport destination is restricted."),
        "access_denied": (codeAccessDenied, "Access to the teleport destination is restricted."),
        "blocked_tport": (codeBlocked, "Teleporting into that region is blocked right now. Try again later or choose another destination."),
        "teleport_blocked": (codeBlocked, "Teleporting into that region is blocked right now. Try again later or choose another destination."),
        "blocked_teleport": (codeBlocked, "Teleporting into that region is blocked right now. Try again later or choose another destination."),
        "maturity": (codeMaturityRestricted, "Your account maturity settings do not allow access to this destination."),
        "too_young": (codeMaturityRestricted, "Your account maturity settings do not allow access to this destination."),
        "age_restricted": (codeMaturityRestricted, "Your account maturity settings do not allow access to this destination."),
        "maturity_restricted": (codeMaturityRestricted, "Your account maturity settings do not allow access to this destination."),
        "payment_info_required": (codePaymentInfoRequired, "The destination requires payment information on file."),
        "busy": (codeInProgress, "Another teleport is already in progress."),
        "in_progress": (codeInProgress, "Another teleport is already in progress."),
        "cancelled": (codeCancelled, "Teleport was cancelled."),
        "canceled": (codeCancelled, "Teleport was cancelled."),
        "no_response": (codeNoResponse, "The destination region did not respond to the teleport request."),
        "no_reply": (codeNoResponse, "The destination region did not respond to the teleport request."),
        "destination_no_response": (codeNoResponse, "The destination region did not respond to the teleport request."),
        "couldnt_start_teleport": (codeCouldntStart, "Unable to start teleport. Please try again in a moment."),
        "could_not_start_teleport": (codeCouldntStart, "Unable to start teleport. Please try again in a moment."),
        "failed_to_start_teleport": (codeCouldntStart, "Unable to start teleport. Please try again in a moment."),
        "too_many_requests": (codeTooManyRequests, "Too many teleport requests. Please wait a moment and try again."),
        "teleport_throttled": (codeTooManyRequests, "Too many teleport requests. Please wait a moment and try again."),
        "rate_limited": (codeTooManyRequests, "Too many teleport requests. Please wait a moment and try again."),
        "no_home": (codeNoHome, "You do not have a home location set."),
        "home_not_set": (codeNoHome, "You do not have a home location set."),
    ]
    private static let expectedProseFragments: [String] = [
        "destination region is full",
        "region is full",
        "target region is full",
        "could not find teleport destination",
        "unable to locate teleport destination",
        "destination is offline",
        "region is offline",
        "region is currently offline",
        "region is restarting",
        "teleport refused",
        "you are banned",
        "not allowed to enter",
        "access to this region",
        "access to the parcel",
        "maturity rating",
        "payment info",
        "too many teleports",
        "cannot teleport",
        "teleport cancelled",
        "teleport canceled",
    ]

    /// Classify exactly as Android classifyFailure: trim, empty
    /// -> "Unable to complete teleport." (unexpected), normalize
    /// lowercase with '-'/' ' -> '_', canonical table, else any
    /// other simulator *_tport token is a known-shape refusal
    /// (s1791, Android 60832571: generic message, reasonCode =
    /// normalized token, expected -- never raw, never auto-filed),
    /// else prose with expected-fragment scan. iOS addition:
    /// strip a leading "Teleport failed: " core-status prefix
    /// before matching.
    public static func classifyFailure(
        _ rawReason: String
    ) -> TeleportClassifiedFailure {
        var trimmed = rawReason.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let prefix = "Teleport failed: "
        if trimmed.hasPrefix(prefix) {
            trimmed = String(trimmed.dropFirst(prefix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if trimmed.isEmpty {
            return TeleportClassifiedFailure(
                message: "Unable to complete teleport.",
                reasonCode: nil, expectedUserError: false
            )
        }
        let normalized = trimmed.lowercased()
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
        if let (code, message) = table[normalized] {
            return TeleportClassifiedFailure(
                message: message, reasonCode: code,
                expectedUserError: true
            )
        }
        if normalized.hasSuffix("_tport") {
            return TeleportClassifiedFailure(
                message: "The region refused the teleport. Please try again in a moment.",
                reasonCode: normalized,
                expectedUserError: true
            )
        }
        let lower = trimmed.lowercased()
        let expected = expectedProseFragments.contains {
            lower.contains($0)
        }
        return TeleportClassifiedFailure(
            message: trimmed, reasonCode: nil,
            expectedUserError: expected
        )
    }

    /// Delayed completed clear (Android 6fbd5698): only clear
    /// the attempt that completed; a newer attempt survives.
    public static func shouldClearCompleted(
        currentAttemptId: Int64?, completedAttemptId: Int64
    ) -> Bool {
        guard let currentAttemptId else { return false }
        return currentAttemptId == completedAttemptId
    }
}

/// AgentUpdate snapshot ordering on region entry (Android
/// 09a79d41): snapshot+encode initial AgentUpdate BEFORE
/// CompleteAgentMovement so a fast AgentMovementComplete reply
/// cannot overwrite arrival position/heading; then send, mirror
/// to child circuits with zero flags, record sent. On iOS this
/// runs inside linkpoint-base; validator pins the contract.
public enum AgentUpdateEntryOrdering {
    public enum Step: String, Equatable, Sendable {
        case snapshotAndEncodeInitialUpdate
        case useCircuitCode
        case completeAgentMovement
        case sendInitialUpdate
        case sendChildUpdatesZeroFlags
        case recordSent
    }

    public static let canonicalFreshWithChildren: [Step] = [
        .snapshotAndEncodeInitialUpdate, .useCircuitCode,
        .completeAgentMovement, .sendInitialUpdate,
        .sendChildUpdatesZeroFlags, .recordSent,
    ]
    public static func isValid(_ steps: [Step]) -> Bool {
        func index(_ step: Step) -> Int? { steps.firstIndex(of: step) }
        guard let snapshot = index(.snapshotAndEncodeInitialUpdate),
              let complete = index(.completeAgentMovement),
              let send = index(.sendInitialUpdate),
              let record = index(.recordSent) else { return false }
        if !(snapshot < complete && complete < send
            && send < record) { return false }
        if record != steps.count - 1 { return false }
        if let circuit = index(.useCircuitCode),
           !(snapshot < circuit && circuit < complete) {
            return false
        }
        if let child = index(.sendChildUpdatesZeroFlags),
           !(send < child && child < record) { return false }
        return Set(steps).count == steps.count
    }
}

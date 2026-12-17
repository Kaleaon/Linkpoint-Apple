// Linkpoint for iOS — teleport region-health pre-check and
// error recovery policy.
//
// Mirror cycle 692: design 819fb6ad added a teleport
// region-health pre-check + error recovery sheet (Windows
// c691 spec T953-T962). iOS already classifies genuine
// TeleportFailed reasons (TeleportFailurePolicy, c612); it
// had no pre-check verdict and no recovery-sheet state
// machine. This is that policy, in iOS parameters — touch
// single-window shell, one sheet state, VoiceOver icon +
// label (never colour alone). Pure policy first; sheet
// presentation/host wiring is the follow-up.
//
// Honesty guard (design mock is not protocol): verdicts come
// only from real grid data already held. Unknown or stale
// data is UNKNOWN and the teleport proceeds to the real
// transfer; nothing here fabricates an offline/full verdict
// or blocks a teleport on a guess.

import Foundation

/// Region health as proven by held grid data. `unknown` is
/// the honest default, not a failure.
enum TeleportRegionHealth: Equatable {
    case online
    case full
    case offline
    case unknown

    /// Catalog key for the badge label; copy is never invented
    /// in the shell.
    var badgeLabelKey: String {
        switch self {
        case .online:
            return "teleport.region.health.online"
        case .full:
            return "teleport.region.health.full"
        case .offline:
            return "teleport.region.health.offline"
        case .unknown:
            return "teleport.region.health.unknown"
        }
    }

    /// SF Symbol paired with the label so severity is never
    /// colour alone.
    var badgeIconName: String {
        switch self {
        case .online:
            return "checkmark.circle"
        case .full:
            return "person.2.fill"
        case .offline:
            return "wifi.slash"
        case .unknown:
            return "questionmark.circle"
        }
    }

    /// Destination rows badge only a proven verdict;
    /// unknown renders no badge rather than a guessed
    /// label on every row.
    var showsDestinationBadge: Bool {
        self != .unknown
    }

    /// VoiceOver label for a teleport-history row, exactly
    /// once (mirror cycle 713; Android 36038b74 made the
    /// badge TalkBack exactly-once via
    /// clearAndSetSemantics). The visual badge stays
    /// accessibility-hidden inside the row button, so a
    /// proven verdict is folded into the row's single
    /// accessibility label here — before, the hidden badge
    /// plus a health-free row label announced the verdict
    /// zero times. Unknown or a blank health label adds
    /// nothing; the verdict is never announced twice.
    func historyRowAccessibilityLabel(
        base: String,
        healthLabel: String
    ) -> String {
        let trimmed = healthLabel.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard showsDestinationBadge, !trimmed.isEmpty else {
            return base
        }
        return "\(base), \(trimmed)"
    }
}

/// Grid data the client already holds about a destination.
/// Every field is optional because absence is normal; absence
/// proves nothing.
struct HeldRegionHealthData: Equatable {
    let simulatorOnline: Bool?
    let agentCount: Int?
    let capacity: Int?
    let ageSeconds: Double
}

/// Typed recovery-sheet codes (design taxonomy). Titles and
/// reasons are catalog keys; the simulator's own reason, when
/// present, is carried verbatim on the sheet instead.
enum TeleportRecoveryCode: String, Equatable {
    case regionOffline = "REGION_OFFLINE"
    case regionFull = "REGION_FULL"
    case transferTimeout = "TRANSFER_TIMEOUT"
    case regionUnreachable = "REGION_UNREACHABLE"
    case clientOffline = "CLIENT_OFFLINE"

    var titleKey: String {
        "teleport.recovery." + rawValue.lowercased() + ".title"
    }

    var reasonKey: String {
        "teleport.recovery." + rawValue.lowercased() + ".reason"
    }

    /// Design icon mapping in SF Symbols: timeout wifi-off,
    /// full users, everything else alert-triangle.
    var iconName: String {
        switch self {
        case .transferTimeout, .clientOffline:
            return "wifi.slash"
        case .regionFull:
            return "person.2.fill"
        case .regionOffline, .regionUnreachable:
            return "exclamationmark.triangle.fill"
        }
    }
}

/// What a teleport dispatch may do after the pre-check.
enum TeleportPrecheckDecision: Equatable {
    case proceed
    case proceedUnknownHealth
    case proceedInSimulator
    case blocked(TeleportRecoveryCode)
}

enum TeleportRecoveryPolicy {
    /// Health from held data only. Stale data (older than the
    /// caller's freshness bound) ages to unknown; a count
    /// without capacity, or capacity without a count, proves
    /// neither full nor online.
    static func health(
        held: HeldRegionHealthData?,
        maxAgeSeconds: Double
    ) -> TeleportRegionHealth {
        guard let held, held.ageSeconds >= 0,
              held.ageSeconds <= maxAgeSeconds else {
            return .unknown
        }
        if held.simulatorOnline == false {
            return .offline
        }
        if let count = held.agentCount, let capacity = held.capacity,
           capacity > 0, count >= capacity {
            return .full
        }
        if held.simulatorOnline == true {
            return .online
        }
        return .unknown
    }

    /// Pre-check before dispatch. Client-offline blocks any
    /// dispatch into a dead session. A coordinate-only jump
    /// (no destination region) stays in the active simulator.
    /// Only a proven offline/full verdict blocks; unknown
    /// proceeds to the real transfer, whose genuine failure
    /// raises the sheet.
    static func precheck(
        clientOnline: Bool,
        destinationRegion: String?,
        held: HeldRegionHealthData?,
        maxAgeSeconds: Double
    ) -> TeleportPrecheckDecision {
        if !clientOnline {
            return .blocked(.clientOffline)
        }
        let region = destinationRegion?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if region == nil || region?.isEmpty == true {
            return .proceedInSimulator
        }
        switch health(held: held, maxAgeSeconds: maxAgeSeconds) {
        case .offline:
            return .blocked(.regionOffline)
        case .full:
            return .blocked(.regionFull)
        case .online:
            return .proceed
        case .unknown:
            return .proceedUnknownHealth
        }
    }

    /// Recovery-sheet code for a genuine TeleportFailed,
    /// from the classified reason code (mirror cycle 612).
    /// Only failures the sheet can honestly retry map:
    /// no-response is the transfer timeout, no-host means
    /// the destination is unreachable, region-full retries
    /// once space frees. Access/maturity/payment/cancelled
    /// and unclassified failures keep the progress-sheet
    /// failure only — retrying them from this sheet would
    /// promise a recovery that does not exist.
    static func recoveryCode(
        forClassifiedReasonCode reasonCode: String?
    ) -> TeleportRecoveryCode? {
        switch reasonCode {
        case TeleportFailurePolicy.codeNoResponse:
            return .transferTimeout
        case TeleportFailurePolicy.codeNoHost:
            return .regionUnreachable
        case TeleportFailurePolicy.codeRegionFull:
            return .regionFull
        default:
            return nil
        }
    }
}

/// One raised recovery sheet. Coordinates are shown exactly
/// as dispatched; absent coordinates are never defaulted in
/// display (the design's <128,128,26> is mock-only).
struct TeleportRecoverySheet: Equatable {
    let code: TeleportRecoveryCode
    let region: String
    let coordsText: String?
    let attempt: Int
    let simulatorReason: String?

    /// Attempt label shows from the second attempt on.
    var attemptLabel: String? {
        attempt > 1 ? "ATTEMPT #\(attempt)" : nil
    }

    var targetText: String {
        if let coordsText, !coordsText.isEmpty {
            return region + " " + coordsText
        }
        return region
    }
}

/// What the host must do after a sheet action. The policy
/// never dispatches anything itself.
enum TeleportRecoveryAction: Equatable {
    case redispatch(region: String, attempt: Int, rerunPrecheck: Bool)
    case teleportHome(region: String)
    case reconnect
    case none
}

/// Single-window sheet state: one error state for the shell,
/// a newer attempt supersedes it at dispatch, retry is
/// exactly once per tap and never stacks in flight, and
/// there is no auto-retry timer.
struct TeleportRecoveryController: Equatable {
    private(set) var sheet: TeleportRecoverySheet?
    private(set) var retryInFlight = false

    mutating func raise(_ sheet: TeleportRecoverySheet) {
        self.sheet = sheet
        retryInFlight = false
    }

    /// A newer teleport attempt supersedes the sheet the
    /// moment it dispatches.
    mutating func supersedeAtDispatch() {
        sheet = nil
        retryInFlight = false
    }

    /// Retry the same target with attempt + 1, re-running the
    /// pre-check (the region may have recovered or filled).
    /// In-flight taps do not stack. Client-offline offers
    /// reconnect instead of dispatching into a dead session.
    mutating func retry() -> TeleportRecoveryAction {
        guard let sheet, !retryInFlight else {
            return .none
        }
        if sheet.code == .clientOffline {
            return .reconnect
        }
        retryInFlight = true
        let next = sheet.attempt + 1
        self.sheet = TeleportRecoverySheet(
            code: sheet.code,
            region: sheet.region,
            coordsText: sheet.coordsText,
            attempt: next,
            simulatorReason: sheet.simulatorReason
        )
        return .redispatch(
            region: sheet.region,
            attempt: next,
            rerunPrecheck: true
        )
    }

    /// The retry failed (pre-check block or genuine
    /// TeleportFailed): the sheet stays on the same target
    /// and attempt, with the new code and the simulator's
    /// reason verbatim.
    mutating func retryFailed(
        code: TeleportRecoveryCode,
        simulatorReason: String?
    ) {
        guard let sheet else {
            return
        }
        retryInFlight = false
        self.sheet = TeleportRecoverySheet(
            code: code,
            region: sheet.region,
            coordsText: sheet.coordsText,
            attempt: sheet.attempt,
            simulatorReason: simulatorReason
        )
    }

    mutating func retrySucceeded() {
        sheet = nil
        retryInFlight = false
    }

    /// Teleport Home is offered only for a named home region
    /// and never into a dead session; an unset home means the
    /// button is absent, never a guessed destination.
    func homeActionAvailable(homeRegion: String?) -> Bool {
        guard let sheet, sheet.code != .clientOffline else {
            return false
        }
        let home = homeRegion?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return home?.isEmpty == false
    }

    mutating func teleportHome(
        homeRegion: String?
    ) -> TeleportRecoveryAction {
        guard homeActionAvailable(homeRegion: homeRegion),
              let homeRegion else {
            return .none
        }
        let home = homeRegion
            .trimmingCharacters(in: .whitespacesAndNewlines)
        sheet = nil
        retryInFlight = false
        return .teleportHome(region: home)
    }

    /// Dismiss is shell-local: it clears only the sheet and
    /// touches no landmark, history, or base state.
    mutating func dismiss() {
        sheet = nil
        retryInFlight = false
    }
}

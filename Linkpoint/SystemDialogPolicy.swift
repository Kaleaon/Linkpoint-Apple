// Mirror cycle 470 (iOS): Android PR #236 merge 5fd69719
// "Unified SystemDialog sheet host and shared CSUB sub-view
// registry", translated to iOS parameters: touch, single-window
// phone/tablet, safe-area bottom sheet (never Android bottom
// overlay / Compose, never macOS window/menu), 48pt targets,
// strict lifecycle (queue is a pure value rebuilt from bridge
// state, nothing retained across backgrounding). Credited prior
// work, not duplicated: NotificationCenterPolicy (records/DND,
// cycle 434), ScriptDialog/ScriptDialogView (llDialog/llTextBox),
// PendingOfferRow + PendingOffersBannerView (lure/friend/
// inventory/group), and LindenPaymentModal (payment target).
// This file adds only the PR #236
// delta: the unified 0-7 moment queue, the region-restart
// detector, the CSUB registry, and the segmented sub-view bar.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation
import Observation
import SwiftUI

// MARK: - Region restart detector (Android RegionRestartAlertDetector)

public enum RegionRestartAlertDetector {
    public static let restartPatterns: [String] = [
        "region restart",
        "region is restarting",
        "region will restart",
        "simulator is restarting",
        "simulator will restart",
        "will restart in",
        "restarting in",
        "restart for maintenance",
        "shutting down",
        "shut down in",
        "going down for",
        "rolling restart",
    ]

    public static func isRegionRestartAlert(_ record: NotificationRecord) -> Bool {
        guard record.kind == .simulatorAlert else { return false }
        return isRegionRestartMessage(title: record.title, body: record.body)
    }

    public static func isRegionRestartMessage(title: String, body: String) -> Bool {
        let combined = title.lowercased() + " " + body.lowercased()
        return restartPatterns.contains { combined.contains($0) }
    }
}

// MARK: - Region-restart countdown + evacuation (mirror c729)

// Android #1762 translated to iOS parameters (touch,
// single-window, safe-area sheet, 48pt targets, strict
// lifecycle: pure value state rebuilt from bridge alerts,
// nothing retained across disconnect/backgrounding beyond
// the state value itself). Android defects deliberately
// NOT copied: a named region in params/text wins over the
// current region and cancellation only clears on a match
// (or genuinely unnamed); negative/non-finite durations
// are rejected, never clamped to "restarting now", and
// every duration is capped to a sane restart window with
// saturating arithmetic; generic structured keys are a
// last resort behind explicit restart keys; broad
// shutdown phrasing alone never classifies, and UI binds
// to notificationId strictly; user-facing text is
// localization keys for the host, never hardcoded English
// in this policy; landmark dedupe keeps favourite /
// non-link label priority explicit.

public struct RegionRestartAlertInput: Equatable {
    public var title: String
    public var body: String
    /// AlertInfo extraParams, already flattened by the host.
    public var params: [String: String]
    public var currentRegionName: String?
    /// Object-sender alerts never drive evacuation.
    public var senderIsObject: Bool
    public init(title: String, body: String,
                params: [String: String] = [:],
                currentRegionName: String? = nil,
                senderIsObject: Bool = false) {
        self.title = title
        self.body = body
        self.params = params
        self.currentRegionName = currentRegionName
        self.senderIsObject = senderIsObject
    }
}

public enum RegionRestartClassification: Equatable {
    case restarting(regionName: String?, durationSeconds: Int?)
    case cancelled(regionName: String?)
    case none
}

public enum RegionRestartCountdownPolicy {
    /// Sane restart window: two hours. Anything beyond is
    /// treated as unknown, never overflowed into the past.
    public static let maxDurationSeconds = 7_200
    public static let tickIntervalSeconds: Double = 1
    /// VoiceOver: the badge is labelled, never an assertive
    /// live region re-announcing every tick.
    public static let announcesPerTick = false
    public static let usesTabularNumerals = true
    public static let minTouchTargetPt: Double = 48
    // Localization keys; the host owns the strings.
    public static let countdownLabelKey = "region_restart.countdown"
    public static let unknownCountdownKey = "region_restart.countdown_unknown"
    public static let teleportLandmarkKey = "region_restart.teleport_landmark"
    public static let teleportHomeKey = "region_restart.teleport_home"
    public static let stayKey = "region_restart.stay"
    public static let dismissKey = "region_restart.dismiss"
    public static let cancelledKey = "region_restart.cancelled"

    private static let cancelPhrases = [
        "restart cancelled", "restart canceled",
        "restart has been cancelled", "restart has been canceled",
        "cancelling the restart", "canceling the restart",
        "will not restart", "no longer restarting",
        "restart aborted",
    ]
    private static let explicitSecondKeys = [
        "restart_seconds", "restart_in_seconds",
        "seconds_until_restart", "restart_delay_seconds",
    ]
    private static let explicitMinuteKeys = [
        "restart_minutes", "restart_in_minutes",
        "minutes_until_restart", "restart_delay_minutes",
    ]
    /// Generic keys can misread unrelated AlertInfo, so they
    /// are consulted only after every explicit key misses.
    private static let genericSecondKeys = [
        "time", "remaining", "countdown",
    ]
    private static let regionNameKeys = [
        "region_name", "regionname", "region",
        "simulator_name", "sim_name",
    ]

    public static func classify(
        _ input: RegionRestartAlertInput
    ) -> RegionRestartClassification {
        if input.senderIsObject { return .none }
        let combined = (input.title + " " + input.body).lowercased()
        let region = regionName(input: input, combined: combined)
        // Cancellation is checked before restart.
        if cancelPhrases.contains(where: { combined.contains($0) }) {
            return .cancelled(regionName: region)
        }
        let namesRegion = combined.contains("region")
            || combined.contains("simulator")
            || combined.contains("rolling restart")
        let restartVerb = combined.contains("restart")
            || combined.contains("shut down")
            || combined.contains("shutdown")
        guard namesRegion && restartVerb else { return .none }
        return .restarting(
            regionName: region,
            durationSeconds: durationSeconds(input: input,
                                             combined: combined)
        )
    }

    /// Param name wins, then a name in the text, then the
    /// current region (never the reverse).
    static func regionName(input: RegionRestartAlertInput,
                           combined: String) -> String? {
        let lowered = Dictionary(
            input.params.map { ($0.key.lowercased(), $0.value) },
            uniquingKeysWith: { first, _ in first }
        )
        for key in regionNameKeys {
            if let value = lowered[key]?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return value
            }
        }
        for marker in ["region:", "simulator:"] {
            if let range = combined.range(of: marker) {
                let tail = combined[range.upperBound...]
                let stopWords: Set<String> = [
                    "will", "is", "restart", "restarting",
                    "shutting", "shutdown",
                ]
                var nameWords: [String] = []
                for word in tail.split(whereSeparator: {
                    $0.isWhitespace || $0 == "." || $0 == "("
                }) {
                    if stopWords.contains(String(word)) { break }
                    nameWords.append(String(word))
                }
                let name = nameWords.joined(separator: " ")
                if !name.isEmpty { return name }
            }
        }
        let current = input.currentRegionName?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (current?.isEmpty == false) ? current : nil
    }

    static func durationSeconds(input: RegionRestartAlertInput,
                                combined: String) -> Int? {
        let lowered = Dictionary(
            input.params.map { ($0.key.lowercased(), $0.value) },
            uniquingKeysWith: { first, _ in first }
        )
        for key in explicitSecondKeys {
            if let raw = lowered[key] {
                return validatedSeconds(raw, multiplier: 1)
            }
        }
        for key in explicitMinuteKeys {
            if let raw = lowered[key] {
                return validatedSeconds(raw, multiplier: 60)
            }
        }
        for key in genericSecondKeys {
            if let raw = lowered[key] {
                return validatedSeconds(raw, multiplier: 1)
            }
        }
        return textDurationSeconds(combined)
    }

    /// Reject negative/non-finite/out-of-window values as
    /// unknown; fractional values round up so the badge
    /// never understates the time left.
    static func validatedSeconds(_ raw: String,
                                 multiplier: Double) -> Int? {
        guard let value = Double(
                  raw.trimmingCharacters(in: .whitespaces)
              ),
              value.isFinite, value >= 0 else { return nil }
        let seconds = value * multiplier
        guard seconds.isFinite,
              seconds <= Double(maxDurationSeconds) else { return nil }
        return Int(seconds.rounded(.up))
    }

    /// Text fallback: H:MM:SS, M:SS, and h/m/s composites
    /// ("1h 5m", "5 minutes", "90 seconds").
    static func textDurationSeconds(_ combined: String) -> Int? {
        if combined.contains("-") {
            // A signed duration is malformed, not "now".
            let words = combined.split(separator: " ")
            if words.contains(where: {
                $0.hasPrefix("-") && $0.dropFirst().first?.isNumber == true
            }) { return nil }
        }
        for token in combined.split(whereSeparator: {
            !($0.isNumber || $0 == ":")
        }) where token.contains(":") {
            let parts = token.split(separator: ":")
            guard parts.count == 2 || parts.count == 3,
                  let values = Optional(parts.map { Int($0) }),
                  values.allSatisfy({ $0 != nil }) else { continue }
            let nums = values.compactMap { $0 }
            guard nums.dropFirst().allSatisfy({ $0 < 60 }) else { continue }
            let total = nums.count == 3
                ? nums[0] * 3600 + nums[1] * 60 + nums[2]
                : nums[0] * 60 + nums[1]
            return total <= maxDurationSeconds ? total : nil
        }
        let units: [(suffixes: [String], multiplier: Int)] = [
            (["hours", "hour", "hrs", "hr", "h"], 3600),
            (["minutes", "minute", "mins", "min", "m"], 60),
            (["seconds", "second", "secs", "sec", "s"], 1),
        ]
        var total = 0
        var found = false
        let words = combined.split(whereSeparator: {
            !($0.isNumber || $0.isLetter)
        }).map(String.init)
        var index = 0
        while index < words.count {
            let word = words[index]
            var matched = false
            for unit in units {
                for suffix in unit.suffixes {
                    if word.hasSuffix(suffix),
                       let number = Int(word.dropLast(suffix.count)) {
                        total += number * unit.multiplier
                        found = true
                        matched = true
                        break
                    }
                    if let number = Int(word), index + 1 < words.count,
                       words[index + 1] == suffix {
                        total += number * unit.multiplier
                        found = true
                        matched = true
                        index += 1
                        break
                    }
                }
                if matched { break }
            }
            index += 1
            if total > maxDurationSeconds { return nil }
        }
        return found ? total : nil
    }

    /// Ceil remaining seconds, nil when duration is unknown
    /// (no invented countdown), floored at zero.
    public static func remainingSeconds(
        restartAtMs: Int64?, nowMs: Int64
    ) -> Int? {
        guard let restartAtMs else { return nil }
        let delta = restartAtMs &- nowMs
        if delta <= 0 { return 0 }
        return Int((delta + 999) / 1000)
    }

    public static func countdownText(remainingSeconds: Int) -> String {
        let clamped = max(0, remainingSeconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let seconds = clamped % 60
        if hours > 0 {
            return "\(hours):\(padded(minutes)):\(padded(seconds))"
        }
        return "\(minutes):\(padded(seconds))"
    }

    private static func padded(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}

public struct RegionRestartState: Equatable {
    public var regionName: String?
    /// Nil when the alert carried no usable duration.
    public var restartAtMs: Int64?
    public var rawMessage: String
    public var notificationId: String
    public var modal: Bool
    public init(regionName: String?, restartAtMs: Int64?,
                rawMessage: String, notificationId: String,
                modal: Bool = false) {
        self.regionName = regionName
        self.restartAtMs = restartAtMs
        self.rawMessage = rawMessage
        self.notificationId = notificationId
        self.modal = modal
    }
}

public enum RegionRestartClearReason: Equatable {
    case cancelled
    case leftRegion
    case disconnected
    case superseded
}

public enum RegionRestartTransition: Equatable {
    case none
    case updated(RegionRestartState)
    case superseded(previousId: String, state: RegionRestartState)
    case cleared(notificationId: String,
                 reason: RegionRestartClearReason)
}

public enum RegionRestartStateMachine {
    public static func apply(
        current: RegionRestartState?,
        classification: RegionRestartClassification,
        notificationId: String,
        rawMessage: String,
        nowMs: Int64,
        modal: Bool = false
    ) -> RegionRestartTransition {
        switch classification {
        case .none:
            return .none
        case .cancelled(let region):
            guard let current else { return .none }
            // A cancellation naming another region must not
            // clear this region's countdown.
            if let region, let active = current.regionName,
               !sameRegion(region, active) {
                return .none
            }
            return .cleared(notificationId: current.notificationId,
                            reason: .cancelled)
        case .restarting(let region, let duration):
            let restartAt = duration.map { seconds -> Int64 in
                let (value, overflow) = nowMs.addingReportingOverflow(
                    Int64(seconds) * 1000
                )
                return overflow ? Int64.max : value
            }
            guard let current else {
                return .updated(RegionRestartState(
                    regionName: region, restartAtMs: restartAt,
                    rawMessage: rawMessage,
                    notificationId: notificationId, modal: modal
                ))
            }
            if let region, let active = current.regionName,
               !sameRegion(region, active) {
                return .superseded(
                    previousId: current.notificationId,
                    state: RegionRestartState(
                        regionName: region, restartAtMs: restartAt,
                        rawMessage: rawMessage,
                        notificationId: notificationId, modal: modal
                    )
                )
            }
            // Same region (or unnamed follow-up): update the
            // SAME notification in place, modal OR-ed.
            return .updated(RegionRestartState(
                regionName: region ?? current.regionName,
                restartAtMs: restartAt ?? current.restartAtMs,
                rawMessage: rawMessage,
                notificationId: current.notificationId,
                modal: current.modal || modal
            ))
        }
    }

    /// Handshake into a different region clears the state;
    /// re-handshake into the same region keeps it.
    public static func handshake(
        current: RegionRestartState?, regionName: String?
    ) -> RegionRestartTransition {
        handshake(current: current, regionName: regionName,
                  previousRegionName: nil,
                  newRegionId: nil, previousRegionId: nil)
    }

    /// Full handshake rule (mirror c743, Android
    /// 17b7da91): entering or re-handshaking with the
    /// restarting region itself is not leaving it, so a
    /// name matching the active restart (case-insensitive,
    /// both non-blank) suppresses the vs-previous check --
    /// the previous region may legitimately differ when
    /// the warning arrived before the handshake confirmed
    /// where we are. The vs-previous check still covers a
    /// blank/unnamed restart, where vs-restart cannot
    /// fire. A changed region id clears regardless (a
    /// same-named region with a new id is a new region
    /// instance). Blank names/ids never clear on their
    /// own: an unnamed handshake is no evidence of a move.
    public static func handshake(
        current: RegionRestartState?,
        regionName: String?,
        previousRegionName: String?,
        newRegionId: String?,
        previousRegionId: String?
    ) -> RegionRestartTransition {
        guard let current else { return .none }
        let newId = normalizedId(newRegionId)
        let previousId = normalizedId(previousRegionId)
        let regionIdChanged = newId != nil
            && previousId != nil && newId != previousId
        let matchesRestartRegion = isNonBlank(regionName)
            && isNonBlank(current.regionName)
            && sameRegion(regionName ?? "",
                          current.regionName ?? "")
        let regionNameChangedVsRestart = isNonBlank(regionName)
            && isNonBlank(current.regionName)
            && !matchesRestartRegion
        let regionNameChangedVsPrevious = !matchesRestartRegion
            && isNonBlank(regionName)
            && isNonBlank(previousRegionName)
            && !sameRegion(regionName ?? "",
                           previousRegionName ?? "")
        guard regionIdChanged || regionNameChangedVsRestart
            || regionNameChangedVsPrevious else {
            return .none
        }
        return .cleared(notificationId: current.notificationId,
                        reason: .leftRegion)
    }

    private static func isNonBlank(_ value: String?) -> Bool {
        !(value ?? "").trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty
    }

    private static func normalizedId(
        _ value: String?
    ) -> String? {
        let trimmed = (value ?? "").trimmingCharacters(
            in: .whitespacesAndNewlines
        ).lowercased()
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func disconnect(
        current: RegionRestartState?
    ) -> RegionRestartTransition {
        guard let current else { return .none }
        return .cleared(notificationId: current.notificationId,
                        reason: .disconnected)
    }

    static func sameRegion(_ lhs: String, _ rhs: String) -> Bool {
        lhs.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).lowercased()
            == rhs.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).lowercased()
    }
}

public struct RegionRestartLandmark: Equatable, Identifiable {
    public var itemId: String
    public var assetId: String?
    public var label: String
    public var isFavourite: Bool
    public var isLink: Bool
    public var id: String { itemId }
    public init(itemId: String, assetId: String?, label: String,
                isFavourite: Bool = false, isLink: Bool = false) {
        self.itemId = itemId
        self.assetId = assetId
        self.label = label
        self.isFavourite = isFavourite
        self.isLink = isLink
    }
}

public enum RegionRestartEvacuationPolicy {
    public static let nullAssetId =
        "00000000-0000-0000-0000-000000000000"

    /// Picker label for an evacuation landmark: the trimmed
    /// inventory name, or the host-localized fallback when
    /// the item is unnamed (Android 119df818 contract;
    /// never a blank row, never hardcoded English here).
    public static func displayLabel(
        name: String, fallbackName: String
    ) -> String {
        let trimmed = name.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return trimmed.isEmpty ? fallbackName : trimmed
    }

    /// Favourites first (stable), deduped by resolved asset
    /// then item, NULL asset skipped. When items share an
    /// asset the favourite, then non-link, label wins
    /// explicitly instead of first-seen winning by accident.
    public static func evacuationLandmarks(
        _ landmarks: [RegionRestartLandmark]
    ) -> [RegionRestartLandmark] {
        var chosen: [RegionRestartLandmark] = []
        var seenItems = Set<String>()
        for landmark in landmarks {
            guard let asset = landmark.assetId?.lowercased(),
                  !asset.isEmpty, asset != nullAssetId,
                  !seenItems.contains(landmark.itemId) else { continue }
            seenItems.insert(landmark.itemId)
            if let index = chosen.firstIndex(where: {
                $0.assetId?.lowercased() == asset
            }) {
                if isBetter(landmark, than: chosen[index]) {
                    chosen[index] = landmark
                }
            } else {
                chosen.append(landmark)
            }
        }
        return chosen.enumerated().sorted { lhs, rhs in
            if lhs.element.isFavourite != rhs.element.isFavourite {
                return lhs.element.isFavourite
            }
            return lhs.offset < rhs.offset
        }.map { $0.element }
    }

    private static func isBetter(
        _ candidate: RegionRestartLandmark,
        than existing: RegionRestartLandmark
    ) -> Bool {
        if candidate.isFavourite != existing.isFavourite {
            return candidate.isFavourite
        }
        return existing.isLink && !candidate.isLink
    }

    public enum Surface: Equatable {
        case sheet
        case notificationCard
    }

    public enum Action: Equatable {
        case teleportLandmark(itemId: String)
        case teleportHome
        case stay
        case dismiss
    }

    public struct ActionPlan: Equatable {
        public var enabled: Bool
        public var markRead: Bool
        public var dismissCard: Bool
        public init(enabled: Bool, markRead: Bool,
                    dismissCard: Bool) {
            self.enabled = enabled
            self.markRead = markRead
            self.dismissCard = dismissCard
        }
    }

    /// Strict notificationId binding (no stale-card
    /// fallback), teleports connected-gated, sheet
    /// teleport/stay mark read while the card remains for
    /// evacuation, card actions dismiss.
    public static func actionPlan(
        action: Action,
        state: RegionRestartState?,
        notificationId: String,
        connected: Bool,
        surface: Surface
    ) -> ActionPlan {
        let disabled = ActionPlan(enabled: false, markRead: false,
                                  dismissCard: false)
        guard let state, state.notificationId == notificationId
        else { return disabled }
        switch action {
        case .teleportLandmark, .teleportHome:
            guard connected else { return disabled }
            return ActionPlan(enabled: true, markRead: true,
                              dismissCard: surface == .notificationCard)
        case .stay:
            return ActionPlan(enabled: true, markRead: true,
                              dismissCard: surface == .notificationCard)
        case .dismiss:
            return ActionPlan(enabled: true, markRead: true,
                              dismissCard: true)
        }
    }
}

// MARK: - Unified system-dialog moment queue

/// One pending system moment, ordered by `priority`
/// (lower = higher urgency), mirroring Android
/// `SystemDialogMoment` 0-7 exactly. Payloads are stable ids
/// into the credited iOS surfaces above (bridge offers,
/// notification records, script dialogs, payment target), so
/// the queue never owns session state.
public enum SystemDialogMoment: Equatable, Identifiable {
    case cautionScriptPermission(id: String) // 0, bypasses DND/zen
    case regionRestartAlert(id: String) // 1, bypasses DND/zen
    case teleportOffer(id: String) // 2
    case paymentPrompt(id: String) // 3, bypasses DND/zen
    case inventoryOrSocialOffer(id: String) // 4
    case scriptPermission(id: String) // 5
    case simulatorAlert(id: String) // 6
    case scriptDialogPrompt(id: String) // 7

    public var priority: Int {
        switch self {
        case .cautionScriptPermission: return 0
        case .regionRestartAlert: return 1
        case .teleportOffer: return 2
        case .paymentPrompt: return 3
        case .inventoryOrSocialOffer: return 4
        case .scriptPermission: return 5
        case .simulatorAlert: return 6
        case .scriptDialogPrompt: return 7
        }
    }

    public var id: String {
        switch self {
        case .cautionScriptPermission(let id), .regionRestartAlert(let id),
             .teleportOffer(let id), .paymentPrompt(let id),
             .inventoryOrSocialOffer(let id), .scriptPermission(let id),
             .simulatorAlert(let id), .scriptDialogPrompt(let id):
            return "\(priority):\(id)"
        }
    }

    /// Caution permissions, region restarts, and the
    /// user-initiated payment prompt surface even under
    /// do-not-disturb / zen (Android queue-builder rule).
    public var bypassesDoNotDisturb: Bool { priority <= 1 || priority == 3 }
}

public struct ScriptPermissionMomentInput: Equatable {
    public var id: String
    public var requiresCaution: Bool
    public init(id: String, requiresCaution: Bool) {
        self.id = id
        self.requiresCaution = requiresCaution
    }
}

public struct OfferMomentInput: Equatable {
    public var id: String
    /// Teleport lure / teleport request (priority 2) vs
    /// inventory / friendship / group offer (priority 4).
    public var isTeleport: Bool
    public init(id: String, isTeleport: Bool) {
        self.id = id
        self.isTeleport = isTeleport
    }
}

public enum SystemDialogQueueBuilder {
    /// Deterministic queue, Android `buildQueue` semantics:
    /// caution permissions + unread restart alerts + payment
    /// always; everything else only when neither DND nor zen;
    /// stable sort by priority (insertion order kept within a
    /// priority). Only UNREAD simulator alerts enter at all.
    public static func buildQueue(
        scriptPermissions: [ScriptPermissionMomentInput],
        notifications: [NotificationRecord],
        offers: [OfferMomentInput],
        paymentTargetId: String?,
        dialogIds: [String],
        doNotDisturb: Bool,
        isZen: Bool = false
    ) -> [SystemDialogMoment] {
        var moments: [SystemDialogMoment] = []

        for prompt in scriptPermissions where prompt.requiresCaution {
            moments.append(.cautionScriptPermission(id: prompt.id))
        }

        let unreadAlerts = notifications.filter {
            $0.kind == .simulatorAlert && $0.status == .unread
        }
        let restartAlerts = unreadAlerts.filter {
            RegionRestartAlertDetector.isRegionRestartAlert($0)
        }
        let generalAlerts = unreadAlerts.filter {
            !RegionRestartAlertDetector.isRegionRestartAlert($0)
        }
        for record in restartAlerts {
            moments.append(.regionRestartAlert(id: record.id))
        }

        if let paymentTargetId {
            moments.append(.paymentPrompt(id: paymentTargetId))
        }

        if !doNotDisturb && !isZen {
            for offer in offers where offer.isTeleport {
                moments.append(.teleportOffer(id: offer.id))
            }
            for offer in offers where !offer.isTeleport {
                moments.append(.inventoryOrSocialOffer(id: offer.id))
            }
            for prompt in scriptPermissions where !prompt.requiresCaution {
                moments.append(.scriptPermission(id: prompt.id))
            }
            for record in generalAlerts {
                moments.append(.simulatorAlert(id: record.id))
            }
            for dialogId in dialogIds {
                moments.append(.scriptDialogPrompt(id: dialogId))
            }
        }

        return moments.sorted { $0.priority < $1.priority }
    }

    /// Queue badge text for the sheet host ("1 of N" host shows
    /// the head; badge counts the remainder), nil when alone.
    public static func queueBadgeText(queueCount: Int) -> String? {
        queueCount > 1 ? "+\(queueCount - 1)" : nil
    }
}

/// Sheet-host presentation rule (iOS translation of the Android
/// bottom-aligned overlay that must not shrink the Filament
/// viewport): present the queue head as a safe-area bottom
/// sheet over the single window; caution permissions keep the
/// existing full caution modal. AutoPilot status stays a
/// non-blocking floating chip, never a sheet.
public enum SystemDialogSheetPolicy {
    public static let minTouchTargetPt: Double = 48
    public static let sheetAccessibilityIdentifier = "system_dialog_sheet_host"
    public static let queueBadgeAccessibilityIdentifier = "system_dialog_queue_badge"
    public static let closeAccessibilityIdentifier = "system_dialog_close"
    public static let autoPilotChipAccessibilityIdentifier = "autopilot_status_banner"
    public static let autoPilotStopAccessibilityIdentifier = "autopilot_stop_button"
    public static let regionRestartTeleportHomeId = "region_restart_teleport_home"
    public static let regionRestartStayId = "region_restart_stay"
    public static let regionRestartDismissId = "region_restart_dismiss"

    public enum Presentation: Equatable {
        case none
        case cautionModal
        case bottomSheet
    }

    public static func presentation(head: SystemDialogMoment?) -> Presentation {
        guard let head else { return .none }
        if case .cautionScriptPermission = head { return .cautionModal }
        return .bottomSheet
    }
}

// MARK: - CSUB sub-view registry (Android ScreenSubViewRegistry)

public struct SubViewEntry: Equatable, Identifiable {
    public var id: String
    public var label: String
    public var shortLabel: String
    public var code: String
    public init(id: String, label: String, shortLabel: String? = nil, code: String = "") {
        self.id = id
        self.label = label
        self.shortLabel = shortLabel ?? label
        self.code = code
    }
}

/// Shared CSUB registry: one canonical screen-to-sub-view table
/// driving the segmented bar on every layout pack (and the
/// LCARS indented sub-segments), so packs cannot desync.
/// Selection is in-memory only and resets on logout/session
/// teardown, matching Android `subViews.reset()` call sites.
@Observable
public final class ScreenSubViewRegistry {
    public static let screenChat = "CHAT"
    public static let screenPeople = "PEOPLE"
    public static let screenRadar = "RADAR"
    public static let screenMap = "MAP"
    public static let screenWorld = "WORLD"
    public static let screenOutfits = "OUTFITS"
    public static let screenBuild = "BUILD"

    public static let csub: [(screen: String, entries: [SubViewEntry])] = [
        (screenChat, [
            SubViewEntry(id: "local", label: "Local", shortLabel: "LOC", code: "01"),
            SubViewEntry(id: "im", label: "Messages", shortLabel: "IM", code: "02"),
            SubViewEntry(id: "group", label: "Groups", shortLabel: "GRP", code: "03"),
        ]),
        (screenPeople, [
            SubViewEntry(id: "all", label: "All Friends", shortLabel: "ALL", code: "01"),
            SubViewEntry(id: "online", label: "Online", shortLabel: "ONL", code: "02"),
            SubViewEntry(id: "offline", label: "Offline", shortLabel: "OFF", code: "03"),
        ]),
        (screenRadar, [
            SubViewEntry(id: "nearby", label: "Nearby", shortLabel: "NBY", code: "01"),
            SubViewEntry(id: "friends", label: "Friends", shortLabel: "FRD", code: "02"),
        ]),
        (screenMap, [
            SubViewEntry(id: "region", label: "Region", shortLabel: "REG", code: "01"),
            SubViewEntry(id: "landmarks", label: "Landmarks", shortLabel: "LMK", code: "02"),
        ]),
        (screenWorld, [
            SubViewEntry(id: "cam", label: "Camera", shortLabel: "CAM", code: "01"),
            SubViewEntry(id: "gfx", label: "Graphics", shortLabel: "GFX", code: "02"),
        ]),
        (screenOutfits, [
            SubViewEntry(id: "outfits", label: "Outfits", shortLabel: "WORN", code: "01"),
            SubViewEntry(id: "shape", label: "Body Shape", shortLabel: "SHP", code: "02"),
        ]),
        (screenBuild, [
            SubViewEntry(id: "create", label: "Create", shortLabel: "NEW", code: "01"),
            SubViewEntry(id: "object", label: "Object", shortLabel: "OBJ", code: "02"),
            SubViewEntry(id: "permissions", label: "Perms", shortLabel: "PRM", code: "03"),
            SubViewEntry(id: "shape", label: "Shape", shortLabel: "SHP", code: "04"),
            SubViewEntry(id: "texture", label: "Texture", shortLabel: "TEX", code: "05"),
            SubViewEntry(id: "contents", label: "Contents", shortLabel: "CNT", code: "06"),
        ]),
    ]

    @ObservationIgnored private let definitions: [String: [SubViewEntry]]
    public private(set) var activeSubViews: [String: String]

    public init(definitions: [String: [SubViewEntry]]? = nil) {
        let defs = definitions
            ?? Dictionary(uniqueKeysWithValues: Self.csub.map { ($0.screen, $0.entries) })
        self.definitions = defs
        self.activeSubViews = Self.defaultSelections(defs)
    }

    public func entriesFor(_ screenKey: String) -> [SubViewEntry] {
        definitions[screenKey.uppercased()] ?? []
    }

    public func activeSubView(_ screenKey: String) -> String {
        let key = screenKey.uppercased()
        let entries = definitions[key] ?? []
        if let current = activeSubViews[key],
           entries.isEmpty || entries.contains(where: { $0.id == current }) {
            return current
        }
        return entries.first?.id ?? ""
    }

    /// Unknown ids for a known screen are rejected (selection
    /// unchanged); unknown screens accept the id, matching
    /// Android `select`.
    public func select(_ screenKey: String, _ subViewId: String) {
        let key = screenKey.uppercased()
        if let entries = definitions[key],
           !entries.contains(where: { $0.id == subViewId }) {
            return
        }
        if activeSubViews[key] != subViewId {
            activeSubViews[key] = subViewId
        }
    }

    public func reset() {
        activeSubViews = Self.defaultSelections(definitions)
    }

    private static func defaultSelections(
        _ definitions: [String: [SubViewEntry]]
    ) -> [String: String] {
        var result: [String: String] = [:]
        for (screen, entries) in definitions {
            if let first = entries.first { result[screen] = first.id }
        }
        return result
    }
}

// MARK: - Segmented sub-view bar (Android ThemedSegmentedSubViewBar)

/// iOS translation: a touch segmented bar, horizontally
/// scrollable when more than 3 entries (Android `scrollable`
/// default), 48pt minimum height, hidden on the LCARS pack
/// (which renders indented spine sub-segments instead).
/// Theming rides the iOS design-pack tokens at the call site;
/// this view takes plain colours so it stays pack-agnostic.
public struct ThemedSegmentedSubViewBar: View {
    @Environment(\.linkpointTheme) private var theme
    public var entries: [SubViewEntry]
    public var selectedId: String
    public var onSelect: (String) -> Void
    public var hideOnLcars: Bool = true
    public var isLcarsPack: Bool = false
    public var uppercaseHeaders: Bool = false
    public var badgeCount: (SubViewEntry) -> Int = { _ in 0 }

    public init(entries: [SubViewEntry], selectedId: String,
                onSelect: @escaping (String) -> Void,
                hideOnLcars: Bool = true, isLcarsPack: Bool = false,
                uppercaseHeaders: Bool = false,
                badgeCount: @escaping (SubViewEntry) -> Int = { _ in 0 }) {
        self.entries = entries
        self.selectedId = selectedId
        self.onSelect = onSelect
        self.hideOnLcars = hideOnLcars
        self.isLcarsPack = isLcarsPack
        self.uppercaseHeaders = uppercaseHeaders
        self.badgeCount = badgeCount
    }

    public var scrollable: Bool { entries.count > 3 }

    public var body: some View {
        if entries.isEmpty || (hideOnLcars && isLcarsPack) {
            EmptyView()
        } else if scrollable {
            ScrollView(.horizontal, showsIndicators: false) { barRow }
                .accessibilityIdentifier("themed_segmented_subview_bar")
        } else {
            barRow
                .accessibilityIdentifier("themed_segmented_subview_bar")
        }
    }

    private var barRow: some View {
        HStack(spacing: 4) {
            ForEach(entries) { entry in
                let selected = entry.id == selectedId
                Button {
                    onSelect(entry.id)
                } label: {
                    HStack(spacing: 6) {
                        Text(uppercaseHeaders ? entry.label.uppercased() : entry.label)
                            .linkpointFont(.subheadline)
                            .fontWeight(selected ? .bold : .medium)
                            .lineLimit(1)
                        if badgeCount(entry) > 0 {
                            Text("\(badgeCount(entry))")
                                .linkpointFont(.caption2)
                                .fontWeight(.bold)
                        }
                    }
                    .frame(minWidth: scrollable ? 64 : nil,
                           minHeight: SystemDialogSheetPolicy.minTouchTargetPt)
                    .frame(maxWidth: scrollable ? nil : .infinity)
                    .padding(.horizontal, 10)
                    .background(selected ? theme.scheme.primary.color.opacity(0.25)
                        : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("subview_tab_\(entry.id)")
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
        .padding(4)
    }
}

import Foundation

/// Mirror cycle 681: Android PR #1245 per-account L$ spend
/// guardrails (`LindenSpendGuardrails.kt`), iOS parameters.
/// Pure policy only — the touch payment sheet binds the
/// evaluation (warning banner / hard block) in a follow-up;
/// nothing here sends, blocks, or persists on its own.

/// Enforcement policy when a proposed L$ payment crosses a
/// configured spend limit.
enum SpendGuardrailMode: Equatable {
    /// Prominent warning; explicit confirmation before sending.
    case softWarning
    /// Sending is blocked until the limit is raised or relaxed.
    case hardBlock

    var wireName: String {
        switch self {
        case .softWarning: return "SOFT_WARNING"
        case .hardBlock: return "HARD_BLOCK"
        }
    }

    static func fromWireName(_ raw: String?) -> SpendGuardrailMode {
        let clean = raw?.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean?.caseInsensitiveCompare("HARD_BLOCK") == .orderedSame {
            return .hardBlock
        }
        return .softWarning
    }
}

/// Per-account L$ spend guardrail configuration. A limit of
/// `0` disables that guardrail; the duplicate window defaults
/// to 60 seconds and `0` disables duplicate detection.
struct LindenSpendGuardrailConfig: Equatable {
    static let defaultDuplicateWindowSeconds = 60
    static let maxDuplicateWindowSeconds = 3_600
    static let maxLindenLimit = 10_000_000

    var dailyCapLinden: Int = 0
    var singlePaymentThresholdLinden: Int = 0
    var mode: SpendGuardrailMode = .softWarning
    var duplicateWindowSeconds: Int = defaultDuplicateWindowSeconds

    func clamped() -> LindenSpendGuardrailConfig {
        LindenSpendGuardrailConfig(
            dailyCapLinden: min(max(dailyCapLinden, 0), Self.maxLindenLimit),
            singlePaymentThresholdLinden: min(max(singlePaymentThresholdLinden, 0), Self.maxLindenLimit),
            mode: mode,
            duplicateWindowSeconds: min(max(duplicateWindowSeconds, 0), Self.maxDuplicateWindowSeconds)
        )
    }

    /// Same JSON keys Android persists, so a config written by
    /// either shell reads identically in the other.
    func toJson() -> String {
        let safe = clamped()
        let object: [String: Any] = [
            "daily_cap_linden": safe.dailyCapLinden,
            "single_payment_threshold_linden": safe.singlePaymentThresholdLinden,
            "mode": safe.mode.wireName,
            "duplicate_window_seconds": safe.duplicateWindowSeconds,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    static func fromJson(_ raw: String?) -> LindenSpendGuardrailConfig {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return LindenSpendGuardrailConfig()
        }
        func intValue(_ key: String, fallback: Int) -> Int {
            (object[key] as? NSNumber)?.intValue ?? fallback
        }
        return LindenSpendGuardrailConfig(
            dailyCapLinden: intValue("daily_cap_linden", fallback: 0),
            singlePaymentThresholdLinden: intValue("single_payment_threshold_linden", fallback: 0),
            mode: SpendGuardrailMode.fromWireName(object["mode"] as? String),
            duplicateWindowSeconds: intValue("duplicate_window_seconds", fallback: defaultDuplicateWindowSeconds)
        ).clamped()
    }
}

/// Result of evaluating a proposed L$ payment against the
/// daily spend limits and recent outgoing receipts.
struct SpendGuardrailEvaluation {
    let todayOutflowLinden: Int
    let projectedDailyOutflowLinden: Int
    let dailyCapLinden: Int
    let singlePaymentThresholdLinden: Int
    let exceedsDailyCap: Bool
    let exceedsSinglePaymentThreshold: Bool
    let recentDuplicate: PaymentNotice?
    let mode: SpendGuardrailMode

    /// True when the configured mode forbids sending outright.
    var isHardBlocked: Bool {
        mode == .hardBlock && (exceedsDailyCap || exceedsSinglePaymentThreshold)
    }

    /// True when the user must explicitly acknowledge a spend
    /// limit or duplicate-payment warning before sending.
    var requiresExplicitConfirmation: Bool {
        !isHardBlocked && (exceedsDailyCap || exceedsSinglePaymentThreshold || recentDuplicate != nil)
    }

    var hasAnyAlert: Bool {
        isHardBlocked || requiresExplicitConfirmation
    }
}

/// Pure, deterministic evaluator for daily L$ spend totals,
/// limit guardrails, and duplicate alerts.
enum LindenSpendGuardrailEvaluator {
    /// Today's cumulative outgoing L$ spend in `timeZone`,
    /// excluding failed entries and non-outgoing notices.
    static func computeTodayOutflow(
        notices: [PaymentNotice],
        nowMs: Int64,
        timeZone: TimeZone = .current
    ) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: Double(nowMs) / 1_000))
        var total: Int64 = 0
        for notice in notices {
            guard notice.direction == .outgoing, notice.status != .failed else { continue }
            let date = Date(timeIntervalSince1970: Double(notice.timestampMs) / 1_000)
            if calendar.startOfDay(for: date) == today {
                total += Int64(max(notice.amount, 0))
            }
        }
        return Int(min(total, Int64(Int32.max)))
    }

    /// Most recent outgoing non-failed notice matching the
    /// target (by UUID when both sides have one, else by
    /// case-insensitive name) and amount within the window.
    static func findRecentDuplicate(
        notices: [PaymentNotice],
        targetId: UUID?,
        targetName: String,
        amount: Int,
        windowSeconds: Int,
        nowMs: Int64
    ) -> PaymentNotice? {
        guard windowSeconds > 0, amount > 0 else { return nil }
        let windowMs = Int64(windowSeconds) * 1_000
        let cleanName = targetName.trimmingCharacters(in: .whitespacesAndNewlines)
        var best: PaymentNotice?
        for notice in notices {
            guard notice.direction == .outgoing, notice.status != .failed,
                  notice.amount == amount else { continue }
            let ageMs = nowMs - notice.timestampMs
            guard ageMs >= 0, ageMs <= windowMs else { continue }
            let sameTarget: Bool
            if let targetId, let noticeTargetId = notice.targetId {
                sameTarget = noticeTargetId == targetId
            } else if !cleanName.isEmpty,
                      !notice.targetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                sameTarget = notice.targetName.trimmingCharacters(in: .whitespacesAndNewlines)
                    .caseInsensitiveCompare(cleanName) == .orderedSame
            } else {
                sameTarget = false
            }
            guard sameTarget else { continue }
            if best == nil || notice.timestampMs > best!.timestampMs {
                best = notice
            }
        }
        return best
    }

    static func evaluate(
        amount: Int,
        targetId: UUID?,
        targetName: String,
        ledger: [PaymentNotice],
        config: LindenSpendGuardrailConfig,
        checkDuplicate: Bool = true,
        nowMs: Int64,
        timeZone: TimeZone = .current
    ) -> SpendGuardrailEvaluation {
        let safeConfig = config.clamped()
        let safeAmount = max(amount, 0)
        let todayOutflow = computeTodayOutflow(notices: ledger, nowMs: nowMs, timeZone: timeZone)
        let projected = Int(min(Int64(todayOutflow) + Int64(safeAmount), Int64(Int32.max)))
        let exceedsDaily = safeConfig.dailyCapLinden > 0 && safeAmount > 0
            && projected > safeConfig.dailyCapLinden
        let exceedsSingle = safeConfig.singlePaymentThresholdLinden > 0
            && safeAmount >= safeConfig.singlePaymentThresholdLinden
        let duplicate = checkDuplicate ? findRecentDuplicate(
            notices: ledger, targetId: targetId, targetName: targetName,
            amount: safeAmount, windowSeconds: safeConfig.duplicateWindowSeconds, nowMs: nowMs
        ) : nil
        return SpendGuardrailEvaluation(
            todayOutflowLinden: todayOutflow,
            projectedDailyOutflowLinden: projected,
            dailyCapLinden: safeConfig.dailyCapLinden,
            singlePaymentThresholdLinden: safeConfig.singlePaymentThresholdLinden,
            exceedsDailyCap: exceedsDaily,
            exceedsSinglePaymentThreshold: exceedsSingle,
            recentDuplicate: duplicate,
            mode: safeConfig.mode
        )
    }
}

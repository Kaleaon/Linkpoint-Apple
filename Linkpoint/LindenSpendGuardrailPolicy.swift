import Foundation

/// Mirror cycles 681-682: Android PR #1245 per-account L$ spend
/// guardrails (`LindenSpendGuardrails.kt`), iOS parameters.
/// Cycle 681 landed the pure evaluator; cycle 682 adds the
/// touch-sheet gate (banner / acknowledgement / hard block)
/// and per-account persistence. Nothing here sends a payment:
/// the gate is UI-only and the sheet enforces it.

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

    private static func isBooleanNSNumber(_ number: NSNumber) -> Bool {
        #if canImport(ObjectiveC)
            return CFGetTypeID(number) == CFBooleanGetTypeID()
        #else
            return type(of: number) == type(of: NSNumber(value: true))
        #endif
    }

    static func fromJson(_ raw: String?) -> LindenSpendGuardrailConfig {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return LindenSpendGuardrailConfig()
        }
        func intValue(_ key: String, fallback: Int) -> Int {
            // A JSON boolean bridges to NSNumber (true reads as 1),
            // which would invent a 1 L$ cap / 1 s window; treat it
            // as absent. Out-of-range magnitudes saturate instead
            // of truncating through NSNumber.intValue, which could
            // wrap a huge persisted cap negative and clamp it to
            // 0 — silently disabling the guardrail. Saturation
            // keeps clamped() capping at the documented maxima.
            guard let number = object[key] as? NSNumber,
                  !Self.isBooleanNSNumber(number) else {
                return fallback
            }
            let value = number.doubleValue
            if value.isNaN { return fallback }
            if value >= Double(Int.max) { return Int.max }
            if value <= Double(Int.min) { return Int.min }
            return Int(value)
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
    let duplicateWindowSeconds: Int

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
            mode: safeConfig.mode,
            duplicateWindowSeconds: safeConfig.duplicateWindowSeconds
        )
    }
}

/// Mirror cycle 682: how the iOS touch payment sheet presents
/// one guardrail evaluation. Pure value — the sheet renders
/// `bannerMessages`, binds a 44 pt acknowledgement toggle when
/// `evaluation.requiresExplicitConfirmation`, and disables
/// Confirm while `canSend` is false. A rapid duplicate alone
/// never hard-blocks (even in hard-block mode, matching
/// Android): it only requires explicit acknowledgement.
struct SpendGuardrailSheetGate {
    let evaluation: SpendGuardrailEvaluation
    let acknowledged: Bool

    /// True only when sending may proceed: never while
    /// hard-blocked, and a soft warning / duplicate must be
    /// explicitly acknowledged first.
    var canSend: Bool {
        !evaluation.isHardBlocked
            && (!evaluation.requiresExplicitConfirmation || acknowledged)
    }

    /// One line per tripped guardrail, in daily-cap,
    /// single-threshold, duplicate order. Empty when clear.
    var bannerMessages: [String] {
        var messages: [String] = []
        if evaluation.exceedsDailyCap {
            messages.append(
                "Daily L$ cap exceeded: L$ \(evaluation.projectedDailyOutflowLinden) "
                    + "projected today against your L$ \(evaluation.dailyCapLinden) cap "
                    + "(L$ \(evaluation.todayOutflowLinden) already sent)."
            )
        }
        if evaluation.exceedsSinglePaymentThreshold {
            messages.append(
                "This payment meets your L$ "
                    + "\(evaluation.singlePaymentThresholdLinden) "
                    + "single-payment threshold."
            )
        }
        if let duplicate = evaluation.recentDuplicate {
            let name = duplicate.targetName
                .trimmingCharacters(in: .whitespacesAndNewlines)
            messages.append(
                "Possible duplicate: L$ \(duplicate.amount) to "
                    + "\(name.isEmpty ? "this recipient" : name) was already "
                    + "sent within the last "
                    + "\(evaluation.duplicateWindowSeconds) seconds."
            )
        }
        return messages
    }

    /// Instruction shown under the banner while hard-blocked,
    /// or nil when sending is not hard-blocked.
    var blockedMessage: String? {
        guard evaluation.isHardBlocked else { return nil }
        return "Sending is blocked by your L$ spend guardrails. "
            + "Lower the amount or relax the limit in Settings."
    }
}

/// Per-account persistence for the guardrail config, in the
/// shell's existing `AccountUserDefaults` format (one JSON
/// string per grid + avatar name, Android's JSON keys inside).
/// The settings UI that edits the config is queued; the sheet
/// already reads through here, so a stored config takes
/// effect immediately and the default (caps off, 60-second
/// duplicate window) applies until one is saved.
enum LindenSpendGuardrailStore {
    static let prefsDomain = "linden_spend_guardrails_v1"

    /// Trimmed account scope, or nil when either half is
    /// missing — an unscoped load is the default config and an
    /// unscoped save is a no-op, never a shared global config.
    static func accountScope(
        gridKey: String?,
        name: String?
    ) -> (gridKey: String, name: String)? {
        let grid = gridKey?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let account = name?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !grid.isEmpty, !account.isEmpty else { return nil }
        return (gridKey: grid, name: account)
    }

    static func load(
        gridKey: String?,
        name: String?,
        defaults: UserDefaults = .standard
    ) -> LindenSpendGuardrailConfig {
        guard let scope = accountScope(gridKey: gridKey, name: name) else {
            return LindenSpendGuardrailConfig()
        }
        return LindenSpendGuardrailConfig.fromJson(
            AccountUserDefaults.loadString(
                domain: prefsDomain,
                gridKey: scope.gridKey,
                name: scope.name,
                defaults: defaults
            )
        )
    }

    static func save(
        _ config: LindenSpendGuardrailConfig,
        gridKey: String?,
        name: String?,
        defaults: UserDefaults = .standard
    ) {
        guard let scope = accountScope(gridKey: gridKey, name: name) else {
            return
        }
        AccountUserDefaults.saveString(
            config.clamped().toJson(),
            domain: prefsDomain,
            gridKey: scope.gridKey,
            name: scope.name,
            defaults: defaults
        )
    }

    /// Remaining L$ allowance for today against `dailyCapLinden`,
    /// or `nil` when no daily cap is configured (`dailyCapLinden <= 0`).
    static func remainingDailyAllowance(
        dailyCapLinden: Int,
        todayOutflowLinden: Int
    ) -> Int? {
        guard dailyCapLinden > 0 else { return nil }
        return max(dailyCapLinden - max(todayOutflowLinden, 0), 0)
    }

    /// Parse a non-negative integer from a settings text field,
    /// treating empty or whitespace-only input as `0` (disabled).
    static func parseNonNegativeInt(
        _ raw: String,
        fallback: Int = 0
    ) -> Int {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return 0 }
        let digitsOnly = trimmed.replacingOccurrences(of: ",", with: "")
        guard let parsed = Int(digitsOnly) else { return max(fallback, 0) }
        return max(parsed, 0)
    }
}

/// One persisted outgoing non-failed L$ spend record stored per
/// account so daily cap enforcement and rapid-duplicate checks
/// remain accurate across app restarts, reconnects, and
/// `clearPaymentState()` calls.
struct LindenSpendLedgerEntry: Codable, Equatable, Identifiable {
    let id: Int64
    let timestampMs: Int64
    let amount: Int
    let targetId: UUID?
    let targetName: String
    let isResident: Bool

    init(
        id: Int64,
        timestampMs: Int64,
        amount: Int,
        targetId: UUID?,
        targetName: String,
        isResident: Bool = true
    ) {
        self.id = id
        self.timestampMs = timestampMs
        self.amount = amount
        self.targetId = targetId
        self.targetName = targetName
        self.isResident = isResident
    }

    /// Creates a ledger entry from an outgoing non-failed `PaymentNotice`,
    /// returning `nil` for incoming, system, failed, or non-positive notices.
    init?(notice: PaymentNotice) {
        guard notice.direction == .outgoing,
              notice.status != .failed,
              notice.amount > 0 else {
            return nil
        }
        self.id = notice.id
        self.timestampMs = notice.timestampMs
        self.amount = notice.amount
        self.targetId = notice.targetId
        self.targetName = notice.targetName
        self.isResident = notice.isResident
    }

    /// Projects this persisted ledger entry into an outgoing `PaymentNotice`
    /// consumable by `LindenSpendGuardrailEvaluator`.
    func toPaymentNotice() -> PaymentNotice {
        PaymentNotice(
            id: id,
            direction: .outgoing,
            status: id > 0 ? .confirmed : .sent,
            targetId: targetId,
            targetName: targetName,
            isResident: isResident,
            ownerName: nil,
            amount: amount,
            description: "",
            simulatorMessage: "",
            balanceAfter: nil,
            timestampMs: timestampMs
        )
    }
}

/// Per-account persisted outgoing L$ spend ledger backed by
/// `AccountUserDefaults` (`linkpoint.linden_spend_ledger_v1.<gridKey>:<name>`).
///
/// Entries older than two calendar days are pruned and the stored
/// array is capped at `maxEntries` to keep `UserDefaults` payloads
/// small and fast. Incoming simulator `transactionHistory` entries
/// reconcile 1-to-1 with local optimistic sends so no transaction is
/// double-counted toward the daily cap.
enum LindenSpendLedgerStore {
    static let prefsDomain = "linden_spend_ledger_v1"
    static let maxEntries = 200
    static let retentionCalendarDays = 2
    /// Maximum timestamp delta (2 minutes) when matching a simulator
    /// confirmed transaction to a local optimistic send (`id < 0`).
    static let reconciliationWindowMs: Int64 = 120_000

    /// Drops non-positive entries and entries older than two calendar
    /// days before `nowMs` in `timeZone`, sorts newest-first, and caps
    /// at `maxEntries`.
    static func prune(
        _ entries: [LindenSpendLedgerEntry],
        nowMs: Int64,
        timeZone: TimeZone = .current
    ) -> [LindenSpendLedgerEntry] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let nowDate = Date(timeIntervalSince1970: Double(nowMs) / 1_000)
        let startOfToday = calendar.startOfDay(for: nowDate)
        let cutoffDate = calendar.date(
            byAdding: .day,
            value: -retentionCalendarDays,
            to: startOfToday
        ) ?? startOfToday
        let cutoffMs = Int64(cutoffDate.timeIntervalSince1970 * 1_000)

        let filtered = entries.filter { entry in
            entry.amount > 0 && entry.timestampMs >= cutoffMs
        }
        let sorted = filtered.sorted { lhs, rhs in
            if lhs.timestampMs != rhs.timestampMs {
                return lhs.timestampMs > rhs.timestampMs
            }
            return lhs.id > rhs.id
        }
        if sorted.count > maxEntries {
            return Array(sorted.prefix(maxEntries))
        }
        return sorted
    }

    /// Records one outgoing ledger entry into `existing`, replacing an
    /// existing entry with the same positive simulator ID if present,
    /// then prunes and caps the result.
    static func record(
        _ entry: LindenSpendLedgerEntry,
        into existing: [LindenSpendLedgerEntry],
        nowMs: Int64,
        timeZone: TimeZone = .current
    ) -> [LindenSpendLedgerEntry] {
        guard entry.amount > 0 else {
            return prune(existing, nowMs: nowMs, timeZone: timeZone)
        }
        var updated = existing
        if entry.id > 0, let index = updated.firstIndex(where: { $0.id == entry.id }) {
            updated[index] = entry
        } else {
            updated.append(entry)
        }
        return prune(updated, nowMs: nowMs, timeZone: timeZone)
    }

    /// Reconciles incoming simulator transaction entries against
    /// `existing` persisted entries without double-counting local
    /// optimistic sends (`id < 0`).
    static func reconcile(
        existing: [LindenSpendLedgerEntry],
        incoming: [LindenSpendLedgerEntry],
        nowMs: Int64,
        timeZone: TimeZone = .current
    ) -> [LindenSpendLedgerEntry] {
        var merged = existing
        var matchedOptimisticIndices: Set<Int> = []

        for entry in incoming where entry.amount > 0 {
            if entry.id > 0,
               let existingIndex = merged.firstIndex(where: { $0.id == entry.id }) {
                merged[existingIndex] = entry
                continue
            }

            if entry.id > 0,
               let optimisticIndex = bestOptimisticMatchIndex(
                   for: entry,
                   in: merged,
                   excluding: matchedOptimisticIndices
               ) {
                matchedOptimisticIndices.insert(optimisticIndex)
                merged[optimisticIndex] = entry
                continue
            }

            if entry.id < 0,
               merged.contains(where: { $0.id == entry.id }) {
                continue
            }

            merged.append(entry)
        }

        return prune(merged, nowMs: nowMs, timeZone: timeZone)
    }

    static func load(
        gridKey: String?,
        name: String?,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1_000),
        timeZone: TimeZone = .current,
        defaults: UserDefaults = .standard
    ) -> [LindenSpendLedgerEntry] {
        guard let scope = LindenSpendGuardrailStore.accountScope(
            gridKey: gridKey,
            name: name
        ) else {
            return []
        }
        let stored = AccountUserDefaults.loadJSON(
            [LindenSpendLedgerEntry].self,
            domain: prefsDomain,
            gridKey: scope.gridKey,
            name: scope.name,
            defaultValue: [],
            defaults: defaults
        )
        return prune(stored, nowMs: nowMs, timeZone: timeZone)
    }

    static func save(
        _ entries: [LindenSpendLedgerEntry],
        gridKey: String?,
        name: String?,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1_000),
        timeZone: TimeZone = .current,
        defaults: UserDefaults = .standard
    ) {
        guard let scope = LindenSpendGuardrailStore.accountScope(
            gridKey: gridKey,
            name: name
        ) else {
            return
        }
        let pruned = prune(entries, nowMs: nowMs, timeZone: timeZone)
        AccountUserDefaults.saveJSON(
            pruned,
            domain: prefsDomain,
            gridKey: scope.gridKey,
            name: scope.name,
            defaults: defaults
        )
    }

    private static func bestOptimisticMatchIndex(
        for incoming: LindenSpendLedgerEntry,
        in entries: [LindenSpendLedgerEntry],
        excluding excludedIndices: Set<Int>
    ) -> Int? {
        var bestIndex: Int?
        var bestDelta: Int64 = .max

        for (index, candidate) in entries.enumerated() {
            guard !excludedIndices.contains(index),
                  candidate.id < 0,
                  candidate.amount == incoming.amount else {
                continue
            }
            let delta = abs(incoming.timestampMs - candidate.timestampMs)
            guard delta <= reconciliationWindowMs else { continue }
            guard targetsMatch(candidate, incoming) else { continue }
            if delta < bestDelta {
                bestDelta = delta
                bestIndex = index
            }
        }
        return bestIndex
    }

    private static func targetsMatch(
        _ lhs: LindenSpendLedgerEntry,
        _ rhs: LindenSpendLedgerEntry
    ) -> Bool {
        if let lhsId = lhs.targetId, let rhsId = rhs.targetId {
            return lhsId == rhsId
        }
        let lhsName = lhs.targetName.trimmingCharacters(in: .whitespacesAndNewlines)
        let rhsName = rhs.targetName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !lhsName.isEmpty, !rhsName.isEmpty {
            return lhsName.caseInsensitiveCompare(rhsName) == .orderedSame
        }
        // Fallback when one side is an object buy recorded without UUID/name
        // (e.g. `buyObject(localId:...)` before metadata resolved).
        return !lhs.isResident || !rhs.isResident
    }
}

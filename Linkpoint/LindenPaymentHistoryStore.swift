// Linkpoint for iOS — per-account persistent L$ payment history store,
// filtering/totals logic, and RFC 4180 CSV exporter.
//
// Persists incoming, outgoing, and system `PaymentNotice` records per account
// and grid via `AccountFileStore` under Application Support with a rolling
// retention window of 90 calendar days and 1,000 entries. Pure Foundation
// (plus `#if canImport(CoreTransferable) && canImport(UniformTypeIdentifiers)`
// for `ShareLink` CSV export) so both `LinkpointCore` (SwiftPM) and the Xcode
// app target compile cleanly.

import Foundation
#if canImport(CoreTransferable)
    import CoreTransferable
#endif
#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// Direction filter chips shown in `BalanceAndPaymentsView`.
enum PaymentHistoryDirectionFilter: String, CaseIterable, Identifiable, Equatable, Sendable {
    case all
    case incoming
    case outgoing
    case system

    var id: String { rawValue }

    func matches(_ direction: PaymentDirection) -> Bool {
        switch self {
        case .all:
            return true
        case .incoming:
            return direction == .incoming
        case .outgoing:
            return direction == .outgoing
        case .system:
            return direction == .system
        }
    }
}

/// Active filter criteria for `BalanceAndPaymentsView`.
struct PaymentHistoryFilter: Equatable, Sendable {
    var searchQuery: String = ""
    var direction: PaymentHistoryDirectionFilter = .all
    var failedOnly: Bool = false

    var isActive: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || direction != .all
            || failedOnly
    }
}

/// Summary totals computed from the currently visible filtered `PaymentNotice` list.
struct PaymentHistoryTotals: Equatable, Sendable {
    let receivedLinden: Int
    let paidLinden: Int

    var netLinden: Int {
        receivedLinden - paidLinden
    }
}

/// Pure filtering and total calculation logic for `BalanceAndPaymentsView`.
enum PaymentHistoryLogic {
    /// Filters `notices` by direction, failed-only status, and case-insensitive
    /// search text matching counterpart name, description, or simulator message.
    static func filter(
        _ notices: [PaymentNotice],
        using filter: PaymentHistoryFilter
    ) -> [PaymentNotice] {
        let trimmedQuery = filter.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return notices.filter { notice in
            guard filter.direction.matches(notice.direction) else {
                return false
            }
            if filter.failedOnly && notice.status != .failed {
                return false
            }
            if !trimmedQuery.isEmpty {
                let matchesTarget = notice.targetName.localizedCaseInsensitiveContains(trimmedQuery)
                let matchesDescription = notice.description.localizedCaseInsensitiveContains(trimmedQuery)
                let matchesMessage = notice.simulatorMessage.localizedCaseInsensitiveContains(trimmedQuery)
                guard matchesTarget || matchesDescription || matchesMessage else {
                    return false
                }
            }
            return true
        }
    }

    /// Computes Received, Paid, and Net L$ totals across `notices`.
    /// Failed transfers and system balance updates do not move L$ and are
    /// excluded from Received and Paid sums.
    static func totals(for notices: [PaymentNotice]) -> PaymentHistoryTotals {
        var received = 0
        var paid = 0
        for notice in notices where notice.status != .failed {
            let amount = abs(notice.amount)
            switch notice.direction {
            case .incoming:
                received += amount
            case .outgoing:
                paid += amount
            case .system:
                break
            }
        }
        return PaymentHistoryTotals(receivedLinden: received, paidLinden: paid)
    }

    /// Formats a signed Net L$ total for the summary strip.
    static func formatSignedNetLinden(_ net: Int) -> String {
        if net > 0 {
            return "+L$ \(net)"
        }
        if net < 0 {
            return "-L$ \(abs(net))"
        }
        return "L$ 0"
    }
}

/// RFC 4180 UTF-8 CSV exporter for filtered `PaymentNotice` rows with
/// spreadsheet formula-injection neutralization on user-supplied text columns.
enum PaymentHistoryCSVExporter {
    static let headerRow =
        "timestamp_iso8601,direction,status,counterpart,signed_amount_linden,balance_after_linden,description"

    static let defaultFileName = "linkpoint-linden-history.csv"

    /// Generates an RFC 4180 CSV document (CRLF line endings) for `notices`.
    static func exportCSV(notices: [PaymentNotice]) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)

        var lines: [String] = [headerRow]
        lines.reserveCapacity(notices.count + 1)

        for notice in notices {
            let date = Date(timeIntervalSince1970: TimeInterval(notice.timestampMs) / 1_000)
            let timestamp = formatter.string(from: date)
            let direction = notice.direction.rawValue
            let status = notice.status.rawValue
            let counterpart = escapeCSVField(neutralizeFormulaPrefix(notice.targetName))
            let signedAmount = signedAmountString(for: notice)
            let balanceAfter = notice.balanceAfter.map { "\($0)" } ?? ""
            let rawDetail = notice.description.isEmpty ? notice.simulatorMessage : notice.description
            let description = escapeCSVField(neutralizeFormulaPrefix(rawDetail))

            lines.append(
                [
                    timestamp,
                    direction,
                    status,
                    counterpart,
                    signedAmount,
                    balanceAfter,
                    description,
                ].joined(separator: ",")
            )
        }

        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// Neutralizes spreadsheet formula prefixes (`=`, `+`, `-`, `@`) on
    /// user-supplied text fields by prefixing a single quote (`'`), including
    /// when preceded by leading whitespace or tab/carriage-return control characters.
    static func neutralizeFormulaPrefix(_ value: String) -> String {
        guard let firstChar = value.first else {
            return value
        }
        if firstChar == "=" || firstChar == "+" || firstChar == "-" || firstChar == "@"
            || firstChar == "\t" || firstChar == "\r" {
            return "'\(value)"
        }
        let trimmedLeading = value.drop { $0.isWhitespace }
        if let firstNonWhitespace = trimmedLeading.first,
           firstNonWhitespace == "=" || firstNonWhitespace == "+"
           || firstNonWhitespace == "-" || firstNonWhitespace == "@" {
            return "'\(value)"
        }
        return value
    }

    /// Escapes a single CSV field per RFC 4180.
    static func escapeCSVField(_ value: String) -> String {
        let needsQuotes = value.contains(",")
            || value.contains("\"")
            || value.contains("\n")
            || value.contains("\r")
        guard needsQuotes else {
            return value
        }
        let doubledQuotes = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(doubledQuotes)\""
    }

    private static func signedAmountString(for notice: PaymentNotice) -> String {
        switch notice.direction {
        case .incoming:
            return "\(abs(notice.amount))"
        case .outgoing:
            return "\(-abs(notice.amount))"
        case .system:
            return "\(notice.amount)"
        }
    }
}

#if canImport(CoreTransferable) && canImport(UniformTypeIdentifiers)
    /// Lazy `Transferable` wrapper for sharing filtered L$ transaction history
    /// as an RFC 4180 UTF-8 `.csv` file via SwiftUI `ShareLink`.
    struct PaymentHistoryCSVTransferable: Transferable, Sendable, Equatable {
        let notices: [PaymentNotice]

        func csvText() -> String {
            PaymentHistoryCSVExporter.exportCSV(notices: notices)
        }

        static var transferRepresentation: some TransferRepresentation {
            DataRepresentation(exportedContentType: .commaSeparatedText) { item in
                Data(item.csvText().utf8)
            }
        }
    }
#endif

/// Per-account persistent L$ payment history store backed by `AccountFileStore`
/// under `Application Support/linkpoint/payment-history/<grid>_<name>/`.
///
/// Retains incoming, outgoing, and system `PaymentNotice` records for up to
/// 90 calendar days and 1,000 entries, and reconciles simulator confirmations
/// against local optimistic sends (`id < 0`) in place without duplicate rows.
enum LindenPaymentHistoryStore: AccountSingleFileStore {
    static let category = "payment-history"
    static let fileName = "linden-payment-history-v1.json"
    static let maxEntries = 1_000
    static let retentionCalendarDays = 90
    /// Maximum timestamp delta (2 minutes) when matching a confirmed simulator
    /// outgoing record (`id > 0`) to a local optimistic send (`id < 0`).
    static let reconciliationWindowMs: Int64 = 120_000

    static var defaultFileStore: AccountFileStore {
        AccountFileStore(category: category, sanitizationPolicy: sanitizationPolicy)
    }

    /// Normalizes account scope tokens; returns `nil` if either grid key or
    /// avatar name is missing/blank so history never falls back to a shared bucket.
    static func accountScope(
        gridKey: String?,
        name: String?
    ) -> (gridKey: String, name: String)? {
        guard let rawGrid = gridKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              let rawName = name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawGrid.isEmpty,
              !rawName.isEmpty else {
            return nil
        }
        return (gridKey: rawGrid, name: rawName)
    }

    /// Sorts notices newest-first (`timestampMs` desc, `id` desc) and caps at `maxEntries`.
    static func sortAndCap(_ notices: [PaymentNotice]) -> [PaymentNotice] {
        let sorted = notices.sorted { lhs, rhs in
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

    /// Drops notices older than `retentionCalendarDays` calendar days before
    /// `nowMs` in `timeZone`, sorts newest-first, and caps at `maxEntries`.
    static func prune(
        _ notices: [PaymentNotice],
        nowMs: Int64,
        timeZone: TimeZone = .current
    ) -> [PaymentNotice] {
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

        let retained = notices.filter { $0.timestampMs >= cutoffMs }
        return sortAndCap(retained)
    }

    /// Inserts or updates a single notice in `existing`, sorts newest-first,
    /// and caps at `maxEntries`.
    static func record(
        _ notice: PaymentNotice,
        into existing: [PaymentNotice]
    ) -> [PaymentNotice] {
        var updated = existing
        if let index = updated.firstIndex(where: { $0.id == notice.id }) {
            updated[index] = mergeNotice(existing: updated[index], incoming: notice)
        } else {
            updated.append(notice)
        }
        return sortAndCap(updated)
    }

    /// Inserts or updates a single notice and applies rolling 90-day / 1,000-entry pruning.
    static func record(
        _ notice: PaymentNotice,
        into existing: [PaymentNotice],
        nowMs: Int64,
        timeZone: TimeZone = .current
    ) -> [PaymentNotice] {
        prune(record(notice, into: existing), nowMs: nowMs, timeZone: timeZone)
    }

    /// Reconciles incoming simulator `PaymentNotice` records into `existing`
    /// without duplicating local optimistic sends (`id < 0`) or losing
    /// `balanceAfter` and owner/description metadata.
    static func reconcile(
        existing: [PaymentNotice],
        incoming: [PaymentNotice]
    ) -> [PaymentNotice] {
        var merged = existing
        var matchedOptimisticIndices: Set<Int> = []

        for notice in incoming {
            if notice.id > 0,
               let existingIndex = merged.firstIndex(where: { $0.id == notice.id }) {
                merged[existingIndex] = mergeNotice(existing: merged[existingIndex], incoming: notice)
                continue
            }

            if notice.id > 0,
               notice.direction == .outgoing,
               let optimisticIndex = bestOptimisticMatchIndex(
                   for: notice,
                   in: merged,
                   excluding: matchedOptimisticIndices
               ) {
                matchedOptimisticIndices.insert(optimisticIndex)
                merged[optimisticIndex] = mergeNotice(existing: merged[optimisticIndex], incoming: notice)
                continue
            }

            if notice.id < 0,
               let existingIndex = merged.firstIndex(where: { $0.id == notice.id }) {
                merged[existingIndex] = mergeNotice(existing: merged[existingIndex], incoming: notice)
                continue
            }

            merged.append(notice)
        }

        return sortAndCap(merged)
    }

    /// Reconciles incoming simulator `PaymentNotice` records into `existing`
    /// and applies rolling 90-day / 1,000-entry pruning.
    static func reconcile(
        existing: [PaymentNotice],
        incoming: [PaymentNotice],
        nowMs: Int64,
        timeZone: TimeZone = .current
    ) -> [PaymentNotice] {
        prune(reconcile(existing: existing, incoming: incoming), nowMs: nowMs, timeZone: timeZone)
    }

    /// Loads and prunes persisted payment history for the specified account and grid.
    static func load(
        gridKey: String?,
        name: String?,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1_000),
        timeZone: TimeZone = .current,
        fileStore: AccountFileStore = defaultFileStore
    ) -> [PaymentNotice] {
        guard let scope = accountScope(gridKey: gridKey, name: name),
              let data = fileStore.loadData(
                  fileName: fileName,
                  gridKey: scope.gridKey,
                  name: scope.name
              ) else {
            return []
        }
        guard let decoded = try? JSONDecoder().decode([PaymentNotice].self, from: data) else {
            return []
        }
        return prune(decoded, nowMs: nowMs, timeZone: timeZone)
    }

    /// Prunes and atomically saves payment history for the specified account and grid.
    @discardableResult
    static func save(
        _ notices: [PaymentNotice],
        gridKey: String?,
        name: String?,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1_000),
        timeZone: TimeZone = .current,
        fileStore: AccountFileStore = defaultFileStore
    ) -> Bool {
        guard let scope = accountScope(gridKey: gridKey, name: name) else {
            return false
        }
        let pruned = prune(notices, nowMs: nowMs, timeZone: timeZone)
        guard let data = try? JSONEncoder().encode(pruned) else {
            return false
        }
        return fileStore.saveData(
            data,
            fileName: fileName,
            gridKey: scope.gridKey,
            name: scope.name
        )
    }

    private static func mergeNotice(
        existing: PaymentNotice,
        incoming: PaymentNotice
    ) -> PaymentNotice {
        let resolvedTargetName = incoming.targetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? existing.targetName
            : incoming.targetName
        let resolvedDescription = incoming.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? existing.description
            : incoming.description
        let resolvedSimulatorMessage = incoming.simulatorMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? existing.simulatorMessage
            : incoming.simulatorMessage
        let resolvedOwnerName = incoming.ownerName ?? existing.ownerName
        let resolvedBalanceAfter = incoming.balanceAfter ?? existing.balanceAfter
        let resolvedTargetId = incoming.targetId ?? existing.targetId

        return PaymentNotice(
            id: incoming.id,
            direction: incoming.direction,
            status: incoming.status,
            targetId: resolvedTargetId,
            targetName: resolvedTargetName,
            isResident: incoming.isResident,
            ownerName: resolvedOwnerName,
            amount: incoming.amount,
            description: resolvedDescription,
            simulatorMessage: resolvedSimulatorMessage,
            balanceAfter: resolvedBalanceAfter,
            timestampMs: incoming.timestampMs
        )
    }

    private static func bestOptimisticMatchIndex(
        for incoming: PaymentNotice,
        in notices: [PaymentNotice],
        excluding excludedIndices: Set<Int>
    ) -> Int? {
        var bestIndex: Int?
        var bestDelta: Int64 = .max

        for (index, candidate) in notices.enumerated() {
            guard !excludedIndices.contains(index),
                  candidate.id < 0,
                  candidate.direction == .outgoing,
                  abs(candidate.amount) == abs(incoming.amount) else {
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
        _ lhs: PaymentNotice,
        _ rhs: PaymentNotice
    ) -> Bool {
        if let lhsId = lhs.targetId, let rhsId = rhs.targetId {
            return lhsId == rhsId
        }
        let lhsName = lhs.targetName.trimmingCharacters(in: .whitespacesAndNewlines)
        let rhsName = rhs.targetName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !lhsName.isEmpty, !rhsName.isEmpty {
            return lhsName.caseInsensitiveCompare(rhsName) == .orderedSame
        }
        return !lhs.isResident || !rhs.isResident
    }
}

// EventReminderStore.swift — Pure-Swift persistent model and store for
// scheduled Second Life / OpenSim event teleport reminders, dual SLurl
// generation, UTC/SLT time formatting, countdown labels, snooze math, and
// automatic expiry pruning (parity with Linkpoint-Android PR #1098).
//
// Compiled in both `LinkpointCore` (`swift test`) and `Linkpoint.app`.

import Foundation
import Observation

/// Saturating millisecond arithmetic for persisted/server-supplied
/// reminder fields: synthesized `Codable` decoding bypasses the
/// clamping initializer, so extreme stored values must saturate
/// instead of trapping in `pruneExpired()` at store init.
private func saturatingAddMs(_ lhs: Int64, _ rhs: Int64) -> Int64 {
    let result = lhs.addingReportingOverflow(rhs)
    guard result.overflow else { return result.partialValue }
    return rhs >= 0 ? Int64.max : Int64.min
}

private func saturatingSubtractMs(_ lhs: Int64, _ rhs: Int64) -> Int64 {
    let result = lhs.subtractingReportingOverflow(rhs)
    guard result.overflow else { return result.partialValue }
    return rhs >= 0 ? Int64.min : Int64.max
}

private func saturatingMinutesToMs(_ minutes: Int) -> Int64 {
    let result = Int64(minutes).multipliedReportingOverflow(by: 60_000)
    guard result.overflow else { return result.partialValue }
    return minutes >= 0 ? Int64.max : Int64.min
}

/// Rounds a server-supplied coordinate into `0...upper` before the
/// `Int` conversion, which traps on NaN/infinity/out-of-range.
private func clampedRoundedCoordinate(_ value: Double, upper: Double) -> Int {
    guard !value.isNaN else { return 0 }
    return Int(min(max(value.rounded(), 0), upper))
}

/// Supported lead times before an event starts.
public enum EventReminderLeadTime: Int, CaseIterable, Codable, Sendable, Identifiable {
    case fifteenMinutes = 15
    case thirtyMinutes = 30
    case oneHour = 60

    public var id: Int { rawValue }

    public var minutes: Int { rawValue }

    public var seconds: TimeInterval { TimeInterval(rawValue * 60) }

    public var milliseconds: Int64 { Int64(rawValue) * 60_000 }

    public var labelKey: L10nKey {
        switch self {
        case .fifteenMinutes:
            return L10n.Shell.Calendar.leadTime15Min
        case .thirtyMinutes:
            return L10n.Shell.Calendar.leadTime30Min
        case .oneHour:
            return L10n.Shell.Calendar.leadTime1Hour
        }
    }

    /// Maps an arbitrary reminder lead time in minutes to the closest supported
    /// lead-time option.
    public static func closest(to minutes: Int?) -> EventReminderLeadTime {
        guard let minutes else { return .fifteenMinutes }
        if minutes >= 45 { return .oneHour }
        if minutes >= 23 { return .thirtyMinutes }
        return .fifteenMinutes
    }

    /// Maps an optional reminder lead time in minutes to the closest supported
    /// lead-time option, returning `nil` when the user selected None.
    public static func matching(minutes: Int?) -> EventReminderLeadTime? {
        guard let minutes else { return nil }
        return closest(to: minutes)
    }
}

/// Origin surface that created a scheduled event reminder.
public enum EventReminderSource: String, Codable, Equatable, Sendable {
    case directoryEvent
    case groupNotice
    case manual
}

/// Pure-Swift dual SLurl generator and coordinate parser for calendar events
/// and teleport reminders.
public enum EventSlurlBuilder {
    public static let defaultX = 128
    public static let defaultY = 128
    public static let defaultZ = 30

    private static let pathSegmentAllowed: CharacterSet = {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return allowed
    }()

    /// Clamps X/Y coordinates to valid Second Life region bounds (`0...255`).
    public static func clampXY(_ value: Int) -> Int {
        min(max(value, SlurlParser.minXY), SlurlParser.maxXY)
    }

    /// Clamps Z altitude to valid Second Life region bounds (`0...4095`).
    public static func clampZ(_ value: Int) -> Int {
        min(max(value, SlurlParser.minZ), SlurlParser.maxZ)
    }

    /// Percent-encodes a region name for use in a SLurl path segment.
    public static func encodeRegionPathSegment(_ region: String) -> String? {
        let trimmed = region.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed) ?? trimmed
    }

    /// Generates a clickable HTTPS maps SLurl:
    /// `https://maps.secondlife.com/secondlife/<region>/<x>/<y>/<z>`
    public static func httpsMapSlurl(region: String, x: Int, y: Int, z: Int) -> String? {
        guard let encoded = encodeRegionPathSegment(region) else { return nil }
        return "https://maps.secondlife.com/secondlife/\(encoded)/\(clampXY(x))/\(clampXY(y))/\(clampZ(z))"
    }

    /// Generates a native viewer scheme SLurl:
    /// `secondlife://<region>/<x>/<y>/<z>`
    public static func schemeSlurl(region: String, x: Int, y: Int, z: Int) -> String? {
        guard let encoded = encodeRegionPathSegment(region) else { return nil }
        return "secondlife://\(encoded)/\(clampXY(x))/\(clampXY(y))/\(clampZ(z))"
    }

    /// Returns both HTTPS and `secondlife://` SLurls when `region` is non-empty.
    public static func dualSlurlPair(
        region: String,
        x: Int,
        y: Int,
        z: Int
    ) -> (httpsUrl: String, schemeUrl: String)? {
        guard let httpsUrl = httpsMapSlurl(region: region, x: x, y: y, z: z),
              let schemeUrl = schemeSlurl(region: region, x: x, y: y, z: z) else {
            return nil
        }
        return (httpsUrl: httpsUrl, schemeUrl: schemeUrl)
    }

    /// Extracts `(region, x, y, z)` from a SLurl or `Region/x/y/z` string.
    public static func parseRegionAndCoordinates(
        from location: String
    ) -> (region: String, x: Int, y: Int, z: Int)? {
        let trimmed = location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let parsed = SlurlParser.parseUrl(trimmed) ?? SlurlParser.parse(trimmed) {
            return (
                region: parsed.region,
                x: clampXY(parsed.x),
                y: clampXY(parsed.y),
                z: clampZ(parsed.z)
            )
        }
        return nil
    }
}

/// Persistent scheduled teleport reminder for an upcoming Second Life / OpenSim event.
public struct ScheduledEventReminder: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var title: String
    public var eventDescription: String
    public var regionName: String
    public var x: Int
    public var y: Int
    public var z: Int
    public var startTimeUtcMs: Int64
    public var durationMinutes: Int
    public var leadTimeMinutes: Int
    public var fireTimeUtcMs: Int64
    public var snoozeCount: Int
    public var source: EventReminderSource

    public init(
        id: String,
        title: String,
        eventDescription: String = "",
        regionName: String = "",
        x: Int = EventSlurlBuilder.defaultX,
        y: Int = EventSlurlBuilder.defaultY,
        z: Int = EventSlurlBuilder.defaultZ,
        startTimeUtcMs: Int64,
        durationMinutes: Int = 60,
        leadTimeMinutes: Int = EventReminderLeadTime.fifteenMinutes.rawValue,
        fireTimeUtcMs: Int64? = nil,
        snoozeCount: Int = 0,
        source: EventReminderSource = .manual
    ) {
        let clampedDuration = max(durationMinutes, 15)
        let clampedLead = max(leadTimeMinutes, 0)
        self.id = id
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.eventDescription = eventDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        self.regionName = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.x = EventSlurlBuilder.clampXY(x)
        self.y = EventSlurlBuilder.clampXY(y)
        self.z = EventSlurlBuilder.clampZ(z)
        self.startTimeUtcMs = startTimeUtcMs
        self.durationMinutes = clampedDuration
        self.leadTimeMinutes = clampedLead
        self.fireTimeUtcMs = fireTimeUtcMs ?? saturatingSubtractMs(
            startTimeUtcMs, saturatingMinutesToMs(clampedLead)
        )
        self.snoozeCount = max(snoozeCount, 0)
        self.source = source
    }

    public var effectiveTitle: String {
        title.isEmpty ? "Second Life Event" : title
    }

    public var startDate: Date {
        Date(timeIntervalSince1970: TimeInterval(startTimeUtcMs) / 1_000.0)
    }

    public var endTimeUtcMs: Int64 {
        saturatingAddMs(
            startTimeUtcMs, saturatingMinutesToMs(max(durationMinutes, 15))
        )
    }

    public var endDate: Date {
        Date(timeIntervalSince1970: TimeInterval(endTimeUtcMs) / 1_000.0)
    }

    public var fireDate: Date {
        Date(timeIntervalSince1970: TimeInterval(fireTimeUtcMs) / 1_000.0)
    }

    public var httpsSlurl: String? {
        EventSlurlBuilder.httpsMapSlurl(region: regionName, x: x, y: y, z: z)
    }

    public var schemeSlurl: String? {
        EventSlurlBuilder.schemeSlurl(region: regionName, x: x, y: y, z: z)
    }

    public var preferredTeleportSlurl: String? {
        schemeSlurl ?? httpsSlurl
    }

    public var formattedCoordinates: String {
        guard !regionName.isEmpty else { return "" }
        return "\(regionName) (\(x), \(y), \(z))"
    }

    /// Returns `true` once the event has ended at or before `now`.
    public func isExpired(now: Date = Date()) -> Bool {
        let nowMs = Int64((now.timeIntervalSince1970 * 1_000.0).rounded())
        return endTimeUtcMs <= nowMs
    }

    /// Returns a copy rescheduled `byMinutes` from `now` with `snoozeCount` incremented.
    public func snoozed(byMinutes: Int = 10, now: Date = Date()) -> ScheduledEventReminder {
        let clampedMinutes = max(byMinutes, 1)
        let nowMs = Int64((now.timeIntervalSince1970 * 1_000.0).rounded())
        var copy = self
        copy.fireTimeUtcMs = saturatingAddMs(
            nowMs, saturatingMinutesToMs(clampedMinutes)
        )
        copy.snoozeCount = snoozeCount == Int.max ? Int.max : snoozeCount + 1
        return copy
    }

    /// Formats a human-readable countdown label relative to `now`.
    public func countdownLabel(now: Date = Date(), locale: Locale = .current) -> String {
        let nowMs = Int64((now.timeIntervalSince1970 * 1_000.0).rounded())
        if endTimeUtcMs <= nowMs {
            return L10n.Shell.Calendar.countdownEnded.localized(in: locale)
        }
        let deltaSec = saturatingSubtractMs(startTimeUtcMs, nowMs) / 1_000
        if deltaSec < 0 {
            return L10n.Shell.Calendar.countdownInProgress.localized(in: locale)
        }
        if deltaSec < 60 {
            return L10n.Shell.Calendar.countdownStartingNow.localized(in: locale)
        }
        let totalMinutes = Int((deltaSec + 59) / 60)
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        if days > 0 {
            return hours > 0 ? "In \(days)d \(hours)h" : "In \(days)d"
        }
        if hours > 0 {
            return minutes > 0 ? "In \(hours)h \(minutes)m" : "In \(hours)h"
        }
        return "In \(minutes)m"
    }

    /// Formats the event start time in the device's local timezone.
    public func formattedLocalStart(
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: startDate)
    }

    /// Formats the event start time in Second Life Time (`America/Los_Angeles`).
    public func formattedSltStart(locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = GroupIcs.sltTimeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return "\(formatter.string(from: startDate)) SLT"
    }

    /// Builds calendar event notes containing the event description and both
    /// HTTPS and `secondlife://` SLurls when a region is present.
    public func calendarNotesWithDualSlurls() -> String {
        var blocks: [String] = []
        if !eventDescription.isEmpty {
            blocks.append(eventDescription)
        }
        if let pair = EventSlurlBuilder.dualSlurlPair(region: regionName, x: x, y: y, z: z) {
            blocks.append("Teleport (Web): \(pair.httpsUrl)\nTeleport (SLurl): \(pair.schemeUrl)")
        }
        return blocks.joined(separator: "\n\n")
    }

    // MARK: - Deterministic Identifiers & Factories

    public static func directoryEventId(for eventId: UInt32) -> String {
        "event_\(eventId)"
    }

    public static func groupNoticeId(for noticeId: UUID) -> String {
        "notice_\(noticeId.uuidString.lowercased())"
    }

    public static func manualEventId(for uid: String) -> String {
        "manual_\(uid)"
    }

    /// Resolves the UTC start date for a `GridSearchEventResult`, preferring
    /// exact `dateUtc` when present and falling back to `GroupIcs` parsing.
    public static func resolvedStartDate(
        for event: GridSearchEventResult,
        now: Date = Date()
    ) -> Date {
        if event.dateUtc > 0 {
            return Date(timeIntervalSince1970: TimeInterval(event.dateUtc))
        }
        if !event.dateText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return GroupIcs.parseNoticeStartInstant(
                event.dateText,
                now: now,
                zone: GroupIcs.sltTimeZone
            )
        }
        return CalendarEventDraft.nextUpcomingHour(from: now)
    }

    public static func fromDirectoryEvent(
        _ event: GridSearchEventResult,
        leadTime: EventReminderLeadTime = .fifteenMinutes,
        now: Date = Date()
    ) -> ScheduledEventReminder {
        let start = resolvedStartDate(for: event, now: now)
        let startMs = Int64((start.timeIntervalSince1970 * 1_000.0).rounded())
        let nowMs = Int64((now.timeIntervalSince1970 * 1_000.0).rounded())
        let coords = event.directoryCoords
        let localX = coords.hasPosition
            ? clampedRoundedCoordinate(Double(coords.localX), upper: 255)
            : SlurlParser.defaultX
        let localY = coords.hasPosition
            ? clampedRoundedCoordinate(Double(coords.localY), upper: 255)
            : SlurlParser.defaultY
        let localZ = coords.hasPosition
            ? clampedRoundedCoordinate(Double(coords.localZ), upper: 4095)
            : SlurlParser.defaultZ
        let fireMs = EventReminderStore.computeFireTimeUtcMs(
            startTimeUtcMs: startMs,
            leadTimeMinutes: leadTime.minutes,
            nowUtcMs: nowMs
        )
        return ScheduledEventReminder(
            id: directoryEventId(for: event.id),
            title: event.name,
            eventDescription: event.description,
            regionName: event.simName,
            x: localX,
            y: localY,
            z: localZ,
            startTimeUtcMs: startMs,
            durationMinutes: max(event.durationMinutes, 15),
            leadTimeMinutes: leadTime.minutes,
            fireTimeUtcMs: fireMs,
            source: .directoryEvent
        )
    }

    static func fromGroupNotice(
        _ notice: GroupNoticeRow,
        leadTime: EventReminderLeadTime = .fifteenMinutes,
        now: Date = Date()
    ) -> ScheduledEventReminder {
        let icsEvent = GroupIcs.event(for: notice, now: now)
        let startMs = Int64((icsEvent.start.timeIntervalSince1970 * 1_000.0).rounded())
        let nowMs = Int64((now.timeIntervalSince1970 * 1_000.0).rounded())
        let rawDurationMinutes = icsEvent.end.timeIntervalSince(icsEvent.start) / 60.0
        // Saturate before Int conversion: extreme ICS spans trap.
        let durationMinutes = rawDurationMinutes.isFinite
            ? max(Int(min(rawDurationMinutes, 9.0e18)), 15)
            : 15
        let parsedLocation = icsEvent.location.flatMap { EventSlurlBuilder.parseRegionAndCoordinates(from: $0) }
        let fireMs = EventReminderStore.computeFireTimeUtcMs(
            startTimeUtcMs: startMs,
            leadTimeMinutes: leadTime.minutes,
            nowUtcMs: nowMs
        )
        return ScheduledEventReminder(
            id: groupNoticeId(for: notice.id),
            title: icsEvent.summary,
            eventDescription: icsEvent.description ?? "",
            regionName: parsedLocation?.region ?? "",
            x: parsedLocation?.x ?? SlurlParser.defaultX,
            y: parsedLocation?.y ?? SlurlParser.defaultY,
            z: parsedLocation?.z ?? SlurlParser.defaultZ,
            startTimeUtcMs: startMs,
            durationMinutes: durationMinutes,
            leadTimeMinutes: leadTime.minutes,
            fireTimeUtcMs: fireMs,
            source: .groupNotice
        )
    }

    static func fromCalendarDraft(
        _ draft: CalendarEventDraft,
        leadTime: EventReminderLeadTime? = nil,
        fallbackRegion: String = "",
        now: Date = Date()
    ) -> ScheduledEventReminder {
        let effectiveLead = leadTime ?? EventReminderLeadTime.closest(to: draft.reminderMinutes)
        let startMs = Int64((draft.startDate.timeIntervalSince1970 * 1_000.0).rounded())
        let nowMs = Int64((now.timeIntervalSince1970 * 1_000.0).rounded())
        let parsedLocation = EventSlurlBuilder.parseRegionAndCoordinates(from: draft.location)
        let region = parsedLocation?.region
            ?? (draft.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? fallbackRegion.trimmingCharacters(in: .whitespacesAndNewlines)
                : "")
        let fireMs = EventReminderStore.computeFireTimeUtcMs(
            startTimeUtcMs: startMs,
            leadTimeMinutes: effectiveLead.minutes,
            nowUtcMs: nowMs
        )
        return ScheduledEventReminder(
            id: manualEventId(for: draft.uid),
            title: draft.effectiveSummary,
            eventDescription: draft.notes,
            regionName: region,
            x: parsedLocation?.x ?? SlurlParser.defaultX,
            y: parsedLocation?.y ?? SlurlParser.defaultY,
            z: parsedLocation?.z ?? SlurlParser.defaultZ,
            startTimeUtcMs: startMs,
            durationMinutes: draft.clampedDurationMinutes,
            leadTimeMinutes: effectiveLead.minutes,
            fireTimeUtcMs: fireMs,
            source: .manual
        )
    }
}

/// Persistent `@Observable` store for scheduled event teleport reminders,
/// backed by `UserDefaults` JSON with automatic expiry pruning.
@MainActor
@Observable
public final class EventReminderStore {
    public static let storageKey = "linkpoint.event_reminders.v1"
    public nonisolated static let minimumLeadDelayMs: Int64 = 5_000

    public private(set) var reminders: [ScheduledEventReminder] = []

    @ObservationIgnored public var onReminderScheduled: ((ScheduledEventReminder) -> Void)?
    @ObservationIgnored public var onReminderCancelled: ((String) -> Void)?

    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private let storageKey: String
    @ObservationIgnored private let clock: () -> Date

    public init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = EventReminderStore.storageKey,
        clock: @escaping () -> Date = Date.init
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        self.clock = clock
        self.reminders = Self.loadFromDefaults(userDefaults, key: storageKey)
        _ = pruneExpired()
    }

    /// Computes the notification fire timestamp in UTC milliseconds.
    /// If `start - lead` is already in the past, schedules `minimumLeadDelayMs`
    /// after `nowUtcMs` so near-term events still trigger promptly.
    public nonisolated static func computeFireTimeUtcMs(
        startTimeUtcMs: Int64,
        leadTimeMinutes: Int,
        nowUtcMs: Int64
    ) -> Int64 {
        let leadMs = saturatingMinutesToMs(max(leadTimeMinutes, 0))
        let ideal = saturatingSubtractMs(startTimeUtcMs, leadMs)
        return max(ideal, saturatingAddMs(nowUtcMs, minimumLeadDelayMs))
    }

    public func reminder(forId id: String) -> ScheduledEventReminder? {
        reminders.first(where: { $0.id == id })
    }

    public func hasReminder(forId id: String) -> Bool {
        reminders.contains(where: { $0.id == id })
    }

    /// Returns all non-expired reminders sorted ascending by start time.
    public func upcomingReminders(now: Date? = nil) -> [ScheduledEventReminder] {
        let current = now ?? clock()
        return reminders
            .filter { !$0.isExpired(now: current) }
            .sorted { lhs, rhs in
                if lhs.startTimeUtcMs != rhs.startTimeUtcMs {
                    return lhs.startTimeUtcMs < rhs.startTimeUtcMs
                }
                return lhs.id < rhs.id
            }
    }

    /// Inserts or replaces a reminder, prunes expired entries, persists to
    /// `UserDefaults`, and optionally triggers `onReminderScheduled`.
    @discardableResult
    public func schedule(
        _ reminder: ScheduledEventReminder,
        notify: Bool = true
    ) -> ScheduledEventReminder {
        let now = clock()
        var next = reminders.filter { $0.id != reminder.id && !$0.isExpired(now: now) }
        next.append(reminder)
        next.sort { lhs, rhs in
            if lhs.startTimeUtcMs != rhs.startTimeUtcMs {
                return lhs.startTimeUtcMs < rhs.startTimeUtcMs
            }
            return lhs.id < rhs.id
        }
        reminders = next
        persist()
        if notify {
            onReminderScheduled?(reminder)
        }
        return reminder
    }

    /// Persists `reminder` and awaits local notification scheduling through
    /// `coordinator`, returning the typed scheduling outcome without invoking
    /// the fire-and-forget `onReminderScheduled` closure.
    @discardableResult
    public func schedule(
        _ reminder: ScheduledEventReminder,
        using coordinator: EventReminderNotificationCoordinator,
        now: Date = Date(),
        locale: Locale = .current
    ) async -> EventReminderScheduleResult {
        await coordinator.scheduleReminder(
            reminder,
            in: self,
            now: now,
            locale: locale
        )
    }

    /// Removes a reminder by identifier, persists, and triggers `onReminderCancelled`.
    public func cancel(id: String) {
        let beforeCount = reminders.count
        reminders.removeAll { $0.id == id }
        if reminders.count != beforeCount {
            persist()
        }
        onReminderCancelled?(id)
    }

    /// Reschedules an existing reminder `byMinutes` from now (default 10 min),
    /// persists, and optionally triggers `onReminderScheduled`.
    @discardableResult
    public func snooze(
        id: String,
        byMinutes: Int = 10,
        notify: Bool = true
    ) -> ScheduledEventReminder? {
        guard let existing = reminder(forId: id) else { return nil }
        let updated = existing.snoozed(byMinutes: byMinutes, now: clock())
        return schedule(updated, notify: notify)
    }

    /// Removes all reminders whose `endDate <= now`, persists if any were removed,
    /// and returns the pruned reminder IDs.
    @discardableResult
    public func pruneExpired(now: Date? = nil) -> [String] {
        let current = now ?? clock()
        let expiredIds = reminders
            .filter { $0.isExpired(now: current) }
            .map(\.id)
        guard !expiredIds.isEmpty else { return [] }
        let expiredSet = Set(expiredIds)
        reminders.removeAll { expiredSet.contains($0.id) }
        persist()
        for id in expiredIds {
            onReminderCancelled?(id)
        }
        return expiredIds
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(reminders) else { return }
        userDefaults.set(data, forKey: storageKey)
    }

    private static func loadFromDefaults(
        _ defaults: UserDefaults,
        key: String
    ) -> [ScheduledEventReminder] {
        guard let data = defaults.data(forKey: key) else { return [] }
        let decoder = JSONDecoder()
        guard let decoded = try? decoder.decode([ScheduledEventReminder].self, from: data) else {
            return []
        }
        return decoded.sorted { lhs, rhs in
            if lhs.startTimeUtcMs != rhs.startTimeUtcMs {
                return lhs.startTimeUtcMs < rhs.startTimeUtcMs
            }
            return lhs.id < rhs.id
        }
    }
}

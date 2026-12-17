// CalendarEventComposerModel.swift — Pure-Swift draft & RFC 5545 .ics export
// model for `CalendarEventComposerView` (`MoreScreen.calendar`), backed by
// `GroupIcs` in `GroupChat.swift`.

import Foundation
#if canImport(CoreTransferable)
    import CoreTransferable
#endif
#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// Standalone calendar invite draft composed by the user and exported as an
/// RFC 5545 `.ics` file via `GroupIcs`.
struct CalendarEventDraft: Equatable, Sendable {
    var uid: String
    var title: String
    var startDate: Date
    var durationMinutes: Int
    var useSltTimeZone: Bool
    var location: String
    var notes: String
    var reminderMinutes: Int?

    static let durationOptionsMinutes: [Int] = [15, 30, 60, 90, 120, 180]
    static let reminderOptionsMinutes: [Int?] = [nil, 5, 15, 30, 60]

    init(
        uid: String = "\(UUID().uuidString)@linkpoint",
        title: String = "",
        startDate: Date = CalendarEventDraft.nextUpcomingHour(),
        durationMinutes: Int = 60,
        useSltTimeZone: Bool = true,
        location: String = "",
        notes: String = "",
        reminderMinutes: Int? = 15
    ) {
        self.uid = uid
        self.title = title
        self.startDate = startDate
        self.durationMinutes = durationMinutes
        self.useSltTimeZone = useSltTimeZone
        self.location = location
        self.notes = notes
        self.reminderMinutes = reminderMinutes
    }

    static func nextUpcomingHour(from now: Date = Date()) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let truncated = calendar.date(
            from: calendar.dateComponents([.year, .month, .day, .hour], from: now)
        ) ?? now
        return truncated.addingTimeInterval(3600)
    }

    var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var effectiveSummary: String {
        trimmedTitle.isEmpty ? "Second Life Event" : trimmedTitle
    }

    var clampedDurationMinutes: Int {
        max(durationMinutes, 15)
    }

    var endDate: Date {
        startDate.addingTimeInterval(TimeInterval(clampedDurationMinutes * 60))
    }

    var effectiveTimeZone: TimeZone {
        useSltTimeZone ? GroupIcs.sltTimeZone : .current
    }

    var suggestedFileName: String {
        GroupIcs.fileName(summary: effectiveSummary)
    }

    var canExport: Bool {
        !trimmedTitle.isEmpty
            && !uid.isEmpty
            && !uid.contains("\r")
            && !uid.contains("\n")
            && endDate > startDate
    }

    var hasReminderLeadTime: Bool {
        reminderMinutes != nil
    }

    var resolvedReminderLeadTime: EventReminderLeadTime? {
        EventReminderLeadTime.matching(minutes: reminderMinutes)
    }

    var canScheduleReminder: Bool {
        canExport && resolvedReminderLeadTime != nil
    }

    func makeEvent(now: Date = Date()) -> GroupNoticeIcsEvent {
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
        let reminders = reminderMinutes.map { [$0] } ?? []
        return GroupNoticeIcsEvent(
            uid: uid,
            summary: effectiveSummary,
            start: startDate,
            end: endDate,
            description: trimmedNotes.isEmpty ? nil : trimmedNotes,
            location: trimmedLocation.isEmpty ? nil : trimmedLocation,
            stamp: now,
            reminders: reminders
        )
    }

    func buildIcs(now: Date = Date()) -> String? {
        guard canExport else { return nil }
        return GroupIcs.build(makeEvent(now: now))
    }
}

#if canImport(CoreTransferable) && canImport(UniformTypeIdentifiers)
    /// Lazy `Transferable` wrapper for exporting a `CalendarEventDraft` as an
    /// RFC 5545 `.ics` file via native iOS `ShareLink`.
    struct CalendarEventIcsTransferable: Transferable, Sendable, Equatable {
        let draft: CalendarEventDraft

        var canExport: Bool {
            draft.canExport
        }

        var suggestedFileName: String {
            draft.suggestedFileName
        }

        func writeTemporaryIcsFile(
            now: Date = Date(),
            directory: URL = FileManager.default.temporaryDirectory
        ) throws -> URL {
            guard let text = draft.buildIcs(now: now) else {
                throw GroupNoticeIcsExportError.unbuildableEvent
            }
            let url = directory.appendingPathComponent(draft.suggestedFileName)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        }

        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(exportedContentType: .calendarEvent) { item in
                let url = try item.writeTemporaryIcsFile()
                return SentTransferredFile(url)
            }
            .suggestedFileName { item in
                item.suggestedFileName
            }
        }
    }
#endif

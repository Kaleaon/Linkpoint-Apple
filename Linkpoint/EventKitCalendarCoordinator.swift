// EventKitCalendarCoordinator.swift — Native Apple EventKit calendar editor
// (`EKEventEditViewController` via `UIViewControllerRepresentable`) with clean
// `.ics` export fallback on macOS or when EventKitUI is unavailable.
//
// Presenting `EKEventEditViewController` runs out-of-process via Apple's system
// sheet and does NOT require permanent read/write calendar permissions.

import Foundation
import SwiftUI
#if canImport(EventKit)
    import EventKit
#endif
#if canImport(EventKitUI) && canImport(UIKit)
    import EventKitUI
    import UIKit
#endif

/// Result reported when the native calendar editor sheet finishes.
public enum EventKitSaveResult: Equatable, Sendable {
    case saved
    case canceled
    case deleted
}

/// Platform capability probe for native EventKitUI presentation.
public enum EventKitCalendarAvailability {
    public static var supportsNativeEventEditor: Bool {
        #if canImport(EventKitUI) && canImport(UIKit)
            return true
        #else
            return false
        #endif
    }
}

/// Pure-Swift calendar event payload bridging directory events, group notices,
/// scheduled reminders, and manual calendar drafts into `EKEventEditViewController`
/// or RFC 5545 `.ics` fallback export.
public struct EventCalendarPayload: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let location: String
    public let notes: String
    public let url: URL?
    public let reminderMinutes: Int?
    public let useSltTimeZone: Bool

    public init(
        id: String = UUID().uuidString,
        title: String,
        startDate: Date,
        endDate: Date,
        location: String = "",
        notes: String = "",
        url: URL? = nil,
        reminderMinutes: Int? = 15,
        useSltTimeZone: Bool = true
    ) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeEnd = endDate > startDate ? endDate : startDate.addingTimeInterval(3600)
        self.id = id
        self.title = trimmedTitle.isEmpty ? "Second Life Event" : trimmedTitle
        self.startDate = startDate
        self.endDate = safeEnd
        self.location = location.trimmingCharacters(in: .whitespacesAndNewlines)
        self.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        self.url = url
        self.reminderMinutes = reminderMinutes
        self.useSltTimeZone = useSltTimeZone
    }

    public var durationMinutes: Int {
        max(Int((endDate.timeIntervalSince(startDate) / 60.0).rounded()), 15)
    }

    /// Converts this payload into a `CalendarEventDraft` for `.ics` export fallback.
    func toCalendarEventDraft() -> CalendarEventDraft {
        CalendarEventDraft(
            uid: "\(id)@linkpoint",
            title: title,
            startDate: startDate,
            durationMinutes: durationMinutes,
            useSltTimeZone: useSltTimeZone,
            location: location,
            notes: notes,
            reminderMinutes: reminderMinutes
        )
    }

    // MARK: - Factory Constructors

    public static func fromReminder(_ reminder: ScheduledEventReminder) -> EventCalendarPayload {
        let httpsUrl = reminder.httpsSlurl.flatMap(URL.init(string:))
        return EventCalendarPayload(
            id: reminder.id,
            title: reminder.effectiveTitle,
            startDate: reminder.startDate,
            endDate: reminder.endDate,
            location: reminder.formattedCoordinates,
            notes: reminder.calendarNotesWithDualSlurls(),
            url: httpsUrl,
            reminderMinutes: reminder.leadTimeMinutes,
            useSltTimeZone: true
        )
    }

    public static func fromDirectoryEvent(
        _ event: GridSearchEventResult,
        reminderMinutes: Int? = 15,
        now: Date = Date()
    ) -> EventCalendarPayload {
        let reminder = ScheduledEventReminder.fromDirectoryEvent(
            event,
            leadTime: EventReminderLeadTime.closest(to: reminderMinutes),
            now: now
        )
        var payload = fromReminder(reminder)
        if reminderMinutes == nil {
            payload = EventCalendarPayload(
                id: payload.id,
                title: payload.title,
                startDate: payload.startDate,
                endDate: payload.endDate,
                location: payload.location,
                notes: payload.notes,
                url: payload.url,
                reminderMinutes: nil,
                useSltTimeZone: true
            )
        }
        return payload
    }

    static func fromGroupNotice(
        _ notice: GroupNoticeRow,
        reminderMinutes: Int? = 15,
        now: Date = Date()
    ) -> EventCalendarPayload {
        let reminder = ScheduledEventReminder.fromGroupNotice(
            notice,
            leadTime: EventReminderLeadTime.closest(to: reminderMinutes),
            now: now
        )
        return EventCalendarPayload(
            id: reminder.id,
            title: reminder.effectiveTitle,
            startDate: reminder.startDate,
            endDate: reminder.endDate,
            location: reminder.formattedCoordinates,
            notes: reminder.calendarNotesWithDualSlurls(),
            url: reminder.httpsSlurl.flatMap(URL.init(string:)),
            reminderMinutes: reminderMinutes,
            useSltTimeZone: true
        )
    }

    static func fromCalendarDraft(
        _ draft: CalendarEventDraft,
        fallbackRegion: String = ""
    ) -> EventCalendarPayload {
        let parsedLocation = EventSlurlBuilder.parseRegionAndCoordinates(from: draft.location)
        let region = parsedLocation?.region
            ?? (draft.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? fallbackRegion.trimmingCharacters(in: .whitespacesAndNewlines)
                : "")
        let x = parsedLocation?.x ?? SlurlParser.defaultX
        let y = parsedLocation?.y ?? SlurlParser.defaultY
        let z = parsedLocation?.z ?? SlurlParser.defaultZ
        let pair = EventSlurlBuilder.dualSlurlPair(region: region, x: x, y: y, z: z)

        var noteBlocks: [String] = []
        let trimmedNotes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotes.isEmpty {
            noteBlocks.append(trimmedNotes)
        }
        if let pair {
            noteBlocks.append("Teleport (Web): \(pair.httpsUrl)\nTeleport (SLurl): \(pair.schemeUrl)")
        }

        let displayLocation: String
        if !region.isEmpty {
            displayLocation = "\(region) (\(x), \(y), \(z))"
        } else {
            displayLocation = draft.location.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return EventCalendarPayload(
            id: draft.uid,
            title: draft.effectiveSummary,
            startDate: draft.startDate,
            endDate: draft.endDate,
            location: displayLocation,
            notes: noteBlocks.joined(separator: "\n\n"),
            url: pair.flatMap { URL(string: $0.httpsUrl) },
            reminderMinutes: draft.reminderMinutes,
            useSltTimeZone: draft.useSltTimeZone
        )
    }
}

#if canImport(EventKitUI) && canImport(UIKit)
    /// SwiftUI wrapper around `EKEventEditViewController` so residents can save
    /// events directly to Apple Calendar without permanent calendar permissions.
    struct EventKitEventEditorSheet: UIViewControllerRepresentable {
        let payload: EventCalendarPayload
        let onComplete: (EventKitSaveResult) -> Void

        func makeCoordinator() -> Coordinator {
            Coordinator(onComplete: onComplete)
        }

        func makeUIViewController(context: Context) -> EKEventEditViewController {
            let store = EKEventStore()
            let event = EKEvent(eventStore: store)
            event.title = payload.title
            event.startDate = payload.startDate
            event.endDate = payload.endDate
            if !payload.location.isEmpty {
                event.location = payload.location
            }
            if !payload.notes.isEmpty {
                event.notes = payload.notes
            }
            if let url = payload.url {
                event.url = url
            }
            if let minutes = payload.reminderMinutes, minutes > 0 {
                event.addAlarm(EKAlarm(relativeOffset: -TimeInterval(minutes * 60)))
            }

            let controller = EKEventEditViewController()
            controller.eventStore = store
            controller.event = event
            controller.editViewDelegate = context.coordinator
            return controller
        }

        func updateUIViewController(_ uiViewController: EKEventEditViewController, context: Context) {}

        final class Coordinator: NSObject, EKEventEditViewDelegate {
            let onComplete: (EventKitSaveResult) -> Void

            init(onComplete: @escaping (EventKitSaveResult) -> Void) {
                self.onComplete = onComplete
            }

            func eventEditViewController(
                _ controller: EKEventEditViewController,
                didCompleteWith action: EKEventEditViewAction
            ) {
                let result: EventKitSaveResult
                switch action {
                case .saved:
                    result = .saved
                case .deleted:
                    result = .deleted
                case .canceled:
                    result = .canceled
                @unknown default:
                    result = .canceled
                }
                controller.dismiss(animated: true) {
                    self.onComplete(result)
                }
            }
        }
    }
#endif

/// Cross-platform calendar save sheet: uses native `EKEventEditViewController`
/// on iOS and falls back cleanly to RFC 5545 `.ics` export on macOS or when
/// `EventKitUI` is unavailable.
struct NativeCalendarSaveSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let payload: EventCalendarPayload
    let onResult: (EventKitSaveResult) -> Void

    var body: some View {
        #if canImport(EventKitUI) && canImport(UIKit)
            EventKitEventEditorSheet(payload: payload) { result in
                onResult(result)
                dismiss()
            }
            .ignoresSafeArea()
        #else
            NavigationStack {
                VStack(alignment: .leading, spacing: 16) {
                    Text(payload.title)
                        .linkpointFont(.title3, weight: .semibold)
                    if !payload.location.isEmpty {
                        Text(payload.location)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text(L10n.Shell.Calendar.calendarSaveFallbackHint.localized(in: locale))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)

                    #if canImport(CoreTransferable) && canImport(UniformTypeIdentifiers)
                        let transferable = CalendarEventIcsTransferable(draft: payload.toCalendarEventDraft())
                        if transferable.canExport {
                            ShareLink(
                                item: transferable,
                                preview: SharePreview(payload.title, image: Image(systemName: "calendar"))
                            ) {
                                Label(L10n.Shell.Calendar.exportAndShare.key, systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                        }
                    #endif
                    Spacer()
                }
                .padding()
                .navigationTitle(L10n.Shell.Calendar.saveToCalendar.localized(in: locale))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.Shell.Common.done.localized(in: locale)) {
                            onResult(.canceled)
                            dismiss()
                        }
                        .frame(minHeight: 48)
                    }
                }
            }
        #endif
    }
}

// CalendarEventComposerView.swift — Upgraded Event Planner (`MoreScreen.calendar`)
// showing Saved Upcoming Events with live countdowns and native Apple Calendar
// (`EventKitUI`) + scheduled teleport reminders (`UNUserNotificationCenter`),
// alongside the manual RFC 5545 `.ics` invite composer.

import SwiftUI

struct CalendarEventComposerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(EventReminderStore.self) private var eventReminderStore
    @Environment(EventReminderNotificationCoordinator.self) private var reminderNotifications

    @State private var draft = CalendarEventDraft()
    @State private var calendarSavePayload: EventCalendarPayload?
    @State private var feedbackMessage: String?

    private var currentRegionName: String {
        let regionName = teleportStore.minimapSnapshot?.regionName
            ?? lifecycleStore.activeShellSession?.regionName
            ?? ""
        return regionName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var currentRegionSlurl: String? {
        let trimmed = currentRegionName
        guard !trimmed.isEmpty else { return nil }
        if let pos = teleportStore.minimapSnapshot?.selfPosition {
            let x = Int(pos.x.rounded())
            let y = Int(pos.y.rounded())
            let z = Int(pos.z.rounded())
            return EventSlurlBuilder.schemeSlurl(region: trimmed, x: x, y: y, z: z)
        }
        return EventSlurlBuilder.schemeSlurl(
            region: trimmed,
            x: SlurlParser.defaultX,
            y: SlurlParser.defaultY,
            z: SlurlParser.defaultZ
        )
    }

    private func durationLabel(_ minutes: Int) -> String {
        if minutes < 60 {
            return L10n.Shell.Calendar.minutesCount.formatted(in: locale, values: ["count": "\(minutes)"])
        }
        if minutes % 60 == 0 {
            let hours = minutes / 60
            return hours == 1
                ? L10n.Shell.Calendar.oneHour.localized(in: locale)
                : L10n.Shell.Calendar.hoursCount.formatted(in: locale, values: ["count": "\(hours)"])
        }
        let hours = minutes / 60
        let rem = minutes % 60
        return L10n.Shell.Calendar.hoursMinutes.formatted(in: locale, values: ["hours": "\(hours)", "minutes": "\(rem)"])
    }

    private func reminderLabel(_ minutes: Int?) -> String {
        guard let minutes else { return L10n.Shell.Calendar.reminderNone.localized(in: locale) }
        return L10n.Shell.Calendar.reminderMinutesBefore.formatted(in: locale, values: ["count": "\(minutes)"])
    }

    var body: some View {
        NavigationStack {
            Form {
                savedUpcomingEventsSection

                Section {
                    AccessibleLabeledTextField(
                        L10n.Shell.Calendar.eventTitle.key,
                        text: $draft.title,
                        accessibilityIdentifier: "calendar_composer_title_field"
                    )

                    DatePicker(
                        L10n.Shell.Calendar.starts.key,
                        selection: $draft.startDate,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("calendar_composer_start_picker")

                    Picker(L10n.Shell.Calendar.duration.key, selection: $draft.durationMinutes) {
                        ForEach(CalendarEventDraft.durationOptionsMinutes, id: \.self) { minutes in
                            Text(durationLabel(minutes)).tag(minutes)
                        }
                    }
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("calendar_composer_duration_picker")

                    AccessibleSwitchRow(
                        title: L10n.Shell.Calendar.useSltTimeZone.localized(in: locale),
                        isOn: $draft.useSltTimeZone,
                        summary: draft.useSltTimeZone
                            ? L10n.Shell.Calendar.sltTimeZoneName.localized(in: locale)
                            : L10n.Shell.Calendar.deviceLocalTimeZone.localized(in: locale)
                    )
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("calendar_composer_slt_toggle")

                    Picker(L10n.Shell.Calendar.reminder.key, selection: $draft.reminderMinutes) {
                        ForEach(CalendarEventDraft.reminderOptionsMinutes, id: \.self) { minutes in
                            Text(reminderLabel(minutes)).tag(minutes)
                        }
                    }
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("calendar_composer_reminder_picker")
                } header: {
                    Text(L10n.Shell.Calendar.eventDetails.key)
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    AccessibleLabeledTextField(
                        L10n.Shell.Calendar.locationA11y.key,
                        text: $draft.location,
                        prompt: L10n.Shell.Calendar.locationPlaceholder.key,
                        accessibilityLabel: L10n.Shell.Calendar.locationA11y.key,
                        accessibilityIdentifier: "calendar_composer_location_field"
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    if let slurl = currentRegionSlurl {
                        Button {
                            draft.location = slurl
                        } label: {
                            Label(L10n.Shell.Calendar.useCurrentRegionSlurl.key, systemImage: "mappin.and.ellipse")
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        }
                        .accessibilityIdentifier("calendar_composer_use_region_button")
                    }

                    AccessibleLabeledTextField(
                        L10n.Shell.Calendar.descriptionOptional.key,
                        text: $draft.notes,
                        axis: .vertical,
                        accessibilityIdentifier: "calendar_composer_notes_field"
                    )
                    .lineLimit(3 ... 6)
                } header: {
                    Text(L10n.Shell.Calendar.locationAndNotes.key)
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    if let feedbackMessage {
                        Text(feedbackMessage)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("calendar_composer_feedback")
                    }

                    if draft.canExport {
                        Button {
                            calendarSavePayload = EventCalendarPayload.fromCalendarDraft(
                                draft,
                                fallbackRegion: currentRegionName
                            )
                        } label: {
                            Label(L10n.Shell.Calendar.saveToCalendar.key, systemImage: "calendar.badge.plus")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityIdentifier("calendar_composer_save_calendar_button")
                        .accessibilityLabel(
                            L10n.Shell.Calendar.saveToCalendarA11y.formatted(
                                in: locale,
                                values: ["name": draft.effectiveSummary]
                            )
                        )

                        Button {
                            let leadTime = EventReminderLeadTime.closest(to: draft.reminderMinutes)
                            let reminder = ScheduledEventReminder.fromCalendarDraft(
                                draft,
                                leadTime: leadTime,
                                fallbackRegion: currentRegionName
                            )
                            eventReminderStore.schedule(reminder)
                            feedbackMessage = L10n.Shell.Calendar.reminderScheduled.formatted(
                                in: locale,
                                values: ["minutes": "\(leadTime.minutes)"]
                            )
                        } label: {
                            Label(L10n.Shell.Calendar.remindMe.key, systemImage: "bell.badge")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .accessibilityIdentifier("calendar_composer_remind_me_button")
                        .accessibilityLabel(
                            L10n.Shell.Calendar.remindMeA11y.formatted(
                                in: locale,
                                values: ["name": draft.effectiveSummary]
                            )
                        )

                        let transferable = CalendarEventIcsTransferable(draft: draft)
                        ShareLink(
                            item: transferable,
                            preview: SharePreview(
                                draft.effectiveSummary,
                                image: Image(systemName: "calendar")
                            )
                        ) {
                            Label(L10n.Shell.Calendar.exportAndShare.key, systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .accessibilityIdentifier("calendar_composer_share_button")
                    } else {
                        Button {} label: {
                            Label(L10n.Shell.Calendar.enterTitleToExport.key, systemImage: "calendar.badge.exclamationmark")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .disabled(true)
                        .accessibilityIdentifier("calendar_composer_share_disabled_button")
                    }

                    HStack {
                        Text(L10n.Shell.Calendar.filename.key)
                        Spacer()
                        Text(draft.suggestedFileName)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(minHeight: 48)
                } header: {
                    Text(L10n.Shell.Calendar.exportSection.key)
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text(L10n.Shell.Calendar.exportFooter.key)
                        .linkpointFont(.footnote)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(MoreScreen.calendar.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Shell.Common.done.key) { dismiss() }
                        .frame(minHeight: 48)
                }
            }
            .sheet(item: $calendarSavePayload) { payload in
                NativeCalendarSaveSheet(payload: payload) { result in
                    if result == .saved {
                        feedbackMessage = L10n.Shell.Calendar.calendarSaved.localized(in: locale)
                    }
                }
            }
            .task {
                _ = eventReminderStore.pruneExpired()
                _ = await reminderNotifications.refreshAuthorizationStatus()
            }
        }
        .accessibilityIdentifier("calendar_event_composer_view")
    }

    @ViewBuilder
    private var savedUpcomingEventsSection: some View {
        Section {
            if reminderNotifications.authorizationState == .denied {
                Label(
                    L10n.Shell.Calendar.notificationsDeniedNotice.localized(in: locale),
                    systemImage: "bell.slash"
                )
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("calendar_notifications_denied_banner")
            }

            TimelineView(.periodic(from: .now, by: 30)) { context in
                let upcoming = eventReminderStore.upcomingReminders(now: context.date)
                if upcoming.isEmpty {
                    Text(L10n.Shell.Calendar.noUpcomingEvents.localized(in: locale))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("calendar_upcoming_empty_state")
                } else {
                    ForEach(upcoming) { reminder in
                        upcomingReminderRow(reminder, now: context.date)
                    }
                }
            }
        } header: {
            Text(L10n.Shell.Calendar.savedUpcomingEvents.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func upcomingReminderRow(_ reminder: ScheduledEventReminder, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(reminder.effectiveTitle)
                    .linkpointFont(.headline)
                Spacer()
                Text(reminder.countdownLabel(now: now, locale: locale))
                    .linkpointFont(.caption, weight: .semibold)
                    .foregroundStyle(.secondary)
            }

            if !reminder.formattedCoordinates.isEmpty {
                Text(reminder.formattedCoordinates)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Text(
                L10n.Shell.Calendar.localTimeLabel.formatted(
                    in: locale,
                    values: ["time": reminder.formattedLocalStart(locale: locale)]
                )
            )
            .linkpointFont(.caption)
            .foregroundStyle(.secondary)

            Text(
                L10n.Shell.Calendar.sltTimeLabel.formatted(
                    in: locale,
                    values: ["time": reminder.formattedSltStart(locale: locale)]
                )
            )
            .linkpointFont(.caption)
            .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                if let slurl = reminder.preferredTeleportSlurl {
                    Button {
                        _ = lifecycleStore.handleExternalSlurl(slurl)
                        dismiss()
                    } label: {
                        Label(L10n.Shell.Calendar.teleportNow.key, systemImage: "location.fill")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("upcoming_event_teleport_\(reminder.id)")
                    .accessibilityLabel(
                        L10n.Shell.Calendar.teleportNowA11y.formatted(
                            in: locale,
                            values: ["name": reminder.effectiveTitle]
                        )
                    )
                }

                Button {
                    calendarSavePayload = EventCalendarPayload.fromReminder(reminder)
                } label: {
                    Label(L10n.Shell.Calendar.saveToCalendar.key, systemImage: "calendar.badge.plus")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("upcoming_event_save_calendar_\(reminder.id)")
                .accessibilityLabel(
                    L10n.Shell.Calendar.saveToCalendarA11y.formatted(
                        in: locale,
                        values: ["name": reminder.effectiveTitle]
                    )
                )

                Button(role: .destructive) {
                    eventReminderStore.cancel(id: reminder.id)
                } label: {
                    Text(L10n.Shell.Calendar.cancelShort.key)
                        .frame(minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("upcoming_event_cancel_\(reminder.id)")
                .accessibilityLabel(L10n.Shell.Calendar.cancelReminder.localized(in: locale))
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("upcoming_event_row_\(reminder.id)")
    }
}

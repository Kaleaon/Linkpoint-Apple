// CalendarEventComposerView.swift — Upgraded Event Planner (`MoreScreen.calendar`)
// showing Saved Upcoming Events with live countdowns and native Apple Calendar
// (`EventKitUI`) + scheduled teleport reminders (`UNUserNotificationCenter`),
// alongside the manual RFC 5545 `.ics` invite composer.

import SwiftUI

struct CalendarEventComposerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(EventReminderStore.self) private var eventReminderStore
    @Environment(EventReminderNotificationCoordinator.self) private var reminderNotifications

    @State private var draft = CalendarEventDraft()
    @State private var calendarSavePayload: EventCalendarPayload?
    @State private var feedback: EventReminderScheduleFeedback?
    @State private var isSchedulingReminder = false
    @State private var teleportErrorMessage: String?
    @State private var pendingUndoReminder: ScheduledEventReminder?
    @State private var undoClearTask: Task<Void, Never>?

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
        Form {
            savedUpcomingEventsSection

            Section {
                // Bevel per-field adoption
                // (mirror c1219): the calendar
                // composer event title well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled true; no disabled
                // gate on the field), host
                // on the field control inside
                // the min-height frame,
                // caption label outside the
                // overlay, per field not to
                // the form. The s2063 gate
                // keeps non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // title binding, date and
                // duration siblings
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Calendar.eventTitle.key,
                    text: $draft.title,
                    accessibilityIdentifier: "calendar_composer_title_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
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
                // Bevel per-field adoption
                // (s2173): the calendar
                // composer location well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled true; no disabled
                // gate on the field), host
                // on the field control inside
                // the min-height frame,
                // caption label outside the
                // overlay, per field not to
                // the form. The s2063 gate
                // keeps non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // location binding, prompt
                // and notes sibling
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Calendar.locationA11y.key,
                    text: $draft.location,
                    prompt: L10n.Shell.Calendar.locationPlaceholder.key,
                    accessibilityLabel: L10n.Shell.Calendar.locationA11y.key,
                    accessibilityIdentifier: "calendar_composer_location_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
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

                // Bevel per-field adoption
                // (mirror c1220): the calendar
                // composer notes well takes
                // the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled true; no disabled
                // gate on the field), host
                // on the field control inside
                // the min-height frame,
                // caption label outside the
                // overlay, per field not to
                // the form. The s2063 gate
                // keeps non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // notes binding, vertical
                // axis, line limit and
                // location sibling untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Calendar.descriptionOptional.key,
                    text: $draft.notes,
                    axis: .vertical,
                    accessibilityIdentifier: "calendar_composer_notes_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .lineLimit(3 ... 6)
            } header: {
                Text(L10n.Shell.Calendar.locationAndNotes.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                if let feedback {
                    // Session 2086: ThemedInline
                    // adoption, calendar composer
                    // feedback (first of three
                    // sites in this file). Dynamic
                    // tone (.status scheduled,
                    // .warning saved without
                    // permission, .error
                    // notification failed)
                    // resolves via the adoption
                    // plan: neutral polite /
                    // warning assertive override /
                    // error assertive, no bottom
                    // action; incumbent font
                    // .footnote and identifier
                    // kept.
                    let feedbackPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: feedback.tone.bannerRole,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: feedback.message,
                        tone: feedbackPlan.tone,
                        announcementOverride:
                            feedbackPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier("calendar_composer_feedback")
                }

                if draft.canExport {
                    let selectedLeadTime = draft.resolvedReminderLeadTime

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
                        guard let leadTime = draft.resolvedReminderLeadTime else { return }
                        let reminder = ScheduledEventReminder.fromCalendarDraft(
                            draft,
                            leadTime: leadTime,
                            fallbackRegion: currentRegionName
                        )
                        isSchedulingReminder = true
                        Task {
                            defer { isSchedulingReminder = false }
                            let result = await reminderNotifications.scheduleReminder(
                                reminder,
                                in: eventReminderStore,
                                locale: locale
                            )
                            feedback = result.feedback(locale: locale)
                        }
                    } label: {
                        Label(L10n.Shell.Calendar.remindMe.key, systemImage: "bell.badge")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(selectedLeadTime == nil || isSchedulingReminder)
                    .accessibilityIdentifier("calendar_composer_remind_me_button")
                    .accessibilityLabel(
                        L10n.Shell.Calendar.remindMeA11y.formatted(
                            in: locale,
                            values: ["name": draft.effectiveSummary]
                        )
                    )

                    if selectedLeadTime == nil {
                        Text(L10n.Shell.Calendar.reminderSelectLeadTimeHint.localized(in: locale))
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("calendar_composer_reminder_lead_time_hint")
                    }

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
        .sheet(item: $calendarSavePayload) { payload in
            NativeCalendarSaveSheet(payload: payload) { result in
                if result == .saved {
                    feedback = EventReminderScheduleFeedback(
                        message: L10n.Shell.Calendar.calendarSaved.localized(in: locale),
                        tone: .status
                    )
                }
            }
        }
        .task {
            _ = eventReminderStore.pruneExpired()
            _ = await reminderNotifications.refreshAuthorizationStatus()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task {
                _ = await reminderNotifications.refreshAuthorizationStatus()
            }
        }
        .onDisappear {
            undoClearTask?.cancel()
            undoClearTask = nil
        }
        .linkpointSheetChrome(
            title: MoreScreen.calendar.label,
            dismissLabel: L10n.Shell.Common.done
        )
        .accessibilityIdentifier("calendar_event_composer_view")
    }

    @ViewBuilder
    private var savedUpcomingEventsSection: some View {
        Section {
            if reminderNotifications.authorizationState == .denied {
                EventReminderNotificationsDeniedBanner(
                    accessibilityIdentifier: "calendar_notifications_denied_banner",
                    settingsButtonIdentifier: "calendar_notifications_settings_button"
                )
            }

            if let teleportErrorMessage {
                // Mirror cycle 1160 (iOS):
                // ThemedInline adoption,
                // upcoming-events teleport
                // error (second of three
                // sites in this file; undo
                // notice remains). Error
                // tone resolves via the
                // adoption plan: error tone,
                // assertive, no bottom
                // action; incumbent font
                // .footnote and identifier
                // kept, denied-notifications
                // and undo siblings
                // untouched.
                let teleportErrorPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .error,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: teleportErrorMessage,
                    tone: teleportErrorPlan.tone,
                    announcementOverride:
                        teleportErrorPlan
                        .announcementOverride,
                    font: .footnote
                )
                .accessibilityIdentifier("calendar_upcoming_teleport_error")
            }

            if let deletedReminder = pendingUndoReminder {
                HStack(spacing: 8) {
                    // Session 2087: ThemedInline
                    // adoption, calendar undo
                    // notice (last site in this
                    // file). Status role resolves
                    // via the adoption plan:
                    // neutral tone (never
                    // positive), polite, no
                    // bottom action -- the Undo
                    // button stays a sibling in
                    // this HStack, not a bottom
                    // slot, so the row layout is
                    // unchanged; incumbent font
                    // .footnote and the container
                    // and button identifiers are
                    // kept.
                    let undoNoticePlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .status,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: L10n.Shell.Calendar
                            .reminderCancelledUndoNotice
                            .formatted(
                                in: locale,
                                values: [
                                    "name":
                                        deletedReminder
                                        .effectiveTitle
                                ]
                            ),
                        tone: undoNoticePlan.tone,
                        announcementOverride:
                            undoNoticePlan
                            .announcementOverride,
                        font: .footnote
                    )
                    Spacer(minLength: 8)
                    Button(L10n.Shell.Calendar.undoCancelReminder.localized(in: locale)) {
                        restoreCancelledReminder(deletedReminder)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                    .accessibilityIdentifier("calendar_upcoming_undo_cancel_button")
                }
                .accessibilityIdentifier("calendar_upcoming_undo_banner")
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
                        if lifecycleStore.handleExternalSlurl(slurl) {
                            teleportErrorMessage = nil
                            dismiss()
                        } else {
                            teleportErrorMessage = L10n.Shell.Calendar.teleportFailed.localized(in: locale)
                        }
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
                    cancelReminderWithUndo(reminder)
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

    private func cancelReminderWithUndo(_ reminder: ScheduledEventReminder) {
        undoClearTask?.cancel()
        pendingUndoReminder = reminder
        eventReminderStore.cancel(id: reminder.id)
        let cancelledId = reminder.id
        undoClearTask = Task {
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            if pendingUndoReminder?.id == cancelledId {
                pendingUndoReminder = nil
            }
        }
    }

    private func restoreCancelledReminder(_ reminder: ScheduledEventReminder) {
        undoClearTask?.cancel()
        undoClearTask = nil
        pendingUndoReminder = nil
        Task {
            let result = await reminderNotifications.scheduleReminder(
                reminder,
                in: eventReminderStore,
                locale: locale
            )
            feedback = result.feedback(locale: locale)
        }
    }
}

// CalendarEventComposerView.swift — Standalone RFC 5545 `.ics` calendar
// invite composer (`MoreScreen.calendar`) backed by `GroupIcs` with native
// iOS sharing via `ShareLink`.

import SwiftUI

struct CalendarEventComposerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore

    @State private var draft = CalendarEventDraft()

    private var currentRegionSlurl: String? {
        let regionName = teleportStore.minimapSnapshot?.regionName
            ?? lifecycleStore.activeShellSession?.regionName
        guard let regionName else { return nil }
        let trimmed = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trimmed
        if let pos = teleportStore.minimapSnapshot?.selfPosition {
            let x = Int(pos.x.rounded())
            let y = Int(pos.y.rounded())
            let z = Int(pos.z.rounded())
            return "secondlife://\(encoded)/\(x)/\(y)/\(z)"
        }
        return "secondlife://\(encoded)/128/128/30"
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
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("calendar_composer_start_picker")

                    Picker(L10n.Shell.Calendar.duration.key, selection: $draft.durationMinutes) {
                        ForEach(CalendarEventDraft.durationOptionsMinutes, id: \.self) { minutes in
                            Text(durationLabel(minutes)).tag(minutes)
                        }
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("calendar_composer_duration_picker")

                    AccessibleSwitchRow(
                        title: L10n.Shell.Calendar.useSltTimeZone.localized(in: locale),
                        isOn: $draft.useSltTimeZone,
                        summary: draft.useSltTimeZone
                            ? L10n.Shell.Calendar.sltTimeZoneName.localized(in: locale)
                            : L10n.Shell.Calendar.deviceLocalTimeZone.localized(in: locale)
                    )
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("calendar_composer_slt_toggle")

                    Picker(L10n.Shell.Calendar.reminder.key, selection: $draft.reminderMinutes) {
                        ForEach(CalendarEventDraft.reminderOptionsMinutes, id: \.self) { minutes in
                            Text(reminderLabel(minutes)).tag(minutes)
                        }
                    }
                    .frame(minHeight: 44)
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
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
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
                    let transferable = CalendarEventIcsTransferable(draft: draft)
                    if transferable.canExport {
                        ShareLink(
                            item: transferable,
                            preview: SharePreview(
                                draft.effectiveSummary,
                                image: Image(systemName: "calendar")
                            )
                        ) {
                            Label(L10n.Shell.Calendar.exportAndShare.key, systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityIdentifier("calendar_composer_share_button")
                    } else {
                        Button {} label: {
                            Label(L10n.Shell.Calendar.enterTitleToExport.key, systemImage: "calendar.badge.exclamationmark")
                                .frame(maxWidth: .infinity, minHeight: 44)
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
                    .frame(minHeight: 44)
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
                        .frame(minHeight: 44)
                }
            }
        }
        .accessibilityIdentifier("calendar_event_composer_view")
    }
}

// CalendarEventComposerView.swift — Standalone RFC 5545 `.ics` calendar
// invite composer (`MoreScreen.calendar`) backed by `GroupIcs` with native
// iOS sharing via `ShareLink`.

import SwiftUI

struct CalendarEventComposerView: View {
    @Environment(\.dismiss) private var dismiss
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
        if minutes < 60 { return "\(minutes) minutes" }
        if minutes % 60 == 0 {
            let hours = minutes / 60
            return hours == 1 ? "1 hour" : "\(hours) hours"
        }
        let hours = minutes / 60
        let rem = minutes % 60
        return "\(hours)h \(rem)m"
    }

    private func reminderLabel(_ minutes: Int?) -> String {
        guard let minutes else { return "None" }
        return "\(minutes) minutes before"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AccessibleLabeledTextField(
                        "Event title",
                        text: $draft.title,
                        accessibilityIdentifier: "calendar_composer_title_field"
                    )

                    DatePicker(
                        "Starts",
                        selection: $draft.startDate,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("calendar_composer_start_picker")

                    Picker("Duration", selection: $draft.durationMinutes) {
                        ForEach(CalendarEventDraft.durationOptionsMinutes, id: \.self) { minutes in
                            Text(durationLabel(minutes)).tag(minutes)
                        }
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("calendar_composer_duration_picker")

                    AccessibleSwitchRow(
                        title: "Use Second Life Time (SLT)",
                        isOn: $draft.useSltTimeZone,
                        summary: draft.useSltTimeZone
                            ? "America/Los_Angeles (SLT)"
                            : "Device local time zone"
                    )
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("calendar_composer_slt_toggle")

                    Picker("Reminder", selection: $draft.reminderMinutes) {
                        ForEach(CalendarEventDraft.reminderOptionsMinutes, id: \.self) { minutes in
                            Text(reminderLabel(minutes)).tag(minutes)
                        }
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("calendar_composer_reminder_picker")
                } header: {
                    Text(LocalizedStringKey("calendar.section.event_details"))
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    AccessibleLabeledTextField(
                        "Event location",
                        text: $draft.location,
                        prompt: "Location or secondlife:// SLurl",
                        accessibilityLabel: "Event location or SLurl",
                        accessibilityIdentifier: "calendar_composer_location_field"
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    if let slurl = currentRegionSlurl {
                        Button {
                            draft.location = slurl
                        } label: {
                            Label("Use Current Region SLurl", systemImage: "mappin.and.ellipse")
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .accessibilityIdentifier("calendar_composer_use_region_button")
                    }

                    AccessibleLabeledTextField(
                        "Description & notes (optional)",
                        text: $draft.notes,
                        axis: .vertical,
                        accessibilityIdentifier: "calendar_composer_notes_field"
                    )
                    .lineLimit(3 ... 6)
                } header: {
                    Text(LocalizedStringKey("calendar.section.location_notes"))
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
                            Label("Export & Share .ics Invite", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityIdentifier("calendar_composer_share_button")
                    } else {
                        Button {} label: {
                            Label("Enter an Event Title to Export", systemImage: "calendar.badge.exclamationmark")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .disabled(true)
                        .accessibilityIdentifier("calendar_composer_share_disabled_button")
                    }

                    HStack {
                        Text(LocalizedStringKey("calendar.field.filename"))
                        Spacer()
                        Text(draft.suggestedFileName)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(minHeight: 44)
                } header: {
                    Text(LocalizedStringKey("calendar.section.export"))
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text(LocalizedStringKey("calendar.export.footer"))
                        .linkpointFont(.footnote)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(MoreScreen.calendar.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: 44)
                }
            }
        }
        .accessibilityIdentifier("calendar_event_composer_view")
    }
}

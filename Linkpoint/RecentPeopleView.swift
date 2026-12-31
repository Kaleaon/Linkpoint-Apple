// Linkpoint for iOS — Recent People tab (`RecentPeopleView`).
//
// Displays recently encountered residents from `SocialChatStore.recentPeople`
// with shared search + Contact Set alias resolution, source filter chips,
// sort order selection, 30-second relative timestamp refresh, confirmed
// Clear All, quick row actions, and an adaptive detail sheet/panel reusing
// `ResidentSocialActionsSection` and `SocialChatStore.localContactsStore`.

import SwiftUI

struct RecentPeopleView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(ContactSetsStore.self) private var contactSetsStore

    @Binding var searchText: String
    let activeContactSet: ContactSet?
    let hideResidentNames: Bool

    @State private var filter: RecentPeopleFilter = .all
    @State private var sortOrder: RecentPeopleSort = .mostRecent
    @State private var selectedPersonId: UUID?
    @State private var confirmClearRecent = false
    @State private var nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)

    private var visibleRecent: [RecentPerson] {
        RecentPeopleFilterSortLogic.filterAndSort(
            people: socialChatStore.recentPeople,
            query: searchText,
            filter: filter,
            sort: sortOrder,
            knownNames: socialChatStore.cachedViewerUriAgentNames,
            aliases: contactSetsStore.aliases,
            activeContactSet: activeContactSet,
            hideResidentNames: hideResidentNames,
            residentFallback: L10n.Shell.Chat.residentFallback.localized(in: locale),
            aResidentFallback: L10n.Shell.People.aResidentFallback.localized(in: locale)
        )
    }

    private var selectedPerson: RecentPerson? {
        guard let selectedPersonId else { return nil }
        return socialChatStore.recentPeople.first { $0.id == selectedPersonId }
    }

    private var nearbyIds: Set<UUID> {
        Set(socialChatStore.nearbyResidents.map(\.id))
    }

    var body: some View {
        GeometryReader { proxy in
            let isExpanded = proxy.size.width >= 600
            if isExpanded, let activePerson = selectedPerson {
                HStack(spacing: 0) {
                    listColumn
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    RecentPersonDetailPanel(
                        person: activePerson,
                        hideResidentNames: hideResidentNames,
                        isNearby: nearbyIds.contains(activePerson.id),
                        nowMs: nowMs,
                        embeddedInSheet: false,
                        onClose: { selectedPersonId = nil }
                    )
                    .frame(width: max(300, proxy.size.width * 0.45))
                    .frame(maxHeight: .infinity)
                }
            } else {
                listColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .sheet(
                        item: Binding(
                            get: { isExpanded ? nil : selectedPerson },
                            set: { if $0 == nil { selectedPersonId = nil } }
                        )
                    ) { activePerson in
                        RecentPersonDetailPanel(
                            person: activePerson,
                            hideResidentNames: hideResidentNames,
                            isNearby: nearbyIds.contains(activePerson.id),
                            nowMs: nowMs,
                            embeddedInSheet: true,
                            onClose: { selectedPersonId = nil }
                        )
                    }
            }
        }
        .accessibilityIdentifier("recent_people_view")
        .confirmationDialog(
            AppLocalization.string("people.recent.clear_confirm.title", locale: locale),
            isPresented: $confirmClearRecent,
            titleVisibility: .visible
        ) {
            Button(
                AppLocalization.string("people.recent.clear_confirm.action", locale: locale),
                role: .destructive
            ) {
                selectedPersonId = nil
                socialChatStore.clearRecentPeople()
            }
            .accessibilityIdentifier("recent_people_clear_confirm_button")

            Button(L10n.Common.cancel.key, role: .cancel) {
                confirmClearRecent = false
            }
            .accessibilityIdentifier("recent_people_clear_cancel_button")
        } message: {
            Text(AppLocalization.string("people.recent.clear_confirm.message", locale: locale))
        }
        .task(id: socialChatStore.recentPeople.isEmpty) {
            nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
            guard !socialChatStore.recentPeople.isEmpty else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { break }
                nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
            }
        }
        .onChange(of: socialChatStore.recentPeople) { _, updated in
            if let selectedPersonId, !updated.contains(where: { $0.id == selectedPersonId }) {
                self.selectedPersonId = nil
            }
        }
    }

    private var listColumn: some View {
        VStack(spacing: 0) {
            controlsHeader
            Divider()
            if visibleRecent.isEmpty {
                emptyStateView
            } else {
                List {
                    ForEach(visibleRecent) { person in
                        recentPersonRow(person)
                    }
                }
                .listStyle(.plain)
                .linkpointFormSurface()
                .accessibilityIdentifier("recent_people_list")
            }
        }
    }

    private var controlsHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RecentPeopleFilter.allCases) { option in
                        let isSelected = filter == option
                        Button {
                            filter = option
                        } label: {
                            Text(AppLocalization.string(option.localizationKey, locale: locale))
                                .linkpointFont(.subheadline)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .tint(isSelected ? Color.accentColor : Color.secondary)
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                        .accessibilityIdentifier("recent_people_filter_\(option.id)")
                    }
                }
            }

            HStack(spacing: 8) {
                Menu {
                    ForEach(RecentPeopleSort.allCases) { option in
                        Button {
                            sortOrder = option
                        } label: {
                            if sortOrder == option {
                                Label(
                                    AppLocalization.string(option.localizationKey, locale: locale),
                                    systemImage: "checkmark"
                                )
                            } else {
                                Text(AppLocalization.string(option.localizationKey, locale: locale))
                            }
                        }
                        .accessibilityIdentifier("recent_people_sort_\(option.id)")
                    }
                } label: {
                    let activeSortLabel = AppLocalization.string(sortOrder.localizationKey, locale: locale)
                    Label(
                        AppLocalization.string(
                            "people.recent.sort.label",
                            locale: locale,
                            placeholders: ["sort": activeSortLabel]
                        ),
                        systemImage: "arrow.up.arrow.down"
                    )
                    .linkpointFont(.footnote)
                    .frame(minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("recent_people_sort_menu")

                Spacer(minLength: 8)

                Button(role: .destructive) {
                    confirmClearRecent = true
                } label: {
                    Text(AppLocalization.string("people.recent.clear_all", locale: locale))
                        .linkpointFont(.footnote)
                        .frame(minHeight: 48)
                }
                .buttonStyle(.bordered)
                .disabled(socialChatStore.recentPeople.isEmpty)
                .accessibilityIdentifier("recent_people_clear_all_button")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var emptyStateView: some View {
        let isFilteredEmpty = !socialChatStore.recentPeople.isEmpty
        return VStack(spacing: 12) {
            Spacer(minLength: 24)
            Text(
                AppLocalization.string(
                    isFilteredEmpty ? "people.recent.filtered_empty" : "people.recent.empty",
                    locale: locale
                )
            )
            .linkpointFont(.body)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)

            if isFilteredEmpty {
                Button {
                    searchText = ""
                    filter = .all
                } label: {
                    Text(AppLocalization.string("people.recent.reset_filters", locale: locale))
                        .linkpointFont(.subheadline)
                        .frame(minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("recent_people_reset_filters_button")
            }
            Spacer(minLength: 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("recent_people_empty_state")
    }

    private func recentPersonRow(_ person: RecentPerson) -> some View {
        let rawName = RecentPeopleFilterSortLogic.resolveRawName(
            for: person,
            knownNames: socialChatStore.cachedViewerUriAgentNames
        )
        let gridName = PeopleResidentFallbackPolicy.displayName(
            rawName ?? "",
            hideNames: hideResidentNames,
            residentFallback: L10n.Shell.Chat.residentFallback.localized(in: locale),
            aResidentFallback: L10n.Shell.People.aResidentFallback.localized(in: locale)
        )
        let displayName = contactSetsStore.displayName(
            for: person.id,
            gridName: gridName,
            hideResidentNames: hideResidentNames,
            fallback: L10n.Shell.Chat.residentFallback.localized(in: locale)
        )
        let subtitleGridName = hideResidentNames
            ? nil
            : contactSetsStore.secondaryGridName(for: person.id, gridName: gridName)
        let memberSets = contactSetsStore.sets(for: person.id)
        let isFriend = socialChatStore.isFriend(person.id)
        let isMuted = socialChatStore.isResidentMuted(person.id, name: gridName)
        let sourceText = AppLocalization.string(person.source.localizationKey, locale: locale)
        let relativeText = formattedRelativeTime(lastSeenAtMs: person.lastSeenAtMs)
        let subtitle = "\(sourceText) · \(relativeText)"
        let initials = RecentPeopleFilterSortLogic.initials(for: displayName)

        return HStack(spacing: 12) {
            Button {
                selectedPersonId = person.id
            } label: {
                HStack(spacing: 10) {
                    Text(verbatim: initials)
                        .linkpointFont(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(isMuted ? theme.extra.err.color : (isFriend ? Color.accentColor : Color.secondary))
                        .frame(width: 36, height: 36)
                        .background(
                            (isMuted ? theme.extra.err.color : (isFriend ? Color.accentColor : Color.secondary))
                                .opacity(0.16)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(displayName)
                                .linkpointFont(.body)
                                .fontWeight(.semibold)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(1)

                            if isMuted {
                                Text(AppLocalization.string("people.recent.status.muted", locale: locale))
                                    .fixedSize()
                                    .linkpointFont(.caption2)
                                    .foregroundStyle(theme.extra.err.color)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(theme.extra.err.color.opacity(0.16))
                                    .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                            } else if isFriend {
                                Text(AppLocalization.string("people.recent.status.friend", locale: locale))
                                    .fixedSize()
                                    .linkpointFont(.caption2)
                                    .foregroundStyle(Color.accentColor)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.18))
                                    .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                            }
                        }

                        HStack(spacing: 6) {
                            Text(verbatim: subtitle)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if let subtitleGridName {
                                Text(verbatim: "· \(subtitleGridName)")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }

                        ContactSetBadgesRow(sets: memberSets)
                    }
                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityLabel(
                L10n.Shell.Ui.openProfile.formatted(in: locale, ["v1": displayName, "v2": subtitle])
            )

            Button {
                socialChatStore.openIm(partnerId: person.id, partnerName: displayName)
            } label: {
                Image(systemName: "message.fill")
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .disabled(person.id == lifecycleStore.selfId)
            .accessibilityIdentifier(
                GroupRowAccessibilityPolicy.personIdentifier(
                    prefix: "recent_im_button",
                    personId: person.id.uuidString) ?? "")
            .accessibilityLabel(L10n.Shell.Ui.message.formatted(in: locale, ["v1": displayName]))

            Button {
                socialChatStore.openProfile(id: person.id, name: gridName)
            } label: {
                Image(systemName: "person.fill")
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier(
                GroupRowAccessibilityPolicy.personIdentifier(
                    prefix: "recent_profile_button",
                    personId: person.id.uuidString) ?? "")
            .accessibilityLabel(
                L10n.Shell.Ui.openProfile.formatted(in: locale, ["v1": displayName, "v2": sourceText])
            )

            ResidentSocialQuickMenu(
                residentId: person.id,
                residentName: displayName
            )
        }
        .accessibilityIdentifier(
            GroupRowAccessibilityPolicy.personIdentifier(
                prefix: "recent_person_row",
                personId: person.id.uuidString) ?? "")
    }

    private func formattedRelativeTime(lastSeenAtMs: Int64) -> String {
        guard let descriptor = RecentPeopleFilterSortLogic.relativeTimeDescriptor(
            lastSeenAtMs: lastSeenAtMs,
            nowMs: nowMs
        ) else {
            return "—"
        }
        if let count = descriptor.count {
            return AppLocalization.string(
                descriptor.localizationKey,
                locale: locale,
                placeholders: ["count": "\(count)"]
            )
        }
        return AppLocalization.string(descriptor.localizationKey, locale: locale)
    }
}

private struct RecentPersonDetailPanel: View {
    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(ContactSetsStore.self) private var contactSetsStore

    let person: RecentPerson
    let hideResidentNames: Bool
    let isNearby: Bool
    let nowMs: Int64
    let embeddedInSheet: Bool
    let onClose: () -> Void

    private var rawName: String? {
        RecentPeopleFilterSortLogic.resolveRawName(
            for: person,
            knownNames: socialChatStore.cachedViewerUriAgentNames
        )
    }

    private var gridName: String {
        PeopleResidentFallbackPolicy.displayName(
            rawName ?? "",
            hideNames: hideResidentNames,
            residentFallback: L10n.Shell.Chat.residentFallback.localized(in: locale),
            aResidentFallback: L10n.Shell.People.aResidentFallback.localized(in: locale)
        )
    }

    private var displayName: String {
        contactSetsStore.displayName(
            for: person.id,
            gridName: gridName,
            hideResidentNames: hideResidentNames,
            fallback: L10n.Shell.Chat.residentFallback.localized(in: locale)
        )
    }

    private var isSelf: Bool {
        person.id == lifecycleStore.selfId
    }

    private var isSavedContact: Bool {
        socialChatStore.localContactsStore.contacts.contains { $0.parsedResidentUUID == person.id }
    }

    private var detailSubtitle: String {
        var parts: [String] = [
            AppLocalization.string(person.source.localizationKey, locale: locale),
            formattedRelativeTime(lastSeenAtMs: person.lastSeenAtMs),
        ]
        if !isNearby, person.source != .leftRegion {
            parts.append(AppLocalization.string("people.recent.source.left_region", locale: locale))
        }
        if socialChatStore.isResidentMuted(person.id, name: gridName) {
            parts.append(AppLocalization.string("people.recent.status.muted", locale: locale))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        let content = ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !embeddedInSheet {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(displayName)
                                .linkpointFont(.headline)
                            Text(verbatim: detailSubtitle)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button {
                            onClose()
                        } label: {
                            Image(systemName: "xmark")
                                .frame(minWidth: 48, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(L10n.Common.close.key)
                        .accessibilityIdentifier("recent_detail_close_button")
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(displayName)
                            .linkpointFont(.headline)
                        Text(verbatim: detailSubtitle)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        onClose()
                        socialChatStore.openIm(partnerId: person.id, partnerName: displayName)
                    } label: {
                        Label(
                            AppLocalization.string("people.recent.action.send_im", locale: locale),
                            systemImage: "message.fill"
                        )
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isSelf)
                    .accessibilityLabel(L10n.Shell.Ui.message.formatted(in: locale, ["v1": displayName]))
                    .accessibilityIdentifier("recent_detail_im_button")

                    Button {
                        onClose()
                        socialChatStore.openProfile(id: person.id, name: gridName)
                    } label: {
                        Label(
                            AppLocalization.string("people.recent.action.view_profile", locale: locale),
                            systemImage: "person.fill"
                        )
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(
                        L10n.Shell.Ui.openProfile.formatted(in: locale, ["v1": displayName, "v2": detailSubtitle])
                    )
                    .accessibilityIdentifier("recent_detail_profile_button")

                    Button {
                        guard !isSavedContact else { return }
                        let contactName = (rawName?.isEmpty == false ? rawName : nil) ?? displayName
                        _ = socialChatStore.localContactsStore.add(
                            name: contactName,
                            residentUUID: person.id.uuidString.lowercased()
                        )
                    } label: {
                        Label(
                            AppLocalization.string(
                                isSavedContact
                                    ? "people.recent.action.saved_contact"
                                    : "people.recent.action.save_contact",
                                locale: locale
                            ),
                            systemImage: isSavedContact ? "bookmark.fill" : "bookmark"
                        )
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isSavedContact || (rawName ?? "").isEmpty)
                    .accessibilityIdentifier("recent_detail_save_contact_button")
                }

                Divider()

                ResidentSocialActionsSection(
                    residentId: person.id,
                    residentName: gridName,
                    isSelf: isSelf
                )
            }
            .padding(16)
        }
        .accessibilityIdentifier("recent_person_detail_panel")

        if embeddedInSheet {
            content
                .linkpointSheetChrome(
                    title: AppLocalization.string("people.recent.detail.title", locale: locale),
                    embeddedInNavigationStack: true,
                    showsDismissButton: true
                )
        } else {
            content
        }
    }

    private func formattedRelativeTime(lastSeenAtMs: Int64) -> String {
        guard let descriptor = RecentPeopleFilterSortLogic.relativeTimeDescriptor(
            lastSeenAtMs: lastSeenAtMs,
            nowMs: nowMs
        ) else {
            return "—"
        }
        if let count = descriptor.count {
            return AppLocalization.string(
                descriptor.localizationKey,
                locale: locale,
                placeholders: ["count": "\(count)"]
            )
        }
        return AppLocalization.string(descriptor.localizationKey, locale: locale)
    }
}

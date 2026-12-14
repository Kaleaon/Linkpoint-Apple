// GridSearchView.swift — Grid directory search (Places, People, Events, Groups)
// and inspector sheets with MapSearchTeleportPolicy teleport & group join fee confirmation.

import SwiftUI

/// Destination view for `MoreScreen.gridSearch` and the World Map search toolbar button.
struct GridSearchView: View {
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: GridSearchTab = .places
    @State private var queryText = ""
    @State private var activeInspector: GridSearchInspectorSelection?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                tabPicker
                searchBar
                if let status = teleportStore.gridSearchStatusMessage, !status.isEmpty {
                    Text(status)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                }
                resultsContent
            }
            .padding(.top, 8)
            .background(theme.scheme.background.color)
            .navigationTitle("Grid Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .sheet(item: $activeInspector) { selection in
                GridSearchInspectorSheet(selection: selection)
            }
            .onAppear {
                teleportStore.performGridSearch(tab: selectedTab, query: queryText)
            }
            .onChange(of: selectedTab) { _, nextTab in
                teleportStore.performGridSearch(tab: nextTab, query: queryText)
            }
        }
    }

    // MARK: - Tabs & search input

    private var tabPicker: some View {
        ThemedSegmentedSubViewBar(
            entries: GridSearchTab.allCases.map {
                SubViewEntry(id: $0.rawValue, label: $0.title)
            },
            selectedId: selectedTab.rawValue,
            onSelect: { id in
                if let next = GridSearchTab(rawValue: id) {
                    selectedTab = next
                }
            },
            hideOnLcars: true,
            isLcarsPack: theme.layout.navChrome == .lcarsSplitFrame,
            uppercaseHeaders: theme.layout.uppercaseHeaders
        )
        .padding(.horizontal, 12)
        .accessibilityLabel("Grid search category: Places, People, Events, or Groups")
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            TextField(selectedTab.placeholder, text: $queryText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit {
                    teleportStore.performGridSearch(tab: selectedTab, query: queryText)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel(selectedTab.placeholder)

            if !queryText.isEmpty {
                Button {
                    queryText = ""
                    teleportStore.performGridSearch(tab: selectedTab, query: "")
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search text")
            }

            Button("Search") {
                teleportStore.performGridSearch(tab: selectedTab, query: queryText)
            }
            .buttonStyle(.borderedProminent)
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("Search \(selectedTab.title)")
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Results list

    @ViewBuilder
    private var resultsContent: some View {
        if teleportStore.gridSearchLoading {
            AccessibleLoadingStateView("Searching \(selectedTab.title.lowercased())…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                switch selectedTab {
                case .places:
                    if teleportStore.gridSearchResults.places.isEmpty {
                        emptyStateRow("No places found. Try a region or parcel name.")
                    } else {
                        ForEach(teleportStore.gridSearchResults.places) { place in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(place.name)
                                        .linkpointFont(.headline)
                                    Text("\(place.simName) · \(place.directoryCoords.maturityLabel)")
                                        .linkpointFont(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                SearchResultActionButton(label: "Details") {
                                    activeInspector = .place(place)
                                }
                            }
                            .frame(minHeight: SearchActionsPolicy.actionMinHeightPt)
                            .contentShape(Rectangle())
                            .onTapGesture { activeInspector = .place(place) }
                            .accessibilityLabel(GridSearchAccessibility.placeLabel(place))
                        }
                    }

                case .people:
                    if teleportStore.gridSearchResults.people.isEmpty {
                        emptyStateRow("No residents found. Try another name.")
                    } else {
                        ForEach(teleportStore.gridSearchResults.people) { person in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(person.displayName)
                                        .linkpointFont(.headline)
                                    Text(person.isOnline ? "Online" : "Offline")
                                        .linkpointFont(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if person.isFriend {
                                    Text(LocalizedStringKey("radar.badge.friend"))
                                        .linkpointFont(.caption)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(.quaternary, in: Capsule())
                                }
                                SearchResultActionButton(label: "Details") {
                                    activeInspector = .person(person)
                                }
                            }
                            .frame(minHeight: SearchActionsPolicy.actionMinHeightPt)
                            .contentShape(Rectangle())
                            .onTapGesture { activeInspector = .person(person) }
                            .accessibilityLabel(GridSearchAccessibility.personLabel(person))
                        }
                    }

                case .events:
                    if teleportStore.gridSearchResults.events.isEmpty {
                        emptyStateRow("No events found. Try another topic or region.")
                    } else {
                        ForEach(teleportStore.gridSearchResults.events) { event in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(event.name)
                                        .linkpointFont(.headline)
                                    Text("\(event.category) · \(event.simName) · \(event.directoryCoords.maturityLabel)")
                                        .linkpointFont(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                SearchResultActionButton(label: "Details") {
                                    activeInspector = .event(event)
                                }
                            }
                            .frame(minHeight: SearchActionsPolicy.actionMinHeightPt)
                            .contentShape(Rectangle())
                            .onTapGesture { activeInspector = .event(event) }
                            .accessibilityLabel(GridSearchAccessibility.eventLabel(event))
                        }
                    }

                case .groups:
                    if teleportStore.gridSearchResults.groups.isEmpty {
                        emptyStateRow("No groups found. Try another group name.")
                    } else {
                        ForEach(teleportStore.gridSearchResults.groups) { group in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(group.name)
                                        .linkpointFont(.headline)
                                    Text("\(group.memberCount) members · \(group.openEnrollment ? (group.membershipFee > 0 ? "L$ \(group.membershipFee) fee" : "Free to join") : "Invite only")")
                                        .linkpointFont(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if group.isMember {
                                    Text(LocalizedStringKey("grid_search.badge.member"))
                                        .linkpointFont(.caption)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(.quaternary, in: Capsule())
                                }
                                SearchResultActionButton(label: "Inspect") {
                                    activeInspector = .group(group)
                                }
                            }
                            .frame(minHeight: SearchActionsPolicy.actionMinHeightPt)
                            .contentShape(Rectangle())
                            .onTapGesture { activeInspector = .group(group) }
                            .accessibilityLabel(GridSearchAccessibility.groupLabel(group))
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    private func emptyStateRow(_ message: String) -> some View {
        Text(message)
            .linkpointFont(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.vertical, 12)
    }
}

// MARK: - Inspector sheet

/// Detail inspector sheet for a Place, Person, Event, or Group search result.
struct GridSearchInspectorSheet: View {
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @EnvironmentObject private var navigation: NavigationCoordinator
    @Environment(\.dismiss) private var dismiss

    let selection: GridSearchInspectorSelection

    @State private var feedbackMessage: String?
    @State private var needsFeeConfirmation = false
    @State private var joinedGroupIds: Set<UUID> = []

    var body: some View {
        switch selection {
        case .group(let group):
            groupModalView(group)
        case .place, .person, .event:
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch selection {
                        case .place(let place):
                            placeInspector(place)
                        case .person(let person):
                            personInspector(person)
                        case .event(let event):
                            eventInspector(event)
                        case .group:
                            EmptyView()
                        }

                        if let feedbackMessage {
                            Text(feedbackMessage)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Status: \(feedbackMessage)")
                        }
                    }
                    .padding()
                }
                .navigationTitle(inspectorTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Close") { dismiss() }
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
            }
            .accessibilityIdentifier(inspectorDialogTag)
        }
    }

    private var inspectorTitle: String {
        switch selection {
        case .place: return "Place Details"
        case .person: return "Resident Details"
        case .event: return "Event Details"
        case .group: return "Group Details"
        }
    }

    private var inspectorDialogTag: String {
        switch selection {
        case .place: return SearchActionsPolicy.placeDialogTag
        case .event: return SearchActionsPolicy.eventDialogTag
        case .group: return SearchActionsPolicy.groupDialogTag
        case .person: return "grid_search_person_dialog"
        }
    }

    // MARK: - Place inspector

    private func placeInspector(_ place: GridSearchPlaceResult) -> some View {
        let coords = place.directoryCoords
        let route = SearchActionsPolicy.dialogTeleportRoute(
            name: place.name,
            simName: place.simName,
            coords: coords
        )
        return VStack(alignment: .leading, spacing: 12) {
            Text(place.name)
                .linkpointFont(.title2, weight: .semibold)
                .linkpointHeading(.h2)
            if !place.description.isEmpty {
                Text(place.description)
                    .linkpointFont(.body)
            }
            LabeledContent("Region", value: place.simName.isEmpty ? "Unknown" : place.simName)
            LabeledContent("Rating", value: coords.maturityLabel)
            LabeledContent(
                "Landing Point",
                value: "\(Int(coords.localX)), \(Int(coords.localY)), \(Int(coords.localZ))"
            )
            if place.area > 0 {
                LabeledContent("Area", value: "\(place.area) m²")
            }

            Button("Teleport to Place") {
                navigation.teleportFromInspector(name: place.name, simName: place.simName, coords: coords)
                if let failure = navigation.inspectorError {
                    feedbackMessage = failure
                } else {
                    dismiss()
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: .infinity, minHeight: SearchActionsPolicy.actionMinHeightPt)
            .disabled(route == .none || !teleportStore.isSessionConnected)
            .accessibilityIdentifier(SearchActionsPolicy.placeTeleportTag)
            .accessibilityLabel("Teleport to \(place.name) in \(place.simName)")
        }
    }

    // MARK: - Person inspector

    private func personInspector(_ person: GridSearchPersonResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(person.displayName)
                .linkpointFont(.title2, weight: .semibold)
                .linkpointHeading(.h2)
            if !person.username.isEmpty && person.username != person.displayName {
                LabeledContent("Username", value: person.username)
            }
            LabeledContent("Status", value: person.isOnline ? "Online" : "Offline")
            LabeledContent("Relationship", value: person.isFriend ? "Friend" : "Resident")
            if !person.about.isEmpty {
                Text(person.about)
                    .linkpointFont(.body)
            }
            if let uuid = UUID(uuidString: person.id) {
                Button("View Profile") {
                    socialChatStore.openProfile(id: uuid, name: person.displayName)
                    dismiss()
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: SearchActionsPolicy.actionMinHeightPt)
                .accessibilityLabel("View profile for \(person.displayName)")
            }
        }
    }

    // MARK: - Event inspector

    private func eventInspector(_ event: GridSearchEventResult) -> some View {
        let coords = event.directoryCoords
        let route = SearchActionsPolicy.dialogTeleportRoute(
            name: event.name,
            simName: event.simName,
            coords: coords
        )
        return VStack(alignment: .leading, spacing: 12) {
            Text(event.name)
                .linkpointFont(.title2, weight: .semibold)
                .linkpointHeading(.h2)
            if !event.description.isEmpty {
                Text(event.description)
                    .linkpointFont(.body)
            }
            LabeledContent("Category", value: event.category)
            if !event.dateText.isEmpty {
                LabeledContent("Time", value: event.dateText)
            }
            LabeledContent("Duration", value: "\(event.durationMinutes) min")
            LabeledContent("Region", value: event.simName.isEmpty ? "Unknown" : event.simName)
            LabeledContent("Rating", value: coords.maturityLabel)
            if event.coverAmount > 0 {
                LabeledContent("Cover Charge", value: "L$ \(event.coverAmount)")
            }

            Button("Teleport to Event") {
                navigation.teleportFromInspector(name: event.name, simName: event.simName, coords: coords)
                if let failure = navigation.inspectorError {
                    feedbackMessage = failure
                } else {
                    dismiss()
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: .infinity, minHeight: SearchActionsPolicy.actionMinHeightPt)
            .disabled(route == .none || !teleportStore.isSessionConnected)
            .accessibilityIdentifier(SearchActionsPolicy.eventTeleportTag)
            .accessibilityLabel("Teleport to event \(event.name) in \(event.simName)")
        }
    }

    // MARK: - Group inspector (`GridSearchGroupModalView`)

    private func groupModalView(_ group: GridSearchGroupResult) -> some View {
        let profile = group.toModalProfile()
        let isMember = group.isMember
            || joinedGroupIds.contains(group.id)
            || socialChatStore.groupMemberships.contains(where: { $0.id == group.id })
        return GridSearchGroupModalView(
            profile: profile,
            isMember: isMember,
            needsFeeConfirmation: needsFeeConfirmation,
            founderKnownName: group.founderName,
            onFounderProfile: { founderId, founderName in
                socialChatStore.openProfile(id: founderId, name: founderName)
                dismiss()
            },
            onJoin: {
                if GridSearchGroupJoinPolicy.requiresFeeConfirmation(
                    openEnrollment: group.openEnrollment,
                    membershipFee: group.membershipFee,
                    isMember: isMember
                ) {
                    needsFeeConfirmation = true
                } else {
                    performJoinGroup(group, profile: profile)
                }
            },
            onConfirmJoin: {
                needsFeeConfirmation = false
                performJoinGroup(group, profile: profile)
            },
            onCancelFeeConfirmation: {
                needsFeeConfirmation = false
            },
            onActivateTag: {
                teleportStore.activateGroupTag(groupId: group.id, name: group.name) { ok, message in
                    feedbackMessage = ok
                        ? SearchActionsPolicy.activatedTagMessage(profile)
                        : message
                }
            },
            onGroupChat: {
                socialChatStore.openGroupChat(groupId: group.id)
                feedbackMessage = SearchActionsPolicy.groupChatStartedMessage(profile)
            },
            onDismiss: {
                dismiss()
            },
            statusMessage: feedbackMessage
        )
    }

    private func performJoinGroup(
        _ group: GridSearchGroupResult,
        profile: SearchActionsPolicy.GroupModalProfile
    ) {
        teleportStore.joinDirectoryGroup(groupId: group.id, name: group.name) { success, message in
            if success {
                joinedGroupIds.insert(group.id)
            }
            feedbackMessage = message ?? SearchActionsPolicy.joinResultMessage(profile, ok: success)
        }
    }
}

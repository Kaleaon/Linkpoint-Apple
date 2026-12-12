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
        Picker("Search Category", selection: $selectedTab) {
            ForEach(GridSearchTab.allCases) { tab in
                Text(tab.title).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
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
            ProgressView("Searching \(selectedTab.title.lowercased())…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                switch selectedTab {
                case .places:
                    if teleportStore.gridSearchResults.places.isEmpty {
                        emptyStateRow("No places found. Try a region or parcel name.")
                    } else {
                        ForEach(teleportStore.gridSearchResults.places) { place in
                            Button {
                                activeInspector = .place(place)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(place.name)
                                        .linkpointFont(.headline)
                                    Text("\(place.simName) · \(place.directoryCoords.maturityLabel)")
                                        .linkpointFont(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                            .accessibilityLabel(GridSearchAccessibility.placeLabel(place))
                        }
                    }

                case .people:
                    if teleportStore.gridSearchResults.people.isEmpty {
                        emptyStateRow("No residents found. Try another name.")
                    } else {
                        ForEach(teleportStore.gridSearchResults.people) { person in
                            Button {
                                activeInspector = .person(person)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(person.displayName)
                                            .linkpointFont(.headline)
                                        Text(person.isOnline ? "Online" : "Offline")
                                            .linkpointFont(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if person.isFriend {
                                        Text("Friend")
                                            .linkpointFont(.caption)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(.quaternary, in: Capsule())
                                    }
                                }
                                .frame(minHeight: 44)
                            }
                            .accessibilityLabel(GridSearchAccessibility.personLabel(person))
                        }
                    }

                case .events:
                    if teleportStore.gridSearchResults.events.isEmpty {
                        emptyStateRow("No events found. Try another topic or region.")
                    } else {
                        ForEach(teleportStore.gridSearchResults.events) { event in
                            Button {
                                activeInspector = .event(event)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(event.name)
                                        .linkpointFont(.headline)
                                    Text("\(event.category) · \(event.simName) · \(event.directoryCoords.maturityLabel)")
                                        .linkpointFont(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                            .accessibilityLabel(GridSearchAccessibility.eventLabel(event))
                        }
                    }

                case .groups:
                    if teleportStore.gridSearchResults.groups.isEmpty {
                        emptyStateRow("No groups found. Try another group name.")
                    } else {
                        ForEach(teleportStore.gridSearchResults.groups) { group in
                            Button {
                                activeInspector = .group(group)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(group.name)
                                            .linkpointFont(.headline)
                                        Text("\(group.memberCount) members · \(group.openEnrollment ? (group.membershipFee > 0 ? "L$ \(group.membershipFee) fee" : "Free to join") : "Invite only")")
                                            .linkpointFont(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if group.isMember {
                                        Text("Member")
                                            .linkpointFont(.caption)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(.quaternary, in: Capsule())
                                    }
                                }
                                .frame(minHeight: 44)
                            }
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
    @State private var confirmFeeGroup: GridSearchGroupResult?

    var body: some View {
        if case .group(let group) = selection {
            GridSearchGroupModalView(
                profile: socialChatStore.makeGroupModalProfile(
                    name: group.name,
                    memberCount: group.memberCount,
                    openEnrollment: group.openEnrollment,
                    membershipFee: group.membershipFee,
                    charter: group.charter
                ),
                isMember: group.isMember,
                needsFeeConfirmation: confirmFeeGroup?.id == group.id,
                founderKnownName: nil,
                onFounderProfile: { founderId, name in
                    socialChatStore.openProfile(id: founderId, name: name)
                    dismiss()
                },
                onJoin: {
                    if GridSearchGroupJoinPolicy.requiresFeeConfirmation(
                        openEnrollment: group.openEnrollment,
                        membershipFee: group.membershipFee,
                        isMember: group.isMember
                    ) {
                        confirmFeeGroup = group
                    } else {
                        performJoinGroup(group)
                    }
                },
                onConfirmJoin: {
                    confirmFeeGroup = nil
                    performJoinGroup(group)
                },
                onCancelFeeConfirmation: {
                    confirmFeeGroup = nil
                },
                onActivateTag: {
                    feedbackMessage = "Group tag activation requires live group role protocol support."
                },
                onGroupChat: {
                    socialChatStore.openGroupChat(groupId: group.id)
                    dismiss()
                },
                onDismiss: { dismiss() }
            )
        } else {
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
                        case .group(let group):
                            groupInspector(group)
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

    // MARK: - Place inspector

    private func placeInspector(_ place: GridSearchPlaceResult) -> some View {
        let coords = place.directoryCoords
        let teleport = place.inspectorTeleport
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
            .disabled(teleport == .unavailable || !teleportStore.isSessionConnected)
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
        }
    }

    // MARK: - Event inspector

    private func eventInspector(_ event: GridSearchEventResult) -> some View {
        let coords = event.directoryCoords
        let teleport = event.inspectorTeleport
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
            .disabled(teleport == .unavailable || !teleportStore.isSessionConnected)
            .accessibilityIdentifier(SearchActionsPolicy.eventTeleportTag)
            .accessibilityLabel("Teleport to event \(event.name) in \(event.simName)")
        }
    }

    // MARK: - Group inspector

    private func groupInspector(_ group: GridSearchGroupResult) -> some View {
        let canJoin = GridSearchGroupJoinPolicy.canJoin(
            openEnrollment: group.openEnrollment,
            isMember: group.isMember
        )
        return VStack(alignment: .leading, spacing: 12) {
            Text(group.name)
                .linkpointFont(.title2, weight: .semibold)
                .linkpointHeading(.h2)
            if !group.charter.isEmpty {
                Text(group.charter)
                    .linkpointFont(.body)
            }
            LabeledContent("Members", value: "\(group.memberCount)")
            LabeledContent("Enrollment", value: group.openEnrollment ? "Open" : "Invite only")
            LabeledContent("Join Fee", value: group.membershipFee > 0 ? "L$ \(group.membershipFee)" : "Free")

            Button(group.isMember ? "Already a Member" : "Join Group") {
                if GridSearchGroupJoinPolicy.requiresFeeConfirmation(
                    openEnrollment: group.openEnrollment,
                    membershipFee: group.membershipFee,
                    isMember: group.isMember
                ) {
                    confirmFeeGroup = group
                } else {
                    performJoinGroup(group)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: .infinity, minHeight: 44)
            .disabled(!canJoin || !teleportStore.isSessionConnected)
            .accessibilityLabel(
                group.isMember
                    ? "Already a member of \(group.name)"
                    : "Join group \(group.name)\(group.membershipFee > 0 ? ", fee L$ \(group.membershipFee)" : "")"
            )
        }
    }

    private func performJoinGroup(_ group: GridSearchGroupResult) {
        teleportStore.joinDirectoryGroup(groupId: group.id, name: group.name) { success, message in
            feedbackMessage = message ?? (success ? "Joined \(group.name)" : "Could not join group")
        }
    }
}

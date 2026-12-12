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
                switch selection {
                case .group(let group):
                    GridSearchGroupModalHost(
                        group: group,
                        onDismiss: { activeInspector = nil }
                    )
                case .place, .person, .event:
                    GridSearchInspectorSheet(selection: selection)
                }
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
                                    Text("Friend")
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
                                    Text("Member")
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
    @EnvironmentObject private var navigation: NavigationCoordinator
    @Environment(\.dismiss) private var dismiss

    let selection: GridSearchInspectorSelection

    @State private var feedbackMessage: String?
    @State private var confirmFeeGroup: GridSearchGroupResult?

    var body: some View {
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
            .alert(
                "Confirm Group Enrollment Fee",
                isPresented: Binding(
                    get: { confirmFeeGroup != nil },
                    set: { if !$0 { confirmFeeGroup = nil } }
                ),
                presenting: confirmFeeGroup
            ) { group in
                Button("Cancel", role: .cancel) {
                    confirmFeeGroup = nil
                }
                Button("Pay L$ \(group.membershipFee) & Join") {
                    confirmFeeGroup = nil
                    performJoinGroup(group)
                }
            } message: { group in
                Text(GridSearchGroupJoinPolicy.joinFeePrompt(
                    groupName: group.name,
                    membershipFee: group.membershipFee
                ))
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
            .frame(maxWidth: .infinity, minHeight: 44)
            .disabled(teleport == .unavailable || !teleportStore.isSessionConnected)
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
            .frame(maxWidth: .infinity, minHeight: 44)
            .disabled(teleport == .unavailable || !teleportStore.isSessionConnected)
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

// MARK: - Group modal host (`GridSearchGroupModalView`)

/// Bridges a live `GridSearchGroupResult` to `GridSearchGroupModalView`,
/// wiring fee confirmation, founder profile routing, group chat, and
/// join callbacks without faking unavailable bridge verbs.
private struct GridSearchGroupModalHost: View {
    let group: GridSearchGroupResult
    let onDismiss: () -> Void

    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SocialChatStore.self) private var socialChatStore

    @State private var needsFeeConfirmation = false
    @State private var statusFeedback: String?

    private var isMember: Bool {
        group.isMember || socialChatStore.groupMemberships.contains(where: { $0.id == group.id })
    }

    private var modalProfile: SearchActionsPolicy.GroupModalProfile {
        SearchActionsPolicy.GroupModalProfile(
            name: group.name,
            memberCount: group.memberCount,
            roleCount: 0,
            openEnrollment: group.openEnrollment,
            membershipFee: group.membershipFee,
            charter: group.charter,
            memberTitle: "",
            insigniaId: nil,
            founderId: nil
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            GridSearchGroupModalView(
                profile: modalProfile,
                isMember: isMember,
                needsFeeConfirmation: needsFeeConfirmation,
                founderKnownName: nil,
                onFounderProfile: { founderId, name in
                    onDismiss()
                    socialChatStore.openProfile(id: founderId, name: name)
                },
                onJoin: {
                    if GridSearchGroupJoinPolicy.requiresFeeConfirmation(
                        openEnrollment: group.openEnrollment,
                        membershipFee: group.membershipFee,
                        isMember: isMember
                    ) {
                        needsFeeConfirmation = true
                    } else {
                        performJoin()
                    }
                },
                onConfirmJoin: {
                    needsFeeConfirmation = false
                    performJoin()
                },
                onCancelFeeConfirmation: {
                    needsFeeConfirmation = false
                },
                onActivateTag: {
                    statusFeedback = "Activating group title tags requires pending linkpoint_base group-tag support in this build."
                },
                onGroupChat: {
                    socialChatStore.openGroupChat(groupId: group.id)
                    onDismiss()
                },
                onDismiss: onDismiss
            )

            if let statusFeedback {
                Text(statusFeedback)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .linkpointPoliteStatus(statusFeedback)
            }
        }
        .linkpointScreenSurface()
    }

    private func performJoin() {
        teleportStore.joinDirectoryGroup(groupId: group.id, name: group.name) { success, message in
            statusFeedback = message ?? SearchActionsPolicy.joinResultMessage(modalProfile, ok: success)
        }
    }
}

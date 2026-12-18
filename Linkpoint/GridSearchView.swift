// GridSearchView.swift — Grid directory search (Places, People, Events, Groups)
// and inspector sheets with MapSearchTeleportPolicy teleport & group join fee confirmation.

import SwiftUI

/// Destination view for `MoreScreen.gridSearch` and the World Map search toolbar button.
struct GridSearchView: View {
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedTab: GridSearchTab = .places
    @State private var queryText = ""
    @State private var activeInspector: GridSearchInspectorSelection?
    @State private var searchSnapshot = GridSearchSnapshot571(tab: .places)
    @State private var searchQueryCounter = 0

    private var policyTab: GridSearchTab571 {
        switch selectedTab {
        case .places: return .places
        case .people: return .people
        case .events: return .events
        case .groups: return .groups
        }
    }

    private var containerIdentifierPrefix: String {
        switch selectedTab {
        case .places: return "grid_search_places"
        case .people: return "grid_search_people"
        case .events: return "grid_search_events"
        case .groups: return "grid_search_groups"
        }
    }

    private func triggerSearch(tab: GridSearchTab, query: String) {
        searchQueryCounter += 1
        let tab571: GridSearchTab571
        switch tab {
        case .places: tab571 = .places
        case .people: tab571 = .people
        case .events: tab571 = .events
        case .groups: tab571 = .groups
        }
        searchSnapshot = GridSearchSnapshot571(tab: tab571).startingSearch(queryID: searchQueryCounter)
        teleportStore.performGridSearch(tab: tab, query: query)
    }

    var body: some View {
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
        .sheet(item: $activeInspector) { selection in
            GridSearchInspectorSheet(selection: selection)
        }
        .onAppear {
            triggerSearch(tab: selectedTab, query: queryText)
        }
        .onChange(of: selectedTab) { _, nextTab in
            triggerSearch(tab: nextTab, query: queryText)
        }
        .onChange(of: teleportStore.gridSearchLoading) { _, isLoading in
            if !isLoading {
                searchSnapshot = searchSnapshot.applyingReply()
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: AppLocalization.string(.searchTitle, locale: locale),
            dismissLabel: L10n.Shell.Common.done
        )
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
        .accessibilityLabel(AppLocalization.string(.searchCategoryA11y, locale: locale))
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            TextField(selectedTab.placeholder, text: $queryText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit {
                    triggerSearch(tab: selectedTab, query: queryText)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel(selectedTab.placeholder)

            if !queryText.isEmpty {
                Button {
                    queryText = ""
                    triggerSearch(tab: selectedTab, query: "")
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppLocalization.string(.searchClearTextA11y, locale: locale))
            }

            Button(AppLocalization.string(.commonSearch, locale: locale)) {
                triggerSearch(tab: selectedTab, query: queryText)
            }
            .buttonStyle(.borderedProminent)
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel(
                AppLocalization.string(
                    .searchTabButtonA11y,
                    locale: locale,
                    placeholders: ["name": selectedTab.title]
                )
            )
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Results list

    @ViewBuilder
    private var resultsContent: some View {
        let effectiveSnapshot = GridSearchSnapshot571(
            tab: policyTab,
            searching: teleportStore.gridSearchLoading,
            hasSearched: searchSnapshot.hasSearched,
            timedOut: searchSnapshot.timedOut,
            queryID: searchSnapshot.queryID
        )
        let currentItemCount: Int = {
            switch selectedTab {
            case .places: return teleportStore.gridSearchResults.places.count
            case .people: return teleportStore.gridSearchResults.people.count
            case .events: return teleportStore.gridSearchResults.events.count
            case .groups: return teleportStore.gridSearchResults.groups.count
            }
        }()
        let loadState = resolveGridSearchLoadState571(
            snapshot: effectiveSnapshot,
            tab: policyTab,
            items: Array(repeating: 0, count: currentItemCount)
        )
        let presentationPlan = asyncLoadPresentationPlan571(
            kind: loadState.kind,
            hasRetryHandler: true,
            sceneIsActive: scenePhase == .active,
            reduceMotion: reduceMotion
        )
        let containerId = AsyncStateFeedbackPolicy.containerIdentifier(
            prefix: containerIdentifierPrefix,
            kind: loadState.kind
        )

        if case .loading = loadState {
            AccessibleLoadingStateView(
                AppLocalization.string(
                    .searchSearchingProgress,
                    locale: locale,
                    placeholders: ["name": selectedTab.title.lowercased()]
                )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier(containerId ?? "\(containerIdentifierPrefix)_loading")
        } else if case .timedOut(let msg) = loadState {
            VStack(spacing: 12) {
                if let symbol = presentationPlan.symbolName {
                    Image(systemName: symbol)
                        .linkpointFont(.title2)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                Text(AsyncStateFeedbackPolicy.resolveMessage(
                    primary: msg,
                    override: nil,
                    fallback: AsyncStateFeedbackPolicy.englishDefaults["grid_search_timed_out"] ?? ""
                ))
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                if presentationPlan.showsRetry {
                    Button(L10n.Common.retry.key) {
                        triggerSearch(tab: selectedTab, query: queryText)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: presentationPlan.minimumTouchTargetPoints)
                    .accessibilityIdentifier("\(containerIdentifierPrefix)_retry")
                }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier(containerId ?? "\(containerIdentifierPrefix)_timeout")
        } else {
            List {
                switch selectedTab {
                case .places:
                    if teleportStore.gridSearchResults.places.isEmpty {
                        emptyStateRow(AppLocalization.string(.searchEmptyPlaces, locale: locale))
                    } else {
                        ForEach(teleportStore.gridSearchResults.places) { place in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(place.name)
                                        .linkpointFont(.headline)
                                    Text(place.rowSubtitle)
                                        .linkpointFont(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                SearchResultActionButton(label: AppLocalization.string(.commonDetails, locale: locale)) {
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
                        emptyStateRow(AppLocalization.string(.searchEmptyPeople, locale: locale))
                    } else {
                        ForEach(teleportStore.gridSearchResults.people) { person in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(person.displayName)
                                        .linkpointFont(.headline)
                                    Text(
                                        AppLocalization.string(
                                            person.isOnline ? .commonOnline : .commonOffline,
                                            locale: locale
                                        )
                                    )
                                    .linkpointFont(.subheadline)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if person.isFriend {
                                    Text(AppLocalization.string(.commonFriend, locale: locale))
                                        .linkpointFont(.caption)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(.quaternary, in: Capsule())
                                }
                                SearchResultActionButton(label: AppLocalization.string(.commonDetails, locale: locale)) {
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
                        emptyStateRow(AppLocalization.string(.searchEmptyEvents, locale: locale))
                    } else {
                        ForEach(teleportStore.gridSearchResults.events) { event in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(event.name)
                                        .linkpointFont(.headline)
                                    Text(event.rowSubtitle)
                                        .linkpointFont(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                SearchResultActionButton(label: AppLocalization.string(.commonDetails, locale: locale)) {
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
                        emptyStateRow(AppLocalization.string(.searchEmptyGroups, locale: locale))
                    } else {
                        ForEach(teleportStore.gridSearchResults.groups) { group in
                            let membersText = AppLocalization.plural(
                                .searchGroupMembersCount,
                                count: group.memberCount,
                                locale: locale
                            )
                            let enrollmentText: String = if group.openEnrollment, group.membershipFee > 0 {
                                AppLocalization.string(
                                    .searchGroupFeeLabel,
                                    locale: locale,
                                    placeholders: ["amount": "\(group.membershipFee)"]
                                )
                            } else if group.openEnrollment {
                                AppLocalization.string(.searchGroupFreeToJoin, locale: locale)
                            } else {
                                AppLocalization.string(.searchGroupInviteOnly, locale: locale)
                            }
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(group.name)
                                        .linkpointFont(.headline)
                                    Text(
                                        AppLocalization.string(
                                            .searchGroupSummaryRow,
                                            locale: locale,
                                            placeholders: [
                                                "members": membersText,
                                                "status": enrollmentText,
                                            ]
                                        )
                                    )
                                    .linkpointFont(.subheadline)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if group.isMember {
                                    Text(AppLocalization.string(.commonMember, locale: locale))
                                        .linkpointFont(.caption)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(.quaternary, in: Capsule())
                                }
                                SearchResultActionButton(label: AppLocalization.string(.commonInspect, locale: locale)) {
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
            .linkpointFormSurface()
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
    @Environment(EventReminderStore.self) private var eventReminderStore
    @Environment(EventReminderNotificationCoordinator.self) private var reminderNotifications
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase

    let selection: GridSearchInspectorSelection

    @State private var feedbackMessage: String?
    @State private var feedbackTone: EventReminderFeedbackTone = .status
    @State private var needsFeeConfirmation = false
    @State private var joinedGroupIds: Set<UUID> = []
    @State private var calendarSavePayload: EventCalendarPayload?
    @State private var showReminderLeadTimeDialog = false
    @State private var hydratedPlace: GridSearchPlaceResult?
    @State private var hydratedEvent: GridSearchEventResult?
    @State private var hydratedGroup: GridSearchGroupResult?
    @State private var isHydratingDetails = false
    @State private var hydrationErrorMessage: String?
    @State private var hasHydratedGroupProfile = false

    var body: some View {
        Group {
            switch selection {
            case .group(let group):
                groupModalView(hydratedGroup ?? group)
            case .place, .person, .event:
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch selection {
                        case .place(let place):
                            placeInspector(hydratedPlace ?? place)
                        case .person(let person):
                            personInspector(person)
                        case .event(let event):
                            eventInspector(hydratedEvent ?? event)
                        case .group:
                            EmptyView()
                        }

                        if let feedbackMessage {
                            AccessibleStatusBanner(
                                feedbackMessage,
                                role: feedbackTone.bannerRole,
                                font: .footnote
                            )
                            .accessibilityLabel(
                                AppLocalization.string(
                                    .commonStatusLabel,
                                    locale: locale,
                                    placeholders: ["status": feedbackMessage]
                                )
                            )
                        } else if let detailStatus = teleportStore.inspectorDetailStatusMessage, !detailStatus.isEmpty {
                            Text(detailStatus)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel(
                                    AppLocalization.string(
                                        .commonStatusLabel,
                                        locale: locale,
                                        placeholders: ["status": detailStatus]
                                    )
                                )
                        }
                    }
                    .padding()
                }
                .linkpointSheetChrome(
                    verbatimTitle: inspectorTitle,
                    dismissLabel: L10n.Common.close
                )
                .accessibilityIdentifier(inspectorDialogTag)
                .sheet(item: $calendarSavePayload) { payload in
                    NativeCalendarSaveSheet(payload: payload) { result in
                        if result == .saved {
                            feedbackMessage = L10n.Shell.Calendar.calendarSaved.localized(in: locale)
                            feedbackTone = .status
                        }
                    }
                }
                .onDisappear {
                    teleportStore.cancelInspectorDetailLookup()
                }
            }
        }
        .task(id: selection.id) {
            hydrateSelectedDetailsIfNeeded(forceRefresh: false)
            if case .event = selection {
                _ = await reminderNotifications.refreshAuthorizationStatus()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active, case .event = selection else { return }
            Task {
                _ = await reminderNotifications.refreshAuthorizationStatus()
            }
        }
    }

    private var inspectorTitle: String {
        switch selection {
        case .place: return AppLocalization.string(.searchInspectorPlaceTitle, locale: locale)
        case .person: return AppLocalization.string(.searchInspectorPersonTitle, locale: locale)
        case .event: return AppLocalization.string(.searchInspectorEventTitle, locale: locale)
        case .group: return AppLocalization.string(.searchInspectorGroupTitle, locale: locale)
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

    // MARK: - On-demand detail hydration

    private func hydrateSelectedDetailsIfNeeded(forceRefresh: Bool) {
        switch selection {
        case .place(let place):
            guard forceRefresh || place.needsDetailHydration else { return }
            isHydratingDetails = true
            hydrationErrorMessage = nil
            teleportStore.hydratePlaceDetail(place, forceRefresh: forceRefresh) { result in
                isHydratingDetails = false
                switch result {
                case .success(let resolved):
                    hydratedPlace = resolved
                    hydrationErrorMessage = nil
                case .failure(let error):
                    hydrationErrorMessage = error.localizedDescription
                }
            }

        case .event(let event):
            guard forceRefresh || event.needsDetailHydration else { return }
            isHydratingDetails = true
            hydrationErrorMessage = nil
            teleportStore.hydrateEventDetail(event, forceRefresh: forceRefresh) { result in
                isHydratingDetails = false
                switch result {
                case .success(let resolved):
                    hydratedEvent = resolved
                    hydrationErrorMessage = nil
                case .failure(let error):
                    hydrationErrorMessage = error.localizedDescription
                }
            }

        case .group(let group):
            if !forceRefresh, let cached = teleportStore.cachedGroupProfile(groupId: group.id) {
                hydratedGroup = cached
                hasHydratedGroupProfile = true
                isHydratingDetails = false
                hydrationErrorMessage = nil
                return
            }
            guard teleportStore.isSessionConnected else {
                isHydratingDetails = false
                hasHydratedGroupProfile = group.isMember
                return
            }
            isHydratingDetails = true
            hydrationErrorMessage = nil
            teleportStore.hydrateGroupProfile(group, forceRefresh: forceRefresh) { result in
                isHydratingDetails = false
                switch result {
                case .success(let resolved):
                    hydratedGroup = resolved
                    hasHydratedGroupProfile = true
                    hydrationErrorMessage = nil
                case .failure(let error):
                    hydrationErrorMessage = error.localizedDescription
                }
            }

        case .person:
            break
        }
    }

    @ViewBuilder
    private func hydrationStatusSection(retryAction: @escaping () -> Void) -> some View {
        if isHydratingDetails {
            AccessibleLoadingStateView(
                AppLocalization.string(
                    .searchSearchingProgress,
                    locale: locale,
                    placeholders: ["name": inspectorTitle.lowercased()]
                )
            )
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        } else if let hydrationErrorMessage, !hydrationErrorMessage.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(hydrationErrorMessage)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                Button(L10n.Common.retry.localized(in: locale), action: retryAction)
                    .buttonStyle(.bordered)
                    .frame(minHeight: SearchActionsPolicy.actionMinHeightPt)
                    .accessibilityIdentifier("grid_search_inspector_retry")
            }
        }
    }

    // MARK: - Place inspector

    private func placeInspector(_ place: GridSearchPlaceResult) -> some View {
        let resolvedPlace = (teleportStore.resolvedInspectorPlace?.id == place.id ? teleportStore.resolvedInspectorPlace : nil) ?? place
        let coords = resolvedPlace.directoryCoords
        let route = SearchActionsPolicy.dialogTeleportRoute(
            name: resolvedPlace.name,
            simName: resolvedPlace.simName,
            coords: coords
        )
        return VStack(alignment: .leading, spacing: 12) {
            Text(resolvedPlace.name)
                .linkpointFont(.title2, weight: .semibold)
                .linkpointHeading(.h2)
            hydrationStatusSection {
                hydrateSelectedDetailsIfNeeded(forceRefresh: true)
            }
            if !resolvedPlace.description.isEmpty {
                Text(resolvedPlace.description)
                    .linkpointFont(.body)
            }
            LabeledContent(
                AppLocalization.string(.searchInspectorRegion, locale: locale),
                value: resolvedPlace.simName.isEmpty
                    ? AppLocalization.string(.commonUnknown, locale: locale)
                    : resolvedPlace.simName
            )
            LabeledContent(
                AppLocalization.string(.searchInspectorRating, locale: locale),
                value: coords.maturityLabel
            )
            LabeledContent(
                AppLocalization.string(.searchInspectorLandingPoint, locale: locale),
                value: "\(Int(coords.localX)), \(Int(coords.localY)), \(Int(coords.localZ))"
            )
            if resolvedPlace.area > 0 {
                LabeledContent(
                    AppLocalization.string(.searchInspectorArea, locale: locale),
                    value: "\(resolvedPlace.area) m²"
                )
            }

            Button(AppLocalization.string(.searchActionTeleportToPlace, locale: locale)) {
                if let failure = teleportStore.teleportFromInspector(
                    name: resolvedPlace.name,
                    simName: resolvedPlace.simName,
                    coords: coords
                ) {
                    feedbackMessage = failure
                } else {
                    dismiss()
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: .infinity, minHeight: SearchActionsPolicy.actionMinHeightPt)
            .disabled(isHydratingDetails || teleportStore.inspectorDetailLoading || route == .none || !teleportStore.isSessionConnected)
            .accessibilityIdentifier(SearchActionsPolicy.placeTeleportTag)
            .accessibilityLabel(
                AppLocalization.string(
                    .searchActionTeleportToPlaceA11y,
                    locale: locale,
                    placeholders: [
                        "name": resolvedPlace.name,
                        "destination": resolvedPlace.simName,
                    ]
                )
            )
        }
    }

    // MARK: - Person inspector

    private func personInspector(_ person: GridSearchPersonResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(person.displayName)
                .linkpointFont(.title2, weight: .semibold)
                .linkpointHeading(.h2)
            if !person.username.isEmpty && person.username != person.displayName {
                LabeledContent(
                    AppLocalization.string(.searchInspectorUsername, locale: locale),
                    value: person.username
                )
            }
            LabeledContent(
                AppLocalization.string(.searchInspectorStatus, locale: locale),
                value: AppLocalization.string(person.isOnline ? .commonOnline : .commonOffline, locale: locale)
            )
            LabeledContent(
                AppLocalization.string(.searchInspectorRelationship, locale: locale),
                value: AppLocalization.string(person.isFriend ? .commonFriend : .commonResident, locale: locale)
            )
            if !person.about.isEmpty {
                Text(person.about)
                    .linkpointFont(.body)
            }
            if let uuid = UUID(uuidString: person.id) {
                Button(AppLocalization.string(.searchActionViewProfile, locale: locale)) {
                    socialChatStore.openProfile(id: uuid, name: person.displayName)
                    dismiss()
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: SearchActionsPolicy.actionMinHeightPt)
                .accessibilityLabel(
                    AppLocalization.string(
                        .searchActionViewProfileA11y,
                        locale: locale,
                        placeholders: ["name": person.displayName]
                    )
                )
            }
        }
    }

    // MARK: - Event inspector

    private func eventInspector(_ event: GridSearchEventResult) -> some View {
        let resolvedEvent = (teleportStore.resolvedInspectorEvent?.id == event.id ? teleportStore.resolvedInspectorEvent : nil) ?? event
        let coords = resolvedEvent.directoryCoords
        let route = SearchActionsPolicy.dialogTeleportRoute(
            name: resolvedEvent.name,
            simName: resolvedEvent.simName,
            coords: coords
        )
        return VStack(alignment: .leading, spacing: 12) {
            Text(resolvedEvent.name)
                .linkpointFont(.title2, weight: .semibold)
                .linkpointHeading(.h2)
            hydrationStatusSection {
                hydrateSelectedDetailsIfNeeded(forceRefresh: true)
            }
            if !resolvedEvent.description.isEmpty {
                Text(resolvedEvent.description)
                    .linkpointFont(.body)
            }
            LabeledContent(
                AppLocalization.string(.searchInspectorCategory, locale: locale),
                value: resolvedEvent.category
            )
            if !resolvedEvent.dateText.isEmpty {
                LabeledContent(
                    AppLocalization.string(.searchInspectorTime, locale: locale),
                    value: resolvedEvent.dateText
                )
            }
            LabeledContent(
                AppLocalization.string(.searchInspectorDuration, locale: locale),
                value: AppLocalization.string(
                    .searchInspectorDurationMinutes,
                    locale: locale,
                    placeholders: ["count": "\(resolvedEvent.durationMinutes)"]
                )
            )
            LabeledContent(
                AppLocalization.string(.searchInspectorRegion, locale: locale),
                value: resolvedEvent.simName.isEmpty
                    ? AppLocalization.string(.commonUnknown, locale: locale)
                    : resolvedEvent.simName
            )
            LabeledContent(
                AppLocalization.string(.searchInspectorRating, locale: locale),
                value: coords.maturityLabel
            )
            LabeledContent(
                AppLocalization.string(.searchInspectorLandingPoint, locale: locale),
                value: "\(Int(coords.localX)), \(Int(coords.localY)), \(Int(coords.localZ))"
            )
            if resolvedEvent.coverAmount > 0 {
                LabeledContent(
                    AppLocalization.string(.searchInspectorCoverCharge, locale: locale),
                    value: "L$ \(resolvedEvent.coverAmount)"
                )
            }

            Button(AppLocalization.string(.searchActionTeleportToEvent, locale: locale)) {
                if let failure = teleportStore.teleportFromInspector(
                    name: resolvedEvent.name,
                    simName: resolvedEvent.simName,
                    coords: coords
                ) {
                    feedbackMessage = failure
                } else {
                    dismiss()
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: .infinity, minHeight: SearchActionsPolicy.actionMinHeightPt)
            .disabled(isHydratingDetails || teleportStore.inspectorDetailLoading || route == .none || !teleportStore.isSessionConnected)
            .accessibilityIdentifier(SearchActionsPolicy.eventTeleportTag)
            .accessibilityLabel(
                AppLocalization.string(
                    .searchActionTeleportToEventA11y,
                    locale: locale,
                    placeholders: [
                        "name": resolvedEvent.name,
                        "destination": resolvedEvent.simName,
                    ]
                )
            )

            let reminderId = ScheduledEventReminder.directoryEventId(for: event.id)
            let hasReminder = eventReminderStore.hasReminder(forId: reminderId)

            Button {
                calendarSavePayload = EventCalendarPayload.fromDirectoryEvent(event)
            } label: {
                Label(L10n.Shell.Calendar.saveToCalendar.key, systemImage: "calendar.badge.plus")
                    .frame(maxWidth: .infinity, minHeight: SearchActionsPolicy.actionMinHeightPt)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("grid_search_event_save_calendar")
            .accessibilityLabel(
                L10n.Shell.Calendar.saveToCalendarA11y.formatted(
                    in: locale,
                    values: ["name": event.name]
                )
            )

            Button {
                showReminderLeadTimeDialog = true
            } label: {
                Label(
                    hasReminder ? L10n.Shell.Calendar.reminderSet.key : L10n.Shell.Calendar.remindMe.key,
                    systemImage: hasReminder ? "bell.badge.fill" : "bell.badge"
                )
                .frame(maxWidth: .infinity, minHeight: SearchActionsPolicy.actionMinHeightPt)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("grid_search_event_remind_me")
            .accessibilityLabel(
                (hasReminder ? L10n.Shell.Calendar.reminderSetA11y : L10n.Shell.Calendar.remindMeA11y)
                    .formatted(in: locale, values: ["name": event.name])
            )
            .confirmationDialog(
                L10n.Shell.Calendar.chooseLeadTime.localized(in: locale),
                isPresented: $showReminderLeadTimeDialog,
                titleVisibility: .visible
            ) {
                ForEach(EventReminderLeadTime.allCases) { leadTime in
                    Button(leadTime.labelKey.localized(in: locale)) {
                        let reminder = ScheduledEventReminder.fromDirectoryEvent(
                            event,
                            leadTime: leadTime
                        )
                        Task {
                            let result = await reminderNotifications.scheduleReminder(
                                reminder,
                                in: eventReminderStore,
                                locale: locale
                            )
                            let feedback = result.feedback(locale: locale)
                            feedbackMessage = feedback.message
                            feedbackTone = feedback.tone
                        }
                    }
                }
                if hasReminder {
                    Button(L10n.Shell.Calendar.cancelReminder.localized(in: locale), role: .destructive) {
                        eventReminderStore.cancel(id: reminderId)
                    }
                }
            }

            if reminderNotifications.authorizationState == .denied {
                EventReminderNotificationsDeniedBanner(
                    accessibilityIdentifier: "grid_search_event_notifications_denied",
                    settingsButtonIdentifier: "grid_search_event_notifications_settings"
                )
            }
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
            statusMessage: feedbackMessage,
            isLoadingDetails: isHydratingDetails,
            detailErrorMessage: hydrationErrorMessage,
            onRetryDetails: {
                hydrateSelectedDetailsIfNeeded(forceRefresh: true)
            },
            canAttemptJoin: hasHydratedGroupProfile && teleportStore.isSessionConnected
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

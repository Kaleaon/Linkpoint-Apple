// GridSearchView.swift — Grid directory search (Places, People, Events, Groups, Classifieds, Land Sales)
// with maturity chips, per-tab filters & sort sheet, pagination, and inspector sheets.

import SwiftUI

/// Destination view for `MoreScreen.gridSearch` and the World Map search toolbar button.
struct GridSearchView: View {
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var searchRequest = GridSearchRequest(tab: .places)
    @State private var queryText = ""
    @State private var showFilterSheet = false
    @State private var activeInspector: GridSearchInspectorSelection?
    @State private var searchSnapshot = GridSearchSnapshot571(tab: .places)
    @State private var searchQueryCounter = 0

    private var selectedTab: GridSearchTab {
        searchRequest.tab
    }

    private var policyTab: GridSearchTab571 {
        switch selectedTab {
        case .places: return .places
        case .people: return .people
        case .events: return .events
        case .groups: return .groups
        case .classifieds: return .classifieds
        case .landSales: return .landSales
        }
    }

    private var containerIdentifierPrefix: String {
        switch selectedTab {
        case .places: return "grid_search_places"
        case .people: return "grid_search_people"
        case .events: return "grid_search_events"
        case .groups: return "grid_search_groups"
        case .classifieds: return "grid_search_classifieds"
        case .landSales: return "grid_search_land_sales"
        }
    }

    private func policyTab(for tab: GridSearchTab) -> GridSearchTab571 {
        switch tab {
        case .places: return .places
        case .people: return .people
        case .events: return .events
        case .groups: return .groups
        case .classifieds: return .classifieds
        case .landSales: return .landSales
        }
    }

    private func triggerSearch(_ request: GridSearchRequest) {
        var resolved = request
        resolved.accountMaturity = teleportStore.accountMaturity
        searchRequest = resolved
        searchQueryCounter += 1
        searchSnapshot = GridSearchSnapshot571(tab: policyTab(for: resolved.tab))
            .startingSearch(queryID: searchQueryCounter)
        teleportStore.performGridSearch(request: resolved)
    }

    private func submitQuerySearch(_ query: String) {
        var updated = searchRequest.resettingPagination()
        updated.query = query
        triggerSearch(updated)
    }

    var body: some View {
        VStack(spacing: 12) {
            tabPicker
            searchBar
            if selectedTab.supportsMaturityFilter || selectedTab.supportsFilterSheet {
                filterControlsBar
            }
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
        .sheet(isPresented: $showFilterSheet) {
            GridSearchFilterSheet(request: searchRequest) { updated in
                var next = updated.resettingPagination()
                next.query = queryText
                triggerSearch(next)
            }
        }
        .onAppear {
            var initial = searchRequest
            initial.accountMaturity = teleportStore.accountMaturity
            initial.query = queryText
            triggerSearch(initial)
        }
        .onChange(of: teleportStore.accountMaturity) { _, newMaturity in
            guard searchRequest.accountMaturity != newMaturity else { return }
            var updated = searchRequest.resettingPagination()
            updated.accountMaturity = newMaturity
            triggerSearch(updated)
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

    // MARK: - Tabs, search input & filter chips

    private var tabPicker: some View {
        ThemedSegmentedSubViewBar(
            entries: GridSearchTab.allCases.map {
                SubViewEntry(id: $0.rawValue, label: $0.title)
            },
            selectedId: selectedTab.rawValue,
            onSelect: { id in
                if let next = GridSearchTab(rawValue: id), next != selectedTab {
                    var updated = searchRequest.resettingPagination()
                    updated.tab = next
                    updated.query = queryText
                    triggerSearch(updated)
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
                    submitQuerySearch(queryText)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                // Bevel per-field adoption (s2139): the
                // grid-search well takes the s2066
                // text-field bevel host (sunken, rimless,
                // enabled forwarded -- this field is
                // never disabled), following s2138's
                // language-picker field. The s2063 gate
                // keeps every non-skeuomorph pack on the
                // quaternary well above unchanged; the
                // overlay is decorative and
                // hit-test-transparent, so entry, submit,
                // clear/search siblings, VoiceOver label
                // and the minimum touch-target height
                // are untouched. Corner is the pack
                // cornerSmall floored at 8 pt, 0 when
                // the pack geometry is rectangular.
                .textFieldWellBevelHost(
                    enabled: true,
                    isRectangular: theme.layout.cornerSmall == 0,
                    cornerSmallPt: theme.layout.cornerSmall)
                .accessibilityLabel(selectedTab.placeholder)

            if !queryText.isEmpty {
                Button {
                    queryText = ""
                    submitQuerySearch("")
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppLocalization.string(.searchClearTextA11y, locale: locale))
            }

            Button(AppLocalization.string(.commonSearch, locale: locale)) {
                submitQuerySearch(queryText)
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

    private var filterControlsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if selectedTab.supportsMaturityFilter {
                    ForEach(DestinationGuideMaturity.allCases) { maturity in
                        maturityChip(maturity)
                    }
                }
                if selectedTab.supportsFilterSheet {
                    filterSheetButton
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func maturityChip(_ maturity: DestinationGuideMaturity) -> some View {
        let title = maturityTitle(maturity)
        let allowed = GridSearchRequest.isMaturityAllowed(maturity, for: searchRequest.accountMaturity)
        let isSelected = searchRequest.effectiveMaturities.contains(maturity)
        let a11yLabel = allowed
            ? L10n.Shell.WorldMap.destinationGuideMaturityA11y.formatted(
                in: locale,
                values: ["maturity": title]
            )
            : AppLocalization.string(
                .searchMaturityRestrictedA11y,
                locale: locale,
                placeholders: ["maturity": title]
            )

        if isSelected {
            Button(title) {
                var updated = searchRequest.togglingMaturity(maturity).resettingPagination()
                updated.query = queryText
                triggerSearch(updated)
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
            .disabled(!allowed)
            .accessibilityLabel(a11yLabel)
            .accessibilityAddTraits(.isSelected)
            .accessibilityIdentifier("grid_search_maturity_\(maturity.rawValue)")
        } else {
            Button(title) {
                var updated = searchRequest.togglingMaturity(maturity).resettingPagination()
                updated.query = queryText
                triggerSearch(updated)
            }
            .buttonStyle(.bordered)
            .frame(minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
            .disabled(!allowed)
            .accessibilityLabel(a11yLabel)
            .accessibilityIdentifier("grid_search_maturity_\(maturity.rawValue)")
        }
    }

    private func maturityTitle(_ maturity: DestinationGuideMaturity) -> String {
        switch maturity {
        case .general:
            return L10n.Shell.WorldMap.destinationGuideMaturityGeneral.localized(in: locale)
        case .moderate:
            return L10n.Shell.WorldMap.destinationGuideMaturityModerate.localized(in: locale)
        case .adult:
            return L10n.Shell.WorldMap.destinationGuideMaturityAdult.localized(in: locale)
        }
    }

    @ViewBuilder
    private var filterSheetButton: some View {
        let activeCount = searchRequest.activeFilterCount
        let labelText = activeCount > 0
            ? AppLocalization.string(
                .searchFiltersButtonActive,
                locale: locale,
                placeholders: ["count": "\(activeCount)"]
            )
            : AppLocalization.string(.searchFiltersButton, locale: locale)
        let a11yLabel = activeCount > 0
            ? AppLocalization.string(
                .searchFiltersButtonActiveA11y,
                locale: locale,
                placeholders: ["count": "\(activeCount)"]
            )
            : AppLocalization.string(.searchFiltersButtonA11y, locale: locale)

        if activeCount > 0 {
            Button {
                showFilterSheet = true
            } label: {
                Label(labelText, systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
            .accessibilityLabel(a11yLabel)
            .accessibilityIdentifier("grid_search_filters_button")
        } else {
            Button {
                showFilterSheet = true
            } label: {
                Label(labelText, systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.bordered)
            .frame(minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
            .accessibilityLabel(a11yLabel)
            .accessibilityIdentifier("grid_search_filters_button")
        }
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
            case .classifieds: return teleportStore.gridSearchResults.classifieds.count
            case .landSales: return teleportStore.gridSearchResults.landSales.count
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
                        triggerSearch(searchRequest)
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

                case .classifieds:
                    if teleportStore.gridSearchResults.classifieds.isEmpty {
                        emptyStateRow(AppLocalization.string(.searchEmptyClassifieds, locale: locale))
                    } else {
                        ForEach(teleportStore.gridSearchResults.classifieds) { classified in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(classified.name)
                                        .linkpointFont(.headline)
                                    Text(classified.rowSubtitle)
                                        .linkpointFont(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                SearchResultActionButton(label: AppLocalization.string(.commonDetails, locale: locale)) {
                                    activeInspector = .classified(classified)
                                }
                            }
                            .frame(minHeight: SearchActionsPolicy.actionMinHeightPt)
                            .contentShape(Rectangle())
                            .onTapGesture { activeInspector = .classified(classified) }
                            .accessibilityLabel(GridSearchAccessibility.classifiedLabel(classified))
                        }
                    }

                case .landSales:
                    if teleportStore.gridSearchResults.landSales.isEmpty {
                        emptyStateRow(AppLocalization.string(.searchEmptyLandSales, locale: locale))
                    } else {
                        ForEach(teleportStore.gridSearchResults.landSales) { land in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(land.name)
                                        .linkpointFont(.headline)
                                    Text(land.rowSubtitle)
                                        .linkpointFont(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                SearchResultActionButton(label: AppLocalization.string(.commonDetails, locale: locale)) {
                                    activeInspector = .landSale(land)
                                }
                            }
                            .frame(minHeight: SearchActionsPolicy.actionMinHeightPt)
                            .contentShape(Rectangle())
                            .onTapGesture { activeInspector = .landSale(land) }
                            .accessibilityLabel(GridSearchAccessibility.landSaleLabel(land))
                        }
                    }
                }

                if currentItemCount > 0 || searchRequest.queryStart > 0 {
                    Section {
                        paginationControlsRow
                    }
                }
            }
            .listStyle(.insetGrouped)
            .linkpointFormSurface()
        }
    }

    private var paginationControlsRow: some View {
        let canGoPrevious = searchRequest.queryStart > 0
        let canGoNext = teleportStore.gridSearchResults.hasMorePages
        return HStack(spacing: 12) {
            Button {
                var prev = searchRequest.previousPage()
                prev.query = queryText
                triggerSearch(prev)
            } label: {
                Label(
                    AppLocalization.string(.searchPaginationPrevious, locale: locale),
                    systemImage: "chevron.backward"
                )
            }
            .buttonStyle(.bordered)
            .frame(minWidth: 44, minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
            .disabled(!canGoPrevious)
            .accessibilityLabel(AppLocalization.string(.searchPaginationPreviousA11y, locale: locale))
            .accessibilityIdentifier("grid_search_pagination_previous")

            Spacer()

            Text(
                AppLocalization.string(
                    .searchPaginationPageIndicator,
                    locale: locale,
                    placeholders: ["page": "\(searchRequest.pageNumber)"]
                )
            )
            .linkpointFont(.subheadline)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("grid_search_pagination_indicator")

            Spacer()

            Button {
                var next = searchRequest.nextPage()
                next.query = queryText
                triggerSearch(next)
            } label: {
                Label(
                    AppLocalization.string(.searchPaginationNext, locale: locale),
                    systemImage: "chevron.forward"
                )
            }
            .buttonStyle(.bordered)
            .frame(minWidth: 44, minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
            .disabled(!canGoNext)
            .accessibilityLabel(AppLocalization.string(.searchPaginationNextA11y, locale: locale))
            .accessibilityIdentifier("grid_search_pagination_next")
        }
    }

    private func emptyStateRow(_ message: String) -> some View {
        Text(message)
            .linkpointFont(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.vertical, 12)
    }
}

// MARK: - Filters & Sort sheet

/// Per-tab filters and sort sheet for Places, Events, Classifieds, and Land Sales.
struct GridSearchFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let onApply: (GridSearchRequest) -> Void

    @State private var draft: GridSearchRequest
    @State private var maxPriceText: String
    @State private var minAreaText: String

    init(request: GridSearchRequest, onApply: @escaping (GridSearchRequest) -> Void) {
        self.onApply = onApply
        self._draft = State(initialValue: request)
        self._maxPriceText = State(initialValue: request.landMaxPrice.map(String.init) ?? "")
        self._minAreaText = State(initialValue: request.landMinArea.map(String.init) ?? "")
    }

    var body: some View {
        Form {
            switch draft.tab {
            case .places:
                Section {
                    Picker(
                        AppLocalization.string(.searchFiltersCategory, locale: locale),
                        selection: $draft.parcelCategory
                    ) {
                        ForEach(GridSearchParcelCategory.allCases) { category in
                            Text(category.title).tag(category)
                        }
                    }
                    .frame(minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
                    .accessibilityIdentifier("grid_search_filter_parcel_category")
                }

            case .classifieds:
                Section {
                    Picker(
                        AppLocalization.string(.searchFiltersCategory, locale: locale),
                        selection: $draft.classifiedCategory
                    ) {
                        ForEach(GridSearchClassifiedCategory.allCases) { category in
                            Text(category.title).tag(category)
                        }
                    }
                    .frame(minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
                    .accessibilityIdentifier("grid_search_filter_classified_category")
                }

            case .events:
                Section {
                    Picker(
                        AppLocalization.string(.searchFiltersCategory, locale: locale),
                        selection: $draft.eventCategory
                    ) {
                        ForEach(GridSearchEventCategory.allCases) { category in
                            Text(category.title).tag(category)
                        }
                    }
                    .frame(minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
                    .accessibilityIdentifier("grid_search_filter_event_category")

                    Picker(
                        AppLocalization.string(.searchFiltersDate, locale: locale),
                        selection: $draft.eventDay
                    ) {
                        ForEach(GridSearchEventDayFilter.allCases) { day in
                            Text(day.title).tag(day)
                        }
                    }
                    .frame(minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
                    .accessibilityIdentifier("grid_search_filter_event_day")
                }

            case .landSales:
                Section {
                    Picker(
                        AppLocalization.string(.searchFiltersLandType, locale: locale),
                        selection: $draft.landType
                    ) {
                        ForEach(GridSearchLandType.allCases) { landType in
                            Text(landType.title).tag(landType)
                        }
                    }
                    .frame(minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
                    .accessibilityIdentifier("grid_search_filter_land_type")

                    Picker(
                        AppLocalization.string(.searchFiltersSortBy, locale: locale),
                        selection: $draft.landSortKey
                    ) {
                        ForEach(GridSearchLandSortKey.allCases) { sortKey in
                            Text(sortKey.title).tag(sortKey)
                        }
                    }
                    .frame(minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
                    .accessibilityIdentifier("grid_search_filter_land_sort_key")

                    AccessibleInlineToggle(
                        title: AppLocalization.string(.searchFiltersSortAscending, locale: locale),
                        isOn: $draft.landSortAscending,
                        accessibilityLabel: AppLocalization.string(.searchFiltersSortAscending, locale: locale),
                        accessibilityIdentifier: "grid_search_filter_sort_ascending"
                    )
                }

                Section {
                    priceAndAreaFields
                }

            case .people, .groups:
                EmptyView()
            }

            Section {
                HStack(spacing: 12) {
                    Button(AppLocalization.string(.searchFiltersReset, locale: locale)) {
                        draft = draft.resettingFiltersForCurrentTab()
                        maxPriceText = ""
                        minAreaText = ""
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
                    .accessibilityIdentifier("grid_search_filter_reset")

                    Button(AppLocalization.string(.searchFiltersApply, locale: locale)) {
                        var applied = draft
                        applied.landMaxPrice = parsePositiveInt(maxPriceText)
                        applied.landMinArea = parsePositiveInt(minAreaText)
                        onApply(applied)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, minHeight: AsyncStateFeedbackPolicy.minimumTouchTargetPoints)
                    .accessibilityIdentifier("grid_search_filter_apply")
                }
            }
        }
        .linkpointFormSurface()
        .linkpointSheetChrome(
            verbatimTitle: AppLocalization.string(.searchFiltersTitle, locale: locale),
            dismissLabel: L10n.Common.cancel
        )
        .accessibilityIdentifier("grid_search_filter_sheet")
    }

    @ViewBuilder
    private var priceAndAreaFields: some View {
        #if os(iOS)
            // Bevel per-field adoption
            // (session 2195): the
            // grid-search filter
            // max-price well takes the
            // s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true -- this
            // field has no disabled
            // gate), host on the field
            // control, caption label
            // outside the overlay, per
            // field not to the filter
            // section. The s2063 gate
            // keeps non-skeuomorph
            // packs unchanged (host nil
            // on shipped packs,
            // G-544-1); the overlay is
            // decorative and
            // hit-test-transparent,
            // label, prompt, binding,
            // identifier and keyboard
            // type untouched. Same
            // logical field in both
            // platform branches below.
            AccessibleLabeledTextField(
                AppLocalization.string(.searchFiltersMaxPrice, locale: locale),
                text: $maxPriceText,
                prompt: AppLocalization.string(.searchFiltersNoLimit, locale: locale),
                accessibilityIdentifier: "grid_search_filter_max_price",
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .keyboardType(.numberPad)

            // Bevel per-field adoption
            // (mirror cycle 1234): the
            // grid-search filter
            // min-area well takes the
            // s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true -- this
            // field has no disabled
            // gate), host on the field
            // control, caption label
            // outside the overlay, per
            // field not to the filter
            // section. The s2063 gate
            // keeps non-skeuomorph
            // packs unchanged (host nil
            // on shipped packs,
            // G-544-1); the overlay is
            // decorative and
            // hit-test-transparent,
            // label, prompt, binding,
            // identifier and keyboard
            // type untouched. Same
            // logical field in both
            // platform branches below.
            AccessibleLabeledTextField(
                AppLocalization.string(.searchFiltersMinArea, locale: locale),
                text: $minAreaText,
                prompt: AppLocalization.string(.searchFiltersNoLimit, locale: locale),
                accessibilityIdentifier: "grid_search_filter_min_area",
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .keyboardType(.numberPad)
        #else
            // Bevel per-field adoption
            // (session 2195): the
            // grid-search filter
            // max-price well takes the
            // s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true -- this
            // field has no disabled
            // gate), host on the field
            // control, caption label
            // outside the overlay, per
            // field not to the filter
            // section. The s2063 gate
            // keeps non-skeuomorph
            // packs unchanged (host nil
            // on shipped packs,
            // G-544-1); the overlay is
            // decorative and
            // hit-test-transparent,
            // label, prompt, binding,
            // identifier and keyboard
            // type untouched. Same
            // logical field in both
            // platform branches below.
            AccessibleLabeledTextField(
                AppLocalization.string(.searchFiltersMaxPrice, locale: locale),
                text: $maxPriceText,
                prompt: AppLocalization.string(.searchFiltersNoLimit, locale: locale),
                accessibilityIdentifier: "grid_search_filter_max_price",
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )

            // Bevel per-field adoption
            // (mirror cycle 1234): the
            // grid-search filter
            // min-area well takes the
            // s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true -- this
            // field has no disabled
            // gate), host on the field
            // control, caption label
            // outside the overlay, per
            // field not to the filter
            // section. The s2063 gate
            // keeps non-skeuomorph
            // packs unchanged (host nil
            // on shipped packs,
            // G-544-1); the overlay is
            // decorative and
            // hit-test-transparent,
            // label, prompt, binding,
            // identifier and keyboard
            // type untouched. Same
            // logical field in both
            // platform branches below.
            AccessibleLabeledTextField(
                AppLocalization.string(.searchFiltersMinArea, locale: locale),
                text: $minAreaText,
                prompt: AppLocalization.string(.searchFiltersNoLimit, locale: locale),
                accessibilityIdentifier: "grid_search_filter_min_area",
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
        #endif
    }

    private func parsePositiveInt(_ raw: String) -> Int? {
        let digits = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !digits.isEmpty, let value = Int(digits), value > 0 else { return nil }
        return value
    }
}

// MARK: - Inspector sheet

/// Detail inspector sheet for a Place, Person, Event, Group, Classified, or Land Sale search result.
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
    @State private var hydratedClassified: GridSearchClassifiedResult?
    @State private var hydratedLandSale: GridSearchLandSaleResult?
    @State private var isHydratingDetails = false
    @State private var hydrationErrorMessage: String?
    @State private var hasHydratedGroupProfile = false

    var body: some View {
        inspectorContent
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

    @ViewBuilder
    private var inspectorContent: some View {
        switch selection {
        case .group(let group):
            groupModalView(hydratedGroup ?? group)
        case .place, .person, .event, .classified, .landSale:
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch selection {
                    case .place(let place):
                        placeInspector(hydratedPlace ?? place)
                    case .person(let person):
                        personInspector(person)
                    case .event(let event):
                        eventInspector(hydratedEvent ?? event)
                    case .classified(let classified):
                        classifiedInspector(hydratedClassified ?? classified)
                    case .landSale(let land):
                        landSaleInspector(hydratedLandSale ?? land)
                    case .group:
                        EmptyView()
                    }

                    if let feedbackMessage {
                        // Mirror cycle 1167: ThemedInline
                        // adoption, inspector feedback
                        // banner. Dynamic role preserved
                        // via feedbackTone.bannerRole
                        // (status neutral polite, warning
                        // assertive override, error
                        // assertive), no bottom action;
                        // incumbent .footnote kept
                        // explicit; the commonStatusLabel
                        // accessibility label below and
                        // the notifications-denied site
                        // at file end are untouched.
                        let feedbackPlan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: feedbackTone.bannerRole,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: feedbackMessage,
                            tone: feedbackPlan.tone,
                            announcementOverride:
                                feedbackPlan
                                .announcementOverride,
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

    private var inspectorTitle: String {
        switch selection {
        case .place: return AppLocalization.string(.searchInspectorPlaceTitle, locale: locale)
        case .person: return AppLocalization.string(.searchInspectorPersonTitle, locale: locale)
        case .event: return AppLocalization.string(.searchInspectorEventTitle, locale: locale)
        case .group: return AppLocalization.string(.searchInspectorGroupTitle, locale: locale)
        case .classified: return AppLocalization.string(.searchInspectorClassifiedTitle, locale: locale)
        case .landSale: return AppLocalization.string(.searchInspectorLandTitle, locale: locale)
        }
    }

    private var inspectorDialogTag: String {
        switch selection {
        case .place: return SearchActionsPolicy.placeDialogTag
        case .event: return SearchActionsPolicy.eventDialogTag
        case .group: return SearchActionsPolicy.groupDialogTag
        case .person: return "grid_search_person_dialog"
        case .classified: return "grid_search_classified_dialog"
        case .landSale: return "grid_search_land_dialog"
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

        case .classified(let classified):
            guard forceRefresh || classified.needsDetailHydration else { return }
            isHydratingDetails = true
            hydrationErrorMessage = nil
            teleportStore.hydrateClassifiedDetail(classified, forceRefresh: forceRefresh) { result in
                isHydratingDetails = false
                switch result {
                case .success(let resolved):
                    hydratedClassified = resolved
                    hydrationErrorMessage = nil
                case .failure(let error):
                    hydrationErrorMessage = error.localizedDescription
                }
            }

        case .landSale(let land):
            guard forceRefresh || land.needsDetailHydration else { return }
            isHydratingDetails = true
            hydrationErrorMessage = nil
            teleportStore.hydrateLandSaleDetail(land, forceRefresh: forceRefresh) { result in
                isHydratingDetails = false
                switch result {
                case .success(let resolved):
                    hydratedLandSale = resolved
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

    // MARK: - Classified inspector

    private func classifiedInspector(_ classified: GridSearchClassifiedResult) -> some View {
        let coords = classified.directoryCoords
        let route = SearchActionsPolicy.dialogTeleportRoute(
            name: classified.name,
            simName: classified.simName,
            coords: coords
        )
        return VStack(alignment: .leading, spacing: 12) {
            Text(classified.name)
                .linkpointFont(.title2, weight: .semibold)
                .linkpointHeading(.h2)
            hydrationStatusSection {
                hydrateSelectedDetailsIfNeeded(forceRefresh: true)
            }
            if !classified.description.isEmpty {
                Text(classified.description)
                    .linkpointFont(.body)
            }
            LabeledContent(
                AppLocalization.string(.searchInspectorRegion, locale: locale),
                value: classified.simName.isEmpty
                    ? AppLocalization.string(.commonUnknown, locale: locale)
                    : classified.simName
            )
            if !classified.parcelName.isEmpty {
                LabeledContent(
                    AppLocalization.string(.searchInspectorParcel, locale: locale),
                    value: classified.parcelName
                )
            }
            LabeledContent(
                AppLocalization.string(.searchInspectorRating, locale: locale),
                value: coords.maturityLabel
            )
            if classified.globalX > 0 || classified.globalY > 0 {
                LabeledContent(
                    AppLocalization.string(.searchInspectorLandingPoint, locale: locale),
                    value: "\(Int(coords.localX)), \(Int(coords.localY)), \(Int(coords.localZ))"
                )
            }
            if classified.priceForListing > 0 {
                LabeledContent(
                    AppLocalization.string(.searchInspectorListingFee, locale: locale),
                    value: "L$ \(classified.priceForListing)"
                )
            }

            Button(AppLocalization.string(.searchActionTeleportToClassified, locale: locale)) {
                if let failure = teleportStore.teleportFromInspector(
                    name: classified.name,
                    simName: classified.simName,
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
            .accessibilityIdentifier("grid_search_classified_teleport")
            .accessibilityLabel(
                AppLocalization.string(
                    .searchActionTeleportToClassifiedA11y,
                    locale: locale,
                    placeholders: [
                        "name": classified.name,
                        "destination": classified.simName,
                    ]
                )
            )
        }
    }

    // MARK: - Land Sale inspector

    private func landSaleInspector(_ land: GridSearchLandSaleResult) -> some View {
        let coords = land.directoryCoords
        let route = SearchActionsPolicy.dialogTeleportRoute(
            name: land.name,
            simName: land.simName,
            coords: coords
        )
        return VStack(alignment: .leading, spacing: 12) {
            Text(land.name)
                .linkpointFont(.title2, weight: .semibold)
                .linkpointHeading(.h2)
            hydrationStatusSection {
                hydrateSelectedDetailsIfNeeded(forceRefresh: true)
            }
            if !land.description.isEmpty {
                Text(land.description)
                    .linkpointFont(.body)
            }
            LabeledContent(
                AppLocalization.string(.searchInspectorSaleType, locale: locale),
                value: AppLocalization.string(
                    land.isAuction ? .searchInspectorAuction : .searchInspectorForSale,
                    locale: locale
                )
            )
            LabeledContent(
                AppLocalization.string(.searchInspectorPrice, locale: locale),
                value: "L$ \(land.salePrice)"
            )
            if land.area > 0 {
                LabeledContent(
                    AppLocalization.string(.searchInspectorArea, locale: locale),
                    value: "\(land.area) m²"
                )
            }
            if land.pricePerSquareMeter > 0 {
                LabeledContent(
                    AppLocalization.string(.searchInspectorPricePerSqm, locale: locale),
                    value: String(format: "L$ %.1f", land.pricePerSquareMeter)
                )
            }
            LabeledContent(
                AppLocalization.string(.searchInspectorRegion, locale: locale),
                value: land.simName.isEmpty
                    ? AppLocalization.string(.commonUnknown, locale: locale)
                    : land.simName
            )
            LabeledContent(
                AppLocalization.string(.searchInspectorRating, locale: locale),
                value: coords.maturityLabel
            )
            if land.globalX > 0 || land.globalY > 0 {
                LabeledContent(
                    AppLocalization.string(.searchInspectorLandingPoint, locale: locale),
                    value: "\(Int(coords.localX)), \(Int(coords.localY)), \(Int(coords.localZ))"
                )
            }

            Button(AppLocalization.string(.searchActionTeleportToLand, locale: locale)) {
                if let failure = teleportStore.teleportFromInspector(
                    name: land.name,
                    simName: land.simName,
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
            .accessibilityIdentifier("grid_search_land_teleport")
            .accessibilityLabel(
                AppLocalization.string(
                    .searchActionTeleportToLandA11y,
                    locale: locale,
                    placeholders: [
                        "name": land.name,
                        "destination": land.simName,
                    ]
                )
            )
        }
    }
}

/// Reusable warning banner paired with a Settings recovery button when local
/// notification permission is denied, matching `VoiceMixerView`.
struct EventReminderNotificationsDeniedBanner: View {
    @Environment(\.locale) private var locale

    let accessibilityIdentifier: String
    let settingsButtonIdentifier: String

    var body: some View {
        HStack(spacing: 8) {
            // Session 2098: ThemedInline adoption,
            // notifications-denied warning (last
            // AccessibleStatusBanner in file) via
            // adoptionPlan (.warning, assertive
            // override, no bottom action; the
            // Settings button stays an HStack
            // sibling, not a bottom action),
            // incumbent .footnote kept explicit;
            // both accessibility identifiers kept.
            let notificationsDeniedPlan =
                ThemedInlineStatusBannerPolicy
                .adoptionPlan(
                    for: .warning,
                    hasBottomAction: false)
            ThemedInlineStatusBanner(
                message: L10n.Shell.Calendar
                    .notificationsDeniedNotice
                    .localized(in: locale),
                tone: notificationsDeniedPlan.tone,
                announcementOverride:
                    notificationsDeniedPlan
                    .announcementOverride,
                font: .footnote
            )
            Spacer(minLength: 8)
            Button(AppLocalization.string(.screenSettings, locale: locale)) {
                PlatformBridge.openAppSettings()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .linkpointTouchTarget(minWidth: 48, minHeight: 48)
            .accessibilityIdentifier(settingsButtonIdentifier)
        }
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

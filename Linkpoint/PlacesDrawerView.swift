// PlacesDrawerView.swift — Native non-blocking 3D HUD Places drawer and
// collapsible Landmark Favorites bar (iOS 17+, macOS 14+, visionOS 2.0+).
//
// Consolidates Landmarks (with full CRUD + pinning), Teleport History
// (Back/Forward + search + relative age), grid-aware Destinations, and
// live Places directory search (with inline inspector details) inside a
// non-blocking translucent `ThemedToolPanel` mounted by `WorldDrawerMount`.
// Respects `WorldToolInsetSurface.placesDrawer` keyboard avoidance and bottom
// safe-area insets, 44 pt minimum touch targets, and explicit VoiceOver labels.

import SwiftUI

// MARK: - Places Drawer Segments

enum PlacesDrawerSegment: String, CaseIterable, Identifiable {
    case landmarks
    case history
    case destinations
    case search

    var id: String { rawValue }

    var title: String {
        switch self {
        case .landmarks: return "Landmarks"
        case .history: return "History"
        case .destinations: return "Destinations"
        case .search: return "Search"
        }
    }

    var systemImage: String {
        switch self {
        case .landmarks: return "mappin.and.ellipse"
        case .history: return "clock.arrow.circlepath"
        case .destinations: return "sparkles"
        case .search: return WorldHudSymbols.search
        }
    }
}

// MARK: - Places Drawer View

/// Non-blocking translucent 3D HUD Places drawer mounted by `WorldDrawerMount`.
/// Closing the drawer delegates to `onClose`, which plays exactly one
/// `.drawerClose` cue via `UiInteractionCuePolicy.drawerCloseCues(owner: .drawer)`
/// and zero `.buttonTap` cues.
struct PlacesDrawerView: View {
    private enum FocusField: Hashable {
        case slurl
        case landmarkName
        case landmarkDescription
        case landmarkSearch
        case historySearch
        case directorySearch
    }

    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(ShellCommandRouter.self) private var shellCommandRouter
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var worldInput: WorldInputController?
    var onClose: () -> Void = {}

    @FocusState private var focusedField: FocusField?

    @State private var selectedSegment: PlacesDrawerSegment = .landmarks
    @State private var slurlInput = ""
    @State private var slurlError: String?

    // Landmarks CRUD state
    @State private var showingCreateLandmarkForm = false
    @State private var newLandmarkName = ""
    @State private var newLandmarkDescription = ""
    @State private var landmarkStatusMessage: String?
    @State private var landmarkSearchQuery = ""
    @State private var expandedFolderIds: Set<UUID> = []
    @State private var loadingFolderIds: Set<UUID> = []
    @State private var otherFoldersExpanded = false
    @State private var showingNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var newFolderParentId: UUID?
    @State private var inspectingLandmark: InventoryItemInfo?
    @State private var qrSharePayload: LandmarkQRSharePayload?
    @State private var renamingLandmark: TextModeLandmark?
    @State private var renameDraft = ""
    @State private var movingLandmark: TextModeLandmark?
    @State private var deletingLandmark: TextModeLandmark?

    // History state
    @State private var historyQuery = ""
    @State private var historyStatusMessage: String?
    @State private var showingClearHistoryConfirmation = false

    // Destinations state
    @State private var selectedDestinationCategory = "All"

    // Search state
    @State private var searchQuery = ""
    @State private var expandedPlaceId: String?
    @State private var hydratedPlacesById: [String: GridSearchPlaceResult] = [:]
    @State private var hydratingPlaceId: String?
    @State private var placeHydrationError: String?
    @State private var searchFeedbackMessage: String?

    private var favoritesStore: LandmarkFavoritesStore {
        commerceInventoryStore.landmarkFavoritesStore
    }

    private var activeGridKey: String {
        let tileGrid = teleportStore.worldMapTileStore.currentGridKey
        return tileGrid.isEmpty ? lifecycleStore.lastGridKey : tileGrid
    }

    private var currentRegionSubtitle: String? {
        switch lifecycleStore.state {
        case .connected(let session):
            if let region = session.regionName, !region.isEmpty {
                return region
            }
        case .disconnected(let disconnected):
            if let region = disconnected.session.regionName, !region.isEmpty {
                return region
            }
        default:
            break
        }
        return nil
    }

    private var defaultLandmarkName: String {
        if let region = currentRegionSubtitle, !region.isEmpty {
            return region
        }
        return L10n.Shell.WorldMap.currentLocation.localized(in: locale)
    }

    private var allLandmarks: [TextModeLandmark] {
        commerceInventoryStore.landmarks()
    }

    private var landmarkTree: LandmarkFolderTree {
        LandmarkOrganizationPolicy.extractLandmarkFolderTree(
            from: commerceInventoryStore.inventorySnapshot
        )
    }

    private var filteredTreeLandmarks: [InventoryItemInfo] {
        LandmarkOrganizationPolicy.filterLandmarks(landmarkTree, query: landmarkSearchQuery)
    }

    private var activeGridHost: String? {
        let customUrl = lifecycleStore.lastCustomGridUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !customUrl.isEmpty,
              let host = URL(string: customUrl)?.host,
              !host.isEmpty
        else {
            return nil
        }
        return host
    }

    private var pinnedLandmarks: [TextModeLandmark] {
        favoritesStore.orderedPinnedLandmarks(from: allLandmarks)
    }

    private var allHistoryEntries: [TeleportHistoryEntry] {
        Array(navigation.teleportHistory.backStack.reversed())
            + navigation.teleportHistory.forwardStack
    }

    private var filteredHistoryEntries: [TeleportHistoryEntry] {
        TeleportHistoryFilter.filter(allHistoryEntries, query: historyQuery)
    }

    private var availableMoveFolders: [InventoryFolderInfo] {
        let folders = Array(commerceInventoryStore.inventorySnapshot.folders.values)
        return folders
            .filter { $0.typeDefault != 14 } // Exclude Trash (use Trash action instead)
            .sorted { lhs, rhs in
                if lhs.typeDefault == 3 && rhs.typeDefault != 3 { return true }
                if rhs.typeDefault == 3 && lhs.typeDefault != 3 { return false }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }

    var body: some View {
        let radii = ThemedToolChromeGeometry.panelCornerRadii(
            navChrome: theme.layout.navChrome,
            pack: theme.layout
        )
        let shape = radii.shape()
        let insetSurface = WorldToolInsetSurface.placesDrawer

        ThemedToolPanel(
            title: "Places",
            subtitle: currentRegionSubtitle,
            accentSlot: .primary,
            onClose: {
                focusedField = nil
                onClose()
            },
            closeTestTag: "places_drawer_close_button",
            headerActions: {
                quickHomeButton
            },
            content: {
                VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
                    slurlEntryBar
                    segmentBar
                    Divider()
                    ScrollView {
                        segmentBody
                            .padding(.bottom, insetSurface.requiresBottomSafeArea ? 8 : 0)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .frame(maxHeight: 420)
                }
            }
        )
        .background(
            theme.translucentSurfaceStyle(.ultraThinMaterial, reduceTransparency: reduceTransparency),
            in: shape
        )
        .accessibilityIdentifier("places_drawer")
        .onChange(of: focusedField) { _, field in
            worldInput?.textInputFocused = (field != nil)
        }
        .onDisappear {
            worldInput?.textInputFocused = false
            teleportStore.cancelInspectorDetailLookup()
        }
        .alert(
            L10n.Shell.Places.renameLandmarkTitle.key,
            isPresented: Binding(
                get: { renamingLandmark != nil },
                set: { presented in
                    if !presented {
                        renamingLandmark = nil
                    }
                }
            ),
            presenting: renamingLandmark
        ) { landmark in
            TextField(L10n.Shell.WorldMap.landmarkNameA11y.key, text: $renameDraft)
                .accessibilityIdentifier("places_rename_landmark_input")
            Button(L10n.Common.cancel.key, role: .cancel) {
                renamingLandmark = nil
            }
            Button(L10n.Shell.Inventory.rename.key) {
                commitRename(landmark)
            }
            .accessibilityIdentifier("places_rename_landmark_confirm")
        } message: { landmark in
            Text(
                L10n.Shell.Places.renameLandmarkMessage.formatted(
                    in: locale,
                    values: ["name": landmark.name]
                )
            )
        }
        .alert(
            L10n.Shell.Places.deleteLandmarkPermanentlyTitle.key,
            isPresented: Binding(
                get: { deletingLandmark != nil },
                set: { presented in
                    if !presented {
                        deletingLandmark = nil
                    }
                }
            ),
            presenting: deletingLandmark
        ) { landmark in
            Button(L10n.Common.cancel.key, role: .cancel) {
                deletingLandmark = nil
            }
            Button(L10n.Shell.Common.delete.key, role: .destructive) {
                commitPermanentDelete(landmark)
            }
            .accessibilityIdentifier("places_delete_landmark_confirm")
        } message: { landmark in
            Text(
                L10n.Shell.Places.deleteLandmarkPermanentlyMessage.formatted(
                    in: locale,
                    values: ["name": landmark.name]
                )
            )
        }
        .alert(
            L10n.Shell.Places.clearHistoryTitle.key,
            isPresented: $showingClearHistoryConfirmation
        ) {
            Button(L10n.Common.cancel.key, role: .cancel) {}
            Button(L10n.Shell.Places.clearHistoryConfirm.key, role: .destructive) {
                navigation.clearTeleportHistory()
                historyQuery = ""
            }
            .accessibilityIdentifier("places_clear_history_confirm")
        } message: {
            Text(L10n.Shell.Places.clearHistoryMessage.key)
        }
        .sheet(item: $movingLandmark) { landmark in
            moveLandmarkFolderSheet(for: landmark)
        }
        .sheet(item: $inspectingLandmark) { landmark in
            InventoryLandmarkInspectorSheet(
                landmark: landmark,
                onDismiss: { inspectingLandmark = nil },
                onNotice: { message in landmarkStatusMessage = message }
            )
            .linkpointScreenSurface()
        }
        .sheet(item: $qrSharePayload) { payload in
            LandmarkQRCodeShareSheet(payload: payload) {
                qrSharePayload = nil
            }
            .linkpointScreenSurface()
        }
        .alert(
            L10n.Shell.Places.newFolderTitle.key,
            isPresented: $showingNewFolderAlert
        ) {
            TextField(L10n.Shell.Places.newFolderNamePlaceholder.key, text: $newFolderName)
                .accessibilityIdentifier("places_new_folder_name_input")
            Button(L10n.Common.cancel.key, role: .cancel) {
                newFolderName = ""
                newFolderParentId = nil
            }
            Button(L10n.Shell.Common.create.key) {
                commitNewFolder()
            }
            .accessibilityIdentifier("places_new_folder_confirm")
        } message: {
            Text(
                L10n.Shell.Places.newFolderMessage.formatted(
                    in: locale,
                    values: ["parent": landmarkTree.rootName]
                )
            )
        }
    }

    // MARK: - Header Actions & SLurl Bar

    private var headerForegroundColor: Color {
        ThemedToolChromeGeometry.panelHeaderColors(
            navChrome: theme.layout.navChrome,
            accent: theme.accentRGB(for: .primary),
            accentSlot: .primary,
            scheme: theme.scheme,
            extra: theme.extra
        ).foreground.color
    }

    private var quickHomeButton: some View {
        Button {
            focusedField = nil
            navigation.teleportHome()
        } label: {
            Image(systemName: "house.fill")
                .linkpointFont(17)
                .foregroundStyle(headerForegroundColor)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.linkpointFocusable)
        .accessibilityLabel(L10n.Shell.AppShell.teleportHome.key)
        .accessibilityIdentifier("places_teleport_home_button")
    }

    private var slurlEntryBar: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
            HStack(spacing: theme.spacing(.compact)) {
                TextField(L10n.Shell.Automation.landmarkPlaceholder.key, text: $slurlInput)
                #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($focusedField, equals: .slurl)
                    .onSubmit { submitSlurl() }
                    .linkpointFont(.subheadline)
                    .linkpointPadding(.horizontal, .regular)
                    .frame(minHeight: 44)
                    .background(theme.scheme.surfaceVariant.color.opacity(0.65), in: theme.roundedRectangle(.small))
                    // Bevel per-field adoption (s2142):
                    // the Places SLurl well takes the
                    // s2066 text-field bevel host
                    // (sunken, rimless, enabled
                    // forwarded -- this field is
                    // never disabled; submit gates
                    // in submitSlurl), following
                    // s2138-c1199. The s2063 gate
                    // keeps every non-skeuomorph
                    // pack on the surfaceVariant
                    // well above unchanged; the
                    // overlay is decorative and
                    // hit-test-transparent, so entry,
                    // clear/Go siblings, a11y label
                    // and identifier, and the 44 pt
                    // minimum height are untouched.
                    // Corner is the pack cornerSmall
                    // floored at 8 pt, 0 when the
                    // pack geometry is rectangular.
                    .textFieldWellBevelHost(
                        enabled: true,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
                    .accessibilityLabel(L10n.Shell.Places.slurlDestinationA11y.key)
                    .accessibilityIdentifier("places_slurl_input")

                if !slurlInput.isEmpty {
                    Button {
                        slurlInput = ""
                        slurlError = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .linkpointFont(.subheadline)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.linkpointFocusableCircle)
                    .accessibilityLabel(L10n.Shell.Places.clearSlurlInputA11y.key)
                    .accessibilityIdentifier("places_slurl_clear_button")
                }

                Button {
                    submitSlurl()
                } label: {
                    Text(L10n.Shell.Common.go.key)
                        .linkpointFont(.subheadline, weight: .semibold)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(L10n.Shell.Places.teleportToSlurlA11y.key)
                .accessibilityIdentifier("places_slurl_teleport_button")
            }

            if let slurlError {
                Text(slurlError)
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.error.color)
                    .accessibilityIdentifier("places_slurl_error")
            }
        }
    }

    private var segmentBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: theme.spacing(.compact)) {
                ForEach(PlacesDrawerSegment.allCases) { segment in
                    let isSelected = selectedSegment == segment
                    ThemedHudChip(
                        label: segment.title,
                        systemImage: segment.systemImage,
                        active: isSelected,
                        selected: isSelected,
                        accessibilityId: "places_segment_\(segment.rawValue)",
                        onTap: {
                            selectedSegment = segment
                            if segment == .search,
                               teleportStore.gridSearchResults.places.isEmpty,
                               !teleportStore.gridSearchLoading {
                                teleportStore.performGridSearch(tab: .places, query: searchQuery)
                            }
                        }
                    )
                    .frame(minHeight: 44)
                    .accessibilityLabel(
                        L10n.Shell.Places.segmentTabA11y.formatted(
                            in: locale,
                            values: ["title": segment.title]
                        )
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var segmentBody: some View {
        switch selectedSegment {
        case .landmarks:
            landmarksSegmentView
        case .history:
            historySegmentView
        case .destinations:
            destinationsSegmentView
        case .search:
            searchSegmentView
        }
    }

    // MARK: - Segment 1: Landmarks CRUD & Favorites

    private var landmarksSegmentView: some View {
        let tree = landmarkTree
        let trimmedSearch = landmarkSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            HStack(spacing: theme.spacing(.cozy)) {
                Button {
                    showingCreateLandmarkForm.toggle()
                } label: {
                    Label(
                        showingCreateLandmarkForm ? "Hide Create Form" : "Create Landmark Here",
                        systemImage: showingCreateLandmarkForm ? "chevron.up" : "plus.circle.fill"
                    )
                    .linkpointFont(.subheadline, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(
                    showingCreateLandmarkForm
                        ? "Hide create landmark form"
                        : "Show create landmark form"
                )
                .accessibilityIdentifier("places_create_landmark_toggle")

                Button {
                    newFolderName = ""
                    newFolderParentId = tree.rootFolderId ?? commerceInventoryStore.inventorySnapshot.rootId
                    showingNewFolderAlert = true
                } label: {
                    Label(L10n.Shell.Places.newFolder.key, systemImage: "folder.badge.plus")
                        .linkpointFont(.subheadline, weight: .semibold)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled((tree.rootFolderId ?? commerceInventoryStore.inventorySnapshot.rootId) == nil)
                .accessibilityLabel(L10n.Shell.Places.newFolder.key)
                .accessibilityIdentifier("places_new_folder_button")
            }

            if showingCreateLandmarkForm {
                VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                    AccessibleLabeledField(L10n.Shell.WorldMap.landmarkNameA11y.key) {
                        TextField(defaultLandmarkName, text: $newLandmarkName)
                            .focused($focusedField, equals: .landmarkName)
                            .linkpointFont(.subheadline)
                            .linkpointPadding(.horizontal, .regular)
                            .frame(minHeight: 44)
                            .background(theme.scheme.surfaceVariant.color.opacity(0.65), in: theme.roundedRectangle(.small))
                            // Bevel per-field adoption
                            // (c1201): the create-
                            // landmark name well takes
                            // the s2066 text-field
                            // bevel host (sunken,
                            // rimless, enabled
                            // forwarded -- this field
                            // is never disabled; the
                            // save gates in
                            // createLandmarkHere),
                            // following s2138-s2144.
                            // The s2063 gate keeps
                            // every non-skeuomorph
                            // pack on the
                            // surfaceVariant well
                            // above unchanged; the
                            // overlay is decorative
                            // and
                            // hit-test-transparent, so
                            // entry, the description
                            // sibling, a11y label and
                            // identifier, and the
                            // 44 pt minimum height
                            // are untouched. Corner
                            // is the pack cornerSmall
                            // floored at 8 pt, 0 when
                            // the pack geometry is
                            // rectangular.
                            .textFieldWellBevelHost(
                                enabled: true,
                                isRectangular: theme.layout.cornerSmall == 0,
                                cornerSmallPt: theme.layout.cornerSmall)
                            .accessibilityLabel(L10n.Shell.WorldMap.landmarkNameA11y.key)
                            .accessibilityIdentifier("places_create_landmark_name_input")
                    }

                    AccessibleLabeledField(L10n.Shell.WorldMap.descriptionOptional.key) {
                        TextField(L10n.Shell.WorldMap.descriptionOptional.key, text: $newLandmarkDescription)
                            .focused($focusedField, equals: .landmarkDescription)
                            .linkpointFont(.subheadline)
                            .linkpointPadding(.horizontal, .regular)
                            .frame(minHeight: 44)
                            .background(theme.scheme.surfaceVariant.color.opacity(0.65), in: theme.roundedRectangle(.small))
                            // Bevel per-field adoption
                            // (s2145): the create-
                            // landmark description
                            // well takes the s2066
                            // text-field bevel host
                            // (sunken, rimless, enabled
                            // forwarded -- this field
                            // is never disabled; the
                            // save gates in
                            // createLandmarkHere),
                            // following s2138-s2144
                            // and c1201. The s2063
                            // gate keeps every
                            // non-skeuomorph pack on
                            // the surfaceVariant well
                            // above unchanged; the
                            // overlay is decorative
                            // and
                            // hit-test-transparent, so
                            // entry, the name sibling,
                            // a11y label and
                            // identifier, and the
                            // 44 pt minimum height
                            // are untouched. Corner
                            // is the pack cornerSmall
                            // floored at 8 pt, 0 when
                            // the pack geometry is
                            // rectangular.
                            .textFieldWellBevelHost(
                                enabled: true,
                                isRectangular: theme.layout.cornerSmall == 0,
                                cornerSmallPt: theme.layout.cornerSmall)
                            .accessibilityLabel(L10n.Shell.WorldMap.landmarkDescriptionA11y.key)
                            .accessibilityIdentifier("places_create_landmark_desc_input")
                    }

                    Button {
                        createLandmarkHere()
                    } label: {
                        Label(L10n.Shell.Places.saveLandmark.key, systemImage: "mappin.and.ellipse")
                            .linkpointFont(.subheadline, weight: .semibold)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel(L10n.Shell.Places.saveLandmarkAtCurrentA11y.key)
                    .accessibilityIdentifier("places_create_landmark_submit")
                }
                .linkpointPadding(.regular)
                .background(theme.scheme.surfaceVariant.color.opacity(0.35), in: theme.roundedRectangle(.small))
            }

            HStack(spacing: theme.spacing(.compact)) {
                AccessibleLabeledField(L10n.Shell.Places.searchLandmarksA11y.key) {
                    TextField(L10n.Shell.Places.searchLandmarksPlaceholder.key, text: $landmarkSearchQuery)
                    #if canImport(UIKit)
                        .textInputAutocapitalization(.never)
                    #endif
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .landmarkSearch)
                        .linkpointFont(.subheadline)
                        .linkpointPadding(.horizontal, .regular)
                        .frame(minHeight: 44)
                        .background(theme.scheme.surfaceVariant.color.opacity(0.65), in: theme.roundedRectangle(.small))
                        // Bevel per-field adoption
                        // (c1200): the landmark
                        // search well takes the s2066
                        // text-field bevel host
                        // (sunken, rimless, enabled
                        // forwarded -- this field is
                        // never disabled), following
                        // s2138-s2142. The s2063 gate
                        // keeps every non-skeuomorph
                        // pack on the surfaceVariant
                        // well above unchanged; the
                        // overlay is decorative and
                        // hit-test-transparent, so
                        // entry, the clear sibling,
                        // a11y label and identifier,
                        // and the 44 pt minimum
                        // height are untouched.
                        // Corner is the pack
                        // cornerSmall floored at
                        // 8 pt, 0 when the pack
                        // geometry is rectangular.
                        .textFieldWellBevelHost(
                            enabled: true,
                            isRectangular: theme.layout.cornerSmall == 0,
                            cornerSmallPt: theme.layout.cornerSmall)
                        .accessibilityLabel(L10n.Shell.Places.searchLandmarksA11y.key)
                        .accessibilityIdentifier("places_landmarks_search_input")
                }

                if !landmarkSearchQuery.isEmpty {
                    Button {
                        landmarkSearchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .linkpointFont(.subheadline)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.linkpointFocusableCircle)
                    .accessibilityLabel(L10n.Shell.Places.clearLandmarksSearchA11y.key)
                    .accessibilityIdentifier("places_landmarks_search_clear")
                }
            }

            if let landmarkStatusMessage {
                Text(landmarkStatusMessage)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("places_landmark_status")
            }

            if trimmedSearch.isEmpty, !pinnedLandmarks.isEmpty {
                VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                    Text(
                        L10n.Shell.Places.pinnedFavoritesCount.formatted(
                            in: locale,
                            values: ["count": "\(pinnedLandmarks.count)"]
                        )
                    )
                    .linkpointFont(.caption, weight: .semibold)
                    .foregroundStyle(.secondary)

                    ForEach(Array(pinnedLandmarks.enumerated()), id: \.element.id) { index, landmark in
                        landmarkRow(
                            landmark,
                            folderPath: nil,
                            isPinned: true,
                            pinnedIndex: index,
                            pinnedCount: pinnedLandmarks.count
                        )
                    }
                }
            }

            VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                let totalCount = trimmedSearch.isEmpty ? tree.allLandmarks.count : filteredTreeLandmarks.count
                Text(
                    L10n.Shell.Places.savedLandmarksCount.formatted(
                        in: locale,
                        values: ["count": "\(totalCount)"]
                    )
                )
                .linkpointFont(.caption, weight: .semibold)
                .foregroundStyle(.secondary)

                if !trimmedSearch.isEmpty {
                    if filteredTreeLandmarks.isEmpty {
                        Text(
                            L10n.Shell.Places.noMatchingLandmarks.formatted(
                                in: locale,
                                values: ["query": trimmedSearch]
                            )
                        )
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .linkpointPadding(.vertical, .cozy)
                        .accessibilityIdentifier("places_landmarks_no_matches")
                    } else {
                        ForEach(filteredTreeLandmarks) { item in
                            let tmLandmark = TextModeLandmark(id: item.id.uuidString, name: item.name)
                            landmarkRow(
                                tmLandmark,
                                itemInfo: item,
                                folderPath: tree.folderPathByItemId[item.id],
                                isPinned: favoritesStore.isPinned(tmLandmark.id),
                                pinnedIndex: nil,
                                pinnedCount: pinnedLandmarks.count
                            )
                        }
                    }
                } else if tree.isEmpty {
                    VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                        Text(L10n.Shell.WorldMap.noLandmarksSaved.key)
                            .linkpointFont(.subheadline, weight: .semibold)
                        Text(L10n.Shell.WorldMap.noLandmarksHint.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .linkpointPadding(.vertical, .cozy)
                } else {
                    ForEach(tree.rootLandmarks) { item in
                        let tmLandmark = TextModeLandmark(id: item.id.uuidString, name: item.name)
                        landmarkRow(
                            tmLandmark,
                            itemInfo: item,
                            folderPath: nil,
                            isPinned: favoritesStore.isPinned(tmLandmark.id),
                            pinnedIndex: nil,
                            pinnedCount: pinnedLandmarks.count
                        )
                    }

                    ForEach(tree.subfolders) { folder in
                        AnyView(landmarkFolderDisclosure(folder, tree: tree))
                    }

                    if let otherNode = tree.otherFoldersNode {
                        DisclosureGroup(isExpanded: $otherFoldersExpanded) {
                            VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                                ForEach(otherNode.directLandmarks) { item in
                                    let tmLandmark = TextModeLandmark(id: item.id.uuidString, name: item.name)
                                    landmarkRow(
                                        tmLandmark,
                                        itemInfo: item,
                                        folderPath: tree.folderPathByItemId[item.id],
                                        isPinned: favoritesStore.isPinned(tmLandmark.id),
                                        pinnedIndex: nil,
                                        pinnedCount: pinnedLandmarks.count
                                    )
                                }
                            }
                            .linkpointPadding(.top, .compact)
                        } label: {
                            HStack(spacing: theme.spacing(.cozy)) {
                                Image(systemName: "folder.badge.questionmark")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                                Text(L10n.Shell.Places.otherFolders.key)
                                    .linkpointFont(.subheadline, weight: .semibold)
                                    .foregroundStyle(theme.scheme.onSurface.color)
                                Spacer()
                                Text("\(otherNode.totalLandmarkCount)")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("places_landmark_other_folders")
                    }
                }
            }
        }
    }

    private func landmarkFolderDisclosure(
        _ node: LandmarkFolderNode,
        tree: LandmarkFolderTree
    ) -> some View {
        let isExpandedBinding = Binding<Bool>(
            get: {
                guard let folderId = node.folderId else { return false }
                return expandedFolderIds.contains(folderId)
            },
            set: { expanded in
                guard let folderId = node.folderId else { return }
                if expanded {
                    expandedFolderIds.insert(folderId)
                    fetchLandmarkSubfolderIfNeeded(node)
                } else {
                    expandedFolderIds.remove(folderId)
                }
            }
        )

        return DisclosureGroup(isExpanded: isExpandedBinding) {
            VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                if let folderId = node.folderId, loadingFolderIds.contains(folderId) {
                    Text(L10n.Shell.Places.loadingFolder.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .linkpointPadding(.vertical, .compact)
                        .accessibilityIdentifier("places_folder_loading_\(folderId.uuidString)")
                } else if node.directLandmarks.isEmpty && node.subfolders.isEmpty {
                    Text(L10n.Shell.Places.emptyFolder.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .linkpointPadding(.vertical, .compact)
                } else {
                    ForEach(node.directLandmarks) { item in
                        let tmLandmark = TextModeLandmark(id: item.id.uuidString, name: item.name)
                        landmarkRow(
                            tmLandmark,
                            itemInfo: item,
                            folderPath: nil,
                            isPinned: favoritesStore.isPinned(tmLandmark.id),
                            pinnedIndex: nil,
                            pinnedCount: pinnedLandmarks.count
                        )
                    }
                    ForEach(node.subfolders) { child in
                        AnyView(landmarkFolderDisclosure(child, tree: tree))
                    }
                }
            }
            .linkpointPadding(.top, .compact)
        } label: {
            HStack(spacing: theme.spacing(.cozy)) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(theme.scheme.primary.color)
                    .accessibilityHidden(true)
                Text(node.name)
                    .linkpointFont(.subheadline, weight: .semibold)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .lineLimit(1)
                Spacer()
                if node.isLoaded {
                    Text("\(node.totalLandmarkCount)")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 44)
        }
        .accessibilityIdentifier("places_landmark_folder_\(node.id)")
    }

    private func landmarkRow(
        _ landmark: TextModeLandmark,
        itemInfo: InventoryItemInfo? = nil,
        folderPath: String? = nil,
        isPinned: Bool,
        pinnedIndex: Int?,
        pinnedCount: Int
    ) -> some View {
        let resolvedItemInfo = itemInfo ?? resolveInventoryItem(for: landmark)

        return HStack(spacing: theme.spacing(.compact)) {
            Button {
                focusedField = nil
                navigation.teleportToLandmark(id: landmark.id, name: landmark.name)
            } label: {
                HStack(spacing: theme.spacing(.cozy)) {
                    Image(systemName: isPinned ? "star.fill" : "mappin.circle.fill")
                        .foregroundStyle(isPinned ? theme.scheme.primary.color : .secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(landmark.name)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(theme.scheme.onSurface.color)
                            .lineLimit(1)
                        if let folderPath, !folderPath.isEmpty {
                            Text(folderPath)
                                .linkpointFont(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityLabel(
                L10n.Shell.Places.teleportToNameA11y.formatted(
                    in: locale,
                    values: ["name": landmark.name]
                )
            )
            .accessibilityIdentifier("places_landmark_teleport_\(landmark.id)")

            if let pinnedIndex {
                Button {
                    favoritesStore.moveUp(landmark.id)
                } label: {
                    Image(systemName: "chevron.up")
                        .linkpointFont(.caption)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.linkpointFocusable)
                .disabled(pinnedIndex == 0)
                .accessibilityLabel(
                    L10n.Shell.Places.moveEarlierInFavoritesA11y.formatted(
                        in: locale,
                        values: ["name": landmark.name]
                    )
                )
                .accessibilityIdentifier("places_landmark_move_up_\(landmark.id)")

                Button {
                    favoritesStore.moveDown(landmark.id)
                } label: {
                    Image(systemName: "chevron.down")
                        .linkpointFont(.caption)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.linkpointFocusable)
                .disabled(pinnedIndex + 1 >= pinnedCount)
                .accessibilityLabel(
                    L10n.Shell.Places.moveLaterInFavoritesA11y.formatted(
                        in: locale,
                        values: ["name": landmark.name]
                    )
                )
                .accessibilityIdentifier("places_landmark_move_down_\(landmark.id)")
            }

            Button {
                favoritesStore.togglePin(landmark.id)
            } label: {
                Image(systemName: isPinned ? "star.fill" : "star")
                    .linkpointFont(.subheadline)
                    .foregroundStyle(isPinned ? theme.scheme.primary.color : .secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityLabel(
                isPinned
                    ? "Unpin \(landmark.name) from favorites"
                    : "Pin \(landmark.name) to favorites"
            )
            .accessibilityIdentifier("places_landmark_pin_\(landmark.id)")

            Menu {
                if let resolvedItemInfo {
                    Button {
                        inspectingLandmark = resolvedItemInfo
                    } label: {
                        Label(L10n.Shell.Places.aboutLandmark.key, systemImage: "info.circle")
                    }

                    Button {
                        copySlurlForLandmark(resolvedItemInfo)
                    } label: {
                        Label(L10n.Shell.Places.copySlurl.key, systemImage: "doc.on.doc")
                    }

                    Button {
                        showLandmarkOnMap(resolvedItemInfo)
                    } label: {
                        Label(L10n.Shell.Places.showOnMap.key, systemImage: "map")
                    }

                    Button {
                        shareQrForLandmark(resolvedItemInfo)
                    } label: {
                        Label(L10n.Shell.Places.shareQr.key, systemImage: "qrcode")
                    }

                    Divider()
                }

                Button {
                    renameDraft = landmark.name
                    renamingLandmark = landmark
                } label: {
                    Label(L10n.Shell.Inventory.rename.key, systemImage: "pencil")
                }

                Button {
                    movingLandmark = landmark
                } label: {
                    Label(L10n.Shell.Places.moveToFolder.key, systemImage: "folder")
                }

                Button {
                    trashLandmark(landmark)
                } label: {
                    Label(L10n.Shell.Inventory.moveToTrash.key, systemImage: "trash")
                }

                Button(role: .destructive) {
                    deletingLandmark = landmark
                } label: {
                    Label(L10n.Shell.Inventory.deletePermanently.key, systemImage: "trash.fill")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .linkpointFont(.subheadline)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(
                L10n.Shell.Places.manageLandmarkA11y.formatted(
                    in: locale,
                    values: ["name": landmark.name]
                )
            )
            .accessibilityIdentifier("places_landmark_actions_\(landmark.id)")
        }
        .linkpointPadding(.horizontal, .cozy)
        .background(theme.scheme.surfaceVariant.color.opacity(0.35), in: theme.roundedRectangle(.small))
    }

    private func moveLandmarkFolderSheet(for landmark: TextModeLandmark) -> some View {
        let destinations = landmarkTree.destinationFolders

        return ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                if !destinations.isEmpty {
                    ForEach(destinations) { dest in
                        Button {
                            commitMove(landmark, toFolderId: dest.folderId, folderName: dest.name)
                        } label: {
                            HStack(spacing: theme.spacing(.regular)) {
                                Image(systemName: dest.depth == 0 ? "mappin.and.ellipse" : "folder")
                                    .foregroundStyle(theme.scheme.primary.color)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                    Text(dest.name)
                                        .linkpointFont(.body)
                                        .foregroundStyle(theme.scheme.onSurface.color)
                                    if dest.depth > 0 {
                                        Text(dest.path)
                                            .linkpointFont(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.leading, CGFloat(dest.depth) * 14 + 12)
                            .linkpointPadding(.trailing, .regular)
                            .frame(minHeight: 44)
                            .background(
                                theme.scheme.surfaceVariant.color.opacity(0.45),
                                in: theme.roundedRectangle(.small)
                            )
                        }
                        .buttonStyle(.linkpointFocusable)
                        .accessibilityLabel(
                            L10n.Shell.Places.moveLandmarkToFolderA11y.formatted(
                                in: locale,
                                values: [
                                    "name": landmark.name,
                                    "folder": dest.path,
                                ]
                            )
                        )
                        .accessibilityIdentifier("places_move_folder_\(dest.folderId.uuidString)")
                    }
                } else if availableMoveFolders.isEmpty {
                    Text(L10n.Shell.Places.noInventoryFoldersLoaded.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding()
                } else {
                    ForEach(availableMoveFolders) { folder in
                        Button {
                            commitMove(landmark, toFolderId: folder.id, folderName: folder.name)
                        } label: {
                            HStack(spacing: theme.spacing(.regular)) {
                                Image(systemName: folder.typeDefault == 3 ? "mappin.and.ellipse" : "folder")
                                    .foregroundStyle(theme.scheme.primary.color)
                                Text(folder.name)
                                    .linkpointFont(.body)
                                    .foregroundStyle(theme.scheme.onSurface.color)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .linkpointPadding(.horizontal, .regular)
                            .frame(minHeight: 44)
                            .background(
                                theme.scheme.surfaceVariant.color.opacity(0.45),
                                in: theme.roundedRectangle(.small)
                            )
                        }
                        .buttonStyle(.linkpointFocusable)
                        .accessibilityLabel(
                            L10n.Shell.Places.moveLandmarkToFolderA11y.formatted(
                                in: locale,
                                values: [
                                    "name": landmark.name,
                                    "folder": folder.name,
                                ]
                            )
                        )
                        .accessibilityIdentifier("places_move_folder_\(folder.id.uuidString)")
                    }
                }
            }
            .padding()
        }
        .linkpointSheetChrome(
            title: "Move \"\(landmark.name)\"",
            dismissLabel: L10n.Common.cancel,
            dismissPlacement: .cancellationAction,
            onDismiss: { movingLandmark = nil }
        )
    }

    // MARK: - Segment 2: Teleport History

    private var historySegmentView: some View {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let sections = LandmarkOrganizationPolicy.groupHistoryByDate(
            filteredHistoryEntries,
            nowMs: nowMs
        )

        return VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            HStack(spacing: theme.spacing(.cozy)) {
                Button {
                    focusedField = nil
                    navigation.teleportBack()
                } label: {
                    Label(L10n.Common.back.key, systemImage: "chevron.backward")
                        .linkpointFont(.subheadline, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!navigation.canGoBack)
                .accessibilityLabel(L10n.Shell.Places.teleportBackA11y.key)
                .accessibilityIdentifier("places_history_back_button")

                Button {
                    focusedField = nil
                    navigation.teleportForward()
                } label: {
                    Label(L10n.Shell.Docked.forward.key, systemImage: "chevron.forward")
                        .linkpointFont(.subheadline, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!navigation.canGoForward)
                .accessibilityLabel(L10n.Shell.Places.teleportForwardA11y.key)
                .accessibilityIdentifier("places_history_forward_button")

                Button(role: .destructive) {
                    focusedField = nil
                    showingClearHistoryConfirmation = true
                } label: {
                    Image(systemName: "trash")
                        .linkpointFont(.subheadline, weight: .semibold)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(allHistoryEntries.isEmpty)
                .accessibilityLabel(L10n.Teleport.clearHistory.key)
                .accessibilityIdentifier(TeleportHistoryDropdownPolicy.clearAllTag)
            }

            HStack(spacing: theme.spacing(.compact)) {
                TextField(TeleportHistoryDropdownPolicy.searchPlaceholder, text: $historyQuery)
                #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .historySearch)
                    .linkpointFont(.subheadline)
                    .linkpointPadding(.horizontal, .regular)
                    .frame(minHeight: 44)
                    .background(theme.scheme.surfaceVariant.color.opacity(0.65), in: theme.roundedRectangle(.small))
                    // Bevel per-field adoption
                    // (s2144): the Places history
                    // search well takes the s2066
                    // text-field bevel host
                    // (sunken, rimless, enabled
                    // forwarded -- this field is
                    // never disabled), following
                    // s2138-s2143. The s2063 gate
                    // keeps every non-skeuomorph
                    // pack on the surfaceVariant
                    // well above unchanged; the
                    // overlay is decorative and
                    // hit-test-transparent, so
                    // entry, the clear sibling,
                    // a11y label and identifier,
                    // and the 44 pt minimum
                    // height are untouched.
                    // Corner is the pack
                    // cornerSmall floored at 8 pt,
                    // 0 when the pack geometry is
                    // rectangular.
                    .textFieldWellBevelHost(
                        enabled: true,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
                    .accessibilityLabel(TeleportHistoryDropdownPolicy.searchPlaceholder)
                    .accessibilityIdentifier(TeleportHistoryDropdownPolicy.defaultSearchTag)

                if !historyQuery.isEmpty {
                    Button {
                        historyQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .linkpointFont(.subheadline)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.linkpointFocusableCircle)
                    .accessibilityLabel(TeleportHistoryDropdownPolicy.clearSearchLabel)
                    .accessibilityIdentifier(
                        TeleportHistoryDropdownPolicy.searchClearTag(
                            searchTag: TeleportHistoryDropdownPolicy.defaultSearchTag
                        )
                    )
                }
            }

            if let historyStatusMessage {
                Text(historyStatusMessage)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("places_history_status")
            }

            if allHistoryEntries.isEmpty {
                VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                    Text(TeleportHistoryDropdownPolicy.emptyTitle)
                        .linkpointFont(.subheadline, weight: .semibold)
                    Text(TeleportHistoryDropdownPolicy.emptySubtitle)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                .linkpointPadding(.vertical, .cozy)
            } else if sections.isEmpty {
                VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                    Text(TeleportHistoryDropdownPolicy.noMatchText(query: historyQuery))
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                    Button(TeleportHistoryDropdownPolicy.showAllTitle(count: allHistoryEntries.count)) {
                        historyQuery = ""
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityLabel(L10n.Shell.Places.showAllRecentTeleportsA11y.key)
                    .accessibilityIdentifier("places_history_show_all")
                }
                .linkpointPadding(.vertical, .compact)
            } else {
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                        Text(historyBucketLabel(section.bucket))
                            .linkpointFont(.caption, weight: .semibold)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("places_history_section_\(section.bucket.rawValue)")

                        ForEach(Array(section.entries.enumerated()), id: \.offset) { index, entry in
                            historyRow(entry, index: index, nowMs: nowMs)
                        }
                    }
                }
            }
        }
    }

    private func historyBucketLabel(_ bucket: LandmarkHistoryDateBucket) -> LocalizedStringKey {
        switch bucket {
        case .today:
            return L10n.Shell.Places.historyToday.key
        case .yesterday:
            return L10n.Shell.Places.historyYesterday.key
        case .earlier:
            return L10n.Shell.Places.historyEarlier.key
        }
    }

    private func historyRow(
        _ entry: TeleportHistoryEntry,
        index: Int,
        nowMs: Int64
    ) -> some View {
        HStack(spacing: theme.spacing(.compact)) {
            Button {
                focusedField = nil
                teleportToHistoryEntry(entry)
            } label: {
                HStack(spacing: theme.spacing(.cozy)) {
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(entry.regionName)
                            .linkpointFont(.subheadline, weight: .semibold)
                            .foregroundStyle(theme.scheme.onSurface.color)
                            .lineLimit(1)
                        Text(TeleportHistoryDropdownPolicy.itemSubtitle(entry, nowMs: nowMs))
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    TeleportRegionHealthBadge(
                        health: teleportStore.regionHealth(forRegion: entry.regionName)
                    )

                    Image(systemName: "arrow.right.circle.fill")
                        .foregroundStyle(theme.scheme.primary.color)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityLabel(TeleportHistoryDropdownPolicy.itemAccessibilityLabel(entry))
            .accessibilityIdentifier(
                TeleportHistoryDropdownPolicy.itemTag(
                    prefix: TeleportHistoryDropdownPolicy.defaultItemTagPrefix,
                    index: index
                )
            )

            Menu {
                Button {
                    let slurl = LandmarkOrganizationPolicy.formatSlurl(
                        for: entry,
                        gridHost: activeGridHost
                    )
                    PlatformBridge.copyToClipboard(slurl)
                    historyStatusMessage = L10n.Shell.Places.slurlCopiedFeedback.localized(in: locale)
                } label: {
                    Label(L10n.Shell.Places.copySlurl.key, systemImage: "doc.on.doc")
                }

                Button {
                    saveHistoryEntryAsLandmark(entry)
                } label: {
                    Label(L10n.Shell.Places.saveAsLandmark.key, systemImage: "mappin.and.ellipse")
                }

                Button {
                    showHistoryEntryOnMap(entry)
                } label: {
                    Label(L10n.Shell.Places.showOnMap.key, systemImage: "map")
                }

                Button {
                    let slurl = LandmarkOrganizationPolicy.formatSlurl(
                        for: entry,
                        gridHost: activeGridHost
                    )
                    qrSharePayload = LandmarkQRSharePayload(
                        title: entry.regionName,
                        slurl: slurl
                    )
                } label: {
                    Label(L10n.Shell.Places.shareQr.key, systemImage: "qrcode")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .linkpointFont(.subheadline)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(
                L10n.Shell.Places.historyActionsA11y.formatted(
                    in: locale,
                    values: ["region": entry.regionName]
                )
            )
            .accessibilityIdentifier("places_history_actions_\(index)")
        }
        .linkpointPadding(.horizontal, .regular)
        .linkpointPadding(.vertical, .compact)
        .background(theme.scheme.surfaceVariant.color.opacity(0.35), in: theme.roundedRectangle(.small))
    }

    // MARK: - Segment 3: Grid-Aware Destinations

    private var destinationsSegmentView: some View {
        let isSupported = DestinationGuideCatalog.isSupported(gridKey: activeGridKey)
        let allDestinations = DestinationGuideCatalog.destinations(forGridKey: activeGridKey)
        let categories = ["All"] + DestinationGuideCatalog.categories(forGridKey: activeGridKey)
        let filtered = selectedDestinationCategory == "All"
            ? allDestinations
            : allDestinations.filter { $0.category == selectedDestinationCategory }

        return VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            if !isSupported || allDestinations.isEmpty {
                VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                    Label(
                        L10n.Shell.WorldMap.destinationGuideUnavailableTitle.key,
                        systemImage: "sparkles"
                    )
                    .linkpointFont(.subheadline, weight: .semibold)
                    Text(L10n.Shell.WorldMap.destinationGuideUnavailableDetail.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                .linkpointPadding(.vertical, .cozy)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("places_destinations_empty")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: theme.spacing(.compact)) {
                        ForEach(categories, id: \.self) { category in
                            let isSelected = selectedDestinationCategory == category
                            ThemedHudChip(
                                label: category,
                                active: isSelected,
                                selected: isSelected,
                                accessibilityId: "places_destination_category_\(category.lowercased())",
                                onTap: { selectedDestinationCategory = category }
                            )
                            .frame(minHeight: 44)
                            .accessibilityLabel(
                                L10n.Shell.Places.destinationsCategoryA11y.formatted(
                                    in: locale,
                                    values: ["category": category]
                                )
                            )
                        }
                    }
                }

                ForEach(filtered) { destination in
                    VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                        HStack(alignment: .top, spacing: theme.spacing(.cozy)) {
                            VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                Text(destination.name)
                                    .linkpointFont(.subheadline, weight: .semibold)
                                Text(destination.category)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(destination.maturity)
                                .linkpointFont(.caption2)
                                .linkpointPadding(.horizontal, .cozy)
                                .linkpointPadding(.vertical, .micro)
                                .background(.quaternary, in: Capsule())
                        }

                        if !destination.summary.isEmpty {
                            Text(destination.summary)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }

                        HStack {
                            if let parsed = destination.parsedDestination {
                                TeleportRegionHealthBadge(
                                    health: teleportStore.regionHealth(forRegion: parsed.region)
                                )
                            }
                            Spacer()
                            Button(L10n.Shell.AppShell.teleportAction.key) {
                                focusedField = nil
                                if let parsed = destination.parsedDestination {
                                    navigation.teleportToSlurl(parsed)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .frame(minWidth: 44, minHeight: 44)
                            .disabled(destination.parsedDestination == nil)
                            .accessibilityLabel(
                                L10n.Shell.Places.teleportToNameA11y.formatted(
                                    in: locale,
                                    values: ["name": destination.name]
                                )
                            )
                            .accessibilityIdentifier("places_destination_teleport_\(destination.id)")
                        }
                    }
                    .linkpointPadding(.regular)
                    .background(theme.scheme.surfaceVariant.color.opacity(0.35), in: theme.roundedRectangle(.small))
                }
            }
        }
    }

    // MARK: - Segment 4: Live Places Directory Search & Inline Inspector

    private var searchSegmentView: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            HStack(spacing: theme.spacing(.compact)) {
                TextField(GridSearchTab.places.placeholder, text: $searchQuery)
                #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($focusedField, equals: .directorySearch)
                    .onSubmit { runPlacesSearch() }
                    .linkpointFont(.subheadline)
                    .linkpointPadding(.horizontal, .regular)
                    .frame(minHeight: 44)
                    .background(theme.scheme.surfaceVariant.color.opacity(0.65), in: theme.roundedRectangle(.small))
                    // Bevel per-field adoption
                    // (s2143): the Places directory
                    // search well takes the s2066
                    // text-field bevel host
                    // (sunken, rimless, enabled
                    // forwarded -- this field is
                    // never disabled; submit gates
                    // in runPlacesSearch),
                    // following s2138-c1200. The
                    // s2063 gate keeps every
                    // non-skeuomorph pack on the
                    // surfaceVariant well above
                    // unchanged; the overlay is
                    // decorative and
                    // hit-test-transparent, so
                    // entry, clear/Search
                    // siblings, a11y label and
                    // identifier, and the 44 pt
                    // minimum height are
                    // untouched. Corner is the
                    // pack cornerSmall floored at
                    // 8 pt, 0 when the pack
                    // geometry is rectangular.
                    .textFieldWellBevelHost(
                        enabled: true,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
                    .accessibilityLabel(L10n.Shell.Places.searchGridPlacesA11y.key)
                    .accessibilityIdentifier("places_search_input")

                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                        runPlacesSearch()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .linkpointFont(.subheadline)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.linkpointFocusableCircle)
                    .accessibilityLabel(L10n.Shell.Places.clearPlacesSearchA11y.key)
                    .accessibilityIdentifier("places_search_clear_button")
                }

                Button(L10n.Common.search.key) {
                    runPlacesSearch()
                }
                .buttonStyle(.borderedProminent)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel(L10n.Shell.Places.searchPlacesA11y.key)
                .accessibilityIdentifier("places_search_submit_button")
            }

            if let status = teleportStore.gridSearchStatusMessage, !status.isEmpty {
                Text(status)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }

            if let searchFeedbackMessage {
                Text(searchFeedbackMessage)
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.error.color)
            }

            if teleportStore.gridSearchLoading {
                AccessibleLoadingStateView("Searching places…")
                    .frame(maxWidth: .infinity)
                    .linkpointPadding(.vertical, .regular)
            } else if teleportStore.gridSearchResults.places.isEmpty {
                Text(L10n.Shell.Places.noPlacesFound.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .linkpointPadding(.vertical, .cozy)
            } else {
                ForEach(teleportStore.gridSearchResults.places) { place in
                    searchPlaceCard(place)
                }
            }
        }
    }

    private func searchPlaceCard(_ place: GridSearchPlaceResult) -> some View {
        let resolved = hydratedPlacesById[place.id]
            ?? (teleportStore.resolvedInspectorPlace?.id == place.id ? teleportStore.resolvedInspectorPlace : nil)
            ?? place
        let isExpanded = expandedPlaceId == place.id
        let coords = resolved.directoryCoords

        return VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            HStack(spacing: theme.spacing(.cozy)) {
                Button {
                    togglePlaceInspector(place)
                } label: {
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(resolved.name)
                            .linkpointFont(.subheadline, weight: .semibold)
                            .foregroundStyle(theme.scheme.onSurface.color)
                            .lineLimit(1)
                        Text(resolved.rowSubtitle)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.linkpointFocusable)
                .accessibilityLabel(
                    isExpanded
                        ? "Collapse details for \(resolved.name)"
                        : "Inspect details for \(resolved.name)"
                )
                .accessibilityValue(
                    ExpandableStateLabels.resolve(expanded: isExpanded, in: locale)
                )
                .accessibilityIdentifier("places_search_inspect_\(place.id)")

                Button {
                    focusedField = nil
                    teleportToSearchPlace(resolved)
                } label: {
                    Text(L10n.Shell.AppShell.teleportAction.key)
                        .linkpointFont(.caption, weight: .semibold)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(
                    L10n.Shell.Places.teleportToNameA11y.formatted(
                        in: locale,
                        values: ["name": resolved.name]
                    )
                )
                .accessibilityIdentifier("places_search_teleport_\(place.id)")
            }

            if isExpanded {
                Divider()
                VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                    if hydratingPlaceId == place.id {
                        AccessibleLoadingStateView("Loading place details…")
                            .linkpointPadding(.vertical, .compact)
                    } else if let placeHydrationError {
                        Text(placeHydrationError)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if !resolved.description.isEmpty {
                        Text(resolved.description)
                            .linkpointFont(.caption)
                    }

                    HStack(spacing: theme.spacing(.regular)) {
                        Text(
                            L10n.Shell.Places.regionLabel.formatted(
                                in: locale,
                                values: [
                                    "region": resolved.simName.isEmpty
                                        ? L10n.Shell.Docked.unknown.localized(in: locale)
                                        : resolved.simName,
                                ]
                            )
                        )
                        .linkpointFont(.caption2)
                        .foregroundStyle(.secondary)
                        Text(
                            L10n.Shell.Places.ratingLabel.formatted(
                                in: locale,
                                values: ["rating": coords.maturityLabel]
                            )
                        )
                        .linkpointFont(.caption2)
                        .foregroundStyle(.secondary)
                    }

                    HStack(spacing: theme.spacing(.regular)) {
                        Text(
                            L10n.Shell.Places.landingLabel.formatted(
                                in: locale,
                                values: [
                                    "x": "\(Int(coords.localX))",
                                    "y": "\(Int(coords.localY))",
                                    "z": "\(Int(coords.localZ))",
                                ]
                            )
                        )
                        .linkpointFont(.caption2)
                        .foregroundStyle(.secondary)
                        if resolved.area > 0 {
                            Text(
                                L10n.Shell.Places.areaSqmLabel.formatted(
                                    in: locale,
                                    values: ["area": "\(resolved.area)"]
                                )
                            )
                            .linkpointFont(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("places_search_inspector_\(place.id)")
            }
        }
        .linkpointPadding(.regular)
        .background(theme.scheme.surfaceVariant.color.opacity(0.35), in: theme.roundedRectangle(.small))
    }

    // MARK: - Actions

    private func submitSlurl() {
        focusedField = nil
        let trimmed = slurlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            slurlError = "Enter a SLurl or Region/x/y/z destination."
            return
        }
        let parsed = SlurlParser.parse(trimmed)
            ?? (trimmed.contains("://") ? nil : SlurlParser.parse("secondlife://\(trimmed)"))
        guard let dest = parsed else {
            slurlError = "Enter a valid SLurl (for example secondlife://Region/128/128/25)."
            return
        }
        slurlError = nil
        navigation.teleportToSlurl(dest)
    }

    private func createLandmarkHere() {
        focusedField = nil
        let trimmedName = newLandmarkName.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetName = trimmedName.isEmpty ? defaultLandmarkName : trimmedName
        let trimmedDesc = newLandmarkDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let created = commerceInventoryStore.createLandmark(name: targetName, description: trimmedDesc)
        if created {
            landmarkStatusMessage = "Created landmark \"\(targetName)\"."
            newLandmarkName = ""
            newLandmarkDescription = ""
            showingCreateLandmarkForm = false
        } else {
            landmarkStatusMessage = "Could not create landmark right now."
        }
    }

    private func commitRename(_ landmark: TextModeLandmark) {
        let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        renamingLandmark = nil
        guard !trimmed.isEmpty, let uuid = UUID(uuidString: landmark.id) else {
            landmarkStatusMessage = "Landmark name cannot be empty."
            return
        }
        commerceInventoryStore.renameInventoryItem(itemId: uuid, newName: trimmed) { error in
            Task { @MainActor in
                if let error {
                    landmarkStatusMessage = "Rename failed: \(error.localizedDescription)"
                } else {
                    landmarkStatusMessage = "Renamed landmark to \"\(trimmed)\"."
                }
            }
        }
    }

    private func commitMove(_ landmark: TextModeLandmark, toFolderId folderId: UUID, folderName: String) {
        movingLandmark = nil
        guard let uuid = UUID(uuidString: landmark.id) else {
            landmarkStatusMessage = "Invalid landmark identifier."
            return
        }
        commerceInventoryStore.moveInventoryItem(itemId: uuid, newFolderId: folderId, newName: "") { error in
            Task { @MainActor in
                if let error {
                    landmarkStatusMessage = "Move failed: \(error.localizedDescription)"
                } else {
                    landmarkStatusMessage = "Moved \"\(landmark.name)\" to \"\(folderName)\"."
                }
            }
        }
    }

    private func fetchLandmarkSubfolderIfNeeded(_ node: LandmarkFolderNode) {
        guard !node.isLoaded,
              let folderId = node.folderId,
              !loadingFolderIds.contains(folderId)
        else {
            return
        }
        loadingFolderIds.insert(folderId)
        commerceInventoryStore.fetchInventoryFolder(id: folderId) { _ in
            Task { @MainActor in
                loadingFolderIds.remove(folderId)
            }
        }
    }

    private func commitNewFolder() {
        let trimmed = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let parentId = newFolderParentId else {
            newFolderName = ""
            newFolderParentId = nil
            return
        }
        newFolderName = ""
        newFolderParentId = nil
        commerceInventoryStore.createInventoryFolder(parentId: parentId, name: trimmed) { error in
            Task { @MainActor in
                if let error {
                    landmarkStatusMessage = L10n.Shell.Places.newFolderFailedFeedback.formatted(
                        in: locale,
                        values: ["error": error.localizedDescription]
                    )
                } else {
                    landmarkStatusMessage = L10n.Shell.Places.newFolderCreatedFeedback.formatted(
                        in: locale,
                        values: ["name": trimmed]
                    )
                }
            }
        }
    }

    private func resolveInventoryItem(for landmark: TextModeLandmark) -> InventoryItemInfo? {
        guard let uuid = UUID(uuidString: landmark.id) else { return nil }
        return commerceInventoryStore.inventorySnapshot.findItem(id: uuid)
    }

    private func copySlurlForLandmark(_ item: InventoryItemInfo) {
        if let resolved = LandmarkOrganizationPolicy.resolveCachedOrHintDestination(
            item: item,
            snapshot: commerceInventoryStore.inventorySnapshot,
            cachedDestinations: commerceInventoryStore.cachedLandmarkDestinations,
            gridHost: activeGridHost
        ) {
            PlatformBridge.copyToClipboard(resolved.slurl)
            landmarkStatusMessage = L10n.Shell.Places.slurlCopiedFeedback.localized(in: locale)
        } else {
            inspectingLandmark = item
        }
    }

    private func showLandmarkOnMap(_ item: InventoryItemInfo) {
        if let resolved = LandmarkOrganizationPolicy.resolveCachedOrHintDestination(
               item: item,
               snapshot: commerceInventoryStore.inventorySnapshot,
               cachedDestinations: commerceInventoryStore.cachedLandmarkDestinations,
               gridHost: activeGridHost
           ),
           navigation.focusWorldMap(
               destination: resolved.destination,
               label: item.name,
               regionHandle: resolved.regionHandle
           ) {
            focusedField = nil
            onClose()
            shellCommandRouter.send(.openWorldMap)
        } else {
            inspectingLandmark = item
        }
    }

    private func shareQrForLandmark(_ item: InventoryItemInfo) {
        if let resolved = LandmarkOrganizationPolicy.resolveCachedOrHintDestination(
            item: item,
            snapshot: commerceInventoryStore.inventorySnapshot,
            cachedDestinations: commerceInventoryStore.cachedLandmarkDestinations,
            gridHost: activeGridHost
        ) {
            qrSharePayload = LandmarkQRSharePayload(title: item.name, slurl: resolved.slurl)
        } else {
            inspectingLandmark = item
        }
    }

    private func saveHistoryEntryAsLandmark(_ entry: TeleportHistoryEntry) {
        let slurl = LandmarkOrganizationPolicy.formatSlurl(for: entry, gridHost: activeGridHost)
        let saved = commerceInventoryStore.createLandmark(name: entry.regionName, description: slurl)
        if saved {
            historyStatusMessage = L10n.Shell.Places.savedHistoryLandmarkFeedback.formatted(
                in: locale,
                values: ["region": entry.regionName]
            )
        } else {
            historyStatusMessage = L10n.Shell.Places.saveHistoryLandmarkFailed.localized(in: locale)
        }
    }

    private func showHistoryEntryOnMap(_ entry: TeleportHistoryEntry) {
        let dest = SlurlDestination(
            region: entry.regionName,
            x: Int(entry.x),
            y: Int(entry.y),
            z: Int(entry.z),
            gridHost: activeGridHost
        )
        let handle = entry.regionHandle != 0 ? UInt64(bitPattern: entry.regionHandle) : nil
        if navigation.focusWorldMap(destination: dest, label: entry.regionName, regionHandle: handle) {
            focusedField = nil
            onClose()
            shellCommandRouter.send(.openWorldMap)
        } else {
            historyStatusMessage = L10n.Shell.Places.showOnMapUnavailable.localized(in: locale)
        }
    }

    private func trashLandmark(_ landmark: TextModeLandmark) {
        guard let uuid = UUID(uuidString: landmark.id) else {
            landmarkStatusMessage = "Invalid landmark identifier."
            return
        }
        commerceInventoryStore.trashInventoryItem(itemId: uuid) { error in
            Task { @MainActor in
                if let error {
                    landmarkStatusMessage = "Could not move to Trash: \(error.localizedDescription)"
                } else {
                    favoritesStore.unpin(landmark.id)
                    landmarkStatusMessage = "Moved \"\(landmark.name)\" to Trash."
                }
            }
        }
    }

    private func commitPermanentDelete(_ landmark: TextModeLandmark) {
        deletingLandmark = nil
        guard let uuid = UUID(uuidString: landmark.id) else {
            landmarkStatusMessage = "Invalid landmark identifier."
            return
        }
        Task { @MainActor in
            let deleted = await commerceInventoryStore.deleteInventoryItem(itemId: uuid)
            if deleted {
                favoritesStore.unpin(landmark.id)
                landmarkStatusMessage = "Deleted \"\(landmark.name)\"."
            } else {
                landmarkStatusMessage = "Could not delete \"\(landmark.name)\"."
            }
        }
    }

    private func teleportToHistoryEntry(_ entry: TeleportHistoryEntry) {
        if entry.regionHandle != 0 {
            navigation.teleport(to: .regionHandle(
                handle: UInt64(bitPattern: entry.regionHandle),
                x: entry.x,
                y: entry.y,
                z: entry.z,
                label: entry.regionName
            ))
        } else {
            navigation.teleport(to: .namedRegion(
                regionName: entry.regionName,
                x: entry.x,
                y: entry.y,
                z: entry.z,
                gridHost: nil
            ))
        }
    }

    private func runPlacesSearch() {
        focusedField = nil
        searchFeedbackMessage = nil
        teleportStore.performGridSearch(tab: .places, query: searchQuery)
    }

    private func togglePlaceInspector(_ place: GridSearchPlaceResult) {
        if expandedPlaceId == place.id {
            expandedPlaceId = nil
            return
        }
        expandedPlaceId = place.id
        placeHydrationError = nil
        let existing = hydratedPlacesById[place.id] ?? place
        guard existing.needsDetailHydration else { return }
        hydratingPlaceId = place.id
        teleportStore.hydratePlaceDetail(existing, forceRefresh: false) { result in
            Task { @MainActor in
                if hydratingPlaceId == place.id {
                    hydratingPlaceId = nil
                }
                switch result {
                case .success(let resolved):
                    hydratedPlacesById[place.id] = resolved
                case .failure(let error):
                    placeHydrationError = error.localizedDescription
                }
            }
        }
    }

    private func teleportToSearchPlace(_ place: GridSearchPlaceResult) {
        navigation.teleportFromInspector(
            name: place.name,
            simName: place.simName,
            coords: place.directoryCoords
        )
        searchFeedbackMessage = navigation.inspectorError
    }
}

// MARK: - Collapsible HUD Favorites Bar

/// Collapsible, horizontally scrolling favorite landmarks bar mounted in the 3D HUD
/// (`WorldViewportHostView.hudOverlayLayer`). Hidden during Zen mode or object picks.
struct LandmarkFavoritesBarView: View {
    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    var onOpenPlaces: () -> Void

    @State private var isExpanded = false

    private var pinnedLandmarks: [TextModeLandmark] {
        commerceInventoryStore.landmarkFavoritesStore.orderedPinnedLandmarks(
            from: commerceInventoryStore.landmarks()
        )
    }

    var body: some View {
        HStack(spacing: theme.spacing(.compact)) {
            ThemedHudChip(
                label: pinnedLandmarks.isEmpty ? "Favorites" : "Favorites (\(pinnedLandmarks.count))",
                systemImage: isExpanded ? "star.fill" : "star",
                active: isExpanded,
                selected: isExpanded,
                accessibilityId: "world_favorites_bar_toggle",
                onTap: {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isExpanded.toggle()
                    }
                }
            )
            .frame(minHeight: 44)
            .accessibilityLabel(
                isExpanded
                    ? "Collapse favorite landmarks bar"
                    : "Expand favorite landmarks bar (\(pinnedLandmarks.count) pinned)"
            )
            .accessibilityValue(
                ExpandableStateLabels.resolve(expanded: isExpanded, in: locale)
            )

            if isExpanded {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: theme.spacing(.compact)) {
                        if pinnedLandmarks.isEmpty {
                            ThemedHudChip(
                                label: "Pin in Places",
                                systemImage: "mappin.and.ellipse",
                                active: false,
                                accessibilityId: "world_favorites_open_places_chip",
                                onTap: onOpenPlaces
                            )
                            .frame(minHeight: 44)
                            .accessibilityLabel(L10n.Shell.Places.openPlacesDrawerToPinA11y.key)
                        } else {
                            ForEach(pinnedLandmarks) { landmark in
                                ThemedHudChip(
                                    label: landmark.name,
                                    systemImage: "mappin.and.ellipse",
                                    active: false,
                                    accessibilityId: "world_favorite_chip_\(landmark.id)",
                                    onTap: {
                                        navigation.teleportToLandmark(
                                            id: landmark.id,
                                            name: landmark.name
                                        )
                                    }
                                )
                                .frame(minHeight: 44)
                                .accessibilityLabel(
                                    L10n.Shell.Places.teleportToFavoriteA11y.formatted(
                                        in: locale,
                                        values: ["name": landmark.name]
                                    )
                                )
                            }
                        }
                    }
                }
            }
        }
        .tint(theme.scheme.primary.color)
        .accessibilityIdentifier("world_favorites_bar")
    }
}

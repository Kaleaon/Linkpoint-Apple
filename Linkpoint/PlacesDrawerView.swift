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
        case historySearch
        case directorySearch
    }

    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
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
    @State private var renamingLandmark: TextModeLandmark?
    @State private var renameDraft = ""
    @State private var movingLandmark: TextModeLandmark?
    @State private var deletingLandmark: TextModeLandmark?

    // History state
    @State private var historyQuery = ""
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
                VStack(alignment: .leading, spacing: 10) {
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
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                TextField(L10n.Shell.Automation.landmarkPlaceholder.key, text: $slurlInput)
                #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($focusedField, equals: .slurl)
                    .onSubmit { submitSlurl() }
                    .linkpointFont(.subheadline)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .background(theme.scheme.surfaceVariant.color.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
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
            HStack(spacing: 6) {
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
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
            }

            if showingCreateLandmarkForm {
                VStack(alignment: .leading, spacing: 8) {
                    AccessibleLabeledField(L10n.Shell.WorldMap.landmarkNameA11y.key) {
                        TextField(defaultLandmarkName, text: $newLandmarkName)
                            .focused($focusedField, equals: .landmarkName)
                            .linkpointFont(.subheadline)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .background(theme.scheme.surfaceVariant.color.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                            .accessibilityLabel(L10n.Shell.WorldMap.landmarkNameA11y.key)
                            .accessibilityIdentifier("places_create_landmark_name_input")
                    }

                    AccessibleLabeledField(L10n.Shell.WorldMap.descriptionOptional.key) {
                        TextField(L10n.Shell.WorldMap.descriptionOptional.key, text: $newLandmarkDescription)
                            .focused($focusedField, equals: .landmarkDescription)
                            .linkpointFont(.subheadline)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .background(theme.scheme.surfaceVariant.color.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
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
                .padding(10)
                .background(theme.scheme.surfaceVariant.color.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
            }

            if let landmarkStatusMessage {
                Text(landmarkStatusMessage)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("places_landmark_status")
            }

            if !pinnedLandmarks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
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
                            isPinned: true,
                            pinnedIndex: index,
                            pinnedCount: pinnedLandmarks.count
                        )
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(
                    L10n.Shell.Places.savedLandmarksCount.formatted(
                        in: locale,
                        values: ["count": "\(allLandmarks.count)"]
                    )
                )
                .linkpointFont(.caption, weight: .semibold)
                .foregroundStyle(.secondary)

                if allLandmarks.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.Shell.WorldMap.noLandmarksSaved.key)
                            .linkpointFont(.subheadline, weight: .semibold)
                        Text(L10n.Shell.WorldMap.noLandmarksHint.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                } else {
                    ForEach(allLandmarks) { landmark in
                        landmarkRow(
                            landmark,
                            isPinned: favoritesStore.isPinned(landmark.id),
                            pinnedIndex: nil,
                            pinnedCount: pinnedLandmarks.count
                        )
                    }
                }
            }
        }
    }

    private func landmarkRow(
        _ landmark: TextModeLandmark,
        isPinned: Bool,
        pinnedIndex: Int?,
        pinnedCount: Int
    ) -> some View {
        HStack(spacing: 6) {
            Button {
                focusedField = nil
                navigation.teleportToLandmark(id: landmark.id, name: landmark.name)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: isPinned ? "star.fill" : "mappin.circle.fill")
                        .foregroundStyle(isPinned ? theme.scheme.primary.color : .secondary)
                        .accessibilityHidden(true)
                    Text(landmark.name)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .lineLimit(1)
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
        .padding(.horizontal, 8)
        .background(theme.scheme.surfaceVariant.color.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private func moveLandmarkFolderSheet(for landmark: TextModeLandmark) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if availableMoveFolders.isEmpty {
                    Text(L10n.Shell.Places.noInventoryFoldersLoaded.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding()
                } else {
                    ForEach(availableMoveFolders) { folder in
                        Button {
                            commitMove(landmark, to: folder)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: folder.typeDefault == 3 ? "mappin.and.ellipse" : "folder")
                                    .foregroundStyle(theme.scheme.primary.color)
                                Text(folder.name)
                                    .linkpointFont(.body)
                                    .foregroundStyle(theme.scheme.onSurface.color)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(
                                theme.scheme.surfaceVariant.color.opacity(0.45),
                                in: RoundedRectangle(cornerRadius: 8)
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

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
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

            HStack(spacing: 6) {
                TextField(TeleportHistoryDropdownPolicy.searchPlaceholder, text: $historyQuery)
                #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .historySearch)
                    .linkpointFont(.subheadline)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .background(theme.scheme.surfaceVariant.color.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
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

            if allHistoryEntries.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(TeleportHistoryDropdownPolicy.emptyTitle)
                        .linkpointFont(.subheadline, weight: .semibold)
                    Text(TeleportHistoryDropdownPolicy.emptySubtitle)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            } else if filteredHistoryEntries.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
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
                .padding(.vertical, 6)
            } else {
                ForEach(Array(filteredHistoryEntries.enumerated()), id: \.offset) { index, entry in
                    Button {
                        focusedField = nil
                        teleportToHistoryEntry(entry)
                    } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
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
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(minHeight: 44)
                        .background(theme.scheme.surfaceVariant.color.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.linkpointFocusable)
                    .accessibilityLabel(TeleportHistoryDropdownPolicy.itemAccessibilityLabel(entry))
                    .accessibilityIdentifier(
                        TeleportHistoryDropdownPolicy.itemTag(
                            prefix: TeleportHistoryDropdownPolicy.defaultItemTagPrefix,
                            index: index
                        )
                    )
                }
            }
        }
    }

    // MARK: - Segment 3: Grid-Aware Destinations

    private var destinationsSegmentView: some View {
        let isSupported = DestinationGuideCatalog.isSupported(gridKey: activeGridKey)
        let allDestinations = DestinationGuideCatalog.destinations(forGridKey: activeGridKey)
        let categories = ["All"] + DestinationGuideCatalog.categories(forGridKey: activeGridKey)
        let filtered = selectedDestinationCategory == "All"
            ? allDestinations
            : allDestinations.filter { $0.category == selectedDestinationCategory }

        return VStack(alignment: .leading, spacing: 10) {
            if !isSupported || allDestinations.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label(
                        L10n.Shell.WorldMap.destinationGuideUnavailableTitle.key,
                        systemImage: "sparkles"
                    )
                    .linkpointFont(.subheadline, weight: .semibold)
                    Text(L10n.Shell.WorldMap.destinationGuideUnavailableDetail.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("places_destinations_empty")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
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
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(destination.name)
                                    .linkpointFont(.subheadline, weight: .semibold)
                                Text(destination.category)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(destination.maturity)
                                .linkpointFont(.caption2)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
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
                    .padding(10)
                    .background(theme.scheme.surfaceVariant.color.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    // MARK: - Segment 4: Live Places Directory Search & Inline Inspector

    private var searchSegmentView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                TextField(GridSearchTab.places.placeholder, text: $searchQuery)
                #if canImport(UIKit)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($focusedField, equals: .directorySearch)
                    .onSubmit { runPlacesSearch() }
                    .linkpointFont(.subheadline)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .background(theme.scheme.surfaceVariant.color.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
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
                    .padding(.vertical, 12)
            } else if teleportStore.gridSearchResults.places.isEmpty {
                Text(L10n.Shell.Places.noPlacesFound.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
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

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    togglePlaceInspector(place)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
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
                VStack(alignment: .leading, spacing: 6) {
                    if hydratingPlaceId == place.id {
                        AccessibleLoadingStateView("Loading place details…")
                            .padding(.vertical, 4)
                    } else if let placeHydrationError {
                        Text(placeHydrationError)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if !resolved.description.isEmpty {
                        Text(resolved.description)
                            .linkpointFont(.caption)
                    }

                    HStack(spacing: 12) {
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

                    HStack(spacing: 12) {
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
        .padding(10)
        .background(theme.scheme.surfaceVariant.color.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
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

    private func commitMove(_ landmark: TextModeLandmark, to folder: InventoryFolderInfo) {
        movingLandmark = nil
        guard let uuid = UUID(uuidString: landmark.id) else {
            landmarkStatusMessage = "Invalid landmark identifier."
            return
        }
        commerceInventoryStore.moveInventoryItem(itemId: uuid, newFolderId: folder.id, newName: "") { error in
            Task { @MainActor in
                if let error {
                    landmarkStatusMessage = "Move failed: \(error.localizedDescription)"
                } else {
                    landmarkStatusMessage = "Moved \"\(landmark.name)\" to \"\(folder.name)\"."
                }
            }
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
        HStack(spacing: 6) {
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
                    HStack(spacing: 6) {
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

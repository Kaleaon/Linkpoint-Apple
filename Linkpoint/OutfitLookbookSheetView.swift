// OutfitLookbookSheetView.swift — Native SwiftUI docked in-world Outfit Lookbook
// sheet with Peek/Compact/Expanded detents, live viewport snapshot Save As,
// expandable search, All/Pinned chips, and 2-column 4:3 portrait cards.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// Native SwiftUI docked Outfit Lookbook sheet presented from the 3D World Tools menu
/// so residents can browse, pin, capture thumbnails for, and wear outfits without
/// leaving the 3D world.
struct OutfitLookbookSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.linkpointReduceMotion) private var linkpointReduceMotion
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    #if canImport(UIKit)
        /// Optional live viewport snapshot capture callback supplied by `WorldViewportHostView`.
        var onCaptureViewportThumbnail: (() async -> UIImage?)?
    #endif

    @State private var selectedDetent: PresentationDetent = .medium
    @State private var filter: OutfitLookbookFilter = .all
    @State private var isSearchExpanded = false
    @State private var searchQuery = ""
    @State private var showingSaveAsSheet = false
    @State private var saveAsName = ""
    @State private var captureThumbnailOnSave = true
    @State private var isCapturingThumbnail = false
    @State private var statusBanner: String?
    @State private var editingThumbnailOutfitFolder: InventoryFolderInfo?
    #if canImport(UIKit)
        @State private var saveAsPreviewImage: UIImage?
    #endif

    private var reduceMotion: Bool {
        accessibilityReduceMotion || linkpointReduceMotion
    }

    private var lookbookStore: OutfitLookbookStore {
        commerceInventoryStore.outfitLookbookStore
    }

    private var wearables: WearablesController {
        commerceInventoryStore.wearablesController
    }

    private var snapshot: InventorySnapshot {
        commerceInventoryStore.inventorySnapshot
    }

    private var savedOutfitFolders: [InventoryFolderInfo] {
        guard let myOutfitsId = snapshot.myOutfitsFolderId() else {
            return []
        }
        return snapshot.children(of: myOutfitsId)
    }

    private var folderItemCounts: [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for folder in savedOutfitFolders {
            counts[folder.id] = (snapshot.items[folder.id] ?? []).count
        }
        return counts
    }

    private var activeOutfitFolderId: UUID? {
        OutfitLookbookStore.activeOutfitFolderId(in: snapshot)
    }

    private var pinnedCount: Int {
        lookbookStore.pinnedCount(in: savedOutfitFolders)
    }

    private var visibleEntries: [OutfitLookbookEntry] {
        // Touch thumbnailRevision so cards re-render when thumbnails update.
        _ = lookbookStore.thumbnailRevision
        return lookbookStore.sortedEntries(
            folders: savedOutfitFolders,
            itemCounts: folderItemCounts,
            activeFolderId: activeOutfitFolderId,
            filter: filter,
            query: searchQuery
        )
    }

    private var canCaptureThumbnail: Bool {
        #if canImport(UIKit)
            return onCaptureViewportThumbnail != nil
        #else
            return false
        #endif
    }

    private let gridColumns: [GridItem] = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            if isSearchExpanded {
                searchBar
            }
            filterChipRow
            if let notice = statusBanner ?? wearables.lastNotice, !notice.isEmpty {
                noticeBanner(notice)
            }
            Divider()
                .background(theme.scheme.outlineVariant.color.opacity(0.5))
            contentBody
        }
        .linkpointScreenSurface()
        .presentationDetents([.height(240), .medium, .large], selection: $selectedDetent)
        .presentationDragIndicator(.visible)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .task {
            await wearables.refreshOutfitsInventory()
            if let myOutfitsId = commerceInventoryStore.inventorySnapshot.myOutfitsFolderId() {
                await commerceInventoryStore.hydrateCategoryThumbnails(folderId: myOutfitsId)
            }
        }
        .sheet(isPresented: $showingSaveAsSheet) {
            saveAsSheetContent
        }
        .sheet(item: $editingThumbnailOutfitFolder) { folder in
            #if canImport(UIKit)
                ChangeThumbnailSheetView(
                    target: .folder(folder),
                    isOutfitFolder: true,
                    onCaptureViewportThumbnail: onCaptureViewportThumbnail,
                    onCompleted: { notice in
                        statusBanner = notice
                    }
                )
                .environment(commerceInventoryStore)
            #else
                ChangeThumbnailSheetView(
                    target: .folder(folder),
                    isOutfitFolder: true,
                    onCompleted: { notice in
                        statusBanner = notice
                    }
                )
                .environment(commerceInventoryStore)
            #endif
        }
        .accessibilityIdentifier("outfit_lookbook_sheet")
    }

    // MARK: - Header, Search & Filter Chips

    private var headerBar: some View {
        HStack(spacing: 8) {
            Label(L10n.Shell.Outfits.title.key, systemImage: "tshirt.fill")
                .linkpointFont(.title3, weight: .semibold)
                .foregroundStyle(theme.scheme.onSurface.color)
                .lineLimit(1)
                .linkpointHeading(.h1)

            Spacer(minLength: 4)

            Button {
                let toggleAction = {
                    isSearchExpanded.toggle()
                    if !isSearchExpanded {
                        searchQuery = ""
                    }
                }
                if reduceMotion {
                    toggleAction()
                } else {
                    withAnimation(.easeInOut(duration: 0.2), toggleAction)
                }
            } label: {
                Image(systemName: isSearchExpanded ? "xmark.circle.fill" : "magnifyingglass")
                    .linkpointFont(.body, weight: .medium)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .frame(minWidth: 48, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityLabel(isSearchExpanded ? "Close outfit search" : "Search outfits")
            .accessibilityIdentifier("outfit_lookbook_search_toggle")

            Button {
                openSaveAsSheet()
            } label: {
                Label(L10n.Shell.Outfits.saveAs.key, systemImage: "square.and.arrow.down")
                    .linkpointFont(.subheadline, weight: .semibold)
                    .foregroundStyle(theme.scheme.onPrimary.color)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(theme.scheme.primary.color)
                    )
            }
            .buttonStyle(.linkpointFocusable(cornerRadius: 10))
            .disabled(wearables.isBusy)
            .accessibilityLabel(L10n.Shell.Outfits.saveAsLookbookA11y.key)
            .accessibilityIdentifier("outfit_lookbook_save_as_button")

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .linkpointFont(.body, weight: .semibold)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .frame(minWidth: 48, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityLabel(L10n.Shell.Outfits.closeLookbookA11y.key)
            .accessibilityIdentifier("outfit_lookbook_close_button")
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .linkpointFont(.subheadline)
                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                .accessibilityHidden(true)

            AccessibleLabeledTextField(
                L10n.Shell.Outfits.filterByName.key,
                text: $searchQuery,
                accessibilityIdentifier: "outfit_lookbook_search_field"
            )
            .linkpointFont(.body)
            .foregroundStyle(theme.scheme.onSurface.color)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            // Bevel per-field adoption
            // (c1207): the outfit
            // lookbook search well in
            // OutfitLookbookSheetView
            // takes the s2066 text-field
            // bevel host (sunken,
            // rimless, enabled
            // forwarded -- this field
            // is never disabled),
            // following s2138-s2150
            // and c1201-c1206. Applied
            // on the field itself so
            // the overlay matches the
            // well, with the magnifier
            // and clear siblings
            // outside it. The s2063
            // gate keeps every
            // non-skeuomorph pack on
            // the existing well
            // unchanged; the overlay
            // is decorative and
            // hit-test-transparent, so
            // entry, filtering, and
            // the touch target are
            // untouched. Corner is
            // the pack cornerSmall
            // floored at 8 pt, 0 when
            // the pack geometry is
            // rectangular.
            .textFieldWellBevelHost(
                enabled: true,
                isRectangular: theme.layout.cornerSmall == 0,
                cornerSmallPt: theme.layout.cornerSmall)

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .linkpointFont(.subheadline)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .frame(minWidth: 48, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.linkpointFocusableCircle)
                .accessibilityLabel(L10n.Shell.Outfits.clearSearchA11y.key)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(theme.scheme.surfaceContainerHigh.color)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private var filterChipRow: some View {
        HStack(spacing: 8) {
            filterChip(
                title: "All (\(savedOutfitFolders.count))",
                isSelected: filter == .all,
                accessibilityId: "outfit_lookbook_filter_all"
            ) {
                filter = .all
            }

            filterChip(
                title: "Pinned (\(pinnedCount))",
                isSelected: filter == .pinned,
                accessibilityId: "outfit_lookbook_filter_pinned"
            ) {
                filter = .pinned
            }

            Spacer(minLength: 4)

            if wearables.isBusy {
                ProgressView()
                    .controlSize(.small)
                    .linkpointLoadingStatus(L10n.Shell.Outfits.updatingOutfit.localized(in: locale))
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func filterChip(
        title: String,
        isSelected: Bool,
        accessibilityId: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .linkpointFont(.subheadline, weight: isSelected ? .semibold : .regular)
                .foregroundStyle(
                    isSelected
                        ? theme.scheme.onPrimaryContainer.color
                        : theme.scheme.onSurfaceVariant.color
                )
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(
                    Capsule()
                        .fill(
                            isSelected
                                ? theme.scheme.primaryContainer.color
                                : theme.scheme.surfaceContainerHigh.color
                        )
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isSelected
                                ? theme.scheme.primary.color
                                : theme.scheme.outlineVariant.color.opacity(0.6),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.linkpointFocusableCapsule)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(accessibilityId)
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Text(text)
                .linkpointFont(.footnote)
                .foregroundStyle(theme.scheme.onSecondaryContainer.color)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button {
                statusBanner = nil
                wearables.clearNotice()
            } label: {
                Image(systemName: "xmark")
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSecondaryContainer.color)
                    .frame(minWidth: 48, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityLabel(L10n.Shell.Outfits.dismissNoticeA11y.key)
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .background(theme.scheme.secondaryContainer.color)
    }

    // MARK: - Grid Body

    @ViewBuilder
    private var contentBody: some View {
        if visibleEntries.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: filter == .pinned ? "pin.slash" : "hanger")
                    .linkpointFont(.title2)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .accessibilityHidden(true)

                Text(emptyStateTitle)
                    .linkpointFont(.headline)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .linkpointHeading(.h2)

                Text(emptyStateSubtitle)
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 24)
        } else {
            ScrollView {
                LazyVGrid(columns: gridColumns, spacing: 10) {
                    ForEach(visibleEntries) { entry in
                        OutfitLookbookCardView(
                            entry: entry,
                            lookbookStore: lookbookStore,
                            onSelect: nil,
                            onTogglePin: {
                                lookbookStore.togglePin(entry.id)
                            },
                            pinAccessibilityIdentifier: "outfit_lookbook_pin_\(entry.id.uuidString.lowercased())",
                            footer: {
                                HStack(spacing: 6) {
                                    Button {
                                        Task {
                                            let ok = await wearables.wearOutfitFolder(entry.folder, replace: true)
                                            if ok {
                                                statusBanner = "Wearing \(entry.folder.name)"
                                            }
                                        }
                                    } label: {
                                        Text(L10n.Shell.Outfits.wear.key)
                                            .linkpointFont(.subheadline, weight: .semibold)
                                            .foregroundStyle(theme.scheme.onPrimary.color)
                                            .frame(maxWidth: .infinity, minHeight: 48)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .fill(theme.scheme.primary.color)
                                            )
                                    }
                                    .buttonStyle(.linkpointFocusable)
                                    .disabled(wearables.isBusy)
                                    .accessibilityLabel(L10n.Shell.Outfits.wearA11y.formatted(in: locale, values: ["name": entry.folder.name]))
                                    .accessibilityHint(L10n.Shell.Outfits.wearHintA11y.formatted(in: locale, values: ["name": entry.folder.name]))

                                    Button {
                                        Task {
                                            let ok = await wearables.wearOutfitFolder(entry.folder, replace: false)
                                            if ok {
                                                statusBanner = "Added \(entry.folder.name)"
                                            }
                                        }
                                    } label: {
                                        Text(L10n.Shell.Common.add.key)
                                            .linkpointFont(.subheadline, weight: .semibold)
                                            .foregroundStyle(theme.scheme.onSecondaryContainer.color)
                                            .frame(maxWidth: .infinity, minHeight: 48)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .fill(theme.scheme.secondaryContainer.color)
                                            )
                                    }
                                    .buttonStyle(.linkpointFocusable)
                                    .disabled(wearables.isBusy)
                                    .accessibilityLabel(L10n.Shell.Outfits.addToOutfitA11y.formatted(in: locale, values: ["name": entry.folder.name]))
                                }
                            },
                            contextMenuContent: {
                                Button {
                                    Task { _ = await wearables.wearOutfitFolder(entry.folder, replace: true) }
                                } label: {
                                    Label(L10n.Shell.Outfits.wearReplace.key, systemImage: "tshirt.fill")
                                }

                                Button {
                                    Task { _ = await wearables.wearOutfitFolder(entry.folder, replace: false) }
                                } label: {
                                    Label(L10n.Shell.Outfits.addToOutfit.key, systemImage: "plus.circle")
                                }

                                Button {
                                    lookbookStore.togglePin(entry.id)
                                } label: {
                                    Label(entry.isPinned ? "Unpin" : "Pin to Top", systemImage: entry.isPinned ? "pin.slash" : "pin.fill")
                                }

                                Button {
                                    editingThumbnailOutfitFolder = entry.folder
                                } label: {
                                    Label(L10n.Shell.Thumbnail.changeThumbnail.key, systemImage: "photo.badge.plus")
                                }
                            }
                        )
                    }
                }
                .padding(12)
            }
        }
    }

    private var emptyStateTitle: String {
        if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "No matching outfits"
        }
        if filter == .pinned {
            return "No pinned outfits"
        }
        return "No saved outfits yet"
    }

    private var emptyStateSubtitle: String {
        if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Try a different outfit name or clear the search filter."
        }
        if filter == .pinned {
            return "Pin your favorite looks to keep them at the top of the Lookbook."
        }
        return "Tap Save As to snapshot your current outfit into My Outfits."
    }

    // MARK: - Save As & Thumbnail Capture

    private func openSaveAsSheet() {
        saveAsName = ""
        captureThumbnailOnSave = canCaptureThumbnail
        #if canImport(UIKit)
            saveAsPreviewImage = nil
            if let capture = onCaptureViewportThumbnail {
                isCapturingThumbnail = true
                Task { @MainActor in
                    defer { isCapturingThumbnail = false }
                    saveAsPreviewImage = await capture()
                }
            }
        #endif
        showingSaveAsSheet = true
    }

    private var saveAsSheetContent: some View {
        Form {
            Section(L10n.Shell.Outfits.outfitName.key) {
                // Bevel per-field adoption
                // (mirror c1249): the outfit
                // lookbook save-as name well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself; the save
                // button name/busy gate
                // stays separate), host on
                // the field control,
                // caption label outside
                // the overlay, per field
                // not to the form body.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, binding, prompt
                // and identifier untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Outfits.outfitName.key,
                    text: $saveAsName,
                    prompt: L10n.Shell.Outfits.newOutfitPlaceholder.key,
                    accessibilityLabel: L10n.Shell.Outfits.newOutfitNameA11y.key,
                    accessibilityIdentifier: "outfit_lookbook_save_name_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .linkpointFont(.body)
            }

            if canCaptureThumbnail {
                Section(L10n.Shell.Outfits.lookbookThumbnailSection.key) {
                    AccessibleSwitchRow(
                        title: L10n.Shell.Outfits.captureViewportThumbnail.localized(in: locale),
                        isOn: $captureThumbnailOnSave,
                        accessibilityIdentifier: "outfit_lookbook_capture_toggle"
                    )

                    #if canImport(UIKit)
                        if captureThumbnailOnSave {
                            if isCapturingThumbnail {
                                AccessibleLoadingRow(
                                    L10n.Shell.Outfits.capturingViewportSnapshot.localized(in: locale),
                                    font: .footnote
                                )
                                .frame(minHeight: 48)
                            } else if let preview = saveAsPreviewImage {
                                HStack {
                                    Spacer()
                                    Image(uiImage: preview)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 120, height: 160)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                        .accessibilityLabel(L10n.Shell.Outfits.capturedThumbnailPreviewA11y.key)
                                    Spacer()
                                }
                            }
                        }
                    #endif
                }
            }
        }
        .linkpointFormSurface()
        .navigationTitle(L10n.Shell.Outfits.saveCurrentOutfit.key)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) {
                    showingSaveAsSheet = false
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Common.save.key) {
                    let nameToSave = saveAsName
                    let shouldSaveThumbnail = captureThumbnailOnSave
                    #if canImport(UIKit)
                        let preCaptured = saveAsPreviewImage
                    #endif
                    showingSaveAsSheet = false
                    Task { @MainActor in
                        let result = await wearables.saveCurrentOutfit(named: nameToSave)
                        if result.succeeded, let folderId = result.folderId {
                            #if canImport(UIKit)
                                if shouldSaveThumbnail {
                                    if let img = preCaptured {
                                        lookbookStore.saveThumbnail(image: img, for: folderId)
                                    } else if let capture = onCaptureViewportThumbnail,
                                              let img = await capture() {
                                        lookbookStore.saveThumbnail(image: img, for: folderId)
                                    }
                                }
                            #endif
                            statusBanner = result.message
                        } else {
                            statusBanner = result.message
                        }
                    }
                }
                .disabled(saveAsName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || wearables.isBusy)
            }
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Outfits.saveCurrentOutfit,
            showsDismissButton: false
        )
        .presentationDetents([.medium])
    }
}

// Linkpoint for iOS — Outfits workspace (Currently Worn slots 0–16,
// uncounted attachments, My Outfits folder switching, and Save Outfit).
//
// iOS touch-first navigation using SwiftUI NavigationStack + .sheet
// presentations with shell-owned safe areas and 44pt minimum touch
// targets. Excluded from SwiftPM LinkpointCore (references
// SessionBridge and iOS-only NavigationBarTitleDisplayMode); compiled
// in the Xcode iOS target.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

struct OutfitsView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    var body: some View {
        OutfitsContentView(controller: commerceInventoryStore.wearablesController)
    }
}

private struct OutfitsContentView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(ClientAoSessionAdapter.self) private var clientAoAdapter
    @Environment(ClientAoStore.self) private var clientAoStore
    var controller: WearablesController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    @State private var selectedOutfitFolder: InventoryFolderInfo?
    @State private var selectedOutfitLoadState: AsyncLoadState<Void> = .idle
    @State private var selectedOutfitRefreshNonce = 0
    @State private var showingSaveOutfitAlert = false
    @State private var newOutfitName = ""
    @State private var renamingOutfitFolder: InventoryFolderInfo?
    @State private var renameOutfitText = ""
    @State private var deletingOutfitFolder: InventoryFolderInfo?
    @State private var overwritingOutfitFolder: InventoryFolderInfo?
    @State private var addingItemToOutfitFolder: InventoryFolderInfo?
    @State private var editingThumbnailOutfitFolder: InventoryFolderInfo?
    @State private var showingShapeStudio = false
    @State private var editingWearableSlot: WearableResolutionPolicy.Slot = .shape
    @State private var openShapeStudioInSaveAs = false
    @State private var showingAvatarHealthSheet = false
    @State private var linkManagerRequest: LinkManagerLaunchRequest?
    @State private var editingAttachmentTarget: BuildStudioTarget?
    @State private var movingAttachmentItem: InventoryItemInfo?
    @State private var movingAttachmentCurrentPointId: Int?
    @State private var moveAttachmentPickerModel = OutfitActionPolicy.AttachmentPicker(itemName: "")
    @State private var pendingBulkDetachScope: OutfitActionPolicy.BulkDetachScope?
    @State private var displayMode: OutfitLookbookDisplayMode = .grid
    @State private var lookbookFilter: OutfitLookbookFilter = .all
    @State private var outfitSearchQuery = ""
    @State private var sortAttachmentsByArc = false
    @State private var paintingBomChannel: BakedTextureChannel?
    @State private var promotedBomLocalTexture: LocalTextureEntry?

    private let lookbookGridColumns: [GridItem] = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        _ = renderingSettingsStore.selfAttachmentsRevision
        let snapshot = commerceInventoryStore.inventorySnapshot
        let lookbookStore = commerceInventoryStore.outfitLookbookStore
        let wornEntries = controller.wornSorted
        let attachments = controller.wornAttachments(in: snapshot)
        let classifiedAttachments: [ClassifiedWornAttachment] = attachments.map { item in
            let resolvedItem = snapshot.resolveLinkedItem(item)
            let liveAttachment = renderingSettingsStore.sceneStore.resolveSelfAttachment(
                forItem: item,
                resolvedItem: resolvedItem
            )
            let group = OutfitActionPolicy.classifyWornAttachment(isHud: liveAttachment?.isHud)
            return ClassifiedWornAttachment(
                item: item,
                resolvedItem: resolvedItem,
                liveAttachment: liveAttachment,
                group: group
            )
        }
        let isSearchingOutfits = !outfitSearchQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
        let filteredWornEntries = wornEntries.filter { entry in
            OutfitsPresentationLogic.matchesSearchQuery(
                outfitSearchQuery,
                fields: [entry.name, entry.slot.label]
            )
        }
        let hudAttachments = classifiedAttachments.filter { $0.group == .hud }
        let bodyAttachments = classifiedAttachments.filter { $0.group == .body }
        let filteredHudAttachments = hudAttachments.filter { entry in
            OutfitsPresentationLogic.matchesSearchQuery(
                outfitSearchQuery,
                fields: [entry.resolvedItem.name, entry.item.name]
            )
        }
        let filteredBodyAttachments = bodyAttachments.filter { entry in
            OutfitsPresentationLogic.matchesSearchQuery(
                outfitSearchQuery,
                fields: [entry.resolvedItem.name, entry.item.name]
            )
        }
        let outfits = controller.myOutfitFolders(in: snapshot)
        let activeOutfitId = OutfitLookbookStore.activeOutfitFolderId(in: snapshot)
        let activeOutfitFolder = activeOutfitId.flatMap { id in
            outfits.first(where: { $0.id == id })
        }
        let isActiveOutfitDirty = OutfitLookbookStore.isActiveOutfitDirty(in: snapshot)
        let folderItemCounts = Dictionary(
            uniqueKeysWithValues: outfits.map { ($0.id, (snapshot.items[$0.id] ?? []).count) }
        )
        let lookbookEntries = lookbookStore.sortedEntries(
            folders: outfits,
            itemCounts: folderItemCounts,
            activeFolderId: activeOutfitId,
            isActiveDirty: isActiveOutfitDirty,
            filter: lookbookFilter,
            query: outfitSearchQuery
        )
        let pinnedOutfitCount = lookbookStore.pinnedCount(in: outfits)
        let totalWorn = AgentWearablesFoundationPolicy.currentlyWornTotal(
            wornWearables: wornEntries.count,
            uncountedAttachments: attachments.count
        )
        let selfComplexity = renderingSettingsStore.resolvedSelfAvatarComplexity
        let maxAvatarComplexity = renderingSettingsStore.effectiveMaxAvatarComplexity
        let attachmentComplexityLookup: (InventoryItemInfo, InventoryItemInfo, SelfWornAttachmentRecord?) -> AttachmentComplexity? = { item, resolvedItem, liveAttachment in
            guard let entries = selfComplexity?.attachments, !entries.isEmpty else { return nil }
            if let hit = entries.first(where: { $0.attachItemId == resolvedItem.id || $0.attachItemId == item.id }) {
                return hit
            }
            if let liveAttachment {
                if let hit = entries.first(where: { $0.localId == liveAttachment.localId }) {
                    return hit
                }
                if let fullId = liveAttachment.fullId,
                   let hit = entries.first(where: { $0.fullId == fullId }) {
                    return hit
                }
            }
            return nil
        }
        let displayedBodyAttachments: [ClassifiedWornAttachment] = {
            guard sortAttachmentsByArc, selfComplexity != nil else { return filteredBodyAttachments }
            let indexed = filteredBodyAttachments.enumerated().map { idx, entry -> (idx: Int, entry: ClassifiedWornAttachment, score: Int?) in
                let score = attachmentComplexityLookup(entry.item, entry.resolvedItem, entry.liveAttachment)?.score
                return (idx, entry, score)
            }
            return indexed.sorted { lhs, rhs in
                switch (lhs.score, rhs.score) {
                case (let lScore?, let rScore?):
                    if lScore != rScore { return lScore > rScore }
                    return lhs.idx < rhs.idx
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    return lhs.idx < rhs.idx
                }
            }.map(\.entry)
        }()

        List {
            if !controller.supportsLiveWearablePackets {
                Section {
                    Label {
                        Text(WearablesController.liveWearablesUnavailableNotice)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "info.circle")
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("outfits_capability_banner")
                }
            }

            if commerceInventoryStore.appearanceSyncState != .idle {
                Section {
                    SsaAppearanceSyncBannerView(
                        state: commerceInventoryStore.appearanceSyncState,
                        onRetry: {
                            Task { await commerceInventoryStore.retryLastAppearanceSync() }
                        },
                        onSaveAsNew: {
                            openShapeStudioInSaveAs = true
                            showingShapeStudio = true
                        },
                        onDismiss: {
                            commerceInventoryStore.clearAppearanceSyncStatus()
                        }
                    )
                }
            }

            if let notice = controller.lastNotice {
                Section {
                    HStack(alignment: .center, spacing: theme.spacing(.regular)) {
                        Text(notice)
                            .linkpointFont(.footnote)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button(L10n.Common.dismiss.key) {
                            controller.clearNotice()
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("outfits_dismiss_notice")
                    }
                    .accessibilityIdentifier("outfits_notice_banner")
                }
            }

            Section {
                HStack(spacing: theme.spacing(.cozy)) {
                    Image(systemName: LinkpointIcons.Action.search.systemName)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .accessibilityHidden(true)

                    AccessibleLabeledTextField(
                        L10n.Shell.Outfits.filterByName.key,
                        text: $outfitSearchQuery,
                        accessibilityIdentifier: "outfits_search_field"
                    )
                    .linkpointFont(.body)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldWellBevelHost(
                        enabled: true,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall
                    )

                    if !outfitSearchQuery.isEmpty {
                        Button {
                            outfitSearchQuery = ""
                        } label: {
                            Image(systemName: LinkpointIcons.Action.clearInput.systemName)
                                .linkpointFont(.subheadline)
                                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.linkpointFocusableCircle)
                        .accessibilityLabel(L10n.Shell.Outfits.clearSearchA11y.key)
                        .accessibilityIdentifier("outfits_search_clear_button")
                    }
                }
                .frame(minHeight: 44)
            }

            Section {
                if filteredWornEntries.isEmpty {
                    Text(
                        isSearchingOutfits
                            ? L10n.Shell.Outfits.noMatchingWearables.key
                            : L10n.Shell.Outfits.noWornWearables.key
                    )
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
                } else {
                    ForEach(filteredWornEntries, id: \.slot.code) { entry in
                        WornWearableRow(
                            entry: entry,
                            livePacketsAvailable: controller.supportsLiveWearablePackets,
                            onFindOriginal: {
                                handleFindOriginalDirect(itemId: entry.itemId, label: entry.name)
                            },
                            onFindAllLinks: {
                                let source: LinkManagerSource
                                if let item = snapshot.findItem(id: entry.itemId) {
                                    source = InventoryLinkScanner.linkManagerSource(for: item, in: snapshot)
                                } else {
                                    source = LinkManagerSource(
                                        targetId: entry.itemId,
                                        displayName: entry.name,
                                        folderBreadcrumb: "Inventory"
                                    )
                                }
                                linkManagerRequest = LinkManagerLaunchRequest(
                                    initialTab: .findLinks,
                                    source: source
                                )
                            },
                            onEditWearable: {
                                editingWearableSlot = entry.slot
                                openShapeStudioInSaveAs = false
                                showingShapeStudio = true
                            },
                            onTakeOff: {
                                Task {
                                    _ = await controller.takeOffWearable(slot: entry.slot)
                                }
                            }
                        )
                    }
                }
            } header: {
                Text(L10n.Shell.Outfits.currentlyWornCount.formatted(in: locale, values: ["count": "\(totalWorn)"]))
            }

            Section {
                let _ = commerceInventoryStore.localTextureRevision
                Text(L10n.Shell.LocalCapture.bomLocalSectionHint.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)

                ForEach(BakedTextureChannel.allCases, id: \.rawValue) { channel in
                    let activeLocalId = commerceInventoryStore.localTextureRegistry.resolveBomOverride(
                        bakedSlot: channel.teSlot
                    )
                    HStack(spacing: theme.spacing(.regular)) {
                        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                            Text(channel.label)
                                .linkpointFont(.subheadline, weight: .medium)
                            if activeLocalId != nil {
                                Text(L10n.Shell.LocalCapture.localTextureActiveBadge.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(theme.scheme.onPrimary.color)
                                    .linkpointPadding(.horizontal, .cozy)
                                    .linkpointPadding(.vertical, .micro)
                                    .background(Color.accentColor, in: Capsule())
                                    .accessibilityIdentifier("outfits_bom_active_\(channel.rawValue)")
                            }
                        }
                        Spacer(minLength: 8)
                        Button(L10n.Shell.LocalCapture.bomPaintLocalPreviewBtn.key) {
                            paintingBomChannel = channel
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityIdentifier("outfits_bom_paint_\(channel.rawValue)")

                        if activeLocalId != nil {
                            Button(L10n.Shell.LocalCapture.bomRevertLocalPreviewBtn.key, role: .destructive) {
                                _ = commerceInventoryStore.clearLocalBomOverride(bakedSlot: channel.teSlot)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityIdentifier("outfits_bom_revert_\(channel.rawValue)")
                        }
                    }
                    .linkpointPadding(.vertical, .micro)
                }
            } header: {
                Text(L10n.Shell.LocalCapture.bomLocalSectionTitle.key)
            }

            Section(
                L10n.Shell.Outfits.wornHudsCount.formatted(
                    in: locale,
                    values: ["count": "\(filteredHudAttachments.count)"]
                )
            ) {
                if filteredHudAttachments.isEmpty {
                    Text(
                        isSearchingOutfits
                            ? L10n.Shell.Outfits.noMatchingWearables.key
                            : L10n.Shell.Outfits.noWornHuds.key
                    )
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
                } else {
                    ForEach(filteredHudAttachments) { entry in
                        wornAttachmentRow(for: entry, snapshot: snapshot)
                    }
                    Button(role: .destructive) {
                        pendingBulkDetachScope = .huds
                    } label: {
                        Text(L10n.Shell.Outfits.detachAllHuds.key)
                            .linkpointFont(.subheadline, weight: .semibold)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .disabled(!controller.supportsLiveWearablePackets || controller.isBusy)
                    .accessibilityIdentifier("outfits_detach_all_huds")
                }
            }

            Section(
                L10n.Shell.Outfits.bodyAttachmentsCount.formatted(
                    in: locale,
                    values: ["count": "\(filteredBodyAttachments.count)"]
                )
            ) {
                AvatarComplexitySummaryCard(
                    report: selfComplexity,
                    maxAvatarComplexity: maxAvatarComplexity
                )
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))

                HStack(spacing: theme.spacing(.cozy)) {
                    Button {
                        sortAttachmentsByArc.toggle()
                    } label: {
                        Label(
                            L10n.Shell.Outfits.arcSort.localized(in: locale),
                            systemImage: LinkpointIcons.Action.sort.systemName
                        )
                        .linkpointFont(.footnote, weight: sortAttachmentsByArc ? .semibold : .regular)
                        .foregroundStyle(
                            sortAttachmentsByArc
                                ? theme.scheme.onPrimaryContainer.color
                                : theme.scheme.onSurfaceVariant.color
                        )
                        .linkpointPadding(.horizontal, .regular)
                        .frame(minHeight: 44)
                        .background(
                            Capsule()
                                .fill(
                                    sortAttachmentsByArc
                                        ? theme.scheme.primaryContainer.color
                                        : theme.scheme.surfaceContainerHigh.color
                                )
                        )
                    }
                    .buttonStyle(.linkpointFocusableCapsule)
                    .disabled(selfComplexity == nil || bodyAttachments.isEmpty)
                    .opacity(
                        (selfComplexity != nil && !bodyAttachments.isEmpty)
                            ? 1.0
                            : AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                    )
                    .accessibilityLabel(L10n.Shell.Outfits.arcSortA11y.localized(in: locale))
                    .accessibilityIdentifier("outfits_sort_by_arc_chip")
                    Spacer(minLength: 0)
                }

                if displayedBodyAttachments.isEmpty {
                    Text(
                        isSearchingOutfits
                            ? L10n.Shell.Outfits.noMatchingWearables.key
                            : L10n.Shell.Outfits.noBodyAttachments.key
                    )
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
                } else {
                    ForEach(displayedBodyAttachments) { entry in
                        let matchedComplexity = attachmentComplexityLookup(
                            entry.item,
                            entry.resolvedItem,
                            entry.liveAttachment
                        )
                        let isHeavyArc = matchedComplexity.map {
                            AvatarComplexityCalculator.isHeavyAttachment(
                                score: $0.score,
                                maxAvatarComplexity: maxAvatarComplexity
                            )
                        } ?? false
                        wornAttachmentRow(
                            for: entry,
                            snapshot: snapshot,
                            arcScore: matchedComplexity?.score,
                            isHeavyArc: isHeavyArc
                        )
                    }
                }
                if !attachments.isEmpty {
                    Button(role: .destructive) {
                        pendingBulkDetachScope = .allAttachments
                    } label: {
                        Text(L10n.Shell.Outfits.detachAllAttachments.key)
                            .linkpointFont(.subheadline, weight: .semibold)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .disabled(!controller.supportsLiveWearablePackets || controller.isBusy)
                    .accessibilityIdentifier("outfits_detach_all_attachments")
                }
            }

            Section {
                HStack(spacing: theme.spacing(.cozy)) {
                    Button {
                        lookbookFilter = .all
                    } label: {
                        Text(L10n.Shell.Outfits.allCount.formatted(in: locale, values: ["count": "\(outfits.count)"]))
                            .linkpointFont(.footnote, weight: lookbookFilter == .all ? .semibold : .regular)
                            .foregroundStyle(
                                lookbookFilter == .all
                                    ? theme.scheme.onPrimaryContainer.color
                                    : theme.scheme.onSurfaceVariant.color
                            )
                            .linkpointPadding(.horizontal, .regular)
                            .frame(minHeight: 48)
                            .background(
                                Capsule()
                                    .fill(
                                        lookbookFilter == .all
                                            ? theme.scheme.primaryContainer.color
                                            : theme.scheme.surfaceContainerHigh.color
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(lookbookFilter == .all ? .isSelected : [])
                    .accessibilityIdentifier("outfits_filter_all")

                    Button {
                        lookbookFilter = .pinned
                    } label: {
                        Text(L10n.Shell.Outfits.pinnedCount.formatted(in: locale, values: ["count": "\(pinnedOutfitCount)"]))
                            .linkpointFont(.footnote, weight: lookbookFilter == .pinned ? .semibold : .regular)
                            .foregroundStyle(
                                lookbookFilter == .pinned
                                    ? theme.scheme.onPrimaryContainer.color
                                    : theme.scheme.onSurfaceVariant.color
                            )
                            .linkpointPadding(.horizontal, .regular)
                            .frame(minHeight: 48)
                            .background(
                                Capsule()
                                    .fill(
                                        lookbookFilter == .pinned
                                            ? theme.scheme.primaryContainer.color
                                            : theme.scheme.surfaceContainerHigh.color
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(lookbookFilter == .pinned ? .isSelected : [])
                    .accessibilityIdentifier("outfits_filter_pinned")

                    Spacer(minLength: 4)

                    Button {
                        displayMode = displayMode == .grid ? .list : .grid
                    } label: {
                        Image(systemName: displayMode == .grid ? "list.bullet" : "square.grid.2x2")
                            .linkpointFont(.body, weight: .medium)
                            .foregroundStyle(theme.scheme.onSurface.color)
                            .frame(minWidth: 48, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(displayMode == .grid ? L10n.Shell.Outfits.switchToListView.key : L10n.Shell.Outfits.switchToLookbookGridView.key)
                    .accessibilityIdentifier("outfits_display_mode_toggle")
                }

                if controller.outfitsLoadState.isRetryable {
                    AsyncLoadStateView(
                        state: controller.outfitsLoadState,
                        accessibilityIdentifierPrefix: "outfits_load",
                        onRetry: {
                            Task { await controller.refreshOutfitsInventory() }
                        },
                        content: { _ in
                            EmptyView()
                        }
                    )
                } else if lookbookEntries.isEmpty && controller.outfitsLoadState.kind == .loading {
                    AsyncLoadStateView(
                        state: controller.outfitsLoadState,
                        accessibilityIdentifierPrefix: "outfits_load"
                    ) { _ in
                        EmptyView()
                    }
                    .frame(minHeight: 48)
                }

                if lookbookEntries.isEmpty {
                    if !controller.outfitsLoadState.isRetryable && controller.outfitsLoadState.kind != .loading {
                        Text(
                            isSearchingOutfits
                                ? L10n.Shell.Outfits.noMatchingWearables.localized(in: locale)
                                : (lookbookFilter == .pinned
                                    ? L10n.Shell.Outfits.noPinnedOutfits.localized(in: locale)
                                    : L10n.Shell.Outfits.noSavedOutfits.localized(in: locale))
                        )
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("outfits_empty_state")
                    }
                } else if displayMode == .grid {
                    LazyVGrid(columns: lookbookGridColumns, spacing: 10) {
                        ForEach(lookbookEntries) { entry in
                            OutfitLookbookCardView(
                                entry: entry,
                                lookbookStore: lookbookStore,
                                onSelect: {
                                    selectedOutfitFolder = entry.folder
                                },
                                onTogglePin: {
                                    lookbookStore.togglePin(entry.id)
                                },
                                cardAccessibilityIdentifier: "outfits_card_\(entry.id.uuidString)",
                                pinAccessibilityIdentifier: "outfit_lookbook_pin_\(entry.id.uuidString.lowercased())",
                                footer: {
                                    EmptyView()
                                },
                                contextMenuContent: {
                                    Button {
                                        handleSaveCurrentLookHere(entry.folder, isActive: entry.isActive)
                                    } label: {
                                        Label(L10n.Shell.Outfits.saveCurrentLookHere.key, systemImage: "square.and.arrow.down.on.square")
                                    }
                                    Button {
                                        Task { _ = await controller.takeOffOutfitFolder(entry.folder) }
                                    } label: {
                                        Label(L10n.Shell.Outfits.takeOffOutfit.key, systemImage: "minus.circle")
                                    }
                                    Button {
                                        lookbookStore.togglePin(entry.id)
                                    } label: {
                                        Label(
                                            entry.isPinned ? L10n.Shell.Outfits.unpin.key : L10n.Shell.Outfits.pinToTop.key,
                                            systemImage: entry.isPinned ? "pin.slash" : "pin.fill"
                                        )
                                    }
                                    Button {
                                        editingThumbnailOutfitFolder = entry.folder
                                    } label: {
                                        Label(L10n.Shell.Thumbnail.changeThumbnail.key, systemImage: "photo.badge.plus")
                                    }
                                    Button {
                                        renameOutfitText = entry.folder.name
                                        renamingOutfitFolder = entry.folder
                                    } label: {
                                        Label(L10n.Shell.Outfits.renameOutfit.key, systemImage: LinkpointIcons.Action.edit.systemName)
                                    }
                                    Button(role: .destructive) {
                                        deletingOutfitFolder = entry.folder
                                    } label: {
                                        Label(L10n.Shell.Outfits.deleteOutfit.key, systemImage: LinkpointIcons.Action.deleteOutline.systemName)
                                    }
                                }
                            )
                        }
                    }
                    .linkpointPadding(.vertical, .micro)
                } else {
                    ForEach(lookbookEntries) { entry in
                        let folder = entry.folder
                        HStack(spacing: theme.spacing(.cozy)) {
                            Button {
                                selectedOutfitFolder = folder
                            } label: {
                                HStack(spacing: theme.spacing(.regular)) {
                                    OutfitMiniThumbnailView(
                                        folderId: folder.id,
                                        lookbookStore: lookbookStore
                                    )
                                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                        HStack(spacing: theme.spacing(.compact)) {
                                            Text(folder.name)
                                                .linkpointFont(.body)
                                                .lineLimit(1)
                                            if entry.isActive {
                                                Text(L10n.Shell.Common.active.key)
                                                    .linkpointFont(.caption2, weight: .semibold)
                                                    .foregroundStyle(theme.scheme.onPrimary.color)
                                                    .linkpointPadding(.horizontal, .compact)
                                                    .linkpointPadding(.vertical, .micro)
                                                    .background(
                                                        Capsule()
                                                            .fill(theme.scheme.primary.color)
                                                    )
                                                if entry.hasUnsavedChanges {
                                                    Text(L10n.Shell.Outfits.unsavedBadge.key)
                                                        .linkpointFont(.caption2, weight: .semibold)
                                                        .foregroundStyle(theme.scheme.onTertiaryContainer.color)
                                                        .linkpointPadding(.horizontal, .compact)
                                                        .linkpointPadding(.vertical, .micro)
                                                        .background(
                                                            Capsule()
                                                                .fill(theme.scheme.tertiaryContainer.color)
                                                        )
                                                        .accessibilityLabel(L10n.Shell.Outfits.unsavedBadgeA11y.key)
                                                        .accessibilityIdentifier("outfits_active_dirty_badge")
                                                }
                                            }
                                        }
                                        Text(
                                            entry.itemCount == 1
                                                ? L10n.Shell.Outfits.itemCountOne.localized(in: locale)
                                                : L10n.Shell.Outfits.itemCountMany.formatted(in: locale, values: ["count": "\(entry.itemCount)"])
                                        )
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    DirectionalIcon(.chevronForward)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(minHeight: 48)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                lookbookStore.togglePin(folder.id)
                            } label: {
                                Image(systemName: entry.isPinned ? "pin.fill" : "pin")
                                    .linkpointFont(.subheadline)
                                    .foregroundStyle(
                                        entry.isPinned
                                            ? theme.scheme.primary.color
                                            : theme.scheme.onSurfaceVariant.color
                                    )
                                    .frame(minWidth: 48, minHeight: 48)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(entry.isPinned ? "Unpin \(folder.name)" : "Pin \(folder.name)")
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                deletingOutfitFolder = folder
                            } label: {
                                Label(L10n.Shell.Common.delete.key, systemImage: LinkpointIcons.Action.deleteOutline.systemName)
                            }
                            Button {
                                renameOutfitText = folder.name
                                renamingOutfitFolder = folder
                            } label: {
                                Label(L10n.Shell.Outfits.rename.key, systemImage: LinkpointIcons.Action.edit.systemName)
                            }
                            .tint(.accentColor)
                        }
                        .contextMenu {
                            Button {
                                handleSaveCurrentLookHere(folder, isActive: entry.isActive)
                            } label: {
                                Label(L10n.Shell.Outfits.saveCurrentLookHere.key, systemImage: "square.and.arrow.down.on.square")
                            }
                            Button {
                                Task { _ = await controller.takeOffOutfitFolder(folder) }
                            } label: {
                                Label(L10n.Shell.Outfits.takeOffOutfit.key, systemImage: "minus.circle")
                            }
                            Button {
                                lookbookStore.togglePin(folder.id)
                            } label: {
                                Label(entry.isPinned ? L10n.Shell.Outfits.unpin.key : L10n.Shell.Outfits.pinToTop.key, systemImage: entry.isPinned ? "pin.slash" : "pin.fill")
                            }
                            Button {
                                editingThumbnailOutfitFolder = folder
                            } label: {
                                Label(L10n.Shell.Thumbnail.changeThumbnail.key, systemImage: "photo.badge.plus")
                            }
                            Button {
                                renameOutfitText = folder.name
                                renamingOutfitFolder = folder
                            } label: {
                                Label(L10n.Shell.Outfits.renameOutfit.key, systemImage: LinkpointIcons.Action.edit.systemName)
                            }
                            Button(role: .destructive) {
                                deletingOutfitFolder = folder
                            } label: {
                                Label(L10n.Shell.Outfits.deleteOutfit.key, systemImage: LinkpointIcons.Action.deleteOutline.systemName)
                            }
                        }
                        .accessibilityIdentifier("outfits_folder_\(folder.id.uuidString)")
                    }
                }
            } header: {
                Text(L10n.Shell.Outfits.myOutfitsCount.formatted(in: locale, values: ["count": "\(outfits.count)"]))
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(L10n.Shell.Common.done.key) {
                    dismiss()
                }
                .frame(minWidth: 44, minHeight: 44)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if controller.isBusy {
                    ProgressView()
                        .linkpointLoadingStatus(L10n.Shell.Outfits.updatingOutfit.localized(in: locale))
                }
                Button {
                    Task { _ = await commerceInventoryStore.requestManualRebake() }
                } label: {
                    Text(L10nKey(rawValue: "settings_outfit_bom_dialogs_rebake").key)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(
                    !SsaShapeSaveBakePolicy.rebakeEnabled(
                        state: commerceInventoryStore.appearanceSyncState
                    ) || !commerceInventoryStore.isConnected
                )
                .accessibilityLabel(L10nKey(rawValue: "settings_outfit_bom_dialogs_rebake").key)
                .accessibilityIdentifier("outfits_rebake_button")

                Button {
                    linkManagerRequest = LinkManagerLaunchRequest(
                        initialTab: .brokenLinks,
                        initialBrokenScope: .myOutfits
                    )
                } label: {
                    Image(systemName: LinkpointIcons.Action.linkSlurl.systemName)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(L10n.Shell.LinkManager.auditBrokenLinksA11y.key)
                .accessibilityIdentifier("outfits_broken_links_button")

                Button {
                    if clientAoAdapter.runtime.poseStandActive {
                        clientAoAdapter.stopPoseStand(profile: clientAoStore.profile)
                    } else {
                        clientAoAdapter.startPoseStand()
                    }
                } label: {
                    Image(systemName: LinkpointIcons.System.accessibility.systemName)
                        .foregroundStyle(
                            clientAoAdapter.runtime.poseStandActive
                                ? theme.accent.color
                                : .primary
                        )
                        .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(!commerceInventoryStore.isConnected)
                .accessibilityLabel(L10n.Shell.AvatarHealth.poseStand.key)
                .accessibilityIdentifier("outfits_pose_stand_button")

                Button {
                    showingAvatarHealthSheet = true
                } label: {
                    Image(systemName: LinkpointIcons.Status.healthSafety.systemName)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(L10n.Shell.AvatarHealth.title.key)
                .accessibilityIdentifier("outfits_avatar_health_button")

                Button {
                    Task { await controller.refreshOutfitsInventory() }
                } label: {
                    Image(systemName: LinkpointIcons.Action.refresh.systemName)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(L10n.Shell.Outfits.refreshOutfits.key)
                .accessibilityIdentifier("outfits_refresh_button")

                Menu {
                    Button {
                        if let activeOutfitFolder {
                            Task { _ = await controller.overwriteOutfitFolder(activeOutfitFolder) }
                        }
                    } label: {
                        Label(L10n.Shell.Outfits.saveToActiveOutfit.key, systemImage: "square.and.arrow.down.on.square")
                    }
                    .disabled(activeOutfitFolder == nil || controller.isBusy)
                    .accessibilityIdentifier("outfits_save_to_active_button")

                    Button {
                        newOutfitName = ""
                        showingSaveOutfitAlert = true
                    } label: {
                        Label(L10n.Shell.Outfits.saveAsNewOutfit.key, systemImage: "square.and.arrow.down")
                    }
                    .disabled(controller.isBusy)
                    .accessibilityIdentifier("outfits_save_as_new_button")
                } label: {
                    Label(L10n.Common.save.key, systemImage: "square.and.arrow.down")
                        .frame(minHeight: 44)
                }
                .accessibilityLabel(L10n.Shell.Outfits.saveCurrentOutfit.key)
                .accessibilityIdentifier("outfits_save_button")
            }
        }
        .task {
            _ = commerceInventoryStore.planOutfitScreenFolderIds()
            _ = await controller.requestWearablesIfNeeded()
            await controller.refreshOutfitsInventory()
            if let myOutfitsId = commerceInventoryStore.inventorySnapshot.myOutfitsFolderId() {
                await commerceInventoryStore.hydrateCategoryThumbnails(folderId: myOutfitsId)
            }
        }
        .task(id: activeOutfitId) {
            if let activeOutfitId,
               !commerceInventoryStore.inventorySnapshot.loaded.contains(activeOutfitId) {
                try? await commerceInventoryStore.fetchInventoryFolder(id: activeOutfitId)
            }
        }
        .sheet(isPresented: $showingAvatarHealthSheet) {
            AvatarHealthSheetView()
        }
        .sheet(item: $linkManagerRequest) { request in
            InventoryLinkManagerSheetView(
                request: request,
                onRevealLink: { link in
                    linkManagerRequest = nil
                    commerceInventoryStore.revealInventoryLink(link)
                }
            )
            .environment(commerceInventoryStore)
            .linkpointScreenSurface()
            .presentationDetents([.medium, .large])
        }
        .onChange(of: selectedOutfitFolder?.id) { _, _ in
            selectedOutfitLoadState = .idle
            selectedOutfitRefreshNonce = 0
        }
        .sheet(item: $selectedOutfitFolder) { folder in
            let replaceOutcome = commerceInventoryStore.evaluateFolderWearAction(
                folder: folder,
                mode: .replace
            )
            let folderItems = commerceInventoryStore.inventorySnapshot.items[folder.id] ?? []
            let isFolderActive = activeOutfitId == folder.id
            let wornWearables = wornEntries.map { entry in
                WornWearableInfo(
                    slotCode: entry.slot.code,
                    slotLabel: entry.slot.label,
                    itemId: entry.itemId,
                    assetId: entry.assetId,
                    name: entry.name,
                    isBodyPart: entry.slot.isBodyPart,
                    isMandatoryBodyPart: entry.isMandatoryBodyPart
                )
            }
            let wornAttachmentIds = Set(attachments.map { snapshot.linkTargetId($0) })
            OutfitActionSheetView(
                folder: folder,
                folderItems: folderItems,
                inventorySnapshot: snapshot,
                wornWearables: wornWearables,
                wornAttachmentIds: wornAttachmentIds,
                isActive: isFolderActive,
                isPinned: commerceInventoryStore.outfitLookbookStore.isPinned(folder.id),
                canRefreshThumbnail: true,
                livePacketsAvailable: controller.supportsLiveWearablePackets,
                folderGateSummary: folderOutcomeSummary(replaceOutcome),
                folderLoadState: selectedOutfitLoadState,
                onRetryFolderLoad: {
                    selectedOutfitRefreshNonce += 1
                },
                onReplace: {
                    selectedOutfitFolder = nil
                    _ = commerceInventoryStore.planWearOutfitFolder(folderId: folder.id)
                    Task { _ = await controller.wearOutfitFolder(folder, replace: true) }
                },
                onAdd: {
                    selectedOutfitFolder = nil
                    _ = commerceInventoryStore.planWearOutfitFolder(folderId: folder.id)
                    Task { _ = await controller.wearOutfitFolder(folder, replace: false) }
                },
                onTakeOffOutfit: {
                    selectedOutfitFolder = nil
                    Task { _ = await controller.takeOffOutfitFolder(folder) }
                },
                onSaveCurrentLookHere: {
                    selectedOutfitFolder = nil
                    handleSaveCurrentLookHere(folder, isActive: isFolderActive)
                },
                onAddItemToOutfit: {
                    selectedOutfitFolder = nil
                    addingItemToOutfitFolder = folder
                },
                onWearOrAddItem: { item, isAttachment, addLayer in
                    Task {
                        if isAttachment {
                            _ = await controller.attachItem(item, pointId: 0, add: addLayer)
                        } else {
                            _ = await controller.wearItem(item)
                        }
                    }
                },
                onTakeOffOrDetachItem: { item in
                    Task { _ = await controller.takeOffOrDetachItem(item) }
                },
                onRemoveItemFromOutfit: { item in
                    Task { _ = await controller.removeItemFromOutfitFolder(item, folder: folder) }
                },
                onTogglePin: {
                    commerceInventoryStore.outfitLookbookStore.togglePin(folder.id)
                },
                onRefreshThumbnail: {
                    selectedOutfitFolder = nil
                    editingThumbnailOutfitFolder = folder
                },
                onFindOriginalItem: { item in
                    selectedOutfitFolder = nil
                    handleFindOriginalItem(item)
                },
                onFindAllLinksItem: { item in
                    selectedOutfitFolder = nil
                    let source = InventoryLinkScanner.linkManagerSource(for: item, in: snapshot)
                    linkManagerRequest = LinkManagerLaunchRequest(
                        initialTab: .findLinks,
                        source: source
                    )
                },
                onRename: {
                    selectedOutfitFolder = nil
                    renameOutfitText = folder.name
                    renamingOutfitFolder = folder
                },
                onDelete: {
                    selectedOutfitFolder = nil
                    deletingOutfitFolder = folder
                }
            )
            .linkpointScreenSurface()
            .presentationDetents([.medium, .large])
            .task(id: "\(folder.id.uuidString)-\(selectedOutfitRefreshNonce)") {
                let shouldFetch = selectedOutfitRefreshNonce > 0
                    || !commerceInventoryStore.inventorySnapshot.loaded.contains(folder.id)
                guard shouldFetch else {
                    selectedOutfitLoadState = .loaded(())
                    return
                }
                let previousState = selectedOutfitLoadState
                selectedOutfitLoadState = .loading(label: "Loading outfit items…")
                do {
                    try await commerceInventoryStore.fetchInventoryFolder(id: folder.id)
                    if Task.isCancelled {
                        selectedOutfitLoadState = previousState.kind == .loading ? .idle : previousState
                        return
                    }
                    selectedOutfitLoadState = .loaded(())
                } catch is CancellationError {
                    selectedOutfitLoadState = previousState.kind == .loading ? .idle : previousState
                } catch {
                    selectedOutfitLoadState = .error(
                        message: "Could not load items for this outfit. Check your connection and try again."
                    )
                }
            }
        }
        .sheet(item: $addingItemToOutfitFolder) { folder in
            OutfitItemPickerSheetView(
                folder: folder,
                controller: controller
            )
            .environment(commerceInventoryStore)
            .linkpointScreenSurface()
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showingShapeStudio) {
            ShapeStudioSheet(
                initialSlot: editingWearableSlot,
                initialOpenSaveAs: openShapeStudioInSaveAs
            )
            .environment(commerceInventoryStore)
        }
        .sheet(item: $editingThumbnailOutfitFolder) { folder in
            ChangeThumbnailSheetView(
                target: .folder(folder),
                isOutfitFolder: true,
                onCompleted: { notice in
                    controller.recordNotice(notice)
                }
            )
            .environment(commerceInventoryStore)
        }
        .sheet(item: $editingAttachmentTarget) { target in
            BuildStudioSheetView(
                target: target,
                onObjectTransformCommitted: { localId, transform in
                    renderingSettingsStore.sceneStore.updateSelfAttachmentTransform(
                        localId: localId,
                        transform: transform
                    )
                }
            )
            .environment(commerceInventoryStore)
        }
        .sheet(item: $paintingBomChannel) { channel in
            let existingId = commerceInventoryStore.localTextureRegistry.resolveBomOverride(
                bakedSlot: channel.teSlot
            )
            LocalTextureSketchpadSheetView(
                displayName: channel.label,
                initialUvOverlay: SecondLifeUvOverlay.fromChannel(channel),
                initialLocalTextureId: existingId,
                onBoundLocalTexture: { entry in
                    _ = commerceInventoryStore.applyLocalBomOverride(
                        bakedSlot: channel.teSlot,
                        localTextureId: entry.id
                    )
                },
                onPromoteToUpload: { entry in
                    paintingBomChannel = nil
                    promotedBomLocalTexture = entry
                }
            )
            .environment(commerceInventoryStore)
        }
        .sheet(item: $promotedBomLocalTexture) { localEntry in
            AssetUploadView(
                initialFolderId: nil,
                initialKind: .image,
                prequeuedFiles: [(localEntry.pngBytes, "\(localEntry.displayName).png")],
                onUploadCompleted: { receipts in
                    if let first = receipts.first {
                        _ = commerceInventoryStore.promoteLocalTexture(
                            localEntry.id,
                            toServerAssetId: first.assetId
                        )
                    }
                    promotedBomLocalTexture = nil
                }
            )
            .environment(commerceInventoryStore)
        }
        .sheet(item: $movingAttachmentItem) { item in
            AttachmentPointPickerSheet(
                title: L10n.Shell.Outfits.moveAttachmentTitle.formatted(
                    in: locale,
                    values: ["item": moveAttachmentPickerModel.itemName]
                ),
                currentPointId: movingAttachmentCurrentPointId,
                picker: $moveAttachmentPickerModel,
                accessibilityPrefix: "outfits_move_attach",
                isDestinationEnabled: { pointId in
                    WearablesController.AttachmentMoveDetachPolicy
                        .destinationEnabled(
                            currentPointId: movingAttachmentCurrentPointId,
                            destinationPointId: pointId,
                            canDetach: controller
                                .attachmentDetachAllowed(item),
                            add: moveAttachmentPickerModel.addMode
                        )
                },
                onSelectPoint: { pointId in
                    let addMode = moveAttachmentPickerModel.addMode
                    let currentPointId = movingAttachmentCurrentPointId
                    movingAttachmentItem = nil
                    movingAttachmentCurrentPointId = nil
                    Task {
                        _ = await controller.moveAttachment(
                            item, pointId: pointId, add: addMode,
                            currentPointId: currentPointId
                        )
                    }
                },
                onCancel: {
                    movingAttachmentItem = nil
                    movingAttachmentCurrentPointId = nil
                }
            )
            .linkpointScreenSurface()
            .presentationDetents([.medium, .large])
        }
        .confirmationDialog(
            pendingBulkDetachScope == .huds
                ? L10n.Shell.Outfits.detachAllHuds.key
                : L10n.Shell.Outfits.detachAllAttachments.key,
            isPresented: Binding(
                get: { pendingBulkDetachScope != nil },
                set: { if !$0 { pendingBulkDetachScope = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let scope = pendingBulkDetachScope {
                let targetItems = scope == .huds
                    ? hudAttachments.map(\.item)
                    : attachments
                Button(
                    scope == .huds
                        ? L10n.Shell.Outfits.detachAllHuds.key
                        : L10n.Shell.Outfits.detachAllAttachments.key,
                    role: .destructive
                ) {
                    pendingBulkDetachScope = nil
                    Task {
                        _ = await controller.detachAttachments(targetItems, scope: scope)
                        renderingSettingsStore.refreshSelfAvatarComplexityFromLiveScene()
                    }
                }
            }
            Button(L10n.Common.cancel.key, role: .cancel) {
                pendingBulkDetachScope = nil
            }
        } message: {
            if let scope = pendingBulkDetachScope {
                let count = scope == .huds ? hudAttachments.count : attachments.count
                if scope == .huds {
                    Text(
                        L10n.Shell.Outfits.detachAllHudsConfirmMessage.formatted(
                            in: locale,
                            values: ["count": "\(count)"]
                        )
                    )
                } else {
                    Text(
                        L10n.Shell.Outfits.detachAllAttachmentsConfirmMessage.formatted(
                            in: locale,
                            values: ["count": "\(count)"]
                        )
                    )
                }
            }
        }
        .confirmationDialog(
            L10n.Shell.Outfits.saveCurrentLookHere.key,
            isPresented: Binding(
                get: { overwritingOutfitFolder != nil },
                set: { if !$0 { overwritingOutfitFolder = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let folder = overwritingOutfitFolder {
                Button(
                    L10n.Shell.Outfits.overwriteOutfitAction.formatted(in: locale, values: ["name": folder.name]),
                    role: .destructive
                ) {
                    overwritingOutfitFolder = nil
                    Task { _ = await controller.overwriteOutfitFolder(folder) }
                }
            }
            Button(L10n.Common.cancel.key, role: .cancel) { overwritingOutfitFolder = nil }
        } message: {
            if let folder = overwritingOutfitFolder {
                Text(L10n.Shell.Outfits.overwriteOutfitMessage.formatted(in: locale, values: ["name": folder.name]))
            }
        }
        .alert(L10n.Shell.Outfits.saveCurrentOutfit.key, isPresented: $showingSaveOutfitAlert) {
            TextField(L10n.Shell.Outfits.outfitName.key, text: $newOutfitName)
            Button(L10n.Common.save.key) {
                let name = newOutfitName
                Task { _ = await controller.saveCurrentOutfit(named: name) }
            }
            .disabled(newOutfitName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button(L10n.Common.cancel.key, role: .cancel) {}
        } message: {
            Text(L10n.Shell.Outfits.saveOutfitMessage.key)
        }
        .alert(
            L10n.Shell.Outfits.renameOutfit.key,
            isPresented: Binding(
                get: { renamingOutfitFolder != nil },
                set: { if !$0 { renamingOutfitFolder = nil } }
            )
        ) {
            TextField(L10n.Shell.Outfits.outfitName.key, text: $renameOutfitText)
            Button(L10n.Shell.Outfits.rename.key) {
                guard let folder = renamingOutfitFolder else { return }
                let trimmed = renameOutfitText.trimmingCharacters(in: .whitespacesAndNewlines)
                renamingOutfitFolder = nil
                guard !trimmed.isEmpty else { return }
                let currentLocale = locale
                commerceInventoryStore.renameInventoryFolder(folderId: folder.id, newName: trimmed) { error in
                    if let error {
                        controller.recordNotice(
                            L10n.Shell.Outfits.renameFailed.formatted(
                                in: currentLocale,
                                values: ["error": error.localizedDescription]
                            )
                        )
                    } else {
                        controller.recordNotice(
                            L10n.Shell.Outfits.renamedOutfit.formatted(
                                in: currentLocale,
                                values: ["name": trimmed]
                            )
                        )
                        Task { await controller.refreshOutfitsInventory() }
                    }
                }
            }
            .disabled(renameOutfitText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button(L10n.Common.cancel.key, role: .cancel) { renamingOutfitFolder = nil }
        } message: {
            if let folder = renamingOutfitFolder {
                Text(L10n.Shell.Outfits.renamePrompt.formatted(in: locale, values: ["name": folder.name]))
            }
        }
        .confirmationDialog(
            L10n.Shell.Outfits.deleteOutfit.key,
            isPresented: Binding(
                get: { deletingOutfitFolder != nil },
                set: { if !$0 { deletingOutfitFolder = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let folder = deletingOutfitFolder {
                Button(L10n.Shell.Outfits.moveToTrash.key) {
                    deletingOutfitFolder = nil
                    let currentLocale = locale
                    commerceInventoryStore.trashInventoryFolder(folderId: folder.id) { error in
                        if let error {
                            controller.recordNotice(
                                L10n.Shell.Outfits.moveToTrashFailed.formatted(
                                    in: currentLocale,
                                    values: ["error": error.localizedDescription]
                                )
                            )
                        } else {
                            commerceInventoryStore.outfitLookbookStore.removeOutfitArtifacts(for: folder.id)
                            controller.recordNotice(
                                L10n.Shell.Outfits.movedToTrash.formatted(
                                    in: currentLocale,
                                    values: ["name": folder.name]
                                )
                            )
                            Task { await controller.refreshOutfitsInventory() }
                        }
                    }
                }
                Button(L10n.Shell.Outfits.deletePermanently.key, role: .destructive) {
                    deletingOutfitFolder = nil
                    let currentLocale = locale
                    commerceInventoryStore.removeInventoryFolder(folderId: folder.id) { error in
                        if let error {
                            controller.recordNotice(
                                L10n.Shell.Outfits.deleteFailed.formatted(
                                    in: currentLocale,
                                    values: ["error": error.localizedDescription]
                                )
                            )
                        } else {
                            controller.recordNotice(
                                L10n.Shell.Outfits.deletedOutfit.formatted(
                                    in: currentLocale,
                                    values: ["name": folder.name]
                                )
                            )
                            Task { await controller.refreshOutfitsInventory() }
                        }
                    }
                }
            }
            Button(L10n.Common.cancel.key, role: .cancel) { deletingOutfitFolder = nil }
        } message: {
            if let folder = deletingOutfitFolder {
                Text(L10n.Shell.Outfits.deleteMessage.formatted(in: locale, values: ["name": folder.name]))
            }
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Outfits.title,
            showsDismissButton: false
        )
    }

    private func handleSaveCurrentLookHere(_ folder: InventoryFolderInfo, isActive: Bool) {
        if isActive {
            Task { _ = await controller.overwriteOutfitFolder(folder) }
        } else {
            overwritingOutfitFolder = folder
        }
    }

    private func handleFindOriginalItem(_ item: InventoryItemInfo) {
        let result: InventoryFindOriginalResult
        if InventoryFindOriginalLogic.canFindOriginal(item: item) {
            result = commerceInventoryStore.revealOriginal(for: item)
        } else {
            result = commerceInventoryStore.revealDirectItem(itemId: item.id)
        }
        handleFindOriginalOutcome(result, label: item.name)
    }

    private func handleFindOriginalDirect(itemId: UUID, label: String) {
        let result = commerceInventoryStore.revealDirectItem(itemId: itemId)
        handleFindOriginalOutcome(result, label: label)
    }

    private func handleFindOriginalOutcome(_ result: InventoryFindOriginalResult, label: String) {
        switch result {
        case .resolved:
            break
        case .notYetLoaded:
            controller.recordNotice("Original for \"\(label)\" is in a folder that has not loaded yet. Refresh Inventory and try again.")
        case .broken(let reason):
            controller.recordNotice(reason.userMessage)
        }
    }

    private func wornAttachmentRow(
        for entry: ClassifiedWornAttachment,
        snapshot: InventorySnapshot,
        arcScore: Int? = nil,
        isHeavyArc: Bool = false
    ) -> some View {
        let item = entry.item
        let resolvedItem = entry.resolvedItem
        let liveAttachment = entry.liveAttachment
        let permissions = resolvedAttachmentPermissions(for: liveAttachment)
        let canEditAttachment = controller.supportsLiveWearablePackets
            && commerceInventoryStore.isConnected
            && liveAttachment != nil
            && permissions.modifyDenialStatus() == nil
        let displayName = WearableResolutionPolicy.isBlank(resolvedItem.name) ? item.name : resolvedItem.name
        return WornAttachmentRow(
            item: item,
            resolvedName: resolvedItem.name,
            attachmentPointName: liveAttachment?.attachmentPointName,
            arcScore: arcScore,
            isHeavyArc: isHeavyArc,
            livePacketsAvailable: controller.supportsLiveWearablePackets,
            canEdit: canEditAttachment,
            onFindOriginal: {
                handleFindOriginalItem(item)
            },
            onFindAllLinks: {
                let source = InventoryLinkScanner.linkManagerSource(for: item, in: snapshot)
                linkManagerRequest = LinkManagerLaunchRequest(
                    initialTab: .findLinks,
                    source: source
                )
            },
            onMove: {
                moveAttachmentPickerModel = OutfitActionPolicy.AttachmentPicker(
                    itemName: displayName,
                    addMode: true
                )
                movingAttachmentCurrentPointId = liveAttachment?.attachmentPoint
                movingAttachmentItem = item
            },
            onEdit: {
                guard let liveAttachment else { return }
                editingAttachmentTarget = BuildStudioTarget(
                    localId: liveAttachment.localId,
                    objectId: liveAttachment.fullId,
                    label: displayName,
                    initialFaceIndex: -1,
                    initialTab: .object,
                    initialTransform: liveAttachment.attachmentTransform,
                    selectedLocalIds: [liveAttachment.localId],
                    editLinked: false,
                    permissions: permissions,
                    coordinateSpace: .attachmentLocal,
                    attachmentPointName: liveAttachment.attachmentPointName
                )
            },
            onDetach: {
                Task {
                    _ = await controller.takeOffOrDetachItem(item)
                    renderingSettingsStore.refreshSelfAvatarComplexityFromLiveScene()
                }
            }
        )
    }

    private func resolvedAttachmentPermissions(
        for attachment: SelfWornAttachmentRecord?
    ) -> BuildStudioPermissions {
        var perms = BuildStudioPermissions(
            parcelAllowsBuild: true,
            canModify: true,
            canCopy: true,
            canTransfer: true,
            isLocked: false,
            isOwner: true
        )
        guard let attachment else { return perms }
        if let metadata = commerceInventoryStore.objectPropertiesByLocalId[attachment.localId] {
            if metadata.ownerMask != 0 {
                perms.ownerMask = metadata.ownerMask
                perms.canModify = (metadata.ownerMask & BuildStudioPermissionMask.modify) != 0
                perms.canCopy = (metadata.ownerMask & BuildStudioPermissionMask.copy) != 0
                perms.canTransfer = (metadata.ownerMask & BuildStudioPermissionMask.transfer) != 0
            }
        } else if let fullId = attachment.fullId,
                  let metadata = commerceInventoryStore.objectPropertiesById[fullId] {
            if metadata.ownerMask != 0 {
                perms.ownerMask = metadata.ownerMask
                perms.canModify = (metadata.ownerMask & BuildStudioPermissionMask.modify) != 0
                perms.canCopy = (metadata.ownerMask & BuildStudioPermissionMask.copy) != 0
                perms.canTransfer = (metadata.ownerMask & BuildStudioPermissionMask.transfer) != 0
            }
        }
        return perms
    }

    private func folderOutcomeSummary(_ result: OutfitActionPolicy.FolderWearResult) -> String? {
        switch result {
        case .applied:
            return nil
        case .empty(let name):
            return L10n.Shell.Outfits.folderEmpty.formatted(in: locale, values: ["name": name])
        case .syncing:
            return L10n.Shell.Outfits.syncInProgress.localized(in: locale)
        case .notConnected:
            return commerceInventoryStore.formatOutfitActionResult(.notConnected)
        case .blockedByRlva(let reason):
            return commerceInventoryStore.formatOutfitActionResult(.blockedByRlva(reason: reason))
        case .failed(let reason):
            return commerceInventoryStore.formatOutfitActionResult(.failed(reason: reason))
        }
    }
}

private struct WornWearableRow: View {
    @Environment(\.locale) private var locale
    let entry: WearableResolutionPolicy.Worn
    let livePacketsAvailable: Bool
    let onFindOriginal: () -> Void
    let onFindAllLinks: () -> Void
    let onEditWearable: () -> Void
    let onTakeOff: () -> Void

    private var bomChipKind: OutfitActionPolicy.BomChipKind {
        OutfitActionPolicy.bomChipKind(slotCode: entry.slot.code)
    }

    private var isMandatory: Bool {
        if case .mandatoryBadge = bomChipKind { return true }
        return entry.isMandatoryBodyPart
    }

    private var chipActions: SsaShapeSaveBakePolicy.ChipActions {
        SsaShapeSaveBakePolicy.chipActions(slotCode: entry.slot.code)
    }

    private var canTakeOff: Bool {
        chipActions.takeOff && AgentWearablesFoundationPolicy.takeOffRowEnabled(isMandatory: isMandatory)
    }

    var body: some View {
        let localizedSlotLabel = entry.slot.labelKey.localized(in: locale)
        let displayEntryName = WearableResolutionPolicy.isBlank(entry.name) ? localizedSlotLabel : entry.name
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.slot.labelKey.key)
                        .linkpointFont(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.secondary)
                    if isMandatory {
                        Text(L10n.Shell.Outfits.required.key)
                            .linkpointFont(.caption2)
                            .linkpointPadding(.horizontal, .compact)
                            .linkpointPadding(.vertical, .micro)
                            .background(Color.secondary.opacity(0.16), in: Capsule())
                            .foregroundStyle(
                                Color.primary.opacity(
                                    AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                                )
                            )
                    } else if entry.slot.isBomLayer {
                        Text(L10n.Shell.Outfits.bom.key)
                            .linkpointFont(.caption2)
                            .linkpointPadding(.horizontal, .compact)
                            .linkpointPadding(.vertical, .micro)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                    }
                }
                Text(displayEntryName)
                    .linkpointFont(.body)
                    .lineLimit(1)
                Text(
                    isMandatory
                        ? L10n.Shell.Outfits.requiredBodyPartNote.localized(in: locale)
                        : L10n.Shell.Outfits.removeFromSlot.formatted(in: locale, values: ["slot": localizedSlotLabel])
                )
                .linkpointFont(.caption2)
                .foregroundStyle(
                    isMandatory
                        ? Color.primary.opacity(AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha)
                        : Color.secondary
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                onFindOriginal()
            } label: {
                Image(systemName: LinkpointIcons.Status.noResults.systemName)
                    .linkpointFont(.body)
                    .frame(minWidth: 48, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                L10n.Shell.Outfits.findOriginalA11y.formatted(
                    in: locale,
                    values: ["name": displayEntryName]
                )
            )
            .accessibilityIdentifier("outfits_find_original_slot_\(entry.slot.code)")

            Button {
                onFindAllLinks()
            } label: {
                Image(systemName: LinkpointIcons.Action.linkSlurl.systemName)
                    .linkpointFont(.body)
                    .frame(minWidth: 44, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                L10n.Shell.LinkManager.findAllLinksA11y.formatted(
                    in: locale,
                    values: ["name": displayEntryName]
                )
            )
            .accessibilityIdentifier("outfits_find_all_links_slot_\(entry.slot.code)")

            if chipActions.editInShapeStudio {
                Button {
                    onEditWearable()
                } label: {
                    Text(L10n.Shell.Outfits.edit.key)
                        .linkpointFont(.subheadline)
                        .frame(minWidth: 44, minHeight: 44)
                        .linkpointPadding(.horizontal, .cozy)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(
                    entry.slot == .shape
                        ? L10n.Shell.Outfits.editShapeA11y.localized(in: locale)
                        : L10n.Shell.Outfits.editWearableA11y.formatted(
                            in: locale,
                            values: ["slot": localizedSlotLabel]
                        )
                )
                .accessibilityIdentifier("outfits_edit_shape_slot_\(entry.slot.code)")
            }

            Button {
                onTakeOff()
            } label: {
                Text(L10n.Shell.Outfits.takeOff.key)
                    .linkpointFont(.subheadline)
                    .frame(minWidth: 44, minHeight: 44)
                    .linkpointPadding(.horizontal, .cozy)
            }
            .buttonStyle(.bordered)
            .disabled(!canTakeOff)
            .opacity(
                (!canTakeOff || !livePacketsAvailable)
                    ? AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                    : 1.0
            )
            .accessibilityLabel(
                L10n.Shell.Outfits.takeOffSlotA11y.formatted(in: locale, values: ["slot": localizedSlotLabel])
            )
            .accessibilityIdentifier("outfits_take_off_slot_\(entry.slot.code)")
        }
        .frame(minHeight: 44)
    }
}

private struct ClassifiedWornAttachment: Identifiable {
    let item: InventoryItemInfo
    let resolvedItem: InventoryItemInfo
    let liveAttachment: SelfWornAttachmentRecord?
    let group: OutfitActionPolicy.WornAttachmentGroup

    var id: UUID { item.id }
}

private struct WornAttachmentRow: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    let item: InventoryItemInfo
    let resolvedName: String
    let attachmentPointName: String?
    let arcScore: Int?
    let isHeavyArc: Bool
    let livePacketsAvailable: Bool
    let canEdit: Bool
    let onFindOriginal: () -> Void
    let onFindAllLinks: () -> Void
    let onMove: () -> Void
    let onEdit: () -> Void
    let onDetach: () -> Void

    var body: some View {
        let displayName = WearableResolutionPolicy.isBlank(resolvedName) ? item.name : resolvedName
        HStack(spacing: theme.spacing(.regular)) {
            VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                Text(displayName)
                    .linkpointFont(.body)
                    .lineLimit(1)
                HStack(spacing: theme.spacing(.compact)) {
                    if let attachmentPointName, !attachmentPointName.isEmpty {
                        Text(attachmentPointName)
                            .linkpointFont(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(L10n.Shell.Outfits.attachment.key)
                            .linkpointFont(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let arcScore {
                        Text(
                            L10n.Shell.Outfits.arcItemBadge.formatted(
                                in: locale,
                                values: [
                                    "score": AvatarComplexityNumberFormatter.format(
                                        arcScore,
                                        locale: locale
                                    ),
                                ]
                            )
                        )
                        .linkpointFont(.caption2, weight: isHeavyArc ? .semibold : .medium)
                        .monospacedDigit()
                        .foregroundStyle(
                            isHeavyArc
                                ? theme.scheme.secondary.color
                                : theme.scheme.onSurfaceVariant.color
                        )
                        .lineLimit(1)
                        .accessibilityIdentifier("outfits_attachment_arc_\(item.id.uuidString)")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                onFindOriginal()
            } label: {
                Image(systemName: LinkpointIcons.Status.noResults.systemName)
                    .linkpointFont(.body)
                    .frame(minWidth: 48, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                L10n.Shell.Outfits.findOriginalA11y.formatted(
                    in: locale,
                    values: ["name": displayName]
                )
            )
            .accessibilityIdentifier("outfits_find_original_attachment_\(item.id.uuidString)")

            Button {
                onFindAllLinks()
            } label: {
                Image(systemName: LinkpointIcons.Action.linkSlurl.systemName)
                    .linkpointFont(.body)
                    .frame(minWidth: 44, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                L10n.Shell.LinkManager.findAllLinksA11y.formatted(
                    in: locale,
                    values: ["name": displayName]
                )
            )
            .accessibilityIdentifier("outfits_find_all_links_attachment_\(item.id.uuidString)")

            Button {
                onMove()
            } label: {
                Text(L10n.Shell.Outfits.move.key)
                    .linkpointFont(.subheadline)
                    .frame(minWidth: 44, minHeight: 44)
                    .linkpointPadding(.horizontal, .cozy)
            }
            .buttonStyle(.bordered)
            .disabled(!livePacketsAvailable)
            .opacity(
                livePacketsAvailable
                    ? 1.0
                    : AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
            )
            .accessibilityIdentifier("outfits_move_attachment_\(item.id.uuidString)")

            Button {
                onEdit()
            } label: {
                Text(L10n.Shell.Outfits.edit.key)
                    .linkpointFont(.subheadline)
                    .frame(minWidth: 44, minHeight: 44)
                    .linkpointPadding(.horizontal, .cozy)
            }
            .buttonStyle(.bordered)
            .disabled(!canEdit)
            .opacity(
                canEdit
                    ? 1.0
                    : AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
            )
            .accessibilityIdentifier("outfits_edit_attachment_\(item.id.uuidString)")

            Button {
                onDetach()
            } label: {
                Text(L10n.Shell.Outfits.detach.key)
                    .linkpointFont(.subheadline)
                    .frame(minWidth: 44, minHeight: 44)
                    .linkpointPadding(.horizontal, .cozy)
            }
            .buttonStyle(.bordered)
            .opacity(
                livePacketsAvailable
                    ? 1.0
                    : AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
            )
            .accessibilityIdentifier("outfits_detach_\(item.id.uuidString)")
        }
        .frame(minHeight: 44)
    }
}

private struct OutfitMiniThumbnailView: View {
    @Environment(\.linkpointTheme) private var theme
    let folderId: UUID
    let lookbookStore: OutfitLookbookStore

    var body: some View {
        #if canImport(UIKit)
            if let image = lookbookStore.thumbnailImage(for: folderId) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 36, height: 48)
                    .linkpointCornerClip(.small)
            } else {
                placeholder
            }
        #else
            placeholder
        #endif
    }

    private var placeholder: some View {
        ZStack {
            theme.roundedRectangle(.small)
                .fill(theme.scheme.surfaceContainerHigh.color)
            Image(systemName: "hanger")
                .linkpointFont(.subheadline)
                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
        }
        .frame(width: 36, height: 48)
    }
}

struct OutfitLookbookCardView<Footer: View, ContextMenuContent: View>: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    let entry: OutfitLookbookEntry
    let lookbookStore: OutfitLookbookStore
    let onSelect: (() -> Void)?
    let onTogglePin: () -> Void
    let cardAccessibilityIdentifier: String?
    let pinAccessibilityIdentifier: String?
    private let footer: Footer
    private let contextMenuContent: ContextMenuContent

    init(
        entry: OutfitLookbookEntry,
        lookbookStore: OutfitLookbookStore,
        onSelect: (() -> Void)? = nil,
        onTogglePin: @escaping () -> Void,
        cardAccessibilityIdentifier: String? = nil,
        pinAccessibilityIdentifier: String? = nil,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder contextMenuContent: () -> ContextMenuContent
    ) {
        self.entry = entry
        self.lookbookStore = lookbookStore
        self.onSelect = onSelect
        self.onTogglePin = onTogglePin
        self.cardAccessibilityIdentifier = cardAccessibilityIdentifier
        self.pinAccessibilityIdentifier = pinAccessibilityIdentifier
        self.footer = footer()
        self.contextMenuContent = contextMenuContent()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            ZStack(alignment: .topTrailing) {
                if let onSelect {
                    Button(action: onSelect) {
                        thumbnailSurface
                            .aspectRatio(3.0 / 4.0, contentMode: .fit)
                            .linkpointCornerClip(.medium)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Shell.Outfits.openActionsA11y.formatted(in: locale, values: ["name": entry.folder.name]))
                } else {
                    thumbnailSurface
                        .aspectRatio(3.0 / 4.0, contentMode: .fit)
                        .linkpointCornerClip(.medium)
                }

                HStack(spacing: theme.spacing(.micro)) {
                    if entry.isActive {
                        Text(L10n.Shell.Common.active.key)
                            .linkpointFont(.caption2, weight: .semibold)
                            .foregroundStyle(theme.scheme.onPrimary.color)
                            .linkpointPadding(.horizontal, .cozy)
                            .linkpointPadding(.vertical, .micro)
                            .background(
                                Capsule()
                                    .fill(theme.scheme.primary.color)
                            )
                            .accessibilityLabel(L10n.Shell.Outfits.currentlyActiveOutfitA11y.key)

                        if entry.hasUnsavedChanges {
                            Text(L10n.Shell.Outfits.unsavedBadge.key)
                                .linkpointFont(.caption2, weight: .semibold)
                                .foregroundStyle(theme.scheme.onTertiaryContainer.color)
                                .linkpointPadding(.horizontal, .compact)
                                .linkpointPadding(.vertical, .micro)
                                .background(
                                    Capsule()
                                        .fill(theme.scheme.tertiaryContainer.color)
                                )
                                .accessibilityLabel(L10n.Shell.Outfits.unsavedBadgeA11y.key)
                                .accessibilityIdentifier("outfits_active_dirty_badge")
                        }
                    }

                    Spacer(minLength: 4)

                    Button(action: onTogglePin) {
                        Image(systemName: entry.isPinned ? "pin.fill" : "pin")
                            .linkpointFont(.subheadline, weight: .semibold)
                            .foregroundStyle(
                                entry.isPinned
                                    ? theme.scheme.primary.color
                                    : theme.scheme.onSurface.color
                            )
                            .frame(minWidth: 48, minHeight: 48)
                            .background(
                                Circle()
                                    .fill(theme.scheme.surface.color.opacity(0.86))
                                    .frame(width: 34, height: 34)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(entry.isPinned ? "Unpin \(entry.folder.name)" : "Pin \(entry.folder.name)")
                    .outfitCardAccessibilityIdentifier(pinAccessibilityIdentifier)
                }
                .linkpointPadding(.micro)
            }

            if let onSelect {
                Button(action: onSelect) {
                    metadataLabels
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                metadataLabels
            }

            footer
        }
        .linkpointPadding(.cozy)
        .linkpointCardSurface(cornerRole: .medium)
        .linkpointCornerBorder(
            entry.isActive
                ? theme.scheme.primary.color
                : theme.scheme.outlineVariant.color.opacity(0.45),
            cornerRole: .medium,
            lineWidth: entry.isActive ? 2 : 1
        )
        .contextMenu {
            contextMenuContent
        }
        .outfitCardAccessibilityIdentifier(cardAccessibilityIdentifier)
    }

    private var metadataLabels: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
            Text(entry.folder.name)
                .linkpointFont(.subheadline, weight: .semibold)
                .foregroundStyle(theme.scheme.onSurface.color)
                .lineLimit(1)

            Text(
                entry.itemCount == 1
                    ? L10n.Shell.Outfits.itemCountOne.localized(in: locale)
                    : L10n.Shell.Outfits.itemCountMany.formatted(in: locale, values: ["count": "\(entry.itemCount)"])
            )
            .linkpointFont(.caption)
            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            .lineLimit(1)
        }
        .linkpointPadding(.horizontal, .micro)
    }

    @ViewBuilder
    private var thumbnailSurface: some View {
        #if canImport(UIKit)
            if let image = lookbookStore.thumbnailImage(for: entry.id) {
                Color.clear
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .accessibilityLabel(L10n.Shell.Outfits.thumbnailForA11y.formatted(in: locale, values: ["name": entry.folder.name]))
            } else {
                fallbackThumbnail
            }
        #else
            fallbackThumbnail
        #endif
    }

    private var fallbackThumbnail: some View {
        ZStack {
            theme.scheme.surfaceContainerHigh.color
            VStack(spacing: theme.spacing(.compact)) {
                Image(systemName: "hanger")
                    .linkpointFont(.title2)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                Text("\(entry.itemCount)")
                    .linkpointFont(.caption, weight: .semibold)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            }
        }
        .accessibilityLabel(
            L10n.Shell.Outfits.thumbnailPlaceholderA11y.formatted(
                in: locale,
                values: ["name": entry.folder.name, "count": "\(entry.itemCount)"]
            )
        )
    }
}

private extension View {
    @ViewBuilder
    func outfitCardAccessibilityIdentifier(_ identifier: String?) -> some View {
        if let identifier, !identifier.isEmpty {
            accessibilityIdentifier(identifier)
        } else {
            self
        }
    }
}

private struct OutfitActionSheetView: View {
    let folder: InventoryFolderInfo
    let folderItems: [InventoryItemInfo]
    let inventorySnapshot: InventorySnapshot
    let wornWearables: [WornWearableInfo]
    let wornAttachmentIds: Set<UUID>
    let isActive: Bool
    let isPinned: Bool
    let canRefreshThumbnail: Bool
    let livePacketsAvailable: Bool
    let folderGateSummary: String?
    let folderLoadState: AsyncLoadState<Void>
    let onRetryFolderLoad: () -> Void
    let onReplace: () -> Void
    let onAdd: () -> Void
    let onTakeOffOutfit: () -> Void
    let onSaveCurrentLookHere: () -> Void
    let onAddItemToOutfit: () -> Void
    let onWearOrAddItem: (InventoryItemInfo, Bool, Bool) -> Void
    let onTakeOffOrDetachItem: (InventoryItemInfo) -> Void
    let onRemoveItemFromOutfit: (InventoryItemInfo) -> Void
    let onTogglePin: () -> Void
    let onRefreshThumbnail: () -> Void
    let onFindOriginalItem: (InventoryItemInfo) -> Void
    let onFindAllLinksItem: (InventoryItemInfo) -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    var body: some View {
        List {
            if let folderGateSummary {
                Section {
                    Text(folderGateSummary)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("outfits_sheet_gate_summary")
                }
            }
            Section {
                Button {
                    onReplace()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                            Text(OutfitActionPolicy.FolderWearMode.replace.labelKey.key)
                            Text(L10n.Shell.Outfits.replaceDescription.key)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: LinkpointIcons.Status.loading.systemName)
                    }
                    .frame(minHeight: 44)
                }
                .opacity(
                    livePacketsAvailable
                        ? 1.0
                        : AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                )
                .accessibilityIdentifier("outfits_sheet_replace")

                Button {
                    onAdd()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                            Text(OutfitActionPolicy.FolderWearMode.add.labelKey.key)
                            Text(L10n.Shell.Outfits.addDescription.key)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: LinkpointIcons.Action.addCircleOutline.systemName)
                    }
                    .frame(minHeight: 44)
                }
                .opacity(
                    livePacketsAvailable
                        ? 1.0
                        : AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                )
                .accessibilityIdentifier("outfits_sheet_add")

                Button {
                    onTakeOffOutfit()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                            Text(L10n.Shell.Outfits.takeOffOutfit.key)
                            Text(L10n.Shell.Outfits.takeOffOutfitDescription.key)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "minus.circle")
                    }
                    .frame(minHeight: 44)
                }
                .opacity(
                    livePacketsAvailable
                        ? 1.0
                        : AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                )
                .accessibilityIdentifier("outfits_sheet_take_off")
            }

            Section(L10n.Shell.Outfits.manageFolder.key) {
                Button {
                    onSaveCurrentLookHere()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                            Text(L10n.Shell.Outfits.saveCurrentLookHere.key)
                            Text(
                                isActive
                                    ? L10n.Shell.Outfits.updateActiveOutfitDetail.key
                                    : L10n.Shell.Outfits.replaceOutfitItemsDetail.key
                            )
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "square.and.arrow.down.on.square")
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("outfits_sheet_save_current_look_here")

                Button {
                    onTogglePin()
                } label: {
                    Label(
                        isPinned ? L10n.Shell.Outfits.unpinFromLookbookTop.key : L10n.Shell.Outfits.pinToLookbookTop.key,
                        systemImage: isPinned ? "pin.slash" : "pin.fill"
                    )
                    .frame(minHeight: 48)
                }
                .accessibilityIdentifier("outfits_sheet_pin")

                if canRefreshThumbnail {
                    Button {
                        onRefreshThumbnail()
                    } label: {
                        Label(L10n.Shell.Thumbnail.changeThumbnail.key, systemImage: "photo.badge.plus")
                            .frame(minHeight: 48)
                    }
                    .accessibilityHint(L10n.Shell.Thumbnail.changeThumbnailHint.key)
                    .accessibilityIdentifier("outfits_sheet_refresh_thumbnail")
                }

                Button {
                    onRename()
                } label: {
                    Label(L10n.Shell.Outfits.renameOutfit.key, systemImage: LinkpointIcons.Action.edit.systemName)
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("outfits_sheet_rename")

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label(L10n.Shell.Outfits.deleteOutfit.key, systemImage: LinkpointIcons.Action.deleteOutline.systemName)
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("outfits_sheet_delete")
            }

            Section(L10n.Shell.Outfits.outfitItemsCount.formatted(in: locale, values: ["count": "\(folderItems.count)"])) {
                Button {
                    onAddItemToOutfit()
                } label: {
                    Label(L10n.Shell.Outfits.addItemToOutfit.key, systemImage: LinkpointIcons.Action.addCircleOutline.systemName)
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("outfits_sheet_add_item")

                if folderLoadState.isRetryable {
                    AsyncLoadStateView(
                        state: folderLoadState,
                        accessibilityIdentifierPrefix: "outfits_sheet_items",
                        onRetry: onRetryFolderLoad
                    ) { _ in
                        EmptyView()
                    }
                } else if folderLoadState.kind == .loading && folderItems.isEmpty {
                    AsyncLoadStateView(
                        state: folderLoadState,
                        accessibilityIdentifierPrefix: "outfits_sheet_items"
                    ) { _ in
                        EmptyView()
                    }
                    .frame(minHeight: 44)
                } else if folderItems.isEmpty {
                    Text(L10n.Shell.Outfits.noItemsInOutfit.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                } else {
                    ForEach(folderItems) { item in
                        let actionState = OutfitActionPolicy.resolveSavedOutfitItemActions(
                            snapshot: inventorySnapshot,
                            item: item,
                            worn: wornWearables,
                            wornAttachmentIds: wornAttachmentIds
                        )
                        HStack(spacing: theme.spacing(.cozy)) {
                            VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                HStack(spacing: theme.spacing(.compact)) {
                                    Text(actionState.resolvedName)
                                        .linkpointFont(.body)
                                        .lineLimit(1)
                                    if actionState.isWorn {
                                        Text(L10n.Shell.Common.active.key)
                                            .linkpointFont(.caption2, weight: .semibold)
                                            .foregroundStyle(theme.scheme.onPrimaryContainer.color)
                                            .linkpointPadding(.horizontal, .compact)
                                            .linkpointPadding(.vertical, .micro)
                                            .background(
                                                Capsule()
                                                    .fill(theme.scheme.primaryContainer.color)
                                            )
                                    }
                                }
                                Text(actionState.typeLabel)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            if actionState.primaryAction != .none {
                                Button {
                                    switch actionState.primaryAction {
                                    case .takeOff, .detach:
                                        onTakeOffOrDetachItem(item)
                                    case .add:
                                        onWearOrAddItem(item, actionState.isAttachment, true)
                                    case .wear:
                                        onWearOrAddItem(item, actionState.isAttachment, false)
                                    case .none:
                                        break
                                    }
                                } label: {
                                    Text(primaryActionLabel(for: actionState.primaryAction))
                                        .linkpointFont(.footnote, weight: .medium)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .linkpointPadding(.horizontal, .compact)
                                }
                                .buttonStyle(.bordered)
                                .disabled(!isPrimaryActionEnabled(for: actionState))
                                .opacity(
                                    (!isPrimaryActionEnabled(for: actionState) || !livePacketsAvailable)
                                        ? AgentWearablesCofSyncPolicy.disabledChipForegroundAlpha
                                        : 1.0
                                )
                                .accessibilityIdentifier("outfits_sheet_item_action_\(item.id.uuidString)")
                            }

                            Button {
                                onFindOriginalItem(item)
                            } label: {
                                Label(L10n.Shell.Inventory.findOriginal.key, systemImage: LinkpointIcons.Action.search.systemName)
                                    .linkpointFont(.footnote, weight: .medium)
                                    .frame(minHeight: 48)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(L10n.Shell.Outfits.findOriginalA11y.formatted(in: locale, values: ["name": actionState.resolvedName]))
                            .accessibilityIdentifier("outfits_sheet_find_original_\(item.id.uuidString)")

                            Button {
                                onFindAllLinksItem(item)
                            } label: {
                                Image(systemName: LinkpointIcons.Action.linkSlurl.systemName)
                                    .linkpointFont(.body)
                                    .frame(minWidth: 44, minHeight: 48)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(
                                L10n.Shell.LinkManager.findAllLinksA11y.formatted(
                                    in: locale,
                                    values: ["name": actionState.resolvedName]
                                )
                            )
                            .accessibilityIdentifier("outfits_sheet_find_all_links_\(item.id.uuidString)")

                            if actionState.canRemoveFromOutfit, item.parentId == folder.id {
                                Button(role: .destructive) {
                                    onRemoveItemFromOutfit(item)
                                } label: {
                                    Image(systemName: LinkpointIcons.Action.deleteOutline.systemName)
                                        .linkpointFont(.body)
                                        .frame(minWidth: 44, minHeight: 48)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.bordered)
                                .accessibilityLabel(
                                    L10n.Shell.Outfits.removeItemFromOutfitA11y.formatted(
                                        in: locale,
                                        values: ["item": actionState.resolvedName, "outfit": folder.name]
                                    )
                                )
                                .accessibilityIdentifier("outfits_sheet_remove_item_\(item.id.uuidString)")
                            }
                        }
                    }
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) { dismiss() }
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: folder.name,
            showsDismissButton: false
        )
    }

    private func primaryActionLabel(for action: OutfitActionPolicy.SavedOutfitItemPrimaryAction) -> LocalizedStringKey {
        switch action {
        case .wear:
            return L10n.Shell.Outfits.wear.key
        case .add:
            return L10n.Shell.Common.add.key
        case .takeOff:
            return L10n.Shell.Outfits.takeOff.key
        case .detach:
            return L10n.Shell.Outfits.detach.key
        case .none:
            return L10n.Shell.Outfits.wear.key
        }
    }

    private func isPrimaryActionEnabled(for state: OutfitActionPolicy.SavedOutfitItemActionState) -> Bool {
        switch state.primaryAction {
        case .takeOff, .detach:
            return state.canTakeOffOrDetach
        case .add:
            return state.canAdd
        case .wear:
            return state.canWearReplace
        case .none:
            return false
        }
    }
}

private struct OutfitItemPickerSheetView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let folder: InventoryFolderInfo
    var controller: WearablesController

    @State private var searchQuery = ""

    var body: some View {
        let snapshot = commerceInventoryStore.inventorySnapshot
        let existingTargets = OutfitActionPolicy.linkedTargetIds(in: snapshot, folderId: folder.id)
        let candidates = OutfitActionPolicy.eligibleItemsToAddToOutfit(
            snapshot: snapshot,
            query: searchQuery
        )

        List {
            Section {
                HStack(spacing: theme.spacing(.cozy)) {
                    Image(systemName: LinkpointIcons.Action.search.systemName)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .accessibilityHidden(true)

                    AccessibleLabeledTextField(
                        L10n.Shell.Outfits.filterByName.key,
                        text: $searchQuery,
                        accessibilityIdentifier: "outfits_add_item_search_field"
                    )
                    .linkpointFont(.body)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    // Bevel per-field adoption
                    // (s2150): the outfits
                    // add-item search well in
                    // OutfitItemPickerSheetView
                    // takes the s2066 text-field
                    // bevel host (sunken,
                    // rimless, enabled
                    // forwarded -- this field
                    // is never disabled; only
                    // the Add buttons gate on
                    // controller.isBusy),
                    // following s2138-s2149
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
                            Image(systemName: LinkpointIcons.Action.clearInput.systemName)
                                .linkpointFont(.subheadline)
                                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.Shell.Outfits.clearSearchA11y.key)
                    }
                }
                .frame(minHeight: 44)
            }

            Section {
                if candidates.isEmpty {
                    Text(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? L10n.Shell.Outfits.noWearableItemsLoaded.key
                        : L10n.Shell.Outfits.noMatchingWearables.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                } else {
                    ForEach(candidates) { item in
                        let alreadyInOutfit = existingTargets.contains(snapshot.linkTargetId(item))
                        let typeLabel = OutfitActionPolicy.outfitContentLabel(snapshot: snapshot, item: item)
                        HStack(spacing: theme.spacing(.regular)) {
                            VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                Text(item.name)
                                    .linkpointFont(.body)
                                    .lineLimit(1)
                                Text(typeLabel)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            if alreadyInOutfit {
                                Text(L10n.Shell.Outfits.inOutfit.key)
                                    .linkpointFont(.caption, weight: .semibold)
                                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                                    .linkpointPadding(.horizontal, .cozy)
                                    .linkpointPadding(.vertical, .micro)
                                    .background(
                                        Capsule()
                                            .fill(theme.scheme.surfaceContainerHigh.color)
                                    )
                            } else {
                                Button {
                                    Task {
                                        _ = await controller.addItemToOutfitFolder(item, folder: folder)
                                    }
                                } label: {
                                    Text(L10n.Shell.Outfits.addToOutfit.key)
                                        .linkpointFont(.subheadline)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .linkpointPadding(.horizontal, .cozy)
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(controller.isBusy)
                                .accessibilityLabel(
                                    L10n.Shell.Outfits.addItemToOutfitA11y.formatted(
                                        in: locale,
                                        values: ["item": item.name, "outfit": folder.name]
                                    )
                                )
                                .accessibilityIdentifier("outfits_picker_add_\(item.id.uuidString)")
                            }
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Shell.Common.done.key) { dismiss() }
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: "Add Item to \(folder.name)",
            showsDismissButton: false
        )
    }
}

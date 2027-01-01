// Linkpoint for iOS — Reusable Inventory Asset Picker sheet.
//
// Native SwiftUI `.sheet` backed by `CommerceInventoryStore` for selecting a
// Texture (`0`) or PBR Material (`57`) asset directly inside Build Studio.
// Compiles cleanly under both SwiftPM (`LinkpointCore`) and Xcode iOS builds.

import SwiftUI

/// Reusable modal sheet for picking a Texture, PBR Material, or copy+transfer
/// group notice attachment from session inventory.
struct InventoryAssetPickerSheetView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let filterMode: InventoryAssetPickerLogic.FilterMode
    let title: String
    private let onSelectAsset: ((_ assetId: UUID, _ itemName: String) -> Void)?
    private let onSelectItem: ((_ item: InventoryItemInfo) -> Void)?
    var onDismiss: (() -> Void)?

    @State private var currentFolderId: UUID?
    @State private var searchQuery = ""
    // Mirror cycle 1140: s2047 fetch-state host (the
    // share picker adopted it in c1134; this asset
    // picker still carried a hardcoded English error
    // and a refresh nonce that stayed positive
    // forever, refetching every folder after the
    // first retry). Fetches route through runFetch
    // so failures surface as a classified, localized
    // banner with retry; a manual refresh is
    // consumed exactly once.
    @State private var fetchState = InventoryPickerFetchState()

    /// Build Studio initializer for single-asset-type selection (Texture `0` / PBR Material `57`).
    init(
        assetType: Int,
        title: String,
        onSelect: @escaping (_ assetId: UUID, _ itemName: String) -> Void,
        onDismiss: (() -> Void)? = nil
    ) {
        self.filterMode = .assetType(assetType)
        self.title = title
        self.onSelectAsset = onSelect
        self.onSelectItem = nil
        self.onDismiss = onDismiss
    }

    /// Generalized initializer returning the resolved `InventoryItemInfo` (e.g. for group notice attachments).
    init(
        filterMode: InventoryAssetPickerLogic.FilterMode,
        title: String,
        onSelectItem: @escaping (_ item: InventoryItemInfo) -> Void,
        onDismiss: (() -> Void)? = nil
    ) {
        self.filterMode = filterMode
        self.title = title
        self.onSelectAsset = nil
        self.onSelectItem = onSelectItem
        self.onDismiss = onDismiss
    }

    private var snapshot: InventorySnapshot {
        commerceInventoryStore.inventorySnapshot
    }

    private var activeFolderId: UUID? {
        currentFolderId ?? InventoryAssetPickerLogic.defaultFolderId(in: snapshot, filterMode: filterMode)
    }

    private var visible: InventoryVisibleEntries {
        guard let activeFolderId else {
            return InventoryVisibleEntries(isGlobalSearch: false, folders: [], items: [])
        }
        return InventoryAssetPickerLogic.filterEntries(
            in: snapshot,
            currentFolderId: activeFolderId,
            filterMode: filterMode,
            query: searchQuery
        )
    }

    private var breadcrumbs: [InventoryFolderInfo] {
        guard let activeFolderId else { return [] }
        return InventoryAssetPickerLogic.breadcrumbPath(in: snapshot, folderId: activeFolderId)
    }

    private var parentFolderId: UUID? {
        guard let activeFolderId else { return nil }
        return InventoryAssetPickerLogic.parentFolderId(in: snapshot, folderId: activeFolderId)
    }

    private var assetTypeLabel: String {
        switch filterMode {
        case .assetType(let assetType):
            return InventoryAssetPickerLogic.assetTypeLabel(for: assetType)
        case .noticeAttachment, .notecardAttachment:
            return "Item"
        }
    }

    private var minTouchTarget: CGFloat {
        max(CGFloat(BuildStudioAssetPickerPolicy.minTouchTarget), 48)
    }

    private func systemImage(for itemAssetType: Int) -> String {
        switch itemAssetType {
        case InventoryAssetPickerLogic.assetTexture:
            return "photo"
        case InventoryAssetPickerLogic.assetMaterial:
            return "square.3.layers.3d"
        case InventoryAssetPickerLogic.assetAnimation:
            return "figure.walk"
        case InventoryAssetPickerLogic.assetNotecard:
            return "doc.text"
        case 3:
            return "mappin.and.ellipse"
        case 6, 49:
            return "shippingbox"
        case 1:
            return "speaker.wave.2"
        case 10:
            return "chevron.left.forwardslash.chevron.right"
        case 5, 13:
            return "tshirt"
        default:
            return "paperclip"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            searchBar

            if !visible.isGlobalSearch, let activeFolderId {
                breadcrumbBar(activeFolderId: activeFolderId)
            }

            Divider()

            if fetchState.isLoading {
                AsyncLoadStateView(
                    state: AsyncLoadState<Void>.loading(
                        label: AppLocalization.string(
                            "inventory.picker.loading_folder",
                            locale: locale
                        )
                    ),
                    loadingMessage: AppLocalization.string("inventory.picker.loading_folder", locale: locale),
                    accessibilityIdentifierPrefix: "inventory_picker"
                ) { _ in
                    EmptyView()
                }
                .padding(.horizontal, 4)
            } else if let banner = fetchState.errorBanner() {
                // Session 2070: first ThemedInline host
                // adoption (cycle 1147 second slice).
                // Error tone + assertive priority come
                // from the adoption plan; retry rides
                // the host's bottom-action slot only
                // when shown, keeping its own
                // identifier and touch target. No
                // other call site migrates here.
                let plan = ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .error,
                        hasBottomAction: banner.showsRetry)
                let message = L10nKey(
                    rawValue: banner.messageKey
                ).localized(in: locale)
                if plan.hasBottomAction {
                    ThemedInlineStatusBanner(
                        message: message,
                        tone: plan.tone,
                        announcementOverride:
                            plan.announcementOverride,
                        bottomAction: {
                            Button(L10n.Common.retry.key) {
                                fetchState.retry()
                            }
                            .frame(
                                minHeight: minTouchTarget)
                            .accessibilityIdentifier(
                                "inventory_picker_fetch_retry"
                            )
                        }
                    )
                    .accessibilityIdentifier(
                        "inventory_picker_fetch_error_banner"
                    )
                } else {
                    ThemedInlineStatusBanner(
                        message: message,
                        tone: plan.tone,
                        announcementOverride:
                            plan.announcementOverride
                    )
                    .accessibilityIdentifier(
                        "inventory_picker_fetch_error_banner"
                    )
                }
            }

            if visible.folders.isEmpty && visible.items.isEmpty {
                if fetchState.errorBanner() == nil
                    && !fetchState.isLoading {
                    emptyStateCard
                }
                Spacer(minLength: 0)
            } else {
                assetList
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .linkpointSheetChrome(
            verbatimTitle: title,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction
        )
        .linkpointScreenSurface()
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("inventory_asset_picker_sheet")
        .onAppear {
            if currentFolderId == nil {
                currentFolderId = InventoryAssetPickerLogic.defaultFolderId(
                    in: snapshot,
                    filterMode: filterMode
                )
            }
        }
        .onChange(of: currentFolderId) { _, _ in
            fetchState.clearError()
        }
        .task(id: "\(activeFolderId?.uuidString ?? "none")-\(fetchState.retryNonce)") {
            await fetchFolderIfNeeded()
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField(L10n.Shell.Ui.searchLoadedInventory.key, text: $searchQuery)
                .linkpointFont(.body)
                .autocorrectionDisabled(true)
            #if os(iOS)
                .textInputAutocapitalization(.never)
            #endif
                .accessibilityLabel(L10n.Shell.Ui.searchLoadedInventory.key)
                .accessibilityIdentifier("inventory_picker_search")
                // Bevel per-field
                // adoption (s2246): the
                // inventory picker
                // search field takes
                // the s2066 text-field
                // bevel host (sunken,
                // rimless), applied on
                // the field control.
                // Seventh plain-
                // TextField census gap
                // after the labeled
                // census completed at
                // 144 opt-in call
                // sites (c1266 abuse
                // coordinate, s2243
                // radar IM, c1267 local
                // chat input, s2244
                // custom channel,
                // s2245 crash notes,
                // c1268 EEP preset
                // name first; the AO
                // rename and Graphics
                // preset-name alert
                // fields are deferred,
                // system alert
                // chrome). Enabled
                // true, no disabled
                // gate on the field;
                // theme env added to
                // the sheet. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil
                // on shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding, font,
                // autocorrection,
                // capitalization and
                // accessibility
                // untouched.
                .textFieldWellBevelHost(
                    enabled: true,
                    isRectangular: theme.layout.cornerSmall == 0,
                    cornerSmallPt: theme.layout.cornerSmall)

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Inventory.clearSearch.key)
                .accessibilityIdentifier("inventory_picker_clear_search")
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: minTouchTarget)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
    }

    private func breadcrumbBar(activeFolderId: UUID) -> some View {
        HStack(spacing: 6) {
            if let parentFolderId {
                Button {
                    currentFolderId = parentFolderId
                } label: {
                    DirectionalIcon(.chevronBackward)
                        .frame(
                            minWidth: minTouchTarget,
                            minHeight: minTouchTarget
                        )
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.Ui.parentFolder.key)
                .accessibilityHint(L10n.Shell.Ui.navigatesUpOneFolder.key)
                .accessibilityIdentifier("inventory_picker_up")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    if breadcrumbs.isEmpty {
                        Text(InventoryAssetPickerLogic.formattedBreadcrumbText(
                            in: snapshot,
                            folderId: activeFolderId
                        ))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(breadcrumbs.enumerated()), id: \.element.id) { index, folder in
                            if index > 0 {
                                DirectionalIcon(.chevronForward)
                                    .linkpointFont(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            Button {
                                currentFolderId = folder.id
                            } label: {
                                Text(folder.name.isEmpty ? "Folder" : folder.name)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(
                                        folder.id == activeFolderId ? Color.primary : Color.accentColor
                                    )
                                    .lineLimit(1)
                                    .padding(.horizontal, 4)
                                    .linkpointTouchTarget()
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10n.Shell.Ui.folder.formatted(in: locale, ["v1": "\(folder.name.isEmpty ? "Folder" : folder.name)"]))
                            .accessibilityIdentifier("inventory_picker_crumb_\(folder.id.uuidString)")
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("inventory_picker_breadcrumbs")

            Button {
                fetchState.retry()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(
                        minWidth: minTouchTarget,
                        minHeight: minTouchTarget
                    )
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(L10n.Shell.InventoryExt.refreshFolder.key)
            .accessibilityHint(L10n.Shell.Ui.reloadsTheCurrentInventoryFolder.key)
            .accessibilityIdentifier("inventory_picker_refresh")
        }
    }

    private var emptyStateCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch filterMode {
            case .assetType:
                Text(
                    visible.isGlobalSearch
                        ? "No matching loaded \(assetTypeLabel.lowercased())s found."
                        : "No matching \(assetTypeLabel.lowercased())s in this folder."
                )
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
            case .noticeAttachment, .notecardAttachment:
                Text(
                    visible.isGlobalSearch
                        ? L10n.Shell.Groups.noticeAttachmentPickerEmptySearch.key
                        : L10n.Shell.Groups.noticeAttachmentPickerEmptyFolder.key
                )
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
        .accessibilityIdentifier("inventory_picker_empty")
    }

    private var assetList: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(visible.folders) { folder in
                    Button {
                        currentFolderId = folder.id
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(Color.accentColor)
                                .accessibilityHidden(true)
                            Text(folder.name.isEmpty ? "Folder" : folder.name)
                                .linkpointFont(.body)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            DirectionalIcon(.chevronForward)
                                .linkpointFont(.caption)
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(
                            maxWidth: .infinity,
                            minHeight: minTouchTarget,
                            alignment: .leading
                        )
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Shell.Ui.folder.formatted(in: locale, ["v1": "\(folder.name.isEmpty ? "Folder" : folder.name)"]))
                    .accessibilityHint(L10n.Shell.Ui.opensFolder.key)
                    .accessibilityIdentifier("inventory_picker_folder_\(folder.id.uuidString)")
                }

                ForEach(visible.items) { item in
                    pickerItemRow(for: item)
                }
            }
            .padding(.bottom, 12)
        }
        .accessibilityIdentifier("inventory_picker_list")
    }

    @ViewBuilder
    private func pickerItemRow(for item: InventoryItemInfo) -> some View {
        switch filterMode {
        case .assetType(let targetAssetType):
            if let resolvedAssetId = InventoryAssetPickerLogic.resolveAssetId(
                in: snapshot,
                item: item
            ) {
                Button {
                    onSelectAsset?(resolvedAssetId, item.name)
                    onSelectItem?(snapshot.resolveLinkedItem(item))
                    finishSelection()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: systemImage(for: targetAssetType))
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .linkpointFont(.body)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(resolvedAssetId.uuidString.lowercased())
                                .linkpointFont(.caption2, design: .monospaced)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: minTouchTarget,
                        alignment: .leading
                    )
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.name), \(assetTypeLabel)")
                .accessibilityHint(L10n.Shell.Ui.selectsThis.formatted(in: locale, ["v1": "\(assetTypeLabel.lowercased())"]))
                .accessibilityIdentifier("inventory_picker_item_\(item.id.uuidString)")
            }
        case .noticeAttachment, .notecardAttachment:
            let resolvedItem: InventoryItemInfo? = filterMode == .notecardAttachment
                ? InventoryAssetPickerLogic.resolveNotecardAttachmentItem(
                    in: snapshot,
                    item: item
                )
                : InventoryAssetPickerLogic.resolveNoticeAttachmentItem(
                    in: snapshot,
                    item: item
                )
            if let resolvedItem {
                let typeWord = GroupNoticeAttachmentEligibility.typeLabel(for: resolvedItem.assetType)
                Button {
                    onSelectItem?(resolvedItem)
                    if let assetId = resolvedItem.assetId {
                        onSelectAsset?(assetId, resolvedItem.name)
                    }
                    finishSelection()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: systemImage(for: resolvedItem.assetType))
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(resolvedItem.name)
                                .linkpointFont(.body)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(typeWord)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: minTouchTarget,
                        alignment: .leading
                    )
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(resolvedItem.name), \(typeWord)")
                .accessibilityHint(L10n.Shell.Ui.selectsThis.formatted(in: locale, ["v1": "\(typeWord.lowercased())"]))
                .accessibilityIdentifier("inventory_picker_item_\(item.id.uuidString)")
            }
        }
    }

    private func finishSelection() {
        if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }

    private func fetchFolderIfNeeded() async {
        guard let folderId = activeFolderId else {
            return
        }
        // A retry is consumed exactly once, so later
        // folder navigation does not refetch folders
        // that are already loaded.
        let manualRefresh = fetchState.consumeManualRefresh()
        guard InventoryPickerFetchState.shouldFetchFolder(
            manualRefresh: manualRefresh,
            alreadyLoaded: snapshot.loaded.contains(folderId)
        ) else {
            return
        }
        do {
            _ = try await fetchState.runFetch {
                try await commerceInventoryStore
                    .fetchInventoryFolder(id: folderId)
            }
        } catch {
            // runFetch rethrows only cancellation (sheet
            // or task teardown); classified failures
            // already landed in fetchState for the
            // banner, with no raw error text stored.
        }
    }
}

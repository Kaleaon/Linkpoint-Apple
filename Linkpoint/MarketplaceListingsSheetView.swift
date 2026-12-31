// MarketplaceListingsSheetView.swift — Native Second Life Marketplace Listings
// workspace (`LLFloaterMarketplaceListings` & `LLFloaterMarketplaceValidation` parity).

import SwiftUI

/// Native Marketplace Listings merchant workspace reachable from `InventoryView`
/// and `LinkpointApp` (`SessionToolSheet.marketplaceListings`).
struct MarketplaceListingsSheetView: View {
    var embeddedInNavigationStack: Bool = false

    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    @State private var selectedTab: MarketplaceListingFilterTab = .all
    @State private var presentedWebEditor: MarketplaceSheetURL?
    @State private var validationSheetResult: MarketplaceValidationResult?
    @State private var associateTarget: MarketplaceListingTuple?
    @State private var associateListingIdText: String = ""
    @State private var versionPickerTarget: MarketplaceListingTuple?
    @State private var deleteTarget: MarketplaceListingTuple?
    @State private var showCreateFolderSheet: Bool = false
    @State private var newListingFolderName: String = ""
    @State private var localNotice: String?

    private var minTouchHeight: CGFloat {
        CGFloat(MarketplacePolicy.minTouchHeight)
    }

    private var listingsForTab: [MarketplaceListingTuple] {
        commerceInventoryStore.marketplaceListings(matching: selectedTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !commerceInventoryStore.isMarketplaceSlmSupported {
                unavailableView
            } else {
                merchantWorkspaceContent
            }
        }
        .linkpointScreenSurface()
        .linkpointSheetChrome(
            title: L10n.Shell.MarketplaceListings.title,
            embeddedInNavigationStack: embeddedInNavigationStack
        )
        .task {
            await loadInitialListings()
        }
        .sheet(
            item: $presentedWebEditor,
            onDismiss: {
                commerceInventoryStore.refreshAfterMarketplaceDismissal()
            },
            content: { sheetURL in
                MarketplaceSafariSheetContainer(url: sheetURL.url)
            }
        )
        .sheet(item: $validationSheetResult) { result in
            validationSheet(result: result)
        }
        .sheet(item: $associateTarget) { target in
            associateListingSheet(for: target)
        }
        .sheet(item: $versionPickerTarget) { target in
            versionFolderPickerSheet(for: target)
        }
        .sheet(isPresented: $showCreateFolderSheet) {
            createListingFolderSheet
        }
        .confirmationDialog(
            L10n.Shell.MarketplaceListings.deleteListingConfirmTitle.key,
            isPresented: Binding(
                get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } }
            ),
            titleVisibility: .visible,
            presenting: deleteTarget
        ) { target in
            Button(L10n.Shell.MarketplaceListings.deleteListingAction.key, role: .destructive) {
                let folderId = target.listingFolderId
                deleteTarget = nil
                Task {
                    try? await commerceInventoryStore.deleteMarketplaceListing(folderId: folderId)
                }
            }
            .accessibilityIdentifier("marketplace_confirm_delete_button")
            Button(L10n.Common.cancel.key, role: .cancel) {
                deleteTarget = nil
            }
        } message: { target in
            Text(
                L10n.Shell.MarketplaceListings.deleteListingConfirmMessage
                    .formatted(in: locale, ["name": target.name])
            )
        }
    }

    // MARK: - Unavailable / Non-SLM Grid State

    private var unavailableView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "storefront")
                .linkpointFont(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L10n.Shell.MarketplaceListings.statusUnavailableTitle.key)
                .linkpointFont(.headline)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("marketplace_listings_unavailable_title")
            Text(L10n.Shell.MarketplaceListings.statusUnavailableBody.key)
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Merchant Workspace

    private var merchantWorkspaceContent: some View {
        VStack(spacing: 0) {
            toolbarRow
            filterTabsRow
            if let syncError = commerceInventoryStore.marketplaceSyncError {
                ActionErrorBanner(
                    message: syncError,
                    onRetry: {
                        Task { await refreshAll() }
                    },
                    onDismiss: {
                        localNotice = nil
                    },
                    retryAccessibilityIdentifier: "marketplace_listings_retry_sync"
                )
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            if let localNotice {
                Text(localNotice)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("marketplace_listings_notice")
            }
            merchantBody
        }
    }

    private var toolbarRow: some View {
        HStack(spacing: 8) {
            if commerceInventoryStore.isSyncingMarketplaceListings {
                ProgressView()
                    .linkpointLoadingStatus(
                        L10n.Shell.MarketplaceListings.statusSyncing.localized(in: locale)
                    )
            }
            Spacer()
            if commerceInventoryStore.marketplaceListingsFolderId != nil {
                Button {
                    newListingFolderName = ""
                    showCreateFolderSheet = true
                } label: {
                    Label(
                        L10n.Shell.MarketplaceListings.newListingFolderAction.key,
                        systemImage: "folder.badge.plus"
                    )
                    .linkpointFont(.subheadline, weight: .semibold)
                    .frame(minHeight: minTouchHeight)
                    .padding(.horizontal, 10)
                }
                .buttonStyle(.bordered)
                .disabled(commerceInventoryStore.isSyncingMarketplaceListings)
                .accessibilityIdentifier("marketplace_new_listing_folder_button")
            }
            Button {
                Task { await refreshAll() }
            } label: {
                Label(
                    L10n.Shell.MarketplaceListings.refreshAction.key,
                    systemImage: "arrow.clockwise"
                )
                .linkpointFont(.subheadline)
                .frame(minHeight: minTouchHeight)
                .padding(.horizontal, 10)
            }
            .buttonStyle(.bordered)
            .disabled(commerceInventoryStore.isSyncingMarketplaceListings)
            .accessibilityIdentifier("marketplace_refresh_listings_button")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var filterTabsRow: some View {
        Picker(L10n.Shell.MarketplaceListings.filterTabsLabel.key, selection: $selectedTab) {
            Text(L10n.Shell.MarketplaceListings.tabAll.key).tag(MarketplaceListingFilterTab.all)
            Text(L10n.Shell.MarketplaceListings.tabActive.key).tag(MarketplaceListingFilterTab.active)
            Text(L10n.Shell.MarketplaceListings.tabInactive.key).tag(MarketplaceListingFilterTab.inactive)
            Text(L10n.Shell.MarketplaceListings.tabUnassociated.key).tag(MarketplaceListingFilterTab.unassociated)
        }
        .pickerStyle(.segmented)
        .frame(minHeight: minTouchHeight)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .accessibilityIdentifier("marketplace_listings_filter_picker")
    }

    @ViewBuilder
    private var merchantBody: some View {
        switch commerceInventoryStore.marketplaceMerchantStatus {
        case .initializing:
            VStack(spacing: 12) {
                Spacer()
                ProgressView()
                    .linkpointLoadingStatus(
                        L10n.Shell.MarketplaceListings.statusInitializing.localized(in: locale)
                    )
                Text(L10n.Shell.MarketplaceListings.statusInitializing.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .notMerchant:
            VStack(spacing: 12) {
                Spacer()
                Image(systemName: "person.badge.shield.checkmark")
                    .linkpointFont(.largeTitle)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(L10n.Shell.MarketplaceListings.statusNotMerchantTitle.key)
                    .linkpointFont(.headline)
                    .multilineTextAlignment(.center)
                Text(L10n.Shell.MarketplaceListings.statusNotMerchantBody.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("marketplace_not_merchant_state")
        case .unavailable(let reason):
            VStack(spacing: 12) {
                Spacer()
                Text(L10n.Shell.MarketplaceListings.statusUnavailableTitle.key)
                    .linkpointFont(.headline)
                Text(reason)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .unknown, .merchant:
            if listingsForTab.isEmpty {
                emptyListingsView
            } else {
                List(listingsForTab) { listing in
                    listingRow(listing)
                        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                }
                .listStyle(.plain)
                .linkpointFormSurface()
                .accessibilityIdentifier("marketplace_listings_list")
            }
        }
    }

    private var emptyListingsView: some View {
        VStack(spacing: 12) {
            Spacer()
            Text(emptyMessageKey(for: selectedTab))
                .linkpointFont(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .accessibilityIdentifier("marketplace_listings_empty_state")
            if commerceInventoryStore.marketplaceListingsFolderId == nil {
                Text(L10n.Shell.MarketplaceListings.missingRootFolderNotice.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func listingRow(_ listing: MarketplaceListingTuple) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text(listing.name)
                    .linkpointFont(.headline)
                    .lineLimit(2)
                Spacer()
                statusBadge(for: listing)
            }

            HStack(spacing: 12) {
                if listing.isAssociated {
                    Text(
                        L10n.Shell.MarketplaceListings.listingIdLabel
                            .formatted(in: locale, ["id": "\(listing.listingId)"])
                    )
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                }
                Text(stockLabel(for: listing))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(versionLabel(for: listing))
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if !listing.isAssociated {
                        Button {
                            Task {
                                _ = try? await commerceInventoryStore.createMarketplaceListing(
                                    folderId: listing.listingFolderId,
                                    name: listing.name
                                )
                            }
                        } label: {
                            Text(L10n.Shell.MarketplaceListings.createListingAction.key)
                                .linkpointFont(.caption, weight: .semibold)
                                .frame(minHeight: minTouchHeight)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(commerceInventoryStore.isSyncingMarketplaceListings)
                        .accessibilityIdentifier("marketplace_create_listing_\(listing.listingFolderId.uuidString)")

                        Button {
                            associateListingIdText = ""
                            associateTarget = listing
                        } label: {
                            Text(L10n.Shell.MarketplaceListings.associateListingAction.key)
                                .linkpointFont(.caption)
                                .frame(minHeight: minTouchHeight)
                        }
                        .buttonStyle(.bordered)
                        .disabled(commerceInventoryStore.isSyncingMarketplaceListings)
                        .accessibilityIdentifier("marketplace_associate_listing_\(listing.listingFolderId.uuidString)")
                    } else {
                        Button {
                            Task {
                                _ = try? await commerceInventoryStore.activateMarketplaceListing(
                                    folderId: listing.listingFolderId,
                                    isListed: !listing.isListed
                                )
                            }
                        } label: {
                            Text(
                                listing.isListed
                                    ? L10n.Shell.MarketplaceListings.deactivateAction.key
                                    : L10n.Shell.MarketplaceListings.activateAction.key
                            )
                            .linkpointFont(.caption, weight: .semibold)
                            .frame(minHeight: minTouchHeight)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(commerceInventoryStore.isSyncingMarketplaceListings)
                        .accessibilityIdentifier("marketplace_toggle_active_\(listing.listingFolderId.uuidString)")

                        Button {
                            versionPickerTarget = listing
                        } label: {
                            Text(L10n.Shell.MarketplaceListings.setVersionAction.key)
                                .linkpointFont(.caption)
                                .frame(minHeight: minTouchHeight)
                        }
                        .buttonStyle(.bordered)
                        .disabled(commerceInventoryStore.isSyncingMarketplaceListings)
                        .accessibilityIdentifier("marketplace_set_version_\(listing.listingFolderId.uuidString)")

                        Button {
                            Task {
                                _ = try? await commerceInventoryStore.syncMarketplaceStockCount(
                                    listingFolderId: listing.listingFolderId
                                )
                            }
                        } label: {
                            Text(L10n.Shell.MarketplaceListings.syncStockAction.key)
                                .linkpointFont(.caption)
                                .frame(minHeight: minTouchHeight)
                        }
                        .buttonStyle(.bordered)
                        .disabled(commerceInventoryStore.isSyncingMarketplaceListings)
                        .accessibilityIdentifier("marketplace_sync_stock_\(listing.listingFolderId.uuidString)")

                        if let editURL = commerceInventoryStore.marketplaceListingEditURL(for: listing.listingFolderId) {
                            Button {
                                presentedWebEditor = MarketplaceSheetURL(url: editURL)
                            } label: {
                                Label(
                                    L10n.Shell.MarketplaceListings.editOnWebAction.key,
                                    systemImage: "safari"
                                )
                                .linkpointFont(.caption)
                                .frame(minHeight: minTouchHeight)
                            }
                            .buttonStyle(.bordered)
                            .disabled(presentedWebEditor != nil)
                            .accessibilityIdentifier("marketplace_edit_web_\(listing.listingFolderId.uuidString)")
                        }

                        Button(role: .destructive) {
                            deleteTarget = listing
                        } label: {
                            Text(L10n.Shell.MarketplaceListings.deleteListingAction.key)
                                .linkpointFont(.caption)
                                .frame(minHeight: minTouchHeight)
                        }
                        .buttonStyle(.bordered)
                        .disabled(commerceInventoryStore.isSyncingMarketplaceListings)
                        .accessibilityIdentifier("marketplace_delete_listing_\(listing.listingFolderId.uuidString)")
                    }

                    Button {
                        let result = commerceInventoryStore.validateMarketplaceListing(
                            folderId: listing.listingFolderId,
                            versionFolderId: listing.versionFolderId
                        )
                        validationSheetResult = result
                    } label: {
                        Text(L10n.Shell.MarketplaceListings.validateAction.key)
                            .linkpointFont(.caption)
                            .frame(minHeight: minTouchHeight)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("marketplace_validate_listing_\(listing.listingFolderId.uuidString)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("marketplace_listing_row_\(listing.listingFolderId.uuidString)")
    }

    private func statusBadge(for listing: MarketplaceListingTuple) -> some View {
        let key: LocalizedStringKey
        let color: Color
        if listing.isActive {
            key = L10n.Shell.MarketplaceListings.statusActiveBadge.key
            color = theme.statusColor(.positive)
        } else if listing.isAssociated {
            key = L10n.Shell.MarketplaceListings.statusInactiveBadge.key
            color = theme.statusColor(.warning)
        } else {
            key = L10n.Shell.MarketplaceListings.statusUnassociatedBadge.key
            color = .secondary
        }
        return Text(key)
            .linkpointFont(.caption2, weight: .semibold)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }

    // MARK: - Modal Sheets

    private func validationSheet(result: MarketplaceValidationResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if result.issues.isEmpty {
                Label(
                    L10n.Shell.MarketplaceListings.validationPassed.key,
                    systemImage: "checkmark.seal.fill"
                )
                .linkpointFont(.body)
                .foregroundStyle(theme.statusColor(.positive))
                .padding()
                .accessibilityIdentifier("marketplace_validation_passed")
            } else {
                List(result.issues) { issue in
                    HStack(alignment: .top, spacing: 10) {
                        Image(
                            systemName: issue.severity == .error
                                ? "xmark.octagon.fill"
                                : "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(
                            issue.severity == .error
                                ? theme.scheme.error.color
                                : theme.statusColor(.warning)
                        )
                        .accessibilityHidden(true)
                        Text(issue.message)
                            .linkpointFont(.subheadline)
                    }
                }
                .listStyle(.plain)
                .linkpointFormSurface()
            }
        }
        .linkpointScreenSurface()
        .linkpointSheetChrome(
            title: L10n.Shell.MarketplaceListings.validationTitle,
            embeddedInNavigationStack: false
        )
    }

    private func associateListingSheet(for target: MarketplaceListingTuple) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // Bevel per-field adoption
            // (c1243): the marketplace
            // associate listing ID well
            // takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true, no
            // disabled gate on the
            // field itself), host on
            // the field control,
            // caption label outside
            // the overlay, per field
            // not to the sheet body.
            // The s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is
            // decorative and
            // hit-test-transparent,
            // label, binding,
            // identifier and keyboard
            // type untouched.
            AccessibleLabeledTextField(
                L10n.Shell.MarketplaceListings.associateFieldLabel.localized(in: locale),
                text: $associateListingIdText,
                accessibilityIdentifier: "marketplace_associate_id_field",
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            #if canImport(UIKit)
            .keyboardType(.numberPad)
            #endif
            Button {
                let parsed = Int(associateListingIdText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
                let folderId = target.listingFolderId
                associateTarget = nil
                Task {
                    _ = try? await commerceInventoryStore.associateMarketplaceListing(
                        folderId: folderId,
                        listingId: parsed
                    )
                }
            } label: {
                Text(L10n.Shell.MarketplaceListings.associateConfirm.key)
                    .linkpointFont(.subheadline, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: minTouchHeight)
            }
            .buttonStyle(.borderedProminent)
            .disabled((Int(associateListingIdText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) <= 0)
            .accessibilityIdentifier("marketplace_associate_confirm_button")
            Spacer()
        }
        .padding(16)
        .linkpointScreenSurface()
        .linkpointSheetChrome(
            title: L10n.Shell.MarketplaceListings.associateTitle,
            embeddedInNavigationStack: false
        )
    }

    private func versionFolderPickerSheet(for target: MarketplaceListingTuple) -> some View {
        let subfolders = commerceInventoryStore.inventorySnapshot.children(of: target.listingFolderId)
        return VStack(spacing: 0) {
            if subfolders.isEmpty {
                Spacer()
                Text(L10n.Shell.MarketplaceListings.noSubfoldersForVersion.key)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(24)
                Spacer()
            } else {
                List(subfolders) { folder in
                    Button {
                        let listingFolderId = target.listingFolderId
                        let versionFolderId = folder.id
                        versionPickerTarget = nil
                        Task {
                            _ = try? await commerceInventoryStore.setMarketplaceVersionFolder(
                                listingFolderId: listingFolderId,
                                versionFolderId: versionFolderId
                            )
                        }
                    } label: {
                        HStack {
                            Image(systemName: "folder")
                                .accessibilityHidden(true)
                            Text(folder.name)
                                .linkpointFont(.body)
                            Spacer()
                            if target.versionFolderId == folder.id {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(minHeight: minTouchHeight)
                    }
                    .accessibilityIdentifier("marketplace_version_option_\(folder.id.uuidString)")
                }
                .listStyle(.plain)
                .linkpointFormSurface()
            }
        }
        .linkpointScreenSurface()
        .linkpointSheetChrome(
            title: L10n.Shell.MarketplaceListings.setVersionTitle,
            embeddedInNavigationStack: false
        )
    }

    private var createListingFolderSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Bevel per-field adoption
            // (s2211): the marketplace
            // create-folder name well
            // takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true, no
            // disabled gate on the
            // field itself), host on
            // the field control,
            // caption label outside
            // the overlay, per field
            // not to the sheet body.
            // The s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is
            // decorative and
            // hit-test-transparent,
            // label, binding and
            // identifier untouched.
            AccessibleLabeledTextField(
                L10n.Shell.MarketplaceListings.createFolderNameLabel.localized(in: locale),
                text: $newListingFolderName,
                accessibilityIdentifier: "marketplace_new_folder_name_field",
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            Button {
                let trimmed = newListingFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty,
                      let rootId = commerceInventoryStore.marketplaceListingsFolderId else {
                    return
                }
                showCreateFolderSheet = false
                commerceInventoryStore.createInventoryFolder(parentId: rootId, name: trimmed) { err in
                    if let err {
                        localNotice = err.localizedDescription
                    } else {
                        commerceInventoryStore.fetchInventoryFolder(id: rootId) { _ in }
                    }
                }
            } label: {
                Text(L10n.Shell.MarketplaceListings.createFolderConfirm.key)
                    .linkpointFont(.subheadline, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: minTouchHeight)
            }
            .buttonStyle(.borderedProminent)
            .disabled(newListingFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("marketplace_new_folder_confirm_button")
            Spacer()
        }
        .padding(16)
        .linkpointScreenSurface()
        .linkpointSheetChrome(
            title: L10n.Shell.MarketplaceListings.createFolderTitle,
            embeddedInNavigationStack: false
        )
    }

    // MARK: - Helpers

    private func loadInitialListings() async {
        guard commerceInventoryStore.isMarketplaceSlmSupported else { return }
        if commerceInventoryStore.marketplaceMerchantStatus == .unknown {
            let status = await commerceInventoryStore.initializeMarketplaceSLM()
            guard status.isMerchant else { return }
        }
        if commerceInventoryStore.marketplaceMerchantStatus.isMerchant {
            _ = try? await commerceInventoryStore.fetchMarketplaceListings()
        }
    }

    private func refreshAll() async {
        guard commerceInventoryStore.isMarketplaceSlmSupported else { return }
        if let rootId = commerceInventoryStore.marketplaceListingsFolderId {
            commerceInventoryStore.fetchInventoryFolder(id: rootId) { _ in }
        }
        let status = await commerceInventoryStore.initializeMarketplaceSLM()
        if status.isMerchant {
            _ = try? await commerceInventoryStore.fetchMarketplaceListings()
        }
    }

    private func stockLabel(for listing: MarketplaceListingTuple) -> String {
        if listing.isLimitedStock {
            return L10n.Shell.MarketplaceListings.stockCount
                .formatted(in: locale, ["count": "\(listing.countOnHand)"])
        }
        return L10n.Shell.MarketplaceListings.stockUnlimited.localized(in: locale)
    }

    private func versionLabel(for listing: MarketplaceListingTuple) -> String {
        if let versionId = listing.versionFolderId,
           let folder = commerceInventoryStore.inventorySnapshot.folders[versionId] {
            return L10n.Shell.MarketplaceListings.versionFolderLabel
                .formatted(in: locale, ["name": folder.name])
        }
        return L10n.Shell.MarketplaceListings.noVersionFolderLabel.localized(in: locale)
    }

    private func emptyMessageKey(for tab: MarketplaceListingFilterTab) -> LocalizedStringKey {
        switch tab {
        case .all: return L10n.Shell.MarketplaceListings.emptyAll.key
        case .active: return L10n.Shell.MarketplaceListings.emptyActive.key
        case .inactive: return L10n.Shell.MarketplaceListings.emptyInactive.key
        case .unassociated: return L10n.Shell.MarketplaceListings.emptyUnassociated.key
        }
    }
}

extension MarketplaceValidationResult: Identifiable {
    var id: UUID { listingFolderId }
}

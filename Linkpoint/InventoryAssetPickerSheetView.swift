// Linkpoint for iOS — Reusable Inventory Asset Picker sheet.
//
// Native SwiftUI `.sheet` backed by `CommerceInventoryStore` for selecting a
// Texture (`0`) or PBR Material (`57`) asset directly inside Build Studio.
// Compiles cleanly under both SwiftPM (`LinkpointCore`) and Xcode iOS builds.

import SwiftUI

/// Reusable modal sheet for picking a Texture or PBR Material from session inventory.
struct InventoryAssetPickerSheetView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let assetType: Int
    let title: String
    let onSelect: (_ assetId: UUID, _ itemName: String) -> Void
    var onDismiss: (() -> Void)?

    @State private var currentFolderId: UUID?
    @State private var searchQuery = ""
    @State private var loadingFolder = false
    @State private var refreshNonce = 0

    private var snapshot: InventorySnapshot {
        commerceInventoryStore.inventorySnapshot
    }

    private var activeFolderId: UUID? {
        currentFolderId ?? InventoryAssetPickerLogic.defaultFolderId(in: snapshot, assetType: assetType)
    }

    private var visible: InventoryVisibleEntries {
        guard let activeFolderId else {
            return InventoryVisibleEntries(isGlobalSearch: false, folders: [], items: [])
        }
        return InventoryAssetPickerLogic.filterEntries(
            in: snapshot,
            currentFolderId: activeFolderId,
            assetType: assetType,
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
        InventoryAssetPickerLogic.assetTypeLabel(for: assetType)
    }

    private var minTouchTarget: CGFloat {
        CGFloat(BuildStudioAssetPickerPolicy.minTouchTarget)
    }

    private var assetSystemImage: String {
        assetType == InventoryAssetPickerLogic.assetMaterial
            ? "square.3.layers.3d"
            : "photo"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            searchBar

            if !visible.isGlobalSearch, let activeFolderId {
                breadcrumbBar(activeFolderId: activeFolderId)
            }

            Divider()

            if loadingFolder {
                AccessibleLoadingRow(
                    AppLocalization.string("inventory.picker.loading_folder", locale: locale),
                    font: .footnote
                )
                .padding(.horizontal, 4)
            }

            if visible.folders.isEmpty && visible.items.isEmpty && !loadingFolder {
                emptyStateCard
                Spacer(minLength: 0)
            } else {
                assetList
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .linkpointSheetChrome(
            title: title,
            dismissLabel: "Close",
            dismissPlacement: .cancellationAction
        )
        .linkpointScreenSurface()
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("inventory_asset_picker_sheet")
        .onAppear {
            if currentFolderId == nil {
                currentFolderId = InventoryAssetPickerLogic.defaultFolderId(
                    in: snapshot,
                    assetType: assetType
                )
            }
        }
        .task(id: "\(activeFolderId?.uuidString ?? "none")-\(refreshNonce)") {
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

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Inventory.clearSearch.key)
                .accessibilityIdentifier("inventory_picker_clear_search")
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: minTouchTarget)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }

    private func breadcrumbBar(activeFolderId: UUID) -> some View {
        HStack(spacing: 6) {
            if let parentFolderId {
                Button {
                    currentFolderId = parentFolderId
                } label: {
                    Image(systemName: "chevron.left")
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
                                Image(systemName: "chevron.right")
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
                refreshNonce += 1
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
            Text(
                visible.isGlobalSearch
                    ? "No matching loaded \(assetTypeLabel.lowercased())s found."
                    : "No matching \(assetTypeLabel.lowercased())s in this folder."
            )
            .linkpointFont(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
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
                            Image(systemName: "chevron.right")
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
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Shell.Ui.folder.formatted(in: locale, ["v1": "\(folder.name.isEmpty ? "Folder" : folder.name)"]))
                    .accessibilityHint(L10n.Shell.Ui.opensFolder.key)
                    .accessibilityIdentifier("inventory_picker_folder_\(folder.id.uuidString)")
                }

                ForEach(visible.items) { item in
                    if let resolvedAssetId = InventoryAssetPickerLogic.resolveAssetId(
                        in: snapshot,
                        item: item
                    ) {
                        Button {
                            onSelect(resolvedAssetId, item.name)
                            if let onDismiss {
                                onDismiss()
                            } else {
                                dismiss()
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: assetSystemImage)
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
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(item.name), \(assetTypeLabel)")
                        .accessibilityHint(L10n.Shell.Ui.selectsThis.formatted(in: locale, ["v1": "\(assetTypeLabel.lowercased())"]))
                        .accessibilityIdentifier("inventory_picker_item_\(item.id.uuidString)")
                    }
                }
            }
            .padding(.bottom, 12)
        }
        .accessibilityIdentifier("inventory_picker_list")
    }

    private func fetchFolderIfNeeded() async {
        guard let folderId = activeFolderId else { return }
        let shouldFetch = refreshNonce > 0 || !snapshot.loaded.contains(folderId)
        guard shouldFetch else { return }
        loadingFolder = true
        defer { loadingFolder = false }
        do {
            try await commerceInventoryStore.fetchInventoryFolder(id: folderId)
        } catch is CancellationError {
            return
        } catch {
            // Best-effort load; empty state remains actionable.
        }
    }
}

/// Modal inventory picker sheet for selecting a single optional transferable
/// inventory item (such as a landmark, object, notecard, or texture) to attach
/// to a group notice.
struct GroupNoticeAttachmentPickerSheetView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let onSelect: (GroupNoticeAttachmentSelection) -> Void

    @State private var currentFolderId: UUID?
    @State private var searchQuery = ""
    @State private var loadingFolder = false
    @State private var refreshNonce = 0

    private var snapshot: InventorySnapshot {
        commerceInventoryStore.inventorySnapshot
    }

    private var activeFolderId: UUID? {
        currentFolderId ?? GroupNoticeAttachmentPickerLogic.defaultFolderId(in: snapshot)
    }

    private var visible: InventoryVisibleEntries {
        guard let activeFolderId else {
            return InventoryVisibleEntries(isGlobalSearch: false, folders: [], items: [])
        }
        return GroupNoticeAttachmentPickerLogic.filterEntries(
            in: snapshot,
            currentFolderId: activeFolderId,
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

    private var minTouchTarget: CGFloat {
        48
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AccessibleLabeledTextField(
                    L10n.Shell.Ui.searchLoadedInventory.key,
                    text: $searchQuery,
                    prompt: L10n.Shell.Ui.searchLoadedInventory.key,
                    accessibilityIdentifier: "group_notice_attachment_picker_search",
                    minHeight: minTouchTarget
                )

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
                    .accessibilityIdentifier("group_notice_attachment_picker_clear_search")
                }
            }

            if !visible.isGlobalSearch, let activeFolderId {
                breadcrumbBar(activeFolderId: activeFolderId)
            }

            Divider()

            if loadingFolder {
                AccessibleLoadingRow(
                    AppLocalization.string("inventory.picker.loading_folder", locale: locale),
                    font: .footnote
                )
                .padding(.horizontal, 4)
            }

            if visible.folders.isEmpty && visible.items.isEmpty && !loadingFolder {
                Text(L10n.Shell.Groups.noTransferableItems.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("group_notice_attachment_picker_empty")
                Spacer(minLength: 0)
            } else {
                itemList
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .linkpointSheetChrome(
            title: L10n.Shell.Groups.noticeAttachmentPickerTitle.localized(in: locale),
            dismissLabel: L10n.Common.close.localized(in: locale),
            dismissPlacement: .cancellationAction
        )
        .linkpointScreenSurface()
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("group_notice_attachment_picker_sheet")
        .onAppear {
            if currentFolderId == nil {
                currentFolderId = GroupNoticeAttachmentPickerLogic.defaultFolderId(in: snapshot)
            }
        }
        .task(id: "\(activeFolderId?.uuidString ?? "none")-\(refreshNonce)") {
            await fetchFolderIfNeeded()
        }
    }

    private func breadcrumbBar(activeFolderId: UUID) -> some View {
        HStack(spacing: 6) {
            if let parentFolderId {
                Button {
                    currentFolderId = parentFolderId
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.Ui.parentFolder.key)
                .accessibilityHint(L10n.Shell.Ui.navigatesUpOneFolder.key)
                .accessibilityIdentifier("group_notice_attachment_picker_up")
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
                                Image(systemName: "chevron.right")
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
                            .accessibilityLabel(
                                L10n.Shell.Ui.folder.formatted(
                                    in: locale,
                                    ["v1": "\(folder.name.isEmpty ? "Folder" : folder.name)"]
                                )
                            )
                        }
                    }
                }
            }

            Button {
                refreshNonce += 1
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(L10n.Shell.InventoryExt.refreshFolder.key)
            .accessibilityHint(L10n.Shell.Ui.reloadsTheCurrentInventoryFolder.key)
            .accessibilityIdentifier("group_notice_attachment_picker_refresh")
        }
    }

    private var itemList: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(visible.folders) { folder in
                    Button {
                        currentFolderId = folder.id
                        searchQuery = ""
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
                            Image(systemName: "chevron.right")
                                .linkpointFont(.caption)
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget, alignment: .leading)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        L10n.Shell.Ui.folder.formatted(
                            in: locale,
                            ["v1": "\(folder.name.isEmpty ? "Folder" : folder.name)"]
                        )
                    )
                    .accessibilityHint(L10n.Shell.Ui.opensFolder.key)
                    .accessibilityIdentifier("group_notice_attachment_picker_folder_\(folder.id.uuidString)")
                }

                ForEach(visible.items) { item in
                    let evaluation = GroupNoticeAttachmentPickerLogic.evaluateItem(in: snapshot, item: item)
                    let typeLabel = assetTypeLabel(for: item.assetType)
                    Button {
                        guard evaluation.canShare else { return }
                        onSelect(GroupNoticeAttachmentPickerLogic.selection(for: item))
                        dismiss()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: systemImage(for: item.assetType))
                                .foregroundStyle(evaluation.canShare ? Color.accentColor : Color.secondary)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name.isEmpty ? typeLabel : item.name)
                                    .linkpointFont(.body)
                                    .foregroundStyle(evaluation.canShare ? .primary : .secondary)
                                    .lineLimit(2)
                                Text(typeLabel)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                if let blocked = evaluation.blockedReason {
                                    Text(blocked.message)
                                        .linkpointFont(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget, alignment: .leading)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .disabled(!evaluation.canShare)
                    .accessibilityLabel(
                        evaluation.canShare
                            ? "\(item.name.isEmpty ? typeLabel : item.name), \(typeLabel)"
                            : "\(item.name.isEmpty ? typeLabel : item.name), \(evaluation.blockedReason?.message ?? "")"
                    )
                    .accessibilityIdentifier("group_notice_attachment_picker_item_\(item.id.uuidString)")
                }
            }
            .padding(.bottom, 12)
        }
        .accessibilityIdentifier("group_notice_attachment_picker_list")
    }

    private func systemImage(for assetType: Int) -> String {
        switch assetType {
        case 0: return "photo"
        case 1: return "waveform"
        case 3: return "mappin.and.ellipse"
        case 6: return "shippingbox"
        case 7: return "doc.text"
        case 10: return "chevron.left.forwardslash.chevron.right"
        case 57: return "square.3.layers.3d"
        default: return "paperclip"
        }
    }

    private func fetchFolderIfNeeded() async {
        guard let folderId = activeFolderId else { return }
        let shouldFetch = refreshNonce > 0 || !snapshot.loaded.contains(folderId)
        guard shouldFetch else { return }
        loadingFolder = true
        defer { loadingFolder = false }
        do {
            try await commerceInventoryStore.fetchInventoryFolder(id: folderId)
        } catch is CancellationError {
            return
        } catch {
            // Best-effort load; empty state remains actionable.
        }
    }
}

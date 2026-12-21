// ChangeThumbnailSheetView.swift — Native SwiftUI AISv3 thumbnail preview and
// editor sheet presented from OutfitsView, OutfitLookbookSheetView, and
// InventoryActionSheetView.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// Reusable thumbnail preview surface backed by `OutfitLookbookStore` (for
/// outfit folders) and `CommerceInventoryStore.loadTexturePreview(assetId:)`
/// (via `ViewerAssetTextureFetchSource`, honoring `noAssetFetch`).
struct InventoryThumbnailPreviewView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale

    let targetName: String
    let thumbnailId: UUID?
    let outfitFolderId: UUID?
    let fallbackSystemImage: String
    var size: CGFloat = 64
    var cornerRadius: CGFloat = 10

    #if canImport(UIKit)
        @State private var loadedImage: UIImage?
    #endif

    private var normalizedThumbnailId: UUID? {
        LlsdXmlCodec.normalizeThumbnailId(thumbnailId)
    }

    var body: some View {
        Group {
            #if canImport(UIKit)
                if let image = resolvedLocalImage ?? loadedImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .accessibilityLabel(
                            L10n.Shell.Thumbnail.currentPreviewA11y.formatted(
                                in: locale,
                                values: ["name": targetName]
                            )
                        )
                } else {
                    placeholderView
                }
            #else
                placeholderView
            #endif
        }
        .id(commerceInventoryStore.outfitLookbookStore.thumbnailRevision)
        #if canImport(UIKit)
            .task(id: normalizedThumbnailId) {
                await loadRemotePreviewIfNeeded()
            }
        #endif
    }

    #if canImport(UIKit)
        private var resolvedLocalImage: UIImage? {
            guard let outfitFolderId else { return nil }
            return commerceInventoryStore.outfitLookbookStore.thumbnailImage(for: outfitFolderId)
        }

        private func loadRemotePreviewIfNeeded() async {
            guard let assetId = normalizedThumbnailId else {
                loadedImage = nil
                return
            }
            if let outfitFolderId,
               !commerceInventoryStore.outfitLookbookStore.needsSyncedThumbnailDownload(
                   for: outfitFolderId,
                   remoteAssetId: assetId
               ),
               let cached = commerceInventoryStore.outfitLookbookStore.thumbnailImage(for: outfitFolderId) {
                loadedImage = cached
                return
            }
            let result = await commerceInventoryStore.loadTexturePreview(assetId: assetId)
            if case .success(let preview) = result {
                let image = UIImage(cgImage: preview.cgImage)
                loadedImage = image
                if let outfitFolderId {
                    _ = commerceInventoryStore.outfitLookbookStore.saveSyncedThumbnail(
                        image: image,
                        assetId: assetId,
                        for: outfitFolderId
                    )
                }
            }
        }
    #endif

    private var placeholderView: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.quaternary)
            Image(systemName: fallbackSystemImage)
                .linkpointFont(.title3)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .frame(width: size, height: size)
        .accessibilityLabel(
            L10n.Shell.Thumbnail.noThumbnailPlaceholderA11y.formatted(
                in: locale,
                values: ["name": targetName]
            )
        )
    }
}

/// Modal sheet for viewing, picking, uploading, or clearing an outfit or
/// inventory folder/item thumbnail via AISv3 `InventoryAPIv3` (with local
/// lookbook fallback for outfits on grids without `InventoryAPIv3`).
struct ChangeThumbnailSheetView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    let target: InventoryThumbnailTarget
    let isOutfitFolder: Bool
    #if canImport(UIKit)
        var onCaptureViewportThumbnail: (() async -> UIImage?)?
    #endif
    var onCompleted: ((String) -> Void)?

    @State private var showingTexturePicker = false
    @State private var showingPhotoPicker = false
    @State private var busyMessage: String?
    @State private var errorMessage: String?

    #if canImport(UIKit)
        private struct PendingThumbnailUpload {
            let sourceImage: UIImage
            let j2cBytes: Data
            let quote: NewFileAgentInventoryQuote
        }

        @State private var pendingUpload: PendingThumbnailUpload?
    #endif

    private var isAisSupported: Bool {
        commerceInventoryStore.isAisThumbnailSupported
    }

    private var currentThumbnailId: UUID? {
        switch target {
        case .folder(let folder):
            return LlsdXmlCodec.normalizeThumbnailId(
                commerceInventoryStore.inventorySnapshot.folders[folder.id]?.thumbnailId ?? folder.thumbnailId
            )
        case .item(let item):
            return LlsdXmlCodec.normalizeThumbnailId(
                commerceInventoryStore.inventorySnapshot.findItem(id: item.id)?.thumbnailId ?? item.thumbnailId
            )
        }
    }

    private var hasAnyThumbnail: Bool {
        if currentThumbnailId != nil {
            return true
        }
        if isOutfitFolder {
            return commerceInventoryStore.outfitLookbookStore.hasThumbnail(for: target.id)
        }
        return false
    }

    private var canCaptureViewport: Bool {
        #if canImport(UIKit)
            return (onCaptureViewportThumbnail ?? commerceInventoryStore.onCaptureViewportThumbnail) != nil
        #else
            return false
        #endif
    }

    private var fallbackSystemImage: String {
        if isOutfitFolder {
            return "tshirt"
        }
        return target.isFolder ? "folder.fill" : "shippingbox"
    }

    var body: some View {
        List {
            previewHeaderSection
            if let busyMessage {
                Section {
                    AccessibleLoadingRow(busyMessage, font: .subheadline)
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("change_thumbnail_loading_row")
                }
            }
            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                        .accessibilityIdentifier("change_thumbnail_error_text")
                }
            }
            actionsSection
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetPaneTitle(headerTitle: L10n.Shell.Thumbnail.changeThumbnail.localized(in: locale))
        .linkpointSheetChrome(
            title: L10n.Shell.Thumbnail.changeThumbnail,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction
        )
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showingTexturePicker) {
            InventoryAssetPickerSheetView(
                assetType: InventoryAssetPickerLogic.assetTexture,
                title: L10n.Shell.Thumbnail.pickTextureTitle.localized(in: locale),
                onSelect: { assetId, _ in
                    showingTexturePicker = false
                    Task { await applyExistingTexture(assetId: assetId) }
                }
            )
            .environment(commerceInventoryStore)
        }
        #if canImport(UIKit)
        .sheet(isPresented: $showingPhotoPicker) {
            PhotoPickerView(
                onBeginLoading: {
                    busyMessage = L10n.Shell.Thumbnail.quotingFeeStatus.localized(in: locale)
                },
                onPickBatch: { picks in
                    guard let first = picks.first else { return }
                    Task { await handlePickedPhotoData(first.0) }
                },
                onError: { detail in
                    busyMessage = nil
                    errorMessage = detail
                }
            )
        }
        .confirmationDialog(
            L10n.Shell.Thumbnail.confirmUploadTitle.key,
            isPresented: Binding(
                get: { pendingUpload != nil },
                set: { if !$0 { pendingUpload = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pending = pendingUpload {
                Button(uploadConfirmButtonLabel(cost: pending.quote.uploadPrice)) {
                    let confirmed = pending
                    pendingUpload = nil
                    Task { await executeConfirmedUpload(confirmed) }
                }
                .accessibilityIdentifier("change_thumbnail_confirm_upload_button")
            }
            Button(L10n.Common.cancel.key, role: .cancel) {
                pendingUpload = nil
            }
        } message: {
            if let pending = pendingUpload {
                Text(uploadConfirmMessage(cost: pending.quote.uploadPrice))
            }
        }
        #endif
    }

    // MARK: - Sections

    private var previewHeaderSection: some View {
        Section {
            HStack(spacing: 14) {
                InventoryThumbnailPreviewView(
                    targetName: target.name,
                    thumbnailId: currentThumbnailId,
                    outfitFolderId: isOutfitFolder ? target.id : nil,
                    fallbackSystemImage: fallbackSystemImage,
                    size: 72,
                    cornerRadius: 12
                )
                VStack(alignment: .leading, spacing: 4) {
                    Text(target.name)
                        .linkpointFont(.headline)
                        .lineLimit(2)
                        .linkpointHeading(.h2)
                    Text(syncStatusText)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var syncStatusText: String {
        if isAisSupported {
            return L10n.Shell.Thumbnail.syncedStatusLabel.localized(in: locale)
        }
        if isOutfitFolder {
            return L10n.Shell.Thumbnail.localOnlyOutfitStatusLabel.localized(in: locale)
        }
        return L10n.Shell.Thumbnail.aisUnavailableNotice.localized(in: locale)
    }

    private var actionsSection: some View {
        Section {
            if isAisSupported {
                Button {
                    errorMessage = nil
                    showingTexturePicker = true
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.Shell.Thumbnail.chooseInventoryTexture.key)
                                .linkpointFont(.body)
                            Text(L10n.Shell.Thumbnail.chooseInventoryTextureSubtitle.key)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "photo.on.rectangle")
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 48)
                }
                .disabled(busyMessage != nil)
                .accessibilityLabel(L10n.Shell.Thumbnail.chooseInventoryTexture.key)
                .accessibilityHint(L10n.Shell.Thumbnail.chooseInventoryTextureHint.key)
                .accessibilityIdentifier("change_thumbnail_pick_texture")
            }

            #if canImport(UIKit)
                if canCaptureViewport && (isAisSupported || isOutfitFolder) {
                    Button {
                        errorMessage = nil
                        Task { await captureViewportAndPrepare() }
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.Shell.Thumbnail.captureViewport.key)
                                    .linkpointFont(.body)
                                Text(L10n.Shell.Thumbnail.captureViewportSubtitle.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "camera.fill")
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 48)
                    }
                    .disabled(busyMessage != nil)
                    .accessibilityLabel(L10n.Shell.Thumbnail.captureViewport.key)
                    .accessibilityHint(L10n.Shell.Thumbnail.captureViewportHint.key)
                    .accessibilityIdentifier("change_thumbnail_capture_viewport")
                }
            #endif

            #if canImport(UIKit)
                if isAisSupported || isOutfitFolder {
                    Button {
                        errorMessage = nil
                        showingPhotoPicker = true
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.Shell.Thumbnail.chooseDevicePhoto.key)
                                    .linkpointFont(.body)
                                Text(L10n.Shell.Thumbnail.chooseDevicePhotoSubtitle.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "photo.badge.plus")
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 48)
                    }
                    .disabled(busyMessage != nil)
                    .accessibilityLabel(L10n.Shell.Thumbnail.chooseDevicePhoto.key)
                    .accessibilityHint(L10n.Shell.Thumbnail.chooseDevicePhotoHint.key)
                    .accessibilityIdentifier("change_thumbnail_pick_photo")
                }
            #endif

            if hasAnyThumbnail && (isAisSupported || isOutfitFolder) {
                Button(role: .destructive) {
                    errorMessage = nil
                    Task { await clearThumbnail() }
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.Shell.Thumbnail.clearThumbnail.key)
                                .linkpointFont(.body)
                            Text(L10n.Shell.Thumbnail.clearThumbnailSubtitle.key)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "trash")
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 48)
                }
                .disabled(busyMessage != nil)
                .accessibilityLabel(L10n.Shell.Thumbnail.clearThumbnail.key)
                .accessibilityHint(L10n.Shell.Thumbnail.clearThumbnailHint.key)
                .accessibilityIdentifier("change_thumbnail_clear")
            }
        }
    }

    // MARK: - Actions

    private func applyExistingTexture(assetId: UUID) async {
        busyMessage = L10n.Shell.Thumbnail.savingStatus.localized(in: locale)
        defer { busyMessage = nil }
        do {
            let persisted = try await patchTargetThumbnail(assetId: assetId)
            if persisted {
                if isOutfitFolder {
                    let folders = commerceInventoryStore.inventorySnapshot.folders[target.id].map { [$0] } ?? []
                    await commerceInventoryStore.syncOutfitLookbookThumbnails(for: folders)
                }
                let notice = L10n.Shell.Thumbnail.updatedNotice.formatted(
                    in: locale,
                    values: ["name": target.name]
                )
                onCompleted?(notice)
                dismiss()
            } else {
                errorMessage = L10n.Shell.Thumbnail.aisUnavailableNotice.localized(in: locale)
            }
        } catch {
            errorMessage = localizedThumbnailError(error)
        }
    }

    private func clearThumbnail() async {
        busyMessage = L10n.Shell.Thumbnail.savingStatus.localized(in: locale)
        defer { busyMessage = nil }
        if !isAisSupported {
            if isOutfitFolder {
                commerceInventoryStore.outfitLookbookStore.removeThumbnail(for: target.id)
                let notice = L10n.Shell.Thumbnail.clearedNotice.formatted(
                    in: locale,
                    values: ["name": target.name]
                )
                onCompleted?(notice)
                dismiss()
            } else {
                errorMessage = L10n.Shell.Thumbnail.aisUnavailableNotice.localized(in: locale)
            }
            return
        }
        do {
            _ = try await patchTargetThumbnail(assetId: nil)
            if isOutfitFolder {
                commerceInventoryStore.outfitLookbookStore.removeThumbnail(for: target.id)
            }
            let notice = L10n.Shell.Thumbnail.clearedNotice.formatted(
                in: locale,
                values: ["name": target.name]
            )
            onCompleted?(notice)
            dismiss()
        } catch {
            errorMessage = localizedThumbnailError(error)
        }
    }

    private func patchTargetThumbnail(assetId: UUID?) async throws -> Bool {
        switch target {
        case .folder(let folder):
            return try await commerceInventoryStore.updateInventoryFolderThumbnail(
                folderId: folder.id,
                thumbnailId: assetId
            )
        case .item(let item):
            return try await commerceInventoryStore.updateInventoryItemThumbnail(
                itemId: item.id,
                thumbnailId: assetId
            )
        }
    }

    #if canImport(UIKit)
        private func captureViewportAndPrepare() async {
            guard let capture = onCaptureViewportThumbnail ?? commerceInventoryStore.onCaptureViewportThumbnail else {
                errorMessage = L10n.Shell.Thumbnail.captureFailedNotice.localized(in: locale)
                return
            }
            busyMessage = L10n.Shell.Thumbnail.quotingFeeStatus.localized(in: locale)
            guard let image = await capture() else {
                busyMessage = nil
                errorMessage = L10n.Shell.Thumbnail.captureFailedNotice.localized(in: locale)
                return
            }
            await prepareImageForUploadOrLocalSave(image)
        }

        private func handlePickedPhotoData(_ data: Data) async {
            guard let image = UIImage(data: data) else {
                busyMessage = nil
                errorMessage = L10n.Shell.Thumbnail.encodeFailedNotice.localized(in: locale)
                return
            }
            await prepareImageForUploadOrLocalSave(image)
        }

        private func prepareImageForUploadOrLocalSave(_ image: UIImage) async {
            if !isAisSupported {
                busyMessage = nil
                if isOutfitFolder,
                   commerceInventoryStore.outfitLookbookStore.saveThumbnail(image: image, for: target.id) {
                    let notice = L10n.Shell.Thumbnail.updatedLocalNotice.formatted(
                        in: locale,
                        values: ["name": target.name]
                    )
                    onCompleted?(notice)
                    dismiss()
                } else {
                    errorMessage = L10n.Shell.Thumbnail.aisUnavailableNotice.localized(in: locale)
                }
                return
            }

            guard commerceInventoryStore.hasUploadCapability else {
                busyMessage = nil
                errorMessage = L10n.Shell.Thumbnail.uploadCapabilityUnavailable.localized(in: locale)
                return
            }

            busyMessage = L10n.Shell.Thumbnail.quotingFeeStatus.localized(in: locale)
            do {
                let encoded = try SnapshotImageRenderer.encodeJ2kCodestream(
                    source: image,
                    resolution: .square1080,
                    framingMode: .crop
                )
                let quote = try await commerceInventoryStore.requestThumbnailUploadQuote(
                    targetName: target.name,
                    labels: .localized(in: locale)
                )
                busyMessage = nil
                pendingUpload = PendingThumbnailUpload(
                    sourceImage: image,
                    j2cBytes: encoded.bytes,
                    quote: quote
                )
            } catch is SnapshotUploadError {
                busyMessage = nil
                errorMessage = L10n.Shell.Thumbnail.encodeFailedNotice.localized(in: locale)
            } catch {
                busyMessage = nil
                errorMessage = localizedThumbnailError(error)
            }
        }

        private func executeConfirmedUpload(_ upload: PendingThumbnailUpload) async {
            busyMessage = L10n.Shell.Thumbnail.uploadingStatus.localized(in: locale)
            defer { busyMessage = nil }
            do {
                let confirmed = try await commerceInventoryStore.completeThumbnailUpload(
                    quote: upload.quote,
                    j2cBytes: upload.j2cBytes
                )
                busyMessage = L10n.Shell.Thumbnail.savingStatus.localized(in: locale)
                let persisted = try await patchTargetThumbnail(assetId: confirmed.assetId)
                if persisted {
                    if isOutfitFolder {
                        _ = commerceInventoryStore.outfitLookbookStore.saveSyncedThumbnail(
                            image: upload.sourceImage,
                            assetId: confirmed.assetId,
                            for: target.id
                        )
                    }
                    let notice = L10n.Shell.Thumbnail.updatedNotice.formatted(
                        in: locale,
                        values: ["name": target.name]
                    )
                    onCompleted?(notice)
                    dismiss()
                } else {
                    errorMessage = L10n.Shell.Thumbnail.aisUnavailableNotice.localized(in: locale)
                }
            } catch {
                errorMessage = localizedThumbnailError(error)
            }
        }

        private func uploadConfirmButtonLabel(cost: Int) -> String {
            if cost <= 0 {
                return L10n.Shell.Thumbnail.confirmUploadFreeAction.localized(in: locale)
            }
            return L10n.Shell.Thumbnail.confirmUploadAction.formatted(
                in: locale,
                values: ["cost": "\(cost)"]
            )
        }

        private func uploadConfirmMessage(cost: Int) -> String {
            if cost <= 0 {
                return L10n.Shell.Thumbnail.confirmUploadFreeMessage.localized(in: locale)
            }
            return L10n.Shell.Thumbnail.confirmUploadMessage.formatted(
                in: locale,
                values: ["cost": "\(cost)"]
            )
        }
    #endif

    private func localizedThumbnailError(_ error: Error) -> String {
        if let thumbError = error as? InventoryThumbnailError,
           case .ineligible(let reason) = thumbError {
            return reason.l10nKey.localized(in: locale)
        }
        return L10n.Shell.Thumbnail.updateFailedNotice.formatted(
            in: locale,
            values: ["error": error.localizedDescription]
        )
    }
}

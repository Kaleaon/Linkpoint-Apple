// Linkpoint for iOS — Local Asset Upload Studio (mirror cycle 120, multi-file queue & BVH encoder).
//
// The SwiftUI mirror of Android trunk commit 6bb511b5
// (`MeshUploadDialog.kt` — `AssetUploadScreen` — + `AssetUploadPreviewCards.kt`),
// extended with Firestorm-style multi-file bulk upload queueing and native
// `.bvh` -> `.anim` v1.0 animation upload configuration.
// iOS parameters, translated — never copied from Android:
//  - File picking: PHPickerViewController for images (`selectionLimit = 0`,
//    zero-permission) and UIDocumentPickerViewController (`allowsMultipleSelection = true`)
//    otherwise; macOS uses `.fileImporter(..., allowsMultipleSelection: true)`.
//    `.glb` save uses UIDocumentPickerViewController in export mode ("model/gltf-binary").
//  - Layout: wide (≥820 pt) two-pane (1.15 / 0.85), else stacked; panel
//    max width 1160 / 720 pt. Safe areas + notch respected via the
//    sheet's standard presentation; no hard-coded insets.
//  - The Upload button is enabled only when at least one uncompleted queued item
//    is ready, no uncompleted item has a blocking validation error, no upload or
//    file inspection is in flight, and the region advertises `NewFileAgentInventory`.
//    Tapping Upload validates all queued files locally, requests Step 1 quotes
//    sequentially, sums the quoted prices, and presents one combined fee
//    confirmation alert whenever total cost > 0 or differs from the estimate
//    before executing Step 2 commits sequentially.
//
// Test tags mirror the trunk's (vectors.py R37): `upload_kind_<name>`,
// `upload_pick_photo_btn`, `upload_pick_file_btn`, `upload_parse_error`,
// `upload_grid_capability_pill`, `upload_folder_current/default`,
// `upload_name_input`, `upload_desc_input`,
// `upload_perm_modify/copy/transfer`, `upload_status_notice`,
// `upload_error_text`, `upload_submit_btn`, `asset_upload_screen`,
// `upload_copy_uuid_<uuid>`.

#if canImport(UIKit)
    import PhotosUI
#endif
import SwiftUI
import UniformTypeIdentifiers

struct AssetUploadView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.locale) private var locale

    let initialFolderId: UUID?

    @State private var kind: UploadAssetKind = .mesh
    @State private var queue: [UploadQueueItem] = []
    @State private var selectedQueueItemId: UUID?
    @State private var imagePreviews: [UUID: PlatformImage] = [:]
    @State private var animationOptions = BvhAnimationOptions()
    @State private var nameText: String = ""
    @State private var descriptionText: String = "Uploaded from Linkpoint"
    @State private var permModify: Bool = true
    @State private var permCopy: Bool = true
    @State private var permTransfer: Bool = true
    @State private var useCurrentFolder: Bool = true
    @State private var uploading: Bool = false
    @State private var completedBatchCount: Int = 0
    @State private var totalBatchCount: Int = 0
    @State private var statusNotice: String?
    @State private var errorText: String?
    @State private var receipts: [UploadedAssetReceipt] = []
    @State private var convertToYUp: Bool = true
    @State private var applyUnitScale: Bool = true
    @State private var showPhotoPicker: Bool = false
    @State private var showDocumentPicker: Bool = false
    @State private var showGlbSaver: Bool = false
    @State private var isLoadingFile: Bool = false
    @State private var loadTask: Task<Void, Never>?
    @State private var uploadTask: Task<Void, Never>?
    @State private var isPreparingGlbExport: Bool = false
    @State private var preparedGlbExportURL: URL?
    @State private var glbExportTask: Task<Void, Never>?
    @State private var showGltfJson: Bool = false
    @State private var serverUploadFee: Int?
    @State private var pendingBatchConfirmation: PendingBatchUploadConfirmation?

    private struct QuotedUploadEntry {
        let itemId: UUID
        let quote: NewFileAgentInventoryQuote
        let payload: Data
        let displayName: String
        let fileName: String
        let kind: UploadAssetKind
        let convertedFromCollada: Bool
    }

    private struct PendingBatchUploadConfirmation {
        let entries: [QuotedUploadEntry]
        let totalQuotedPrice: Int
        let totalExpectedPrice: Int
    }

    init(initialFolderId: UUID? = nil) {
        self.initialFolderId = initialFolderId
    }

    // MARK: - Selected Queue Item Accessors

    private var selectedQueueIndex: Int? {
        if let selectedQueueItemId,
           let idx = queue.firstIndex(where: { $0.id == selectedQueueItemId }) {
            return idx
        }
        return queue.indices.first
    }

    private var selectedItem: UploadQueueItem? {
        guard let idx = selectedQueueIndex else { return nil }
        return queue[idx]
    }

    private var activeKind: UploadAssetKind {
        selectedItem?.kind ?? kind
    }

    private var activeInspection: AssetInspection? {
        selectedItem?.inspection
    }

    private var activeMeshStage: MeshConversionStage {
        selectedItem?.meshStage ?? .noFile
    }

    private var activeParseError: String? {
        selectedItem?.parseError
    }

    private var activeUnsupportedFormatMessage: String? {
        selectedItem?.unsupportedFormatMessage
    }

    private var currentMeshInspection: AssetInspection.Mesh? {
        if case let .mesh(mesh) = activeInspection {
            return mesh
        }
        return nil
    }

    private var activeImagePreview: PlatformImage? {
        guard let id = selectedItem?.id else { return nil }
        return imagePreviews[id]
    }

    private var pendingQueueItems: [UploadQueueItem] {
        queue.filter { !$0.status.isCompleted }
    }

    private var hasAnyInvalidPendingItem: Bool {
        pendingQueueItems.contains { item in
            item.status.isBlockingValidationError || !item.isReadyForUpload
        }
    }

    private var hasAnyInspectingItem: Bool {
        queue.contains { $0.status == .inspecting }
    }

    private var hasRetryableItems: Bool {
        queue.contains { item in
            switch item.status {
            case .failed, .cancelled:
                return true
            default:
                return false
            }
        }
    }

    private var resolvedCurrentFolderId: UUID? {
        AssetUploadLogic.resolveUploadFolderId(
            useCurrentFolder: useCurrentFolder,
            initialFolderId: initialFolderId,
            currentInventoryFolderId: commerceInventoryStore.currentInventoryFolderId,
            rootFolderId: commerceInventoryStore.inventorySnapshot.rootId
        )
    }

    private var resolvedCurrentFolderName: String? {
        guard let folderId = resolvedCurrentFolderId else { return nil }
        return commerceInventoryStore.inventorySnapshot.folders[folderId]?.name
    }

    private var queueReadyForUpload: Bool {
        let pending = pendingQueueItems
        guard !pending.isEmpty else { return false }
        return !hasAnyInvalidPendingItem && !hasAnyInspectingItem
    }

    private var estimatedBatchCostLinden: Int {
        let pending = pendingQueueItems
        if pending.isEmpty {
            return kind.expectedUploadCostLinden
        }
        return pending.reduce(0) { $0 + $1.kind.expectedUploadCostLinden }
    }

    private var costLabel: String {
        let fee = serverUploadFee ?? estimatedBatchCostLinden
        return fee > 0 ? "L$\(fee)" : "Free"
    }

    private var showAnimationOptionsPanel: Bool {
        activeKind == .animation && selectedItem != nil
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 820
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    capabilityPill
                    kindChips
                    kindHint
                    pickButtons
                    if !queue.isEmpty {
                        UploadQueueCard(
                            items: queue,
                            selectedItemId: selectedItem?.id,
                            isUploading: uploading,
                            onSelect: { id in selectQueueItem(id) },
                            onRemove: { id in removeQueueItem(id) },
                            onClear: { clearQueue() }
                        )
                    }
                    if let parseError = activeParseError {
                        AccessibleStatusBanner(parseError, role: .error, font: .body)
                            .accessibilityIdentifier("upload_parse_error")
                    }
                    if let unsupportedFormatMessage = activeUnsupportedFormatMessage {
                        AccessibleStatusBanner(unsupportedFormatMessage, role: .error, font: .body)
                            .accessibilityIdentifier("upload_format_error")
                    }
                    if wide {
                        HStack(alignment: .top, spacing: 16) {
                            leftPane
                                .frame(maxWidth: .infinity)
                            rightPane
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        leftPane
                        rightPane
                    }
                    if let inspection = activeInspection {
                        NonMeshAssetInspectionCard(inspection: inspection, imagePreview: activeImagePreview)
                    }
                    UploadReceiptsCard(receipts: receipts)
                    uploadRow
                    if let statusNotice {
                        AccessibleStatusBanner(statusNotice, role: .status, font: .body)
                            .accessibilityIdentifier("upload_status_notice")
                    }
                    if let errorText {
                        ActionErrorBanner(
                            message: errorText,
                            onDismiss: { self.errorText = nil },
                            messageAccessibilityIdentifier: "upload_error_text"
                        )
                    }
                }
                .padding(16)
                .frame(maxWidth: wide ? 1160 : 720)
                .frame(maxWidth: .infinity)
            }
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Typed.Sheet.localAssetUploadStudio,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction
        )
        .accessibilityIdentifier("asset_upload_screen")
        .sheet(isPresented: $showPhotoPicker) {
            PhotoPickerView(
                onBeginLoading: {
                    beginPickedFileLoad()
                },
                onPick: { files in
                    guard isLoadingFile else { return }
                    errorText = nil
                    enqueuePickedFiles(files)
                },
                onError: { message in
                    isLoadingFile = false
                    errorText = message
                }
            )
        }
        .sheet(isPresented: $showDocumentPicker) {
            DocumentPickerView(
                onBeginLoading: {
                    beginPickedFileLoad()
                },
                onPick: { files in
                    guard isLoadingFile else { return }
                    errorText = nil
                    enqueuePickedFiles(files)
                },
                onError: { message in
                    isLoadingFile = false
                    errorText = message
                }
            )
        }
        .sheet(
            isPresented: $showGlbSaver,
            onDismiss: {
                cleanupPreparedGlbExport()
            },
            content: {
                #if canImport(UIKit)
                    if let fileURL = preparedGlbExportURL {
                        GlbSaverView(fileURL: fileURL)
                    }
                #else
                    if case let .mesh(mesh) = activeInspection, let glb = mesh.glbBytes {
                        GlbSaverView(
                            data: glb,
                            fileName: "\(mesh.conversionResult?.modelName ?? "model").glb",
                            onError: { message in
                                showGlbSaver = false
                                errorText = message
                            }
                        )
                    }
                #endif
            }
        )
        .alert(
            pendingBatchConfirmation.map { pending in
                let countSuffix = pending.entries.count > 1 ? " (\(pending.entries.count) files)" : ""
                return pending.totalQuotedPrice > 0
                    ? "Confirm Asset Upload\(countSuffix) (L$\(pending.totalQuotedPrice))"
                    : "Confirm Asset Upload\(countSuffix)"
            } ?? "Confirm Asset Upload",
            isPresented: Binding(
                get: { pendingBatchConfirmation != nil },
                set: { isPresented in
                    if !isPresented {
                        pendingBatchConfirmation = nil
                    }
                }
            ),
            presenting: pendingBatchConfirmation
        ) { pending in
            Button(
                pending.totalQuotedPrice > 0
                    ? "Upload for L$\(pending.totalQuotedPrice)"
                    : "Confirm Upload"
            ) {
                startConfirmedBatchUpload(pending)
            }
            Button(L10n.Common.cancel.localized(in: locale), role: .cancel) {
                pendingBatchConfirmation = nil
                resetQuotedStatusesToReady()
                statusNotice = "Upload cancelled — no L$ charged."
            }
        } message: { pending in
            if pending.entries.count == 1, let single = pending.entries.first {
                Text(
                    AssetUploadLogic.feeConfirmationMessage(
                        assetName: single.displayName,
                        quotedPrice: single.quote.uploadPrice,
                        expectedPrice: single.kind.expectedUploadCostLinden
                    )
                )
            } else {
                Text(
                    AssetUploadLogic.aggregateFeeConfirmationMessage(
                        itemCount: pending.entries.count,
                        totalQuotedPrice: pending.totalQuotedPrice,
                        totalExpectedPrice: pending.totalExpectedPrice
                    )
                )
            }
        }
        .onChange(of: nameText) { _, newValue in
            pendingBatchConfirmation = nil
            if let idx = selectedQueueIndex {
                queue[idx].displayName = String(newValue.prefix(63))
            }
        }
        .onChange(of: descriptionText) { _, _ in pendingBatchConfirmation = nil }
        .onChange(of: permModify) { _, _ in pendingBatchConfirmation = nil }
        .onChange(of: permCopy) { _, _ in pendingBatchConfirmation = nil }
        .onChange(of: permTransfer) { _, _ in pendingBatchConfirmation = nil }
        .onChange(of: useCurrentFolder) { _, _ in pendingBatchConfirmation = nil }
        .onChange(of: animationOptions) { _, _ in pendingBatchConfirmation = nil }
        .onDisappear {
            loadTask?.cancel()
            loadTask = nil
            uploadTask?.cancel()
            uploadTask = nil
            isLoadingFile = false
            glbExportTask?.cancel()
            glbExportTask = nil
            isPreparingGlbExport = false
            cleanupPreparedGlbExport()
        }
    }

    // MARK: - Panes

    private var leftPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            if AssetUploadLogic.shouldShowMeshPipelineCard(kind: activeKind, meshStage: activeMeshStage) {
                ColladaToGltfPipelineCard(
                    mesh: currentMeshInspection,
                    stage: activeMeshStage,
                    convertToYUp: $convertToYUp,
                    applyUnitScale: $applyUnitScale,
                    showGltfJson: $showGltfJson,
                    isPreparingGlbExport: isPreparingGlbExport,
                    onConvert: { Task { await runConversion() } },
                    onSaveGlb: { startGlbExport() }
                )
            }
            if showAnimationOptionsPanel {
                AnimationUploadOptionsCard(options: $animationOptions)
            }
            nameAndDescription
            permissionsRow
            folderRow
        }
    }

    private var rightPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let item = selectedItem {
                LabeledContent(L10n.Shell.Upload.file.key, value: item.fileName)
                LabeledContent(L10n.Shell.Upload.kind.key, value: item.kind.shortLabel)
                LabeledContent(L10n.Shell.Common.size.key, value: AssetUploadLogic.formatByteSize(item.rawBytes.count))
            }
            if activeKind == .mesh, activeMeshStage == .colladaLoadedPendingConversion {
                Text(L10n.Shell.Upload.tapConvertDaeGltf2.key)
                    .linkpointFont(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var capabilityPill: some View {
        HStack(spacing: 6) {
            Image(systemName: commerceInventoryStore.hasUploadCapability ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(commerceInventoryStore.hasUploadCapability ? .green : .orange)
                .accessibilityHidden(true)
            Text(commerceInventoryStore.hasUploadCapability
                ? "Grid upload capability available"
                : "This region does not support asset uploads — uploads are disabled")
                .linkpointFont(.callout)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("upload_grid_capability_pill")
    }

    private var kindChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(UploadAssetKind.allCases) { k in
                    AccessibleFilterChip(
                        label: k.shortLabel,
                        isSelected: kind == k
                    ) {
                        kind = k
                        if queue.isEmpty {
                            resetForKindChange()
                        }
                    }
                    .accessibilityIdentifier("upload_kind_\(k.rawValue)")
                }
            }
        }
    }

    private var kindHint: some View {
        VStack(alignment: .leading, spacing: 2) {
            AccessibleSectionHeader(kind.title)
            Text(kind.extensionsLabel)
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
            Text(kind.hint)
                .linkpointFont(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var pickButtons: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                if kind == .image {
                    Button(L10n.Shell.Upload.pickPhotos.key) { showPhotoPicker = true }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .disabled(isLoadingFile || uploading)
                        .accessibilityIdentifier("upload_pick_photo_btn")
                }
                Button(L10n.Shell.Upload.pickFiles.key) { showDocumentPicker = true }
                    .buttonStyle(.bordered)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .disabled(isLoadingFile || uploading)
                    .accessibilityIdentifier("upload_pick_file_btn")
            }
            if isLoadingFile || hasAnyInspectingItem {
                AccessibleLoadingRow("Inspecting selected files…", font: .footnote)
                    .accessibilityIdentifier("upload_loading_file_indicator")
            }
        }
    }

    private var nameAndDescription: some View {
        VStack(alignment: .leading, spacing: 8) {
            AccessibleLabeledTextField(
                L10n.Shell.Common.name.key,
                text: $nameText,
                accessibilityIdentifier: "upload_name_input"
            )
            .textFieldStyle(.roundedBorder)
            AccessibleLabeledTextField(
                L10n.Shell.Upload.description.key,
                text: $descriptionText,
                accessibilityIdentifier: "upload_desc_input"
            )
            .textFieldStyle(.roundedBorder)
            Text(L10n.Shell.Upload.nameIsLimitedTo63.key)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var permissionsRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            AccessibleSectionHeader(L10n.Shell.Upload.nextOwnerPermissions.localized(in: locale))
            AccessibleSwitchRow(
                title: L10n.Shell.Upload.modify.localized(in: locale),
                isOn: $permModify,
                accessibilityIdentifier: "upload_perm_modify"
            )
            AccessibleSwitchRow(
                title: L10n.Shell.Common.copy.localized(in: locale),
                isOn: $permCopy,
                accessibilityIdentifier: "upload_perm_copy"
            )
            AccessibleSwitchRow(
                title: L10n.Shell.Upload.transfer.localized(in: locale),
                isOn: $permTransfer,
                accessibilityIdentifier: "upload_perm_transfer"
            )
        }
    }

    private var folderRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            AccessibleSectionHeader(L10n.Shell.Upload.destinationFolder.localized(in: locale))
            AccessibleSwitchRow(
                title: L10n.Shell.Upload.useCurrentFolder.localized(in: locale),
                isOn: $useCurrentFolder,
                accessibilityIdentifier: "upload_folder_current"
            )
            Text(
                useCurrentFolder
                    ? AssetUploadLogic.uploadFolderDescription(
                        useCurrentFolder: useCurrentFolder,
                        resolvedFolderId: resolvedCurrentFolderId,
                        resolvedFolderName: resolvedCurrentFolderName,
                        kind: activeKind
                    )
                    : AppLocalization.string(
                        "upload.default_folder_info",
                        locale: locale,
                        placeholders: [
                            "folder": activeKind.defaultFolderLabel,
                            "type": "\(activeKind.defaultFolderType)",
                        ]
                    )
            )
            .linkpointFont(.callout)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier(useCurrentFolder ? "upload_folder_resolved" : "upload_folder_default")
        }
    }

    private var uploadRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button(uploadButtonTitle) { Task { await runBatchQuote() } }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .disabled(
                        !queueReadyForUpload
                            || uploading
                            || isLoadingFile
                            || !commerceInventoryStore.hasUploadCapability
                    )
                    .accessibilityIdentifier("upload_submit_btn")

                if uploading {
                    Button(L10n.Shell.Upload.cancelRemaining.key, role: .destructive) {
                        cancelRemainingUploads()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityIdentifier("upload_cancel_remaining_btn")
                }
            }

            if uploading && totalBatchCount > 1 {
                AccessibleDeterminateProgressView(
                    label: L10n.Shell.Upload.queueTitle.localized(in: locale),
                    value: Double(completedBatchCount),
                    total: Double(totalBatchCount),
                    valueText: "\(completedBatchCount) of \(totalBatchCount)",
                    announce: true
                )
            } else if uploading {
                AccessibleLoadingRow("Uploading asset…", font: .footnote)
            }
        }
    }

    private var uploadButtonTitle: String {
        if hasRetryableItems && !uploading {
            return "\(L10n.Shell.Upload.retryRemaining.localized(in: locale)) (\(costLabel))"
        }
        let pendingCount = pendingQueueItems.count
        if pendingCount > 1 {
            return L10n.Shell.Ui.upload.formatted(in: locale, ["v1": "\(pendingCount) · \(costLabel)"])
        }
        return L10n.Shell.Ui.upload.formatted(in: locale, ["v1": "\(costLabel)"])
    }

    // MARK: - Queue management & pre-flight inspection

    private enum PreparedImageOutcome {
        case decoded(preview: PlatformImage?, inspection: AssetInspection.Image)
        case failed(String)
    }

    private func beginPickedFileLoad() {
        isLoadingFile = true
        errorText = nil
    }

    private func resetForKindChange() {
        loadTask?.cancel()
        loadTask = nil
        isLoadingFile = false
        glbExportTask?.cancel()
        glbExportTask = nil
        isPreparingGlbExport = false
        cleanupPreparedGlbExport()
        queue = []
        selectedQueueItemId = nil
        imagePreviews = [:]
        errorText = nil
        statusNotice = nil
        showGltfJson = false
        serverUploadFee = nil
        nameText = ""
        pendingBatchConfirmation = nil
    }

    private func selectQueueItem(_ id: UUID) {
        selectedQueueItemId = id
        showGltfJson = false
        if let item = queue.first(where: { $0.id == id }) {
            nameText = item.displayName
            kind = item.kind
        }
    }

    private func removeQueueItem(_ id: UUID) {
        guard !uploading else { return }
        queue.removeAll { $0.id == id }
        imagePreviews.removeValue(forKey: id)
        pendingBatchConfirmation = nil
        serverUploadFee = nil
        if selectedQueueItemId == id {
            selectedQueueItemId = queue.first?.id
            nameText = queue.first?.displayName ?? ""
        }
    }

    private func clearQueue() {
        guard !uploading else { return }
        resetForKindChange()
    }

    private func enqueuePickedFiles(_ files: [(Data, String)]) {
        guard !files.isEmpty else {
            isLoadingFile = false
            return
        }
        pendingBatchConfirmation = nil
        serverUploadFee = nil
        errorText = nil
        statusNotice = nil

        var newlyAddedIds: [UUID] = []
        let fallbackKind = kind

        for (data, fileName) in files {
            let detected = AssetUploadLogic.detectKind(fileName: fileName, bytes: data, fallback: fallbackKind)
            let initialState = AssetUploadLogic.initialLoadState(for: detected, fileName: fileName, bytes: data)
            var item = UploadQueueItem(
                fileName: fileName,
                rawBytes: data,
                kind: detected,
                inspection: initialState.inspection,
                meshStage: initialState.meshStage,
                status: .inspecting
            )

            switch detected {
            case .mesh:
                if item.meshStage == .colladaLoadedPendingConversion {
                    item.status = .invalid("Convert .dae to glTF 2.0 before uploading.")
                }
            case .image:
                item.status = .inspecting
            case .animation:
                let animInfo = AssetUploadLogic.inspectAnimation(bytes: data, fileName: fileName)
                item.inspection = .animation(animInfo)
                if let blocking = item.blockingValidationMessage {
                    item.status = .invalid(blocking)
                } else {
                    item.status = .ready
                }
            case .sound:
                let soundInfo = AssetUploadLogic.inspectSound(bytes: data, fileName: fileName)
                item.inspection = .sound(soundInfo)
                if let blocking = item.blockingValidationMessage {
                    item.status = .invalid(blocking)
                } else {
                    item.status = .ready
                }
            case .material:
                do {
                    item.inspection = .material(try AssetUploadLogic.inspectMaterial(bytes: data))
                    item.status = item.isReadyForUpload ? .ready : .invalid("Invalid material JSON.")
                } catch {
                    item.parseError = error.localizedDescription
                    item.status = .invalid(error.localizedDescription)
                }
            case .text:
                item.inspection = .text(AssetUploadLogic.inspectText(bytes: data, fileName: fileName))
                item.status = item.isReadyForUpload ? .ready : .invalid("Empty text file.")
            }

            queue.append(item)
            newlyAddedIds.append(item.id)
        }

        if let firstAddedId = newlyAddedIds.first {
            selectQueueItem(firstAddedId)
        }

        let itemsToInspectAsync = queue.filter { newlyAddedIds.contains($0.id) && $0.status == .inspecting }
        if itemsToInspectAsync.isEmpty {
            isLoadingFile = false
            return
        }

        loadTask?.cancel()
        loadTask = Task {
            for item in itemsToInspectAsync {
                if Task.isCancelled { break }
                switch item.kind {
                case .image:
                    await inspectQueuedImage(itemId: item.id, data: item.rawBytes, fileName: item.fileName)
                case .mesh:
                    await inspectQueuedDirectMesh(itemId: item.id, data: item.rawBytes, fileName: item.fileName)
                case .animation, .sound, .material, .text:
                    break
                }
            }
            await MainActor.run {
                isLoadingFile = false
                loadTask = nil
            }
        }
    }

    private func inspectQueuedImage(itemId: UUID, data: Data, fileName: String) async {
        let outcome: PreparedImageOutcome = await Task.detached(priority: .userInitiated) {
            if let platformImage = PlatformImage(data: data) {
                let preview = Self.downsampled(platformImage, maxDimension: 512)
                let dims = SnapshotImageRenderer.pixelDimensions(of: platformImage)
                let imageInspection = AssetUploadLogic.inspectImage(
                    bytes: data,
                    fileName: fileName,
                    widthPx: dims.width,
                    heightPx: dims.height
                )
                return .decoded(preview: preview, inspection: imageInspection)
            }
            if let codestream = SnapshotCaptureLogic.extractJ2kCodestream(fromJp2: data) {
                let dims = AssetUploadLogic.parseJ2kCodestreamDimensions(codestream)
                let imageInspection = AssetUploadLogic.inspectImage(
                    bytes: data,
                    fileName: fileName,
                    widthPx: dims?.width ?? 0,
                    heightPx: dims?.height ?? 0
                )
                return .decoded(preview: nil, inspection: imageInspection)
            }
            return .failed("Could not decode this image.")
        }.value

        await MainActor.run {
            guard !Task.isCancelled,
                  let idx = queue.firstIndex(where: { $0.id == itemId }) else { return }
            switch outcome {
            case let .decoded(preview, imageInspection):
                if let preview {
                    imagePreviews[itemId] = preview
                }
                queue[idx].inspection = .image(imageInspection)
                queue[idx].parseError = nil
                queue[idx].status = queue[idx].isReadyForUpload ? .ready : .invalid("Image payload is not ready.")
            case let .failed(message):
                queue[idx].parseError = message
                queue[idx].status = .invalid(message)
            }
        }
    }

    private func inspectQueuedDirectMesh(itemId: UUID, data: Data, fileName: String) async {
        do {
            let prepared = try await Task.detached(priority: .userInitiated) {
                try AssetUploadLogic.prepareDirectGltfMesh(bytes: data, fileName: fileName)
            }.value
            await MainActor.run {
                guard !Task.isCancelled,
                      let idx = queue.firstIndex(where: { $0.id == itemId }) else { return }
                queue[idx].inspection = .mesh(prepared)
                queue[idx].meshStage = .directGltfReady
                queue[idx].parseError = nil
                queue[idx].status = queue[idx].isReadyForUpload ? .ready : .invalid("Mesh payload is empty.")
            }
        } catch {
            await MainActor.run {
                guard !Task.isCancelled,
                      let idx = queue.firstIndex(where: { $0.id == itemId }) else { return }
                queue[idx].parseError = error.localizedDescription
                queue[idx].status = .invalid(error.localizedDescription)
            }
        }
    }

    private func startGlbExport() {
        #if canImport(UIKit)
            guard !isPreparingGlbExport else { return }
            guard case let .mesh(mesh) = activeInspection, let glb = mesh.glbBytes else { return }
            let exportFileName = "\(mesh.conversionResult?.modelName ?? "model").glb"
            glbExportTask?.cancel()
            isPreparingGlbExport = true
            errorText = nil
            cleanupPreparedGlbExport()
            glbExportTask = Task {
                do {
                    let fileURL = try await Task.detached(priority: .userInitiated) {
                        try AssetGlbExporter.writeTemporaryExport(data: glb, fileName: exportFileName)
                    }.value
                    await MainActor.run {
                        if Task.isCancelled {
                            AssetGlbExporter.cleanupTemporaryExport(at: fileURL)
                            return
                        }
                        preparedGlbExportURL = fileURL
                        isPreparingGlbExport = false
                        glbExportTask = nil
                        showGlbSaver = true
                    }
                } catch {
                    await MainActor.run {
                        guard !Task.isCancelled else { return }
                        isPreparingGlbExport = false
                        glbExportTask = nil
                        errorText = L10n.Shell.Typed.Status.uploadPrepareExportFailed.formatted(
                            in: locale,
                            ["file": exportFileName, "error": error.localizedDescription]
                        )
                    }
                }
            }
        #else
            errorText = nil
            showGlbSaver = true
        #endif
    }

    private func cleanupPreparedGlbExport() {
        guard let url = preparedGlbExportURL else { return }
        preparedGlbExportURL = nil
        AssetGlbExporter.cleanupTemporaryExport(at: url)
    }

    private func runConversion() async {
        guard let idx = selectedQueueIndex else { return }
        let itemId = queue[idx].id
        let data = queue[idx].rawBytes
        let name = queue[idx].fileName

        await MainActor.run {
            queue[idx].meshStage = .convertingColladaToGltf
            queue[idx].parseError = nil
            queue[idx].status = .inspecting
            statusNotice = nil
        }
        let options = ColladaToGltfOptions(convertToYUp: convertToYUp, applyUnitScale: applyUnitScale)
        let gltfCache = renderingSettingsStore.backgroundCacheEngine?.gltfAssets
        do {
            let prepared = try await Task.detached {
                try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
                    daeBytes: data, fileName: name, options: options,
                    gltfCache: gltfCache
                )
            }.value
            await MainActor.run {
                guard let currentIdx = queue.firstIndex(where: { $0.id == itemId }) else { return }
                queue[currentIdx].inspection = .mesh(prepared)
                queue[currentIdx].meshStage = .gltfReady
                queue[currentIdx].convertedFromCollada = true
                queue[currentIdx].status = .ready
                statusNotice = "Converted to glTF 2.0 — ready for grid upload."
            }
        } catch {
            await MainActor.run {
                guard let currentIdx = queue.firstIndex(where: { $0.id == itemId }) else { return }
                queue[currentIdx].meshStage = .conversionFailed
                queue[currentIdx].parseError = error.localizedDescription
                queue[currentIdx].status = .invalid(error.localizedDescription)
            }
        }
    }

    // MARK: - Sequential Batch Quote & Confirmed Upload

    private func runBatchQuote() async {
        let targets = pendingQueueItems
        guard !targets.isEmpty, queueReadyForUpload else { return }

        uploading = true
        errorText = nil
        statusNotice = nil
        pendingBatchConfirmation = nil
        serverUploadFee = nil
        completedBatchCount = 0
        totalBatchCount = targets.count

        let nextOwnerMask = AssetUploadLogic.nextOwnerPermissionsMask(
            modify: permModify, copy: permCopy, transfer: permTransfer
        )
        let targetFolderId = resolvedCurrentFolderId
        let clampedDescription = String(descriptionText.prefix(127))
        let currentAnimOptions = animationOptions

        // Phase 1: Validate and prepare all payloads locally off the main actor
        // before making ANY NewFileAgentInventory Step 1 network call.
        var preparedById: [UUID: Data] = [:]
        do {
            for item in targets {
                let prepared = try await prepareUploadPayload(
                    for: item,
                    animationOptions: currentAnimOptions
                )
                preparedById[item.id] = prepared
            }
        } catch {
            uploading = false
            errorText = error.localizedDescription
            return
        }

        // Phase 2: Request Step 1 quotes sequentially and sum quoted prices.
        var quotedEntries: [QuotedUploadEntry] = []
        do {
            for item in targets {
                guard let payload = preparedById[item.id] else { continue }
                if let idx = queue.firstIndex(where: { $0.id == item.id }) {
                    queue[idx].status = .quoting
                }
                let effectiveName = String(
                    (item.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? item.fileName
                        : item.displayName).prefix(63)
                )
                let quote = try await commerceInventoryStore.requestAssetUploadQuote(
                    kind: item.kind,
                    name: effectiveName,
                    description: clampedDescription,
                    nextOwnerMask: nextOwnerMask,
                    targetFolderId: targetFolderId,
                    inspection: item.inspection,
                    fileName: item.fileName,
                    rawBytes: item.rawBytes
                )
                if let idx = queue.firstIndex(where: { $0.id == item.id }) {
                    queue[idx].quote = quote
                    queue[idx].status = .quoted(quote.uploadPrice)
                }
                let convertedFromCollada = item.kind == .mesh && (
                    item.inspection.flatMap {
                        if case let .mesh(m) = $0 { return m.isColladaSource }
                        return nil
                    } ?? false
                )
                quotedEntries.append(
                    QuotedUploadEntry(
                        itemId: item.id,
                        quote: quote,
                        payload: payload,
                        displayName: effectiveName,
                        fileName: item.fileName,
                        kind: item.kind,
                        convertedFromCollada: convertedFromCollada
                    )
                )
            }

            let totalQuoted = quotedEntries.reduce(0) { $0 + $1.quote.uploadPrice }
            let totalExpected = quotedEntries.reduce(0) { $0 + $1.kind.expectedUploadCostLinden }
            serverUploadFee = totalQuoted

            let pending = PendingBatchUploadConfirmation(
                entries: quotedEntries,
                totalQuotedPrice: totalQuoted,
                totalExpectedPrice: totalExpected
            )
            if AssetUploadLogic.requiresBatchFeeConfirmation(
                totalQuotedPrice: totalQuoted,
                totalExpectedPrice: totalExpected
            ) {
                uploading = false
                pendingBatchConfirmation = pending
                let itemSummary = quotedEntries.count == 1 ? "1 asset" : "\(quotedEntries.count) assets"
                statusNotice = "Server quoted L$\(totalQuoted) for \(itemSummary) — confirm to complete upload."
            } else {
                uploading = false
                startConfirmedBatchUpload(pending)
            }
        } catch {
            uploading = false
            resetQuotedStatusesToReady()
            errorText = error.localizedDescription
        }
    }

    private func startConfirmedBatchUpload(_ pending: PendingBatchUploadConfirmation) {
        pendingBatchConfirmation = nil
        uploadTask?.cancel()
        uploadTask = Task {
            await commitConfirmedBatch(pending)
        }
    }

    private func cancelRemainingUploads() {
        uploadTask?.cancel()
    }

    private func resetQuotedStatusesToReady() {
        for idx in queue.indices {
            if case .quoted = queue[idx].status {
                queue[idx].status = .ready
            } else if queue[idx].status == .quoting {
                queue[idx].status = .ready
            }
        }
    }

    private func commitConfirmedBatch(_ pending: PendingBatchUploadConfirmation) async {
        uploading = true
        errorText = nil
        statusNotice = nil
        completedBatchCount = 0
        totalBatchCount = pending.entries.count
        defer {
            uploading = false
            uploadTask = nil
        }

        var succeededCount = 0
        var failedCount = 0
        var cancelledCount = 0

        for entry in pending.entries {
            if Task.isCancelled {
                if let idx = queue.firstIndex(where: { $0.id == entry.itemId }) {
                    queue[idx].status = .cancelled
                }
                cancelledCount += 1
                continue
            }

            if let idx = queue.firstIndex(where: { $0.id == entry.itemId }) {
                queue[idx].status = .uploading
            }

            do {
                let completion = try await commerceInventoryStore.confirmAssetUpload(
                    quote: entry.quote,
                    payload: entry.payload
                )
                let receipt = UploadedAssetReceipt(
                    kind: entry.kind,
                    name: entry.fileName,
                    assetId: completion.assetId,
                    convertedFromCollada: entry.convertedFromCollada
                )
                receipts.insert(receipt, at: 0)
                receipts = Array(receipts.prefix(50))

                if let idx = queue.firstIndex(where: { $0.id == entry.itemId }) {
                    queue[idx].receiptAssetId = completion.assetId
                    queue[idx].status = .completed(completion.assetId)
                }
                succeededCount += 1
                completedBatchCount = succeededCount
                if pending.entries.count == 1 {
                    statusNotice = "Uploaded \(entry.fileName) — \(completion.assetId.uuidString)"
                } else {
                    statusNotice = "Uploaded \(succeededCount) of \(pending.entries.count) assets…"
                }
            } catch {
                if let idx = queue.firstIndex(where: { $0.id == entry.itemId }) {
                    queue[idx].status = .failed(error.localizedDescription)
                }
                failedCount += 1
                errorText = "Failed to upload \(entry.fileName): \(error.localizedDescription)"
            }
        }

        if pending.entries.count > 1 || failedCount > 0 || cancelledCount > 0 {
            var parts: [String] = []
            if succeededCount > 0 { parts.append("\(succeededCount) uploaded") }
            if failedCount > 0 { parts.append("\(failedCount) failed") }
            if cancelledCount > 0 { parts.append("\(cancelledCount) cancelled") }
            statusNotice = parts.joined(separator: " · ")
        }
    }

    private func prepareUploadPayload(
        for item: UploadQueueItem,
        animationOptions: BvhAnimationOptions
    ) async throws -> Data {
        switch item.kind {
        case .mesh:
            if case let .mesh(mesh) = item.inspection {
                return mesh.llMeshBytes
            }
            return item.rawBytes
        case .image:
            let rawBytes = item.rawBytes
            if let existingCodestream = SnapshotCaptureLogic.extractJ2kCodestream(fromJp2: rawBytes) {
                return existingCodestream
            }
            guard let uiImage = PlatformImage(data: rawBytes) else {
                throw AssetUploadBridgeError.invalidImagePayload
            }
            return try await Task.detached(priority: .userInitiated) {
                do {
                    return try SnapshotImageRenderer.encodeJ2kCodestream(
                        source: uiImage,
                        resolution: .screen,
                        framingMode: .fit
                    ).bytes
                } catch {
                    throw AssetUploadBridgeError.invalidImagePayload
                }
            }.value
        case .sound:
            let rawBytes = item.rawBytes
            return try await Task.detached(priority: .userInitiated) {
                try AssetUploadLogic.prepareSoundPayload(bytes: rawBytes)
            }.value
        case .animation:
            let rawBytes = item.rawBytes
            let fileName = item.fileName
            return try await Task.detached(priority: .userInitiated) {
                try AssetUploadLogic.prepareAnimationPayload(
                    bytes: rawBytes,
                    fileName: fileName,
                    options: animationOptions
                )
            }.value
        case .material:
            return item.rawBytes
        case .text:
            if case let .text(textInfo) = item.inspection, textInfo.isLslScript {
                return item.rawBytes
            }
            let rawBytes = item.rawBytes
            return await Task.detached(priority: .userInitiated) {
                let plainText = String(decoding: rawBytes, as: UTF8.self)
                return NotecardEncoder.encodeLindenTextV2(plainText)
            }.value
        }
    }

    nonisolated static func downsampled(_ image: PlatformImage, maxDimension: CGFloat) -> PlatformImage? {
        #if canImport(UIKit)
            guard maxDimension > 0, image.size.width > 0, image.size.height > 0 else { return image }
            let scale = min(1, maxDimension / max(image.size.width, image.size.height))
            guard scale < 1 else { return image }
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat()
            format.scale = image.scale
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
        #else
            // macOS preview is frame-capped by the card; no renderer pass.
            _ = maxDimension
            return image
        #endif
    }
}

// MARK: - Upload Queue Card

struct UploadQueueCard: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    let items: [UploadQueueItem]
    let selectedItemId: UUID?
    let isUploading: Bool
    let onSelect: (UUID) -> Void
    let onRemove: (UUID) -> Void
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                AccessibleSectionHeader(
                    "\(L10n.Shell.Upload.queueTitle.localized(in: locale)) (\(items.count))"
                )
                Spacer()
                Button(L10n.Shell.Upload.clearQueue.key, role: .destructive, action: onClear)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isUploading)
                    .accessibilityIdentifier("upload_clear_queue_btn")
            }

            ForEach(items) { item in
                let isSelected = item.id == selectedItemId
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 8) {
                        Button {
                            onSelect(item.id)
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.fileName)
                                        .linkpointFont(.callout)
                                        .lineLimit(1)
                                    Text("\(item.kind.shortLabel) · \(AssetUploadLogic.formatByteSize(item.rawBytes.count))")
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                AccessibleStatusBadge(
                                    label: item.status.badgeLabel,
                                    tone: badgeTone(for: item.status)
                                )
                            }
                        }
                        .buttonStyle(.plain)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)

                        Button(L10n.Shell.Upload.removeItem.key, role: .destructive) {
                            onRemove(item.id)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isUploading)
                        .accessibilityIdentifier("upload_remove_item_\(item.fileName)")
                    }

                    if let warning = itemWarningText(item) {
                        Text(warning)
                            .linkpointFont(.caption)
                            .foregroundStyle(item.status.isBlockingValidationError ? .red : .orange)
                    }
                }
                .padding(8)
                .background(isSelected ? theme.scheme.primaryContainer.color.opacity(0.25) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("upload_queue_item_\(item.fileName)")
            }
        }
        .padding(12)
        .linkpointCardSurface()
        .accessibilityIdentifier("upload_queue_card")
    }

    private func badgeTone(for status: UploadQueueItemStatus) -> StatusBadgeTone {
        switch status {
        case .inspecting, .quoting, .uploading:
            return .primary
        case .ready, .quoted, .completed:
            return .positive
        case .invalid, .failed:
            return .error
        case .cancelled:
            return .warning
        }
    }

    private func itemWarningText(_ item: UploadQueueItem) -> String? {
        switch item.status {
        case let .invalid(message):
            return message
        case let .failed(message):
            return message
        default:
            break
        }
        if case let .animation(anim) = item.inspection, let warning = anim.warning {
            return warning
        }
        if case let .sound(sound) = item.inspection, let warning = sound.warning {
            return warning
        }
        if case let .image(img) = item.inspection, !img.isPowerOfTwo {
            return L10n.Shell.Upload.dimensionsAreNotPowerOf.localized(in: locale)
        }
        return nil
    }
}

// MARK: - Animation Upload Options Card (Firestorm LLBVHLoader metadata)

struct AnimationUploadOptionsCard: View {
    @Environment(\.locale) private var locale
    @Binding var options: BvhAnimationOptions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AccessibleSectionHeader(L10n.Shell.Upload.animationSettings.localized(in: locale))

            AccessibleLabeledSlider(
                label: L10n.Shell.Upload.priority.localized(in: locale),
                value: Binding(
                    get: { Float(options.priority) },
                    set: { options.priority = min(max(Int($0.rounded()), 0), 6) }
                ),
                range: 0 ... 6,
                step: 1,
                unit: .integer,
                accessibilityIdentifier: "upload_anim_priority_slider"
            )

            AccessibleSwitchRow(
                title: L10n.Shell.Upload.loopAnimation.localized(in: locale),
                isOn: $options.loop,
                accessibilityIdentifier: "upload_anim_loop_toggle"
            )

            if options.loop {
                AccessibleLabeledSlider(
                    label: L10n.Shell.Upload.loopIn.localized(in: locale),
                    value: Binding(
                        get: { options.loopInPercent / 100.0 },
                        set: { newValue in
                            let pct = min(max(newValue * 100.0, 0.0), 100.0)
                            options.loopInPercent = pct
                            if options.loopOutPercent < pct {
                                options.loopOutPercent = pct
                            }
                        }
                    ),
                    range: 0 ... 1,
                    step: 0.01,
                    unit: .percent,
                    accessibilityIdentifier: "upload_anim_loop_in_slider"
                )

                AccessibleLabeledSlider(
                    label: L10n.Shell.Upload.loopOut.localized(in: locale),
                    value: Binding(
                        get: { options.loopOutPercent / 100.0 },
                        set: { newValue in
                            let pct = min(max(newValue * 100.0, options.loopInPercent), 100.0)
                            options.loopOutPercent = pct
                        }
                    ),
                    range: 0 ... 1,
                    step: 0.01,
                    unit: .percent,
                    accessibilityIdentifier: "upload_anim_loop_out_slider"
                )
            }

            AccessibleLabeledSlider(
                label: L10n.Shell.Upload.easeIn.localized(in: locale),
                value: $options.easeInSeconds,
                range: 0 ... 10,
                step: 0.1,
                unit: .seconds,
                accessibilityIdentifier: "upload_anim_ease_in_slider"
            )

            AccessibleLabeledSlider(
                label: L10n.Shell.Upload.easeOut.localized(in: locale),
                value: $options.easeOutSeconds,
                range: 0 ... 10,
                step: 0.1,
                unit: .seconds,
                accessibilityIdentifier: "upload_anim_ease_out_slider"
            )

            HStack {
                Text(L10n.Shell.Upload.handPose.key)
                    .linkpointFont(.callout)
                Spacer()
                Picker(L10n.Shell.Upload.handPose.key, selection: $options.handPose) {
                    ForEach(BvhHandPose.allCases) { pose in
                        Text(pose.displayName).tag(pose)
                    }
                }
                .labelsHidden()
                .accessibilityLabel(L10n.Shell.Upload.handPose.key)
                .accessibilityIdentifier("upload_anim_hand_pose_picker")
            }
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)

            HStack {
                Text(L10n.Shell.Upload.facialExpression.key)
                    .linkpointFont(.callout)
                Spacer()
                Picker(L10n.Shell.Upload.facialExpression.key, selection: $options.emote) {
                    ForEach(BvhFacialExpression.allCases) { expression in
                        Text(expression.displayName).tag(expression)
                    }
                }
                .labelsHidden()
                .accessibilityLabel(L10n.Shell.Upload.facialExpression.key)
                .accessibilityIdentifier("upload_anim_emote_picker")
            }
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
        }
        .padding(12)
        .linkpointCardSurface()
        .accessibilityIdentifier("upload_animation_options_card")
    }
}

// MARK: - Temporary GLB Export Preparation & Cleanup

enum AssetGlbExporter {
    /// Writes `data` atomically into a unique subdirectory under `baseDirectory`
    /// (defaulting to `FileManager.default.temporaryDirectory`) so `.glb` exports
    /// never collide and can be removed cleanly as a self-contained directory.
    nonisolated static func writeTemporaryExport(
        data: Data,
        fileName: String,
        baseDirectory: URL = FileManager.default.temporaryDirectory
    ) throws -> URL {
        guard !data.isEmpty else {
            throw AssetUploadError.emptyPayload
        }
        let sanitizedName = sanitizedFileName(fileName)
        let exportDir = baseDirectory.appendingPathComponent(
            "linkpoint-glb-export-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        let fileURL = exportDir.appendingPathComponent(sanitizedName, isDirectory: false)
        do {
            try data.write(to: fileURL, options: .atomic)
            return fileURL
        } catch {
            try? FileManager.default.removeItem(at: exportDir)
            throw error
        }
    }

    /// Removes the temporary export file and its unique parent export directory.
    nonisolated static func cleanupTemporaryExport(at fileURL: URL) {
        let exportDir = fileURL.deletingLastPathComponent()
        if exportDir.lastPathComponent.hasPrefix("linkpoint-glb-export-") {
            try? FileManager.default.removeItem(at: exportDir)
        } else {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    nonisolated static func sanitizedFileName(_ fileName: String) -> String {
        let base = URL(fileURLWithPath: fileName).lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let safeBase = (base.isEmpty || base == "." || base == "..") ? "model.glb" : base
        return safeBase.lowercased().hasSuffix(".glb") ? safeBase : "\(safeBase).glb"
    }
}

// MARK: - Pipeline card

struct ColladaToGltfPipelineCard: View {
    @Environment(\.linkpointTheme) private var theme
    let mesh: AssetInspection.Mesh?
    let stage: MeshConversionStage
    @Binding var convertToYUp: Bool
    @Binding var applyUnitScale: Bool
    @Binding var showGltfJson: Bool
    var isPreparingGlbExport: Bool = false
    let onConvert: () -> Void
    let onSaveGlb: () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                stepPill(1, label: "Collada .dae / glTF Source", active: true)
                stepPill(2, label: "glTF 2.0 .glb", active: stage == .gltfReady || stage == .directGltfReady)
                stepPill(3, label: "Grid LLMesh", active: stage == .gltfReady || stage == .directGltfReady)
            }
            HStack {
                AccessibleSectionHeader(stage.badgeLabel)
                Spacer()
                if let result = mesh?.conversionResult {
                    Text(AppLocalization.string("upload.mesh.geometry_counts", locale: locale, placeholders: ["tris": "\(result.totalTriangles)", "verts": "\(result.totalVertices)"]))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let diagnostics = mesh?.diagnostics {
                if !diagnostics.isHealthy {
                    Text(AppLocalization.string("upload.mesh.preflight_warning", locale: locale, placeholders: ["anomalies": diagnostics.anomalies.map { $0.label }.joined(separator: " · ")]))
                        .linkpointFont(.callout)
                        .foregroundStyle(.orange)
                } else {
                    Text(AppLocalization.string("upload.mesh.preflight_summary", locale: locale, placeholders: ["summary": diagnostics.summaryMessage]))
                        .linkpointFont(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            AccessibleSwitchRow(title: L10n.Shell.Upload.convertToYUp.localized(in: locale), isOn: $convertToYUp)
            AccessibleSwitchRow(title: L10n.Shell.Upload.applyUnitScale.localized(in: locale), isOn: $applyUnitScale)
            HStack(spacing: 12) {
                Button(stage == .gltfReady ? "Re-convert" : "Convert .dae → glTF 2.0", action: onConvert)
                    .buttonStyle(.bordered)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .disabled(!AssetUploadLogic.canTriggerColladaConversion(stage: stage))
                if mesh?.glbBytes != nil {
                    Button(L10n.Shell.Upload.saveGlb.key, action: onSaveGlb)
                        .buttonStyle(.bordered)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .disabled(isPreparingGlbExport)
                }
            }
            if isPreparingGlbExport {
                AccessibleLoadingRow("Preparing .glb export…", font: .footnote)
            }
            if let result = mesh?.conversionResult {
                telemetryRows(result)
                if showGltfJson {
                    ScrollView([.horizontal, .vertical]) {
                        Text(result.gltfJson)
                            .linkpointFont(.caption2, design: .monospaced)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 180)
                }
                Button(showGltfJson ? "Hide glTF JSON" : "Show glTF JSON") { showGltfJson.toggle() }
                    .linkpointFont(.caption)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            }
        }
        .padding(12)
        .linkpointCardSurface()
    }

    private func stepPill(_ n: Int, label: String, active: Bool) -> some View {
        Text("\(n). \(label)")
            .linkpointFont(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(active ? theme.scheme.primaryContainer.color : theme.scheme.surfaceVariant.color)
            .foregroundStyle(active ? theme.scheme.onPrimaryContainer.color : theme.scheme.onSurface.color)
            .clipShape(Capsule())
            .accessibilityLabel(L10n.Shell.Ui.step.formatted(in: locale, ["v1": "\(n)", "v2": "\(label)"]))
            .accessibilityValue(active ? "Ready" : "Pending")
    }

    private func telemetryRows(_ result: ColladaConversionResult) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent(L10n.Shell.Upload.sourceAxisUnit.key, value: "\(result.sourceUpAxis) / \(result.unitMeterScale)")
            LabeledContent(L10n.Shell.Upload.gltfBinary.key, value: AssetUploadLogic.formatByteSize(result.glbBytes.count))
            LabeledContent(L10n.Shell.Upload.materials.key, value: "\(result.materials.count)")
            LabeledContent(L10n.Shell.Upload.conversion.key, value: "\(result.conversionMs) ms")
            LabeledContent(L10n.Shell.Upload.geometry.key, value: "\(result.totalTriangles) tris · \(result.totalVertices) verts")
            if let glbSize = result.glbBytes.count as Int? {
                LabeledContent(L10n.Shell.Upload.llmeshPayload.key, value: AssetUploadLogic.formatByteSize(glbSize))
            }
        }
        .linkpointFont(.callout)
    }
}

// MARK: - Inspection card

struct NonMeshAssetInspectionCard: View {
    @Environment(\.locale) private var locale
    let inspection: AssetInspection
    let imagePreview: PlatformImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AccessibleSectionHeader(L10n.Shell.Upload.preFlight.localized(in: locale))
            switch inspection {
            case let .image(img):
                if let preview = imagePreview {
                    Image(platformImage: preview)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 160)
                        .accessibilityLabel(L10n.Shell.Ui.imagePreviewByPixels.formatted(in: locale, ["v1": "\(img.widthPx)", "v2": "\(img.heightPx)"]))
                }
                LabeledContent(L10n.Shell.Common.format.key, value: img.formatLabel)
                LabeledContent(L10n.Shell.Upload.dimensions.key, value: "\(img.widthPx) × \(img.heightPx)")
                LabeledContent(L10n.Shell.Common.size.key, value: AssetUploadLogic.formatByteSize(img.byteSize))
                if !img.isPowerOfTwo {
                    Text(L10n.Shell.Upload.dimensionsAreNotPowerOf.key)
                        .linkpointFont(.callout)
                        .foregroundStyle(.orange)
                }
            case let .animation(anim):
                LabeledContent(L10n.Shell.Common.format.key, value: anim.formatLabel)
                if let joints = anim.jointCount { LabeledContent(L10n.Shell.Upload.joints.key, value: "\(joints)") }
                if let frames = anim.frameCount { LabeledContent(L10n.Shell.Upload.frames.key, value: "\(frames)") }
                if let priority = anim.priority { LabeledContent(L10n.Shell.Upload.priority.key, value: "\(priority)") }
                LabeledContent(L10n.Shell.Common.duration.key, value: AssetUploadLogic.formatDuration(anim.durationSec))
                if let warning = anim.warning { warningText(warning) }
            case let .sound(sound):
                LabeledContent(L10n.Shell.Common.format.key, value: sound.formatLabel)
                if let channels = sound.channels { LabeledContent(L10n.Shell.Upload.channels.key, value: "\(channels)") }
                if let rate = sound.sampleRateHz { LabeledContent(L10n.Shell.Upload.sampleRate.key, value: "\(rate) Hz") }
                if let bits = sound.bitsPerSample { LabeledContent(L10n.Shell.Upload.bitDepth.key, value: "\(bits)-bit") }
                LabeledContent(L10n.Shell.Common.duration.key, value: AssetUploadLogic.formatDuration(sound.durationSec))
                if let warning = sound.warning { warningText(warning) }
            case let .material(mat):
                LabeledContent(L10n.Shell.Upload.baseColor.key, value: mat.parsed.baseColorFactor.map { String(format: "%.2f", $0) }.joined(separator: ", "))
                LabeledContent(L10n.Shell.Upload.metallic.key, value: String(format: "%.2f", mat.parsed.metallicFactor))
                LabeledContent(L10n.Shell.Upload.roughness.key, value: String(format: "%.2f", mat.parsed.roughnessFactor))
                LabeledContent(L10n.Shell.Upload.alphaMode.key, value: mat.parsed.alphaMode)
                LabeledContent(L10n.Shell.Common.size.key, value: AssetUploadLogic.formatByteSize(mat.byteSize))
            case let .text(text):
                LabeledContent(L10n.Shell.Upload.kind.key, value: text.isLslScript ? "LSL Script" : "Notecard")
                LabeledContent(L10n.Shell.Upload.lines.key, value: "\(text.lineCount)")
                LabeledContent(L10n.Shell.Upload.characters.key, value: "\(text.charCount)")
                ScrollView(.vertical) {
                    Text(text.previewSnippet)
                        .linkpointFont(.caption, design: .monospaced)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 160)
            case .mesh:
                EmptyView()
            }
        }
        .padding(12)
        .linkpointCardSurface()
    }

    private func warningText(_ warning: String) -> some View {
        Text(warning).linkpointFont(.callout).foregroundStyle(.orange)
    }
}

// MARK: - Receipts card

struct UploadReceiptsCard: View {
    let receipts: [UploadedAssetReceipt]
    @Environment(\.locale) private var locale

    var body: some View {
        if !receipts.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader(L10n.Shell.Upload.uploadReceipts.localized(in: locale))
                ForEach(receipts) { receipt in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(receipt.name).linkpointFont(.callout)
                            Text(receipt.assetId.uuidString)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                            if receipt.convertedFromCollada {
                                Text(L10n.Shell.Upload.convertedFromCollada.key).linkpointFont(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        AccessibleCopyButton(
                            title: L10n.Shell.Upload.copyUuid.localized(in: locale),
                            copiedTitle: "Copied",
                            subject: "UUID for \(receipt.name)",
                            valueToCopy: receipt.assetId.uuidString
                        )
                        .controlSize(.small)
                        .accessibilityLabel(L10n.Shell.Ui.copyUuidFor.formatted(in: locale, ["v1": "\(receipt.name)"]))
                        .accessibilityIdentifier("upload_copy_uuid_\(receipt.assetId.uuidString)")
                    }
                }
            }
            .padding(12)
            .linkpointCardSurface()
        }
    }
}

// MARK: - Pickers (iOS: PHPicker for images, UIDocumentPicker otherwise)

#if canImport(UIKit)
    struct PhotoPickerView: UIViewControllerRepresentable {
        var onBeginLoading: () -> Void = {}
        let onPick: ([(Data, String)]) -> Void
        var onError: (String) -> Void = { _ in }

        func makeUIViewController(context: Context) -> PHPickerViewController {
            var config = PHPickerConfiguration(photoLibrary: .shared())
            config.filter = .images
            config.selectionLimit = 0
            let picker = PHPickerViewController(configuration: config)
            picker.delegate = context.coordinator
            return picker
        }

        func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

        func makeCoordinator() -> Coordinator {
            Coordinator(onBeginLoading: onBeginLoading, onPick: onPick, onError: onError)
        }

        final class Coordinator: NSObject, PHPickerViewControllerDelegate {
            let onBeginLoading: () -> Void
            let onPick: ([(Data, String)]) -> Void
            let onError: (String) -> Void
            init(
                onBeginLoading: @escaping () -> Void,
                onPick: @escaping ([(Data, String)]) -> Void,
                onError: @escaping (String) -> Void
            ) {
                self.onBeginLoading = onBeginLoading
                self.onPick = onPick
                self.onError = onError
            }

            func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
                picker.dismiss(animated: true)
                guard !results.isEmpty else { return }
                onBeginLoading()

                let group = DispatchGroup()
                let lock = NSLock()
                var loaded: [(index: Int, data: Data, name: String)] = []
                var firstError: String?

                for (index, item) in results.enumerated() {
                    let provider = item.itemProvider
                    let fileName = provider.suggestedName ?? "image_\(index + 1)"
                    group.enter()
                    provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, error in
                        lock.lock()
                        if let error {
                            if firstError == nil {
                                firstError = "Could not read selected photo \"\(fileName)\": \(error.localizedDescription)"
                            }
                        } else if let data {
                            loaded.append((index: index, data: data, name: fileName))
                        } else if firstError == nil {
                            firstError = "Could not read selected photo \"\(fileName)\": no image data was returned."
                        }
                        lock.unlock()
                        group.leave()
                    }
                }

                group.notify(queue: .main) { [onPick, onError] in
                    let ordered = loaded
                        .sorted { $0.index < $1.index }
                        .map { ($0.data, $0.name) }
                    if !ordered.isEmpty {
                        onPick(ordered)
                    } else if let firstError {
                        onError(firstError)
                    }
                }
            }
        }
    }

    struct DocumentPickerView: UIViewControllerRepresentable {
        var onBeginLoading: () -> Void = {}
        let onPick: ([(Data, String)]) -> Void
        var onError: (String) -> Void = { _ in }

        func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
            let types: [UTType] = [.data, .item]
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
            picker.delegate = context.coordinator
            picker.allowsMultipleSelection = true
            return picker
        }

        func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

        func makeCoordinator() -> Coordinator {
            Coordinator(onBeginLoading: onBeginLoading, onPick: onPick, onError: onError)
        }

        final class Coordinator: NSObject, UIDocumentPickerDelegate {
            let onBeginLoading: () -> Void
            let onPick: ([(Data, String)]) -> Void
            let onError: (String) -> Void
            init(
                onBeginLoading: @escaping () -> Void,
                onPick: @escaping ([(Data, String)]) -> Void,
                onError: @escaping (String) -> Void
            ) {
                self.onBeginLoading = onBeginLoading
                self.onPick = onPick
                self.onError = onError
            }

            func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
                guard !urls.isEmpty else { return }
                let onPick = self.onPick
                let onError = self.onError
                onBeginLoading()
                Task { @MainActor in
                    let result = await Task.detached(priority: .userInitiated) { () -> ([(Data, String)], String?) in
                        var loaded: [(Data, String)] = []
                        var firstError: String?
                        for url in urls {
                            let fileName = url.lastPathComponent
                            do {
                                let data = try Data(contentsOf: url)
                                loaded.append((data, fileName))
                            } catch {
                                if firstError == nil {
                                    firstError = "Could not read file \"\(fileName)\": \(error.localizedDescription)"
                                }
                            }
                        }
                        return (loaded, firstError)
                    }.value
                    if !result.0.isEmpty {
                        onPick(result.0)
                    } else if let error = result.1 {
                        onError(error)
                    }
                }
            }

            func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {}
        }
    }

    struct GlbSaverView: UIViewControllerRepresentable {
        let fileURL: URL

        func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
            let picker = UIDocumentPickerViewController(forExporting: [fileURL], asCopy: true)
            picker.delegate = context.coordinator
            return picker
        }

        func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

        func makeCoordinator() -> Coordinator { Coordinator() }

        final class Coordinator: NSObject, UIDocumentPickerDelegate {}
    }

#else
    // macOS: same names/signatures as the UIKit representables above, backed
    // by SwiftUI fileImporter/fileExporter panels (security-scoped reads).
    private func readPickedFiles(
        _ urls: [URL],
        onBeginLoading: () -> Void = {},
        onPick: @escaping ([(Data, String)]) -> Void,
        onError: @escaping (String) -> Void
    ) {
        guard !urls.isEmpty else { return }
        onBeginLoading()
        Task { @MainActor in
            let result = await Task.detached(priority: .userInitiated) { () -> ([(Data, String)], String?) in
                var loaded: [(Data, String)] = []
                var firstError: String?
                for url in urls {
                    let fileName = url.lastPathComponent
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let data = try Data(contentsOf: url)
                        loaded.append((data, fileName))
                    } catch {
                        if firstError == nil {
                            firstError = "Could not read file \"\(fileName)\": \(error.localizedDescription)"
                        }
                    }
                }
                return (loaded, firstError)
            }.value
            if !result.0.isEmpty {
                onPick(result.0)
            } else if let error = result.1 {
                onError(error)
            }
        }
    }

    private func reportPickerFailure(_ error: Error, onError: (String) -> Void) {
        if (error as? CocoaError)?.code == .userCancelled { return }
        onError("Could not read selected file: \(error.localizedDescription)")
    }

    struct PhotoPickerView: View {
        var onBeginLoading: () -> Void = {}
        let onPick: ([(Data, String)]) -> Void
        var onError: (String) -> Void = { _ in }
        @Environment(\.dismiss) private var dismiss
        @State private var presented = true

        var body: some View {
            Color.clear
                .frame(minWidth: 320, minHeight: 200)
                .fileImporter(
                    isPresented: $presented,
                    allowedContentTypes: [.image],
                    allowsMultipleSelection: true
                ) { result in
                    defer { dismiss() }
                    switch result {
                    case let .success(urls):
                        readPickedFiles(urls, onBeginLoading: onBeginLoading, onPick: onPick, onError: onError)
                    case let .failure(error):
                        reportPickerFailure(error, onError: onError)
                    }
                }
        }
    }

    struct DocumentPickerView: View {
        var onBeginLoading: () -> Void = {}
        let onPick: ([(Data, String)]) -> Void
        var onError: (String) -> Void = { _ in }
        @Environment(\.dismiss) private var dismiss
        @State private var presented = true

        var body: some View {
            Color.clear
                .frame(minWidth: 320, minHeight: 200)
                .fileImporter(
                    isPresented: $presented,
                    allowedContentTypes: [.data, .item],
                    allowsMultipleSelection: true
                ) { result in
                    defer { dismiss() }
                    switch result {
                    case let .success(urls):
                        readPickedFiles(urls, onBeginLoading: onBeginLoading, onPick: onPick, onError: onError)
                    case let .failure(error):
                        reportPickerFailure(error, onError: onError)
                    }
                }
        }
    }

    private struct GlbExportDocument: FileDocument {
        static var readableContentTypes: [UTType] { [.data] }
        var data: Data

        init(data: Data) {
            self.data = data
        }

        init(configuration: ReadConfiguration) throws {
            data = configuration.file.regularFileContents ?? Data()
        }

        func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
            FileWrapper(regularFileWithContents: data)
        }
    }

    struct GlbSaverView: View {
        let data: Data
        let fileName: String
        var onError: (String) -> Void = { _ in }
        @Environment(\.dismiss) private var dismiss
        @State private var presented = true

        var body: some View {
            Color.clear
                .frame(minWidth: 320, minHeight: 200)
                .fileExporter(
                    isPresented: $presented,
                    document: GlbExportDocument(data: data),
                    contentType: UTType(filenameExtension: "glb") ?? .data,
                    defaultFilename: fileName.hasSuffix(".glb") ? String(fileName.dropLast(4)) : fileName
                ) { result in
                    defer { dismiss() }
                    if case let .failure(error) = result {
                        reportPickerFailure(error, onError: onError)
                    }
                }
        }
    }
#endif

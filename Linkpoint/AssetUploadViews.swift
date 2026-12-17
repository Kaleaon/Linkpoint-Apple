// Linkpoint for iOS — Local Asset Upload Studio (mirror cycle 120).
//
// The SwiftUI mirror of Android trunk commit 6bb511b5
// (`MeshUploadDialog.kt` — `AssetUploadScreen` — + `AssetUploadPreviewCards.kt`).
// iOS parameters, translated — never copied from Android:
//  - File picking: PHPickerViewController for images (zero-permission,
//    the iOS analogue of Android's Photo Picker) and
//    UIDocumentPickerViewController (import mode) otherwise; .glb save
//    uses UIDocumentPickerViewController in export mode
//    ("model/gltf-binary").
//  - Layout: wide (≥820 pt) two-pane (1.15 / 0.85), else stacked; panel
//    max width 1160 / 720 pt. Safe areas + notch respected via the
//    sheet's standard presentation; no hard-coded insets.
//  - The Upload button is enabled only when the payload is ready, no
//    upload is in flight, no unsupported raw encoding (.bvh / .wav) is
//    selected, and the region advertises `NewFileAgentInventory`.
//    Tapping Upload runs Step 1 (LLSD quote POST) and asks for explicit
//    user confirmation whenever `upload_price > 0` or differs from
//    `expectedUploadCostLinden` before executing Step 2 (binary POST).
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
    @State private var fileName: String?
    @State private var rawBytes: Data?
    @State private var inspection: AssetInspection?
    @State private var meshStage: MeshConversionStage = .noFile
    @State private var parseError: String?
    @State private var nameText: String = ""
    @State private var descriptionText: String = "Uploaded from Linkpoint"
    @State private var permModify: Bool = true
    @State private var permCopy: Bool = true
    @State private var permTransfer: Bool = true
    @State private var useCurrentFolder: Bool = true
    @State private var uploading: Bool = false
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
    @State private var isPreparingGlbExport: Bool = false
    @State private var preparedGlbExportURL: URL?
    @State private var glbExportTask: Task<Void, Never>?
    @State private var imagePreview: PlatformImage?
    @State private var showGltfJson: Bool = false
    @State private var serverUploadFee: Int?
    @State private var pendingUploadConfirmation: PendingAssetUploadConfirmation?

    private struct PendingAssetUploadConfirmation {
        let quote: NewFileAgentInventoryQuote
        let payload: Data
        let displayName: String
        let fileName: String
        let kind: UploadAssetKind
        let convertedFromCollada: Bool
    }

    private var unsupportedFormatMessage: String? {
        AssetUploadLogic.unsupportedRawEncodingMessage(
            kind: kind,
            fileName: fileName,
            bytes: rawBytes,
            inspection: inspection
        )
    }

    init(initialFolderId: UUID? = nil) {
        self.initialFolderId = initialFolderId
    }

    private var currentMeshInspection: AssetInspection.Mesh? {
        if case let .mesh(mesh) = inspection {
            return mesh
        }
        return nil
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

    private var payloadReady: Bool {
        AssetUploadLogic.isReadyForGridUpload(
            kind: kind,
            meshStage: meshStage,
            inspection: inspection,
            rawBytes: rawBytes,
            parseError: parseError,
            fileName: fileName
        )
    }

    private var costLabel: String {
        let fee = serverUploadFee ?? kind.expectedUploadCostLinden
        return fee > 0 ? "L$\(fee)" : "Free"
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
                    if let parseError {
                        AccessibleStatusBanner(parseError, role: .error, font: .body)
                            .accessibilityIdentifier("upload_parse_error")
                    }
                    if let unsupportedFormatMessage {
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
                    if let inspection {
                        NonMeshAssetInspectionCard(inspection: inspection, imagePreview: imagePreview)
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
                onPick: { data, fileName in
                    guard isLoadingFile else { return }
                    errorText = nil
                    loadFile(data: data, fileName: fileName)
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
                onPick: { data, fileName in
                    guard isLoadingFile else { return }
                    errorText = nil
                    loadFile(data: data, fileName: fileName)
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
                    if case let .mesh(mesh) = inspection, let glb = mesh.glbBytes {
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
            pendingUploadConfirmation.map { pending in
                pending.quote.uploadPrice > 0
                    ? "Confirm Asset Upload (L$\(pending.quote.uploadPrice))"
                    : "Confirm Asset Upload"
            } ?? "Confirm Asset Upload",
            isPresented: Binding(
                get: { pendingUploadConfirmation != nil },
                set: { isPresented in
                    if !isPresented {
                        pendingUploadConfirmation = nil
                    }
                }
            ),
            presenting: pendingUploadConfirmation
        ) { pending in
            Button(
                pending.quote.uploadPrice > 0
                    ? "Upload for L$\(pending.quote.uploadPrice)"
                    : "Confirm Upload"
            ) {
                Task { await confirmPendingUpload(pending) }
            }
            Button(L10n.Common.cancel.localized(in: locale), role: .cancel) {
                pendingUploadConfirmation = nil
                statusNotice = "Upload cancelled — no L$ charged."
            }
        } message: { pending in
            Text(
                AssetUploadLogic.feeConfirmationMessage(
                    assetName: pending.displayName,
                    quotedPrice: pending.quote.uploadPrice,
                    expectedPrice: pending.kind.expectedUploadCostLinden
                )
            )
        }
        .onChange(of: nameText) { _, _ in pendingUploadConfirmation = nil }
        .onChange(of: descriptionText) { _, _ in pendingUploadConfirmation = nil }
        .onChange(of: permModify) { _, _ in pendingUploadConfirmation = nil }
        .onChange(of: permCopy) { _, _ in pendingUploadConfirmation = nil }
        .onChange(of: permTransfer) { _, _ in pendingUploadConfirmation = nil }
        .onChange(of: useCurrentFolder) { _, _ in pendingUploadConfirmation = nil }
        .onDisappear {
            loadTask?.cancel()
            loadTask = nil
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
            if AssetUploadLogic.shouldShowMeshPipelineCard(kind: kind, meshStage: meshStage) {
                ColladaToGltfPipelineCard(
                    mesh: currentMeshInspection,
                    stage: meshStage,
                    convertToYUp: $convertToYUp,
                    applyUnitScale: $applyUnitScale,
                    showGltfJson: $showGltfJson,
                    isPreparingGlbExport: isPreparingGlbExport,
                    onConvert: { Task { await runConversion() } },
                    onSaveGlb: { startGlbExport() }
                )
            }
            nameAndDescription
            permissionsRow
            folderRow
        }
    }

    private var rightPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let fileName {
                LabeledContent(L10n.Shell.Upload.file.key, value: fileName)
                if let rawBytes {
                    LabeledContent(L10n.Shell.Common.size.key, value: AssetUploadLogic.formatByteSize(rawBytes.count))
                }
            }
            if kind == .mesh, meshStage == .colladaLoadedPendingConversion {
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
                        resetForKindChange()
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
                    Button(L10n.Shell.Upload.pickPhoto.key) { showPhotoPicker = true }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .disabled(isLoadingFile)
                        .accessibilityIdentifier("upload_pick_photo_btn")
                }
                Button(kind == .image ? "Pick File…" : "Pick File") { showDocumentPicker = true }
                    .buttonStyle(.bordered)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .disabled(isLoadingFile)
                    .accessibilityIdentifier("upload_pick_file_btn")
            }
            if isLoadingFile {
                AccessibleLoadingRow("Loading file…", font: .footnote)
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
                        kind: kind
                    )
                    : AppLocalization.string(
                        "upload.default_folder_info",
                        locale: locale,
                        placeholders: [
                            "folder": kind.defaultFolderLabel,
                            "type": "\(kind.defaultFolderType)",
                        ]
                    )
            )
            .linkpointFont(.callout)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier(useCurrentFolder ? "upload_folder_resolved" : "upload_folder_default")
        }
    }

    private var uploadRow: some View {
        HStack(spacing: 12) {
            Button(L10n.Shell.Ui.upload.formatted(in: locale, ["v1": "\(costLabel)"])) { Task { await runUpload() } }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .disabled(!payloadReady || uploading || isLoadingFile || !commerceInventoryStore.hasUploadCapability)
                .accessibilityIdentifier("upload_submit_btn")
            if uploading {
                AccessibleLoadingRow("Uploading asset…", font: .footnote)
            }
        }
    }

    // MARK: - File loading & conversion

    private enum PreparedImageOutcome {
        case decoded(preview: PlatformImage?, inspection: AssetInspection.Image)
        case failed(String)
    }

    private func beginPickedFileLoad() {
        loadTask?.cancel()
        loadTask = nil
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
        fileName = nil
        rawBytes = nil
        inspection = nil
        meshStage = .noFile
        parseError = nil
        errorText = nil
        statusNotice = nil
        imagePreview = nil
        showGltfJson = false
        serverUploadFee = nil
        nameText = ""
        pendingUploadConfirmation = nil
    }

    private func loadFile(data: Data, fileName: String) {
        loadTask?.cancel()
        loadTask = nil
        glbExportTask?.cancel()
        glbExportTask = nil
        isPreparingGlbExport = false
        cleanupPreparedGlbExport()
        self.fileName = fileName
        self.rawBytes = data
        self.inspection = nil
        self.meshStage = .noFile
        self.parseError = nil
        self.errorText = nil
        self.statusNotice = nil
        self.imagePreview = nil
        self.showGltfJson = false
        self.serverUploadFee = nil
        self.pendingUploadConfirmation = nil
        self.nameText = String(fileName.split(separator: ".").dropLast().joined(separator: ".").prefix(63))
        let detected = AssetUploadLogic.detectKind(fileName: fileName, bytes: data, fallback: kind)
        kind = detected
        let initialState = AssetUploadLogic.initialLoadState(for: detected, fileName: fileName, bytes: data)
        inspection = initialState.inspection
        meshStage = initialState.meshStage
        switch detected {
        case .mesh:
            if meshStage != .colladaLoadedPendingConversion {
                isLoadingFile = true
                loadTask = Task { await prepareDirectMesh() }
            } else {
                isLoadingFile = false
            }
        case .image:
            isLoadingFile = true
            loadTask = Task { await prepareImageInspection(data: data, fileName: fileName) }
        case .animation:
            inspection = .animation(AssetUploadLogic.inspectAnimation(bytes: data, fileName: fileName))
            isLoadingFile = false
        case .sound:
            inspection = .sound(AssetUploadLogic.inspectSound(bytes: data, fileName: fileName))
            isLoadingFile = false
        case .material:
            do {
                inspection = .material(try AssetUploadLogic.inspectMaterial(bytes: data))
            } catch {
                parseError = error.localizedDescription
            }
            isLoadingFile = false
        case .text:
            inspection = .text(AssetUploadLogic.inspectText(bytes: data, fileName: fileName))
            isLoadingFile = false
        }
    }

    private func prepareImageInspection(data: Data, fileName: String) async {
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
            guard !Task.isCancelled else { return }
            switch outcome {
            case let .decoded(preview, imageInspection):
                imagePreview = preview
                inspection = .image(imageInspection)
            case let .failed(message):
                parseError = message
            }
            isLoadingFile = false
            loadTask = nil
        }
    }

    private func prepareDirectMesh() async {
        guard let data = rawBytes, let name = fileName else {
            await MainActor.run {
                guard !Task.isCancelled else { return }
                isLoadingFile = false
                loadTask = nil
            }
            return
        }
        do {
            let prepared = try await Task.detached(priority: .userInitiated) {
                try AssetUploadLogic.prepareDirectGltfMesh(bytes: data, fileName: name)
            }.value
            await MainActor.run {
                guard !Task.isCancelled else { return }
                inspection = .mesh(prepared)
                meshStage = .directGltfReady
                isLoadingFile = false
                loadTask = nil
            }
        } catch {
            await MainActor.run {
                guard !Task.isCancelled else { return }
                parseError = error.localizedDescription
                isLoadingFile = false
                loadTask = nil
            }
        }
    }

    private func startGlbExport() {
        #if canImport(UIKit)
            guard !isPreparingGlbExport else { return }
            guard case let .mesh(mesh) = inspection, let glb = mesh.glbBytes else { return }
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
        guard let data = rawBytes, let name = fileName else { return }
        await MainActor.run {
            meshStage = .convertingColladaToGltf
            parseError = nil
            statusNotice = nil
        }
        let options = ColladaToGltfOptions(convertToYUp: convertToYUp, applyUnitScale: applyUnitScale)
        // SessionBridge is @MainActor and this View method runs on the main
        // actor, so the capture is synchronous — no 'await' (Appetize run 135
        // warned the await was a no-op). The hoist itself stays: inside
        // Task.detached the access is nonisolated and the compiler rejects
        // it (Appetize run 134).
        let gltfCache = renderingSettingsStore.backgroundCacheEngine?.gltfAssets
        do {
            let prepared = try await Task.detached {
                try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
                    daeBytes: data, fileName: name, options: options,
                    gltfCache: gltfCache
                )
            }.value
            await MainActor.run {
                inspection = .mesh(prepared)
                meshStage = .gltfReady
                statusNotice = "Converted to glTF 2.0 — ready for grid upload."
            }
        } catch {
            await MainActor.run {
                meshStage = .conversionFailed
                parseError = error.localizedDescription
            }
        }
    }

    private func runUpload() async {
        guard let rawBytes, let name = fileName, payloadReady else { return }
        uploading = true
        errorText = nil
        statusNotice = nil
        pendingUploadConfirmation = nil
        defer { uploading = false }
        do {
            let preparedPayload = try await prepareUploadPayload(rawBytes: rawBytes)
            let nextOwnerMask = AssetUploadLogic.nextOwnerPermissionsMask(
                modify: permModify, copy: permCopy, transfer: permTransfer
            )
            let targetFolderId = resolvedCurrentFolderId
            serverUploadFee = nil
            let clampedName = String(nameText.prefix(63))
            let clampedDescription = String(descriptionText.prefix(127))
            let quote = try await commerceInventoryStore.requestAssetUploadQuote(
                kind: kind,
                name: clampedName,
                description: clampedDescription,
                nextOwnerMask: nextOwnerMask,
                targetFolderId: targetFolderId,
                inspection: inspection,
                fileName: name,
                rawBytes: rawBytes
            )
            serverUploadFee = quote.uploadPrice
            let convertedFromCollada = kind == .mesh && (
                inspection.flatMap {
                    if case let .mesh(m) = $0 { return m.isColladaSource }
                    return nil
                } ?? false
            )
            let pending = PendingAssetUploadConfirmation(
                quote: quote,
                payload: preparedPayload,
                displayName: clampedName.isEmpty ? name : clampedName,
                fileName: name,
                kind: kind,
                convertedFromCollada: convertedFromCollada
            )
            if AssetUploadLogic.requiresFeeConfirmation(
                quotedPrice: quote.uploadPrice,
                expectedPrice: kind.expectedUploadCostLinden
            ) {
                pendingUploadConfirmation = pending
                statusNotice = "Server quoted L$\(quote.uploadPrice) — confirm to complete upload."
            } else {
                try await completeConfirmedUpload(pending)
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func confirmPendingUpload(_ pending: PendingAssetUploadConfirmation) async {
        pendingUploadConfirmation = nil
        uploading = true
        errorText = nil
        statusNotice = nil
        defer { uploading = false }
        do {
            try await completeConfirmedUpload(pending)
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func completeConfirmedUpload(_ pending: PendingAssetUploadConfirmation) async throws {
        let completion = try await commerceInventoryStore.confirmAssetUpload(
            quote: pending.quote,
            payload: pending.payload
        )
        let receipt = UploadedAssetReceipt(
            kind: pending.kind,
            name: pending.fileName,
            assetId: completion.assetId,
            convertedFromCollada: pending.convertedFromCollada
        )
        receipts.insert(receipt, at: 0)
        receipts = Array(receipts.prefix(10))
        statusNotice = "Uploaded \(pending.fileName) — \(completion.assetId.uuidString)"
    }

    private func prepareUploadPayload(rawBytes: Data) async throws -> Data {
        switch kind {
        case .mesh:
            if case let .mesh(mesh) = inspection {
                return mesh.llMeshBytes
            }
            return rawBytes
        case .image:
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
            return try await Task.detached(priority: .userInitiated) {
                try AssetUploadLogic.prepareSoundPayload(bytes: rawBytes)
            }.value
        case .animation, .material, .text:
            return rawBytes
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
        let onPick: (Data, String) -> Void
        var onError: (String) -> Void = { _ in }

        func makeUIViewController(context: Context) -> PHPickerViewController {
            var config = PHPickerConfiguration(photoLibrary: .shared())
            config.filter = .images
            config.selectionLimit = 1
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
            let onPick: (Data, String) -> Void
            let onError: (String) -> Void
            init(
                onBeginLoading: @escaping () -> Void,
                onPick: @escaping (Data, String) -> Void,
                onError: @escaping (String) -> Void
            ) {
                self.onBeginLoading = onBeginLoading
                self.onPick = onPick
                self.onError = onError
            }

            func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
                picker.dismiss(animated: true)
                guard let item = results.first else { return }
                onBeginLoading()
                let provider = item.itemProvider
                let fileName = provider.suggestedName ?? "image"
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { [onPick, onError] data, error in
                    if let error {
                        DispatchQueue.main.async {
                            onError("Could not read selected photo \"\(fileName)\": \(error.localizedDescription)")
                        }
                        return
                    }
                    guard let data else {
                        DispatchQueue.main.async {
                            onError("Could not read selected photo \"\(fileName)\": no image data was returned.")
                        }
                        return
                    }
                    DispatchQueue.main.async { onPick(data, fileName) }
                }
            }
        }
    }

    struct DocumentPickerView: UIViewControllerRepresentable {
        var onBeginLoading: () -> Void = {}
        let onPick: (Data, String) -> Void
        var onError: (String) -> Void = { _ in }

        func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
            let types: [UTType] = [.data, .item]
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
            picker.delegate = context.coordinator
            picker.allowsMultipleSelection = false
            return picker
        }

        func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

        func makeCoordinator() -> Coordinator {
            Coordinator(onBeginLoading: onBeginLoading, onPick: onPick, onError: onError)
        }

        final class Coordinator: NSObject, UIDocumentPickerDelegate {
            let onBeginLoading: () -> Void
            let onPick: (Data, String) -> Void
            let onError: (String) -> Void
            init(
                onBeginLoading: @escaping () -> Void,
                onPick: @escaping (Data, String) -> Void,
                onError: @escaping (String) -> Void
            ) {
                self.onBeginLoading = onBeginLoading
                self.onPick = onPick
                self.onError = onError
            }

            func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
                guard let url = urls.first else { return }
                let fileName = url.lastPathComponent
                let onPick = self.onPick
                let onError = self.onError
                onBeginLoading()
                Task { @MainActor in
                    do {
                        let data = try await Task.detached(priority: .userInitiated) {
                            try Data(contentsOf: url)
                        }.value
                        onPick(data, fileName)
                    } catch {
                        onError("Could not read file \"\(fileName)\": \(error.localizedDescription)")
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
    private func readPickedFile(
        _ url: URL,
        onBeginLoading: () -> Void = {},
        onPick: @escaping (Data, String) -> Void,
        onError: @escaping (String) -> Void
    ) {
        let fileName = url.lastPathComponent
        onBeginLoading()
        Task { @MainActor in
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return try Data(contentsOf: url)
                }.value
                onPick(data, fileName)
            } catch {
                onError("Could not read file \"\(fileName)\": \(error.localizedDescription)")
            }
        }
    }

    private func reportPickerFailure(_ error: Error, onError: (String) -> Void) {
        if (error as? CocoaError)?.code == .userCancelled { return }
        onError("Could not read selected file: \(error.localizedDescription)")
    }

    struct PhotoPickerView: View {
        var onBeginLoading: () -> Void = {}
        let onPick: (Data, String) -> Void
        var onError: (String) -> Void = { _ in }
        @Environment(\.dismiss) private var dismiss
        @State private var presented = true

        var body: some View {
            Color.clear
                .frame(minWidth: 320, minHeight: 200)
                .fileImporter(isPresented: $presented, allowedContentTypes: [.image]) { result in
                    defer { dismiss() }
                    switch result {
                    case .success(let url):
                        readPickedFile(url, onBeginLoading: onBeginLoading, onPick: onPick, onError: onError)
                    case .failure(let error):
                        reportPickerFailure(error, onError: onError)
                    }
                }
        }
    }

    struct DocumentPickerView: View {
        var onBeginLoading: () -> Void = {}
        let onPick: (Data, String) -> Void
        var onError: (String) -> Void = { _ in }
        @Environment(\.dismiss) private var dismiss
        @State private var presented = true

        var body: some View {
            Color.clear
                .frame(minWidth: 320, minHeight: 200)
                .fileImporter(isPresented: $presented, allowedContentTypes: [.data, .item]) { result in
                    defer { dismiss() }
                    switch result {
                    case .success(let url):
                        readPickedFile(url, onBeginLoading: onBeginLoading, onPick: onPick, onError: onError)
                    case .failure(let error):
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
                    if case .failure(let error) = result {
                        reportPickerFailure(error, onError: onError)
                    }
                }
        }
    }
#endif

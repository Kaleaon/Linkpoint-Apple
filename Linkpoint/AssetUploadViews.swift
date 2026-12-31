// Linkpoint for iOS — Local Asset Upload Studio (mirror cycle 120 + bulk queue + BVH).
//
// The SwiftUI mirror of Android trunk commit 6bb511b5
// (`MeshUploadDialog.kt` — `AssetUploadScreen` — + `AssetUploadPreviewCards.kt`),
// extended with Firestorm-parity multi-file bulk upload queueing, aggregate L$
// fee confirmation with balance shortfall gating, and native `.bvh` -> `.anim`
// v1.0 animation upload controls.
//
// iOS parameters, translated — never copied from Android:
//  - File picking: PHPickerViewController (multi-select) for images
//    (zero-permission, the iOS analogue of Android's Photo Picker) and
//    UIDocumentPickerViewController (multi-select import mode) otherwise;
//    .glb save uses UIDocumentPickerViewController in export mode
//    ("model/gltf-binary").
//  - Layout: wide (≥820 pt) two-pane (1.15 / 0.85), else stacked; panel
//    max width 1160 / 720 pt. Safe areas + notch respected via the
//    sheet's standard presentation; no hard-coded insets.
//  - The Upload button is enabled only when at least one queued item is ready,
//    no upload is in flight, and the region advertises `NewFileAgentInventory`.
//    Tapping Upload runs Phase 1 (sequential LLSD quote POSTs), verifies the
//    aggregate L$ fee against `commerceInventoryStore.lindenBalance`, and asks
//    for one explicit aggregate user confirmation whenever the total fee is
//    above zero or differs from the expected sum before executing Phase 2.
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

/// Document-picker failure classification — the iOS
/// translation of Android 33abd6b1 (local-mesh SAF
/// pickers routed through `safeLaunch`): a picker that
/// cannot present / fails must clear the pending request
/// and surface the host's load-failed status instead of
/// crashing or hanging, while a user cancellation is a
/// silent no-op (Android's null-uri cancel), never an
/// error banner. SwiftUI `fileImporter` cannot throw on
/// presentation, so the distinction arrives in the
/// completion `Result`: `CocoaError.userCancelled` is
/// the cancel arm, every other failure is the
/// unavailable/failed arm. The same classification
/// governs `fileExporter` save panels (s1996): cancel
/// is silent there too, only a real write failure
/// surfaces the host's export-failed status. iOS parameters: single-window
/// sheet presentation, pending state is host-owned and
/// cleared on either arm, no macOS open-panel semantics.
enum DocumentPickerFailurePolicy {
    enum Outcome: Equatable {
        case cancelled
        case failed
    }

    static func outcome(for error: Error) -> Outcome {
        (error as? CocoaError)?.code == .userCancelled
            ? .cancelled : .failed
    }

    /// Only the failed arm surfaces a status error;
    /// cancellation leaves prior status untouched.
    static func shouldSurfaceError(
        for outcome: Outcome
    ) -> Bool {
        outcome == .failed
    }

    /// Both arms end the pending pick request (Android
    /// clears `pendingReloadEntry`/`pendingLodPick` on
    /// launch failure; a cancel likewise must not leave
    /// a stale pending request for the next presentation).
    static func clearsPendingRequest(
        for outcome: Outcome
    ) -> Bool {
        true
    }
}

struct AssetUploadView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    let initialFolderId: UUID?
    let prequeuedFiles: [(Data, String)]
    let onUploadCompleted: (([UploadedAssetReceipt]) -> Void)?

    @State private var kind: UploadAssetKind
    @State private var didEnqueueInitialFiles: Bool = false
    @State private var queue = AssetUploadQueueState()
    @State private var imagePreviews: [UUID: PlatformImage] = [:]
    /// Nil until the user edits it: the untouched default
    /// resolves localized at use time (session 1668).
    @State private var defaultDescriptionText: String?
    @State private var permModify: Bool = true
    @State private var permCopy: Bool = true
    @State private var permTransfer: Bool = true
    @State private var useCurrentFolder: Bool = true
    @State private var uploading: Bool = false
    @State private var batchProgressText: String?
    @State private var statusNotice: String?
    @State private var errorText: String?
    @State private var balanceShortfallMessage: String?
    @State private var receipts: [UploadedAssetReceipt] = []
    @State private var convertToYUp: Bool = true
    @State private var applyUnitScale: Bool = true
    @State private var showPhotoPicker: Bool = false
    @State private var showDocumentPicker: Bool = false
    @State private var showCameraCapture: Bool = false
    @State private var showMicRecorder: Bool = false
    @State private var showGlbSaver: Bool = false
    @State private var isLoadingFile: Bool = false
    @State private var loadTask: Task<Void, Never>?
    @State private var isPreparingGlbExport: Bool = false
    @State private var preparedGlbExportURL: URL?
    @State private var glbExportTask: Task<Void, Never>?
    @State private var showGltfJson: Bool = false
    @State private var pendingBatchConfirmation: PendingBatchUploadConfirmation?
    @State private var pickingMeshTier: MeshTierPickerTarget?
    @State private var quotingMeshItemId: UUID?
    @State private var meshConfigError: String?

    private struct MeshTierPickerTarget: Identifiable {
        let id = UUID()
        let itemId: UUID
        let tier: MeshLodTier
    }

    private struct PendingQuotedUploadItem: Identifiable {
        let id: UUID
        let quote: NewFileAgentInventoryQuote
        let payload: Data
        let displayName: String
        let fileName: String
        let kind: UploadAssetKind
        let expectedUploadCost: Int
        let convertedFromCollada: Bool
    }

    private struct PendingBatchUploadConfirmation {
        let items: [PendingQuotedUploadItem]
        let summary: AssetUploadBatchQuoteSummary
    }

    init(
        initialFolderId: UUID? = nil,
        initialKind: UploadAssetKind = .mesh,
        prequeuedFiles: [(Data, String)] = [],
        onUploadCompleted: (([UploadedAssetReceipt]) -> Void)? = nil
    ) {
        self.initialFolderId = initialFolderId
        self.prequeuedFiles = prequeuedFiles
        self.onUploadCompleted = onUploadCompleted
        _kind = State(initialValue: initialKind)
    }

    private var selectedItem: AssetUploadQueueItem? {
        queue.selectedItem
    }

    private var activeKind: UploadAssetKind {
        selectedItem?.kind ?? kind
    }

    private var currentMeshInspection: AssetInspection.Mesh? {
        guard let inspection = selectedItem?.inspection,
              case let .mesh(mesh) = inspection else {
            return nil
        }
        return mesh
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

    private var selectedNameBinding: Binding<String> {
        Binding(
            get: { selectedItem?.assetName ?? "" },
            set: { newValue in
                guard let id = selectedItem?.id else { return }
                queue.updateName(id: id, name: newValue)
                invalidatePendingConfirmation()
            }
        )
    }

    private var selectedDescriptionBinding: Binding<String> {
        Binding(
            get: {
                selectedItem?.assetDescription
                    ?? defaultDescriptionText
                    ?? UploadDefaultAndThumbnailAssetLabels
                    .localized(in: locale)
                    .defaultAssetDescription
            },
            set: { newValue in
                let clamped = AssetUploadQueueItem.clampDescription(newValue)
                defaultDescriptionText = clamped
                guard let id = selectedItem?.id else { return }
                queue.updateDescription(id: id, description: clamped)
                invalidatePendingConfirmation()
            }
        )
    }

    private var selectedAnimationOptionsBinding: Binding<BvhAnimationOptions> {
        Binding(
            get: { selectedItem?.animationOptions ?? BvhAnimationOptions() },
            set: { newOptions in
                guard let id = selectedItem?.id else { return }
                queue.updateAnimationOptions(id: id, options: newOptions)
                invalidatePendingConfirmation()
            }
        )
    }

    private var uploadCostLabel: String {
        if !queue.meshItemsNeedingQuote.isEmpty {
            return "Quote Required"
        }
        let readyCount = queue.readyItems.count
        let fee = queue.estimatedTotalCostLinden
        if readyCount > 1 {
            return fee > 0 ? "\(readyCount) items · L$\(fee)" : "\(readyCount) items · Free"
        }
        if readyCount == 1 {
            return fee > 0 ? "L$\(fee)" : "Free"
        }
        if activeKind.requiresServerFeeQuote {
            return "Server Quoted"
        }
        let fallbackFee = activeKind.expectedUploadCostLinden
        return fallbackFee > 0 ? "L$\(fallbackFee)" : "Free"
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
                        AssetUploadQueueCard(
                            queue: queue,
                            uploading: uploading,
                            onSelect: { id in
                                queue.select(id: id)
                                if let item = queue.item(for: id) {
                                    kind = item.kind
                                }
                            },
                            onRemove: { id in
                                queue.remove(id: id)
                                imagePreviews.removeValue(forKey: id)
                                invalidatePendingConfirmation()
                                balanceShortfallMessage = nil
                            },
                            onRetryFailed: {
                                Task { await retryFailedItems() }
                            },
                            onClearCompleted: {
                                let removedIds = Set(queue.succeededItems.map(\.id))
                                queue.clearCompleted()
                                for id in removedIds {
                                    imagePreviews.removeValue(forKey: id)
                                }
                            },
                            onClearAll: {
                                clearQueue()
                            }
                        )
                    }
                    if let selectedItem, let validationError = selectedItem.validationError {
                        // Mirror cycle 1149: third ThemedInline
                        // adoption, one AssetUpload site only.
                        // Font/colourblind settled in s2071
                        // (host font param + preset accent), so
                        // .body passes through and neither
                        // regresses; error stays assertive via
                        // the adoption plan, no bottom action
                        // (parse error has no retry), and the
                        // identifier is preserved.
                        let plan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .error,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: validationError,
                            tone: plan.tone,
                            announcementOverride:
                                plan.announcementOverride,
                            font: .body
                        )
                        .accessibilityIdentifier(
                            "upload_parse_error")
                    } else if let selectedItem, let unsupportedFormat = selectedItem.unsupportedFormatMessage {
                        // Mirror cycle 1150: fifth ThemedInline
                        // adoption, one AssetUpload site only.
                        // Font/colourblind settled in s2071, so
                        // .body passes through; error stays
                        // assertive via the adoption plan, no
                        // bottom action (an unsupported format
                        // offers no retry), identifier kept.
                                                let plan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .error,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: unsupportedFormat,
                            tone: plan.tone,
                            announcementOverride:
                                plan.announcementOverride,
                            font: .body
                        )
                        .accessibilityIdentifier(
                            "upload_format_error")
                    }
                    if let balanceShortfallMessage {
                        // Session 2071: second ThemedInline
                        // host adoption, one AssetUpload
                        // site only. Incumbent .body font
                        // is passed through (host default
                        // is .subheadline) and the
                        // colourblind preset now rides the
                        // host, so neither regresses.
                        // Error stays assertive via the
                        // adoption plan; identifier kept.
                                                let plan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .error,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: balanceShortfallMessage,
                            tone: plan.tone,
                            announcementOverride:
                                plan.announcementOverride,
                            font: .body
                        )
                        .accessibilityIdentifier(
                            "upload_balance_shortfall_error")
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
                    if let selectedItem, let inspection = selectedItem.inspection {
                        NonMeshAssetInspectionCard(
                            inspection: inspection,
                            imagePreview: imagePreviews[selectedItem.id]
                        )
                    }
                    if let selectedItem, selectedItem.isBvhAnimation {
                        BvhAnimationSettingsCard(
                            options: selectedAnimationOptionsBinding,
                            disabled: uploading
                        )
                    }
                    UploadReceiptsCard(receipts: receipts)
                    uploadRow
                    if let statusNotice {
                        // Session 2072: fourth ThemedInline
                        // adoption, one AssetUpload site
                        // only -- the first status-role one.
                        // Status maps to neutral (never
                        // positive: a notice is not a
                        // success claim) and stays polite
                        // with no override, matching the
                        // incumbent. Font .body passes
                        // through (s2071 host parity), no
                        // bottom action, identifier kept.
                                                let plan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .status,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: statusNotice,
                            tone: plan.tone,
                            announcementOverride:
                                plan.announcementOverride,
                            font: .body
                        )
                        .accessibilityIdentifier(
                            "upload_status_notice")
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
                onPickBatch: { files in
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
                onPickBatch: { files in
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
        .sheet(isPresented: $showCameraCapture) {
            CameraTextureCaptureSheetView { pngData, fileName in
                errorText = nil
                kind = .image
                enqueuePickedFiles([(pngData, fileName)])
            }
        }
        .sheet(isPresented: $showMicRecorder) {
            MicSoundRecorderSheetView { wavData, fileName in
                errorText = nil
                kind = .sound
                enqueuePickedFiles([(wavData, fileName)])
            }
        }
        .onAppear {
            if !didEnqueueInitialFiles, !prequeuedFiles.isEmpty {
                didEnqueueInitialFiles = true
                enqueuePickedFiles(prequeuedFiles)
            }
        }
        .sheet(item: $pickingMeshTier) { target in
            DocumentPickerView(
                onBeginLoading: {
                    meshConfigError = nil
                },
                onPickBatch: { files in
                    pickingMeshTier = nil
                    guard let first = files.first else { return }
                    Task {
                        await attachMeshTierFile(
                            itemId: target.itemId,
                            tier: target.tier,
                            bytes: first.data,
                            fileName: first.fileName
                        )
                    }
                },
                onError: { message in
                    pickingMeshTier = nil
                    meshConfigError = message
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
                    if let mesh = currentMeshInspection, let glb = mesh.glbBytes {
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
            pendingBatchConfirmation?.summary.confirmationTitle ?? "Confirm Asset Upload",
            isPresented: Binding(
                get: { pendingBatchConfirmation != nil },
                set: { isPresented in
                    if !isPresented {
                        pendingBatchConfirmation = nil
                        queue.invalidateQuotes()
                    }
                }
            ),
            presenting: pendingBatchConfirmation
        ) { pending in
            Button(pending.summary.confirmationButtonLabel) {
                Task { await confirmPendingBatch(pending) }
            }
            Button(L10n.Common.cancel.localized(in: locale), role: .cancel) {
                pendingBatchConfirmation = nil
                queue.invalidateQuotes()
                statusNotice = "Upload cancelled — no L$ charged."
            }
        } message: { pending in
            Text(
                pending.summary.confirmationMessage(
                    singleAssetName: pending.items.count == 1 ? pending.items.first?.displayName : nil
                )
            )
        }
        .onChange(of: permModify) { _, _ in invalidatePendingConfirmation() }
        .onChange(of: permCopy) { _, _ in invalidatePendingConfirmation() }
        .onChange(of: permTransfer) { _, _ in invalidatePendingConfirmation() }
        .onChange(of: useCurrentFolder) { _, _ in invalidatePendingConfirmation() }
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
            if let selectedItem,
               AssetUploadLogic.shouldShowMeshPipelineCard(kind: selectedItem.kind, meshStage: selectedItem.meshStage) {
                ColladaToGltfPipelineCard(
                    mesh: currentMeshInspection,
                    stage: selectedItem.meshStage,
                    convertToYUp: $convertToYUp,
                    applyUnitScale: $applyUnitScale,
                    showGltfJson: $showGltfJson,
                    isPreparingGlbExport: isPreparingGlbExport,
                    meshQuote: selectedItem.meshQuote,
                    isCalculatingFee: quotingMeshItemId == selectedItem.id,
                    canCalculateFee: selectedItem.isReadyForGridUpload
                        && commerceInventoryStore.hasUploadCapability
                        && !uploading
                        && quotingMeshItemId == nil,
                    configError: meshConfigError,
                    onConvert: { Task { await runConversion(for: selectedItem.id) } },
                    onSaveGlb: { startGlbExport() },
                    onPickTierFile: { tier in
                        pickingMeshTier = MeshTierPickerTarget(itemId: selectedItem.id, tier: tier)
                    },
                    onClearTierFile: { tier in
                        clearMeshTierFile(itemId: selectedItem.id, tier: tier)
                    },
                    onSelectPhysicsMode: { mode in
                        updateMeshPhysicsMode(itemId: selectedItem.id, mode: mode)
                    },
                    onToggleSkinWeights: { enabled in
                        updateMeshSkinWeights(itemId: selectedItem.id, enabled: enabled)
                    },
                    onCalculateFee: {
                        Task { await requestMeshFeeQuote(for: selectedItem.id) }
                    }
                )
            }
            nameAndDescription
            permissionsRow
            folderRow
        }
    }

    private var rightPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let selectedItem {
                LabeledContent(L10n.Shell.Upload.file.key, value: selectedItem.fileName)
                LabeledContent(L10n.Shell.Common.size.key, value: AssetUploadLogic.formatByteSize(selectedItem.rawBytes.count))
                if selectedItem.kind == .mesh, selectedItem.meshStage == .colladaLoadedPendingConversion {
                    Text(L10n.Shell.Upload.tapConvertDaeGltf2.key)
                        .linkpointFont(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            if let balance = commerceInventoryStore.lindenBalance {
                LabeledContent(L10n.Shell.Upload.lindenBalance.key, value: "L$\(balance)")
                    .linkpointFont(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("upload_linden_balance")
            }
        }
    }

    private var capabilityPill: some View {
        HStack(spacing: 6) {
            Image(systemName: commerceInventoryStore.hasUploadCapability ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(
                    theme.statusChromeColor(
                        commerceInventoryStore.hasUploadCapability ? .positive : .warning,
                        colourblindPreset: colourblindPreset,
                        highContrast: highContrast
                    )
                )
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
                        .disabled(isLoadingFile || uploading)
                        .accessibilityIdentifier("upload_pick_photo_btn")

                    Button(L10n.Shell.LocalCapture.capturePhoto.key) { showCameraCapture = true }
                        .buttonStyle(.bordered)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .disabled(isLoadingFile || uploading)
                        .accessibilityIdentifier("upload_capture_photo_btn")
                }
                if kind == .sound {
                    Button(L10n.Shell.LocalCapture.recordSound.key) { showMicRecorder = true }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .disabled(isLoadingFile || uploading)
                        .accessibilityIdentifier("upload_record_sound_btn")
                }
                Button(queue.isEmpty ? (kind == .image ? "Pick Files…" : "Pick Files") : "Add More Files…") {
                    showDocumentPicker = true
                }
                .buttonStyle(.bordered)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .disabled(isLoadingFile || uploading)
                .accessibilityIdentifier("upload_pick_file_btn")
            }
            if isLoadingFile {
                AccessibleLoadingRow("Loading files…", font: .footnote)
                    .accessibilityIdentifier("upload_loading_file_indicator")
            }
        }
    }

    private var nameAndDescription: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Bevel per-field adoption
            // (session s2170): the asset
            // upload name well takes
            // the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // enabled forwarded from
            // the selection/uploading
            // disabled gate below),
            // host on the field control
            // inside the min-height frame,
            // caption label outside the
            // overlay, per field not to
            // the form. The s2063 gate
            // keeps non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // name binding, description
            // sibling and disabled gate
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Common.name.key,
                text: selectedNameBinding,
                accessibilityIdentifier: "upload_name_input",
                bevelEnabled: !(selectedItem == nil || uploading),
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .textFieldStyle(.roundedBorder)
            .disabled(selectedItem == nil || uploading)
            // Bevel per-field adoption
            // (mirror c1218): the asset
            // upload description well
            // takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // enabled forwarded from
            // the uploading disabled
            // gate), host on the field
            // control inside the
            // min-height frame, caption
            // label outside the overlay,
            // per field not to the form.
            // The s2063 gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // description binding, name
            // sibling and disabled gate
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Upload.description.key,
                text: selectedDescriptionBinding,
                accessibilityIdentifier: "upload_desc_input",
                bevelEnabled: !uploading,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .textFieldStyle(.roundedBorder)
            .disabled(uploading)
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button(L10n.Shell.Ui.upload.formatted(in: locale, ["v1": "\(uploadCostLabel)"])) {
                    Task { await runBatchUpload() }
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .disabled(
                    !queue.canSubmitPrimaryUpload
                        || uploading
                        || isLoadingFile
                        || quotingMeshItemId != nil
                        || !commerceInventoryStore.hasUploadCapability
                )
                .accessibilityIdentifier("upload_submit_btn")

                if queue.hasFailedItems, !uploading {
                    Button(
                        L10n.Shell.Upload.retryFailedCount.formatted(
                            in: locale,
                            ["count": "\(queue.failedItems.count)"]
                        )
                    ) {
                        Task { await retryFailedItems() }
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .disabled(isLoadingFile || !commerceInventoryStore.hasUploadCapability)
                    .accessibilityIdentifier("upload_retry_failed_btn")
                }
            }
            if uploading {
                AccessibleLoadingRow(batchProgressText ?? "Uploading assets…", font: .footnote)
                    .accessibilityIdentifier("upload_progress_indicator")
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
        balanceShortfallMessage = nil
    }

    private func invalidatePendingConfirmation() {
        pendingBatchConfirmation = nil
        queue.invalidateQuotes()
    }

    private func clearQueue() {
        loadTask?.cancel()
        loadTask = nil
        isLoadingFile = false
        glbExportTask?.cancel()
        glbExportTask = nil
        isPreparingGlbExport = false
        cleanupPreparedGlbExport()
        queue.clearAll()
        imagePreviews.removeAll()
        errorText = nil
        statusNotice = nil
        balanceShortfallMessage = nil
        showGltfJson = false
        pendingBatchConfirmation = nil
    }

    private func enqueuePickedFiles(_ files: [(Data, String)]) {
        loadTask?.cancel()
        loadTask = nil
        guard !files.isEmpty else {
            isLoadingFile = false
            return
        }
        errorText = nil
        statusNotice = nil
        balanceShortfallMessage = nil
        pendingBatchConfirmation = nil

        let mappedFiles = files.map { (data: $0.0, fileName: $0.1) }
        let insertedIds = queue.enqueue(
            files: mappedFiles,
            fallbackKind: kind,
            defaultDescription: defaultDescriptionText
                ?? UploadDefaultAndThumbnailAssetLabels
                .localized(in: locale)
                .defaultAssetDescription,
            replaceExisting: false
        )
        if let firstId = insertedIds.first, let firstItem = queue.item(for: firstId) {
            if queue.count == insertedIds.count {
                queue.select(id: firstId)
                kind = firstItem.kind
            }
        }

        let asyncTargets: [(id: UUID, kind: UploadAssetKind, fileName: String, data: Data, meshStage: MeshConversionStage)] = insertedIds.compactMap { id in
            guard let item = queue.item(for: id), !item.rawBytes.isEmpty else { return nil }
            if item.kind == .image {
                return (id, item.kind, item.fileName, item.rawBytes, item.meshStage)
            }
            if item.kind == .mesh, item.meshStage != .colladaLoadedPendingConversion {
                return (id, item.kind, item.fileName, item.rawBytes, item.meshStage)
            }
            return nil
        }

        guard !asyncTargets.isEmpty else {
            isLoadingFile = false
            return
        }

        isLoadingFile = true
        loadTask = Task {
            for target in asyncTargets {
                if Task.isCancelled { break }
                switch target.kind {
                case .image:
                    await prepareImageInspection(id: target.id, data: target.data, fileName: target.fileName)
                case .mesh:
                    await prepareDirectMesh(id: target.id, data: target.data, fileName: target.fileName)
                case .animation, .sound, .material, .text:
                    break
                }
            }
            await MainActor.run {
                guard !Task.isCancelled else { return }
                isLoadingFile = false
                loadTask = nil
            }
        }
    }

    private func prepareImageInspection(id: UUID, data: Data, fileName: String) async {
        // Session 1660: c832 labels adopted at the live decode
        // site, resolved at event time in the in-app locale.
        let labels = UploadDecodeAndTaskCopyLabels.localized(in: locale)
        let outcome: PreparedImageOutcome = await Task.detached(priority: .userInitiated) {
            if data.isEmpty {
                return .failed(labels.selectedFileEmpty)
            }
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
            return .failed(labels.decodeImageError(fileName: fileName))
        }.value

        await MainActor.run {
            guard !Task.isCancelled else { return }
            switch outcome {
            case let .decoded(preview, imageInspection):
                if let preview {
                    imagePreviews[id] = preview
                }
                queue.updateInspection(id: id, inspection: .image(imageInspection), validationError: nil)
            case let .failed(message):
                queue.updateInspection(id: id, inspection: nil, validationError: message)
            }
        }
    }

    private func prepareDirectMesh(id: UUID, data: Data, fileName: String) async {
        do {
            let prepared = try await Task.detached(priority: .userInitiated) {
                try AssetUploadLogic.prepareDirectGltfMesh(bytes: data, fileName: fileName)
            }.value
            await MainActor.run {
                guard !Task.isCancelled else { return }
                queue.updateInspection(
                    id: id,
                    inspection: .mesh(prepared),
                    meshStage: .directGltfReady,
                    validationError: nil
                )
            }
        } catch {
            await MainActor.run {
                guard !Task.isCancelled else { return }
                queue.updateInspection(
                    id: id,
                    inspection: nil,
                    meshStage: .conversionFailed,
                    validationError: error.localizedDescription
                )
            }
        }
    }

    private func startGlbExport() {
        #if canImport(UIKit)
            guard !isPreparingGlbExport else { return }
            guard let mesh = currentMeshInspection, let glb = mesh.glbBytes else { return }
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
                            AssetGlbExporter.scheduleCleanupTemporaryExport(at: fileURL)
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
        AssetGlbExporter.scheduleCleanupTemporaryExport(at: url)
    }

    private func runConversion(for itemId: UUID) async {
        guard let item = queue.item(for: itemId) else { return }
        await MainActor.run {
            queue.updateMeshStage(id: itemId, stage: .convertingColladaToGltf, validationError: nil)
            statusNotice = nil
        }
        let options = ColladaToGltfOptions(convertToYUp: convertToYUp, applyUnitScale: applyUnitScale)
        let gltfCache = renderingSettingsStore.backgroundCacheEngine?.gltfAssets
        do {
            let prepared = try await Task.detached {
                try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
                    daeBytes: item.rawBytes,
                    fileName: item.fileName,
                    options: options,
                    gltfCache: gltfCache
                )
            }.value
            await MainActor.run {
                queue.updateInspection(
                    id: itemId,
                    inspection: .mesh(prepared),
                    meshStage: .gltfReady,
                    validationError: nil
                )
                statusNotice = "Converted \(item.fileName) to glTF 2.0 — ready for grid upload."
            }
        } catch {
            await MainActor.run {
                queue.updateMeshStage(
                    id: itemId,
                    stage: .conversionFailed,
                    validationError: error.localizedDescription
                )
            }
        }
    }

    // MARK: - Mesh LOD, physics, rigging & live fee quote

    private func attachMeshTierFile(
        itemId: UUID,
        tier: MeshLodTier,
        bytes: Data,
        fileName: String
    ) async {
        do {
            let parsedTier = try await Task.detached(priority: .userInitiated) {
                try AssetUploadLogic.parseAuxiliaryMeshTier(bytes: bytes, fileName: fileName)
            }.value
            await MainActor.run {
                guard let item = queue.item(for: itemId),
                      case let .mesh(existing) = item.inspection else { return }
                var config = existing.configuration
                switch tier {
                case .medium: config.mediumLod = parsedTier
                case .low: config.lowLod = parsedTier
                case .lowest: config.lowestLod = parsedTier
                case .physics:
                    config.customPhysics = parsedTier
                    config.physicsMode = .customFile
                }
                applyMeshConfiguration(itemId: itemId, configuration: config)
            }
        } catch {
            await MainActor.run {
                meshConfigError = error.localizedDescription
            }
        }
    }

    private func clearMeshTierFile(itemId: UUID, tier: MeshLodTier) {
        guard let item = queue.item(for: itemId),
              case let .mesh(existing) = item.inspection else { return }
        var config = existing.configuration
        switch tier {
        case .medium: config.mediumLod = nil
        case .low: config.lowLod = nil
        case .lowest: config.lowestLod = nil
        case .physics:
            config.customPhysics = nil
            if config.physicsMode == .customFile {
                config.physicsMode = .none
            }
        }
        applyMeshConfiguration(itemId: itemId, configuration: config)
    }

    private func updateMeshPhysicsMode(itemId: UUID, mode: MeshPhysicsMode) {
        guard let item = queue.item(for: itemId),
              case let .mesh(existing) = item.inspection else { return }
        var config = existing.configuration
        config.physicsMode = mode
        applyMeshConfiguration(itemId: itemId, configuration: config)
    }

    private func updateMeshSkinWeights(itemId: UUID, enabled: Bool) {
        guard let item = queue.item(for: itemId),
              case let .mesh(existing) = item.inspection else { return }
        var config = existing.configuration
        config.includeSkinWeights = enabled && existing.parsedModel.hasRigging
        applyMeshConfiguration(itemId: itemId, configuration: config)
    }

    private func applyMeshConfiguration(itemId: UUID, configuration: MeshUploadConfiguration) {
        meshConfigError = nil
        errorText = nil
        statusNotice = nil
        invalidatePendingConfirmation()
        do {
            try queue.updateMeshConfiguration(id: itemId, configuration: configuration)
        } catch {
            meshConfigError = error.localizedDescription
        }
    }

    private func requestMeshFeeQuote(for itemId: UUID) async {
        guard let item = queue.item(for: itemId),
              item.kind == .mesh else { return }
        guard item.isReadyForGridUpload else {
            // Android 9db6023b: quoting a mesh whose
            // inspection is not a packaged mesh surfaces
            // this localized failure instead of silence.
            // A packaged-but-not-ready mesh (stage/GLB)
            // keeps the previous silent return.
            if case .mesh = item.inspection {
            } else {
                let message = UploadDecodeAndTaskCopyLabels
                    .localized(in: locale)
                    .meshPackagingIncomplete
                queue.markFailed(id: itemId, error: message)
                meshConfigError = message
            }
            return
        }
        quotingMeshItemId = itemId
        meshConfigError = nil
        errorText = nil
        statusNotice = nil
        balanceShortfallMessage = nil
        queue.markQuoting(id: itemId)
        defer {
            quotingMeshItemId = nil
        }

        let nextOwnerMask = AssetUploadLogic.nextOwnerPermissionsMask(
            modify: permModify,
            copy: permCopy,
            transfer: permTransfer
        )
        let targetFolderId = resolvedCurrentFolderId
        do {
            let quote = try await commerceInventoryStore.requestAssetUploadQuote(
                kind: item.kind,
                name: item.assetName,
                description: item.assetDescription,
                nextOwnerMask: nextOwnerMask,
                targetFolderId: targetFolderId,
                inspection: item.inspection,
                fileName: item.fileName,
                rawBytes: item.rawBytes
            )
            queue.markQuoted(id: itemId, uploadPrice: quote.uploadPrice, quote: quote)
            let feeText = quote.uploadPrice > 0 ? "L$\(quote.uploadPrice)" : "L$0 (Free)"
            statusNotice = "Server quoted \(feeText) for \(item.displayName) — review weights and tap Upload to confirm."
        } catch {
            queue.markFailed(id: itemId, error: error.localizedDescription)
            meshConfigError = error.localizedDescription
        }
    }

    // MARK: - Two-phase batch upload execution

    private func retryFailedItems() async {
        let resetIds = queue.resetFailedForRetry()
        guard !resetIds.isEmpty else { return }
        await runBatchUpload()
    }

    private func runBatchUpload() async {
        let candidates = queue.readyItems
        guard !candidates.isEmpty else { return }

        uploading = true
        errorText = nil
        statusNotice = nil
        balanceShortfallMessage = nil
        pendingBatchConfirmation = nil
        defer {
            uploading = false
            batchProgressText = nil
        }

        let nextOwnerMask = AssetUploadLogic.nextOwnerPermissionsMask(
            modify: permModify,
            copy: permCopy,
            transfer: permTransfer
        )
        let targetFolderId = resolvedCurrentFolderId

        var quotedItems: [PendingQuotedUploadItem] = []
        var failedQuoteCount = 0

        for (index, item) in candidates.enumerated() {
            do {
                let preparedPayload = try await prepareUploadPayload(for: item)
                let quote: NewFileAgentInventoryQuote
                if item.kind.requiresServerFeeQuote, let existingQuote = item.meshQuote {
                    quote = existingQuote
                } else {
                    batchProgressText = "Quoting \(index + 1) of \(candidates.count): \(item.displayName)…"
                    queue.markQuoting(id: item.id)
                    quote = try await commerceInventoryStore.requestAssetUploadQuote(
                        kind: item.kind,
                        name: item.assetName,
                        description: item.assetDescription,
                        nextOwnerMask: nextOwnerMask,
                        targetFolderId: targetFolderId,
                        inspection: item.inspection,
                        fileName: item.fileName,
                        rawBytes: item.rawBytes
                    )
                    queue.markQuoted(id: item.id, uploadPrice: quote.uploadPrice, quote: quote)
                }
                quotedItems.append(
                    PendingQuotedUploadItem(
                        id: item.id,
                        quote: quote,
                        payload: preparedPayload,
                        displayName: item.displayName,
                        fileName: item.fileName,
                        kind: item.kind,
                        expectedUploadCost: item.estimatedUploadCostLinden,
                        convertedFromCollada: item.convertedFromCollada
                    )
                )
            } catch {
                failedQuoteCount += 1
                queue.markFailed(id: item.id, error: error.localizedDescription)
            }
        }

        guard !quotedItems.isEmpty else {
            errorText = failedQuoteCount == 1
                ? "Upload quote failed — see item error in the queue."
                : "All \(failedQuoteCount) upload quotes failed — see item errors in the queue."
            return
        }

        let summary = AssetUploadQueueState.summarizeBatchQuotes(
            quotedItems: quotedItems.map { (quotedPrice: $0.quote.uploadPrice, expectedPrice: $0.expectedUploadCost) },
            failedQuoteCount: failedQuoteCount,
            lindenBalance: commerceInventoryStore.lindenBalance
        )

        if !summary.canProceedWithBalance {
            balanceShortfallMessage = summary.shortfallMessage
            queue.invalidateQuotes()
            return
        }

        let pending = PendingBatchUploadConfirmation(items: quotedItems, summary: summary)
        let containsMesh = quotedItems.contains { $0.kind.requiresServerFeeQuote }
        if summary.requiresConfirmation || containsMesh {
            pendingBatchConfirmation = pending
            statusNotice = quotedItems.count == 1
                ? "Server quoted L$\(summary.totalQuotedPrice) — confirm to complete upload."
                : "Server quoted L$\(summary.totalQuotedPrice) for \(quotedItems.count) assets — confirm to complete upload."
        } else {
            await completeConfirmedBatch(pending)
        }
    }

    private func confirmPendingBatch(_ pending: PendingBatchUploadConfirmation) async {
        pendingBatchConfirmation = nil
        uploading = true
        errorText = nil
        statusNotice = nil
        balanceShortfallMessage = nil
        defer {
            uploading = false
            batchProgressText = nil
        }
        await completeConfirmedBatch(pending)
    }

    private func completeConfirmedBatch(_ pending: PendingBatchUploadConfirmation) async {
        var succeededCount = 0
        var failedCount = 0

        for (index, item) in pending.items.enumerated() {
            batchProgressText = "Uploading \(index + 1) of \(pending.items.count): \(item.displayName)…"
            queue.markUploading(id: item.id)
            do {
                let completion = try await commerceInventoryStore.confirmAssetUpload(
                    quote: item.quote,
                    payload: item.payload
                )
                queue.markSucceeded(id: item.id, assetId: completion.assetId)
                let receipt = UploadedAssetReceipt(
                    kind: item.kind,
                    name: item.fileName,
                    assetId: completion.assetId,
                    convertedFromCollada: item.convertedFromCollada
                )
                receipts.insert(receipt, at: 0)
                succeededCount += 1
            } catch {
                failedCount += 1
                queue.markFailed(id: item.id, error: error.localizedDescription)
            }
        }

        if succeededCount > 0 {
            let batchReceipts = Array(receipts.prefix(succeededCount))
            onUploadCompleted?(batchReceipts)
        }

        if pending.items.count == 1, succeededCount == 1, let firstReceipt = receipts.first {
            statusNotice = "Uploaded \(firstReceipt.name) — \(firstReceipt.assetId.uuidString)"
        } else if failedCount == 0 {
            statusNotice = "Uploaded \(succeededCount) assets successfully."
        } else if succeededCount > 0 {
            statusNotice = "Uploaded \(succeededCount) of \(pending.items.count) assets. \(failedCount) failed — tap Retry Failed to try again."
        } else {
            errorText = "Upload failed for all \(failedCount) quoted assets — tap Retry Failed to try again."
        }
    }

    private func prepareUploadPayload(for item: AssetUploadQueueItem) async throws -> Data {
        let rawBytes = item.rawBytes
        switch item.kind {
        case .mesh:
            if case let .mesh(mesh) = item.inspection {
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
        case .animation:
            let fileName = item.fileName
            let options = item.animationOptions ?? BvhAnimationOptions()
            return try await Task.detached(priority: .userInitiated) {
                try AssetUploadLogic.prepareAnimationPayload(
                    bytes: rawBytes,
                    fileName: fileName,
                    options: options
                )
            }.value
        case .material, .text:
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

// MARK: - Bulk Upload Queue Card

private struct AssetUploadQueueCard: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.locale) private var locale
    let queue: AssetUploadQueueState
    let uploading: Bool
    let onSelect: (UUID) -> Void
    let onRemove: (UUID) -> Void
    let onRetryFailed: () -> Void
    let onClearCompleted: () -> Void
    let onClearAll: () -> Void

    private func itemSubtitle(for item: AssetUploadQueueItem) -> String {
        let cost = item.estimatedUploadCostLinden > 0 ? "L$\(item.estimatedUploadCostLinden)" : "Free"
        return "\(item.kind.shortLabel) · \(item.fileName) · \(cost)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                AccessibleSectionHeader(
                    queue.count == 1
                        ? "Upload Queue (1 item)"
                        : "Upload Queue (\(queue.count) items)"
                )
                Spacer()
                Text(
                    queue.estimatedTotalCostLinden > 0
                        ? "Est. L$\(queue.estimatedTotalCostLinden)"
                        : "Est. Free"
                )
                .linkpointFont(.callout)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("upload_queue_estimated_total")
            }

            ForEach(queue.items) { item in
                let isSelected = queue.selectedItem?.id == item.id
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Button {
                            onSelect(item.id)
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.displayName)
                                        .linkpointFont(.callout)
                                        .foregroundStyle(theme.scheme.onSurface.color)
                                        .lineLimit(1)
                                    Text(itemSubtitle(for: item))
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                AccessibleStatusBadge(
                                    label: statusLabel(for: item),
                                    tone: statusTone(for: item)
                                )
                            }
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("upload_queue_row_\(item.id.uuidString)")

                        if !uploading {
                            Button(role: .destructive) {
                                onRemove(item.id)
                            } label: {
                                Image(systemName: "trash")
                                    .accessibilityLabel(
                                        L10n.Shell.Upload.removeQueueItem.formatted(
                                            in: locale,
                                            ["name": item.displayName]
                                        )
                                    )
                            }
                            .buttonStyle(.borderless)
                            .frame(
                                minWidth: AccessibleControlsDefaults.minControlRowHeight,
                                minHeight: AccessibleControlsDefaults.minControlRowHeight
                            )
                            .accessibilityIdentifier("upload_queue_remove_\(item.id.uuidString)")
                        }
                    }

                    if let error = item.status.failureMessage ?? item.effectiveValidationError {
                        Text(error)
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    isSelected
                        ? theme.scheme.primaryContainer.color.opacity(0.35)
                        : theme.scheme.surfaceVariant.color.opacity(0.35),
                    in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                )
            }

            if !uploading {
                HStack(spacing: 12) {
                    if queue.hasFailedItems {
                        Button(L10n.Shell.Upload.retryFailed.key, action: onRetryFailed)
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    }
                    if queue.hasSucceededItems {
                        Button(L10n.Shell.Upload.clearUploaded.key, action: onClearCompleted)
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    }
                    if queue.count > 1 {
                        Button(L10n.Shell.Upload.clearQueue.key, role: .destructive, action: onClearAll)
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    }
                }
            }
        }
        .padding(12)
        .linkpointCardSurface()
        .accessibilityIdentifier("upload_queue_card")
    }

    private func statusLabel(for item: AssetUploadQueueItem) -> String {
        if item.effectiveValidationError != nil, !item.status.isTerminalSuccess {
            return "Invalid"
        }
        return item.status.label
    }

    private func statusTone(for item: AssetUploadQueueItem) -> StatusBadgeTone {
        if item.effectiveValidationError != nil, !item.status.isTerminalSuccess {
            return .error
        }
        switch item.status {
        case .ready:
            return item.isReadyForGridUpload ? .neutral : .warning
        case .quoting, .uploading:
            return .primary
        case .quoted:
            return .primary
        case .succeeded:
            return .positive
        case .failed:
            return .error
        }
    }
}

// MARK: - BVH Animation Upload Controls Card

private struct BvhAnimationSettingsCard: View {
    @Environment(\.locale) private var locale
    @Binding var options: BvhAnimationOptions
    let disabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AccessibleSectionHeader("BVH Animation Settings")

            Picker(L10n.Shell.Upload.priority.localized(in: locale), selection: $options.priority) {
                ForEach(BvhAnimationEncoder.minPriority ... BvhAnimationEncoder.maxPriority, id: \.self) { level in
                    Text(priorityLabel(for: level)).tag(level)
                }
            }
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .disabled(disabled)
            .accessibilityIdentifier("upload_bvh_priority_picker")

            AccessibleSwitchRow(
                title: L10n.Shell.Upload.loopAnimation.localized(in: locale),
                isOn: $options.loop,
                accessibilityIdentifier: "upload_bvh_loop_toggle"
            )
            .disabled(disabled)

            AccessibleLabeledSlider(
                label: L10n.Shell.Upload.loopInPercent.localized(in: locale),
                value: Binding(
                    get: { Double(options.loopInPercent) },
                    set: { newVal in
                        let clamped = Float(min(max(newVal, 0), 100))
                        options.loopInPercent = clamped
                        if options.loopOutPercent < clamped {
                            options.loopOutPercent = clamped
                        }
                    }
                ),
                range: 0 ... 100,
                step: 1,
                enabled: !disabled && options.loop,
                accessibilityIdentifier: "upload_bvh_loop_in_slider",
                formatValue: { "\(Int($0.rounded()))%" }
            )

            AccessibleLabeledSlider(
                label: L10n.Shell.Upload.loopOutPercent.localized(in: locale),
                value: Binding(
                    get: { Double(options.loopOutPercent) },
                    set: { newVal in
                        let clamped = Float(min(max(newVal, Double(options.loopInPercent)), 100))
                        options.loopOutPercent = clamped
                    }
                ),
                range: 0 ... 100,
                step: 1,
                enabled: !disabled && options.loop,
                accessibilityIdentifier: "upload_bvh_loop_out_slider",
                formatValue: { "\(Int($0.rounded()))%" }
            )

            AccessibleLabeledSlider(
                label: L10n.Shell.Upload.easeIn.localized(in: locale),
                value: Binding(
                    get: { Double(options.easeInSeconds) },
                    set: { options.easeInSeconds = Float(min(max($0, 0), 5)) }
                ),
                range: 0 ... 5,
                step: 0.1,
                unit: .seconds,
                enabled: !disabled,
                accessibilityIdentifier: "upload_bvh_ease_in_slider"
            )

            AccessibleLabeledSlider(
                label: L10n.Shell.Upload.easeOut.localized(in: locale),
                value: Binding(
                    get: { Double(options.easeOutSeconds) },
                    set: { options.easeOutSeconds = Float(min(max($0, 0), 5)) }
                ),
                range: 0 ... 5,
                step: 0.1,
                unit: .seconds,
                enabled: !disabled,
                accessibilityIdentifier: "upload_bvh_ease_out_slider"
            )

            Picker(L10n.Shell.Upload.handPose.localized(in: locale), selection: $options.handPose) {
                ForEach(BvhHandPose.allCases) { pose in
                    Text(pose.displayName).tag(pose)
                }
            }
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .disabled(disabled)
            .accessibilityIdentifier("upload_bvh_hand_pose_picker")

            Picker(L10n.Shell.Upload.expressionEmote.localized(in: locale), selection: $options.emote) {
                ForEach(BvhFacialExpression.allCases) { emote in
                    Text(emote.displayName).tag(emote)
                }
            }
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .disabled(disabled)
            .accessibilityIdentifier("upload_bvh_emote_picker")
        }
        .padding(12)
        .linkpointCardSurface()
        .accessibilityIdentifier("upload_bvh_settings_card")
    }

    private func priorityLabel(for level: Int) -> String {
        switch level {
        case 0: return "0 — Lowest"
        case 1: return "1 — Low"
        case 2: return "2 — Medium"
        case 3: return "3 — High"
        case 4: return "4 — Highest (Standard)"
        case 5: return "5 — Extended"
        case 6: return "6 — Maximum"
        default: return "\(level)"
        }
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

    /// Dispatches temporary GLB export removal onto a utility detached task so
    /// callers on `@MainActor` never block the UI thread on disk I/O.
    @discardableResult
    nonisolated static func scheduleCleanupTemporaryExport(at fileURL: URL) -> Task<Void, Never> {
        Task.detached(priority: .utility) {
            cleanupTemporaryExport(at: fileURL)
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
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    let mesh: AssetInspection.Mesh?
    let stage: MeshConversionStage
    @Binding var convertToYUp: Bool
    @Binding var applyUnitScale: Bool
    @Binding var showGltfJson: Bool
    var isPreparingGlbExport: Bool = false
    var meshQuote: NewFileAgentInventoryQuote?
    var isCalculatingFee: Bool = false
    var canCalculateFee: Bool = false
    var configError: String?
    let onConvert: () -> Void
    let onSaveGlb: () -> Void
    var onPickTierFile: ((MeshLodTier) -> Void)?
    var onClearTierFile: ((MeshLodTier) -> Void)?
    var onSelectPhysicsMode: ((MeshPhysicsMode) -> Void)?
    var onToggleSkinWeights: ((Bool) -> Void)?
    var onCalculateFee: (() -> Void)?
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
                        .foregroundStyle(theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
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
            if let mesh {
                Divider()
                lodTierPickersSection(mesh)
                Divider()
                physicsShapeSection(mesh)
                Divider()
                riggingSection(mesh)
                Divider()
                feeQuoteSection(mesh)
            }
            if let configError {
                // Session 2073: sixth and last ThemedInline
                // adoption in AssetUploadViews. Font .callout
                // passes through (s2071 host font param),
                // colourblind preset rides the host, error
                // stays assertive via the adoption plan, no
                // bottom action (config error offers no
                // retry), identifier preserved. No incumbent
                // AccessibleStatusBanner remains in this file.
                let plan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .error,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: configError,
                    tone: plan.tone,
                    announcementOverride:
                        plan.announcementOverride,
                    font: .callout
                )
                .accessibilityIdentifier(
                    "upload_mesh_config_error")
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

    private func lodTierPickersSection(_ mesh: AssetInspection.Mesh) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            AccessibleSectionHeader("Level of Detail (LOD)")
            ForEach([MeshLodTier.medium, MeshLodTier.low, MeshLodTier.lowest]) { tier in
                tierPickerRow(tier: tier, source: mesh.configuration.tierSource(for: tier))
            }
        }
    }

    private func physicsShapeSection(_ mesh: AssetInspection.Mesh) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            AccessibleSectionHeader("Physics Shape")
            Picker(
                L10n.Shell.Upload.meshPhysicsMode.localized(in: locale),
                selection: Binding(
                    get: { mesh.configuration.physicsMode },
                    set: { onSelectPhysicsMode?($0) }
                )
            ) {
                ForEach(MeshPhysicsMode.allCases) { mode in
                    Text(mode.displayLabel).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("upload_mesh_physics_mode_picker")

            tierPickerRow(
                tier: .physics,
                source: mesh.configuration.customPhysics
            )
            if mesh.configuration.physicsMode == .boundingBoxHull {
                Text(L10n.Shell.Upload.meshBoundingBoxHullHint.localized(in: locale))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func riggingSection(_ mesh: AssetInspection.Mesh) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            AccessibleSectionHeader("Rigging & Skin Weights")
            AccessibleSwitchRow(
                title: L10n.Shell.Upload.meshIncludeSkinWeights.localized(in: locale),
                isOn: Binding(
                    get: { mesh.configuration.includeSkinWeights },
                    set: { onToggleSkinWeights?($0) }
                ),
                accessibilityIdentifier: "upload_mesh_skin_weights_toggle"
            )
            .disabled(!mesh.parsedModel.hasRigging)
            if let skin = mesh.parsedModel.skin {
                Text(
                    L10n.Shell.Upload.meshJointsDetected.formatted(
                        in: locale,
                        ["count": "\(skin.jointNames.count)"]
                    )
                )
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text(L10n.Shell.Upload.meshNoJointWeights.localized(in: locale))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func feeQuoteSection(_ mesh: AssetInspection.Mesh) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            AccessibleSectionHeader("Upload Fee & Land Impact")
            LabeledContent(L10n.Shell.Upload.llmeshPayload.key, value: AssetUploadLogic.formatByteSize(mesh.llMeshBytes.count))
                .linkpointFont(.callout)
            if let quote = meshQuote {
                LabeledContent(
                    L10n.Shell.Upload.meshQuotedUploadFee.key,
                    value: quote.uploadPrice > 0 ? "L$\(quote.uploadPrice)" : "L$0 (Free)"
                )
                .linkpointFont(.callout)
                .accessibilityIdentifier("upload_mesh_quoted_fee")
                if let weights = quote.landImpactWeights {
                    if let download = weights.downloadWeight {
                        LabeledContent(L10n.Shell.Upload.meshDownloadWeight.key, value: String(format: "%.1f", download))
                            .linkpointFont(.callout)
                    }
                    if let physics = weights.physicsWeight {
                        LabeledContent(L10n.Shell.Upload.meshPhysicsWeight.key, value: String(format: "%.1f", physics))
                            .linkpointFont(.callout)
                    }
                    if let server = weights.serverWeight {
                        LabeledContent(L10n.Shell.Upload.meshServerWeight.key, value: String(format: "%.1f", server))
                            .linkpointFont(.callout)
                    }
                    LabeledContent(L10n.Shell.Upload.meshLandImpact.key, value: String(format: "%.1f", weights.landImpact))
                        .linkpointFont(.callout)
                        .accessibilityIdentifier("upload_mesh_land_impact")
                } else {
                    Text(L10n.Shell.Upload.meshQuoteWithoutWeights.localized(in: locale))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(L10n.Shell.Upload.meshCalculateFeeHint.localized(in: locale))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
            if isCalculatingFee {
                AccessibleLoadingRow("Calculating weights & fee…", font: .footnote)
            } else {
                Button(meshQuote == nil ? "Calculate Weights & Fee" : "Recalculate Weights & Fee") {
                    onCalculateFee?()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .disabled(!canCalculateFee)
                .accessibilityIdentifier("upload_mesh_calculate_fee_btn")
            }
        }
    }

    private func tierPickerRow(tier: MeshLodTier, source: MeshTierSource?) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tier.displayLabel)
                    .linkpointFont(.callout)
                Text(source?.fileName ?? "Not set")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(source == nil ? "Pick" : "Replace") {
                onPickTierFile?(tier)
            }
            .buttonStyle(.bordered)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("upload_mesh_pick_\(tier.rawValue)")
            if source != nil {
                Button(L10n.Common.clear.key) {
                    onClearTierFile?(tier)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityIdentifier("upload_mesh_clear_\(tier.rawValue)")
            }
        }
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
            .accessibilityValue(
                UploadPipelineStateLabels
                    .localized(in: locale)
                    .pillValue(active: active)
            )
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
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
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
                        .foregroundStyle(theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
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
        Text(warning)
            .linkpointFont(.callout)
            .foregroundStyle(theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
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
        let onPickBatch: ([(Data, String)]) -> Void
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
            Coordinator(onBeginLoading: onBeginLoading, onPickBatch: onPickBatch, onError: onError)
        }

        final class Coordinator: NSObject, PHPickerViewControllerDelegate {
            let onBeginLoading: () -> Void
            let onPickBatch: ([(Data, String)]) -> Void
            let onError: (String) -> Void

            init(
                onBeginLoading: @escaping () -> Void,
                onPickBatch: @escaping ([(Data, String)]) -> Void,
                onError: @escaping (String) -> Void
            ) {
                self.onBeginLoading = onBeginLoading
                self.onPickBatch = onPickBatch
                self.onError = onError
            }

            func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
                picker.dismiss(animated: true)
                guard !results.isEmpty else { return }
                onBeginLoading()

                let group = DispatchGroup()
                let lock = NSLock()
                var loaded: [(index: Int, data: Data, fileName: String)] = []
                var errors: [String] = []

                for (index, result) in results.enumerated() {
                    let provider = result.itemProvider
                    let fileName = provider.suggestedName ?? "image_\(index + 1)"
                    group.enter()
                    provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, error in
                        lock.lock()
                        if let error {
                            errors.append("Could not read selected photo \"\(fileName)\": \(error.localizedDescription)")
                        } else if let data {
                            loaded.append((index: index, data: data, fileName: fileName))
                        } else {
                            errors.append("Could not read selected photo \"\(fileName)\": no image data was returned.")
                        }
                        lock.unlock()
                        group.leave()
                    }
                }

                let onPickBatch = self.onPickBatch
                let onError = self.onError
                group.notify(queue: .main) {
                    let ordered = loaded.sorted { $0.index < $1.index }.map { ($0.data, $0.fileName) }
                    if !ordered.isEmpty {
                        onPickBatch(ordered)
                    }
                    if let firstError = errors.first {
                        if ordered.isEmpty {
                            onError(firstError)
                        } else {
                            onError("\(errors.count) photo(s) could not be read: \(firstError)")
                        }
                    }
                }
            }
        }
    }

    struct DocumentPickerView: UIViewControllerRepresentable {
        var onBeginLoading: () -> Void = {}
        let onPickBatch: ([(Data, String)]) -> Void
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
            Coordinator(onBeginLoading: onBeginLoading, onPickBatch: onPickBatch, onError: onError)
        }

        final class Coordinator: NSObject, UIDocumentPickerDelegate {
            let onBeginLoading: () -> Void
            let onPickBatch: ([(Data, String)]) -> Void
            let onError: (String) -> Void

            init(
                onBeginLoading: @escaping () -> Void,
                onPickBatch: @escaping ([(Data, String)]) -> Void,
                onError: @escaping (String) -> Void
            ) {
                self.onBeginLoading = onBeginLoading
                self.onPickBatch = onPickBatch
                self.onError = onError
            }

            func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
                guard !urls.isEmpty else { return }
                let onPickBatch = self.onPickBatch
                let onError = self.onError
                onBeginLoading()
                Task { @MainActor in
                    let result = await Task.detached(priority: .userInitiated) {
                        var loaded: [(Data, String)] = []
                        var errors: [String] = []
                        for url in urls {
                            let fileName = url.lastPathComponent
                            do {
                                let data = try Data(contentsOf: url)
                                loaded.append((data, fileName))
                            } catch {
                                errors.append(
                                    UploadDecodeAndTaskCopyLabels
                                        .localized(in: Locale.current)
                                        .openImageError(fileName: fileName)
                                        + " (\(error.localizedDescription))"
                                )
                            }
                        }
                        return (loaded, errors)
                    }.value
                    if !result.0.isEmpty {
                        onPickBatch(result.0)
                    }
                    if let firstError = result.1.first {
                        onError(firstError)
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
        onPickBatch: @escaping ([(Data, String)]) -> Void,
        onError: @escaping (String) -> Void
    ) {
        guard !urls.isEmpty else { return }
        onBeginLoading()
        Task { @MainActor in
            let result = await Task.detached(priority: .userInitiated) {
                var loaded: [(Data, String)] = []
                var errors: [String] = []
                for url in urls {
                    let fileName = url.lastPathComponent
                    do {
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        let data = try Data(contentsOf: url)
                        loaded.append((data, fileName))
                    } catch {
                        errors.append(
                            UploadDecodeAndTaskCopyLabels
                                .localized(in: Locale.current)
                                .openImageError(fileName: fileName)
                                + " (\(error.localizedDescription))"
                        )
                    }
                }
                return (loaded, errors)
            }.value
            if !result.0.isEmpty {
                onPickBatch(result.0)
            }
            if let firstError = result.1.first {
                onError(firstError)
            }
        }
    }

    private func reportPickerFailure(
        _ error: Error,
        onError: (String) -> Void,
        message: String = "Could not read selected files"
    ) {
        guard DocumentPickerFailurePolicy
            .shouldSurfaceError(
                for: DocumentPickerFailurePolicy
                    .outcome(for: error)
            )
        else { return }
        onError("\(message): \(error.localizedDescription)")
    }

    struct PhotoPickerView: View {
        var onBeginLoading: () -> Void = {}
        let onPickBatch: ([(Data, String)]) -> Void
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
                    case .success(let urls):
                        readPickedFiles(urls, onBeginLoading: onBeginLoading, onPickBatch: onPickBatch, onError: onError)
                    case .failure(let error):
                        reportPickerFailure(error, onError: onError)
                    }
                }
        }
    }

    struct DocumentPickerView: View {
        var onBeginLoading: () -> Void = {}
        let onPickBatch: ([(Data, String)]) -> Void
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
                    case .success(let urls):
                        readPickedFiles(urls, onBeginLoading: onBeginLoading, onPickBatch: onPickBatch, onError: onError)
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
                        // s1996: an export write failure is
                        // not a read failure; cancel stays
                        // silent via the c1095 policy.
                        reportPickerFailure(
                            error,
                            onError: onError,
                            message: "Could not save exported file"
                        )
                    }
                }
        }
    }
#endif

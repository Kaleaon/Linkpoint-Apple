// Linkpoint for iOS — inventory shopping tools: SwiftUI views (mirror cycle 342).
//
// The three views from Android `InventoryShoppingToolsUi.kt`
// (a60b1d1c, blob e9572564…): the inline zoomable J2K texture
// preview, the create/edit notecard editor, and the unpack
// progress banner — translated to iOS parameters (single-window
// phone/tablet, safe areas, touch input, 44pt minimum targets,
// MagnificationGesture + DragGesture for pinch/pan, ShareLink /
// UIPasteboard for copy). Strings, test identifiers, zoom/pan
// clamps and state rules are verbatim from Android; the pure
// logic lives in InventoryShoppingTools.swift.
//
// D342.3: the texture preview loads through a caller-supplied
// `loadImage` closure because no J2K fetch source exists on iOS
// yet (SharedTextureStreamer TextureFetchSource pending). Until
// one lands, the InventoryView patch supplies a loader that
// returns `.noFetchSource` and the dialog shows its error state
// with Retry — exactly Android's error path, never a fake image.

import SwiftUI

// MARK: - Texture preview

/// One decoded texture preview frame: the upright CGImage plus
/// the dimensions/alpha the info line renders.
struct TexturePreviewImage {
    let cgImage: CGImage
    let width: Int
    let height: Int
    let hasAlpha: Bool
}

/// Why a texture preview load failed. The descriptions are the
/// Android error strings, verbatim where Android has one.
enum TexturePreviewLoadError: LocalizedError {
    case noAssetId
    case noFetchSource
    case emptyBuffer
    case underlying(Error)

    var errorDescription: String? {
        switch self {
        case .noAssetId: return "This texture item has no asset UUID."
        case .noFetchSource:
            return "No texture fetch source on iOS yet — the J2K fetch source is pending."
        case .emptyBuffer: return "Texture image buffer was empty."
        case .underlying(let error): return error.localizedDescription
        }
    }
}

/// Inline zoomable texture preview modal for Inventory texture
/// items (`assetType == 0`). 1x / 2x / 4x presets, pinch/pan
/// zoom, transparency toggle, UUID copy — Android's dialog in
/// iOS parameters.
struct InventoryTexturePreviewView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    let item: InventoryItemInfo
    /// Loads one decoded preview frame for an asset id. D342.3:
    /// no live implementation exists yet; the caller supplies a
    /// closure that reports `.noFetchSource` until one lands.
    let loadImage: (UUID) async -> Result<TexturePreviewImage, Error>
    let onDismiss: () -> Void

    @State private var reloadNonce = 0
    @State private var loading = true
    @State private var error: String?
    @State private var preview: TexturePreviewImage?
    @State private var showCheckerboard = true
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @GestureState private var magnify: CGFloat = 1
    @GestureState private var drag: CGSize = .zero
    @State private var copiedNotice = false

    private var displayZoom: CGFloat {
        TexturePixelConversion.clampedZoom(zoom * magnify)
    }

    private var displayPan: CGSize {
        guard displayZoom > 1.01 else { return .zero }
        return CGSize(width: pan.width + drag.width, height: pan.height + drag.height)
    }

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                if showCheckerboard && preview != nil {
                    Canvas { context, size in
                        let cell: CGFloat = 14
                        let cols = Int(size.width / cell) + 1
                        let rows = Int(size.height / cell) + 1
                        for r in 0 ..< rows {
                            for c in 0 ..< cols {
                                let rect = CGRect(
                                    x: CGFloat(c) * cell, y: CGFloat(r) * cell,
                                    width: cell, height: cell
                                )
                                context.fill(
                                    Path(rect),
                                    with: .color((r + c) % 2 == 0
                                        ? theme.scheme.background.color
                                        : theme.scheme.surface.color)
                                )
                            }
                        }
                    }
                    .accessibilityHidden(true)
                }
                if loading {
                    AccessibleLoadingStateView("Decoding J2K texture…")
                } else if let error {
                    VStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                        Text(error)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }
                    .padding(16)
                } else if let preview {
                    PlatformBridge.swiftUIImage(cgImage: preview.cgImage)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(displayZoom)
                        .offset(displayPan)
                        .accessibilityLabel(
                            AccessibleControlsDefaults.texturePreviewAccessibilityLabel(
                                name: item.name,
                                width: preview.width,
                                height: preview.height,
                                hasAlpha: preview.hasAlpha,
                                zoom: displayZoom
                            )
                        )
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 260)
            .linkpointCardSurface(cornerRadius: 12)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .linkpointFocusableSurface(shape: RoundedRectangle(cornerRadius: 12))
            .gesture(
                MagnificationGesture()
                    .updating($magnify) { value, state, _ in state = value }
                    .onEnded { value in
                        zoom = TexturePixelConversion.clampedZoom(zoom * value)
                        if zoom <= 1.01 { pan = .zero }
                    }
            )
            .simultaneousGesture(
                DragGesture()
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        pan = TexturePixelConversion.clampedPan(
                            zoom: displayZoom, pan: pan, change: value.translation
                        )
                    }
            )

            if let preview {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach([1.0, 2.0, 4.0], id: \.self) { preset in
                            Button {
                                zoom = preset
                                if preset == 1 { pan = .zero }
                            } label: {
                                Text("\(Int(preset))x")
                                    .frame(
                                        minWidth: AccessibleControlsDefaults.minControlRowHeight,
                                        minHeight: AccessibleControlsDefaults.minControlRowHeight
                                    )
                            }
                            .buttonStyle(.bordered)
                            .linkpointTouchTarget()
                            .tint(abs(displayZoom - preset) < 0.25 ? .accentColor : .secondary)
                            .accessibilityLabel(L10n.Shell.Ui.zoomX.formatted(in: locale, ["v1": "\(Int(preset))"]))
                            .accessibilityIdentifier("texture_preview_zoom_\(Int(preset))x")
                        }
                        Button {
                            showCheckerboard.toggle()
                        } label: {
                            Label(L10n.Shell.Inventory.alpha.key, systemImage: "grid")
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        }
                        .buttonStyle(.bordered)
                        .linkpointTouchTarget()
                        .tint(showCheckerboard ? .accentColor : .secondary)
                        .accessibilityIdentifier("texture_preview_checkerboard_toggle")
                    }
                }
                if displayZoom > 1.01 {
                    AccessibleDirectionalPanBar(
                        accessibilityIdPrefix: "texture_preview_pan",
                        resetTitle: "Center",
                        resetSystemImage: "arrow.counterclockwise",
                        resetAccessibilityLabel: "Center texture preview",
                        onPan: { direction in
                            pan = AccessibleControlsDefaults.texturePanOffset(
                                zoom: displayZoom,
                                currentPan: pan,
                                direction: direction
                            )
                            return "Panned texture \(direction.defaultTitle.lowercased())"
                        },
                        onReset: {
                            pan = .zero
                            return "Centered texture preview"
                        }
                    )
                }
                Text(TexturePixelConversion.infoLine(
                    width: preview.width, height: preview.height, hasAlpha: preview.hasAlpha
                ))
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let assetId = item.assetId {
                HStack(spacing: 6) {
                    Text(assetId.uuidString)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                    Button {
                        PlatformBridge.copyToClipboard(assetId.uuidString)
                        copiedNotice = true
                    } label: {
                        Label(copiedNotice ? "Copied" : "Copy UUID", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                    .accessibilityIdentifier("texture_preview_copy_uuid")
                }
            }
            Spacer()
        }
        .padding()
        .toolbar {
            if error != nil && !loading && item.assetId != nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        reloadNonce += 1
                    } label: {
                        Label(L10n.Common.retry.key, systemImage: "arrow.clockwise")
                    }
                    .accessibilityIdentifier("texture_preview_retry")
                }
            }
        }
        .accessibilityIdentifier("inventory_texture_preview_dialog")
        .task(id: "\(item.assetId?.uuidString ?? "none")-\(reloadNonce)") {
            await loadPreview()
        }
        .linkpointSheetChrome(
            title: item.name,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction,
            onDismiss: onDismiss
        )
    }

    private func loadPreview() async {
        guard let assetId = item.assetId else {
            loading = false
            error = TexturePreviewLoadError.noAssetId.localizedDescription
            preview = nil
            return
        }
        loading = true
        error = nil
        preview = nil
        zoom = 1
        pan = .zero
        switch await loadImage(assetId) {
        case .success(let image):
            preview = image
        case .failure(let failure):
            error = failure.localizedDescription
        }
        loading = false
    }
}

// MARK: - Notecard editor

/// Create or edit an Inventory notecard. Android's dialog in iOS
/// parameters: title field only when creating, UTF-8 byte count,
/// dirty label, save disabled while saving or with a blank title
/// on create. The save itself is `onSave` — D342.4, the live save
/// needs the base verbs, so the staged bridge reports the honest
/// pending error through this dialog's error line.
struct NotecardEditorView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    let mode: NotecardEditMode
    let draftStore: NotecardDraftStore
    let onSave: (String, String, NotecardEmbeddedItemsPolicy.EditContext?, [UInt8]?) async throws -> Void
    let onSaved: (String) -> Void
    let onDismiss: () -> Void
    var onOpenEmbeddedItem: ((NotecardEmbeddedItem) -> Void)?
    var onCopyEmbeddedItem: ((NotecardEmbeddedItem) async -> Result<String, Error>)?

    @State private var title: String
    @State private var bodyText: String
    @State private var embeddedItems: [NotecardEmbeddedItem]
    @State private var attachmentsModified = false
    @State private var showAttachItemPicker = false
    @State private var copyingItemId: String?
    @State private var embeddedStatusMessage: String?
    @State private var embeddedStatusIsError = false
    @State private var saving = false
    @State private var deferredSavePending = false
    @State private var error: String?
    @State private var confirmDiscardChanges = false
    @State private var draftRestored = false
    @State private var draftCleared = false
    @State private var didCheckDraft = false
    @State private var draftSaveTask: Task<Void, Never>?

    private static let draftDebounceMilliseconds: Int = 500

    init(
        mode: NotecardEditMode,
        draftStore: NotecardDraftStore = .shared,
        onSave: @escaping (String, String, NotecardEmbeddedItemsPolicy.EditContext?, [UInt8]?) async throws -> Void,
        onSaved: @escaping (String) -> Void,
        onDismiss: @escaping () -> Void,
        onOpenEmbeddedItem: ((NotecardEmbeddedItem) -> Void)? = nil,
        onCopyEmbeddedItem: ((NotecardEmbeddedItem) async -> Result<String, Error>)? = nil
    ) {
        self.mode = mode
        self.draftStore = draftStore
        self.onSave = onSave
        self.onSaved = onSaved
        self.onDismiss = onDismiss
        self.onOpenEmbeddedItem = onOpenEmbeddedItem
        self.onCopyEmbeddedItem = onCopyEmbeddedItem
        _title = State(initialValue: mode.defaultTitle)
        _bodyText = State(initialValue: mode.initialBody)
        _embeddedItems = State(initialValue: mode.editContext?.embeddedItems ?? [])
    }

    private var connectionState: SimulatorConnectionGatePolicy.ConnectionState {
        LSLEditorRules.connectionState(from: lifecycleStore.state)
    }

    private var sceneActivity: SimulatorConnectionGatePolicy.SceneActivity {
        LSLEditorRules.sceneActivity(
            isForegroundActive: lifecycleStore.isSceneForegroundActive && scenePhase == .active
        )
    }

    private var connectionBanner: SimulatorConnectionGatePolicy.Banner? {
        SimulatorConnectionGatePolicy.banner(state: connectionState, scene: sceneActivity)
    }

    private var hasUnreadableEmbeddedSection: Bool {
        guard let context = mode.editContext else { return false }
        return context.embeddedSectionPresent && context.embeddedItemsBlock == nil
    }

    private var canEditAttachments: Bool {
        (mode.isCreate || mode.canOwnerModify) && !hasUnreadableEmbeddedSection
    }

    private var embeddedItemsBlock: [UInt8]? {
        if attachmentsModified {
            return NotecardParser.encodeEmbeddedItemsBlock(embeddedItems)
        }
        return mode.editContext?.embeddedItemsBlock
    }

    private var serializedByteCount: Int {
        NotecardEditorRules.serializedByteCount(
            bodyText,
            embeddedItemsBlock: embeddedItemsBlock
        )
    }

    private var isOverLimit: Bool {
        NotecardEditorRules.isSerializedPayloadOverLimit(
            bodyText,
            embeddedItemsBlock: embeddedItemsBlock
        )
    }

    private var overLimitBy: Int {
        NotecardEditorRules.serializedPayloadOverLimitBy(
            bodyText,
            embeddedItemsBlock: embeddedItemsBlock
        )
    }

    private var isDirty: Bool {
        NotecardEditorRules.isDirty(
            isCreate: mode.isCreate,
            body: bodyText,
            initialBody: mode.initialBody,
            attachmentsModified: attachmentsModified
        )
    }

    private var canSave: Bool {
        NotecardEditorRules.canSave(
            isCreate: mode.isCreate,
            title: title,
            saving: saving,
            body: bodyText,
            embeddedItemsBlock: embeddedItemsBlock,
            canOwnerModify: mode.canOwnerModify,
            connectionState: connectionState,
            scene: sceneActivity
        )
    }

    private var editorTitle: String {
        if mode.isCreate {
            return L10n.Shell.Inventory.notecardNewTitle.localized(in: locale)
        }
        return L10n.Shell.Inventory.notecardEditTitle.formatted(
            in: locale,
            ["title": mode.defaultTitle]
        )
    }

    private var saveDisabledHint: String? {
        guard !canSave else { return nil }
        if !mode.isCreate && !mode.canOwnerModify {
            return L10n.Shell.Inventory.notecardNoModifyNotice.localized(in: locale)
        }
        if isOverLimit {
            return L10n.Shell.Inventory.notecardPayloadOverLimit.formatted(
                in: locale,
                [
                    "limit": "\(NotecardEditorRules.maxBodyBytes)",
                    "overBy": "\(overLimitBy)",
                ]
            )
        }
        if let banner = connectionBanner {
            return localizedBannerText(banner)
        }
        return SimulatorConnectionGatePolicy.disabledHint(
            kind: .simulatorMutating,
            state: connectionState,
            scene: sceneActivity
        )
    }

    private var embeddedItemsNotice: String? {
        guard !attachmentsModified, let context = mode.editContext else { return nil }
        return NotecardEmbeddedItemsPolicy.notice(
            embeddedItemCount: context.embeddedItemCount,
            hasEmbeddedBlock: context.embeddedItemsBlock != nil
        )
    }

    private func attachInventoryItem(_ item: InventoryItemInfo) {
        switch NotecardEmbeddedItemsPolicy.attachEligibility(for: item) {
        case .ineligible(let reason):
            embeddedStatusMessage = reason
            embeddedStatusIsError = true
            return
        case .eligible:
            break
        }
        if embeddedItems.contains(where: { $0.itemId == item.id }) {
            embeddedStatusMessage = "\"\(item.name)\" is already attached."
            embeddedStatusIsError = true
            return
        }
        let nextIndex = embeddedItems.count
        embeddedItems.append(NotecardEmbeddedItem(from: item, extCharIndex: nextIndex))
        attachmentsModified = true
        embeddedStatusMessage = "Attached \"\(item.name)\"."
        embeddedStatusIsError = false
    }

    private func removeEmbeddedItem(_ target: NotecardEmbeddedItem) {
        embeddedItems.removeAll { $0.id == target.id }
        embeddedItems = embeddedItems.enumerated().map { index, item in
            var copy = item
            copy.extCharIndex = index
            return copy
        }
        attachmentsModified = true
        embeddedStatusMessage = "Removed \"\(target.name)\"."
        embeddedStatusIsError = false
    }

    private func copyEmbeddedItem(_ item: NotecardEmbeddedItem) {
        guard let onCopyEmbeddedItem else { return }
        copyingItemId = item.id
        embeddedStatusMessage = nil
        embeddedStatusIsError = false
        Task { @MainActor in
            let result = await onCopyEmbeddedItem(item)
            copyingItemId = nil
            switch result {
            case .success(let message):
                embeddedStatusMessage = message
                embeddedStatusIsError = false
            case .failure(let err):
                embeddedStatusMessage = err.localizedDescription
                embeddedStatusIsError = true
            }
        }
    }

    private func localizedBannerText(_ banner: SimulatorConnectionGatePolicy.Banner) -> String {
        let localized = AppLocalization.string(banner.localizationKey, locale: locale)
        if localized.isEmpty || localized == banner.localizationKey {
            return banner.fallbackText
        }
        return localized
    }

    private func restoreDraftIfAvailable() {
        guard !didCheckDraft else { return }
        didCheckDraft = true
        guard let account = lifecycleStore.activeDraftAccount,
              let draft = draftStore.load(
                  for: mode.draftKey,
                  gridKey: account.gridKey,
                  accountName: account.name
              ),
              draft.hasMeaningfulChanges(
                  isCreate: mode.isCreate,
                  defaultTitle: mode.defaultTitle,
                  initialBody: mode.initialBody
              )
        else {
            return
        }
        if mode.isCreate {
            title = draft.title
        }
        bodyText = draft.bodyText
        draftRestored = true
    }

    private func scheduleDraftSave() {
        draftCleared = false
        draftSaveTask?.cancel()
        draftSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(Self.draftDebounceMilliseconds))
            guard !Task.isCancelled else { return }
            persistDraftIfNeeded()
        }
    }

    private func persistDraftIfNeeded() {
        guard !draftCleared, let account = lifecycleStore.activeDraftAccount else {
            return
        }
        let draft = NotecardDraft(
            key: mode.draftKey,
            title: title,
            bodyText: bodyText
        )
        if draft.hasMeaningfulChanges(
            isCreate: mode.isCreate,
            defaultTitle: mode.defaultTitle,
            initialBody: mode.initialBody
        ) {
            draftStore.save(
                draft,
                for: mode.draftKey,
                gridKey: account.gridKey,
                accountName: account.name
            )
        } else {
            draftStore.clear(
                for: mode.draftKey,
                gridKey: account.gridKey,
                accountName: account.name
            )
        }
    }

    private func clearDraftAndMarkCleared() {
        draftSaveTask?.cancel()
        draftSaveTask = nil
        draftCleared = true
        draftRestored = false
        guard let account = lifecycleStore.activeDraftAccount else { return }
        draftStore.clear(
            for: mode.draftKey,
            gridKey: account.gridKey,
            accountName: account.name
        )
    }

    private func discardRestoredDraft() {
        draftSaveTask?.cancel()
        draftSaveTask = nil
        title = mode.defaultTitle
        bodyText = mode.initialBody
        draftRestored = false
        guard let account = lifecycleStore.activeDraftAccount else { return }
        draftStore.clear(
            for: mode.draftKey,
            gridKey: account.gridKey,
            accountName: account.name
        )
    }

    private func performSave() {
        Task {
            saving = true
            error = nil
            do {
                let updatedContext: NotecardEmbeddedItemsPolicy.EditContext?
                let createBlock: [UInt8]?
                if mode.isCreate {
                    updatedContext = nil
                    createBlock = attachmentsModified && !embeddedItems.isEmpty
                        ? NotecardParser.encodeEmbeddedItemsBlock(embeddedItems)
                        : nil
                } else {
                    createBlock = nil
                    if attachmentsModified {
                        if let existing = mode.editContext {
                            updatedContext = existing.withUpdatedAttachments(embeddedItems)
                        } else if case .edit(let item, _, _) = mode {
                            let base = NotecardEmbeddedItemsPolicy.EditContext(
                                itemId: item.id.uuidString,
                                embeddedItemsBlock: nil,
                                embeddedItemCount: 0,
                                embeddedSectionPresent: false,
                                embeddedItems: [],
                                attachmentsModified: false
                            )
                            updatedContext = base.withUpdatedAttachments(embeddedItems)
                        } else {
                            updatedContext = nil
                        }
                    } else {
                        updatedContext = mode.editContext
                    }
                }
                try await onSave(title, bodyText, updatedContext, createBlock)
                saving = false
                clearDraftAndMarkCleared()
                onSaved(bodyText)
            } catch {
                saving = false
                self.error = error.localizedDescription
            }
        }
    }

    private func statusNoticeBanner(_ text: String, tint: Color) -> some View {
        Text(text)
            .linkpointFont(.footnote)
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .linkpointPoliteStatus(text)
    }

    var body: some View {
        VStack(spacing: 8) {
            if let banner = connectionBanner {
                statusNoticeBanner(localizedBannerText(banner), tint: .orange)
                    .accessibilityIdentifier("notecard_editor_connection_banner")
            }
            if !mode.isCreate && !mode.canOwnerModify {
                statusNoticeBanner(
                    L10n.Shell.Inventory.notecardNoModifyNotice.localized(in: locale),
                    tint: .secondary
                )
                .accessibilityIdentifier("notecard_editor_readonly_banner")
            }
            if draftRestored {
                let restoredMessage = L10n.Shell.Inventory.notecardDraftRestored.localized(in: locale)
                HStack(spacing: 8) {
                    Text(restoredMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(L10n.Shell.Inventory.notecardDiscardDraft.key, role: .destructive) {
                        discardRestoredDraft()
                    }
                    .linkpointFont(.footnote)
                    .buttonStyle(.borderless)
                    .frame(minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt))
                    .disabled(saving)
                    .accessibilityIdentifier("notecard_editor_discard_draft_button")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                .linkpointPoliteStatus(restoredMessage)
                .accessibilityIdentifier("notecard_editor_draft_restored_banner")
            }
            if mode.isCreate {
                AccessibleLabeledTextField(
                    L10n.Shell.Inventory.notecardTitle.key,
                    text: $title,
                    accessibilityIdentifier: "notecard_editor_title_input"
                )
                .textFieldStyle(.roundedBorder)
                .disabled(saving)
            }
            if !embeddedItems.isEmpty || embeddedItemsNotice != nil || canEditAttachments {
                NotecardEmbeddedItemsTrayView(
                    items: embeddedItems,
                    preservedNotice: embeddedItemsNotice,
                    canCopyToInventory: !mode.isCreate && onCopyEmbeddedItem != nil,
                    canEditAttachments: canEditAttachments,
                    isBusy: saving,
                    maxScrollHeight: 168,
                    copyingItemId: copyingItemId,
                    statusMessage: embeddedStatusMessage,
                    statusIsError: embeddedStatusIsError,
                    onOpenItem: onOpenEmbeddedItem,
                    onCopyItem: onCopyEmbeddedItem != nil ? { copyEmbeddedItem($0) } : nil,
                    onAttachTap: canEditAttachments ? { showAttachItemPicker = true } : nil,
                    onRemoveItem: canEditAttachments ? { removeEmbeddedItem($0) } : nil
                )
            }
            TextEditor(text: $bodyText)
                .linkpointFont(.body)
                .frame(minHeight: 180)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(.separator, lineWidth: 1)
                }
                .disabled(saving)
                .accessibilityIdentifier("notecard_editor_body_input")
            HStack {
                Text(
                    L10n.Shell.Inventory.notecardBytesCounter.formatted(
                        in: locale,
                        [
                            "count": "\(serializedByteCount)",
                            "limit": "\(NotecardEditorRules.maxBodyBytes)",
                        ]
                    )
                )
                .linkpointFont(.caption)
                .foregroundStyle(isOverLimit ? .red : .secondary)
                .accessibilityIdentifier("notecard_editor_size_counter")
                Spacer()
                if isDirty {
                    Text(
                        mode.isCreate
                            ? L10n.Shell.Inventory.notecardReadyToCreate.key
                            : L10n.Shell.Inventory.notecardUnsavedChanges.key
                    )
                    .linkpointFont(.caption)
                    .foregroundStyle(Color.accentColor)
                }
            }
            if isOverLimit {
                let overLimitMessage = L10n.Shell.Inventory.notecardPayloadOverLimit.formatted(
                    in: locale,
                    [
                        "limit": "\(NotecardEditorRules.maxBodyBytes)",
                        "overBy": "\(overLimitBy)",
                    ]
                )
                Text(overLimitMessage)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .linkpointPoliteStatus(overLimitMessage)
                    .accessibilityIdentifier("notecard_editor_too_large")
            }
            if let error {
                Text(error)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .linkpointPoliteStatus(error)
            }
            Spacer()
        }
        .padding()
        .navigationTitle(editorTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) {
                    guard !saving else { return }
                    deferredSavePending = false
                    if NotecardEditorRules.shouldConfirmDiscard(
                        isCreate: mode.isCreate,
                        body: bodyText,
                        initialBody: mode.initialBody,
                        attachmentsModified: attachmentsModified
                    ) {
                        confirmDiscardChanges = true
                    } else {
                        clearDraftAndMarkCleared()
                        onDismiss()
                    }
                }
                .frame(
                    minWidth: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt),
                    minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt)
                )
                .disabled(saving)
                .accessibilityIdentifier("notecard_editor_cancel_button")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(
                    mode.isCreate
                        ? L10n.Shell.Inventory.notecardCreateAction.key
                        : L10n.Common.save.key
                ) {
                    guard canSave else { return }
                    switch NotecardEmbeddedItemsPolicy.uploadTiming(
                        sceneActive: scenePhase == .active
                    ) {
                    case .uploadNow:
                        deferredSavePending = false
                        performSave()
                    case .deferUntilSceneActive:
                        deferredSavePending = true
                    }
                }
                .frame(
                    minWidth: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt),
                    minHeight: CGFloat(SimulatorConnectionGatePolicy.minTouchTargetPt)
                )
                .disabled(!canSave)
                .accessibilityHint(saveDisabledHint ?? "")
                .accessibilityIdentifier("notecard_editor_save_button")
            }
        }
        .onAppear {
            restoreDraftIfAvailable()
        }
        .onChange(of: title) { _, _ in
            scheduleDraftSave()
        }
        .onChange(of: bodyText) { _, _ in
            scheduleDraftSave()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                draftSaveTask?.cancel()
                draftSaveTask = nil
                persistDraftIfNeeded()
                return
            }
            guard deferredSavePending,
                  canSave,
                  NotecardEmbeddedItemsPolicy.uploadTiming(
                      sceneActive: newPhase == .active
                  ) == .uploadNow
            else { return }
            deferredSavePending = false
            performSave()
        }
        .onDisappear {
            draftSaveTask?.cancel()
            draftSaveTask = nil
            if !draftCleared {
                persistDraftIfNeeded()
            }
        }
        .accessibilityIdentifier("notecard_editor_dialog")
        .interactiveDismissDisabled(
            NotecardEditorRules.shouldPreventInteractiveDismiss(
                isCreate: mode.isCreate,
                body: bodyText,
                initialBody: mode.initialBody,
                saving: saving,
                attachmentsModified: attachmentsModified
            )
        )
        .sheet(isPresented: $showAttachItemPicker) {
            NotecardAttachItemPickerSheet(
                snapshot: commerceInventoryStore.inventorySnapshot,
                alreadyAttachedIds: Set(embeddedItems.map(\.itemId)),
                onAttach: { item in
                    attachInventoryItem(item)
                    showAttachItemPicker = false
                },
                onDismiss: { showAttachItemPicker = false }
            )
        }
        .confirmationDialog(
            L10n.Shell.Ui.discardUnsavedChanges.key,
            isPresented: $confirmDiscardChanges,
            titleVisibility: .visible
        ) {
            Button(L10n.Shell.ShapeStudio.discardChanges.key, role: .destructive) {
                clearDraftAndMarkCleared()
                onDismiss()
            }
            Button(L10n.Shell.Ui.keepEditing.key, role: .cancel) {}
        } message: {
            Text(LocalizedStringKey("inventory.notecard.discard_message"))
        }
        .linkpointSheetChrome(
            verbatimTitle: editorTitle,
            showsDismissButton: false
        )
    }
}

// MARK: - Unpack status banner

/// Compact progress/status banner at the top of the Inventory
/// tab while unpacking a boxed object. Hidden while idle —
/// Android's banner in iOS parameters (44pt dismiss target).
struct InventoryUnpackStatusBanner: View {
    @Environment(\.linkpointTheme) private var theme
    let state: UnpackProgressState
    let onDismiss: () -> Void
    /// Cycle 463 (#117B): manual cleanup for an unconfirmed
    /// box kept in-world (Android deleteUnpackedBox).
    var onDeleteBox: ((Int64) -> Void)?

    var body: some View {
        if state != .idle {
            HStack(spacing: 10) {
                switch state {
                case .working:
                    ProgressView()
                        .frame(width: 20, height: 20)
                        .accessibilityHidden(true)
                case .done:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .unconfirmed:
                    Image(systemName: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                case .error:
                    Image(systemName: "archivebox")
                        .foregroundStyle(.red)
                case .idle:
                    EmptyView()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title)
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    Text(state.detail)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                    if case .unconfirmed(_, _, let boxLocalId) = state,
                       let onDeleteBox {
                        Button(L10n.Shell.Ui.deleteBox.key) { onDeleteBox(boxLocalId) }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("inventory_unpack_banner_delete_box")
                    }
                }
                Spacer()
                if !isWorking {
                    Button {
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel(L10n.Shell.Ui.dismissUnpackStatus.key)
                    .accessibilityIdentifier("inventory_unpack_banner_dismiss")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(bannerBackground, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(bannerBorder.opacity(0.65), lineWidth: 1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .accessibilityIdentifier("inventory_unpack_banner")
            .linkpointPoliteStatus("\(state.title). \(state.detail)")
        }
    }

    private var isWorking: Bool {
        if case .working = state { return true }
        return false
    }

    private var bannerBackground: Color {
        switch state {
        case .working: return theme.scheme.surface.color
        case .done: return theme.extra.ok.color.opacity(0.15)
        case .unconfirmed: return theme.extra.warn.color.opacity(0.15)
        case .error: return theme.scheme.error.color.opacity(0.15)
        case .idle: return .clear
        }
    }

    private var bannerBorder: Color {
        switch state {
        case .working: return .secondary
        case .done: return .green
        case .unconfirmed: return .orange
        case .error: return .red
        case .idle: return .clear
        }
    }
}

// MARK: - Interactive Notecard Embedded Items Tray & Attachment Picker

/// Interactive tray displaying all embedded inventory items in a notecard
/// without any five-item cap. Shared by `InventoryNotecardReaderView` and
/// `NotecardEditorView`.
struct NotecardEmbeddedItemsTrayView: View {
    let items: [NotecardEmbeddedItem]
    var preservedNotice: String?
    var canCopyToInventory: Bool = true
    var canEditAttachments: Bool = false
    var isBusy: Bool = false
    var maxScrollHeight: CGFloat?
    var copyingItemId: String?
    var statusMessage: String?
    var statusIsError: Bool = false
    var onOpenItem: ((NotecardEmbeddedItem) -> Void)?
    var onCopyItem: ((NotecardEmbeddedItem) -> Void)?
    var onAttachTap: (() -> Void)?
    var onRemoveItem: ((NotecardEmbeddedItem) -> Void)?

    @Environment(\.locale) private var locale

    private var touchTarget: CGFloat {
        CGFloat(NotecardEmbeddedItemsPolicy.minimumTouchTarget)
    }

    private func openHint(for item: NotecardEmbeddedItem) -> String {
        switch NotecardEmbeddedItemsPolicy.openAction(forAssetType: item.assetType) {
        case .previewTexture:
            return "Double tap to preview texture"
        case .teleportLandmark:
            return "Double tap to teleport to landmark"
        case .openNotecard:
            return "Double tap to open nested notecard"
        case .copyToInventory:
            return "Double tap to copy to inventory"
        }
    }

    @ViewBuilder
    private var itemRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items) { item in
                HStack(spacing: 8) {
                    Button {
                        onOpenItem?(item)
                    } label: {
                        HStack(spacing: 10) {
                            Image(
                                systemName: NotecardEmbeddedItemsPolicy.iconName(
                                    forAssetType: item.assetType
                                )
                            )
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 24)
                            .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name.isEmpty ? "Untitled Item" : item.name)
                                    .linkpointFont(.subheadline)
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Text(InventoryActionLogic.assetTypeLabel(item.assetType))
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                        }
                        .frame(maxWidth: .infinity, minHeight: touchTarget, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy || onOpenItem == nil)
                    .accessibilityLabel(
                        "\(InventoryActionLogic.assetTypeLabel(item.assetType)), \(item.name)"
                    )
                    .accessibilityHint(openHint(for: item))
                    .accessibilityIdentifier("notecard_embedded_item_open_\(item.extCharIndex)")

                    if canCopyToInventory, let onCopyItem {
                        Button {
                            onCopyItem(item)
                        } label: {
                            Image(
                                systemName: copyingItemId == item.id
                                    ? "arrow.triangle.2.circlepath"
                                    : "square.and.arrow.down"
                            )
                            .frame(minWidth: touchTarget, minHeight: touchTarget)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isBusy || copyingItemId == item.id)
                        .accessibilityLabel(L10n.Shell.Inventory.notecardCopyItemA11y.formatted(in: locale, ["name": item.name]))
                        .accessibilityIdentifier("notecard_embedded_item_copy_\(item.extCharIndex)")
                    }

                    if canEditAttachments, let onRemoveItem {
                        Button(role: .destructive) {
                            onRemoveItem(item)
                        } label: {
                            Image(systemName: "minus.circle")
                                .frame(minWidth: touchTarget, minHeight: touchTarget)
                        }
                        .buttonStyle(.borderless)
                        .disabled(isBusy)
                        .accessibilityLabel(L10n.Shell.Inventory.notecardRemoveItemA11y.formatted(in: locale, ["name": item.name]))
                        .accessibilityIdentifier("notecard_embedded_item_remove_\(item.extCharIndex)")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .accessibilityIdentifier("notecard_editor_embedded_items_list")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(
                    items.isEmpty
                        ? "Embedded Items"
                        : "Embedded Items (\(items.count))"
                )
                .linkpointFont(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
                Spacer()
                if canEditAttachments, let onAttachTap {
                    Button {
                        onAttachTap()
                    } label: {
                        Label(L10n.Shell.Inventory.notecardAttachItem.key, systemImage: "plus.circle")
                            .linkpointFont(.footnote)
                            .frame(minHeight: touchTarget)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isBusy)
                    .accessibilityLabel(L10n.Shell.Inventory.notecardAttachItemA11y.key)
                    .accessibilityIdentifier("notecard_editor_attach_item_button")
                }
            }

            if let notice = preservedNotice {
                Text(notice)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier(
                        NotecardEmbeddedItemsPolicy.noticeAccessibilityIdentifier
                    )
            }

            if let statusMessage {
                Text(statusMessage)
                    .linkpointFont(.footnote)
                    .foregroundStyle(statusIsError ? .red : .green)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .linkpointPoliteStatus(statusMessage)
                    .accessibilityIdentifier("notecard_embedded_items_status")
            }

            if !items.isEmpty {
                if let maxScrollHeight {
                    ScrollView {
                        itemRows
                    }
                    .frame(maxHeight: maxScrollHeight)
                } else {
                    itemRows
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("notecard_embedded_items_tray")
    }
}

/// Inventory item picker for attaching items to an editable notecard.
/// Validates Firestorm next-owner Modify/Copy/Transfer permissions and displays
/// a clear inline reason when an ineligible item is tapped.
struct NotecardAttachItemPickerSheet: View {
    let snapshot: InventorySnapshot
    let alreadyAttachedIds: Set<UUID>
    let onAttach: (InventoryItemInfo) -> Void
    let onDismiss: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    @State private var searchQuery = ""
    @State private var blockedReason: String?

    private func rowAccessibilityLabel(
        for item: InventoryItemInfo,
        isAlreadyAttached: Bool,
        isEligible: Bool
    ) -> String {
        let args = [
            "type": InventoryActionLogic.assetTypeLabel(item.assetType),
            "name": item.name,
        ]
        if isAlreadyAttached {
            return L10n.Shell.Inventory.notecardAttachItemRowAttachedA11y.formatted(in: locale, args)
        }
        if !isEligible {
            return L10n.Shell.Inventory.notecardAttachItemRowRestrictedA11y.formatted(in: locale, args)
        }
        return L10n.Shell.Inventory.notecardAttachItemRowA11y.formatted(in: locale, args)
    }

    private var touchTarget: CGFloat {
        CGFloat(NotecardEmbeddedItemsPolicy.minimumTouchTarget)
    }

    private var allItems: [InventoryItemInfo] {
        var seen = Set<UUID>()
        var result: [InventoryItemInfo] = []
        for list in snapshot.items.values {
            for item in list where seen.insert(item.id).inserted {
                if !snapshot.isItemInTrash(item) {
                    result.append(item)
                }
            }
        }
        result.sort {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        return result
    }

    private var filteredItems: [InventoryItemInfo] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return allItems }
        return allItems.filter { item in
            item.name.localizedCaseInsensitiveContains(trimmed)
                || InventoryActionLogic.assetTypeLabel(item.assetType)
                .localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            AccessibleLabeledTextField(
                "Search loaded inventory items",
                text: $searchQuery,
                accessibilityIdentifier: "notecard_attach_picker_search"
            )
            .textFieldStyle(.roundedBorder)
            .padding(.horizontal)
            .padding(.top, 8)

            if let blockedReason {
                Text(blockedReason)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.scheme.error.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal)
                    .linkpointPoliteStatus(blockedReason)
                    .accessibilityIdentifier("notecard_attach_picker_blocked_reason")
            }

            if filteredItems.isEmpty {
                VStack(spacing: 8) {
                    Text(L10n.Shell.Inventory.notecardAttachNoMatches.key)
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                    Text(L10n.Shell.Inventory.notecardAttachOpenFoldersHint.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(filteredItems) { item in
                        let eligibility = NotecardEmbeddedItemsPolicy.attachEligibility(for: item)
                        let isAlreadyAttached = alreadyAttachedIds.contains(item.id)
                        Button {
                            if isAlreadyAttached {
                                blockedReason = "\"\(item.name)\" is already attached to this notecard."
                                return
                            }
                            switch eligibility {
                            case .eligible:
                                blockedReason = nil
                                onAttach(item)
                            case .ineligible(let reason):
                                blockedReason = reason
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(
                                    systemName: NotecardEmbeddedItemsPolicy.iconName(
                                        forAssetType: item.assetType
                                    )
                                )
                                .foregroundStyle(eligibility.isEligible ? Color.accentColor : Color.secondary)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .linkpointFont(.body)
                                        .foregroundStyle(eligibility.isEligible ? .primary : .secondary)
                                        .lineLimit(2)
                                    Text(
                                        "\(InventoryActionLogic.assetTypeLabel(item.assetType)) · \(snapshot.folderBreadcrumb(item.parentId))"
                                    )
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                if isAlreadyAttached {
                                    Text(L10n.Shell.Inventory.notecardItemAttached.key)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                } else if !eligibility.isEligible {
                                    Text(L10n.Shell.Inventory.notecardItemRestricted.key)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.orange)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: touchTarget, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            rowAccessibilityLabel(
                                for: item,
                                isAlreadyAttached: isAlreadyAttached,
                                isEligible: eligibility.isEligible
                            )
                        )
                    }
                }
                .linkpointFormSurface()
            }
        }
        .linkpointScreenSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: "Attach Item",
            dismissLabel: L10n.Common.cancel,
            dismissPlacement: .cancellationAction,
            onDismiss: onDismiss
        )
    }
}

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
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    let mode: NotecardEditMode
    let inventorySnapshot: InventorySnapshot
    let draftStore: NotecardDraftStore
    let onSave: (String, String, NotecardEmbeddedItemsPolicy.EditContext?) async throws -> Void
    let onSaved: (String) -> Void
    let onDismiss: () -> Void

    @State private var title: String
    @State private var bodyText: String
    @State private var embeddedItems: [NotecardParser.EmbeddedItem]
    @State private var embeddedItemsModified = false
    @State private var showAttachItemPicker = false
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
        inventorySnapshot: InventorySnapshot = InventorySnapshot(),
        draftStore: NotecardDraftStore = .shared,
        onSave: @escaping (String, String, NotecardEmbeddedItemsPolicy.EditContext?) async throws -> Void,
        onSaved: @escaping (String) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.mode = mode
        self.inventorySnapshot = inventorySnapshot
        self.draftStore = draftStore
        self.onSave = onSave
        self.onSaved = onSaved
        self.onDismiss = onDismiss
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

    private var isEmbeddedBlockUnreadable: Bool {
        mode.editContext?.embeddedSectionPresent == true
            && mode.editContext?.embeddedItemsBlock == nil
    }

    private var currentNotecardItemId: UUID? {
        if case .edit(let item, _, _) = mode {
            return item.id
        }
        return nil
    }

    private var canEditAttachments: Bool {
        !saving && !isEmbeddedBlockUnreadable && (mode.isCreate || mode.canOwnerModify)
    }

    private var effectiveEditContext: NotecardEmbeddedItemsPolicy.EditContext? {
        if !embeddedItemsModified {
            return mode.editContext
        }
        switch mode {
        case .edit(let item, _, let original):
            return NotecardEmbeddedItemsPolicy.EditContext(
                itemId: item.id.uuidString,
                embeddedItems: embeddedItems,
                originalBlock: original?.embeddedItemsBlock,
                modified: true
            )
        case .create:
            guard !embeddedItems.isEmpty else { return nil }
            return NotecardEmbeddedItemsPolicy.EditContext(
                itemId: "",
                embeddedItems: embeddedItems,
                originalBlock: nil,
                modified: true
            )
        }
    }

    private var embeddedItemsBlock: [UInt8]? {
        effectiveEditContext?.embeddedItemsBlock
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
            embeddedItemsModified: embeddedItemsModified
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

    private func attachInventoryItem(_ item: InventoryItemInfo) {
        guard NotecardEmbeddedItemsPolicy.canEmbedInNotecard(
            item,
            notecardItemId: currentNotecardItemId,
            in: inventorySnapshot
        ) else { return }
        let nextIndex = NotecardEmbeddedItemsPolicy.nextExtCharIndex(for: embeddedItems)
        let embedded = NotecardParser.makeEmbeddedItem(
            from: item,
            entryIndex: embeddedItems.count,
            extCharIndex: nextIndex
        )
        embeddedItems.append(embedded)
        embeddedItemsModified = true
    }

    private func removeEmbeddedItem(_ item: NotecardParser.EmbeddedItem) {
        embeddedItems.removeAll { $0.id == item.id }
        bodyText = NotecardParser.removingInlineMarker(at: item.extCharIndex, from: bodyText)
        embeddedItemsModified = true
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
        let contextToSave = effectiveEditContext
        Task {
            saving = true
            error = nil
            do {
                try await onSave(title, bodyText, contextToSave)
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
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(L10n.Shell.Inventory.notecardEmbeddedItemsHeader.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.primary)
                    if !embeddedItems.isEmpty {
                        Text("(\(embeddedItems.count))")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        showAttachItemPicker = true
                    } label: {
                        Label(
                            L10n.Shell.Inventory.notecardAttachItemAction.key,
                            systemImage: "paperclip"
                        )
                        .linkpointFont(.subheadline)
                        .frame(minHeight: CGFloat(NotecardEmbeddedItemsPolicy.minimumTouchTarget))
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canEditAttachments)
                    .accessibilityIdentifier(
                        NotecardEmbeddedItemsPolicy.attachButtonAccessibilityIdentifier
                    )
                }

                if isEmbeddedBlockUnreadable {
                    Text(
                        L10n.Shell.Inventory.notecardEmbeddedItemsUnreadableNotice.localized(
                            in: locale
                        )
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier(
                        NotecardEmbeddedItemsPolicy.noticeAccessibilityIdentifier
                    )
                } else if embeddedItems.isEmpty {
                    let fallbackNames = NotecardEmbeddedItemsPolicy.embeddedItemNames(
                        from: mode.editContext?.embeddedItemsBlock
                    )
                    if !fallbackNames.isEmpty {
                        Text(fallbackNames.joined(separator: ", "))
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(L10n.Shell.Inventory.notecardNoEmbeddedItems.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(embeddedItems) { item in
                                let displayName = item.name.isEmpty
                                    ? InventoryActionLogic.assetTypeLabel(item.type)
                                    : item.name
                                let typeLabel = InventoryActionLogic.assetTypeLabel(item.type)
                                HStack(spacing: 10) {
                                    Image(
                                        systemName: ObjectBuySheetLogic.taskItemSymbol(
                                            assetType: item.type
                                        )
                                    )
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(displayName)
                                            .linkpointFont(.subheadline)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        Text(typeLabel)
                                            .linkpointFont(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .accessibilityElement(children: .combine)
                                    .accessibilityLabel(
                                        L10n.Shell.Inventory.notecardEmbeddedItemRowA11y.formatted(
                                            in: locale,
                                            ["name": displayName, "type": typeLabel]
                                        )
                                    )
                                    Button(role: .destructive) {
                                        removeEmbeddedItem(item)
                                    } label: {
                                        Image(systemName: "minus.circle.fill")
                                            .frame(
                                                minWidth: CGFloat(NotecardEmbeddedItemsPolicy.minimumTouchTarget),
                                                minHeight: CGFloat(NotecardEmbeddedItemsPolicy.minimumTouchTarget)
                                            )
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(!canEditAttachments)
                                    .accessibilityLabel(
                                        L10n.Shell.Inventory.notecardRemoveEmbeddedItemA11y.formatted(
                                            in: locale,
                                            ["name": displayName]
                                        )
                                    )
                                    .accessibilityIdentifier(
                                        "notecard_editor_remove_embedded_item_\(item.entryIndex)"
                                    )
                                }
                                .frame(minHeight: CGFloat(NotecardEmbeddedItemsPolicy.minimumTouchTarget))
                            }
                        }
                    }
                    .frame(maxHeight: 176)
                    .accessibilityIdentifier("notecard_editor_embedded_items_list")
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityIdentifier(
                NotecardEmbeddedItemsPolicy.editorShelfAccessibilityIdentifier
            )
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
                        initialBody: mode.initialBody
                    ) || embeddedItemsModified {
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
                saving: saving
            ) || embeddedItemsModified
        )
        .sheet(isPresented: $showAttachItemPicker) {
            NotecardEmbeddedItemPickerSheet(
                snapshot: inventorySnapshot,
                notecardItemId: currentNotecardItemId,
                onSelect: { selected in
                    attachInventoryItem(selected)
                    showAttachItemPicker = false
                },
                onDismiss: {
                    showAttachItemPicker = false
                }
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

/// Searchable inventory picker sheet for attaching copyable items to a notecard
/// in `NotecardEditorView`, filtered to Second Life's supported embeddable asset
/// types and copy-permission rules (`NotecardEmbeddedItemsPolicy.canEmbedInNotecard`).
struct NotecardEmbeddedItemPickerSheet: View {
    @Environment(\.locale) private var locale
    let snapshot: InventorySnapshot
    let notecardItemId: UUID?
    let onSelect: (InventoryItemInfo) -> Void
    let onDismiss: () -> Void

    @State private var searchQuery = ""

    private var eligibleItems: [InventoryItemInfo] {
        var seen = Set<UUID>()
        var all: [InventoryItemInfo] = []
        for list in snapshot.items.values {
            for item in list where seen.insert(item.id).inserted {
                if NotecardEmbeddedItemsPolicy.canEmbedInNotecard(
                    item,
                    notecardItemId: notecardItemId,
                    in: snapshot
                ) {
                    all.append(item)
                }
            }
        }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = trimmed.isEmpty
            ? all
            : all.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
        return filtered.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    var body: some View {
        List {
            if eligibleItems.isEmpty {
                Text(
                    searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? L10n.Shell.Inventory.notecardAttachPickerEmpty.key
                        : L10n.Shell.Ui.noMatchingInventoryItems.key
                )
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
                .frame(minHeight: CGFloat(NotecardEmbeddedItemsPolicy.minimumTouchTarget))
                .accessibilityIdentifier("notecard_attach_picker_empty")
            } else {
                ForEach(eligibleItems) { item in
                    let typeLabel = InventoryActionLogic.assetTypeLabel(item.assetType)
                    Button {
                        onSelect(item)
                    } label: {
                        HStack(spacing: 10) {
                            Image(
                                systemName: ObjectBuySheetLogic.taskItemSymbol(
                                    assetType: item.assetType
                                )
                            )
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .linkpointFont(.body)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Text(typeLabel)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .frame(minHeight: CGFloat(NotecardEmbeddedItemsPolicy.minimumTouchTarget))
                    }
                    .accessibilityLabel(
                        L10n.Shell.Inventory.notecardEmbeddedItemRowA11y.formatted(
                            in: locale,
                            ["name": item.name, "type": typeLabel]
                        )
                    )
                    .accessibilityIdentifier("notecard_attach_picker_item")
                }
            }
        }
        .linkpointFormSurface()
        .searchable(
            text: $searchQuery,
            prompt: L10n.Shell.Inventory.notecardAttachPickerPrompt.localized(in: locale)
        )
        .linkpointSheetChrome(
            title: L10n.Shell.Inventory.notecardAttachPickerTitle.localized(in: locale),
            dismissLabel: L10n.Common.cancel,
            dismissPlacement: .cancellationAction,
            onDismiss: onDismiss
        )
    }
}

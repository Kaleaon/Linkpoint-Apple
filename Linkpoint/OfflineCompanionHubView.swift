// Linkpoint for iOS — Pre-login Offline Companion Hub
// (parity with Android PR #1875 `OfflineCompanionHubScreen.kt`).
//
// Unites read-only retained chat / local transcripts, local outfit lookbook
// entries from `OutfitLookbookStore`, and the encrypted per-account Outbox
// tab for composing, editing, and deleting queued IM replies, notecard drafts,
// and deferred outfit equips while disconnected.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// Account entry selectable inside `OfflineCompanionHubView`.
struct OfflineHubAccountOption: Identifiable, Equatable, Hashable {
    let gridKey: String
    let accountName: String
    let displayLabel: String
    let canonicalScope: String

    var id: String { canonicalScope }
}

private enum OfflineCompanionHubTab: String, CaseIterable, Identifiable {
    case chat
    case lookbook
    case outbox

    var id: String { rawValue }
}

/// Native SwiftUI pre-login Offline Companion Hub reachable from `LoginView`.
struct OfflineCompanionHubView: View {
    let accountOptions: [OfflineHubAccountOption]
    let initialScope: String
    let outboxStore: OfflineOutboxStore

    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    @State private var selectedScope: String
    @State private var selectedTab: OfflineCompanionHubTab = .outbox
    @State private var items: [OfflineOutboxItem] = []
    @State private var cachedPeers: [CachedImPeer] = []
    @State private var chatRecords: [ChatLogRecord] = []
    @State private var lookbookEntries: [OutfitLookbookStore.OfflineLookbookFolderEntry] = []
    @State private var encryptionUnavailable = false
    @State private var errorMessage: String?

    @State private var activeComposer: OutboxComposerKind?
    @State private var editingItem: OfflineOutboxItem?

    init(
        accountOptions: [OfflineHubAccountOption],
        initialScope: String,
        outboxStore: OfflineOutboxStore = .shared
    ) {
        self.accountOptions = accountOptions
        self.initialScope = initialScope
        self.outboxStore = outboxStore
        let resolvedInitial = accountOptions.first { $0.canonicalScope == initialScope }?.canonicalScope
            ?? accountOptions.first?.canonicalScope
            ?? OfflineOutboxStore.sanitizeScope(initialScope)
        _selectedScope = State(initialValue: resolvedInitial)
    }

    private var selectedAccount: OfflineHubAccountOption? {
        accountOptions.first { $0.canonicalScope == selectedScope } ?? accountOptions.first
    }

    private var activeScope: String {
        selectedAccount?.canonicalScope ?? selectedScope
    }

    var body: some View {
        VStack(spacing: 12) {
            if accountOptions.count > 1 {
                accountPickerSection
            }

            tabPickerSection

            if encryptionUnavailable {
                Text(L10n.Shell.OfflineOutbox.encryptionUnavailable.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(
                        theme.statusColor(
                            .error,
                            colourblindPreset: colourblindPreset,
                            highContrast: highContrast
                        )
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
            }

            if let errorMessage {
                Text(verbatim: errorMessage)
                    .linkpointFont(.caption)
                    .foregroundStyle(
                        theme.statusColor(
                            .error,
                            colourblindPreset: colourblindPreset,
                            highContrast: highContrast
                        )
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
            }

            Group {
                switch selectedTab {
                case .chat:
                    chatTabContent
                case .lookbook:
                    lookbookTabContent
                case .outbox:
                    outboxTabContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, 8)
        .linkpointSheetChrome(title: L10n.Shell.OfflineOutbox.hubTitle)
        .task(id: activeScope) {
            await reloadForSelectedAccount()
        }
        .sheet(item: $activeComposer) { composer in
            OfflineOutboxComposerSheet(
                kind: composer,
                accountScope: activeScope,
                cachedPeers: cachedPeers,
                outboxStore: outboxStore,
                onSaved: {
                    activeComposer = nil
                    refreshOutboxItems()
                }
            )
            .linkpointScreenSurface()
        }
        .sheet(item: $editingItem) { item in
            OfflineOutboxEditSheet(
                item: item,
                accountScope: activeScope,
                outboxStore: outboxStore,
                onSaved: {
                    editingItem = nil
                    refreshOutboxItems()
                }
            )
            .linkpointScreenSurface()
        }
    }

    private var accountPickerSection: some View {
        HStack(spacing: 8) {
            Text(L10n.Shell.OfflineOutbox.accountLabel.key)
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
            Picker(
                selection: $selectedScope,
                content: {
                    ForEach(accountOptions) { option in
                        Text(verbatim: option.displayLabel).tag(option.canonicalScope)
                    }
                },
                label: {
                    Text(L10n.Shell.OfflineOutbox.accountLabel.key)
                }
            )
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
    }

    private var tabPickerSection: some View {
        Picker(
            selection: $selectedTab,
            content: {
                Text(L10n.Shell.OfflineOutbox.tabChat.key).tag(OfflineCompanionHubTab.chat)
                Text(L10n.Shell.OfflineOutbox.tabLookbook.key).tag(OfflineCompanionHubTab.lookbook)
                Text(verbatim: outboxTabLabel).tag(OfflineCompanionHubTab.outbox)
            },
            label: {
                Text(L10n.Shell.OfflineOutbox.hubTitle.key)
            }
        )
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .accessibilityIdentifier("offline_companion_hub_tabs")
    }

    private var outboxTabLabel: String {
        let base = L10n.Shell.OfflineOutbox.tabOutbox.localized(in: locale)
        return items.isEmpty ? base : "\(base) (\(items.count))"
    }

    // MARK: - Chat Tab (Read-Only Retained Chat + Saved Transcripts)

    private var chatTabContent: some View {
        let retainedLines = socialChatStore.retainedChatSnapshot?.lines ?? []
        return List {
            if !retainedLines.isEmpty {
                Section {
                    ForEach(retainedLines) { line in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: line.senderName)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                            Text(verbatim: line.text)
                                .linkpointFont(.body)
                        }
                    }
                }
            }
            if !chatRecords.isEmpty {
                Section {
                    ForEach(chatRecords.suffix(100)) { record in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: "\(record.channelLabel) · \(record.senderName)")
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                            Text(verbatim: record.message)
                                .linkpointFont(.body)
                        }
                    }
                }
            }
            if retainedLines.isEmpty && chatRecords.isEmpty {
                Text(L10n.Shell.OfflineOutbox.emptyChat.key)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .linkpointFormSurface()
    }

    // MARK: - Lookbook Tab (Local Outfit Lookbook Entries)

    private var lookbookTabContent: some View {
        List {
            if lookbookEntries.isEmpty {
                Text(L10n.Shell.OfflineOutbox.emptyLookbook.key)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(lookbookEntries) { entry in
                    HStack(spacing: 12) {
                        lookbookThumbnailView(url: entry.thumbnailURL)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: entry.folderId.uuidString.lowercased())
                                .linkpointFont(.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if entry.isPinned {
                                Text(L10n.Shell.OfflineOutbox.outfitPinnedBadge.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 8)
                        Button(
                            action: {
                                queueOutfitFromLookbook(entry)
                            },
                            label: {
                                Text(L10n.Shell.OfflineOutbox.queueAction.key)
                            }
                        )
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .linkpointFormSurface()
    }

    @ViewBuilder
    private func lookbookThumbnailView(url: URL?) -> some View {
        #if canImport(UIKit)
            if let url, let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 48, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
            } else {
                Image(systemName: "tshirt")
                    .frame(width: 48, height: 60)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
            }
        #else
            Image(systemName: "tshirt")
                .frame(width: 48, height: 60)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
        #endif
    }

    // MARK: - Outbox Tab

    private var outboxTabContent: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button(
                    action: {
                        errorMessage = nil
                        activeComposer = .imReply
                    },
                    label: {
                        Label(L10n.Shell.OfflineOutbox.composeImAction.localized(in: locale), systemImage: "bubble.left")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                )
                .buttonStyle(.bordered)
                .disabled(encryptionUnavailable || activeScope.isEmpty)
                .accessibilityIdentifier("offline_outbox_compose_im")

                Button(
                    action: {
                        errorMessage = nil
                        activeComposer = .notecard
                    },
                    label: {
                        Label(L10n.Shell.OfflineOutbox.composeNotecardAction.localized(in: locale), systemImage: "doc.text")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                )
                .buttonStyle(.bordered)
                .disabled(encryptionUnavailable || activeScope.isEmpty)
                .accessibilityIdentifier("offline_outbox_compose_notecard")

                Button(
                    action: {
                        errorMessage = nil
                        activeComposer = .outfit
                    },
                    label: {
                        Label(L10n.Shell.OfflineOutbox.composeOutfitAction.localized(in: locale), systemImage: "tshirt")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                )
                .buttonStyle(.bordered)
                .disabled(encryptionUnavailable || activeScope.isEmpty)
                .accessibilityIdentifier("offline_outbox_compose_outfit")
            }
            .padding(.horizontal, 16)

            List {
                if items.isEmpty {
                    Text(L10n.Shell.OfflineOutbox.emptyOutbox.key)
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(items) { item in
                        OfflineOutboxItemRowView(
                            item: item,
                            onEdit: { editingItem = item },
                            onDelete: {
                                _ = outboxStore.removeItem(accountScope: activeScope, itemId: item.id)
                                refreshOutboxItems()
                            }
                        )
                    }
                }
            }
            .listStyle(.insetGrouped)
            .linkpointFormSurface()
        }
    }

    // MARK: - Loading & Actions

    private func reloadForSelectedAccount() async {
        refreshOutboxItems()
        guard let account = selectedAccount else {
            chatRecords = []
            lookbookEntries = []
            return
        }
        lookbookEntries = commerceInventoryStore.outfitLookbookStore.offlineLookbookFolders(
            gridKey: account.gridKey,
            name: account.accountName
        )
        chatRecords = await socialChatStore.loadOfflineChatLogs(
            gridKey: account.gridKey,
            name: account.accountName
        )
    }

    private func refreshOutboxItems() {
        guard !activeScope.isEmpty else {
            items = []
            cachedPeers = []
            encryptionUnavailable = false
            return
        }
        switch outboxStore.loadItemsResult(accountScope: activeScope) {
        case .ok(let loaded):
            items = loaded
            encryptionUnavailable = false
        case .encryptionUnavailable:
            items = []
            encryptionUnavailable = true
        }
        cachedPeers = outboxStore.loadImPeers(accountScope: activeScope)
    }

    private func queueOutfitFromLookbook(_ entry: OutfitLookbookStore.OfflineLookbookFolderEntry) {
        guard !activeScope.isEmpty else { return }
        let title = String(entry.folderId.uuidString.lowercased().prefix(8))
        switch outboxStore.enqueueOutfitEquip(
            accountScope: activeScope,
            folderId: entry.folderId,
            outfitTitle: title,
            replace: true
        ) {
        case .ok:
            errorMessage = nil
            refreshOutboxItems()
            selectedTab = .outbox
        case .error(let code, _):
            errorMessage = localizedError(code)
        }
    }

    private func localizedError(_ code: OfflineOutboxError) -> String {
        switch code {
        case .encryptionUnavailable:
            return L10n.Shell.OfflineOutbox.encryptionUnavailable.localized(in: locale)
        case .queueFull:
            return L10n.Shell.OfflineOutbox.errorQueueFull.localized(in: locale)
        case .emptyContent, .invalidTarget, .itemNotFound:
            return L10n.Shell.OfflineOutbox.errorEmptyContent.localized(in: locale)
        case .notecardTooLarge:
            return L10n.Shell.OfflineOutbox.errorNotecardTooLarge.localized(in: locale)
        }
    }
}

// MARK: - Shared Row & Composer Sheets

private enum OutboxComposerKind: String, Identifiable {
    case imReply
    case notecard
    case outfit

    var id: String { rawValue }
}

struct OfflineOutboxItemRowView: View {
    let item: OfflineOutboxItem
    let onEdit: () -> Void
    let onDelete: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(verbatim: titleText)
                    .linkpointFont(.headline)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if item.isStale() {
                    Text(L10n.Shell.OfflineOutbox.staleBadge.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(
                            theme.statusColor(
                                .warning,
                                colourblindPreset: colourblindPreset,
                                highContrast: highContrast
                            )
                        )
                }
                Text(statusKey.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(statusColor)
            }

            if !subtitleText.isEmpty {
                Text(verbatim: subtitleText)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            if let error = item.lastError, !error.isEmpty {
                Text(verbatim: error)
                    .linkpointFont(.caption)
                    .foregroundStyle(
                        theme.statusColor(
                            .error,
                            colourblindPreset: colourblindPreset,
                            highContrast: highContrast
                        )
                    )
            }

            HStack(spacing: 12) {
                Button(
                    action: onEdit,
                    label: {
                        Text(L10n.Shell.OfflineOutbox.editAction.key)
                    }
                )
                .buttonStyle(.bordered)
                .disabled(item.status == .syncing)

                Button(
                    role: .destructive,
                    action: onDelete,
                    label: {
                        Text(L10n.Shell.OfflineOutbox.deleteAction.key)
                    }
                )
                .buttonStyle(.bordered)
                .disabled(item.status == .syncing)
            }
        }
        .padding(.vertical, 4)
    }

    private var titleText: String {
        switch item.payload {
        case .queuedImReply(_, let peerDisplayName, _):
            return L10n.Shell.OfflineOutbox.imReplyTitle
                .localized(in: locale)
                .substitutingPlaceholders(["name": peerDisplayName])
        case .offlineNotecardDraft(let title, _, _):
            return title
        case .deferredOutfitEquip(_, let outfitTitle, let replace):
            let mode = replace
                ? L10n.Shell.OfflineOutbox.outfitModeReplace.localized(in: locale)
                : L10n.Shell.OfflineOutbox.outfitModeAdd.localized(in: locale)
            return "\(outfitTitle) (\(mode))"
        }
    }

    private var subtitleText: String {
        switch item.payload {
        case .queuedImReply(_, _, let body):
            return body
        case .offlineNotecardDraft(_, let description, let bodyText):
            return description.isEmpty ? bodyText : "\(description)\n\(bodyText)"
        case .deferredOutfitEquip(let folderId, _, _):
            return folderId
        }
    }

    private var statusKey: L10nKey {
        switch item.status {
        case .pending:
            return L10n.Shell.OfflineOutbox.statusPending
        case .syncing:
            return L10n.Shell.OfflineOutbox.statusSyncing
        case .failed:
            return L10n.Shell.OfflineOutbox.statusFailed
        }
    }

    private var statusColor: Color {
        switch item.status {
        case .pending:
            return .secondary
        case .syncing:
            return .blue
        case .failed:
            return theme.statusColor(
                .error,
                colourblindPreset: colourblindPreset,
                highContrast: highContrast
            )
        }
    }
}

private struct OfflineOutboxComposerSheet: View {
    let kind: OutboxComposerKind
    let accountScope: String
    let cachedPeers: [CachedImPeer]
    let outboxStore: OfflineOutboxStore
    let onSaved: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    @State private var selectedPeerId: String
    @State private var messageBody = ""
    @State private var notecardTitle = ""
    @State private var notecardDescription = ""
    @State private var notecardBody = ""
    @State private var outfitFolderId = ""
    @State private var outfitTitle = ""
    @State private var outfitReplace = true
    @State private var validationError: String?

    init(
        kind: OutboxComposerKind,
        accountScope: String,
        cachedPeers: [CachedImPeer],
        outboxStore: OfflineOutboxStore,
        onSaved: @escaping () -> Void
    ) {
        self.kind = kind
        self.accountScope = accountScope
        self.cachedPeers = cachedPeers
        self.outboxStore = outboxStore
        self.onSaved = onSaved
        _selectedPeerId = State(initialValue: cachedPeers.first?.peerId ?? "")
    }

    var body: some View {
        Form {
            switch kind {
            case .imReply:
                if cachedPeers.isEmpty {
                    Text(L10n.Shell.OfflineOutbox.imNoPeers.key)
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                } else {
                    Picker(
                        selection: $selectedPeerId,
                        content: {
                            ForEach(cachedPeers) { peer in
                                Text(verbatim: peer.displayName).tag(peer.peerId)
                            }
                        },
                        label: {
                            Text(L10n.Shell.OfflineOutbox.imPeerLabel.key)
                        }
                    )
                    AccessibleLabeledField(L10n.Shell.OfflineOutbox.imBodyLabel.key) {
                        TextField(
                            text: $messageBody,
                            axis: .vertical,
                            label: { Text(L10n.Shell.OfflineOutbox.imBodyLabel.key) }
                        )
                        .lineLimit(3 ... 8)
                    }
                }

            case .notecard:
                AccessibleLabeledField(L10n.Shell.OfflineOutbox.notecardTitleLabel.key) {
                    TextField(
                        text: $notecardTitle,
                        label: { Text(L10n.Shell.OfflineOutbox.notecardTitleLabel.key) }
                    )
                }
                AccessibleLabeledField(L10n.Shell.OfflineOutbox.notecardDescriptionLabel.key) {
                    TextField(
                        text: $notecardDescription,
                        label: { Text(L10n.Shell.OfflineOutbox.notecardDescriptionLabel.key) }
                    )
                }
                AccessibleLabeledField(L10n.Shell.OfflineOutbox.notecardBodyLabel.key) {
                    TextField(
                        text: $notecardBody,
                        axis: .vertical,
                        label: { Text(L10n.Shell.OfflineOutbox.notecardBodyLabel.key) }
                    )
                    .lineLimit(5 ... 12)
                }

            case .outfit:
                AccessibleLabeledField(L10n.Shell.OfflineOutbox.outfitTitleLabel.key) {
                    TextField(
                        text: $outfitTitle,
                        label: { Text(L10n.Shell.OfflineOutbox.outfitTitleLabel.key) }
                    )
                }
                AccessibleLabeledField(L10n.Shell.OfflineOutbox.outfitFolderIdLabel.key) {
                    TextField(
                        text: $outfitFolderId,
                        label: { Text(L10n.Shell.OfflineOutbox.outfitFolderIdLabel.key) }
                    )
                }
                AccessibleSwitchRow(
                    title: outfitReplace
                        ? L10n.Shell.OfflineOutbox.replaceOutfitMode.localized(in: locale)
                        : L10n.Shell.OfflineOutbox.addOutfitMode.localized(in: locale),
                    isOn: $outfitReplace
                )
            }

            if let validationError {
                Text(verbatim: validationError)
                    .linkpointFont(.caption)
                    .foregroundStyle(
                        theme.statusColor(
                            .error,
                            colourblindPreset: colourblindPreset,
                            highContrast: highContrast
                        )
                    )
            }

            Button(
                action: submit,
                label: {
                    Text(L10n.Shell.OfflineOutbox.queueAction.key)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            )
            .buttonStyle(.borderedProminent)
            .disabled(kind == .imReply && cachedPeers.isEmpty)
        }
        .linkpointFormSurface()
        .linkpointSheetChrome(title: sheetTitleKey)
    }

    private var sheetTitleKey: L10nKey {
        switch kind {
        case .imReply: return L10n.Shell.OfflineOutbox.composeImAction
        case .notecard: return L10n.Shell.OfflineOutbox.composeNotecardAction
        case .outfit: return L10n.Shell.OfflineOutbox.composeOutfitAction
        }
    }

    private func submit() {
        let result: OfflineOutboxResult<OfflineOutboxItem>
        switch kind {
        case .imReply:
            guard let peer = cachedPeers.first(where: { $0.peerId == selectedPeerId }),
                  let peerUUID = peer.peerUUID else {
                validationError = L10n.Shell.OfflineOutbox.errorEmptyContent.localized(in: locale)
                return
            }
            result = outboxStore.enqueueImReply(
                accountScope: accountScope,
                peerId: peerUUID,
                peerDisplayName: peer.displayName,
                messageBody: messageBody
            )

        case .notecard:
            result = outboxStore.enqueueNotecardDraft(
                accountScope: accountScope,
                title: notecardTitle,
                description: notecardDescription,
                bodyText: notecardBody
            )

        case .outfit:
            guard let folderUUID = UUID(uuidString: outfitFolderId.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                validationError = L10n.Shell.OfflineOutbox.errorEmptyContent.localized(in: locale)
                return
            }
            result = outboxStore.enqueueOutfitEquip(
                accountScope: accountScope,
                folderId: folderUUID,
                outfitTitle: outfitTitle,
                replace: outfitReplace
            )
        }

        switch result {
        case .ok:
            onSaved()
        case .error(let code, _):
            switch code {
            case .encryptionUnavailable:
                validationError = L10n.Shell.OfflineOutbox.encryptionUnavailable.localized(in: locale)
            case .queueFull:
                validationError = L10n.Shell.OfflineOutbox.errorQueueFull.localized(in: locale)
            case .notecardTooLarge:
                validationError = L10n.Shell.OfflineOutbox.errorNotecardTooLarge.localized(in: locale)
            case .emptyContent, .invalidTarget, .itemNotFound:
                validationError = L10n.Shell.OfflineOutbox.errorEmptyContent.localized(in: locale)
            }
        }
    }
}

struct OfflineOutboxEditSheet: View {
    let item: OfflineOutboxItem
    let accountScope: String
    let outboxStore: OfflineOutboxStore
    let onSaved: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    @State private var imBody: String
    @State private var notecardTitle: String
    @State private var notecardDescription: String
    @State private var notecardBody: String
    @State private var outfitReplace: Bool
    @State private var validationError: String?

    init(
        item: OfflineOutboxItem,
        accountScope: String,
        outboxStore: OfflineOutboxStore,
        onSaved: @escaping () -> Void
    ) {
        self.item = item
        self.accountScope = accountScope
        self.outboxStore = outboxStore
        self.onSaved = onSaved
        switch item.payload {
        case .queuedImReply(_, _, let body):
            _imBody = State(initialValue: body)
            _notecardTitle = State(initialValue: "")
            _notecardDescription = State(initialValue: "")
            _notecardBody = State(initialValue: "")
            _outfitReplace = State(initialValue: true)
        case .offlineNotecardDraft(let title, let description, let bodyText):
            _imBody = State(initialValue: "")
            _notecardTitle = State(initialValue: title)
            _notecardDescription = State(initialValue: description)
            _notecardBody = State(initialValue: bodyText)
            _outfitReplace = State(initialValue: true)
        case .deferredOutfitEquip(_, _, let replace):
            _imBody = State(initialValue: "")
            _notecardTitle = State(initialValue: "")
            _notecardDescription = State(initialValue: "")
            _notecardBody = State(initialValue: "")
            _outfitReplace = State(initialValue: replace)
        }
    }

    var body: some View {
        Form {
            switch item.payload {
            case .queuedImReply:
                AccessibleLabeledField(L10n.Shell.OfflineOutbox.imBodyLabel.key) {
                    TextField(
                        text: $imBody,
                        axis: .vertical,
                        label: { Text(L10n.Shell.OfflineOutbox.imBodyLabel.key) }
                    )
                    .lineLimit(3 ... 8)
                }

            case .offlineNotecardDraft:
                AccessibleLabeledField(L10n.Shell.OfflineOutbox.notecardTitleLabel.key) {
                    TextField(
                        text: $notecardTitle,
                        label: { Text(L10n.Shell.OfflineOutbox.notecardTitleLabel.key) }
                    )
                }
                AccessibleLabeledField(L10n.Shell.OfflineOutbox.notecardDescriptionLabel.key) {
                    TextField(
                        text: $notecardDescription,
                        label: { Text(L10n.Shell.OfflineOutbox.notecardDescriptionLabel.key) }
                    )
                }
                AccessibleLabeledField(L10n.Shell.OfflineOutbox.notecardBodyLabel.key) {
                    TextField(
                        text: $notecardBody,
                        axis: .vertical,
                        label: { Text(L10n.Shell.OfflineOutbox.notecardBodyLabel.key) }
                    )
                    .lineLimit(5 ... 12)
                }

            case .deferredOutfitEquip:
                AccessibleSwitchRow(
                    title: outfitReplace
                        ? L10n.Shell.OfflineOutbox.replaceOutfitMode.localized(in: locale)
                        : L10n.Shell.OfflineOutbox.addOutfitMode.localized(in: locale),
                    isOn: $outfitReplace
                )
            }

            if let validationError {
                Text(verbatim: validationError)
                    .linkpointFont(.caption)
                    .foregroundStyle(
                        theme.statusColor(
                            .error,
                            colourblindPreset: colourblindPreset,
                            highContrast: highContrast
                        )
                    )
            }

            Button(
                action: save,
                label: {
                    Text(L10n.Shell.OfflineOutbox.saveAction.key)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            )
            .buttonStyle(.borderedProminent)
        }
        .linkpointFormSurface()
        .linkpointSheetChrome(title: L10n.Shell.OfflineOutbox.editAction)
    }

    private func save() {
        let result: OfflineOutboxResult<OfflineOutboxItem>
        switch item.payload {
        case .queuedImReply:
            result = outboxStore.updateImReply(
                accountScope: accountScope,
                itemId: item.id,
                newBody: imBody
            )
        case .offlineNotecardDraft:
            result = outboxStore.updateNotecardDraft(
                accountScope: accountScope,
                itemId: item.id,
                title: notecardTitle,
                description: notecardDescription,
                bodyText: notecardBody
            )
        case .deferredOutfitEquip:
            result = outboxStore.updateOutfitEquipMode(
                accountScope: accountScope,
                itemId: item.id,
                replace: outfitReplace
            )
        }

        switch result {
        case .ok:
            onSaved()
        case .error(let code, _):
            switch code {
            case .encryptionUnavailable:
                validationError = L10n.Shell.OfflineOutbox.encryptionUnavailable.localized(in: locale)
            case .notecardTooLarge:
                validationError = L10n.Shell.OfflineOutbox.errorNotecardTooLarge.localized(in: locale)
            case .emptyContent, .invalidTarget, .itemNotFound, .queueFull:
                validationError = L10n.Shell.OfflineOutbox.errorEmptyContent.localized(in: locale)
            }
        }
    }
}

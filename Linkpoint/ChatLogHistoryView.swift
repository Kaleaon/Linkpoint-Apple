// Linkpoint for iOS — searchable chat & IM log history sheet
// (mirror cycle 340, Android a60b1d1c, v2.0.0.106).
//
// SwiftUI translation of Android `ChatLogHistorySheet`
// (PresenceAndLogsUi.kt:243-573): channel filter chips, search,
// newest-first transcript list, plain-text export, clear with
// confirm — in iOS parameters, never a copy of the Compose sheet:
//
// - Export: Android's SAF `CreateDocument` becomes SwiftUI
//   `fileExporter` (same "Save logs as text file" action, same
//   `linkpoint_chat_<safe>.txt` filename rule); Android's Share
//   intent (`ACTION_SEND` + `EXTRA_TEXT`) becomes `ShareLink` over
//   the export text itself (the OmnifilterViews.swift:546
//   precedent — no temp file, no share-sheet detour).
// - The sheet is a `NavigationStack` presented from the connected
//   view's "Chat logs" button (Android's "Logs" chip on
//   ChatScreen) — a sheet, never a floating desktop window.
// - 48pt touch targets, Dynamic Type honest, safe-area aware.
// - The record toggle is Android's `ThemedSwitchRow` in iOS form
//   (a `Toggle` with the same title, summary, and test tag).
//
// The sheet reads through the bridge only (`loadChatLogs` /
// `clearChatLogs` / `chatLogsEnabled` / `setChatLogsEnabled`) —
// it never touches the store or the file directly, so the
// per-account boundary stays in one place.

import SwiftUI
import UniformTypeIdentifiers

/// The plain-text export document for `fileExporter`: one `.txt`
/// file holding the filtered transcript (Android's SAF
/// `CreateDocument("text/plain")` in iOS form).
struct ChatLogTextDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }

    let text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        text = String(
            decoding: configuration.file.regularFileContents ?? Data(),
            as: UTF8.self
        )
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

/// Searchable, per-account app-private chat & IM log history.
struct ChatLogHistoryView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    @State private var allRecords: [ChatLogRecord] = []
    @State private var cachedChannels: [(key: String, label: String)] = [(key: ChatLogStore.channelAll, label: "All")]
    @State private var cachedFilteredChronological: [ChatLogRecord] = []
    @State private var cachedFilteredNewestFirst: [ChatLogRecord] = []
    @State private var loading = true
    @State private var clearing = false
    @State private var searchQuery: String
    @State private var selectedChannel: String
    @State private var statusMessage: String?
    @State private var confirmClear = false
    @State private var showingSaveExporter = false
    @State private var pendingExportDocument: ChatLogTextDocument?

    init(
        embeddedInNavigationStack: Bool = false,
        initialChannelKey: String? = nil,
        initialQuery: String? = nil
    ) {
        self.embeddedInNavigationStack = embeddedInNavigationStack
        let trimmedQuery = initialQuery?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedChannel = initialChannelKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        _searchQuery = State(initialValue: trimmedQuery)
        _selectedChannel = State(
            initialValue: trimmedChannel.isEmpty ? ChatLogStore.channelAll : trimmedChannel
        )
    }

    /// Recompute distinct channels ("All" first) from `allRecords`.
    private func recomputeChannels() {
        cachedChannels = ChatLogStore.channels(
            records: allRecords,
            allLabel: chatLogLabel(ChatLogChannelLabelPolicy.allKey)
        )
    }

    private func chatLogLabel(_ key: String) -> String {
        ChatLogChannelLabelPolicy.resolve(key: key) {
            AppLocalization.string($0, locale: locale)
        }
    }

    /// Recompute both chronological (export) and newest-first (display)
    /// filtered lists once per change to `allRecords`, `searchQuery`, or
    /// `selectedChannel`.
    private func recomputeFiltered() {
        let filtered = ChatLogStore.filter(
            records: allRecords, query: searchQuery, channelKey: selectedChannel
        )
        cachedFilteredChronological = filtered
        cachedFilteredNewestFirst = Array(filtered.reversed())
    }

    /// The selected channel's display label for the export header
    /// ("All Channels" when the All chip is selected — Android's
    /// `formatPlainTextExport` default).
    private var selectedChannelLabel: String {
        let storedLabel = cachedChannels.first {
            $0.key == selectedChannel
        }?.label
        return ChatLogChannelLabelPolicy.selectedLabel(
            channelKey: selectedChannel,
            storedLabel: storedLabel
        ) {
            AppLocalization.string($0, locale: locale)
        }
    }

    /// Lazy transferable item for `ShareLink` — defers plain-text
    /// transcript formatting until the user taps Share.
    private var shareTransferable: ChatLogExportTransferable {
        ChatLogExportTransferable(
            records: cachedFilteredChronological,
            accountLabel: socialChatStore.chatLogAccountLabel,
            channelLabel: selectedChannelLabel,
            authorYou: chatLogLabel(
                ChatLogChannelLabelPolicy.authorYouKey
            )
        )
    }

    /// Build the plain-text export on demand when the user taps Save.
    private func makeExportText() -> String {
        ChatLogStore.formatPlainTextExport(
            records: cachedFilteredChronological,
            accountLabel: socialChatStore.chatLogAccountLabel,
            channelLabel: selectedChannelLabel,
            authorYou: chatLogLabel(
                ChatLogChannelLabelPolicy.authorYouKey
            )
        )
    }

    /// The save filename (Android's rule verbatim: the account
    /// label with `[^A-Za-z0-9._-]` → `_`, blank → `"linkpoint"`).
    private var exportFileName: String {
        let safe = socialChatStore.chatLogAccountLabel
            .unicodeScalars
            .map { scalar -> Character in
                let v = scalar.value
                if (v >= 65 && v <= 90) || (v >= 97 && v <= 122)
                    || (v >= 48 && v <= 57) || v == 46 || v == 95 || v == 45 {
                    return Character(scalar)
                }
                return "_"
            }
            .reduce(into: "") { $0.append($1) }
        return "linkpoint_chat_\(safe.isEmpty ? "linkpoint" : safe).txt"
    }

    /// Short date + time, Android's `SHORT` / `SHORT` row stamp.
    private static let rowDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        logContent
            .linkpointSheetChrome(
                title: L10n.Shell.Ui.chatImLogs,
                dismissLabel: L10n.Common.close,
                dismissPlacement: .cancellationAction,
                embeddedInNavigationStack: embeddedInNavigationStack
            )
            .accessibilityIdentifier("chat_log_history_sheet")
            .onChange(of: searchQuery) { _, _ in
                recomputeFiltered()
            }
            .onChange(of: selectedChannel) { _, _ in
                recomputeFiltered()
            }
            .task {
                loading = true
                let loaded = await socialChatStore.loadChatLogs()
                guard !Task.isCancelled else { return }
                allRecords = loaded
                recomputeChannels()
                recomputeFiltered()
                loading = false
            }
    }

    private var logContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow
            AccessibleSwitchRow(
                title: L10n.Shell.Chat.recordLocalChatImsGroup.localized(in: locale),
                isOn: Binding(
                    get: { socialChatStore.chatLogsEnabled },
                    set: { socialChatStore.setChatLogsEnabled($0) }
                ),
                summary: L10n.Shell.Chat.savedPrivatelyOnThisDevice.localized(in: locale),
                accessibilityLabelOverride: "Record Local Chat, IMs and Group Chat",
                accessibilityIdentifier: "chat_logs_enable_switch"
            )
            searchField
            if cachedChannels.count > 1 {
                channelChips
            }
            if let statusMessage {
                Text(statusMessage)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L10n.Shell.Ui.chatLogStatus.formatted(in: locale, ["v1": "\(statusMessage)"]))
            }
            Divider()
            transcriptList
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 20)
        .navigationTitle(L10n.Shell.Ui.chatImLogs.key)
        .navigationBarTitleDisplayMode(.inline)
        .alert(L10n.Shell.Ui.clearChatLogs.key, isPresented: $confirmClear) {
            Button(L10n.Common.clear.key, role: .destructive) {
                guard !clearing else { return }
                clearing = true
                Task {
                    await socialChatStore.clearChatLogs()
                    guard !Task.isCancelled else {
                        clearing = false
                        return
                    }
                    allRecords = []
                    recomputeChannels()
                    recomputeFiltered()
                    statusMessage = L10n.Shell.Typed.Status.chatLogsCleared.localized(in: locale)
                    clearing = false
                }
            }
            Button(L10n.Common.cancel.key, role: .cancel) {}
        } message: {
            Text(AppLocalization.string("chatlog.delete_all_confirm", locale: locale, placeholders: ["account": socialChatStore.chatLogAccountLabel]))
        }
        .fileExporter(
            isPresented: $showingSaveExporter,
            document: pendingExportDocument,
            contentType: .plainText,
            defaultFilename: exportFileName
        ) { result in
            pendingExportDocument = nil
            switch result {
            case .success:
                statusMessage = L10n.Shell.Typed.Status.chatLogsSavedCount.formatted(in: locale, ["count": "\(cachedFilteredChronological.count)"])
            case .failure(let error):
                // s1996: cancelling the save panel is a
                // silent no-op, never an export failure.
                guard DocumentPickerFailurePolicy
                    .shouldSurfaceError(
                        for: DocumentPickerFailurePolicy
                            .outcome(for: error)
                    )
                else { break }
                statusMessage = L10n.Shell.Typed.Status.chatLogsExportFailed.formatted(in: locale, ["error": error.localizedDescription])
            }
        }
        .onChange(of: showingSaveExporter) { _, isPresented in
            if !isPresented {
                pendingExportDocument = nil
            }
        }
    }

    /// Title + account/count subtitle + Save / Share / Clear.
    private var headerRow: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey("social_presence_and_logs_chat_im_logs"))
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)
                Text(AppLocalization.string("chatlog.account_line_count", locale: locale, placeholders: ["account": socialChatStore.chatLogAccountLabel, "count": "\(allRecords.count)"]))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(L10n.Common.save.key) {
                pendingExportDocument = ChatLogTextDocument(text: makeExportText())
                showingSaveExporter = true
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .linkpointTouchTarget()
            .disabled(cachedFilteredChronological.isEmpty)
            .accessibilityIdentifier("chat_logs_save_button")
            .accessibilityLabel(L10n.Shell.Ui.saveLogsAsTextFile.key)
            ShareLink(
                L10n.Shell.Common.share.key,
                item: shareTransferable,
                subject: Text(
                    AppLocalization.string(
                        "chatlog.export_subject",
                        locale: locale,
                        placeholders: ["account": socialChatStore.chatLogAccountLabel]
                    )
                ),
                preview: SharePreview(
                    AppLocalization.string(
                        "chatlog.export_subject",
                        locale: locale,
                        placeholders: ["account": socialChatStore.chatLogAccountLabel]
                    )
                )
            )
            .buttonStyle(.bordered)
            .controlSize(.small)
            .linkpointTouchTarget()
            .disabled(cachedFilteredChronological.isEmpty)
            .accessibilityIdentifier("chat_logs_share_button")
            .accessibilityLabel(L10n.Shell.Ui.shareChatLogs.key)
            Button(L10n.Common.clear.key, role: .destructive) { confirmClear = true }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .linkpointTouchTarget()
                .disabled(allRecords.isEmpty || clearing)
                .accessibilityIdentifier("chat_logs_clear_button")
                .accessibilityLabel(L10n.Shell.Ui.clearChatLogs2.key)
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(L10n.Shell.Chat.filterByResidentChannelOr.key,
                      text: $searchQuery)
                .textFieldStyle(.plain)
                .accessibilityIdentifier("chat_logs_search_input")
                .accessibilityLabel(L10n.Shell.Ui.searchTranscripts.key)
            if !searchQuery.isEmpty {
                Button(L10n.Inventory.clearSearch.key) { searchQuery = "" }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Shell.Ui.clearLogSearch.key)
            }
        }
        .padding(8)
        .linkpointCardSurface(cornerRole: .small)
        // Bevel per-field adoption
        // (s2148): the chat-log
        // history search well
        // takes the s2066
        // text-field bevel host
        // (sunken, rimless,
        // enabled forwarded --
        // this field is never
        // disabled), following
        // s2138-s2147, c1201-c1203.
        // Applied after the card
        // surface so the overlay
        // matches the well. The
        // s2063 gate keeps every
        // non-skeuomorph pack on
        // the card surface above
        // unchanged; the overlay
        // is decorative and
        // hit-test-transparent,
        // so entry, the clear
        // sibling, and the touch
        // target are untouched.
        // Corner is the pack
        // cornerSmall floored at
        // 8 pt, 0 when the pack
        // geometry is
        // rectangular.
        .textFieldWellBevelHost(
            enabled: true,
            isRectangular: theme.layout.cornerSmall == 0,
            cornerSmallPt: theme.layout.cornerSmall)
    }

    private func channelChipTitle(
        _ channel: (key: String, label: String)
    ) -> String {
        ChatLogChannelLabelPolicy.chipTitle(
            channelKey: channel.key,
            storedLabel: channel.label,
            totalCount: allRecords.count
        ) {
            AppLocalization.string($0, locale: locale)
        }
    }

    /// Bounded channel strip (G-698-1): "All" pinned and the
    /// selected channel stay inline; extra channels fold into
    /// the "More log channels (n)" menu.
    private var channelChips: some View {
        BoundedFlowActionRow(
            items: cachedChannels.map { channel in
                BoundedFlowActionItem(
                    id: channel.key,
                    title: channelChipTitle(channel),
                    isSelected: selectedChannel == channel.key,
                    isPinned: channel.key == ChatLogStore.channelAll,
                    accessibilityIdentifier: "chat_logs_filter_\(channel.key)"
                )
            },
            overflowKind: .logChannels
        ) { item in
            selectedChannel = item.id
        }
    }

    @ViewBuilder
    private var transcriptList: some View {
        if loading {
            AccessibleLoadingStateView("Loading chat logs…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if cachedFilteredNewestFirst.isEmpty {
            Text(allRecords.isEmpty
                ? "No saved chat transcripts yet for this account."
                : "No log entries match your current filter.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            List(cachedFilteredNewestFirst) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(entry.senderName)
                            .linkpointFont(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(entry.outgoing ? Color.accentColor : Color.primary)
                            .lineLimit(1)
                        Spacer()
                        Text("\(entry.channelLabel) · \(Self.rowDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(entry.timestampMs) / 1000)))")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Text(entry.message)
                        .linkpointFont(.body)
                }
                .padding(.vertical, 4)
                .accessibilityLabel("\(entry.senderName), \(entry.channelLabel): \(entry.message)")
            }
            .listStyle(.plain)
            .linkpointFormSurface()
        }
    }
}

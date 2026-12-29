// ChatAutoReplaceSettingsView.swift — Firestorm-compatible chat auto-replace
// management UI for Settings (`SettingsDestination.chatAutoReplace`).
//
// Supports toggling live auto-replace, creating/deleting/reordering priority
// lists, editing keyword-replacement pairs via `AccessibleLabeledTextField`,
// and native `.fileImporter`/`.fileExporter` Firestorm `autoreplace.xml` sharing.

#if canImport(SwiftUI)
    import SwiftUI
    import UniformTypeIdentifiers

    /// Plain-text LLSD XML `FileDocument` for native `.fileExporter` sharing.
    struct AutoReplaceXmlDocument: FileDocument {
        static var readableContentTypes: [UTType] { [.xml, .plainText] }

        var xmlText: String

        init(xmlText: String = "") {
            self.xmlText = xmlText
        }

        init(configuration: ReadConfiguration) throws {
            guard let data = configuration.file.regularFileContents,
                  let text = String(data: data, encoding: .utf8)
            else {
                throw CocoaError(.fileReadCorruptFile)
            }
            self.xmlText = text
        }

        func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
            FileWrapper(regularFileWithContents: Data(xmlText.utf8))
        }
    }

    private struct AutoReplaceEntryEditorRequest: Identifiable {
        let id = UUID()
        let listName: String
        let originalKeyword: String?
        let initialKeyword: String
        let initialReplacement: String
    }

    /// Management screen for Firestorm-compatible chat auto-replace lists.
    struct ChatAutoReplaceSettingsView: View {
        @Environment(ChatAutoReplaceStore.self) private var injectedStore: ChatAutoReplaceStore?
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.locale) private var locale

        var embeddedInNavigationStack: Bool = false

        private var store: ChatAutoReplaceStore {
            injectedStore ?? .shared
        }

        @State private var selectedListName: String = ""
        @State private var statusBanner: String?
        @State private var statusIsError: Bool = false
        @State private var isImportingXml: Bool = false
        @State private var isExportingXml: Bool = false
        @State private var exportDocument = AutoReplaceXmlDocument()
        @State private var showingNewListSheet: Bool = false
        @State private var deleteCandidateList: AutoReplaceList?
        @State private var entryEditorRequest: AutoReplaceEntryEditorRequest?

        private var selectedList: AutoReplaceList? {
            store.lists.first(where: { $0.name == selectedListName }) ?? store.lists.first
        }

        var body: some View {
            settingsContent
                .linkpointSheetChrome(
                    title: L10n.Shell.AutoReplace.screenTitle,
                    embeddedInNavigationStack: embeddedInNavigationStack
                )
        }

        private var settingsContent: some View {
            List {
                masterToggleSection
                importExportSection
                if let statusBanner {
                    statusBannerSection(message: statusBanner, isError: statusIsError)
                }
                replacementListsSection
                if let activeList = selectedList {
                    entriesSection(for: activeList)
                }
            }
            .linkpointFormSurface()
            .linkpointScreenSurface()
            .accessibilityIdentifier("auto_replace_settings_screen")
            .onAppear {
                if selectedListName.isEmpty, let first = store.lists.first {
                    selectedListName = first.name
                }
            }
            .onChange(of: store.lists) { _, updated in
                if !updated.contains(where: { $0.name == selectedListName }) {
                    selectedListName = updated.first?.name ?? ""
                }
            }
            .fileImporter(
                isPresented: $isImportingXml,
                allowedContentTypes: [.xml, .plainText],
                allowsMultipleSelection: false
            ) { result in
                handleXmlImport(result)
            }
            .fileExporter(
                isPresented: $isExportingXml,
                document: exportDocument,
                contentType: .xml,
                defaultFilename: "autoreplace.xml"
            ) { result in
                switch result {
                case .success:
                    statusIsError = false
                    statusBanner = L10n.Shell.AutoReplace.exportSuccess.localized(in: locale)
                case .failure(let error):
                    // s1996: save-panel cancel is silent.
                    guard DocumentPickerFailurePolicy
                        .shouldSurfaceError(
                            for: DocumentPickerFailurePolicy
                                .outcome(for: error)
                        )
                    else { break }
                    statusIsError = true
                    statusBanner = L10n.Shell.AutoReplace.exportFailed.formatted(
                        in: locale,
                        values: ["detail": error.localizedDescription]
                    )
                }
            }
            .sheet(isPresented: $showingNewListSheet) {
                NewAutoReplaceListSheet(
                    existingNames: store.lists.map(\.name),
                    onCreate: { newName in
                        if store.addList(named: newName) {
                            selectedListName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                            showingNewListSheet = false
                        }
                    }
                )
                .linkpointScreenSurface()
            }
            .sheet(item: $entryEditorRequest) { request in
                AutoReplaceEntryEditorSheet(
                    request: request,
                    onSave: { keyword, replacement in
                        store.upsertEntry(
                            inList: request.listName,
                            originalKeyword: request.originalKeyword,
                            keyword: keyword,
                            replacement: replacement
                        )
                        entryEditorRequest = nil
                    },
                    onDelete: request.originalKeyword.map { original in
                        {
                            store.deleteEntry(inList: request.listName, keyword: original)
                            entryEditorRequest = nil
                        }
                    }
                )
                .linkpointScreenSurface()
            }
            .alert(
                L10n.Shell.AutoReplace.deleteListTitle.key,
                isPresented: Binding(
                    get: { deleteCandidateList != nil },
                    set: { presented in
                        if !presented { deleteCandidateList = nil }
                    }
                ),
                presenting: deleteCandidateList
            ) { candidate in
                Button(L10n.Shell.AutoReplace.deleteConfirm.key, role: .destructive) {
                    store.deleteList(named: candidate.name)
                    deleteCandidateList = nil
                }
                .accessibilityIdentifier("auto_replace_confirm_delete_list")
                Button(L10n.Shell.AutoReplace.cancel.key, role: .cancel) {
                    deleteCandidateList = nil
                }
            } message: { candidate in
                Text(
                    L10n.Shell.AutoReplace.deleteListMessage.formatted(
                        in: locale,
                        values: ["name": candidate.name]
                    )
                )
            }
        }

        // MARK: - Sections

        private var masterToggleSection: some View {
            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.AutoReplace.enableTitle.localized(in: locale),
                    isOn: Binding(
                        get: { store.isEnabled },
                        set: { store.setEnabled($0) }
                    ),
                    summary: L10n.Shell.AutoReplace.enableSubtitle.localized(in: locale),
                    accessibilityIdentifier: "auto_replace_master_switch"
                )
            }
        }

        private var importExportSection: some View {
            Section {
                HStack(spacing: 12) {
                    Button {
                        isImportingXml = true
                    } label: {
                        Label(L10n.Shell.AutoReplace.importList.key, systemImage: "square.and.arrow.down")
                            .linkpointFont(.subheadline)
                            .fontWeight(.medium)
                            .frame(
                                maxWidth: .infinity,
                                minHeight: AccessibleControlsDefaults.minControlRowHeight
                            )
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("auto_replace_import_button")

                    Button {
                        exportDocument = AutoReplaceXmlDocument(
                            xmlText: AutoReplaceLlsdCodec.exportToXml(store.lists)
                        )
                        isExportingXml = true
                    } label: {
                        Label(L10n.Shell.AutoReplace.exportList.key, systemImage: "square.and.arrow.up")
                            .linkpointFont(.subheadline)
                            .fontWeight(.medium)
                            .frame(
                                maxWidth: .infinity,
                                minHeight: AccessibleControlsDefaults.minControlRowHeight
                            )
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("auto_replace_export_button")
                }
            }
        }

        private func statusBannerSection(message: String, isError: Bool) -> some View {
            let scheme = theme.scheme
            return Section {
                Group {
                    if isError {
                        Text(message)
                            .linkpointFont(.footnote)
                            .foregroundStyle(scheme.onErrorContainer.color)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                            .linkpointAssertiveAlert(message)
                    } else {
                        Text(message)
                            .linkpointFont(.footnote)
                            .foregroundStyle(scheme.onPrimaryContainer.color)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                            .linkpointPoliteStatus(message)
                    }
                }
                .listRowBackground(isError ? scheme.errorContainer.color : scheme.primaryContainer.color)
                .accessibilityIdentifier("auto_replace_status_banner")
            }
        }

        private var replacementListsSection: some View {
            Section {
                if store.lists.isEmpty {
                    Text(L10n.Shell.AutoReplace.noLists.key)
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(store.lists.enumerated()), id: \.element.name) { index, list in
                        listRow(list: list, index: index)
                    }
                    .onMove { offsets, destination in
                        store.moveLists(fromOffsets: offsets, toOffset: destination)
                    }
                }
            } header: {
                HStack {
                    Text(L10n.Shell.AutoReplace.listsHeader.key)
                        .linkpointFont(.footnote)
                        .linkpointHeading(.h2)
                    Spacer()
                    Button {
                        showingNewListSheet = true
                    } label: {
                        Label(L10n.Shell.AutoReplace.newList.key, systemImage: "plus")
                            .linkpointFont(.footnote)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    }
                    .accessibilityIdentifier("auto_replace_new_list_button")
                }
            }
        }

        private func listRow(list: AutoReplaceList, index: Int) -> some View {
            let isSelected = selectedList?.name == list.name
            let countKey = list.entries.count == 1
                ? L10n.Shell.AutoReplace.entryCountOne
                : L10n.Shell.AutoReplace.entryCountOther
            let countText = countKey.formatted(in: locale, values: ["count": "\(list.entries.count)"])

            return HStack(spacing: 8) {
                Button {
                    selectedListName = list.name
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isSelected ? theme.scheme.primary.color : .secondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(list.name)
                                .linkpointFont(.body)
                                .fontWeight(isSelected ? .semibold : .regular)
                                .foregroundStyle(.primary)
                            Text(countText)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(
                        maxWidth: .infinity,
                        minHeight: AccessibleControlsDefaults.minControlRowHeight,
                        alignment: .leading
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.linkpointFocusable)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("auto_replace_list_card_\(list.name)")

                Button {
                    store.moveList(at: index, delta: -1)
                } label: {
                    Image(systemName: "arrow.up")
                        .frame(
                            minWidth: AccessibleControlsDefaults.minControlRowHeight,
                            minHeight: AccessibleControlsDefaults.minControlRowHeight
                        )
                }
                .buttonStyle(.linkpointFocusable)
                .disabled(index == 0)
                .accessibilityLabel(
                    L10n.Shell.AutoReplace.moveUpA11y.formatted(in: locale, values: ["name": list.name])
                )
                .accessibilityIdentifier("auto_replace_move_up_\(list.name)")

                Button {
                    store.moveList(at: index, delta: 1)
                } label: {
                    Image(systemName: "arrow.down")
                        .frame(
                            minWidth: AccessibleControlsDefaults.minControlRowHeight,
                            minHeight: AccessibleControlsDefaults.minControlRowHeight
                        )
                }
                .buttonStyle(.linkpointFocusable)
                .disabled(index >= store.lists.count - 1)
                .accessibilityLabel(
                    L10n.Shell.AutoReplace.moveDownA11y.formatted(in: locale, values: ["name": list.name])
                )
                .accessibilityIdentifier("auto_replace_move_down_\(list.name)")

                Button(role: .destructive) {
                    deleteCandidateList = list
                } label: {
                    Image(systemName: "trash")
                        .frame(
                            minWidth: AccessibleControlsDefaults.minControlRowHeight,
                            minHeight: AccessibleControlsDefaults.minControlRowHeight
                        )
                }
                .buttonStyle(.linkpointFocusable)
                .accessibilityLabel(
                    L10n.Shell.AutoReplace.deleteListA11y.formatted(in: locale, values: ["name": list.name])
                )
                .accessibilityIdentifier("auto_replace_delete_list_\(list.name)")
            }
        }

        private func entriesSection(for list: AutoReplaceList) -> some View {
            let sortedKeywords = list.entries.keys.sorted()
            return Section {
                if sortedKeywords.isEmpty {
                    Text(L10n.Shell.AutoReplace.noEntries.key)
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sortedKeywords, id: \.self) { keyword in
                        let replacement = list.entries[keyword] ?? ""
                        Button {
                            entryEditorRequest = AutoReplaceEntryEditorRequest(
                                listName: list.name,
                                originalKeyword: keyword,
                                initialKeyword: keyword,
                                initialReplacement: replacement
                            )
                        } label: {
                            HStack(spacing: 8) {
                                Text(keyword)
                                    .linkpointFont(.body)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.primary)
                                Text(verbatim: "→")
                                    .linkpointFont(.body)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                                Text(replacement)
                                    .linkpointFont(.body)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer()
                                Image(systemName: "pencil")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.linkpointFocusable)
                        .accessibilityLabel(
                            L10n.Shell.AutoReplace.editEntryA11y.formatted(
                                in: locale,
                                values: ["keyword": keyword]
                            )
                        )
                        .accessibilityIdentifier("auto_replace_entry_row_\(keyword)")
                    }
                }
            } header: {
                HStack {
                    Text(
                        L10n.Shell.AutoReplace.entriesInList.formatted(
                            in: locale,
                            values: ["name": list.name]
                        )
                    )
                    .linkpointFont(.footnote)
                    .linkpointHeading(.h2)
                    Spacer()
                    Button {
                        entryEditorRequest = AutoReplaceEntryEditorRequest(
                            listName: list.name,
                            originalKeyword: nil,
                            initialKeyword: "",
                            initialReplacement: ""
                        )
                    } label: {
                        Label(L10n.Shell.AutoReplace.addEntry.key, systemImage: "plus")
                            .linkpointFont(.footnote)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    }
                    .accessibilityIdentifier("auto_replace_add_entry_button")
                }
            }
        }

        // MARK: - XML Import

        private func handleXmlImport(_ result: Result<[URL], Error>) {
            switch result {
            case .failure(let error):
                guard DocumentPickerFailurePolicy
                    .shouldSurfaceError(
                        for: DocumentPickerFailurePolicy
                            .outcome(for: error)
                    )
                else { return }
                statusIsError = true
                statusBanner = L10n.Shell.AutoReplace.importReadError.formatted(
                    in: locale,
                    values: ["detail": error.localizedDescription]
                )
            case .success(let urls):
                guard let url = urls.first else { return }
                let didAccess = url.startAccessingSecurityScopedResource()
                defer {
                    if didAccess {
                        url.stopAccessingSecurityScopedResource()
                    }
                }
                do {
                    let resourceValues = try url.resourceValues(forKeys: [.fileSizeKey])
                    if let fileSize = resourceValues.fileSize,
                       fileSize > AutoReplaceLlsdCodec.maxImportBytes {
                        statusIsError = true
                        statusBanner = L10n.Shell.AutoReplace.importTooLarge.localized(in: locale)
                        return
                    }
                    let data = try Data(contentsOf: url)
                    switch AutoReplaceLlsdCodec.importFromXmlData(data) {
                    case .success(let parsedLists):
                        store.importLists(parsedLists)
                        if let first = parsedLists.first {
                            selectedListName = first.name
                        }
                        statusIsError = false
                        let key = parsedLists.count == 1
                            ? L10n.Shell.AutoReplace.importSuccessOne
                            : L10n.Shell.AutoReplace.importSuccessOther
                        statusBanner = key.formatted(
                            in: locale,
                            values: ["count": "\(parsedLists.count)"]
                        )
                    case .failure(_, let reason, let debugMessage):
                        statusIsError = true
                        statusBanner = formatImportFailure(reason: reason, debugMessage: debugMessage)
                    }
                } catch {
                    statusIsError = true
                    statusBanner = L10n.Shell.AutoReplace.importReadError.formatted(
                        in: locale,
                        values: ["detail": error.localizedDescription]
                    )
                }
            }
        }

        private func formatImportFailure(
            reason: AutoReplaceImportFailureReason,
            debugMessage: String
        ) -> String {
            switch reason {
            case .emptyInput:
                return L10n.Shell.AutoReplace.importEmpty.localized(in: locale)
            case .tooLarge:
                return L10n.Shell.AutoReplace.importTooLarge.localized(in: locale)
            case .malformedXml:
                return L10n.Shell.AutoReplace.importMalformed.formatted(
                    in: locale,
                    values: ["detail": debugMessage]
                )
            case .rootElementNotMap, .missingExpectedKeys:
                return L10n.Shell.AutoReplace.importInvalidSchema.localized(in: locale)
            case .noValidLists:
                return L10n.Shell.AutoReplace.importNoLists.localized(in: locale)
            }
        }
    }

    // MARK: - Sheets

    private struct NewAutoReplaceListSheet: View {
        @Environment(\.locale) private var locale
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.linkpointHighContrast) private var highContrast
        @Environment(\.linkpointColourblindPreset) private var colourblindPreset

        let existingNames: [String]
        let onCreate: (String) -> Void

        @State private var name: String = ""
        @State private var errorMessage: String?

        var body: some View {
            Form {
                Section {
                    // Bevel per-field adoption
                    // (session s2179): the
                    // auto-replace new-list name
                    // well takes the s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true, the
                    // sheet carries no disabled
                    // gate on the field), host
                    // on the field control
                    // inside the min-height
                    // frame, caption label
                    // outside the overlay, per
                    // field not to the card.
                    // The s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is decorative
                    // and hit-test-transparent,
                    // name binding, identifier,
                    // error clearing and the
                    // keyword/replacement
                    // siblings untouched.
                    AccessibleLabeledTextField(
                        L10n.Shell.AutoReplace.listNameLabel.key,
                        text: $name,
                        accessibilityIdentifier: "auto_replace_new_list_name_input",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .onChange(of: name) { _, _ in
                        errorMessage = nil
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                            .linkpointAssertiveAlert(errorMessage)
                    }
                }
            }
            .linkpointFormSurface()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Shell.AutoReplace.create.key) {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.isEmpty {
                            errorMessage = L10n.Shell.AutoReplace.listNameEmptyError.localized(in: locale)
                        } else if existingNames.contains(where: {
                            $0.caseInsensitiveCompare(trimmed) == .orderedSame
                        }) {
                            errorMessage = L10n.Shell.AutoReplace.listNameDuplicateError.localized(in: locale)
                        } else {
                            onCreate(trimmed)
                        }
                    }
                    .accessibilityIdentifier("auto_replace_create_list_confirm")
                }
            }
            .linkpointSheetChrome(
                title: L10n.Shell.AutoReplace.newListDialogTitle,
                dismissLabel: L10n.Shell.AutoReplace.cancel,
                dismissPlacement: .cancellationAction
            )
        }
    }

    private struct AutoReplaceEntryEditorSheet: View {
        @Environment(\.locale) private var locale
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.linkpointHighContrast) private var highContrast
        @Environment(\.linkpointColourblindPreset) private var colourblindPreset

        let request: AutoReplaceEntryEditorRequest
        let onSave: (String, String) -> Void
        let onDelete: (() -> Void)?

        @State private var keyword: String
        @State private var replacement: String
        @State private var errorMessage: String?

        init(
            request: AutoReplaceEntryEditorRequest,
            onSave: @escaping (String, String) -> Void,
            onDelete: (() -> Void)?
        ) {
            self.request = request
            self.onSave = onSave
            self.onDelete = onDelete
            self._keyword = State(initialValue: request.initialKeyword)
            self._replacement = State(initialValue: request.initialReplacement)
        }

        var body: some View {
            Form {
                Section {
                    // Bevel per-field adoption
                    // (session s2180): the
                    // auto-replace entry keyword
                    // well takes the s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true, the
                    // sheet carries no disabled
                    // gate on the field), host
                    // on the field control
                    // inside the min-height
                    // frame, caption label
                    // outside the overlay, per
                    // field not to the card.
                    // The s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is decorative
                    // and hit-test-transparent,
                    // keyword binding,
                    // identifier, error
                    // clearing and the
                    // replacement sibling
                    // untouched.
                    AccessibleLabeledTextField(
                        L10n.Shell.AutoReplace.keywordLabel.key,
                        text: $keyword,
                        accessibilityIdentifier: "auto_replace_entry_keyword_input",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .onChange(of: keyword) { _, _ in errorMessage = nil }

                    // Bevel per-field adoption
                    // (session s2181): the
                    // auto-replace entry
                    // replacement well takes
                    // the s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true, the
                    // sheet carries no disabled
                    // gate on the field), host
                    // on the field control
                    // inside the min-height
                    // frame, caption label
                    // outside the overlay, per
                    // field not to the card.
                    // The s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is decorative
                    // and hit-test-transparent,
                    // replacement binding,
                    // identifier, error
                    // clearing and the keyword
                    // sibling untouched;
                    // ChatAutoReplaceSettingsView
                    // labeled fields complete.
                    AccessibleLabeledTextField(
                        L10n.Shell.AutoReplace.replacementLabel.key,
                        text: $replacement,
                        accessibilityIdentifier: "auto_replace_entry_replacement_input",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .onChange(of: replacement) { _, _ in errorMessage = nil }

                    if let errorMessage {
                        Text(errorMessage)
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                            .linkpointAssertiveAlert(errorMessage)
                    }
                }

                if let onDelete {
                    Section {
                        Button(L10n.Shell.AutoReplace.deleteEntry.key, role: .destructive) {
                            onDelete()
                        }
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .accessibilityIdentifier("auto_replace_delete_entry_button")
                    }
                }
            }
            .linkpointFormSurface()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Shell.AutoReplace.save.key) {
                        let cleanKeyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                        if cleanKeyword.isEmpty {
                            errorMessage = L10n.Shell.AutoReplace.keywordEmptyError.localized(in: locale)
                        } else if replacement.isEmpty {
                            errorMessage = L10n.Shell.AutoReplace.replacementEmptyError.localized(in: locale)
                        } else {
                            onSave(cleanKeyword, replacement)
                        }
                    }
                    .accessibilityIdentifier("auto_replace_save_entry_confirm")
                }
            }
            .linkpointSheetChrome(
                title: request.originalKeyword == nil
                    ? L10n.Shell.AutoReplace.addEntryDialogTitle
                    : L10n.Shell.AutoReplace.editEntryDialogTitle,
                dismissLabel: L10n.Shell.AutoReplace.cancel,
                dismissPlacement: .cancellationAction
            )
        }
    }
#endif

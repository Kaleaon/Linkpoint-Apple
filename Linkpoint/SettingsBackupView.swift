// Linkpoint for iOS — Backup & Restore settings UI (`SettingsDestination.backupAndRestore`)
// and pre-login restore sheet (`LoginView`).
//
// Exports a versioned JSON backup bundle via SwiftUI `.fileExporter` and imports
// via `.fileImporter` with a fail-closed 10 MB cap, showing export date, app
// version, included accounts, selective group toggles (`AccessibleSwitchRow`),
// and merge/replace conflict resolution before applying changes.

import SwiftUI
import UniformTypeIdentifiers

/// `FileDocument` wrapper for exporting/importing `.json` Linkpoint settings backups.
struct SettingsBackupJSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data = Data("{}".utf8)) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = contents
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Settings Backup & Selective Restore screen, presented either inside
/// `UnifiedSettingsHubView` (`embeddedInNavigationStack: true`) or as a
/// pre-login sheet from `LoginView` (`preLoginMode: true`).
struct SettingsBackupView: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    var embeddedInNavigationStack: Bool = false
    var preLoginMode: Bool = false
    var onRestoreCompleted: (() -> Void)?

    @State private var isExporting = false
    @State private var isImporting = false
    @State private var exportDocument = SettingsBackupJSONDocument()
    @State private var exportFilename = SettingsBackupStore.defaultExportFilename()

    @State private var pendingBundle: SettingsBackupBundle?
    @State private var pendingPreview: SettingsBackupPreview?
    @State private var selectedGroups: Set<SettingsBackupGroup> = []
    @State private var conflictMode: SettingsBackupConflictMode = .merge

    @State private var statusBanner: String?
    @State private var statusIsError = false

    @State private var resetSelectedGroups: Set<SettingsBackupGroup> = Set(SettingsBackupGroup.allCases)
    @State private var pendingResetGroups: Set<SettingsBackupGroup>?
    @State private var showResetConfirmation = false
    @State private var activeResetSnapshot: SettingsResetSnapshot?

    private var screenTitleKey: L10nKey {
        preLoginMode ? L10n.Shell.Backup.preLoginTitle : L10n.Shell.Backup.screenTitle
    }

    var body: some View {
        backupContent
            .linkpointSheetChrome(
                title: screenTitleKey,
                embeddedInNavigationStack: embeddedInNavigationStack
            )
    }

    private var backupContent: some View {
        List {
            if let statusBanner {
                statusBannerSection(message: statusBanner, isError: statusIsError)
            }

            if !preLoginMode {
                exportSection
            }

            importSection

            if let preview = pendingPreview {
                previewMetadataSection(preview: preview)
                selectiveGroupsSection(preview: preview)
                conflictModeSection
                applyActionsSection
            }

            resetSection
        }
        .linkpointFormSurface()
        .linkpointScreenSurface()
        .accessibilityIdentifier("settings_backup_screen")
        .confirmationDialog(
            L10n.Shell.Backup.resetConfirmTitle.key,
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.Shell.Backup.resetConfirmAction.key, role: .destructive) {
                if let groups = pendingResetGroups {
                    performReset(groups: groups)
                }
                pendingResetGroups = nil
            }
            Button(L10n.Shell.Backup.cancelPreviewAction.key, role: .cancel) {
                pendingResetGroups = nil
            }
        } message: {
            Text(L10n.Shell.Backup.resetConfirmMessage.key)
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: exportFilename
        ) { result in
            switch result {
            case .success:
                statusIsError = false
                statusBanner = L10n.Shell.Backup.exportSuccess.localized(in: locale)
            case let .failure(error):
                // s1996: save-panel cancel leaves the
                // prior banner untouched (c1095 policy).
                guard DocumentPickerFailurePolicy
                    .shouldSurfaceError(
                        for: DocumentPickerFailurePolicy
                            .outcome(for: error)
                    )
                else { break }
                statusIsError = true
                statusBanner = L10n.Shell.Backup.exportFailed.formatted(
                    in: locale,
                    values: ["detail": error.localizedDescription]
                )
            }
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            handleImportSelection(result)
        }
    }

    // MARK: - Sections

    private var exportSection: some View {
        Section {
            Button {
                prepareExport()
            } label: {
                Label(L10n.Shell.Backup.exportAction.key, systemImage: "square.and.arrow.up")
                    .linkpointFont(.subheadline)
                    .fontWeight(.medium)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: AccessibleControlsDefaults.minControlRowHeight
                    )
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("settings_backup_export_button")
        } header: {
            Text(L10n.Shell.Backup.exportHeader.key)
        } footer: {
            Text(L10n.Shell.Backup.exportFooter.key)
                .linkpointFont(.footnote)
        }
    }

    private var importSection: some View {
        Section {
            Button {
                isImporting = true
            } label: {
                Label(L10n.Shell.Backup.chooseFileAction.key, systemImage: "square.and.arrow.down")
                    .linkpointFont(.subheadline)
                    .fontWeight(.medium)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: AccessibleControlsDefaults.minControlRowHeight
                    )
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("settings_backup_import_button")
        } header: {
            Text(L10n.Shell.Backup.importHeader.key)
        } footer: {
            Text(L10n.Shell.Backup.importFooter.key)
                .linkpointFont(.footnote)
        }
    }

    private func previewMetadataSection(preview: SettingsBackupPreview) -> some View {
        Section {
            LabeledContent {
                Text(verbatim: formattedExportDate(preview.exportedAtISO8601))
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } label: {
                Text(L10n.Shell.Backup.exportedDateLabel.key)
                    .linkpointFont(.subheadline)
            }

            LabeledContent {
                Text(verbatim: preview.appVersion)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } label: {
                Text(L10n.Shell.Backup.appVersionLabel.key)
                    .linkpointFont(.subheadline)
            }

            LabeledContent {
                if preview.includedAccounts.isEmpty {
                    Text(L10n.Shell.Backup.noAccountsIncluded.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text(verbatim: preview.includedAccounts.joined(separator: ", "))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            } label: {
                Text(L10n.Shell.Backup.includedAccountsLabel.key)
                    .linkpointFont(.subheadline)
            }
        } header: {
            Text(L10n.Shell.Backup.previewHeader.key)
        }
    }

    private func selectiveGroupsSection(preview: SettingsBackupPreview) -> some View {
        Section {
            if preview.availableGroups.contains(.globalSettings) {
                AccessibleSwitchRow(
                    title: L10n.Shell.Backup.groupGlobalTitle.localized(in: locale),
                    isOn: groupBinding(for: .globalSettings),
                    summary: L10n.Shell.Backup.groupGlobalSummary.formatted(
                        in: locale,
                        values: [
                            "grids": "\(preview.customGridCount)",
                            "profiles": "\(preview.loginProfileCount)",
                        ]
                    ),
                    accessibilityIdentifier: "settings_backup_group_global_switch"
                )
            }

            if preview.availableGroups.contains(.accountPreferences) {
                AccessibleSwitchRow(
                    title: L10n.Shell.Backup.groupPreferencesTitle.localized(in: locale),
                    isOn: groupBinding(for: .accountPreferences),
                    summary: L10n.Shell.Backup.groupPreferencesSummary.formatted(
                        in: locale,
                        values: [
                            "count": "\(preview.preferenceEntryCount)",
                            "domains": "\(preview.preferenceDomainCounts.count)",
                        ]
                    ),
                    accessibilityIdentifier: "settings_backup_group_preferences_switch"
                )
            }

            if preview.availableGroups.contains(.accountFiles) {
                AccessibleSwitchRow(
                    title: L10n.Shell.Backup.groupFilesTitle.localized(in: locale),
                    isOn: groupBinding(for: .accountFiles),
                    summary: L10n.Shell.Backup.groupFilesSummary.formatted(
                        in: locale,
                        values: [
                            "count": "\(preview.fileEntryCount)",
                            "categories": "\(preview.fileCategoryCounts.count)",
                        ]
                    ),
                    accessibilityIdentifier: "settings_backup_group_files_switch"
                )
            }
        } header: {
            Text(L10n.Shell.Backup.groupsHeader.key)
        }
    }

    private var conflictModeSection: some View {
        Section {
            Picker(L10n.Shell.Backup.conflictModeLabel.key, selection: $conflictMode) {
                Text(L10n.Shell.Backup.conflictMerge.key)
                    .tag(SettingsBackupConflictMode.merge)
                Text(L10n.Shell.Backup.conflictReplace.key)
                    .tag(SettingsBackupConflictMode.replace)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("settings_backup_conflict_mode_picker")
        } header: {
            Text(L10n.Shell.Backup.conflictModeHeader.key)
        } footer: {
            Text(L10n.Shell.Backup.conflictModeFooter.key)
                .linkpointFont(.footnote)
        }
    }

    private var applyActionsSection: some View {
        Section {
            Button {
                applyPendingRestore()
            } label: {
                Label(L10n.Shell.Backup.applyRestoreAction.key, systemImage: "arrow.counterclockwise.circle.fill")
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: AccessibleControlsDefaults.minControlRowHeight
                    )
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedGroups.isEmpty)
            .accessibilityIdentifier("settings_backup_apply_restore_button")

            Button(role: .cancel) {
                clearPendingPreview()
            } label: {
                Text(L10n.Shell.Backup.cancelPreviewAction.key)
                    .linkpointFont(.subheadline)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: AccessibleControlsDefaults.minControlRowHeight
                    )
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("settings_backup_cancel_preview_button")
        }
    }

    private var resetSection: some View {
        Section {
            AccessibleSwitchRow(
                title: L10n.Shell.Backup.groupGlobalTitle.localized(in: locale),
                isOn: resetGroupBinding(for: .globalSettings),
                accessibilityIdentifier: "settings_backup_reset_global_switch"
            )

            AccessibleSwitchRow(
                title: L10n.Shell.Backup.groupPreferencesTitle.localized(in: locale),
                isOn: resetGroupBinding(for: .accountPreferences),
                accessibilityIdentifier: "settings_backup_reset_preferences_switch"
            )

            AccessibleSwitchRow(
                title: L10n.Shell.Backup.groupFilesTitle.localized(in: locale),
                isOn: resetGroupBinding(for: .accountFiles),
                accessibilityIdentifier: "settings_backup_reset_files_switch"
            )

            Button(role: .destructive) {
                pendingResetGroups = resetSelectedGroups
                showResetConfirmation = true
            } label: {
                Label(
                    L10n.Shell.Backup.resetSelectedAction.key,
                    systemImage: LinkpointIcons.Action.resetUndo.systemName
                )
                    .linkpointFont(.subheadline)
                    .fontWeight(.medium)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: AccessibleControlsDefaults.minControlRowHeight
                    )
            }
            .buttonStyle(.bordered)
            .disabled(resetSelectedGroups.isEmpty)
            .accessibilityIdentifier("settings_backup_reset_selected_button")

            Button(role: .destructive) {
                pendingResetGroups = Set(SettingsBackupGroup.allCases)
                showResetConfirmation = true
            } label: {
                Label(
                    L10n.Shell.Backup.resetAllAction.key,
                    systemImage: LinkpointIcons.Action.deleteOutline.systemName
                )
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: AccessibleControlsDefaults.minControlRowHeight
                    )
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("settings_backup_reset_all_button")
        } header: {
            Text(L10n.Shell.Backup.resetHeader.key)
        } footer: {
            Text(L10n.Shell.Backup.resetFooter.key)
                .linkpointFont(.footnote)
        }
    }

    private func statusBannerSection(message: String, isError: Bool) -> some View {
        let scheme = theme.scheme
        return Section {
            VStack(alignment: .leading, spacing: 8) {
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

                if !isError, activeResetSnapshot != nil {
                    Button {
                        undoLastReset()
                    } label: {
                        Label {
                            Text(L10n.Shell.Backup.undoResetAction.key)
                        } icon: {
                            LinkpointIconImage(LinkpointIcons.Action.undo)
                        }
                            .linkpointFont(.footnote)
                            .fontWeight(.semibold)
                            .frame(
                                maxWidth: .infinity,
                                minHeight: AccessibleControlsDefaults.minControlRowHeight
                            )
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("settings_backup_undo_reset_button")
                }
            }
            .listRowBackground(
                isError
                    ? scheme.errorContainer.color
                    : scheme.primaryContainer.color
            )
            .accessibilityIdentifier(
                isError
                    ? "settings_backup_error_banner"
                    : "settings_backup_status_banner"
            )
        }
    }

    // MARK: - Actions

    private func groupBinding(for group: SettingsBackupGroup) -> Binding<Bool> {
        Binding(
            get: { selectedGroups.contains(group) },
            set: { enabled in
                if enabled {
                    selectedGroups.insert(group)
                } else {
                    selectedGroups.remove(group)
                }
            }
        )
    }

    private func prepareExport() {
        do {
            let data = try SettingsBackupStore.exportData()
            exportDocument = SettingsBackupJSONDocument(data: data)
            exportFilename = SettingsBackupStore.defaultExportFilename()
            isExporting = true
        } catch {
            statusIsError = true
            statusBanner = L10n.Shell.Backup.exportFailed.formatted(
                in: locale,
                values: ["detail": error.localizedDescription]
            )
        }
    }

    private func handleImportSelection(_ result: Result<[URL], Error>) {
        switch result {
        case let .failure(error):
            guard DocumentPickerFailurePolicy
                .shouldSurfaceError(
                    for: DocumentPickerFailurePolicy
                        .outcome(for: error)
                )
            else { return }
            statusIsError = true
            statusBanner = L10n.Shell.Backup.importFailed.formatted(
                in: locale,
                values: ["detail": error.localizedDescription]
            )
        case let .success(urls):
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
                   fileSize > SettingsBackupStore.maxImportByteCount {
                    throw SettingsBackupError.fileTooLarge(
                        byteCount: fileSize,
                        maxBytes: SettingsBackupStore.maxImportByteCount
                    )
                }
                let data = try Data(contentsOf: url)
                let bundle = try SettingsBackupStore.decodeBundle(from: data)
                let preview = SettingsBackupStore.preview(for: bundle)
                guard !preview.isEmpty else {
                    clearPendingPreview()
                    statusIsError = true
                    statusBanner = L10n.Shell.Backup.emptyBackupError.localized(in: locale)
                    return
                }
                pendingBundle = bundle
                pendingPreview = preview
                selectedGroups = preview.availableGroups
                statusIsError = false
                statusBanner = nil
            } catch {
                clearPendingPreview()
                statusIsError = true
                statusBanner = L10n.Shell.Backup.importFailed.formatted(
                    in: locale,
                    values: ["detail": error.localizedDescription]
                )
            }
        }
    }

    private func applyPendingRestore() {
        guard let bundle = pendingBundle else { return }
        do {
            let report = try SettingsBackupStore.restore(
                bundle,
                selectedGroups: selectedGroups,
                conflictMode: conflictMode,
                customDomainSanitizers: Self.appLayerDomainSanitizers()
            )
            renderingSettingsStore.reloadPersistedPreferencesForActiveAccount()
            socialChatStore.reloadPersistedPreferencesForActiveAccount()
            onRestoreCompleted?()
            clearPendingPreview()
            statusIsError = false
            statusBanner = L10n.Shell.Backup.restoreSuccess.formatted(
                in: locale,
                values: [
                    "grids": "\(report.restoredCustomGridCount)",
                    "profiles": "\(report.restoredLoginProfileCount)",
                    "prefs": "\(report.restoredPreferenceCount)",
                    "files": "\(report.restoredFileCount)",
                ]
            )
        } catch {
            statusIsError = true
            statusBanner = L10n.Shell.Backup.restoreFailed.formatted(
                in: locale,
                values: ["detail": error.localizedDescription]
            )
        }
    }

    private func resetGroupBinding(for group: SettingsBackupGroup) -> Binding<Bool> {
        Binding(
            get: { resetSelectedGroups.contains(group) },
            set: { enabled in
                if enabled {
                    resetSelectedGroups.insert(group)
                } else {
                    resetSelectedGroups.remove(group)
                }
            }
        )
    }

    private func performReset(groups: Set<SettingsBackupGroup>) {
        do {
            let report = try SettingsBackupStore.reset(groups: groups)
            activeResetSnapshot = report.rollbackSnapshot
            renderingSettingsStore.reloadPersistedPreferencesForActiveAccount()
            socialChatStore.reloadPersistedPreferencesForActiveAccount()
            onRestoreCompleted?()
            statusIsError = false
            statusBanner = L10n.Shell.Backup.resetSuccess.formatted(
                in: locale,
                values: [
                    "groups": "\(report.resetGroups.count)",
                ]
            )
        } catch {
            statusIsError = true
            statusBanner = L10n.Shell.Backup.resetFailed.formatted(
                in: locale,
                values: ["detail": error.localizedDescription]
            )
        }
    }

    private func undoLastReset() {
        guard let snapshot = activeResetSnapshot else { return }
        do {
            _ = try SettingsBackupStore.restoreRollback(
                snapshot,
                customDomainSanitizers: Self.appLayerDomainSanitizers()
            )
            activeResetSnapshot = nil
            renderingSettingsStore.reloadPersistedPreferencesForActiveAccount()
            socialChatStore.reloadPersistedPreferencesForActiveAccount()
            onRestoreCompleted?()
            statusIsError = false
            statusBanner = L10n.Shell.Backup.undoResetSuccess.localized(in: locale)
        } catch {
            statusIsError = true
            statusBanner = L10n.Shell.Backup.restoreFailed.formatted(
                in: locale,
                values: ["detail": error.localizedDescription]
            )
        }
    }

    private func clearPendingPreview() {
        pendingBundle = nil
        pendingPreview = nil
        selectedGroups = []
    }

    private func formattedExportDate(_ isoString: String) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        guard let date = iso.date(from: isoString) else {
            return isoString
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    /// Registers `AccountJSONPreferences.normalizedForPersistence()` sanitizers
    /// for the five app-only preference types excluded from `LinkpointCore`.
    private static func appLayerDomainSanitizers() -> [String: (String) -> String?] {
        [
            AnimeshPreferences.prefsDomain: { sanitizeJSON(AnimeshPreferences.self, payload: $0) },
            CmdLinePreferences.prefsDomain: { sanitizeJSON(CmdLinePreferences.self, payload: $0) },
            MacroPreferences.prefsDomain: { sanitizeJSON(MacroPreferences.self, payload: $0) },
            OmnifilterPreferences.prefsDomain: { sanitizeJSON(OmnifilterPreferences.self, payload: $0) },
            "textmode": { raw in
                TextModePreferences.parse(raw).serialize()
            },
        ]
    }

    private static func sanitizeJSON<T: AccountJSONPreferences>(
        _ type: T.Type,
        payload: String
    ) -> String? {
        guard let data = payload.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(T.self, from: data)
        else {
            return nil
        }
        let normalized = decoded.normalizedForPersistence()
        guard let encoded = try? JSONEncoder().encode(normalized),
              let text = String(data: encoded, encoding: .utf8)
        else {
            return nil
        }
        return text
    }
}

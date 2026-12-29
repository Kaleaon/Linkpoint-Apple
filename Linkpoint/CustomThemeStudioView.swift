// Linkpoint for iOS — Native SwiftUI Custom Theme Studio tab.
//
// Provides the "Customize" tab inside `AppearanceView`:
// - 48-character Theme Name editor with live `N/48` counter
// - 2-column grid of all 15 editable color token swatches backed by native
//   SwiftUI `ColorPicker` (Spectrum / Grid / Sliders / Hex / Eyedropper)
// - Live amber WCAG AA (4.5:1) Low Contrast warning banner across all 18 pairs
// - Dismissible import/export error alert and status confirmation banner
// - Footer actions: Save, Share Link (`ShareLink`), Export JSON (`.fileExporter`),
//   Import JSON (`.fileImporter`, fail-closed 500 KB cap), and Reset

import SwiftUI
import UniformTypeIdentifiers

/// `FileDocument` wrapper for exporting/importing v1 `.linkpoint-theme.json` files.
struct CustomThemeJSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var jsonText: String

    init(jsonText: String) {
        self.jsonText = jsonText
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8)
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.jsonText = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(jsonText.utf8))
    }
}

/// Native SwiftUI Custom Theme Studio tab rendered inside `AppearanceView`.
struct CustomThemeStudioView: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.self) private var environment

    @Binding var draftState: CustomThemeDraftState

    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var isExportingJSON = false
    @State private var isImportingJSON = false
    @State private var exportDocument = CustomThemeJSONDocument(jsonText: "{}")
    @State private var actionHapticCount = 0
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    private static let minTouchTarget: CGFloat = 48

    private var draftTheme: CustomTheme {
        draftState.draftTheme
    }

    private var activePalette: PaletteDef {
        Palettes.byKey(renderingSettingsStore.appearancePaletteKey)
    }

    private var fallbackColors: [String: String] {
        CustomThemeCodec.fallbackColors(for: activePalette, draftTheme: draftTheme)
    }

    private var contrastWarnings: [ThemeContrastWarning] {
        CustomThemeCodec.auditCustomThemeContrast(
            colors: draftTheme.colors,
            fallbackColors: fallbackColors
        )
    }

    private var shareURL: URL? {
        URL(string: CustomThemeCodec.encodeShareLink(draftTheme))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let errorMessage {
                errorBanner(message: errorMessage)
            }

            if let statusMessage {
                statusBanner(message: statusMessage)
            }

            themeNameSection

            if !contrastWarnings.isEmpty {
                lowContrastWarningBanner
            }

            colorTokensSection

            Divider()
                .background(theme.scheme.outlineVariant.color)

            footerActionsSection
        }
        .destructiveConfirmation($pendingDestructiveAction)
        .fileExporter(
            isPresented: $isExportingJSON,
            document: exportDocument,
            contentType: .json,
            defaultFilename: CustomThemeCodec.exportFileName(for: draftTheme)
        ) { result in
            switch result {
            case .success:
                errorMessage = nil
                statusMessage = L10n.Shell.Appearance.statusExported.localized(in: locale)
            case let .failure(error):
                // s1996: save-panel cancel leaves both
                // status and error untouched.
                guard DocumentPickerFailurePolicy
                    .shouldSurfaceError(
                        for: DocumentPickerFailurePolicy
                            .outcome(for: error)
                    )
                else { break }
                statusMessage = nil
                errorMessage = L10n.Shell.Appearance.errorExportFailed.formatted(
                    in: locale,
                    ["detail": error.localizedDescription]
                )
            }
        }
        .fileImporter(
            isPresented: $isImportingJSON,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            handleImportResult(result)
        }
    }

    // MARK: - Sections

    private var themeNameSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                AccessibleSectionHeader(
                    L10n.Shell.Appearance.themeNameLabel.localized(in: locale),
                    level: .h2,
                    useThemeHeaderCasing: true,
                    font: .headline,
                    fontWeight: .semibold,
                    foregroundColor: theme.scheme.primary.color
                )
                Spacer()
                Text(
                    L10n.Shell.Appearance.themeNameCounter.formatted(
                        in: locale,
                        [
                            "count": "\(draftTheme.name.count)",
                            "max": "\(CustomThemeCodec.maxThemeNameLength)",
                        ]
                    )
                )
                .linkpointMonospacedFont(.caption)
                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                .accessibilityIdentifier("custom_theme_name_counter")
            }

            // Bevel per-field adoption
            // (mirror cycle 1228): the
            // custom theme name well
            // takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true, the
            // field carries no disabled
            // gate), host on the field
            // control inside the
            // min-height frame, caption
            // label outside the
            // overlay, per field not to
            // the section. The s2063
            // gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // label, theme-name binding,
            // prompt, accessibility
            // label/hint/identifier,
            // minHeight and the padded
            // background/clip/overlay
            // modifiers untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Appearance.themeNameLabel.key,
                text: themeNameBinding,
                prompt: L10n.Shell.Appearance.themeNamePlaceholder.key,
                accessibilityLabel: L10n.Shell.Appearance.themeNameLabel.key,
                accessibilityHint: L10n.Shell.Appearance.themeNameHint.formatted(
                    in: locale,
                    ["max": "\(CustomThemeCodec.maxThemeNameLength)"]
                ),
                accessibilityIdentifier: "custom_theme_name_field",
                minHeight: Self.minTouchTarget,
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(theme.scheme.surfaceContainerLow.color)
            .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
            .overlay {
                RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                    .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
            }
        }
    }

    private var themeNameBinding: Binding<String> {
        Binding(
            get: { draftTheme.name },
            set: { newValue in
                let capped = String(newValue.prefix(CustomThemeCodec.maxThemeNameLength))
                var updated = draftTheme
                updated.active = true
                updated.name = capped
                draftState.applyEdit(updated)
                statusMessage = nil
                renderingSettingsStore.setCustomThemePreview(updated)
            }
        )
    }

    private var lowContrastWarningBanner: some View {
        let warnBg = ColorContrast.blend(theme.scheme.surfaceContainerHigh, theme.extra.warn, fraction: 0.22)
        let warnFg = ColorContrast.ensureMinContrast(
            fg: theme.extra.warn,
            bg: warnBg,
            minRatio: ColorContrast.wcagAAText
        )
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(warnFg.color)
                    .accessibilityHidden(true)
                Text(
                    L10n.Shell.Appearance.lowContrastTitle.formatted(
                        in: locale,
                        ["count": "\(contrastWarnings.count)"]
                    )
                )
                .linkpointFont(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(warnFg.color)
                .linkpointHeading(.h3)
                Spacer()
            }

            Text(L10n.Shell.Appearance.lowContrastSubtitle.key)
                .linkpointFont(.caption)
                .foregroundStyle(theme.scheme.onSurface.color)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(contrastWarnings) { warning in
                    Text(
                        L10n.Shell.Appearance.lowContrastPairItem.formatted(
                            in: locale,
                            [
                                "pair": warning.label,
                                "ratio": warning.formattedRatio,
                            ]
                        )
                    )
                    .linkpointMonospacedFont(.caption2)
                    .foregroundStyle(theme.scheme.onSurface.color)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(warnBg.color)
        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                .stroke(theme.extra.warn.color, lineWidth: 1.5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("custom_theme_low_contrast_banner")
    }

    private func errorBanner(message: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "exclamationmark.octagon.fill")
                .foregroundStyle(theme.scheme.onErrorContainer.color)
                .accessibilityHidden(true)
            Text(message)
                .linkpointFont(.caption)
                .foregroundStyle(theme.scheme.onErrorContainer.color)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                errorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .linkpointFont(.caption)
                    .fontWeight(.bold)
                    .foregroundStyle(theme.scheme.onErrorContainer.color)
                    .frame(minWidth: Self.minTouchTarget, minHeight: Self.minTouchTarget)
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityLabel(L10n.Shell.Appearance.dismissErrorLabel.key)
            .accessibilityIdentifier("custom_theme_dismiss_error_button")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .background(theme.scheme.errorContainer.color)
        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                .stroke(theme.scheme.error.color, lineWidth: 1)
        }
        .accessibilityIdentifier("custom_theme_error_banner")
    }

    private func statusBanner(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(theme.extra.ok.color)
                .accessibilityHidden(true)
            Text(message)
                .linkpointFont(.caption)
                .foregroundStyle(theme.scheme.onSurface.color)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(theme.scheme.surfaceContainerLow.color)
        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                .stroke(theme.extra.ok.color.opacity(0.6), lineWidth: 1)
        }
        .accessibilityIdentifier("custom_theme_status_banner")
    }

    private var colorTokensSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            AccessibleSectionHeader(
                L10n.Shell.Appearance.colorTokensSection.localized(in: locale),
                level: .h2,
                useThemeHeaderCasing: true,
                font: .headline,
                fontWeight: .semibold,
                foregroundColor: theme.scheme.primary.color
            )
            Text(L10n.Shell.Appearance.colorTokensSubtitle.key)
                .linkpointFont(.caption)
                .foregroundStyle(theme.scheme.onSurfaceVariant.color)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10),
                ],
                spacing: 10
            ) {
                ForEach(CustomThemeCodec.editableThemeTokens) { token in
                    tokenSwatchCell(for: token)
                }
            }
        }
    }

    private func tokenSwatchCell(for token: EditableThemeToken) -> some View {
        let hex = draftTheme.colors[token.key]
            ?? fallbackColors[token.key]
            ?? "#000000"
        let rgb = CustomThemeCodec.parseHexToRGB(hex) ?? .black
        let binding = colorBinding(for: token, fallbackRGB: rgb)

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(token.label)
                        .linkpointFont(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .lineLimit(1)
                    if token.optional {
                        Text(L10n.Shell.Appearance.optionalBadge.key)
                            .linkpointFont(.caption2)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                            .lineLimit(1)
                    }
                }
                Text(hex)
                    .linkpointMonospacedFont(.caption2)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            ColorPicker(selection: binding, supportsOpacity: false) {
                EmptyView()
            }
            .labelsHidden()
            .frame(minWidth: Self.minTouchTarget, minHeight: Self.minTouchTarget)
            .accessibilityLabel(
                L10n.Shell.Appearance.colorSwatchA11yLabel.formatted(
                    in: locale,
                    ["label": token.label, "hex": hex]
                )
            )
            .accessibilityHint(
                L10n.Shell.Appearance.colorSwatchHint.formatted(
                    in: locale,
                    ["label": token.label]
                )
            )
            .accessibilityIdentifier("custom_theme_swatch_\(token.key)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .frame(minHeight: Self.minTouchTarget + 8)
        .background(theme.scheme.surfaceContainerLow.color)
        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
        }
    }

    private func colorBinding(
        for token: EditableThemeToken,
        fallbackRGB: LinkpointRGB
    ) -> Binding<Color> {
        Binding(
            get: { fallbackRGB.color },
            set: { newColor in
                let resolved = newColor.resolve(in: environment)
                let rgb = LinkpointRGB(
                    red: Double(min(max(resolved.red, 0), 1)),
                    green: Double(min(max(resolved.green, 0), 1)),
                    blue: Double(min(max(resolved.blue, 0), 1))
                )
                let hex = CustomThemeCodec.rgbToHex(rgb)
                var updated = draftTheme
                updated.active = true
                updated.colors[token.key] = hex
                draftState.applyEdit(updated)
                errorMessage = nil
                statusMessage = nil
                renderingSettingsStore.setCustomThemePreview(updated)
            }
        )
    }

    private var footerActionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    actionHapticCount += 1
                    saveCurrentDraft()
                } label: {
                    Label(L10n.Shell.Appearance.actionSave.key, systemImage: "checkmark.circle.fill")
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: Self.minTouchTarget)
                        .foregroundStyle(theme.scheme.onPrimary.color)
                        .background(theme.scheme.primary.color)
                        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                }
                .buttonStyle(.linkpointFocusable(cornerRadius: theme.layout.cornerSmall))
                .accessibilityIdentifier("custom_theme_save_button")

                if let shareURL {
                    ShareLink(item: shareURL) {
                        Label(L10n.Shell.Appearance.actionShareLink.key, systemImage: "square.and.arrow.up")
                            .linkpointFont(.subheadline)
                            .fontWeight(.medium)
                            .frame(maxWidth: .infinity, minHeight: Self.minTouchTarget)
                            .foregroundStyle(theme.scheme.primary.color)
                            .background(theme.scheme.surfaceContainerLow.color)
                            .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                            .overlay {
                                RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                                    .stroke(theme.scheme.primary.color, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.linkpointFocusable(cornerRadius: theme.layout.cornerSmall))
                    .accessibilityIdentifier("custom_theme_share_button")
                }
            }

            HStack(spacing: 10) {
                Button {
                    actionHapticCount += 1
                    exportDocument = CustomThemeJSONDocument(
                        jsonText: CustomThemeCodec.toJsonString(
                            draftTheme, pretty: true,
                            localizedDefaultName: L10n.Shell.Appearance
                                .themeNamePlaceholder
                                .localized(in: locale)
                        )
                    )
                    isExportingJSON = true
                } label: {
                    Label(L10n.Shell.Appearance.actionExportJson.key, systemImage: "arrow.up.doc")
                        .linkpointFont(.footnote)
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity, minHeight: Self.minTouchTarget)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .background(theme.scheme.surfaceContainerLow.color)
                        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                        .overlay {
                            RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                                .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
                        }
                }
                .buttonStyle(.linkpointFocusable(cornerRadius: theme.layout.cornerSmall))
                .accessibilityIdentifier("custom_theme_export_button")

                Button {
                    actionHapticCount += 1
                    isImportingJSON = true
                } label: {
                    Label(L10n.Shell.Appearance.actionImportJson.key, systemImage: "arrow.down.doc")
                        .linkpointFont(.footnote)
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity, minHeight: Self.minTouchTarget)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .background(theme.scheme.surfaceContainerLow.color)
                        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                        .overlay {
                            RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                                .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
                        }
                }
                .buttonStyle(.linkpointFocusable(cornerRadius: theme.layout.cornerSmall))
                .accessibilityIdentifier("custom_theme_import_button")

                Button(role: .destructive) {
                    actionHapticCount += 1
                    pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
                        .resetCustomTheme,
                        cancelLabel: L10n.Common.cancel.localized(in: locale)
                    ) {
                        resetCurrentDraft()
                    }
                } label: {
                    Label(L10n.Shell.Appearance.actionReset.key, systemImage: "arrow.counterclockwise")
                        .linkpointFont(.footnote)
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity, minHeight: Self.minTouchTarget)
                        .foregroundStyle(theme.scheme.error.color)
                        .background(theme.scheme.surfaceContainerLow.color)
                        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                        .overlay {
                            RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                                .stroke(theme.scheme.error.color.opacity(0.6), lineWidth: 1)
                        }
                }
                .buttonStyle(.linkpointFocusable(cornerRadius: theme.layout.cornerSmall))
                .accessibilityIdentifier("custom_theme_reset_button")
            }
        }
        .gatedSensoryFeedback(.impact(weight: .light), trigger: actionHapticCount)
    }

    // MARK: - Actions

    private func saveCurrentDraft() {
        let toSave = CustomTheme(
            version: CustomThemeCodec.schemaVersion,
            active: true,
            name: CustomThemeCodec.normalizeThemeName(
                draftTheme.name,
                localizedDefaultName: L10n.Shell.Appearance
                    .themeNamePlaceholder.localized(in: locale)
            ),
            colors: draftTheme.colors
        )
        draftState.markSaved(toSave)
        renderingSettingsStore.saveCustomTheme(toSave)
        errorMessage = nil
        statusMessage = L10n.Shell.Appearance.statusSaved.localized(in: locale)
    }

    private func resetCurrentDraft() {
        renderingSettingsStore.resetCustomTheme()
        draftState.markReset(palette: activePalette)
        errorMessage = nil
        statusMessage = L10n.Shell.Appearance.statusReset.localized(in: locale)
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case let .failure(error):
            guard DocumentPickerFailurePolicy
                .shouldSurfaceError(
                    for: DocumentPickerFailurePolicy
                        .outcome(for: error)
                )
            else { return }
            statusMessage = nil
            errorMessage = L10n.Shell.Appearance.errorImportFailed.formatted(
                in: locale,
                ["detail": error.localizedDescription]
            )
        case let .success(urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
               let fileSize = values.fileSize,
               fileSize > CustomThemeCodec.maxThemeFileSize {
                statusMessage = nil
                errorMessage = L10n.Shell.Appearance.errorImportTooLarge.localized(in: locale)
                return
            }
            guard let handle = try? FileHandle(forReadingFrom: url) else {
                statusMessage = nil
                errorMessage = L10n.Shell.Appearance.errorImportUnreadable.localized(in: locale)
                return
            }
            defer {
                try? handle.close()
            }
            let data: Data
            do {
                data = try handle.read(upToCount: CustomThemeCodec.maxThemeFileSize + 1) ?? Data()
            } catch {
                statusMessage = nil
                errorMessage = L10n.Shell.Appearance.errorImportUnreadable.localized(in: locale)
                return
            }
            if data.count > CustomThemeCodec.maxThemeFileSize {
                statusMessage = nil
                errorMessage = L10n.Shell.Appearance.errorImportTooLarge.localized(in: locale)
                return
            }
            guard let rawJson = String(data: data, encoding: .utf8) else {
                statusMessage = nil
                errorMessage = L10n.Shell.Appearance.errorImportUnreadable.localized(in: locale)
                return
            }
            let validation = renderingSettingsStore.importCustomThemeJson(rawJson)
            if validation.valid, let imported = validation.theme {
                draftState.markSaved(imported)
                errorMessage = nil
                statusMessage = L10n.Shell.Appearance.statusImported.formatted(
                    in: locale,
                    ["name": imported.name]
                )
            } else {
                statusMessage = nil
                errorMessage = validation.errors.joined(separator: "; ")
            }
        }
    }
}

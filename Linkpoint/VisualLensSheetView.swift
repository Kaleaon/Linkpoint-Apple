// VisualLensSheetView.swift — Results sheet for Visual Lens OCR, QR detection,
// actionable SLURL/ViewerUri/web links, copy/ShareLink, crop rescan, and
// on-device Apple Translation (iOS 18+ inline translationTask & iOS 17.4+ sheet).

import SwiftUI
#if canImport(Translation)
    import Translation
#endif

/// Sheet presenting Visual Lens scan results, detected SLURL/ViewerUri/QR actions,
/// selectable OCR text with Copy & `ShareLink`, source switching / crop rescan,
/// and non-blocking on-device Apple `Translation`.
struct VisualLensSheetView: View {
    let title: String
    let scanState: VisualLensScanState
    let canSwitchToPrimTexture: Bool
    let statusNotice: VisualLensStatusNotice?
    let onSwitchToPrimTexture: () -> Void
    let onRescanCrop: () -> Void
    let onRetryScan: () -> Void
    let onRecaptureViewport: () -> Void
    let onActionItemTap: (VisualLensActionItem) -> Void
    let onCopyText: (String) -> Void
    let onDismiss: () -> Void

    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                sourceControlHeader

                if let statusNotice, !statusNotice.message.isEmpty {
                    statusNoticeBanner(statusNotice)
                }

                switch scanState {
                case .loading:
                    loadingCard
                case .empty(_, _, let failedEngines):
                    if !failedEngines.isEmpty {
                        partialFailureNotice(failedEngines)
                    }
                    emptyCard
                case .error(_, _, let reason):
                    errorCard(reason: reason)
                case .content(let result, let failedEngines):
                    if !failedEngines.isEmpty {
                        partialFailureNotice(failedEngines)
                    }
                    if !result.actionItems.isEmpty {
                        detectedActionsSection(items: result.actionItems)
                    }
                    if !result.extractedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        recognizedTextSection(text: result.extractedText)
                    }
                }
            }
            .padding(16)
        }
        .linkpointScreenSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: title,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction,
            onDismiss: onDismiss
        )
        .accessibilityIdentifier("visual_lens_sheet")
    }

    // MARK: - Header & Source Switcher

    private var sourceControlHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(
                scanState.sourceKind == .primTexture
                    ? L10n.Shell.VisualLens.sourcePrimTexture.key
                    : L10n.Shell.VisualLens.sourceViewportCrop.key
            )
            .linkpointFont(.caption)
            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            .accessibilityIdentifier("visual_lens_source_subtitle")

            HStack(spacing: 8) {
                if canSwitchToPrimTexture {
                    Button {
                        if scanState.sourceKind != .primTexture {
                            onSwitchToPrimTexture()
                        }
                    } label: {
                        Label(
                            L10n.Shell.VisualLens.switchToPrimTexture.key,
                            systemImage: "square.on.square"
                        )
                        .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(
                        scanState.sourceKind == .primTexture
                            ? .borderedProminent
                            : .bordered
                    )
                    .accessibilityLabel(L10n.Shell.VisualLens.switchToPrimTexture.key)
                    .accessibilityIdentifier("visual_lens_source_prim_button")
                }

                Button(action: onRescanCrop) {
                    Label(
                        scanState.sourceKind == .viewportCrop
                            ? L10n.Shell.VisualLens.rescanCrop.key
                            : L10n.Shell.VisualLens.switchToViewportCrop.key,
                        systemImage: "crop"
                    )
                    .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(
                    scanState.sourceKind == .viewportCrop
                        ? .borderedProminent
                        : .bordered
                )
                .accessibilityLabel(L10n.Shell.VisualLens.rescanCrop.key)
                .accessibilityIdentifier("visual_lens_rescan_crop_button")
            }

            if let fallbackKey = fallbackDescriptionKey(for: scanState.fallbackReason) {
                Text(fallbackKey.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .accessibilityIdentifier("visual_lens_fallback_reason")
            }
        }
    }

    private func statusNoticeBanner(_ notice: VisualLensStatusNotice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(notice.message)
                .linkpointFont(.caption)
                .foregroundStyle(
                    notice.copyableUri != nil
                        ? theme.scheme.error.color
                        : theme.scheme.primary.color
                )
                .accessibilityIdentifier("visual_lens_status_notice")

            if let copyableUri = notice.copyableUri, !copyableUri.isEmpty {
                Button {
                    onCopyText(copyableUri)
                } label: {
                    Label(L10n.Shell.VisualLens.copyLink.key, systemImage: "doc.on.doc")
                        .frame(minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.VisualLens.copyLink.key)
                .accessibilityIdentifier("visual_lens_status_copy_link_button")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .linkpointCardSurface()
    }

    // MARK: - States

    private var loadingCard: some View {
        HStack(spacing: 12) {
            ProgressView()
                .accessibilityHidden(true)
            Text(L10n.Shell.VisualLens.scanning.key)
                .linkpointFont(.body)
                .foregroundStyle(theme.scheme.onSurface.color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .linkpointCardSurface()
        .accessibilityIdentifier("visual_lens_scanning_indicator")
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.Shell.VisualLens.emptyMessage.key)
                .linkpointFont(.body)
                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                .accessibilityIdentifier("visual_lens_empty_notice")

            Button(action: onRescanCrop) {
                Label(
                    scanState.sourceKind == .primTexture
                        ? L10n.Shell.VisualLens.tryViewportCrop.key
                        : L10n.Shell.VisualLens.rescanCrop.key,
                    systemImage: "crop"
                )
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel(L10n.Shell.VisualLens.rescanCrop.key)
            .accessibilityIdentifier("visual_lens_empty_rescan_button")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .linkpointCardSurface()
        .accessibilityIdentifier("visual_lens_empty_state")
    }

    private func errorCard(reason: VisualLensScanFailureReason) -> some View {
        let errorKey: L10nKey = switch reason {
        case .captureFailed:
            L10n.Shell.VisualLens.errorCaptureFailed
        case .cropFailed:
            L10n.Shell.VisualLens.errorCropFailed
        case .enginesFailed:
            L10n.Shell.VisualLens.errorEnginesFailed
        }

        return VStack(alignment: .leading, spacing: 12) {
            Text(errorKey.key)
                .linkpointFont(.body)
                .foregroundStyle(theme.scheme.error.color)
                .accessibilityIdentifier("visual_lens_error_message")

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 110), spacing: 8)],
                spacing: 8
            ) {
                Button(action: onRetryScan) {
                    Label(L10n.Shell.VisualLens.retryScan.key, systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(L10n.Shell.VisualLens.retryScan.key)
                .accessibilityIdentifier("visual_lens_error_retry_button")

                Button(action: onRescanCrop) {
                    Label(L10n.Shell.VisualLens.rescanCrop.key, systemImage: "crop")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.VisualLens.rescanCrop.key)
                .accessibilityIdentifier("visual_lens_error_rescan_button")

                Button(action: onRecaptureViewport) {
                    Label(L10n.Shell.VisualLens.recaptureViewport.key, systemImage: "camera")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.VisualLens.recaptureViewport.key)
                .accessibilityIdentifier("visual_lens_error_recapture_button")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .linkpointCardSurface()
        .accessibilityIdentifier("visual_lens_error_state")
    }

    @ViewBuilder
    private func partialFailureNotice(_ failedEngines: Set<VisualLensEngineFailure>) -> some View {
        if failedEngines.contains(.ocr) {
            Text(L10n.Shell.VisualLens.partialOcrFailed.key)
                .linkpointFont(.caption)
                .foregroundStyle(theme.scheme.error.color)
                .accessibilityIdentifier("visual_lens_partial_failure_notice")
        } else if failedEngines.contains(.qr) {
            Text(L10n.Shell.VisualLens.partialQrFailed.key)
                .linkpointFont(.caption)
                .foregroundStyle(theme.scheme.error.color)
                .accessibilityIdentifier("visual_lens_partial_failure_notice")
        }
    }

    // MARK: - Detected Actions

    private func detectedActionsSection(items: [VisualLensActionItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Shell.VisualLens.sectionActions.key)
                .linkpointFont(.headline)
                .linkpointHeading(.h3)
                .foregroundStyle(theme.scheme.onSurface.color)

            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                Button {
                    onActionItemTap(item)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: actionSystemImage(for: item))
                            .foregroundStyle(theme.scheme.primary.color)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(actionTitle(for: item))
                                .linkpointFont(.subheadline)
                                .foregroundStyle(theme.scheme.onSurface.color)
                                .lineLimit(1)
                            Text(item.displayValue)
                                .linkpointFont(.caption)
                                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward")
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("\(actionTitle(for: item)): \(item.displayValue)")
                .accessibilityIdentifier("visual_lens_action_\(index)")
            }
        }
        .accessibilityIdentifier("visual_lens_actions_section")
    }

    // MARK: - Recognized Text & Translation

    private func recognizedTextSection(text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.Shell.VisualLens.sectionText.key)
                .linkpointFont(.headline)
                .linkpointHeading(.h3)
                .foregroundStyle(theme.scheme.onSurface.color)

            Text(text)
                .linkpointFont(.body)
                .foregroundStyle(theme.scheme.onSurface.color)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .linkpointCardSurface()
                .accessibilityIdentifier("visual_lens_recognized_text")

            HStack(spacing: 8) {
                Button {
                    onCopyText(text)
                } label: {
                    Label(L10n.Shell.VisualLens.copyText.key, systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.VisualLens.copyText.key)
                .accessibilityIdentifier("visual_lens_copy_text_button")

                ShareLink(item: text) {
                    Label(L10n.Shell.VisualLens.shareText.key, systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.VisualLens.shareText.key)
                .accessibilityIdentifier("visual_lens_share_text_button")
            }

            #if canImport(Translation)
                if #available(iOS 18.0, macOS 15.0, visionOS 2.0, *) {
                    VisualLensInlineTranslationControl(
                        sourceText: text,
                        targetLanguage: locale.language
                    )
                } else if #available(iOS 17.4, macOS 14.4, visionOS 2.0, *) {
                    VisualLensSheetTranslationButton(sourceText: text)
                }
            #endif
        }
        .accessibilityIdentifier("visual_lens_text_section")
    }

    // MARK: - Helpers

    private func fallbackDescriptionKey(for reason: VisualLensFallbackReason) -> L10nKey? {
        switch reason {
        case .none:
            return nil
        case .nonStandardUv:
            return L10n.Shell.VisualLens.fallbackNonStandardUv
        case .animatedTexture:
            return L10n.Shell.VisualLens.fallbackAnimatedTexture
        case .sharedMediaFace:
            return L10n.Shell.VisualLens.fallbackSharedMedia
        case .noTextureEntry, .blankOrNullTexture, .textureUnavailable:
            return L10n.Shell.VisualLens.fallbackTextureUnavailable
        }
    }

    private func actionSystemImage(for item: VisualLensActionItem) -> String {
        switch item {
        case .slurl:
            return "mappin.and.ellipse"
        case .viewerUri(_, let uri, _):
            switch uri {
            case .teleport:
                return "mappin.and.ellipse"
            case .worldmap:
                return "map"
            case .agent:
                return "person.crop.circle"
            case .group:
                return "person.3"
            case .parcel:
                return "square.dashed"
            case .chat:
                return "bubble.left.and.bubble.right"
            case .objectIm:
                return "cube"
            }
        case .webUrl:
            return "globe"
        case .pairing, .plainQr:
            return "qrcode"
        }
    }

    private func actionTitle(for item: VisualLensActionItem) -> String {
        switch item {
        case .slurl(_, let destination, _):
            return "\(L10n.Shell.VisualLens.actionOpenSlurl.localized(in: locale)) · \(destination.toDisplayLabel())"
        case .viewerUri:
            return L10n.Shell.VisualLens.actionOpenViewerUri.localized(in: locale)
        case .webUrl:
            return L10n.Shell.VisualLens.actionOpenWebUrl.localized(in: locale)
        case .pairing(_, let payload):
            return "\(L10n.Shell.VisualLens.actionCopyPairing.localized(in: locale)) · \(payload.displaySummary)"
        case .plainQr:
            return L10n.Shell.VisualLens.actionCopyQr.localized(in: locale)
        }
    }
}

#if canImport(Translation)
    @available(iOS 18.0, macOS 15.0, visionOS 2.0, *)
    private struct VisualLensInlineTranslationControl: View {
        let sourceText: String
        let targetLanguage: Locale.Language

        @Environment(\.linkpointTheme) private var theme

        @State private var configuration: TranslationSession.Configuration?
        @State private var translatedText: String?
        @State private var isTranslating = false
        @State private var showingOriginal = false
        @State private var unavailableNotice = false

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        if translatedText != nil {
                            showingOriginal.toggle()
                        } else {
                            requestTranslation()
                        }
                    } label: {
                        Label(
                            buttonTitleKey.key,
                            systemImage: "character.bubble"
                        )
                        .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isTranslating)
                    .accessibilityLabel(buttonTitleKey.key)
                    .accessibilityIdentifier("visual_lens_translate_button")
                }

                if isTranslating {
                    HStack(spacing: 8) {
                        ProgressView()
                            .accessibilityHidden(true)
                        Text(L10n.Shell.VisualLens.translating.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    }
                    .accessibilityIdentifier("visual_lens_translating_indicator")
                }

                if let translatedText, !showingOriginal, !translatedText.isEmpty {
                    Text(translatedText)
                        .linkpointFont(.body)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .linkpointCardSurface()
                        .accessibilityIdentifier("visual_lens_translated_text")
                }

                if unavailableNotice {
                    Text(L10n.Shell.VisualLens.translationUnavailable.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .accessibilityIdentifier("visual_lens_translation_unavailable")
                }
            }
            .onChange(of: sourceText) { _, _ in
                translatedText = nil
                showingOriginal = false
                unavailableNotice = false
                isTranslating = false
            }
            .translationTask(configuration) { session in
                await MainActor.run {
                    isTranslating = true
                    unavailableNotice = false
                }
                do {
                    let response = try await session.translate(sourceText)
                    let trimmed = response.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
                    await MainActor.run {
                        isTranslating = false
                        if !trimmed.isEmpty {
                            translatedText = trimmed
                            showingOriginal = false
                        } else {
                            unavailableNotice = true
                        }
                    }
                } catch {
                    // Non-blocking: missing language packs or unsupported pairs leave original text intact.
                    await MainActor.run {
                        isTranslating = false
                        unavailableNotice = true
                    }
                }
            }
        }

        private var buttonTitleKey: L10nKey {
            if isTranslating {
                return L10n.Shell.VisualLens.translating
            }
            if translatedText != nil {
                return showingOriginal
                    ? L10n.Shell.VisualLens.showTranslation
                    : L10n.Shell.VisualLens.showOriginal
            }
            return L10n.Shell.VisualLens.translateText
        }

        private func requestTranslation() {
            unavailableNotice = false
            if configuration == nil {
                configuration = TranslationSession.Configuration(
                    source: nil,
                    target: targetLanguage
                )
            } else {
                configuration?.invalidate()
            }
        }
    }

    @available(iOS 17.4, macOS 14.4, visionOS 2.0, *)
    private struct VisualLensSheetTranslationButton: View {
        let sourceText: String
        @State private var showingSheet = false

        var body: some View {
            Button {
                showingSheet = true
            } label: {
                Label(L10n.Shell.VisualLens.translateText.key, systemImage: "character.bubble")
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel(L10n.Shell.VisualLens.translateText.key)
            .accessibilityIdentifier("visual_lens_translate_sheet_button")
            .translationPresentation(isPresented: $showingSheet, text: sourceText)
        }
    }
#endif

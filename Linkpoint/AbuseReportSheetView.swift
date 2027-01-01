// AbuseReportSheetView.swift — Shared native SwiftUI Report Abuse composer
// backed by `AbuseReportModel`, `SnapshotCaptureLogic` / `InventoryCapabilityUploadClient`
// zero-fee screenshot attachment, and `SocialChatStore` -> `SessionBridge` `UserReport` dispatch.

import Foundation
import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

@MainActor
struct AbuseReportSheetView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    let prefill: AbuseReportPrefill
    var onSubmitted: ((String) -> Void)?

    @State private var draft: AbuseReportDraft
    @State private var xText: String
    @State private var yText: String
    @State private var zText: String
    @State private var screenshotState: AbuseReportScreenshotState = .idle
    @State private var isSubmitting = false
    @State private var submissionResult: AbuseReportSubmissionResult?
    #if canImport(UIKit)
        @State private var frozenScreenshotImage: UIImage?
    #endif

    init(
        prefill: AbuseReportPrefill,
        onSubmitted: ((String) -> Void)? = nil
    ) {
        self.prefill = prefill
        self.onSubmitted = onSubmitted
        let initialDraft = AbuseReportDraft(prefill: prefill)
        _draft = State(initialValue: initialDraft)
        if let coords = prefill.coordinates {
            _xText = State(initialValue: "\(coords.roundedX)")
            _yText = State(initialValue: "\(coords.roundedY)")
            _zText = State(initialValue: "\(coords.roundedZ)")
        } else {
            _xText = State(initialValue: "\(SlurlParser.defaultX)")
            _yText = State(initialValue: "\(SlurlParser.defaultY)")
            _zText = State(initialValue: "\(SlurlParser.defaultZ)")
        }
    }

    private var isConnected: Bool {
        socialChatStore.isSessionConnected
    }

    private var supportsUserReport: Bool {
        socialChatStore.supportsUserReport
    }

    private var resolvedCoordinates: AbuseReportCoordinates {
        let parsedX = Double(xText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? Double(SlurlParser.defaultX)
        let parsedY = Double(yText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? Double(SlurlParser.defaultY)
        let parsedZ = Double(zText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? Double(SlurlParser.defaultZ)
        return AbuseReportCoordinates(x: parsedX, y: parsedY, z: parsedZ)
    }

    private var effectiveDraft: AbuseReportDraft {
        var copy = draft
        copy.coordinates = resolvedCoordinates
        return copy
    }

    private var formattedSlurl: String? {
        AbuseReportSlurlFormatter.formatMapsSlurl(
            regionName: draft.regionName,
            coordinates: resolvedCoordinates
        )
    }

    private var disabledReason: String? {
        AbuseReportValidator.disabledReason(
            draft: effectiveDraft,
            isConnected: isConnected,
            supportsUserReport: supportsUserReport
        )
    }

    private var canSend: Bool {
        !isSubmitting && disabledReason == nil
    }

    var body: some View {
        Form {
            if !isConnected || !supportsUserReport {
                availabilityNoticeSection
            }

            if let submissionResult {
                submissionResultSection(submissionResult)
            }

            categorySection
            targetSection
            locationSection
            detailsSection
            screenshotSection
            submitSection
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.close.key) {
                    dismiss()
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("abuse_report_close_button")
            }
        }
        .task {
            await captureFrozenViewerFrameOnOpen()
        }
        .linkpointSheetChrome(
            verbatimTitle: "Report Abuse",
            showsDismissButton: false
        )
        .accessibilityIdentifier("abuse_report_sheet")
    }

    private var availabilityNoticeSection: some View {
        Section {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isConnected ? "exclamationmark.triangle.fill" : "wifi.slash")
                    .foregroundStyle(theme.statusChromeColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
                    .accessibilityHidden(true)
                Text(isConnected ? AbuseReportValidator.unsupportedNotice : AbuseReportValidator.offlineNotice)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("abuse_report_unavailable_notice")
        }
    }

    private func submissionResultSection(_ result: AbuseReportSubmissionResult) -> some View {
        Section {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: result.isSubmitted ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(theme.statusChromeColor(result.isSubmitted ? .positive : .error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                    .accessibilityHidden(true)
                Text(result.statusMessage)
                    .linkpointFont(.footnote)
                    .foregroundStyle(result.isSubmitted ? theme.scheme.onSurface.color : theme.scheme.error.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("abuse_report_result_banner")
        }
    }

    private var categorySection: some View {
        Section {
            Picker(L10n.Shell.Docked.category.key, selection: $draft.category) {
                Text(L10n.Shell.AbuseReport.selectCategory.key)
                    .tag(AbuseReportCategory?.none)
                ForEach(AbuseReportCategory.allCases) { category in
                    Text(category.displayName)
                        .tag(Optional(category))
                }
            }
            .accessibilityIdentifier("abuse_report_category_picker")
        } header: {
            Text(L10n.Shell.AbuseReport.abuseCategoryHeader.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.AbuseReport.abuseCategoryFooter.key)
                .linkpointFont(.footnote)
        }
    }

    private var targetSection: some View {
        Section {
            // Bevel per-field adoption
            // (s2158): the abuse report
            // abuser name well takes the
            // s2157 AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // enabled forwarded -- this
            // field is never disabled),
            // host on the field control
            // inside the min-height frame,
            // caption label outside the
            // overlay, per field not to
            // the form. The s2063 gate
            // keeps non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent.
            AccessibleLabeledTextField(
                L10n.Shell.AbuseReport.abuserNameOptional.key,
                text: $draft.abuserName,
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .accessibilityIdentifier("abuse_report_abuser_name_field")
            // Bevel per-field adoption
            // (c1210): the abuse report
            // abuser UUID well takes the
            // s2157 AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // enabled forwarded -- this
            // field is never disabled),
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
            // UUID entry modifiers below
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.AbuseReport.abuserUuidOptional.key,
                text: $draft.abuserIdText,
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            #if os(iOS)
                .textInputAutocapitalization(.never)
            #endif
                .autocorrectionDisabled()
                .accessibilityIdentifier("abuse_report_abuser_uuid_field")
            // Bevel per-field adoption
            // (s2159): the abuse report
            // object name well takes the
            // s2157 AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // enabled forwarded -- this
            // field is never disabled),
            // host on the field control
            // inside the min-height frame,
            // caption label outside the
            // overlay, per field not to
            // the form. The s2063 gate
            // keeps non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent.
            AccessibleLabeledTextField(
                L10n.Shell.AbuseReport.objectNameOptional.key,
                text: $draft.objectName,
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
                .accessibilityIdentifier("abuse_report_object_name_field")
            // Bevel per-field adoption
            // (s2160): the abuse report
            // object UUID well takes the
            // s2157 AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // enabled forwarded -- this
            // field is never disabled),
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
            // UUID entry modifiers below
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.AbuseReport.objectUuidOptional.key,
                text: $draft.objectIdText,
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            #if os(iOS)
                .textInputAutocapitalization(.never)
            #endif
                .autocorrectionDisabled()
                .accessibilityIdentifier("abuse_report_object_uuid_field")
        } header: {
            Text(L10n.Shell.Groups.noticeSubjectLabel.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var locationSection: some View {
        Section {
            // Bevel per-field adoption
            // (c1211): the abuse report
            // region well takes the
            // s2157 AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // enabled forwarded -- this
            // field is never disabled),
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
            // coordinate siblings below
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.AbuseReport.regionName.key,
                text: $draft.regionName,
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
                .accessibilityIdentifier("abuse_report_region_field")
            HStack(spacing: 12) {
                coordinateField(label: "X", text: $xText, id: "abuse_report_coord_x")
                coordinateField(label: "Y", text: $yText, id: "abuse_report_coord_y")
                coordinateField(label: "Z", text: $zText, id: "abuse_report_coord_z")
            }
            if let slurl = formattedSlurl {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Shell.AbuseReport.slurl.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    Text(slurl)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("abuse_report_slurl_value")
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text(L10n.Shell.AbuseReport.locationHeader.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func coordinateField(label: String, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            // Bevel per-field
            // adoption (c1266): the
            // abuse report coordinate
            // wells (X/Y/Z, via the
            // coordinateField helper)
            // take the s2066
            // text-field bevel host
            // (sunken, rimless),
            // applied on the field
            // control, caption label
            // outside the overlay.
            // Labeled-field census is
            // complete (144 opt-in +
            // external-host labeled
            // wells), so this is the
            // first plain-TextField
            // census gap. Enabled is
            // true: the coordinate
            // fields have no disabled
            // gate. The s2063 gate
            // keeps non-skeuomorph
            // packs unchanged (host
            // nil on shipped packs,
            // G-544-1); the overlay
            // is decorative and
            // hit-test-transparent,
            // label, binding,
            // keyboard type and
            // accessibility identifier
            // untouched.
            TextField(label, text: text)
            #if os(iOS)
                .keyboardType(.numberPad)
            #endif
                .accessibilityIdentifier(id)
                .textFieldWellBevelHost(
                    enabled: true,
                    isRectangular: theme.layout.cornerSmall == 0,
                    cornerSmallPt: theme.layout.cornerSmall)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var detailsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                // Bevel per-field adoption
                // (s2161): the abuse report
                // summary well takes the
                // s2157 AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // enabled forwarded -- this
                // field is never disabled),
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
                // clamp onChange, counter
                // and details editor below
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.AbuseReport.briefSummaryRequired.key,
                    text: $draft.summary,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                    .onChange(of: draft.summary) { _, newValue in
                        if newValue.count > AbuseReportValidator.maxSummaryLength {
                            draft.summary = AbuseReportValidator.clamp(
                                newValue,
                                maxLength: AbuseReportValidator.maxSummaryLength
                            )
                        }
                    }
                    .accessibilityIdentifier("abuse_report_summary_field")
                Text("\(draft.summary.count)/\(AbuseReportValidator.maxSummaryLength)")
                    .linkpointFont(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Shell.Common.details.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $draft.details)
                    .frame(minHeight: 110)
                    .accessibilityIdentifier("abuse_report_details_editor")
                    // Bevel per-field adoption
                    // (session 2249): the abuse
                    // report details editor
                    // takes the s2066 text-field
                    // bevel host (sunken,
                    // rimless), applied on the
                    // editor control, caption
                    // outside. One hundred
                    // seventy-ninth per-field
                    // adoption site, twelfth
                    // plain-field census gap
                    // after the labeled census
                    // completed at 144 opt-in
                    // call sites (c1266 abuse
                    // coordinate, s2243 radar
                    // IM, c1267 local chat
                    // input, s2244 custom
                    // channel, s2245 crash
                    // notes, c1268 EEP preset
                    // name, s2246 inventory
                    // picker search, c1269
                    // Director focus-distance,
                    // s2247 inventory properties
                    // name, c1270 inventory
                    // properties description,
                    // s2248 inventory properties
                    // sale price first; AO
                    // rename and Graphics
                    // preset-name alert fields
                    // deferred, system alert
                    // chrome). Enabled true:
                    // no disabled gate on the
                    // editor; theme env already
                    // present. The s2063 gate
                    // keeps non-skeuomorph
                    // packs unchanged (host nil
                    // on shipped packs, G-544-1);
                    // overlay decorative and
                    // hit-test-transparent,
                    // caption, binding, frame
                    // and accessibility
                    // untouched.
                    .textFieldWellBevelHost(
                        enabled: true,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
            }
        } header: {
            Text(L10n.Shell.AbuseReport.incidentDescriptionHeader.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var screenshotSection: some View {
        Section {
            AccessibleSwitchRow(
                title: L10n.Shell.AbuseReport.includeViewerScreenshot.localized(in: locale),
                isOn: $draft.includeScreenshot,
                accessibilityIdentifier: "abuse_report_screenshot_toggle"
            )

            #if canImport(UIKit)
                if let image = frozenScreenshotImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 180)
                        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                        .accessibilityLabel(L10n.Shell.AbuseReport.frozenScreenshotA11y.key)
                        .accessibilityIdentifier("abuse_report_screenshot_preview")
                }
            #endif

            screenshotStatusRow

            Button {
                Task {
                    await captureFrozenViewerFrameOnOpen(forceRecapture: true)
                }
            } label: {
                Label(L10n.Shell.AbuseReport.retakeViewerScreenshot.key, systemImage: "camera")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.bordered)
            .disabled(isSubmitting || screenshotState == .capturing || screenshotState == .uploading)
            .accessibilityIdentifier("abuse_report_retake_screenshot_button")
        } header: {
            Text(L10n.Shell.AbuseReport.viewerScreenshotHeader.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.AbuseReport.viewerScreenshotFooter.key)
                .linkpointFont(.footnote)
        }
    }

    @ViewBuilder
    private var screenshotStatusRow: some View {
        switch screenshotState {
        case .idle:
            EmptyView()
        case .capturing:
            Text(L10n.Shell.AbuseReport.capturingFrozenFrame.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        case .ready:
            Text(L10n.Shell.AbuseReport.viewerFrameFrozen.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        case .unavailable(let reason):
            Text(reason)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        case .uploading:
            Text(L10n.Shell.AbuseReport.uploadingScreenshot.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        case .uploaded(let assetId):
            Text(
                L10n.Shell.AbuseReport.screenshotAttached.formatted(
                    in: locale,
                    values: ["assetId": assetId.uuidString.lowercased()]
                )
            )
            .linkpointFont(.footnote)
            .foregroundStyle(.secondary)
        case .failed(let reason):
            Text(reason)
                .linkpointFont(.footnote)
                .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
        }
    }

    private var submitSection: some View {
        Section {
            if let reason = disabledReason {
                Text(reason)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("abuse_report_disabled_reason")
            }

            Button(role: .destructive) {
                Task {
                    await submitReport()
                }
            } label: {
                HStack {
                    Spacer()
                    if isSubmitting {
                        ProgressView()
                            .padding(.trailing, 6)
                            .accessibilityHidden(true)
                        Text(L10n.Shell.AbuseReport.sendingAbuseReport.key)
                    } else {
                        Label(L10n.Shell.AbuseReport.sendAbuseReport.key, systemImage: "exclamationmark.shield.fill")
                    }
                    Spacer()
                }
                .frame(minHeight: 48)
                .linkpointPoliteStatus(
                    isSubmitting
                        ? L10n.Shell.AbuseReport.sendingAbuseReport.localized(in: locale)
                        : nil
                )
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canSend)
            .accessibilityIdentifier("abuse_report_submit_button")
        }
    }

    // MARK: - Frozen Frame Capture & Zero-Fee J2K Upload

    private func captureFrozenViewerFrameOnOpen(forceRecapture: Bool = false) async {
        #if canImport(UIKit)
            if !forceRecapture && frozenScreenshotImage != nil {
                return
            }
            screenshotState = .capturing
            if let captureHandler = commerceInventoryStore.onCaptureViewportThumbnail,
               let captured = await captureHandler() {
                frozenScreenshotImage = captured
                screenshotState = .ready
                return
            }
            if let fallback = Self.captureActiveWindowImage() {
                frozenScreenshotImage = fallback
                screenshotState = .ready
                return
            }
            draft.includeScreenshot = false
            screenshotState = .unavailable("No active viewer frame was available to capture.")
        #else
            draft.includeScreenshot = false
            screenshotState = .unavailable("Viewer screenshot capture is unavailable on this platform.")
        #endif
    }

    #if canImport(UIKit)
        private static func captureActiveWindowImage() -> UIImage? {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
                ?? scenes.flatMap(\.windows).first
            guard let window = keyWindow,
                  window.bounds.width > 0,
                  window.bounds.height > 0 else {
                return nil
            }
            let format = UIGraphicsImageRendererFormat()
            format.scale = window.traitCollection.displayScale > 0
                ? window.traitCollection.displayScale
                : 1.0
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: window.bounds.size, format: format)
            return renderer.image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            }
        }
    #endif

    private func uploadFrozenScreenshotIfNeeded() async throws -> UUID? {
        guard draft.includeScreenshot else { return nil }
        #if canImport(UIKit)
            guard let image = frozenScreenshotImage else { return nil }
            guard commerceInventoryStore.uploadCapabilityUrl != nil else {
                screenshotState = .unavailable("Region upload capability unavailable; sending report without screenshot.")
                return nil
            }
            screenshotState = .uploading
            let encoded = try await Task.detached(priority: .userInitiated) {
                try SnapshotImageRenderer.encodeJ2kCodestream(
                    source: image,
                    resolution: .screen,
                    framingMode: .fit
                )
            }.value

            let quote = try await commerceInventoryStore.requestNewFileAgentInventoryQuote(
                name: "Abuse Report Screenshot",
                description: "Linkpoint Abuse Report evidence",
                assetType: "texture",
                inventoryType: "snapshot",
                expectedUploadCost: 0
            )
            guard quote.uploadPrice == 0 else {
                let message = "Region requested L$\(quote.uploadPrice) upload fee for screenshot; uncheck screenshot to submit without paying."
                screenshotState = .failed(message)
                throw NSError(
                    domain: "AbuseReportScreenshot",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: message]
                )
            }
            let completion = try await commerceInventoryStore.confirmNewFileAgentInventoryUpload(
                quote: quote,
                payload: encoded.bytes
            )
            screenshotState = .uploaded(completion.assetId)
            return completion.assetId
        #else
            return nil
        #endif
    }

    private func submitReport() async {
        guard canSend else { return }
        isSubmitting = true
        submissionResult = nil
        defer { isSubmitting = false }

        var uploadedScreenshotId: UUID?
        do {
            uploadedScreenshotId = try await uploadFrozenScreenshotIfNeeded()
        } catch {
            submissionResult = .failed(reason: error.localizedDescription)
            return
        }

        let result = await socialChatStore.submitAbuseReport(
            effectiveDraft,
            screenshotAssetId: uploadedScreenshotId
        )
        submissionResult = result
        if result.isSubmitted {
            onSubmitted?(result.statusMessage)
            dismiss()
        }
    }
}

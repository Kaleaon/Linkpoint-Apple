// Linkpoint for iOS — Native SwiftUI Phototools Snapshot Preview sheet
// with local Photos save (add-only + share fallback) and two-step Second Life
// Photo Album JPEG2000 upload (parity with Linkpoint-Android PR #301).

#if canImport(UIKit)
    import Foundation
    import ImageIO
    import Photos
    import SwiftUI
    import UIKit
    import UniformTypeIdentifiers

    // MARK: - Image Rendering & ISO 15444-1 J2K Encoding

    enum SnapshotImageRenderer {
        /// Renders `source` into the exact `target` dimensions using aspect-preserving
        /// `Crop` (centered crop) or `Fit` (centered letterbox/pillarbox on black).
        static func renderFramedImage(
            source: UIImage,
            target: SnapshotPreviewPolicy.Dimensions,
            framingMode: SnapshotPreviewPolicy.FramingMode
        ) -> UIImage? {
            guard let cgSource = normalizedCGImage(from: source),
                  target.width > 0, target.height > 0 else {
                return nil
            }

            let sourceWidth = cgSource.width
            let sourceHeight = cgSource.height
            let targetSize = CGSize(width: target.width, height: target.height)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = true

            let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
            return renderer.image { ctx in
                UIColor.black.setFill()
                ctx.fill(CGRect(origin: .zero, size: targetSize))

                switch framingMode {
                case .crop:
                    guard let crop = SnapshotCaptureLogic.computeCenterCropRect(
                        sourceWidth: sourceWidth,
                        sourceHeight: sourceHeight,
                        targetWidth: target.width,
                        targetHeight: target.height
                    ) else { return }
                    let cropCGRect = CGRect(
                        x: crop.left,
                        y: crop.top,
                        width: crop.width,
                        height: crop.height
                    )
                    guard let croppedCG = cgSource.cropping(to: cropCGRect) else { return }
                    UIImage(cgImage: croppedCG, scale: 1.0, orientation: .up)
                        .draw(in: CGRect(origin: .zero, size: targetSize))

                case .fit:
                    guard let fit = SnapshotCaptureLogic.computeFitPlacement(
                        sourceWidth: sourceWidth,
                        sourceHeight: sourceHeight,
                        targetWidth: target.width,
                        targetHeight: target.height
                    ) else { return }
                    let destRect = CGRect(
                        x: fit.left,
                        y: fit.top,
                        width: fit.width,
                        height: fit.height
                    )
                    UIImage(cgImage: cgSource, scale: 1.0, orientation: .up)
                        .draw(in: destRect)
                }
            }
        }

        /// Converts an offscreen RGBA8 pixel buffer into a `UIImage` off the main thread.
        static func image(from offscreen: SnapshotOffscreenFrame) -> UIImage? {
            guard offscreen.isValid else { return nil }
            let width = offscreen.width
            let height = offscreen.height
            let bytesPerRow = width * 4
            guard let provider = CGDataProvider(data: offscreen.rgbaPixels as CFData),
                  let cgImage = CGImage(
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bitsPerPixel: 32,
                      bytesPerRow: bytesPerRow,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                      provider: provider,
                      decode: nil,
                      shouldInterpolate: true,
                      intent: .defaultIntent
                  ) else {
                return nil
            }
            return UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)
        }

        /// Encodes a framed snapshot at explicit target dimensions in the selected local
        /// format (`JPEG` or `PNG`) for saving to Photos, sharing, or Profile Feed upload.
        static func encodeLocalImageData(
            source: UIImage,
            target: SnapshotPreviewPolicy.Dimensions,
            framingMode: SnapshotPreviewPolicy.FramingMode,
            format: SnapshotPreviewPolicy.LocalFormat
        ) -> (data: Data, dimensions: SnapshotPreviewPolicy.Dimensions)? {
            let srcDims = pixelDimensions(of: source)
            let rendered: UIImage
            if srcDims == target {
                rendered = source
            } else if let framed = renderFramedImage(
                source: source,
                target: target,
                framingMode: framingMode
            ) {
                rendered = framed
            } else {
                return nil
            }
            let encoded: Data?
            switch format {
            case .jpeg:
                encoded = rendered.jpegData(compressionQuality: 0.92)
            case .png:
                encoded = rendered.pngData()
            }
            guard let data = encoded, !data.isEmpty else { return nil }
            return (data, target)
        }

        /// Encodes a framed snapshot at full preset resolution in the selected local
        /// format (`JPEG` or `PNG`) for saving to Photos or sharing.
        static func encodeLocalImageData(
            source: UIImage,
            resolution: SnapshotPreviewPolicy.Resolution,
            framingMode: SnapshotPreviewPolicy.FramingMode,
            format: SnapshotPreviewPolicy.LocalFormat
        ) -> (data: Data, dimensions: SnapshotPreviewPolicy.Dimensions)? {
            let srcDims = pixelDimensions(of: source)
            let target = SnapshotCaptureLogic.computeTargetDimensions(
                sourceWidth: srcDims.width,
                sourceHeight: srcDims.height,
                resolution: resolution
            )
            return encodeLocalImageData(
                source: source,
                target: target,
                framingMode: framingMode,
                format: format
            )
        }

        /// Encodes a power-of-two `<= 1024×1024` ISO 15444-1 `.j2c` codestream for
        /// Second Life `NewFileAgentInventory` Photo Album upload using explicit target dimensions.
        static func encodeJ2kCodestream(
            source: UIImage,
            target: SnapshotPreviewPolicy.Dimensions,
            framingMode: SnapshotPreviewPolicy.FramingMode
        ) throws -> (bytes: Data, dimensions: SnapshotPreviewPolicy.Dimensions) {
            let uploadDims = SnapshotCaptureLogic.computeUploadDimensions(
                targetDimensions: target
            )
            guard let rendered = renderFramedImage(
                source: source,
                target: uploadDims,
                framingMode: framingMode
            ), let cgImage = rendered.cgImage else {
                throw SnapshotUploadError.invalidJ2kPayload
            }

            let jp2Data = NSMutableData()
            let jp2Type = UTType("public.jpeg-2000")?.identifier ?? "public.jpeg-2000"
            guard let destination = CGImageDestinationCreateWithData(
                jp2Data as CFMutableData,
                jp2Type as CFString,
                1,
                nil
            ) else {
                throw SnapshotUploadError.invalidJ2kPayload
            }
            let options: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: 0.88,
            ]
            CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                throw SnapshotUploadError.invalidJ2kPayload
            }

            guard let codestream = SnapshotCaptureLogic.extractJ2kCodestream(fromJp2: jp2Data as Data),
                  SnapshotCaptureLogic.isValidJ2kPayload(
                      bytes: codestream,
                      width: uploadDims.width,
                      height: uploadDims.height
                  ) else {
                throw SnapshotUploadError.invalidJ2kPayload
            }
            return (codestream, uploadDims)
        }

        /// Encodes a power-of-two `<= 1024×1024` ISO 15444-1 `.j2c` codestream for
        /// Second Life `NewFileAgentInventory` Photo Album upload.
        static func encodeJ2kCodestream(
            source: UIImage,
            resolution: SnapshotPreviewPolicy.Resolution,
            framingMode: SnapshotPreviewPolicy.FramingMode
        ) throws -> (bytes: Data, dimensions: SnapshotPreviewPolicy.Dimensions) {
            let srcDims = pixelDimensions(of: source)
            let target = SnapshotCaptureLogic.computeTargetDimensions(
                sourceWidth: srcDims.width,
                sourceHeight: srcDims.height,
                resolution: resolution
            )
            return try encodeJ2kCodestream(
                source: source,
                target: target,
                framingMode: framingMode
            )
        }

        static func pixelDimensions(of image: UIImage) -> SnapshotPreviewPolicy.Dimensions {
            if let cg = image.cgImage {
                return SnapshotPreviewPolicy.Dimensions(width: max(cg.width, 1), height: max(cg.height, 1))
            }
            let w = Int((image.size.width * image.scale).rounded())
            let h = Int((image.size.height * image.scale).rounded())
            return SnapshotPreviewPolicy.Dimensions(width: max(w, 1), height: max(h, 1))
        }

        private static func normalizedCGImage(from image: UIImage) -> CGImage? {
            if image.imageOrientation == .up, let cg = image.cgImage {
                return cg
            }
            let dims = pixelDimensions(of: image)
            let size = CGSize(width: dims.width, height: dims.height)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = true
            let normalized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            return normalized.cgImage
        }
    }

    // MARK: - Photos Library Saver & Share Sheet Fallback

    enum SnapshotPhotoSaveOutcome {
        case savedToPhotos
        case needsShareFallback(URL)
        case failed(String)
    }

    enum SnapshotPhotoLibrarySaver {
        /// Saves encoded local JPEG/PNG bytes to the user's Photos library using
        /// add-only authorization. When permission is denied or restricted, writes a
        /// temporary file and returns `.needsShareFallback(url)` so the sheet can
        /// present a native Share sheet cleanly.
        static func saveToPhotosOrPrepareShare(
            data: Data,
            fileNamePrefix: String,
            format: SnapshotPreviewPolicy.LocalFormat
        ) async -> SnapshotPhotoSaveOutcome {
            let authStatus = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            switch authStatus {
            case .authorized, .limited:
                do {
                    try await PHPhotoLibrary.shared().performChanges {
                        let creationRequest = PHAssetCreationRequest.forAsset()
                        let options = PHAssetResourceCreationOptions()
                        options.originalFilename = "\(fileNamePrefix).\(format.fileExtension)"
                        options.uniformTypeIdentifier = (format == .jpeg ? UTType.jpeg : UTType.png).identifier
                        creationRequest.addResource(with: .photo, data: data, options: options)
                    }
                    return .savedToPhotos
                } catch {
                    return .failed(error.localizedDescription)
                }

            case .denied, .restricted, .notDetermined:
                do {
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("\(fileNamePrefix).\(format.fileExtension)")
                    try data.write(to: url, options: .atomic)
                    return .needsShareFallback(url)
                } catch {
                    return .failed("Photos access is disabled and temporary export failed: \(error.localizedDescription)")
                }

            @unknown default:
                return .failed("Unable to determine Photos library permission.")
            }
        }
    }

    private struct SnapshotShareSheetRepresentable: UIViewControllerRepresentable {
        let items: [Any]

        func makeUIViewController(context: Context) -> UIActivityViewController {
            UIActivityViewController(activityItems: items, applicationActivities: nil)
        }

        func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
    }

    // MARK: - Native SwiftUI Snapshot Preview Sheet

    @MainActor
    struct SnapshotPreviewSheetView: View {
        @Environment(\.locale) private var locale
        @Environment(SessionLifecycleStore.self) private var lifecycleStore
        @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
        @Environment(CameraDirectorStore.self) private var cameraDirectorStore
        @Environment(\.scenePhase) private var scenePhase
        @Environment(\.dismiss) private var dismiss
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

        @Binding var capturedImage: UIImage?
        @Binding var hideHudBeforeCapture: Bool

        /// Requests a fresh frozen frame from the hosting world viewport.
        var onRetake: (_ hideHud: Bool) async -> UIImage?
        /// Optional high-resolution offscreen 3D capture callback using independent visibility options.
        var onCaptureWithOptions: (
            _ options: SnapshotPreviewPolicy.CaptureVisibilityOptions,
            _ targetDimensions: SnapshotPreviewPolicy.Dimensions
        ) async -> UIImage?
        /// Keeps `WorldInputFocusController.textInputFocused` synchronized while
        /// editing Snapshot Name / Description so hardware world keys never fire.
        var onTextInputFocusChanged: (Bool) -> Void = { _ in }

        @State private var state: SnapshotPreviewState
        @State private var customWidthText: String
        @State private var customHeightText: String
        @State private var pendingJ2kBytes: Data?
        @State private var quoteTask: Task<Void, Never>?
        @State private var shareFileURL: URL?
        @State private var showingShareSheet = false
        @State private var quickLookExpanded = false
        @FocusState private var focusedField: FocusField?

        private enum FocusField: Hashable {
            case name
            case description
            case customWidth
            case customHeight
            case profileFeedCaption
        }

        init(
            capturedImage: Binding<UIImage?>,
            hideHudBeforeCapture: Binding<Bool>,
            isConnected: Bool,
            uploadCapabilityURL: String?,
            webProfileCapabilityURL: String? = nil,
            locationMetadata: SnapshotPreviewPolicy.ProfileFeedLocation? = nil,
            onRetake: @escaping (_ hideHud: Bool) async -> UIImage?,
            onCaptureWithOptions: (
                (
                    _ options: SnapshotPreviewPolicy.CaptureVisibilityOptions,
                    _ targetDimensions: SnapshotPreviewPolicy.Dimensions
                ) async -> UIImage?
            )? = nil,
            onTextInputFocusChanged: @escaping (Bool) -> Void = { _ in }
        ) {
            self._capturedImage = capturedImage
            self._hideHudBeforeCapture = hideHudBeforeCapture
            self.onRetake = onRetake
            self.onCaptureWithOptions = onCaptureWithOptions ?? { options, _ in
                await onRetake(!options.includeInterfaceUI && !options.includeHuds)
            }
            self.onTextInputFocusChanged = onTextInputFocusChanged

            let initialDims: SnapshotPreviewPolicy.Dimensions
            if let image = capturedImage.wrappedValue {
                initialDims = SnapshotImageRenderer.pixelDimensions(of: image)
            } else {
                initialDims = SnapshotPreviewPolicy.Dimensions(width: 1920, height: 1080)
            }
            let maxOffscreen = SnapshotPreviewPolicy.maxOffscreenDimension(
                thermalState: ProcessInfo.processInfo.thermalState,
                isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
            )
            let initialState = SnapshotPreviewState(
                sourceDimensions: initialDims,
                isConnected: isConnected,
                uploadCapabilityURL: uploadCapabilityURL,
                webProfileCapabilityURL: webProfileCapabilityURL,
                locationMetadata: locationMetadata,
                hideHudBeforeCapture: hideHudBeforeCapture.wrappedValue,
                maxOffscreenDimension: maxOffscreen
            )
            self._state = State(initialValue: initialState)
            self._customWidthText = State(initialValue: "\(initialState.customWidth)")
            self._customHeightText = State(initialValue: "\(initialState.customHeight)")
        }

        private var isSessionConnected: Bool {
            if case .connected = lifecycleStore.state { return true }
            return false
        }

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    previewCard
                    quickLookSection
                    resolutionSection
                    formatSection
                    metadataSection
                    captureOptionsSection
                    destinationAndFeeSection
                    statusSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .safeAreaInset(edge: .bottom) {
                actionBar
            }
            .navigationTitle(L10n.Shell.Ui.snapshotPreview.key)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.close.key) {
                        handleCloseTapped()
                    }
                    .disabled(!state.canDismiss)
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                    .accessibilityIdentifier("snapshot_close_button")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await handleRetakeTapped() }
                    } label: {
                        Label(L10n.Shell.Ui.retake.key, systemImage: "camera.rotate")
                    }
                    .disabled(state.isBusy)
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                    .accessibilityLabel(L10n.Shell.Ui.retakeSnapshot.key)
                    .accessibilityIdentifier("snapshot_retake_button")
                }
            }
            .linkpointSheetChrome(
                title: L10n.Shell.Ui.snapshotPreview,
                showsDismissButton: false
            )
            .preferredColorScheme(.dark)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationBackground(
                theme.translucentSurfaceStyle(.ultraThinMaterial, reduceTransparency: reduceTransparency)
            )
            .interactiveDismissDisabled(!state.canDismiss)
            .linkpointOverlayPane(.snapshotPreview)
            .accessibilityIdentifier("snapshot_preview_sheet")
            .sheet(isPresented: $showingShareSheet, onDismiss: {
                if let url = shareFileURL {
                    try? FileManager.default.removeItem(at: url)
                    shareFileURL = nil
                }
            }, content: {
                if let url = shareFileURL {
                    SnapshotShareSheetRepresentable(items: [url])
                }
            })
            .onChange(of: focusedField) { _, next in
                onTextInputFocusChanged(next != nil)
            }
            .onChange(of: lifecycleStore.state) { _, nextState in
                if case .connected = nextState {
                    state.updateConnection(
                        isConnected: true,
                        capabilityURL: commerceInventoryStore.uploadCapabilityUrl,
                        webProfileCapabilityURL: commerceInventoryStore.webProfileUploadCapabilityUrl
                    )
                } else {
                    cancelQuoteTask()
                    pendingJ2kBytes = nil
                    state.resetForDisconnect()
                }
            }
            .onChange(of: commerceInventoryStore.uploadCapabilityUrl) { _, nextCap in
                state.updateConnection(
                    isConnected: isSessionConnected,
                    capabilityURL: nextCap,
                    webProfileCapabilityURL: commerceInventoryStore.webProfileUploadCapabilityUrl
                )
                if !state.canUpload {
                    cancelQuoteTask()
                    pendingJ2kBytes = nil
                }
            }
            .onChange(of: commerceInventoryStore.webProfileUploadCapabilityUrl) { _, nextWebCap in
                state.updateConnection(
                    isConnected: isSessionConnected,
                    capabilityURL: commerceInventoryStore.uploadCapabilityUrl,
                    webProfileCapabilityURL: nextWebCap
                )
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active, case .encodingAndQuoting = state.uploadGate.state {
                    cancelQuoteTask()
                    pendingJ2kBytes = nil
                    state.invalidatePendingQuote()
                }
            }
            .onDisappear {
                cancelQuoteTask()
                pendingJ2kBytes = nil
                onTextInputFocusChanged(false)
            }
        }

        // MARK: - Frozen Preview Card

        private var previewCard: some View {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(theme.scheme.scrim.color.opacity(0.85))
                        .overlay {
                            if let image = capturedImage {
                                Image(uiImage: image)
                                    .resizable()
                                    .aspectRatio(
                                        contentMode: state.framingMode == .crop ? .fill : .fit
                                    )
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                VStack(spacing: 8) {
                                    Image(systemName: "photo")
                                        .linkpointFont(.largeTitle)
                                        .foregroundStyle(.secondary)
                                    Text(LocalizedStringKey("snapshot.empty_frame"))
                                        .linkpointFont(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .clipped()

                    // Crop / Fit corner toggle (default Crop)
                    HStack(spacing: 4) {
                        ForEach(SnapshotPreviewPolicy.FramingMode.allCases, id: \.self) { mode in
                            Button {
                                if state.selectFramingMode(mode) {
                                    invalidateCachedPayload()
                                }
                            } label: {
                                Text(mode.label)
                                    .linkpointFont(.caption)
                                    .fontWeight(state.framingMode == mode ? .semibold : .regular)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                                    .background(
                                        state.framingMode == mode
                                            ? Color.accentColor
                                            : theme.scheme.scrim.color.opacity(0.65),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(theme.scheme.onPrimary.color)
                            }
                            .buttonStyle(.plain)
                            .disabled(state.isBusy)
                            .accessibilityAddTraits(state.framingMode == mode ? [.isSelected] : [])
                            .accessibilityLabel(L10n.Shell.Ui.framingMode.formatted(in: locale, ["v1": "\(mode.label)"]))
                            .accessibilityIdentifier("snapshot_framing_\(mode.rawValue)")
                        }
                    }
                    .padding(8)
                }
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(theme.scheme.outlineVariant.color, lineWidth: 1)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("snapshot_preview_frame")

                HStack {
                    Text(AppLocalization.string("snapshot.output_dimensions", locale: locale, placeholders: ["width": "\(state.targetDimensions.width)", "height": "\(state.targetDimensions.height)"]))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(AppLocalization.string("snapshot.sl_j2k_dimensions", locale: locale, placeholders: ["width": "\(state.uploadDimensions.width)", "height": "\(state.uploadDimensions.height)"]))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("snapshot_dimensions_summary")
            }
        }

        // MARK: - Resolution & Format Chips

        private var resolutionSection: some View {
            VStack(alignment: .leading, spacing: 10) {
                AccessibleSectionHeader("Resolution")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SnapshotPreviewPolicy.Resolution.allCases, id: \.self) { preset in
                            AccessibleFilterChip(
                                label: preset.label,
                                isSelected: !state.useCustomDimensions && state.resolution == preset
                            ) {
                                if state.selectResolution(preset) {
                                    invalidateCachedPayload()
                                }
                                customWidthText = "\(state.customWidth)"
                                customHeightText = "\(state.customHeight)"
                            }
                            .disabled(state.isBusy)
                            .accessibilityIdentifier("snapshot_resolution_\(preset.rawValue)")
                        }

                        AccessibleFilterChip(
                            label: "Custom",
                            isSelected: state.useCustomDimensions
                        ) {
                            if state.enableCustomDimensions() {
                                invalidateCachedPayload()
                            }
                            customWidthText = "\(state.customWidth)"
                            customHeightText = "\(state.customHeight)"
                        }
                        .disabled(state.isBusy)
                        .accessibilityIdentifier("snapshot_resolution_custom")
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        AccessibleLabeledTextField(
                            "Width (px)",
                            text: $customWidthText,
                            prompt: "\(state.customWidth)",
                            accessibilityLabel: "Custom width in pixels",
                            accessibilityHint: "Enter width from \(SnapshotPreviewPolicy.minCustomDimension) to \(state.maxOffscreenDimension) pixels",
                            accessibilityIdentifier: "snapshot_custom_width_field"
                        )
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                        .focusEffectDisabled()
                        .focused($focusedField, equals: .customWidth)
                        .linkpointFocusRing(isFocused: focusedField == .customWidth)
                        .disabled(state.isBusy)
                        .onChange(of: customWidthText) { _, newValue in
                            let digitsOnly = newValue.filter(\.isNumber)
                            if digitsOnly != newValue {
                                customWidthText = digitsOnly
                                return
                            }
                            if let parsed = Int(digitsOnly), parsed >= SnapshotPreviewPolicy.minCustomDimension {
                                if state.updateCustomWidth(parsed) {
                                    invalidateCachedPayload()
                                }
                                if state.lockAspectRatio {
                                    customHeightText = "\(state.customHeight)"
                                }
                            }
                        }

                        AccessibleLabeledTextField(
                            "Height (px)",
                            text: $customHeightText,
                            prompt: "\(state.customHeight)",
                            accessibilityLabel: "Custom height in pixels",
                            accessibilityHint: "Enter height from \(SnapshotPreviewPolicy.minCustomDimension) to \(state.maxOffscreenDimension) pixels",
                            accessibilityIdentifier: "snapshot_custom_height_field"
                        )
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                        .focusEffectDisabled()
                        .focused($focusedField, equals: .customHeight)
                        .linkpointFocusRing(isFocused: focusedField == .customHeight)
                        .disabled(state.isBusy)
                        .onChange(of: customHeightText) { _, newValue in
                            let digitsOnly = newValue.filter(\.isNumber)
                            if digitsOnly != newValue {
                                customHeightText = digitsOnly
                                return
                            }
                            if let parsed = Int(digitsOnly), parsed >= SnapshotPreviewPolicy.minCustomDimension {
                                if state.updateCustomHeight(parsed) {
                                    invalidateCachedPayload()
                                }
                                if state.lockAspectRatio {
                                    customWidthText = "\(state.customWidth)"
                                }
                            }
                        }
                    }

                    AccessibleSwitchRow(
                        title: L10n.Shell.Ui.lockAspectRatio.localized(in: locale),
                        isOn: Binding(
                            get: { state.lockAspectRatio },
                            set: { next in
                                if state.setLockAspectRatio(next) {
                                    invalidateCachedPayload()
                                }
                            }
                        ),
                        accessibilityIdentifier: "snapshot_lock_aspect_toggle"
                    )
                    .disabled(state.isBusy)
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)

                    if state.maxOffscreenDimension < SnapshotPreviewPolicy.maxCustomDimension {
                        AccessibleStatusBanner(
                            "Max offscreen resolution capped at \(state.maxOffscreenDimension)×\(state.maxOffscreenDimension) for current thermal or power state.",
                            role: .status,
                            font: .caption
                        )
                        .accessibilityIdentifier("snapshot_thermal_cap_notice")
                    }
                }
                .padding(12)
                .background(
                    theme.scheme.surfaceContainerHigh.color,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
        }

        private var formatSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader("Local Format")
                HStack(spacing: 8) {
                    ForEach(SnapshotPreviewPolicy.LocalFormat.allCases, id: \.self) { fmt in
                        AccessibleFilterChip(
                            label: fmt.label,
                            isSelected: state.localFormat == fmt
                        ) {
                            if state.selectLocalFormat(fmt) {
                                invalidateCachedPayload()
                            }
                        }
                        .disabled(state.isBusy)
                        .accessibilityIdentifier("snapshot_format_\(fmt.rawValue)")
                    }
                    Spacer(minLength: 0)
                }
            }
        }

        // MARK: - Editable Name & Description

        private var metadataSection: some View {
            VStack(alignment: .leading, spacing: 12) {
                AccessibleSectionHeader("Details")

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(LocalizedStringKey("snapshot.field.name"))
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(state.name.count)/\(SnapshotCaptureLogic.maxNameLength)")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    TextField(
                        L10n.Shell.Ui.snapshotName.key,
                        text: Binding(
                            get: { state.name },
                            set: { newValue in
                                if state.updateName(newValue) {
                                    invalidateCachedPayload()
                                }
                            }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .focusEffectDisabled()
                    .focused($focusedField, equals: .name)
                    .linkpointFocusRing(isFocused: focusedField == .name)
                    .disabled(state.isBusy)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .description }
                    .accessibilityLabel(L10n.Shell.Ui.snapshotName.key)
                    .accessibilityHint(L10n.Shell.Ui.upToCharacters.formatted(in: locale, ["v1": "\(SnapshotCaptureLogic.maxNameLength)"]))
                    .accessibilityIdentifier("snapshot_name_field")
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(LocalizedStringKey("commerce_mesh_upload_description"))
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(state.description.count)/\(SnapshotCaptureLogic.maxDescriptionLength)")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    TextField(
                        L10n.Parcel.description.key,
                        text: Binding(
                            get: { state.description },
                            set: { newValue in
                                if state.updateDescription(newValue) {
                                    invalidateCachedPayload()
                                }
                            }
                        ),
                        axis: .vertical
                    )
                    .lineLimit(2 ... 4)
                    .textFieldStyle(.roundedBorder)
                    .focusEffectDisabled()
                    .focused($focusedField, equals: .description)
                    .linkpointFocusRing(isFocused: focusedField == .description)
                    .disabled(state.isBusy)
                    .accessibilityLabel(L10n.Shell.Ui.snapshotDescription.key)
                    .accessibilityHint(L10n.Shell.Ui.upToCharacters.formatted(in: locale, ["v1": "\(SnapshotCaptureLogic.maxDescriptionLength)"]))
                    .accessibilityIdentifier("snapshot_description_field")
                }
            }
        }

        // MARK: - Quick Look (Depth of Field & Local Studio Light)

        private var quickLookThermalResolution: CinematicLookThermalResolution {
            cameraDirectorStore.resolvedCinematicLook.applyingThermalPolicy(
                tier: ThermalHeadroomPolicy.tier(thermalState: ProcessInfo.processInfo.thermalState),
                batterySaverEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled
            )
        }

        private var quickLookSection: some View {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        quickLookExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "camera.aperture")
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.Shell.Docked.snapshotQuickLookTitle.key)
                                .linkpointFont(.subheadline)
                                .fontWeight(.semibold)
                            Text(L10n.Shell.Docked.snapshotQuickLookSubtitle.key)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: quickLookExpanded ? "chevron.up" : "chevron.down")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: SnapshotPreviewPolicy.minimumTouchTarget, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("snapshot_quick_look_toggle")

                if quickLookExpanded {
                    let lookState = cameraDirectorStore.cinematicLookState
                    let thermal = quickLookThermalResolution
                    let studioLight = cameraDirectorStore.studioLightState

                    AccessibleSwitchRow(
                        title: L10n.Shell.Docked.photoToolsDofTitle.localized(in: locale),
                        isOn: Binding(
                            get: { lookState.depthOfFieldEnabled },
                            set: { next in
                                var updated = cameraDirectorStore.cinematicLookState
                                updated.depthOfFieldEnabled = next
                                cameraDirectorStore.updateCinematicLook(updated)
                            }
                        ),
                        accessibilityIdentifier: "snapshot_dof_toggle"
                    )
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)

                    if thermal.depthOfFieldThermalCapped {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .accessibilityHidden(true)
                            Text(L10n.Shell.Docked.photoToolsDofThermalNotice.key)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityIdentifier("snapshot_dof_thermal_notice")
                    }

                    AccessibleLabeledSlider(
                        label: L10n.Shell.Docked.photoToolsDofFocusDistance.localized(in: locale),
                        value: Binding(
                            get: { cameraDirectorStore.cinematicLookState.focusDistanceMeters },
                            set: { next in
                                var updated = cameraDirectorStore.cinematicLookState
                                updated.focusDistanceMeters = next
                                cameraDirectorStore.updateCinematicLook(updated)
                            }
                        ),
                        range: 0.5 ... 120.0,
                        unit: .meters,
                        enabled: lookState.depthOfFieldEnabled,
                        accessibilityIdentifier: "snapshot_dof_focus_slider"
                    )

                    AccessibleLabeledSlider(
                        label: L10n.Shell.Docked.photoToolsDofAperture.localized(in: locale),
                        value: Binding(
                            get: { cameraDirectorStore.cinematicLookState.fStop },
                            set: { next in
                                var updated = cameraDirectorStore.cinematicLookState
                                updated.fStop = next
                                cameraDirectorStore.updateCinematicLook(updated)
                            }
                        ),
                        range: 1.4 ... 16.0,
                        enabled: lookState.depthOfFieldEnabled,
                        accessibilityIdentifier: "snapshot_dof_fstop_slider",
                        valueFormatter: { value in
                            String(format: "f/%.1f", locale: Locale(identifier: "en_US"), value)
                        }
                    )

                    Divider()

                    AccessibleSwitchRow(
                        title: L10n.Shell.Docked.photoToolsStudioLightLocal.localized(in: locale),
                        isOn: Binding(
                            get: { studioLight.enabled },
                            set: { next in
                                var updated = cameraDirectorStore.studioLightState
                                updated.enabled = next
                                cameraDirectorStore.updateStudioLight(updated)
                            }
                        ),
                        summary: L10n.Shell.Docked.photoToolsStudioLightSummary.localized(in: locale),
                        accessibilityIdentifier: "snapshot_studio_light_toggle"
                    )
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)

                    AccessibleLabeledSlider(
                        label: L10n.Shell.Docked.photoToolsStudioLightIntensity.localized(in: locale),
                        value: Binding(
                            get: { cameraDirectorStore.studioLightState.intensity },
                            set: { next in
                                var updated = cameraDirectorStore.studioLightState
                                updated.intensity = next
                                cameraDirectorStore.updateStudioLight(updated)
                            }
                        ),
                        range: StudioLightState.minIntensity ... StudioLightState.maxIntensity,
                        unit: .multiplier,
                        enabled: studioLight.enabled,
                        accessibilityIdentifier: "snapshot_studio_light_intensity_slider"
                    )

                    AccessibleLabeledSlider(
                        label: L10n.Shell.Docked.photoToolsStudioLightColorTemp.localized(in: locale),
                        value: Binding(
                            get: { cameraDirectorStore.studioLightState.colorTemperatureKelvin },
                            set: { next in
                                var updated = cameraDirectorStore.studioLightState
                                updated.colorTemperatureKelvin = next
                                cameraDirectorStore.updateStudioLight(updated)
                            }
                        ),
                        range: StudioLightState.minTemperatureKelvin ... StudioLightState.maxTemperatureKelvin,
                        enabled: studioLight.enabled,
                        accessibilityIdentifier: "snapshot_studio_light_temperature_slider",
                        valueFormatter: { value in
                            "\(Int(value.rounded())) K"
                        }
                    )

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(StudioLightPlacementPreset.allCases) { preset in
                                let isSelected = studioLight.placement == preset
                                Button {
                                    var updated = cameraDirectorStore.studioLightState
                                    updated.placement = preset
                                    cameraDirectorStore.updateStudioLight(updated)
                                } label: {
                                    Text(preset.label)
                                        .linkpointFont(.subheadline)
                                        .padding(.horizontal, 12)
                                        .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                                }
                                .buttonStyle(.bordered)
                                .tint(isSelected ? .accentColor : .secondary)
                                .disabled(!studioLight.enabled)
                                .accessibilityIdentifier("snapshot_studio_light_preset_\(preset.rawValue)")
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .padding(12)
            .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }

        // MARK: - Capture Options (Independent UI, HUDs, Name Tags)

        private var captureOptionsSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader("Capture Layers")
                VStack(spacing: 4) {
                    AccessibleSwitchRow(
                        title: SnapshotPreviewPolicy.includeInterfaceUILabel,
                        isOn: Binding(
                            get: { state.visibilityOptions.includeInterfaceUI },
                            set: { next in
                                if state.setIncludeInterfaceUI(next) {
                                    invalidateCachedPayload()
                                }
                                hideHudBeforeCapture = state.hideHudBeforeCapture
                            }
                        ),
                        accessibilityIdentifier: "snapshot_include_ui_toggle"
                    )
                    .disabled(state.isBusy)
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)

                    Divider()

                    AccessibleSwitchRow(
                        title: SnapshotPreviewPolicy.includeHudsLabel,
                        isOn: Binding(
                            get: { state.visibilityOptions.includeHuds },
                            set: { next in
                                if state.setIncludeHuds(next) {
                                    invalidateCachedPayload()
                                }
                                hideHudBeforeCapture = state.hideHudBeforeCapture
                            }
                        ),
                        accessibilityIdentifier: "snapshot_include_huds_toggle"
                    )
                    .disabled(state.isBusy)
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)

                    Divider()

                    AccessibleSwitchRow(
                        title: SnapshotPreviewPolicy.includeNameTagsLabel,
                        isOn: Binding(
                            get: { state.visibilityOptions.includeNameTags },
                            set: { next in
                                if state.setIncludeNameTags(next) {
                                    invalidateCachedPayload()
                                }
                            }
                        ),
                        accessibilityIdentifier: "snapshot_include_nametags_toggle"
                    )
                    .disabled(state.isBusy)
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    theme.scheme.surfaceContainerHigh.color,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
        }

        // MARK: - Destination & Fee

        private var destinationAndFeeSection: some View {
            VStack(alignment: .leading, spacing: 10) {
                AccessibleSectionHeader("Destination")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SnapshotPreviewPolicy.Destination.allCases, id: \.self) { dest in
                            AccessibleFilterChip(
                                label: dest.label,
                                isSelected: state.destination == dest
                            ) {
                                if state.selectDestination(dest) {
                                    invalidateCachedPayload()
                                }
                            }
                            .disabled(state.isBusy)
                            .accessibilityIdentifier("snapshot_destination_\(dest.rawValue)")
                        }
                    }
                }

                HStack {
                    Label(state.destination.label, systemImage: state.destination.systemImage)
                        .linkpointFont(.subheadline)
                    Spacer(minLength: 8)
                    Text(state.feeText)
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(state.hasActiveQuote || state.destination == .profileFeed ? Color.accentColor : .primary)
                        .accessibilityIdentifier("snapshot_fee_label")
                }
                .padding(12)
                .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("snapshot_destination_fee_row")

                if state.destination == .profileFeed {
                    VStack(alignment: .leading, spacing: 10) {
                        AccessibleLabeledTextField(
                            "Profile Feed Caption",
                            text: Binding(
                                get: { state.profileFeedCaption },
                                set: { next in
                                    if state.updateProfileFeedCaption(next) {
                                        invalidateCachedPayload()
                                    }
                                }
                            ),
                            prompt: "Write a caption for your Profile Feed…",
                            axis: .vertical,
                            accessibilityLabel: "Profile Feed caption",
                            accessibilityHint: "Optional caption posted with your snapshot",
                            accessibilityIdentifier: "snapshot_profile_feed_caption_field"
                        )
                        .lineLimit(2 ... 4)
                        .textFieldStyle(.roundedBorder)
                        .focusEffectDisabled()
                        .focused($focusedField, equals: .profileFeedCaption)
                        .linkpointFocusRing(isFocused: focusedField == .profileFeedCaption)
                        .disabled(state.isBusy)

                        AccessibleSwitchRow(
                            title: L10n.Shell.Ui.includeLocation.localized(in: locale),
                            isOn: Binding(
                                get: { state.includeLocationInProfileFeed },
                                set: { next in
                                    if state.setIncludeLocationInProfileFeed(next) {
                                        invalidateCachedPayload()
                                    }
                                }
                            ),
                            summary: state.locationMetadata?.isValid == true
                                ? state.locationMetadata?.displayText
                                : "No active region location available.",
                            accessibilityIdentifier: "snapshot_profile_feed_location_toggle"
                        )
                        .disabled(state.isBusy || state.locationMetadata?.isValid != true)
                        .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                    }
                    .padding(12)
                    .background(
                        theme.scheme.surfaceContainerHigh.color,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }

                if let notice = state.inlineNotice {
                    AccessibleStatusBanner(notice, role: .warning, font: .callout)
                        .accessibilityIdentifier("snapshot_unavailable_notice")
                }
            }
        }

        // MARK: - Status & Error Banners

        @ViewBuilder
        private var statusSection: some View {
            switch state.localSaveStatus {
            case .idle:
                EmptyView()
            case .saving:
                AccessibleLoadingRow(
                    AppLocalization.string("snapshot.saving_to_photos", locale: locale),
                    font: .callout
                )
                .accessibilityIdentifier("snapshot_saving_indicator")
            case .saved(let message):
                AccessibleStatusBanner(message, role: .status, font: .callout)
                    .accessibilityIdentifier("snapshot_save_success_banner")
            case .failed(let message):
                ActionErrorBanner(
                    message: message,
                    onDismiss: { state.setLocalSaveStatus(.idle) },
                    messageAccessibilityIdentifier: "snapshot_save_error_banner"
                )
            }

            switch state.profileFeedStatus {
            case .idle:
                EmptyView()
            case .uploading:
                AccessibleLoadingRow(
                    "Posting snapshot to Profile Feed…",
                    font: .callout
                )
                .accessibilityIdentifier("snapshot_profile_feed_uploading_indicator")
            case .posted(let message):
                AccessibleStatusBanner(message, role: .status, font: .callout)
                    .accessibilityIdentifier("snapshot_profile_feed_success_banner")
            case .failed(let message):
                ActionErrorBanner(
                    message: message,
                    onDismiss: { state.setProfileFeedStatus(.idle) },
                    messageAccessibilityIdentifier: "snapshot_profile_feed_error_banner"
                )
            }

            switch state.uploadGate.state {
            case .uploaded(let assetID, let feePaid):
                AccessibleStatusBanner(
                    "Uploaded to Photo Album (L$\(feePaid)). Asset: \(assetID)",
                    role: .status,
                    font: .callout
                )
                .accessibilityIdentifier("snapshot_upload_success_banner")
            case .failed(let message):
                ActionErrorBanner(
                    message: message,
                    onDismiss: { state.invalidatePendingQuote() },
                    messageAccessibilityIdentifier: "snapshot_upload_error_banner"
                )
            default:
                EmptyView()
            }
        }

        // MARK: - Action Bar

        private var isPrimaryActionDisabled: Bool {
            if capturedImage == nil || state.isBusy {
                return true
            }
            switch state.destination {
            case .saveToPhotos:
                return state.localSaveStatus == .saving
            case .profileFeed:
                return !state.canPostToProfileFeed
            case .photoAlbum:
                return !state.canUpload
            }
        }

        private var actionBar: some View {
            HStack(spacing: 12) {
                if state.destination != .saveToPhotos {
                    Button {
                        Task { await handleSaveToPhotosTapped() }
                    } label: {
                        Label(L10n.Shell.Ui.saveToPhotos.key, systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity, minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .disabled(capturedImage == nil || state.localSaveStatus == .saving || state.isBusy)
                    .accessibilityIdentifier("snapshot_save_photos_button")
                }

                Button {
                    handlePrimaryActionTapped()
                } label: {
                    HStack(spacing: 6) {
                        if state.isBusy || (state.destination == .saveToPhotos && state.localSaveStatus == .saving) {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityHidden(true)
                        }
                        Text(state.primaryButtonTitle)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isPrimaryActionDisabled)
                .accessibilityIdentifier("snapshot_upload_primary_button")
                .linkpointPoliteStatus(state.isBusy ? state.primaryButtonTitle : nil)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)
        }

        // MARK: - Actions

        private func handleCloseTapped() {
            guard state.canDismiss else { return }
            cancelQuoteTask()
            pendingJ2kBytes = nil
            state.invalidatePendingQuote()
            focusedField = nil
            onTextInputFocusChanged(false)
            dismiss()
        }

        private func handleRetakeTapped() async {
            guard !state.isBusy else { return }
            cancelQuoteTask()
            pendingJ2kBytes = nil
            state.invalidatePendingQuote()
            focusedField = nil
            onTextInputFocusChanged(false)
            let nextImage = await onCaptureWithOptions(
                state.visibilityOptions,
                state.targetDimensions
            )
            if let nextImage {
                capturedImage = nextImage
                state.applyRetake(
                    newSourceDimensions: SnapshotImageRenderer.pixelDimensions(of: nextImage)
                )
            }
        }

        /// Resolves the best source image for export/upload: when offscreen 3D rendering
        /// is requested for target dimensions exceeding the frozen screen image, captures
        /// natively offscreen so output is never upscaled from a smaller screen image.
        private func resolveOutputSourceImage(
            target: SnapshotPreviewPolicy.Dimensions
        ) async -> UIImage? {
            if state.requiresOffscreenRender,
               let nativeOffscreen = await onCaptureWithOptions(state.visibilityOptions, target) {
                return nativeOffscreen
            }
            return capturedImage
        }

        private func handlePrimaryActionTapped() {
            focusedField = nil
            switch state.destination {
            case .saveToPhotos:
                Task { await handleSaveToPhotosTapped() }
            case .profileFeed:
                Task { await handlePostToProfileFeedTapped() }
            case .photoAlbum:
                handlePrimaryUploadTapped()
            }
        }

        private func handleSaveToPhotosTapped() async {
            guard capturedImage != nil else { return }
            focusedField = nil
            state.setLocalSaveStatus(.saving)

            let target = state.targetDimensions
            guard let sourceImage = await resolveOutputSourceImage(target: target) else {
                state.setLocalSaveStatus(.failed("Unable to capture snapshot image."))
                return
            }

            let framingMode = state.framingMode
            let format = state.localFormat
            let fallbackStamp = SnapshotCaptureLogic.defaultSnapshotName()
            let prefix = SnapshotCaptureLogic.sanitizeFileNamePrefix(
                state.name,
                fallback: SnapshotCaptureLogic.sanitizeFileNamePrefix(fallbackStamp, fallback: "Linkpoint_Snapshot")
            )

            let encoded = await Task.detached(priority: .userInitiated) {
                SnapshotImageRenderer.encodeLocalImageData(
                    source: sourceImage,
                    target: target,
                    framingMode: framingMode,
                    format: format
                )
            }.value

            guard let encoded else {
                state.setLocalSaveStatus(.failed("Unable to render snapshot image."))
                return
            }

            let outcome = await SnapshotPhotoLibrarySaver.saveToPhotosOrPrepareShare(
                data: encoded.data,
                fileNamePrefix: prefix,
                format: format
            )
            switch outcome {
            case .savedToPhotos:
                state.setLocalSaveStatus(
                    .saved("Saved \(format.label) (\(encoded.dimensions.width)×\(encoded.dimensions.height)) to Photos.")
                )
            case .needsShareFallback(let url):
                shareFileURL = url
                showingShareSheet = true
                state.setLocalSaveStatus(
                    .saved("Photos access denied — opened Share Sheet to save \(prefix).\(format.fileExtension).")
                )
            case .failed(let message):
                state.setLocalSaveStatus(.failed(message))
            }
        }

        private func handlePostToProfileFeedTapped() async {
            guard state.canPostToProfileFeed, capturedImage != nil else { return }
            focusedField = nil
            state.setProfileFeedStatus(.uploading)

            let target = state.targetDimensions
            guard let sourceImage = await resolveOutputSourceImage(target: target) else {
                state.setProfileFeedStatus(.failed("Unable to capture snapshot image."))
                return
            }

            let framingMode = state.framingMode
            let format = state.localFormat
            let encoded = await Task.detached(priority: .userInitiated) {
                SnapshotImageRenderer.encodeLocalImageData(
                    source: sourceImage,
                    target: target,
                    framingMode: framingMode,
                    format: format
                )
            }.value

            guard let encoded else {
                state.setProfileFeedStatus(.failed("Unable to encode snapshot image for Profile Feed."))
                return
            }

            do {
                let response = try await commerceInventoryStore.postSnapshotToProfileFeed(
                    imageData: encoded.data,
                    format: format,
                    caption: state.profileFeedCaption,
                    includeLocation: state.includeLocationInProfileFeed,
                    location: state.locationMetadata
                )
                state.setProfileFeedStatus(.posted(response.message))
            } catch {
                state.setProfileFeedStatus(.failed(error.localizedDescription))
            }
        }

        private func handlePrimaryUploadTapped() {
            focusedField = nil
            if state.hasActiveQuote {
                Task { await runConfirmUploadStep() }
            } else {
                runEncodeAndQuoteStep()
            }
        }

        private func runEncodeAndQuoteStep() {
            guard let image = capturedImage, let generation = state.beginQuote() else { return }
            cancelQuoteTask()
            pendingJ2kBytes = nil

            let target = state.targetDimensions
            let framingMode = state.framingMode
            let quoteRequest = state.makeQuoteRequest()

            quoteTask = Task {
                do {
                    let encoded = try await Task.detached(priority: .userInitiated) {
                        try SnapshotImageRenderer.encodeJ2kCodestream(
                            source: image,
                            target: target,
                            framingMode: framingMode
                        )
                    }.value

                    try Task.checkCancellation()

                    let serverQuote = try await commerceInventoryStore.requestSnapshotUploadQuote(
                        request: quoteRequest
                    )

                    try Task.checkCancellation()

                    let quote = SnapshotUploadQuote(
                        uploaderURL: serverQuote.uploaderURL,
                        fee: serverQuote.uploadPrice,
                        generation: generation,
                        payloadDimensions: encoded.dimensions,
                        payloadByteCount: encoded.bytes.count
                    )
                    if state.completeQuote(generation: generation, quote: quote) {
                        pendingJ2kBytes = encoded.bytes
                    }
                } catch is CancellationError {
                    // Cancelled by edit/retake/dismiss/backgrounding; do not overwrite state.
                } catch {
                    state.failQuote(
                        generation: generation,
                        message: error.localizedDescription
                    )
                }
            }
        }

        private func runConfirmUploadStep() async {
            guard let j2kBytes = pendingJ2kBytes,
                  let quote = state.confirmUpload() else {
                return
            }
            pendingJ2kBytes = nil

            do {
                let confirmation = try await commerceInventoryStore.confirmSnapshotUpload(
                    uploaderURL: quote.uploaderURL,
                    j2kBytes: j2kBytes,
                    width: quote.payloadDimensions.width,
                    height: quote.payloadDimensions.height
                )
                state.completeUpload(assetID: confirmation.assetID)
            } catch {
                state.failUpload(message: error.localizedDescription)
            }
        }

        private func invalidateCachedPayload() {
            cancelQuoteTask()
            pendingJ2kBytes = nil
        }

        private func cancelQuoteTask() {
            quoteTask?.cancel()
            quoteTask = nil
        }
    }
#elseif canImport(AppKit)
    import AppKit
    import Foundation
    import ImageIO
    import SwiftUI
    import UniformTypeIdentifiers

    // MARK: - macOS Image Rendering & ISO 15444-1 J2K Encoding

    /// Native-macOS counterpart of the UIKit renderer above, for the
    /// shared asset-upload image path (`AssetUploadViews` compiles in
    /// the macOS app target, where `UIImage` does not exist). Same
    /// policy math (`SnapshotCaptureLogic`) and same ImageIO JPEG 2000
    /// destination; framing is drawn into a `CGContext` with a flipped
    /// CTM so top-left placement rects match the UIKit form. The
    /// snapshot sheet / Photos saver stay iOS-only — nothing here
    /// fakes them on macOS.
    enum SnapshotImageRenderer {
        static func image(from offscreen: SnapshotOffscreenFrame) -> NSImage? {
            guard offscreen.isValid else { return nil }
            let width = offscreen.width
            let height = offscreen.height
            let bytesPerRow = width * 4
            guard let provider = CGDataProvider(data: offscreen.rgbaPixels as CFData),
                  let cgImage = CGImage(
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bitsPerPixel: 32,
                      bytesPerRow: bytesPerRow,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                      provider: provider,
                      decode: nil,
                      shouldInterpolate: true,
                      intent: .defaultIntent
                  ) else {
                return nil
            }
            return NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
        }

        static func pixelDimensions(of image: NSImage) -> SnapshotPreviewPolicy.Dimensions {
            if let rep = image.representations.compactMap({ $0 as? NSBitmapImageRep }).first,
               rep.pixelsWide > 0, rep.pixelsHigh > 0 {
                return SnapshotPreviewPolicy.Dimensions(
                    width: rep.pixelsWide,
                    height: rep.pixelsHigh
                )
            }
            let w = Int(image.size.width.rounded())
            let h = Int(image.size.height.rounded())
            return SnapshotPreviewPolicy.Dimensions(width: max(w, 1), height: max(h, 1))
        }

        /// Encodes a power-of-two `<= 1024×1024` ISO 15444-1 `.j2c`
        /// codestream for Second Life `NewFileAgentInventory` upload,
        /// mirroring the UIKit form's dimensions and validation.
        static func encodeJ2kCodestream(
            source: NSImage,
            resolution: SnapshotPreviewPolicy.Resolution,
            framingMode: SnapshotPreviewPolicy.FramingMode
        ) throws -> (bytes: Data, dimensions: SnapshotPreviewPolicy.Dimensions) {
            let srcDims = pixelDimensions(of: source)
            let uploadDims = SnapshotCaptureLogic.computeUploadDimensions(
                sourceWidth: srcDims.width,
                sourceHeight: srcDims.height,
                resolution: resolution
            )
            guard let cgImage = renderFramedCGImage(
                source: source,
                target: uploadDims,
                framingMode: framingMode
            ) else {
                throw SnapshotUploadError.invalidJ2kPayload
            }

            let jp2Data = NSMutableData()
            let jp2Type = UTType("public.jpeg-2000")?.identifier ?? "public.jpeg-2000"
            guard let destination = CGImageDestinationCreateWithData(
                jp2Data as CFMutableData,
                jp2Type as CFString,
                1,
                nil
            ) else {
                throw SnapshotUploadError.invalidJ2kPayload
            }
            let options: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: 0.88,
            ]
            CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                throw SnapshotUploadError.invalidJ2kPayload
            }

            guard let codestream = SnapshotCaptureLogic.extractJ2kCodestream(fromJp2: jp2Data as Data),
                  SnapshotCaptureLogic.isValidJ2kPayload(
                      bytes: codestream,
                      width: uploadDims.width,
                      height: uploadDims.height
                  ) else {
                throw SnapshotUploadError.invalidJ2kPayload
            }
            return (codestream, uploadDims)
        }

        private static func renderFramedCGImage(
            source: NSImage,
            target: SnapshotPreviewPolicy.Dimensions,
            framingMode: SnapshotPreviewPolicy.FramingMode
        ) -> CGImage? {
            var proposedRect = CGRect(origin: .zero, size: source.size)
            guard let cgSource = source.cgImage(
                forProposedRect: &proposedRect,
                context: nil,
                hints: nil
            ), target.width > 0, target.height > 0 else {
                return nil
            }
            guard let context = CGContext(
                data: nil,
                width: target.width,
                height: target.height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return nil
            }
            let targetRect = CGRect(x: 0, y: 0, width: target.width, height: target.height)
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fill(targetRect)
            // Flip to top-left coordinates so the shared placement
            // rects mean the same thing as in the UIKit renderer and
            // the drawn image stays upright.
            context.translateBy(x: 0, y: CGFloat(target.height))
            context.scaleBy(x: 1, y: -1)

            switch framingMode {
            case .crop:
                guard let crop = SnapshotCaptureLogic.computeCenterCropRect(
                    sourceWidth: cgSource.width,
                    sourceHeight: cgSource.height,
                    targetWidth: target.width,
                    targetHeight: target.height
                ) else { return nil }
                let cropCGRect = CGRect(
                    x: crop.left,
                    y: crop.top,
                    width: crop.width,
                    height: crop.height
                )
                guard let croppedCG = cgSource.cropping(to: cropCGRect) else { return nil }
                context.draw(croppedCG, in: targetRect)

            case .fit:
                guard let fit = SnapshotCaptureLogic.computeFitPlacement(
                    sourceWidth: cgSource.width,
                    sourceHeight: cgSource.height,
                    targetWidth: target.width,
                    targetHeight: target.height
                ) else { return nil }
                let destRect = CGRect(
                    x: fit.left,
                    y: fit.top,
                    width: fit.width,
                    height: fit.height
                )
                context.draw(cgSource, in: destRect)
            }
            return context.makeImage()
        }

        static func encodeLocalImageData(
            source: NSImage,
            resolution: SnapshotPreviewPolicy.Resolution,
            framingMode: SnapshotPreviewPolicy.FramingMode,
            format: SnapshotPreviewPolicy.LocalFormat
        ) -> (data: Data, dimensions: SnapshotPreviewPolicy.Dimensions)? {
            let srcDims = pixelDimensions(of: source)
            let target = SnapshotCaptureLogic.computeTargetDimensions(
                sourceWidth: srcDims.width,
                sourceHeight: srcDims.height,
                resolution: resolution
            )
            guard let cgImage = renderFramedCGImage(
                source: source,
                target: target,
                framingMode: framingMode
            ) else {
                return nil
            }
            let outData = NSMutableData()
            let utType: UTType = (format == .png) ? .png : .jpeg
            guard let destination = CGImageDestinationCreateWithData(
                outData as CFMutableData,
                utType.identifier as CFString,
                1,
                nil
            ) else {
                return nil
            }
            let options: [CFString: Any] = (format == .jpeg)
                ? [kCGImageDestinationLossyCompressionQuality: 0.92]
                : [:]
            CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                return nil
            }
            return (outData as Data, target)
        }
    }

    // MARK: - macOS Snapshot Preview Sheet

    struct SnapshotPreviewSheetView: View {
        @Binding var capturedImage: NSImage?
        @Binding var hideHudBeforeCapture: Bool
        let isConnected: Bool
        let uploadCapabilityURL: String?
        var webProfileCapabilityURL: String?
        var locationMetadata: SnapshotPreviewPolicy.ProfileFeedLocation?
        let onRetake: (Bool) async -> NSImage?
        var onCaptureWithOptions: (
            (
                _ options: SnapshotPreviewPolicy.CaptureVisibilityOptions,
                _ targetDimensions: SnapshotPreviewPolicy.Dimensions
            ) async -> NSImage?
        )?
        var onTextInputFocusChanged: (Bool) -> Void = { _ in }

        @Environment(\.dismiss) private var dismiss
        @Environment(\.locale) private var locale
        @Environment(CameraDirectorStore.self) private var cameraDirectorStore
        @State private var resolution: SnapshotPreviewPolicy.Resolution = .screen
        @State private var framingMode: SnapshotPreviewPolicy.FramingMode = .crop
        @State private var localFormat: SnapshotPreviewPolicy.LocalFormat = .png
        @State private var statusMessage: String?
        @State private var isWorking = false
        @State private var quickLookExpanded = false

        var body: some View {
            VStack(spacing: 16) {
                HStack {
                    Text(L10n.Shell.Ui.snapshot.key)
                        .linkpointFont(.headline)
                    Spacer()
                    Button(L10n.Common.close.key) {
                        dismiss()
                    }
                    .accessibilityIdentifier("snapshot_preview_close_button")
                }

                Group {
                    if let image = capturedImage {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 320)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Text(L10n.Shell.Ui.noViewportFrameCaptured.key)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 160)
                    }
                }

                AccessibleSwitchRow(
                    title: SnapshotPreviewPolicy.hideHudLabel,
                    isOn: $hideHudBeforeCapture,
                    accessibilityIdentifier: "snapshot_hide_hud_toggle"
                )

                DisclosureGroup(L10n.Shell.Docked.snapshotQuickLookTitle.key, isExpanded: $quickLookExpanded) {
                    VStack(alignment: .leading, spacing: 8) {
                        let lookState = cameraDirectorStore.cinematicLookState
                        let studioLight = cameraDirectorStore.studioLightState
                        AccessibleSwitchRow(
                            title: L10n.Shell.Docked.photoToolsDofTitle.localized(in: locale),
                            isOn: Binding(
                                get: { lookState.depthOfFieldEnabled },
                                set: { next in
                                    var updated = cameraDirectorStore.cinematicLookState
                                    updated.depthOfFieldEnabled = next
                                    cameraDirectorStore.updateCinematicLook(updated)
                                }
                            ),
                            accessibilityIdentifier: "snapshot_dof_toggle"
                        )
                        AccessibleLabeledSlider(
                            label: L10n.Shell.Docked.photoToolsDofFocusDistance.localized(in: locale),
                            value: Binding(
                                get: { cameraDirectorStore.cinematicLookState.focusDistanceMeters },
                                set: { next in
                                    var updated = cameraDirectorStore.cinematicLookState
                                    updated.focusDistanceMeters = next
                                    cameraDirectorStore.updateCinematicLook(updated)
                                }
                            ),
                            range: 0.5 ... 120.0,
                            unit: .meters,
                            enabled: lookState.depthOfFieldEnabled,
                            accessibilityIdentifier: "snapshot_dof_focus_slider"
                        )
                        AccessibleLabeledSlider(
                            label: L10n.Shell.Docked.photoToolsDofAperture.localized(in: locale),
                            value: Binding(
                                get: { cameraDirectorStore.cinematicLookState.fStop },
                                set: { next in
                                    var updated = cameraDirectorStore.cinematicLookState
                                    updated.fStop = next
                                    cameraDirectorStore.updateCinematicLook(updated)
                                }
                            ),
                            range: 1.4 ... 16.0,
                            enabled: lookState.depthOfFieldEnabled,
                            accessibilityIdentifier: "snapshot_dof_fstop_slider",
                            valueFormatter: { value in
                                String(format: "f/%.1f", locale: Locale(identifier: "en_US"), value)
                            }
                        )
                        AccessibleSwitchRow(
                            title: L10n.Shell.Docked.photoToolsStudioLightLocal.localized(in: locale),
                            isOn: Binding(
                                get: { studioLight.enabled },
                                set: { next in
                                    var updated = cameraDirectorStore.studioLightState
                                    updated.enabled = next
                                    cameraDirectorStore.updateStudioLight(updated)
                                }
                            ),
                            accessibilityIdentifier: "snapshot_studio_light_toggle"
                        )
                    }
                    .padding(.top, 8)
                }
                .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                .accessibilityIdentifier("snapshot_quick_look_toggle")

                HStack(spacing: 12) {
                    Picker(L10n.Shell.Ui.resolution.key, selection: $resolution) {
                        ForEach(SnapshotPreviewPolicy.Resolution.allCases, id: \.self) { res in
                            Text(res.label).tag(res)
                        }
                    }
                    Picker(L10n.Shell.Ui.framing.key, selection: $framingMode) {
                        ForEach(SnapshotPreviewPolicy.FramingMode.allCases, id: \.self) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    Picker(L10n.Shell.Common.format.key, selection: $localFormat) {
                        ForEach(SnapshotPreviewPolicy.LocalFormat.allCases, id: \.self) { fmt in
                            Text(fmt.label).tag(fmt)
                        }
                    }
                }

                if let statusMessage {
                    Text(statusMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    Button(L10n.Shell.Ui.retake.key) {
                        Task { @MainActor in
                            isWorking = true
                            defer { isWorking = false }
                            capturedImage = await onRetake(hideHudBeforeCapture)
                            statusMessage = capturedImage == nil ? "Unable to capture viewport." : nil
                        }
                    }
                    .disabled(isWorking)

                    Spacer()

                    Button(L10n.Shell.Ui.saveToDiskEllipsis.key) {
                        saveSnapshotToDisk()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(capturedImage == nil || isWorking)
                }
            }
            .padding(20)
            .frame(minWidth: 520, minHeight: 480)
            .onDisappear {
                onTextInputFocusChanged(false)
            }
        }

        @MainActor
        private func saveSnapshotToDisk() {
            guard let source = capturedImage,
                  let encoded = SnapshotImageRenderer.encodeLocalImageData(
                      source: source,
                      resolution: resolution,
                      framingMode: framingMode,
                      format: localFormat
                  ) else {
                statusMessage = L10n.Shell.Typed.Status.snapshotEncodeFailed.localized(in: locale)
                return
            }

            let panel = NSSavePanel()
            panel.allowedContentTypes = [localFormat == .png ? .png : .jpeg]
            panel.nameFieldStringValue = localFormat == .png ? "Linkpoint-Snapshot.png" : "Linkpoint-Snapshot.jpg"
            panel.begin { response in
                guard response == .OK, let url = panel.url else { return }
                do {
                    try encoded.data.write(to: url, options: .atomic)
                    statusMessage = L10n.Shell.Typed.Status.snapshotSavedDimensions.formatted(
                        in: locale,
                        ["width": "\(encoded.dimensions.width)", "height": "\(encoded.dimensions.height)"]
                    )
                } catch {
                    statusMessage = L10n.Shell.Typed.Status.snapshotSaveFailed.formatted(
                        in: locale,
                        ["error": error.localizedDescription]
                    )
                }
            }
        }
    }
#endif

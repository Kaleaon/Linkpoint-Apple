// Linkpoint for iOS & macOS — Unified SwiftUI Phototools Snapshot Studio
// with custom dimensions (32–6016 px) + aspect lock, configurable JPEG quality
// + live estimated file size, Core Image filters, split Hide HUDs / Hide Interface
// + Freeze Frame / Auto-Refresh controls, two-step Photo Album J2K upload,
// Profile Feed, Postcard Email, Local Save, and OS Share Sheet handoff.

import Foundation

// MARK: - Background Snapshot Disk I/O

enum SnapshotTemporaryFileIO {
    /// Writes `data` atomically to `url` on a user-initiated detached task so
    /// full-resolution snapshot writes never block `@MainActor`.
    nonisolated static func writeAtomically(data: Data, to url: URL) async throws {
        try await Task.detached(priority: .userInitiated) {
            try data.write(to: url, options: .atomic)
        }.value
    }

    /// Writes `data` atomically into a unique subdirectory under `baseDirectory`
    /// (defaulting to `FileManager.default.temporaryDirectory`) so consecutive
    /// shares with the same sanitized filename never collide with a pending
    /// background cleanup.
    nonisolated static func writeTemporaryShareFile(
        data: Data,
        fileNamePrefix: String,
        fileExtension: String,
        baseDirectory: URL = FileManager.default.temporaryDirectory
    ) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let exportDir = baseDirectory.appendingPathComponent(
                "linkpoint-snapshot-share-\(UUID().uuidString)",
                isDirectory: true
            )
            try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
            let fileURL = exportDir.appendingPathComponent(
                "\(fileNamePrefix).\(fileExtension)",
                isDirectory: false
            )
            do {
                try data.write(to: fileURL, options: .atomic)
                return fileURL
            } catch {
                try? FileManager.default.removeItem(at: exportDir)
                throw error
            }
        }.value
    }

    /// Removes a temporary share file (and its unique parent directory if created
    /// by `writeTemporaryShareFile`) on a utility detached task.
    @discardableResult
    nonisolated static func removeTemporaryShareFile(at fileURL: URL) -> Task<Void, Never> {
        Task.detached(priority: .utility) {
            let parentDir = fileURL.deletingLastPathComponent()
            if parentDir.lastPathComponent.hasPrefix("linkpoint-snapshot-share-") {
                try? FileManager.default.removeItem(at: parentDir)
            } else {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
    }
}

#if canImport(CoreImage)
    import CoreImage
    import CoreImage.CIFilterBuiltins

    enum SnapshotCoreImageFilterEngine {
        private static let context = CIContext(options: [.useSoftwareRenderer: false])

        static func apply(
            _ filter: SnapshotPreviewPolicy.ImageFilter,
            to cgImage: CGImage
        ) -> CGImage {
            guard filter != .none else { return cgImage }
            let input = CIImage(cgImage: cgImage)
            let output: CIImage?

            switch filter {
            case .none:
                return cgImage
            case .monochrome:
                let ciFilter = CIFilter.photoEffectMono()
                ciFilter.inputImage = input
                output = ciFilter.outputImage
            case .noir:
                let ciFilter = CIFilter.photoEffectNoir()
                ciFilter.inputImage = input
                output = ciFilter.outputImage
            case .sepia:
                let ciFilter = CIFilter.sepiaTone()
                ciFilter.inputImage = input
                ciFilter.intensity = 0.85
                output = ciFilter.outputImage
            case .vibrant:
                let ciFilter = CIFilter.colorControls()
                ciFilter.inputImage = input
                ciFilter.saturation = 1.45
                ciFilter.contrast = 1.08
                output = ciFilter.outputImage
            case .warm:
                let ciFilter = CIFilter.temperatureAndTint()
                ciFilter.inputImage = input
                ciFilter.neutral = CIVector(x: 6500, y: 0)
                ciFilter.targetNeutral = CIVector(x: 5200, y: 0)
                output = ciFilter.outputImage
            case .cool:
                let ciFilter = CIFilter.temperatureAndTint()
                ciFilter.inputImage = input
                ciFilter.neutral = CIVector(x: 6500, y: 0)
                ciFilter.targetNeutral = CIVector(x: 8200, y: 0)
                output = ciFilter.outputImage
            case .vignette:
                let ciFilter = CIFilter.vignette()
                ciFilter.inputImage = input
                ciFilter.intensity = 1.2
                ciFilter.radius = 2.0
                output = ciFilter.outputImage
            }

            guard let rendered = output?.cropped(to: input.extent),
                  let result = context.createCGImage(rendered, from: input.extent) else {
                return cgImage
            }
            return result
        }
    }
#endif

#if canImport(UIKit)
    import Foundation
    import ImageIO
    import Photos
    import SwiftUI
    import UIKit
    import UniformTypeIdentifiers

    // MARK: - Image Rendering & ISO 15444-1 J2K Encoding (iOS)

    enum SnapshotImageRenderer {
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

        /// Renders `source` into the exact `target` dimensions using aspect-preserving
        /// `Crop` (centered crop) or `Fit` (centered letterbox/pillarbox on black),
        /// applying the selected Core Image filter identically across all outputs.
        static func renderFramedImage(
            source: UIImage,
            target: SnapshotPreviewPolicy.Dimensions,
            framingMode: SnapshotPreviewPolicy.FramingMode,
            filter: SnapshotPreviewPolicy.ImageFilter = .none
        ) -> UIImage? {
            guard let rawCG = normalizedCGImage(from: source),
                  target.width > 0, target.height > 0 else {
                return nil
            }
            let cgSource = SnapshotCoreImageFilterEngine.apply(filter, to: rawCG)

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

        /// Produces a live filtered preview image off the main thread.
        static func renderFilteredPreview(
            source: UIImage,
            filter: SnapshotPreviewPolicy.ImageFilter
        ) -> UIImage {
            guard filter != .none, let cgSource = normalizedCGImage(from: source) else {
                return source
            }
            let filtered = SnapshotCoreImageFilterEngine.apply(filter, to: cgSource)
            return UIImage(cgImage: filtered, scale: 1.0, orientation: .up)
        }

        /// Encodes a framed snapshot at full preset or custom resolution in the selected
        /// local format (`JPEG` with `jpegQuality` 0–100 or `PNG`) and filter.
        static func encodeLocalImageData(
            source: UIImage,
            resolution: SnapshotPreviewPolicy.Resolution,
            customDimensions: SnapshotPreviewPolicy.Dimensions? = nil,
            framingMode: SnapshotPreviewPolicy.FramingMode,
            format: SnapshotPreviewPolicy.LocalFormat,
            jpegQuality: Int = SnapshotPreviewPolicy.defaultJpegQuality,
            filter: SnapshotPreviewPolicy.ImageFilter = .none
        ) -> (data: Data, dimensions: SnapshotPreviewPolicy.Dimensions)? {
            let srcDims = pixelDimensions(of: source)
            let target = SnapshotCaptureLogic.computeTargetDimensions(
                sourceWidth: srcDims.width,
                sourceHeight: srcDims.height,
                resolution: resolution,
                customDimensions: customDimensions
            )
            guard let rendered = renderFramedImage(
                source: source,
                target: target,
                framingMode: framingMode,
                filter: filter
            ) else {
                return nil
            }
            let encoded: Data?
            switch format {
            case .jpeg, .livePhoto, .motionPhoto:
                let quality = CGFloat(SnapshotCaptureLogic.jpegCompressionFactor(quality: jpegQuality))
                encoded = rendered.jpegData(compressionQuality: quality)
            case .png, .animatedLoop:
                encoded = rendered.pngData()
            }
            guard let data = encoded, !data.isEmpty else { return nil }
            return (data, target)
        }

        /// Encodes a power-of-two `<= 1024×1024` ISO 15444-1 `.j2c` codestream for
        /// Second Life `NewFileAgentInventory` Photo Album upload.
        static func encodeJ2kCodestream(
            source: UIImage,
            resolution: SnapshotPreviewPolicy.Resolution,
            customDimensions: SnapshotPreviewPolicy.Dimensions? = nil,
            framingMode: SnapshotPreviewPolicy.FramingMode,
            filter: SnapshotPreviewPolicy.ImageFilter = .none
        ) throws -> (bytes: Data, dimensions: SnapshotPreviewPolicy.Dimensions) {
            let srcDims = pixelDimensions(of: source)
            let uploadDims = SnapshotCaptureLogic.computeUploadDimensions(
                sourceWidth: srcDims.width,
                sourceHeight: srcDims.height,
                resolution: resolution,
                customDimensions: customDimensions
            )
            guard let rendered = renderFramedImage(
                source: source,
                target: uploadDims,
                framingMode: framingMode,
                filter: filter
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
                        let utType: UTType
                        switch format {
                        case .jpeg, .livePhoto, .motionPhoto:
                            utType = .jpeg
                        case .png:
                            utType = .png
                        case .animatedLoop:
                            utType = .webP
                        }
                        options.uniformTypeIdentifier = utType.identifier
                        creationRequest.addResource(with: .photo, data: data, options: options)
                    }
                    return .savedToPhotos
                } catch {
                    return .failed(error.localizedDescription)
                }

            case .denied, .restricted, .notDetermined:
                do {
                    let url = try await SnapshotTemporaryFileIO.writeTemporaryShareFile(
                        data: data,
                        fileNamePrefix: fileNamePrefix,
                        fileExtension: format.fileExtension
                    )
                    return .needsShareFallback(url)
                } catch {
                    return .failed("Photos access is disabled and temporary export failed: \(error.localizedDescription)")
                }

            @unknown default:
                return .failed("Unable to determine Photos library permission.")
            }
        }

        /// Saves a native paired Apple Live Photo (`.photo` + `.pairedVideo` sharing a
        /// `contentIdentifier` UUID) via `PHAssetCreationRequest`.
        static func saveLivePhotoToPhotosOrPrepareShare(
            payload: LivePhotoExportPayload,
            fileNamePrefix: String
        ) async -> SnapshotPhotoSaveOutcome {
            let authStatus = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            switch authStatus {
            case .authorized, .limited:
                do {
                    try await PHPhotoLibrary.shared().performChanges {
                        let creationRequest = PHAssetCreationRequest.forAsset()
                        let photoOptions = PHAssetResourceCreationOptions()
                        photoOptions.originalFilename = "\(fileNamePrefix).jpg"
                        photoOptions.uniformTypeIdentifier = UTType.jpeg.identifier
                        creationRequest.addResource(with: .photo, data: payload.photoData, options: photoOptions)

                        let videoOptions = PHAssetResourceCreationOptions()
                        videoOptions.originalFilename = "\(fileNamePrefix).mov"
                        videoOptions.uniformTypeIdentifier = UTType.quickTimeMovie.identifier
                        videoOptions.shouldMoveFile = false
                        creationRequest.addResource(
                            with: .pairedVideo,
                            fileURL: payload.pairedVideoURL,
                            options: videoOptions
                        )
                    }
                    return .savedToPhotos
                } catch {
                    return .failed(error.localizedDescription)
                }

            case .denied, .restricted, .notDetermined:
                return .needsShareFallback(payload.pairedVideoURL)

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

    // MARK: - Native SwiftUI Snapshot Preview Sheet (iOS)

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
        @Binding var hideInterfaceBeforeCapture: Bool

        /// Requests a fresh frozen frame from the hosting world viewport.
        var onRetake: (_ hideHud: Bool, _ hideInterface: Bool) async -> UIImage?
        /// Requests a fresh frame using independent visibility toggles and target dimensions
        /// (enabling native offscreen 3D rendering without live viewport flicker).
        var onCaptureWithOptions: (
            (SnapshotPreviewPolicy.CaptureVisibilityOptions, SnapshotPreviewPolicy.Dimensions) async -> UIImage?
        )?
        /// Keeps `WorldInputFocusController.textInputFocused` synchronized while
        /// editing text fields so hardware world keys never fire.
        var onTextInputFocusChanged: (Bool) -> Void = { _ in }
        /// Extracts a trailing 1s–3s micro-video MP4 from the armed Instant Replay buffer
        /// (or captures a short burst if replay is off) for Live Photo, Animated Loop, or Motion Photo export.
        var onExtractMicroVideo: ((Int64) async -> URL?)?

        @State private var state: SnapshotPreviewState
        @State private var filteredPreviewImage: UIImage?
        @State private var customWidthText: String
        @State private var customHeightText: String
        @State private var pendingJ2kBytes: Data?
        @State private var quoteTask: Task<Void, Never>?
        @State private var shareTask: Task<Void, Never>?
        @State private var filterPreviewTask: Task<Void, Never>?
        @State private var fileSizeEstimateTask: Task<Void, Never>?
        @State private var autoRefreshTask: Task<Void, Never>?
        @State private var shareFileURL: URL?
        @State private var showingShareSheet = false
        @State private var quickLookExpanded = false
        @State private var freezeFrameBeforeSnapshot: Bool?
        @State private var userModifiedFreezeFrame = false
        @FocusState private var focusedField: FocusField?

        private enum FocusField: Hashable {
            case name
            case description
            case customWidth
            case customHeight
            case postcardRecipient
            case postcardSubject
            case postcardMessage
        }

        init(
            capturedImage: Binding<UIImage?>,
            hideHudBeforeCapture: Binding<Bool>,
            hideInterfaceBeforeCapture: Binding<Bool> = .constant(false),
            isConnected: Bool,
            uploadCapabilityURL: String?,
            webProfileCapabilityURL: String? = nil,
            profileFeedCapabilityURL: String? = nil,
            sendPostcardCapabilityURL: String? = nil,
            locationMetadata: SnapshotPreviewPolicy.ProfileFeedLocation? = nil,
            onRetake: @escaping (_ hideHud: Bool, _ hideInterface: Bool) async -> UIImage?,
            onCaptureWithOptions: (
                (SnapshotPreviewPolicy.CaptureVisibilityOptions, SnapshotPreviewPolicy.Dimensions) async -> UIImage?
            )? = nil,
            onTextInputFocusChanged: @escaping (Bool) -> Void = { _ in },
            onExtractMicroVideo: ((Int64) async -> URL?)? = nil
        ) {
            self._capturedImage = capturedImage
            self._hideHudBeforeCapture = hideHudBeforeCapture
            self._hideInterfaceBeforeCapture = hideInterfaceBeforeCapture
            self.onRetake = onRetake
            self.onCaptureWithOptions = onCaptureWithOptions
            self.onTextInputFocusChanged = onTextInputFocusChanged
            self.onExtractMicroVideo = onExtractMicroVideo

            let initialDims: SnapshotPreviewPolicy.Dimensions
            if let image = capturedImage.wrappedValue {
                initialDims = SnapshotImageRenderer.pixelDimensions(of: image)
            } else {
                initialDims = SnapshotPreviewPolicy.Dimensions(width: 1920, height: 1080)
            }
            let initialState = SnapshotPreviewState(
                sourceDimensions: initialDims,
                isConnected: isConnected,
                uploadCapabilityURL: uploadCapabilityURL,
                webProfileCapabilityURL: webProfileCapabilityURL,
                profileFeedCapabilityURL: profileFeedCapabilityURL,
                sendPostcardCapabilityURL: sendPostcardCapabilityURL,
                locationMetadata: locationMetadata,
                hideHudBeforeCapture: hideHudBeforeCapture.wrappedValue,
                hideInterfaceBeforeCapture: hideInterfaceBeforeCapture.wrappedValue
            )
            self._state = State(initialValue: initialState)
            self._customWidthText = State(initialValue: "\(initialState.customWidth)")
            self._customHeightText = State(initialValue: "\(initialState.customHeight)")
        }

        private var isSessionConnected: Bool {
            if case .connected = lifecycleStore.state { return true }
            return false
        }

        private var activeSenderName: String {
            if case .connected(let session) = lifecycleStore.state {
                return session.displayName
            }
            return ""
        }

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    previewCard
                    quickLookSection
                    resolutionSection
                    formatSection
                    filterSection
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
                    shareFileURL = nil
                    SnapshotTemporaryFileIO.removeTemporaryShareFile(at: url)
                }
            }, content: {
                if let url = shareFileURL {
                    SnapshotShareSheetRepresentable(items: [url])
                }
            })
            .onAppear {
                freezeFrameBeforeSnapshot = cameraDirectorStore.freezeFrameEnabled
                cameraDirectorStore.setFreezeFrameEnabled(state.freezeFrame)
                scheduleFilteredPreviewUpdate()
                scheduleFileSizeEstimation()
                syncAutoRefreshTask()
            }
            .onChange(of: cameraDirectorStore.freezeFrameEnabled) { _, nextFrozen in
                if state.freezeFrame != nextFrozen {
                    state.setFreezeFrame(nextFrozen)
                    syncAutoRefreshTask()
                }
            }
            .onChange(of: focusedField) { _, next in
                onTextInputFocusChanged(next != nil)
            }
            .onChange(of: lifecycleStore.state) { _, nextState in
                if case .connected = nextState {
                    syncCapabilitiesFromStore(isConnected: true)
                } else {
                    cancelAllBackgroundTasks()
                    pendingJ2kBytes = nil
                    state.resetForDisconnect()
                }
            }
            .onChange(of: commerceInventoryStore.capabilities) { _, _ in
                syncCapabilitiesFromStore(isConnected: isSessionConnected)
                if !state.canUpload {
                    cancelQuoteTask()
                    pendingJ2kBytes = nil
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active, case .encodingAndQuoting = state.uploadGate.state {
                    cancelQuoteTask()
                    pendingJ2kBytes = nil
                    state.invalidatePendingQuote()
                }
            }
            .onDisappear {
                if !userModifiedFreezeFrame, let prior = freezeFrameBeforeSnapshot {
                    cameraDirectorStore.setFreezeFrameEnabled(prior)
                }
                cancelAllBackgroundTasks()
                pendingJ2kBytes = nil
                onTextInputFocusChanged(false)
            }
        }

        // MARK: - Frozen Preview Card

        private var previewCard: some View {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            theme.scrimSurfaceColor(
                                theme.scheme.scrim,
                                opacity: 0.85,
                                reduceTransparency: reduceTransparency
                            )
                        )
                        .overlay {
                            if let image = filteredPreviewImage ?? capturedImage {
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
                                scheduleFileSizeEstimation()
                            } label: {
                                Text(mode.label)
                                    .linkpointFont(.caption)
                                    .fontWeight(state.framingMode == mode ? .semibold : .regular)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                                    .background(
                                        state.framingMode == mode
                                            ? Color.accentColor
                                            : theme.scrimSurfaceColor(
                                                theme.scheme.scrim,
                                                opacity: 0.65,
                                                reduceTransparency: reduceTransparency
                                            ),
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
                    let estimatedSizePrefix = SnapshotPreviewPolicy.estimatedSizePrefix
                    Text("\(estimatedSizePrefix): \(state.estimatedFileSizeText)")
                        .linkpointFont(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("snapshot_estimated_size_label")
                }

                HStack {
                    Text(AppLocalization.string("snapshot.sl_j2k_dimensions", locale: locale, placeholders: ["width": "\(state.uploadDimensions.width)", "height": "\(state.uploadDimensions.height)"]))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button {
                        Task { await handleRetakeTapped() }
                    } label: {
                        Label(SnapshotPreviewPolicy.refreshFrameLabel, systemImage: "arrow.clockwise")
                            .linkpointFont(.caption)
                            .padding(.horizontal, 10)
                            .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .disabled(state.isBusy)
                    .accessibilityIdentifier("snapshot_refresh_button")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("snapshot_dimensions_summary")
            }
        }

        // MARK: - Resolution & Custom Dimensions

        private var resolutionSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader("Resolution")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SnapshotPreviewPolicy.Resolution.allCases, id: \.self) { preset in
                            AccessibleFilterChip(
                                label: preset.label,
                                isSelected: state.resolution == preset
                            ) {
                                if state.selectResolution(preset) {
                                    invalidateCachedPayload()
                                }
                                scheduleFileSizeEstimation()
                            }
                            .disabled(state.isBusy)
                            .accessibilityIdentifier("snapshot_resolution_\(preset.rawValue)")
                        }
                    }
                }

                if state.resolution == .custom {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            AccessibleLabeledField(
                                SnapshotPreviewPolicy.customWidthLabel,
                                accessibilityIdentifier: "snapshot_custom_width_field"
                            ) {
                                TextField(
                                    SnapshotPreviewPolicy.customWidthLabel,
                                    text: $customWidthText
                                )
                                .keyboardType(.numberPad)
                                .textFieldStyle(.roundedBorder)
                                .focusEffectDisabled()
                                .focused($focusedField, equals: .customWidth)
                                .linkpointFocusRing(isFocused: focusedField == .customWidth)
                                .disabled(state.isBusy)
                                .onChange(of: customWidthText) { _, next in
                                    applyCustomWidthInput(next)
                                }
                            }

                            AccessibleLabeledField(
                                SnapshotPreviewPolicy.customHeightLabel,
                                accessibilityIdentifier: "snapshot_custom_height_field"
                            ) {
                                TextField(
                                    SnapshotPreviewPolicy.customHeightLabel,
                                    text: $customHeightText
                                )
                                .keyboardType(.numberPad)
                                .textFieldStyle(.roundedBorder)
                                .focusEffectDisabled()
                                .focused($focusedField, equals: .customHeight)
                                .linkpointFocusRing(isFocused: focusedField == .customHeight)
                                .disabled(state.isBusy)
                                .onChange(of: customHeightText) { _, next in
                                    applyCustomHeightInput(next)
                                }
                            }
                        }

                        AccessibleSwitchRow(
                            title: SnapshotPreviewPolicy.constrainProportionsLabel,
                            isOn: Binding(
                                get: { state.constrainProportions },
                                set: { next in
                                    if state.setConstrainProportions(next) {
                                        invalidateCachedPayload()
                                    }
                                }
                            ),
                            accessibilityIdentifier: "snapshot_constrain_proportions_toggle"
                        )
                        .disabled(state.isBusy)
                        .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                    }
                    .padding(12)
                    .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }

        // MARK: - Format & JPEG Quality

        private var formatSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader("Local Format")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SnapshotPreviewPolicy.LocalFormat.allCases, id: \.self) { fmt in
                            AccessibleFilterChip(
                                label: fmt.label,
                                isSelected: state.localFormat == fmt
                            ) {
                                if state.selectLocalFormat(fmt) {
                                    invalidateCachedPayload()
                                }
                                scheduleFileSizeEstimation()
                            }
                            .disabled(state.isBusy)
                            .accessibilityIdentifier("snapshot_format_\(fmt.rawValue)")
                        }
                    }
                }

                if state.localFormat.supportsJpegQuality {
                    AccessibleLabeledSlider(
                        label: SnapshotPreviewPolicy.jpegQualityLabel,
                        value: Binding(
                            get: { Double(state.jpegQuality) },
                            set: { next in
                                if state.updateJpegQuality(Int(next.rounded())) {
                                    scheduleFileSizeEstimation()
                                }
                            }
                        ),
                        range: Double(SnapshotPreviewPolicy.minJpegQuality) ... Double(SnapshotPreviewPolicy.maxJpegQuality),
                        unit: .percent,
                        enabled: !state.isBusy,
                        accessibilityIdentifier: "snapshot_jpeg_quality_slider"
                    )
                    .padding(12)
                    .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }

        // MARK: - Core Image Filter Presets

        private var filterSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader(SnapshotPreviewPolicy.filterSectionTitle)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SnapshotPreviewPolicy.ImageFilter.allCases, id: \.self) { preset in
                            AccessibleFilterChip(
                                label: preset.label,
                                isSelected: state.filter == preset
                            ) {
                                if state.selectFilter(preset) {
                                    invalidateCachedPayload()
                                }
                                scheduleFilteredPreviewUpdate()
                                scheduleFileSizeEstimation()
                            }
                            .disabled(state.isBusy)
                            .accessibilityIdentifier("snapshot_filter_\(preset.rawValue)")
                        }
                    }
                }
            }
        }

        // MARK: - Editable Name & Description

        private var metadataSection: some View {
            VStack(alignment: .leading, spacing: 12) {
                AccessibleSectionHeader("Details")

                AccessibleLabeledField(L10n.Shell.Ui.snapshotName.key) {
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
                HStack {
                    Spacer()
                    Text("\(state.name.count)/\(SnapshotCaptureLogic.maxNameLength)")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }

                AccessibleLabeledField(L10n.Parcel.description.key) {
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
                HStack {
                    Spacer()
                    Text("\(state.description.count)/\(SnapshotCaptureLogic.maxDescriptionLength)")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
        }

        // MARK: - Quick Look (Depth of Field & Local Studio Light)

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
                    DepthOfFieldControlsContent(
                        identifiers: DepthOfFieldControlIdentifiers(
                            toggle: "snapshot_dof_toggle",
                            thermalNotice: "snapshot_dof_thermal_notice",
                            focusModePrefix: "snapshot_dof_mode_",
                            focusLockButton: "snapshot_dof_focus_lock_button",
                            liveFocusReadout: "snapshot_dof_live_focus_readout",
                            focusSlider: "snapshot_dof_focus_slider",
                            fStopSlider: "snapshot_dof_fstop_slider"
                        ),
                        minTouchTarget: SnapshotPreviewPolicy.minimumTouchTarget,
                        thermalNoticeFont: .caption,
                        showThermalNotice: true
                    )

                    Divider()

                    StudioLightControlsContent(
                        identifiers: StudioLightControlIdentifiers(
                            toggle: "snapshot_studio_light_toggle",
                            intensitySlider: "snapshot_studio_light_intensity_slider",
                            temperatureSlider: "snapshot_studio_light_temperature_slider",
                            presetPrefix: "snapshot_studio_light_preset_"
                        ),
                        studioLightToggleTitle: L10n.Shell.Docked.photoToolsStudioLightLocal,
                        studioLightToggleSummary: L10n.Shell.Docked.photoToolsStudioLightSummary,
                        minTouchTarget: SnapshotPreviewPolicy.minimumTouchTarget,
                        showStudioLightDetails: true
                    )
                }
            }
            .padding(12)
            .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }

        // MARK: - Capture Options

        private var captureOptionsSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader(SnapshotPreviewPolicy.captureOptionsSectionTitle)
                VStack(spacing: 4) {
                    AccessibleSwitchRow(
                        title: SnapshotPreviewPolicy.hideHudsLabel,
                        isOn: Binding(
                            get: { state.hideHudBeforeCapture },
                            set: { next in
                                state.setHideHudBeforeCapture(next)
                                hideHudBeforeCapture = next
                                if state.autoRefresh {
                                    Task { await handleRetakeTapped() }
                                }
                            }
                        ),
                        accessibilityIdentifier: "snapshot_hide_hud_toggle"
                    )
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)

                    AccessibleSwitchRow(
                        title: SnapshotPreviewPolicy.hideInterfaceLabel,
                        isOn: Binding(
                            get: { state.hideInterfaceBeforeCapture },
                            set: { next in
                                state.setHideInterfaceBeforeCapture(next)
                                hideInterfaceBeforeCapture = next
                                if state.autoRefresh {
                                    Task { await handleRetakeTapped() }
                                }
                            }
                        ),
                        accessibilityIdentifier: "snapshot_hide_interface_toggle"
                    )
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)

                    AccessibleSwitchRow(
                        title: SnapshotPreviewPolicy.includeNameTagsLabel,
                        isOn: Binding(
                            get: { state.visibilityOptions.includeNameTags },
                            set: { next in
                                _ = state.setIncludeNameTags(next)
                                if state.autoRefresh {
                                    Task { await handleRetakeTapped() }
                                }
                            }
                        ),
                        accessibilityIdentifier: "snapshot_include_nametags_toggle"
                    )
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)

                    AccessibleSwitchRow(
                        title: SnapshotPreviewPolicy.freezeFrameLabel,
                        isOn: Binding(
                            get: { state.freezeFrame },
                            set: { next in
                                userModifiedFreezeFrame = true
                                state.setFreezeFrame(next)
                                cameraDirectorStore.setFreezeFrameEnabled(next)
                                syncAutoRefreshTask()
                            }
                        ),
                        accessibilityIdentifier: "snapshot_freeze_frame_toggle"
                    )
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)

                    AccessibleSwitchRow(
                        title: SnapshotPreviewPolicy.autoRefreshLabel,
                        isOn: Binding(
                            get: { state.autoRefresh },
                            set: { next in
                                state.setAutoRefresh(next)
                                syncAutoRefreshTask()
                            }
                        ),
                        accessibilityIdentifier: "snapshot_auto_refresh_toggle"
                    )
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }

        // MARK: - Destination, Postcard Fields & Fee

        private var destinationAndFeeSection: some View {
            VStack(alignment: .leading, spacing: 10) {
                AccessibleSectionHeader(SnapshotPreviewPolicy.destinationSectionTitle)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SnapshotPreviewPolicy.Destination.allCases, id: \.self) { dest in
                            AccessibleFilterChip(
                                label: dest.label,
                                isSelected: state.destination == dest
                            ) {
                                state.selectDestination(dest)
                            }
                            .disabled(state.isBusy)
                            .accessibilityIdentifier("snapshot_destination_\(dest.rawValue)")
                        }
                    }
                }

                if state.destination == .photoAlbum {
                    HStack {
                        Label(
                            L10n.Shell.Ui.destination.formatted(in: locale, ["v1": "\(SnapshotPreviewPolicy.Destination.photoAlbum.label)"]),
                            systemImage: SnapshotPreviewPolicy.Destination.photoAlbum.systemImage
                        )
                        .linkpointFont(.subheadline)
                        Spacer(minLength: 8)
                        Text(state.feeText)
                            .linkpointFont(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(state.hasActiveQuote ? Color.accentColor : .primary)
                            .accessibilityIdentifier("snapshot_fee_label")
                    }
                    .padding(12)
                    .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("snapshot_destination_fee_row")
                }

                if state.destination == .profileFeed, let location = state.locationMetadata, location.isValid {
                    VStack(alignment: .leading, spacing: 4) {
                        AccessibleSwitchRow(
                            title: L10n.Shell.Ui.includeLocation.localized(in: locale),
                            isOn: Binding(
                                get: { state.includeLocationInProfileFeed },
                                set: { next in
                                    _ = state.setIncludeLocationInProfileFeed(next)
                                }
                            ),
                            accessibilityIdentifier: "snapshot_profile_feed_location_toggle"
                        )
                        .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                        .disabled(state.isBusy)

                        if state.includeLocationInProfileFeed {
                            Text(location.displayText)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("snapshot_profile_feed_location_text")
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if state.destination == .postcardEmail {
                    VStack(alignment: .leading, spacing: 10) {
                        AccessibleLabeledField(
                            SnapshotPreviewPolicy.postcardRecipientLabel,
                            accessibilityIdentifier: "snapshot_postcard_recipient_field"
                        ) {
                            TextField(
                                SnapshotPreviewPolicy.postcardRecipientLabel,
                                text: Binding(
                                    get: { state.postcardRecipientEmail },
                                    set: { state.updatePostcardRecipientEmail($0) }
                                )
                            )
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .textFieldStyle(.roundedBorder)
                            .focusEffectDisabled()
                            .focused($focusedField, equals: .postcardRecipient)
                            .linkpointFocusRing(isFocused: focusedField == .postcardRecipient)
                            .disabled(state.isBusy)
                        }

                        AccessibleLabeledField(
                            SnapshotPreviewPolicy.postcardSubjectLabel,
                            accessibilityIdentifier: "snapshot_postcard_subject_field"
                        ) {
                            TextField(
                                SnapshotPreviewPolicy.postcardSubjectLabel,
                                text: Binding(
                                    get: { state.postcardSubject },
                                    set: { state.updatePostcardSubject($0) }
                                )
                            )
                            .textFieldStyle(.roundedBorder)
                            .focusEffectDisabled()
                            .focused($focusedField, equals: .postcardSubject)
                            .linkpointFocusRing(isFocused: focusedField == .postcardSubject)
                            .disabled(state.isBusy)
                        }

                        AccessibleLabeledField(
                            SnapshotPreviewPolicy.postcardMessageLabel,
                            accessibilityIdentifier: "snapshot_postcard_message_field"
                        ) {
                            TextField(
                                SnapshotPreviewPolicy.postcardMessageLabel,
                                text: Binding(
                                    get: { state.postcardMessage },
                                    set: { state.updatePostcardMessage($0) }
                                ),
                                axis: .vertical
                            )
                            .lineLimit(2 ... 4)
                            .textFieldStyle(.roundedBorder)
                            .focusEffectDisabled()
                            .focused($focusedField, equals: .postcardMessage)
                            .linkpointFocusRing(isFocused: focusedField == .postcardMessage)
                            .disabled(state.isBusy)
                        }
                    }
                    .padding(12)
                    .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if let notice = state.inlineNotice {
                    VStack(alignment: .leading, spacing: 8) {
                        AccessibleStatusBanner(notice, role: .warning, font: .callout)
                            .accessibilityIdentifier("snapshot_unavailable_notice")

                        if state.destination == .profileFeed || state.destination == .postcardEmail {
                            HStack(spacing: 8) {
                                Button(SnapshotPreviewPolicy.fallbackLocalSaveLabel) {
                                    state.selectDestination(.localSave)
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                                .accessibilityIdentifier("snapshot_fallback_local_button")

                                Button(SnapshotPreviewPolicy.fallbackShareSheetLabel) {
                                    state.selectDestination(.shareSheet)
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                                .accessibilityIdentifier("snapshot_fallback_share_button")
                            }
                        }
                    }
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

            switch state.shareSubmissionStatus {
            case .idle:
                EmptyView()
            case .submitting(let message):
                AccessibleLoadingRow(message, font: .callout)
                    .accessibilityIdentifier("snapshot_share_submitting_indicator")
            case .submitted(let message):
                AccessibleStatusBanner(message, role: .status, font: .callout)
                    .accessibilityIdentifier("snapshot_share_success_banner")
            case .failed(let message):
                ActionErrorBanner(
                    message: message,
                    onDismiss: { state.setShareSubmissionStatus(.idle) },
                    messageAccessibilityIdentifier: "snapshot_share_error_banner"
                )
            }
        }

        // MARK: - Dual Action Bar

        private var isPrimaryActionDisabled: Bool {
            guard capturedImage != nil, !state.isBusy else { return true }
            switch state.destination {
            case .localSave:
                return state.localSaveStatus == .saving
            case .photoAlbum:
                return !state.canUpload
            case .profileFeed:
                return !state.destinationAvailability(for: .profileFeed).isAvailable
            case .postcardEmail:
                return !state.canSubmitPostcard
            case .shareSheet:
                return false
            }
        }

        private var actionBar: some View {
            HStack(spacing: 12) {
                Button {
                    Task { await handleSaveToPhotosTapped() }
                } label: {
                    Label(L10n.Shell.Ui.saveToPhotos.key, systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity, minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                }
                .buttonStyle(.bordered)
                .disabled(capturedImage == nil || state.localSaveStatus == .saving)
                .accessibilityIdentifier("snapshot_save_photos_button")

                Button {
                    handlePrimaryDestinationAction()
                } label: {
                    HStack(spacing: 6) {
                        if state.isBusy {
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
            .background(theme.translucentBarStyle(reduceTransparency: reduceTransparency))
        }

        // MARK: - Actions

        private func syncCapabilitiesFromStore(isConnected: Bool) {
            state.updateCapabilities(
                isConnected: isConnected,
                uploadCapabilityURL: commerceInventoryStore.uploadCapabilityUrl,
                profileFeedCapabilityURL: commerceInventoryStore.profileFeedCapabilityUrl,
                sendPostcardCapabilityURL: commerceInventoryStore.sendPostcardCapabilityUrl,
                webProfileCapabilityURL: commerceInventoryStore.webProfileUploadCapabilityUrl
            )
        }

        private func applyCustomWidthInput(_ text: String) {
            guard let parsed = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
            let changed = state.updateCustomWidth(parsed)
            if changed {
                invalidateCachedPayload()
                scheduleFileSizeEstimation()
            }
            let syncedHeight = "\(state.customHeight)"
            if customHeightText != syncedHeight {
                customHeightText = syncedHeight
            }
        }

        private func applyCustomHeightInput(_ text: String) {
            guard let parsed = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
            let changed = state.updateCustomHeight(parsed)
            if changed {
                invalidateCachedPayload()
                scheduleFileSizeEstimation()
            }
            let syncedWidth = "\(state.customWidth)"
            if customWidthText != syncedWidth {
                customWidthText = syncedWidth
            }
        }

        private func handleCloseTapped() {
            guard state.canDismiss else { return }
            cancelAllBackgroundTasks()
            pendingJ2kBytes = nil
            state.invalidatePendingQuote()
            focusedField = nil
            onTextInputFocusChanged(false)
            dismiss()
        }

        private func captureFreshImage() async -> UIImage? {
            if let onCaptureWithOptions {
                return await onCaptureWithOptions(state.visibilityOptions, state.targetDimensions)
            }
            return await onRetake(state.hideHudBeforeCapture, state.hideInterfaceBeforeCapture)
        }

        private func handleRetakeTapped() async {
            guard !state.isBusy else { return }
            cancelQuoteTask()
            pendingJ2kBytes = nil
            state.invalidatePendingQuote()
            focusedField = nil
            onTextInputFocusChanged(false)
            let nextImage = await captureFreshImage()
            if let nextImage {
                capturedImage = nextImage
                state.applyRetake(
                    newSourceDimensions: SnapshotImageRenderer.pixelDimensions(of: nextImage)
                )
                scheduleFilteredPreviewUpdate()
                scheduleFileSizeEstimation()
            }
        }

        private func handlePrimaryDestinationAction() {
            focusedField = nil
            switch state.destination {
            case .localSave:
                Task { await handleSaveToPhotosTapped() }
            case .photoAlbum:
                handlePrimaryUploadTapped()
            case .profileFeed:
                runProfileFeedUpload()
            case .postcardEmail:
                runSendPostcard()
            case .shareSheet:
                Task { await handleShareSheetTapped() }
            }
        }

        private func handleSaveToPhotosTapped() async {
            guard let image = capturedImage else { return }
            focusedField = nil
            state.setLocalSaveStatus(.saving)

            let resolution = state.resolution
            let customDims = state.customDimensions
            let framingMode = state.framingMode
            let format = state.localFormat
            let jpegQuality = state.jpegQuality
            let filter = state.filter
            let fallbackStamp = SnapshotCaptureLogic.defaultSnapshotName()
            let prefix = SnapshotCaptureLogic.sanitizeFileNamePrefix(
                state.name,
                fallback: SnapshotCaptureLogic.sanitizeFileNamePrefix(fallbackStamp, fallback: "Linkpoint_Snapshot")
            )

            let encoded = await Task.detached(priority: .userInitiated) {
                SnapshotImageRenderer.encodeLocalImageData(
                    source: image,
                    resolution: resolution,
                    customDimensions: customDims,
                    framingMode: framingMode,
                    format: format,
                    jpegQuality: jpegQuality,
                    filter: filter
                )
            }.value

            guard let encoded else {
                state.setLocalSaveStatus(.failed("Unable to render snapshot image."))
                return
            }

            if format.isMotionFormat {
                let microVideoURL = await onExtractMicroVideo?(MotionExportLogic.microVideoDefaultDurationMs)
                switch format {
                case .livePhoto:
                    if let microVideoURL,
                       let payload = await MotionSnapshotExporter.packageLivePhoto(
                           jpegData: encoded.data,
                           mp4URL: microVideoURL
                       ) {
                        defer { try? FileManager.default.removeItem(at: payload.pairedVideoURL) }
                        let outcome = await SnapshotPhotoLibrarySaver.saveLivePhotoToPhotosOrPrepareShare(
                            payload: payload,
                            fileNamePrefix: prefix
                        )
                        applyLocalSaveOutcome(
                            outcome,
                            format: format,
                            dimensions: encoded.dimensions,
                            prefix: prefix
                        )
                        return
                    }
                    state.setLocalSaveStatus(.failed("Unable to package Live Photo micro-video."))
                    return

                case .animatedLoop:
                    if let microVideoURL,
                       let animatedData = await MotionSnapshotExporter.exportBoundedAnimatedLoop(
                           fromMp4URL: microVideoURL
                       ) {
                        let outcome = await SnapshotPhotoLibrarySaver.saveToPhotosOrPrepareShare(
                            data: animatedData,
                            fileNamePrefix: prefix,
                            format: .animatedLoop
                        )
                        applyLocalSaveOutcome(
                            outcome,
                            format: format,
                            dimensions: encoded.dimensions,
                            prefix: prefix
                        )
                        return
                    }
                    state.setLocalSaveStatus(.failed("Unable to encode animated loop within 5 MiB limit."))
                    return

                case .motionPhoto:
                    if let microVideoURL,
                       let mp4Bytes = try? Data(contentsOf: microVideoURL),
                       let motionData = MotionExportLogic.packageMotionPhotoJpeg(
                           jpegBytes: encoded.data,
                           mp4Bytes: mp4Bytes
                       ) {
                        let outcome = await SnapshotPhotoLibrarySaver.saveToPhotosOrPrepareShare(
                            data: motionData,
                            fileNamePrefix: prefix,
                            format: .motionPhoto
                        )
                        applyLocalSaveOutcome(
                            outcome,
                            format: format,
                            dimensions: encoded.dimensions,
                            prefix: prefix
                        )
                        return
                    }
                    state.setLocalSaveStatus(.failed("Unable to package Motion Photo JPEG."))
                    return

                case .jpeg, .png:
                    break
                }
            }

            let outcome = await SnapshotPhotoLibrarySaver.saveToPhotosOrPrepareShare(
                data: encoded.data,
                fileNamePrefix: prefix,
                format: format
            )
            applyLocalSaveOutcome(
                outcome,
                format: format,
                dimensions: encoded.dimensions,
                prefix: prefix
            )
        }

        private func applyLocalSaveOutcome(
            _ outcome: SnapshotPhotoSaveOutcome,
            format: SnapshotPreviewPolicy.LocalFormat,
            dimensions: SnapshotPreviewPolicy.Dimensions,
            prefix: String
        ) {
            switch outcome {
            case .savedToPhotos:
                state.setLocalSaveStatus(
                    .saved("Saved \(format.label) (\(dimensions.width)×\(dimensions.height)) to Photos.")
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

        private func handleShareSheetTapped() async {
            guard let image = capturedImage else { return }
            focusedField = nil
            state.setLocalSaveStatus(.saving)

            let resolution = state.resolution
            let customDims = state.customDimensions
            let framingMode = state.framingMode
            let format = state.localFormat
            let jpegQuality = state.jpegQuality
            let filter = state.filter
            let fallbackStamp = SnapshotCaptureLogic.defaultSnapshotName()
            let prefix = SnapshotCaptureLogic.sanitizeFileNamePrefix(
                state.name,
                fallback: SnapshotCaptureLogic.sanitizeFileNamePrefix(fallbackStamp, fallback: "Linkpoint_Snapshot")
            )

            let encoded = await Task.detached(priority: .userInitiated) {
                SnapshotImageRenderer.encodeLocalImageData(
                    source: image,
                    resolution: resolution,
                    customDimensions: customDims,
                    framingMode: framingMode,
                    format: format,
                    jpegQuality: jpegQuality,
                    filter: filter
                )
            }.value

            guard let encoded else {
                state.setLocalSaveStatus(.failed("Unable to render snapshot image."))
                return
            }

            do {
                let url = try await SnapshotTemporaryFileIO.writeTemporaryShareFile(
                    data: encoded.data,
                    fileNamePrefix: prefix,
                    fileExtension: format.fileExtension
                )
                shareFileURL = url
                showingShareSheet = true
                state.setLocalSaveStatus(.idle)
            } catch {
                state.setLocalSaveStatus(.failed(error.localizedDescription))
            }
        }

        private func runProfileFeedUpload() {
            guard let image = capturedImage else { return }
            shareTask?.cancel()
            state.setShareSubmissionStatus(.submitting("Posting to Profile Feed…"))

            let resolution = state.resolution
            let customDims = state.customDimensions
            let framingMode = state.framingMode
            let format = state.localFormat
            let jpegQuality = state.jpegQuality
            let filter = state.filter
            let caption = state.name
            let description = state.description
            let includeLocation = state.includeLocationInProfileFeed
            let locationMetadata = state.locationMetadata
            let useMultipartWebProfile = includeLocation
                || (commerceInventoryStore.webProfileUploadCapabilityUrl != nil
                    && commerceInventoryStore.profileFeedCapabilityUrl == nil)

            shareTask = Task {
                do {
                    let encoded = await Task.detached(priority: .userInitiated) {
                        SnapshotImageRenderer.encodeLocalImageData(
                            source: image,
                            resolution: resolution,
                            customDimensions: customDims,
                            framingMode: framingMode,
                            format: format,
                            jpegQuality: jpegQuality,
                            filter: filter
                        )
                    }.value
                    try Task.checkCancellation()
                    guard let encoded else {
                        state.setShareSubmissionStatus(.failed("Unable to render snapshot image."))
                        return
                    }
                    if useMultipartWebProfile {
                        let response = try await commerceInventoryStore.postSnapshotToProfileFeed(
                            imageData: encoded.data,
                            format: format,
                            caption: caption,
                            includeLocation: includeLocation,
                            location: locationMetadata
                        )
                        try Task.checkCancellation()
                        state.setShareSubmissionStatus(.submitted(response.message))
                    } else {
                        let result = try await commerceInventoryStore.uploadSnapshotToProfileFeed(
                            caption: caption,
                            description: description,
                            imageFormat: format,
                            imageData: encoded.data
                        )
                        try Task.checkCancellation()
                        state.setShareSubmissionStatus(.submitted(result.statusMessage))
                    }
                } catch is CancellationError {
                    // Cancelled cleanly.
                } catch {
                    state.setShareSubmissionStatus(.failed(error.localizedDescription))
                }
            }
        }

        private func runSendPostcard() {
            guard let image = capturedImage else { return }
            shareTask?.cancel()
            state.setShareSubmissionStatus(.submitting("Sending Postcard…"))

            let resolution = state.resolution
            let customDims = state.customDimensions
            let framingMode = state.framingMode
            let jpegQuality = state.jpegQuality
            let filter = state.filter
            let recipient = state.postcardRecipientEmail
            let subject = state.postcardSubject
            let message = state.postcardMessage
            let sender = activeSenderName

            shareTask = Task {
                do {
                    let encoded = await Task.detached(priority: .userInitiated) {
                        SnapshotImageRenderer.encodeLocalImageData(
                            source: image,
                            resolution: resolution,
                            customDimensions: customDims,
                            framingMode: framingMode,
                            format: .jpeg,
                            jpegQuality: jpegQuality,
                            filter: filter
                        )
                    }.value
                    try Task.checkCancellation()
                    guard let encoded else {
                        state.setShareSubmissionStatus(.failed("Unable to render snapshot JPEG."))
                        return
                    }
                    let result = try await commerceInventoryStore.sendSnapshotPostcard(
                        to: recipient,
                        subject: subject,
                        message: message,
                        senderName: sender,
                        jpegData: encoded.data
                    )
                    try Task.checkCancellation()
                    state.setShareSubmissionStatus(.submitted(result.statusMessage))
                } catch is CancellationError {
                    // Cancelled cleanly.
                } catch {
                    state.setShareSubmissionStatus(.failed(error.localizedDescription))
                }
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

            let resolution = state.resolution
            let customDims = state.customDimensions
            let framingMode = state.framingMode
            let filter = state.filter
            let quoteRequest = state.makeQuoteRequest()

            quoteTask = Task {
                do {
                    let encoded = try await Task.detached(priority: .userInitiated) {
                        try SnapshotImageRenderer.encodeJ2kCodestream(
                            source: image,
                            resolution: resolution,
                            customDimensions: customDims,
                            framingMode: framingMode,
                            filter: filter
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

        private func scheduleFilteredPreviewUpdate() {
            filterPreviewTask?.cancel()
            guard let source = capturedImage else {
                filteredPreviewImage = nil
                return
            }
            let filter = state.filter
            if filter == .none {
                filteredPreviewImage = source
                return
            }
            filterPreviewTask = Task {
                let rendered = await Task.detached(priority: .userInitiated) {
                    SnapshotImageRenderer.renderFilteredPreview(source: source, filter: filter)
                }.value
                guard !Task.isCancelled else { return }
                filteredPreviewImage = rendered
            }
        }

        private func scheduleFileSizeEstimation() {
            fileSizeEstimateTask?.cancel()
            guard let source = capturedImage else {
                state.setEstimatedFileSizeBytes(nil)
                return
            }
            let resolution = state.resolution
            let customDims = state.customDimensions
            let framingMode = state.framingMode
            let format = state.localFormat
            let jpegQuality = state.jpegQuality
            let filter = state.filter

            fileSizeEstimateTask = Task {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                let byteCount = await Task.detached(priority: .utility) {
                    SnapshotImageRenderer.encodeLocalImageData(
                        source: source,
                        resolution: resolution,
                        customDimensions: customDims,
                        framingMode: framingMode,
                        format: format,
                        jpegQuality: jpegQuality,
                        filter: filter
                    )?.data.count
                }.value
                guard !Task.isCancelled else { return }
                state.setEstimatedFileSizeBytes(byteCount)
            }
        }

        private func syncAutoRefreshTask() {
            autoRefreshTask?.cancel()
            autoRefreshTask = nil
            guard state.autoRefresh || !state.freezeFrame else { return }
            autoRefreshTask = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(1200))
                    guard !Task.isCancelled else { break }
                    guard !state.isBusy, focusedField == nil else { continue }
                    let nextImage = await captureFreshImage()
                    guard !Task.isCancelled, let nextImage else { continue }
                    capturedImage = nextImage
                    state.applyRetake(
                        newSourceDimensions: SnapshotImageRenderer.pixelDimensions(of: nextImage)
                    )
                    scheduleFilteredPreviewUpdate()
                    scheduleFileSizeEstimation()
                }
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

        private func cancelAllBackgroundTasks() {
            cancelQuoteTask()
            shareTask?.cancel()
            shareTask = nil
            filterPreviewTask?.cancel()
            filterPreviewTask = nil
            fileSizeEstimateTask?.cancel()
            fileSizeEstimateTask = nil
            autoRefreshTask?.cancel()
            autoRefreshTask = nil
        }
    }
#elseif canImport(AppKit)
    import AppKit
    import Foundation
    import ImageIO
    import SwiftUI
    import UniformTypeIdentifiers

    // MARK: - macOS Image Rendering & ISO 15444-1 J2K Encoding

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

        /// Produces a live filtered preview image off the main thread.
        static func renderFilteredPreview(
            source: NSImage,
            filter: SnapshotPreviewPolicy.ImageFilter
        ) -> NSImage {
            guard filter != .none else { return source }
            var proposedRect = CGRect(origin: .zero, size: source.size)
            guard let cgSource = source.cgImage(
                forProposedRect: &proposedRect,
                context: nil,
                hints: nil
            ) else {
                return source
            }
            let filtered = SnapshotCoreImageFilterEngine.apply(filter, to: cgSource)
            return NSImage(
                cgImage: filtered,
                size: NSSize(width: filtered.width, height: filtered.height)
            )
        }

        /// Encodes a power-of-two `<= 1024×1024` ISO 15444-1 `.j2c`
        /// codestream for Second Life `NewFileAgentInventory` upload,
        /// mirroring the UIKit form's dimensions, filter, and validation.
        static func encodeJ2kCodestream(
            source: NSImage,
            resolution: SnapshotPreviewPolicy.Resolution,
            customDimensions: SnapshotPreviewPolicy.Dimensions? = nil,
            framingMode: SnapshotPreviewPolicy.FramingMode,
            filter: SnapshotPreviewPolicy.ImageFilter = .none
        ) throws -> (bytes: Data, dimensions: SnapshotPreviewPolicy.Dimensions) {
            let srcDims = pixelDimensions(of: source)
            let uploadDims = SnapshotCaptureLogic.computeUploadDimensions(
                sourceWidth: srcDims.width,
                sourceHeight: srcDims.height,
                resolution: resolution,
                customDimensions: customDimensions
            )
            guard let cgImage = renderFramedCGImage(
                source: source,
                target: uploadDims,
                framingMode: framingMode,
                filter: filter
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
            framingMode: SnapshotPreviewPolicy.FramingMode,
            filter: SnapshotPreviewPolicy.ImageFilter = .none
        ) -> CGImage? {
            var proposedRect = CGRect(origin: .zero, size: source.size)
            guard let rawCG = source.cgImage(
                forProposedRect: &proposedRect,
                context: nil,
                hints: nil
            ), target.width > 0, target.height > 0 else {
                return nil
            }
            let cgSource = SnapshotCoreImageFilterEngine.apply(filter, to: rawCG)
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
            customDimensions: SnapshotPreviewPolicy.Dimensions? = nil,
            framingMode: SnapshotPreviewPolicy.FramingMode,
            format: SnapshotPreviewPolicy.LocalFormat,
            jpegQuality: Int = SnapshotPreviewPolicy.defaultJpegQuality,
            filter: SnapshotPreviewPolicy.ImageFilter = .none
        ) -> (data: Data, dimensions: SnapshotPreviewPolicy.Dimensions)? {
            let srcDims = pixelDimensions(of: source)
            let target = SnapshotCaptureLogic.computeTargetDimensions(
                sourceWidth: srcDims.width,
                sourceHeight: srcDims.height,
                resolution: resolution,
                customDimensions: customDimensions
            )
            guard let cgImage = renderFramedCGImage(
                source: source,
                target: target,
                framingMode: framingMode,
                filter: filter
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
            let compression = SnapshotCaptureLogic.jpegCompressionFactor(quality: jpegQuality)
            let options: [CFString: Any] = format.supportsJpegQuality
                ? [kCGImageDestinationLossyCompressionQuality: compression]
                : [:]
            CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                return nil
            }
            return (outData as Data, target)
        }
    }

    // MARK: - macOS Snapshot Studio Sheet (Unified Parity with iOS)

    @MainActor
    struct SnapshotPreviewSheetView: View {
        @Environment(\.dismiss) private var dismiss
        @Environment(\.locale) private var locale
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.linkpointReduceTransparency) private var reduceTransparency
        @Environment(SessionLifecycleStore.self) private var lifecycleStore
        @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
        @Environment(CameraDirectorStore.self) private var cameraDirectorStore

        @Binding var capturedImage: NSImage?
        @Binding var hideHudBeforeCapture: Bool
        @Binding var hideInterfaceBeforeCapture: Bool
        let onRetake: (_ hideHud: Bool, _ hideInterface: Bool) async -> NSImage?
        var onCaptureWithOptions: (
            (SnapshotPreviewPolicy.CaptureVisibilityOptions, SnapshotPreviewPolicy.Dimensions) async -> NSImage?
        )?
        var onTextInputFocusChanged: (Bool) -> Void = { _ in }
        var onExtractMicroVideo: ((Int64) async -> URL?)?

        @State private var state: SnapshotPreviewState
        @State private var filteredPreviewImage: NSImage?
        @State private var customWidthText: String
        @State private var customHeightText: String
        @State private var pendingJ2kBytes: Data?
        @State private var quoteTask: Task<Void, Never>?
        @State private var shareTask: Task<Void, Never>?
        @State private var filterPreviewTask: Task<Void, Never>?
        @State private var fileSizeEstimateTask: Task<Void, Never>?
        @State private var autoRefreshTask: Task<Void, Never>?
        @State private var quickLookExpanded = false
        @State private var freezeFrameBeforeSnapshot: Bool?
        @State private var userModifiedFreezeFrame = false
        @FocusState private var focusedField: FocusField?

        private enum FocusField: Hashable {
            case name
            case description
            case customWidth
            case customHeight
            case postcardRecipient
            case postcardSubject
            case postcardMessage
        }

        init(
            capturedImage: Binding<NSImage?>,
            hideHudBeforeCapture: Binding<Bool>,
            hideInterfaceBeforeCapture: Binding<Bool> = .constant(false),
            isConnected: Bool,
            uploadCapabilityURL: String?,
            webProfileCapabilityURL: String? = nil,
            profileFeedCapabilityURL: String? = nil,
            sendPostcardCapabilityURL: String? = nil,
            locationMetadata: SnapshotPreviewPolicy.ProfileFeedLocation? = nil,
            onRetake: @escaping (_ hideHud: Bool, _ hideInterface: Bool) async -> NSImage?,
            onCaptureWithOptions: (
                (SnapshotPreviewPolicy.CaptureVisibilityOptions, SnapshotPreviewPolicy.Dimensions) async -> NSImage?
            )? = nil,
            onTextInputFocusChanged: @escaping (Bool) -> Void = { _ in },
            onExtractMicroVideo: ((Int64) async -> URL?)? = nil
        ) {
            self._capturedImage = capturedImage
            self._hideHudBeforeCapture = hideHudBeforeCapture
            self._hideInterfaceBeforeCapture = hideInterfaceBeforeCapture
            self.onRetake = onRetake
            self.onCaptureWithOptions = onCaptureWithOptions
            self.onTextInputFocusChanged = onTextInputFocusChanged
            self.onExtractMicroVideo = onExtractMicroVideo

            let initialDims: SnapshotPreviewPolicy.Dimensions
            if let image = capturedImage.wrappedValue {
                initialDims = SnapshotImageRenderer.pixelDimensions(of: image)
            } else {
                initialDims = SnapshotPreviewPolicy.Dimensions(width: 1920, height: 1080)
            }
            let initialState = SnapshotPreviewState(
                sourceDimensions: initialDims,
                isConnected: isConnected,
                uploadCapabilityURL: uploadCapabilityURL,
                webProfileCapabilityURL: webProfileCapabilityURL,
                profileFeedCapabilityURL: profileFeedCapabilityURL,
                sendPostcardCapabilityURL: sendPostcardCapabilityURL,
                locationMetadata: locationMetadata,
                hideHudBeforeCapture: hideHudBeforeCapture.wrappedValue,
                hideInterfaceBeforeCapture: hideInterfaceBeforeCapture.wrappedValue
            )
            self._state = State(initialValue: initialState)
            self._customWidthText = State(initialValue: "\(initialState.customWidth)")
            self._customHeightText = State(initialValue: "\(initialState.customHeight)")
        }

        private var isSessionConnected: Bool {
            if case .connected = lifecycleStore.state { return true }
            return false
        }

        private var activeSenderName: String {
            if case .connected(let session) = lifecycleStore.state {
                return session.displayName
            }
            return ""
        }

        private var isPrimaryActionDisabled: Bool {
            guard capturedImage != nil, !state.isBusy else { return true }
            switch state.destination {
            case .localSave:
                return state.localSaveStatus == .saving
            case .photoAlbum:
                return !state.canUpload
            case .profileFeed:
                return !state.destinationAvailability(for: .profileFeed).isAvailable
            case .postcardEmail:
                return !state.canSubmitPostcard
            case .shareSheet:
                return false
            }
        }

        var body: some View {
            VStack(spacing: 0) {
                HStack {
                    Text(L10n.Shell.Ui.snapshotPreview.key)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h1)
                    Spacer()
                    Button {
                        Task { await handleRetakeTapped() }
                    } label: {
                        Label(SnapshotPreviewPolicy.refreshFrameLabel, systemImage: "arrow.clockwise")
                    }
                    .disabled(state.isBusy)
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                    .accessibilityIdentifier("snapshot_refresh_button")

                    Button(L10n.Common.close.key) {
                        handleCloseTapped()
                    }
                    .disabled(!state.canDismiss)
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                    .accessibilityIdentifier("snapshot_preview_close_button")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        macPreviewCard
                        macQuickLookSection
                        macResolutionSection
                        macFormatSection
                        macFilterSection
                        macMetadataSection
                        macCaptureOptionsSection
                        macDestinationSection
                        macStatusSection
                    }
                    .padding(20)
                }

                Divider()

                HStack(spacing: 12) {
                    Button(L10n.Shell.Ui.saveToDiskEllipsis.key) {
                        Task { await saveSnapshotToDisk() }
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                    .disabled(capturedImage == nil || state.localSaveStatus == .saving)
                    .accessibilityIdentifier("snapshot_save_disk_button")

                    Spacer()

                    Button {
                        handlePrimaryDestinationAction()
                    } label: {
                        HStack(spacing: 6) {
                            if state.isBusy {
                                ProgressView()
                                    .controlSize(.small)
                                    .accessibilityHidden(true)
                            }
                            Text(state.primaryButtonTitle)
                        }
                        .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isPrimaryActionDisabled)
                    .accessibilityIdentifier("snapshot_upload_primary_button")
                    .linkpointPoliteStatus(state.isBusy ? state.primaryButtonTitle : nil)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .frame(minWidth: 580, minHeight: 620)
            .interactiveDismissDisabled(!state.canDismiss)
            .accessibilityIdentifier("snapshot_preview_sheet")
            .onAppear {
                freezeFrameBeforeSnapshot = cameraDirectorStore.freezeFrameEnabled
                cameraDirectorStore.setFreezeFrameEnabled(state.freezeFrame)
                scheduleFilteredPreviewUpdate()
                scheduleFileSizeEstimation()
                syncAutoRefreshTask()
            }
            .onChange(of: cameraDirectorStore.freezeFrameEnabled) { _, nextFrozen in
                if state.freezeFrame != nextFrozen {
                    state.setFreezeFrame(nextFrozen)
                    syncAutoRefreshTask()
                }
            }
            .onChange(of: focusedField) { _, next in
                onTextInputFocusChanged(next != nil)
            }
            .onChange(of: lifecycleStore.state) { _, nextState in
                if case .connected = nextState {
                    syncCapabilitiesFromStore(isConnected: true)
                } else {
                    cancelAllBackgroundTasks()
                    pendingJ2kBytes = nil
                    state.resetForDisconnect()
                }
            }
            .onChange(of: commerceInventoryStore.capabilities) { _, _ in
                syncCapabilitiesFromStore(isConnected: isSessionConnected)
                if !state.canUpload {
                    cancelQuoteTask()
                    pendingJ2kBytes = nil
                }
            }
            .onDisappear {
                if !userModifiedFreezeFrame, let prior = freezeFrameBeforeSnapshot {
                    cameraDirectorStore.setFreezeFrameEnabled(prior)
                }
                cancelAllBackgroundTasks()
                pendingJ2kBytes = nil
                onTextInputFocusChanged(false)
            }
        }

        private var macPreviewCard: some View {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            theme.scrimSurfaceColor(
                                theme.scheme.scrim,
                                opacity: 0.85,
                                reduceTransparency: reduceTransparency
                            )
                        )
                        .overlay {
                            if let image = filteredPreviewImage ?? capturedImage {
                                Image(nsImage: image)
                                    .resizable()
                                    .aspectRatio(
                                        contentMode: state.framingMode == .crop ? .fill : .fit
                                    )
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                Text(L10n.Shell.Ui.noViewportFrameCaptured.key)
                                    .linkpointFont(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .clipped()

                    HStack(spacing: 4) {
                        ForEach(SnapshotPreviewPolicy.FramingMode.allCases, id: \.self) { mode in
                            Button {
                                if state.selectFramingMode(mode) {
                                    invalidateCachedPayload()
                                }
                                scheduleFileSizeEstimation()
                            } label: {
                                Text(mode.label)
                                    .linkpointFont(.caption)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                                    .background(
                                        state.framingMode == mode
                                            ? Color.accentColor
                                            : theme.scrimSurfaceColor(
                                                theme.scheme.scrim,
                                                opacity: 0.65,
                                                reduceTransparency: reduceTransparency
                                            ),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(theme.scheme.onPrimary.color)
                            }
                            .buttonStyle(.plain)
                            .disabled(state.isBusy)
                            .accessibilityIdentifier("snapshot_framing_\(mode.rawValue)")
                        }
                    }
                    .padding(8)
                }
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(maxHeight: 300)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityIdentifier("snapshot_preview_frame")

                HStack {
                    Text(AppLocalization.string("snapshot.output_dimensions", locale: locale, placeholders: ["width": "\(state.targetDimensions.width)", "height": "\(state.targetDimensions.height)"]))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    let estimatedSizePrefix = SnapshotPreviewPolicy.estimatedSizePrefix
                    Text("\(estimatedSizePrefix): \(state.estimatedFileSizeText)")
                        .linkpointFont(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("snapshot_estimated_size_label")
                    Spacer()
                    Text(AppLocalization.string("snapshot.sl_j2k_dimensions", locale: locale, placeholders: ["width": "\(state.uploadDimensions.width)", "height": "\(state.uploadDimensions.height)"]))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }

        private var macQuickLookSection: some View {
            DisclosureGroup(L10n.Shell.Docked.snapshotQuickLookTitle.key, isExpanded: $quickLookExpanded) {
                VStack(alignment: .leading, spacing: 8) {
                    DepthOfFieldControlsContent(
                        identifiers: DepthOfFieldControlIdentifiers(
                            toggle: "snapshot_dof_toggle",
                            focusModePrefix: "snapshot_dof_mode_",
                            focusLockButton: "snapshot_dof_focus_lock_button",
                            liveFocusReadout: "snapshot_dof_live_focus_readout",
                            focusSlider: "snapshot_dof_focus_slider",
                            fStopSlider: "snapshot_dof_fstop_slider"
                        ),
                        showThermalNotice: false
                    )
                    StudioLightControlsContent(
                        identifiers: StudioLightControlIdentifiers(
                            toggle: "snapshot_studio_light_toggle"
                        ),
                        studioLightToggleTitle: L10n.Shell.Docked.photoToolsStudioLightLocal,
                        showStudioLightDetails: false
                    )
                }
                .padding(.top, 8)
            }
            .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
            .accessibilityIdentifier("snapshot_quick_look_toggle")
        }

        private var macResolutionSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader("Resolution")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SnapshotPreviewPolicy.Resolution.allCases, id: \.self) { preset in
                            AccessibleFilterChip(
                                label: preset.label,
                                isSelected: state.resolution == preset
                            ) {
                                if state.selectResolution(preset) {
                                    invalidateCachedPayload()
                                }
                                scheduleFileSizeEstimation()
                            }
                            .disabled(state.isBusy)
                            .accessibilityIdentifier("snapshot_resolution_\(preset.rawValue)")
                        }
                    }
                }

                if state.resolution == .custom {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            AccessibleLabeledField(
                                SnapshotPreviewPolicy.customWidthLabel,
                                accessibilityIdentifier: "snapshot_custom_width_field"
                            ) {
                                TextField(
                                    SnapshotPreviewPolicy.customWidthLabel,
                                    text: $customWidthText
                                )
                                .textFieldStyle(.roundedBorder)
                                .focusEffectDisabled()
                                .focused($focusedField, equals: .customWidth)
                                .linkpointFocusRing(isFocused: focusedField == .customWidth)
                                .disabled(state.isBusy)
                                .onChange(of: customWidthText) { _, next in
                                    applyCustomWidthInput(next)
                                }
                            }

                            AccessibleLabeledField(
                                SnapshotPreviewPolicy.customHeightLabel,
                                accessibilityIdentifier: "snapshot_custom_height_field"
                            ) {
                                TextField(
                                    SnapshotPreviewPolicy.customHeightLabel,
                                    text: $customHeightText
                                )
                                .textFieldStyle(.roundedBorder)
                                .focusEffectDisabled()
                                .focused($focusedField, equals: .customHeight)
                                .linkpointFocusRing(isFocused: focusedField == .customHeight)
                                .disabled(state.isBusy)
                                .onChange(of: customHeightText) { _, next in
                                    applyCustomHeightInput(next)
                                }
                            }
                        }

                        AccessibleSwitchRow(
                            title: SnapshotPreviewPolicy.constrainProportionsLabel,
                            isOn: Binding(
                                get: { state.constrainProportions },
                                set: { next in
                                    if state.setConstrainProportions(next) {
                                        invalidateCachedPayload()
                                    }
                                }
                            ),
                            accessibilityIdentifier: "snapshot_constrain_proportions_toggle"
                        )
                        .disabled(state.isBusy)
                        .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                    }
                    .padding(12)
                    .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }

        private var macFormatSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader("Local Format")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SnapshotPreviewPolicy.LocalFormat.allCases, id: \.self) { fmt in
                            AccessibleFilterChip(
                                label: fmt.label,
                                isSelected: state.localFormat == fmt
                            ) {
                                if state.selectLocalFormat(fmt) {
                                    invalidateCachedPayload()
                                }
                                scheduleFileSizeEstimation()
                            }
                            .disabled(state.isBusy)
                            .accessibilityIdentifier("snapshot_format_\(fmt.rawValue)")
                        }
                    }
                }

                if state.localFormat.supportsJpegQuality {
                    AccessibleLabeledSlider(
                        label: SnapshotPreviewPolicy.jpegQualityLabel,
                        value: Binding(
                            get: { Double(state.jpegQuality) },
                            set: { next in
                                if state.updateJpegQuality(Int(next.rounded())) {
                                    scheduleFileSizeEstimation()
                                }
                            }
                        ),
                        range: Double(SnapshotPreviewPolicy.minJpegQuality) ... Double(SnapshotPreviewPolicy.maxJpegQuality),
                        unit: .percent,
                        enabled: !state.isBusy,
                        accessibilityIdentifier: "snapshot_jpeg_quality_slider"
                    )
                    .padding(12)
                    .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }

        private var macFilterSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader(SnapshotPreviewPolicy.filterSectionTitle)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SnapshotPreviewPolicy.ImageFilter.allCases, id: \.self) { preset in
                            AccessibleFilterChip(
                                label: preset.label,
                                isSelected: state.filter == preset
                            ) {
                                if state.selectFilter(preset) {
                                    invalidateCachedPayload()
                                }
                                scheduleFilteredPreviewUpdate()
                                scheduleFileSizeEstimation()
                            }
                            .disabled(state.isBusy)
                            .accessibilityIdentifier("snapshot_filter_\(preset.rawValue)")
                        }
                    }
                }
            }
        }

        private var macMetadataSection: some View {
            VStack(alignment: .leading, spacing: 10) {
                AccessibleSectionHeader("Details")
                AccessibleLabeledField(
                    L10n.Shell.Ui.snapshotName.key,
                    accessibilityIdentifier: "snapshot_name_field"
                ) {
                    TextField(
                        L10n.Shell.Ui.snapshotName.key,
                        text: Binding(
                            get: { state.name },
                            set: { next in
                                if state.updateName(next) {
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
                }

                AccessibleLabeledField(
                    L10n.Parcel.description.key,
                    accessibilityIdentifier: "snapshot_description_field"
                ) {
                    TextField(
                        L10n.Parcel.description.key,
                        text: Binding(
                            get: { state.description },
                            set: { next in
                                if state.updateDescription(next) {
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
                }
            }
        }

        private var macCaptureOptionsSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader(SnapshotPreviewPolicy.captureOptionsSectionTitle)
                VStack(spacing: 4) {
                    AccessibleSwitchRow(
                        title: SnapshotPreviewPolicy.hideHudsLabel,
                        isOn: Binding(
                            get: { state.hideHudBeforeCapture },
                            set: { next in
                                state.setHideHudBeforeCapture(next)
                                hideHudBeforeCapture = next
                                if state.autoRefresh {
                                    Task { await handleRetakeTapped() }
                                }
                            }
                        ),
                        accessibilityIdentifier: "snapshot_hide_hud_toggle"
                    )
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)

                    AccessibleSwitchRow(
                        title: SnapshotPreviewPolicy.hideInterfaceLabel,
                        isOn: Binding(
                            get: { state.hideInterfaceBeforeCapture },
                            set: { next in
                                state.setHideInterfaceBeforeCapture(next)
                                hideInterfaceBeforeCapture = next
                                if state.autoRefresh {
                                    Task { await handleRetakeTapped() }
                                }
                            }
                        ),
                        accessibilityIdentifier: "snapshot_hide_interface_toggle"
                    )
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)

                    AccessibleSwitchRow(
                        title: SnapshotPreviewPolicy.includeNameTagsLabel,
                        isOn: Binding(
                            get: { state.visibilityOptions.includeNameTags },
                            set: { next in
                                _ = state.setIncludeNameTags(next)
                                if state.autoRefresh {
                                    Task { await handleRetakeTapped() }
                                }
                            }
                        ),
                        accessibilityIdentifier: "snapshot_include_nametags_toggle"
                    )
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)

                    AccessibleSwitchRow(
                        title: SnapshotPreviewPolicy.freezeFrameLabel,
                        isOn: Binding(
                            get: { state.freezeFrame },
                            set: { next in
                                userModifiedFreezeFrame = true
                                state.setFreezeFrame(next)
                                cameraDirectorStore.setFreezeFrameEnabled(next)
                                syncAutoRefreshTask()
                            }
                        ),
                        accessibilityIdentifier: "snapshot_freeze_frame_toggle"
                    )
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)

                    AccessibleSwitchRow(
                        title: SnapshotPreviewPolicy.autoRefreshLabel,
                        isOn: Binding(
                            get: { state.autoRefresh },
                            set: { next in
                                state.setAutoRefresh(next)
                                syncAutoRefreshTask()
                            }
                        ),
                        accessibilityIdentifier: "snapshot_auto_refresh_toggle"
                    )
                    .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }

        private var macDestinationSection: some View {
            VStack(alignment: .leading, spacing: 10) {
                AccessibleSectionHeader(SnapshotPreviewPolicy.destinationSectionTitle)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SnapshotPreviewPolicy.Destination.allCases, id: \.self) { dest in
                            AccessibleFilterChip(
                                label: dest.label,
                                isSelected: state.destination == dest
                            ) {
                                state.selectDestination(dest)
                            }
                            .disabled(state.isBusy)
                            .accessibilityIdentifier("snapshot_destination_\(dest.rawValue)")
                        }
                    }
                }

                if state.destination == .photoAlbum {
                    HStack {
                        Label(
                            L10n.Shell.Ui.destination.formatted(in: locale, ["v1": "\(SnapshotPreviewPolicy.Destination.photoAlbum.label)"]),
                            systemImage: SnapshotPreviewPolicy.Destination.photoAlbum.systemImage
                        )
                        .linkpointFont(.subheadline)
                        Spacer()
                        Text(state.feeText)
                            .linkpointFont(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(state.hasActiveQuote ? Color.accentColor : .primary)
                            .accessibilityIdentifier("snapshot_fee_label")
                    }
                    .padding(12)
                    .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityIdentifier("snapshot_destination_fee_row")
                }

                if state.destination == .profileFeed, let location = state.locationMetadata, location.isValid {
                    VStack(alignment: .leading, spacing: 4) {
                        AccessibleSwitchRow(
                            title: L10n.Shell.Ui.includeLocation.localized(in: locale),
                            isOn: Binding(
                                get: { state.includeLocationInProfileFeed },
                                set: { next in
                                    _ = state.setIncludeLocationInProfileFeed(next)
                                }
                            ),
                            accessibilityIdentifier: "snapshot_profile_feed_location_toggle"
                        )
                        .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                        .disabled(state.isBusy)

                        if state.includeLocationInProfileFeed {
                            Text(location.displayText)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("snapshot_profile_feed_location_text")
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if state.destination == .postcardEmail {
                    VStack(alignment: .leading, spacing: 10) {
                        AccessibleLabeledField(
                            SnapshotPreviewPolicy.postcardRecipientLabel,
                            accessibilityIdentifier: "snapshot_postcard_recipient_field"
                        ) {
                            TextField(
                                SnapshotPreviewPolicy.postcardRecipientLabel,
                                text: Binding(
                                    get: { state.postcardRecipientEmail },
                                    set: { state.updatePostcardRecipientEmail($0) }
                                )
                            )
                            .textFieldStyle(.roundedBorder)
                            .focusEffectDisabled()
                            .focused($focusedField, equals: .postcardRecipient)
                            .linkpointFocusRing(isFocused: focusedField == .postcardRecipient)
                            .disabled(state.isBusy)
                        }

                        AccessibleLabeledField(
                            SnapshotPreviewPolicy.postcardSubjectLabel,
                            accessibilityIdentifier: "snapshot_postcard_subject_field"
                        ) {
                            TextField(
                                SnapshotPreviewPolicy.postcardSubjectLabel,
                                text: Binding(
                                    get: { state.postcardSubject },
                                    set: { state.updatePostcardSubject($0) }
                                )
                            )
                            .textFieldStyle(.roundedBorder)
                            .focusEffectDisabled()
                            .focused($focusedField, equals: .postcardSubject)
                            .linkpointFocusRing(isFocused: focusedField == .postcardSubject)
                            .disabled(state.isBusy)
                        }

                        AccessibleLabeledField(
                            SnapshotPreviewPolicy.postcardMessageLabel,
                            accessibilityIdentifier: "snapshot_postcard_message_field"
                        ) {
                            TextField(
                                SnapshotPreviewPolicy.postcardMessageLabel,
                                text: Binding(
                                    get: { state.postcardMessage },
                                    set: { state.updatePostcardMessage($0) }
                                ),
                                axis: .vertical
                            )
                            .lineLimit(2 ... 4)
                            .textFieldStyle(.roundedBorder)
                            .focusEffectDisabled()
                            .focused($focusedField, equals: .postcardMessage)
                            .linkpointFocusRing(isFocused: focusedField == .postcardMessage)
                            .disabled(state.isBusy)
                        }
                    }
                    .padding(12)
                    .background(theme.scheme.surfaceContainerHigh.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if let notice = state.inlineNotice {
                    VStack(alignment: .leading, spacing: 8) {
                        AccessibleStatusBanner(notice, role: .warning, font: .callout)
                            .accessibilityIdentifier("snapshot_unavailable_notice")

                        if state.destination == .profileFeed || state.destination == .postcardEmail {
                            HStack(spacing: 8) {
                                Button(SnapshotPreviewPolicy.fallbackLocalSaveLabel) {
                                    state.selectDestination(.localSave)
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                                .accessibilityIdentifier("snapshot_fallback_local_button")

                                Button(SnapshotPreviewPolicy.fallbackShareSheetLabel) {
                                    state.selectDestination(.shareSheet)
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: SnapshotPreviewPolicy.minimumTouchTarget)
                                .accessibilityIdentifier("snapshot_fallback_share_button")
                            }
                        }
                    }
                }
            }
        }

        @ViewBuilder
        private var macStatusSection: some View {
            switch state.localSaveStatus {
            case .idle:
                EmptyView()
            case .saving:
                AccessibleLoadingRow(SnapshotPreviewPolicy.calculatingSizeText, font: .callout)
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

            switch state.shareSubmissionStatus {
            case .idle:
                EmptyView()
            case .submitting(let message):
                AccessibleLoadingRow(message, font: .callout)
                    .accessibilityIdentifier("snapshot_share_submitting_indicator")
            case .submitted(let message):
                AccessibleStatusBanner(message, role: .status, font: .callout)
                    .accessibilityIdentifier("snapshot_share_success_banner")
            case .failed(let message):
                ActionErrorBanner(
                    message: message,
                    onDismiss: { state.setShareSubmissionStatus(.idle) },
                    messageAccessibilityIdentifier: "snapshot_share_error_banner"
                )
            }
        }

        // MARK: - macOS Actions

        private func syncCapabilitiesFromStore(isConnected: Bool) {
            state.updateCapabilities(
                isConnected: isConnected,
                uploadCapabilityURL: commerceInventoryStore.uploadCapabilityUrl,
                profileFeedCapabilityURL: commerceInventoryStore.profileFeedCapabilityUrl,
                sendPostcardCapabilityURL: commerceInventoryStore.sendPostcardCapabilityUrl,
                webProfileCapabilityURL: commerceInventoryStore.webProfileUploadCapabilityUrl
            )
        }

        private func applyCustomWidthInput(_ text: String) {
            guard let parsed = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
            let changed = state.updateCustomWidth(parsed)
            if changed {
                invalidateCachedPayload()
                scheduleFileSizeEstimation()
            }
            let syncedHeight = "\(state.customHeight)"
            if customHeightText != syncedHeight {
                customHeightText = syncedHeight
            }
        }

        private func applyCustomHeightInput(_ text: String) {
            guard let parsed = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
            let changed = state.updateCustomHeight(parsed)
            if changed {
                invalidateCachedPayload()
                scheduleFileSizeEstimation()
            }
            let syncedWidth = "\(state.customWidth)"
            if customWidthText != syncedWidth {
                customWidthText = syncedWidth
            }
        }

        private func handleCloseTapped() {
            guard state.canDismiss else { return }
            cancelAllBackgroundTasks()
            pendingJ2kBytes = nil
            state.invalidatePendingQuote()
            focusedField = nil
            onTextInputFocusChanged(false)
            dismiss()
        }

        private func captureFreshImage() async -> NSImage? {
            if let onCaptureWithOptions {
                return await onCaptureWithOptions(state.visibilityOptions, state.targetDimensions)
            }
            return await onRetake(state.hideHudBeforeCapture, state.hideInterfaceBeforeCapture)
        }

        private func handleRetakeTapped() async {
            guard !state.isBusy else { return }
            cancelQuoteTask()
            pendingJ2kBytes = nil
            state.invalidatePendingQuote()
            focusedField = nil
            onTextInputFocusChanged(false)
            let nextImage = await captureFreshImage()
            if let nextImage {
                capturedImage = nextImage
                state.applyRetake(
                    newSourceDimensions: SnapshotImageRenderer.pixelDimensions(of: nextImage)
                )
                scheduleFilteredPreviewUpdate()
                scheduleFileSizeEstimation()
            }
        }

        private func handlePrimaryDestinationAction() {
            focusedField = nil
            switch state.destination {
            case .localSave:
                Task { await saveSnapshotToDisk() }
            case .photoAlbum:
                if state.hasActiveQuote {
                    Task { await runConfirmUploadStep() }
                } else {
                    runEncodeAndQuoteStep()
                }
            case .profileFeed:
                runProfileFeedUpload()
            case .postcardEmail:
                runSendPostcard()
            case .shareSheet:
                Task { await presentMacShareSheet() }
            }
        }

        private func saveSnapshotToDisk() async {
            guard let source = capturedImage else { return }
            state.setLocalSaveStatus(.saving)

            let resolution = state.resolution
            let customDims = state.customDimensions
            let framingMode = state.framingMode
            let format = state.localFormat
            let jpegQuality = state.jpegQuality
            let filter = state.filter
            let fallbackStamp = SnapshotCaptureLogic.defaultSnapshotName()
            let prefix = SnapshotCaptureLogic.sanitizeFileNamePrefix(
                state.name,
                fallback: SnapshotCaptureLogic.sanitizeFileNamePrefix(fallbackStamp, fallback: "Linkpoint_Snapshot")
            )

            let encoded = await Task.detached(priority: .userInitiated) {
                SnapshotImageRenderer.encodeLocalImageData(
                    source: source,
                    resolution: resolution,
                    customDimensions: customDims,
                    framingMode: framingMode,
                    format: format,
                    jpegQuality: jpegQuality,
                    filter: filter
                )
            }.value

            guard let encoded else {
                state.setLocalSaveStatus(
                    .failed(L10n.Shell.Typed.Status.snapshotEncodeFailed.localized(in: locale))
                )
                return
            }

            var outputData = encoded.data
            if format.isMotionFormat,
               let microVideoURL = await onExtractMicroVideo?(MotionExportLogic.microVideoDefaultDurationMs) {
                switch format {
                case .animatedLoop:
                    if let animatedData = await MotionSnapshotExporter.exportBoundedAnimatedLoop(fromMp4URL: microVideoURL) {
                        outputData = animatedData
                    }
                case .motionPhoto:
                    if let mp4Bytes = try? Data(contentsOf: microVideoURL),
                       let packaged = MotionExportLogic.packageMotionPhotoJpeg(
                           jpegBytes: encoded.data,
                           mp4Bytes: mp4Bytes
                       ) {
                        outputData = packaged
                    }
                case .livePhoto, .jpeg, .png:
                    break
                }
            }

            let panel = NSSavePanel()
            let allowedType: UTType
            switch format {
            case .png: allowedType = .png
            case .animatedLoop: allowedType = .webP
            case .jpeg, .livePhoto, .motionPhoto: allowedType = .jpeg
            }
            panel.allowedContentTypes = [allowedType]
            panel.nameFieldStringValue = "\(prefix).\(format.fileExtension)"
            let response = await panel.begin()
            guard response == .OK, let url = panel.url else {
                state.setLocalSaveStatus(.idle)
                return
            }
            do {
                try await SnapshotTemporaryFileIO.writeAtomically(data: outputData, to: url)
                state.setLocalSaveStatus(
                    .saved(
                        L10n.Shell.Typed.Status.snapshotSavedDimensions.formatted(
                            in: locale,
                            ["width": "\(encoded.dimensions.width)", "height": "\(encoded.dimensions.height)"]
                        )
                    )
                )
            } catch {
                state.setLocalSaveStatus(
                    .failed(
                        L10n.Shell.Typed.Status.snapshotSaveFailed.formatted(
                            in: locale,
                            ["error": error.localizedDescription]
                        )
                    )
                )
            }
        }

        private func presentMacShareSheet() async {
            guard let source = capturedImage else { return }
            state.setLocalSaveStatus(.saving)

            let resolution = state.resolution
            let customDims = state.customDimensions
            let framingMode = state.framingMode
            let format = state.localFormat
            let jpegQuality = state.jpegQuality
            let filter = state.filter
            let fallbackStamp = SnapshotCaptureLogic.defaultSnapshotName()
            let prefix = SnapshotCaptureLogic.sanitizeFileNamePrefix(
                state.name,
                fallback: SnapshotCaptureLogic.sanitizeFileNamePrefix(fallbackStamp, fallback: "Linkpoint_Snapshot")
            )

            let encoded = await Task.detached(priority: .userInitiated) {
                SnapshotImageRenderer.encodeLocalImageData(
                    source: source,
                    resolution: resolution,
                    customDimensions: customDims,
                    framingMode: framingMode,
                    format: format,
                    jpegQuality: jpegQuality,
                    filter: filter
                )
            }.value

            guard let encoded else {
                state.setLocalSaveStatus(.failed("Unable to render snapshot image."))
                return
            }

            do {
                let url = try await SnapshotTemporaryFileIO.writeTemporaryShareFile(
                    data: encoded.data,
                    fileNamePrefix: prefix,
                    fileExtension: format.fileExtension
                )
                if let contentView = NSApp.keyWindow?.contentView {
                    let picker = NSSharingServicePicker(items: [url])
                    let anchorRect = NSRect(
                        x: contentView.bounds.midX,
                        y: contentView.bounds.minY + 48,
                        width: 1,
                        height: 1
                    )
                    picker.show(relativeTo: anchorRect, of: contentView, preferredEdge: .minY)
                }
                state.setLocalSaveStatus(.idle)
            } catch {
                state.setLocalSaveStatus(.failed(error.localizedDescription))
            }
        }

        private func runEncodeAndQuoteStep() {
            guard let image = capturedImage, let generation = state.beginQuote() else { return }
            cancelQuoteTask()
            pendingJ2kBytes = nil

            let resolution = state.resolution
            let customDims = state.customDimensions
            let framingMode = state.framingMode
            let filter = state.filter
            let quoteRequest = state.makeQuoteRequest()

            quoteTask = Task {
                do {
                    let encoded = try await Task.detached(priority: .userInitiated) {
                        try SnapshotImageRenderer.encodeJ2kCodestream(
                            source: image,
                            resolution: resolution,
                            customDimensions: customDims,
                            framingMode: framingMode,
                            filter: filter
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
                    // Cancelled cleanly.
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

        private func runProfileFeedUpload() {
            guard let image = capturedImage else { return }
            shareTask?.cancel()
            state.setShareSubmissionStatus(.submitting("Posting to Profile Feed…"))

            let resolution = state.resolution
            let customDims = state.customDimensions
            let framingMode = state.framingMode
            let format = state.localFormat
            let jpegQuality = state.jpegQuality
            let filter = state.filter
            let caption = state.name
            let description = state.description
            let includeLocation = state.includeLocationInProfileFeed
            let locationMetadata = state.locationMetadata
            let useMultipartWebProfile = includeLocation
                || (commerceInventoryStore.webProfileUploadCapabilityUrl != nil
                    && commerceInventoryStore.profileFeedCapabilityUrl == nil)

            shareTask = Task {
                do {
                    let encoded = await Task.detached(priority: .userInitiated) {
                        SnapshotImageRenderer.encodeLocalImageData(
                            source: image,
                            resolution: resolution,
                            customDimensions: customDims,
                            framingMode: framingMode,
                            format: format,
                            jpegQuality: jpegQuality,
                            filter: filter
                        )
                    }.value
                    try Task.checkCancellation()
                    guard let encoded else {
                        state.setShareSubmissionStatus(.failed("Unable to render snapshot image."))
                        return
                    }
                    if useMultipartWebProfile {
                        let response = try await commerceInventoryStore.postSnapshotToProfileFeed(
                            imageData: encoded.data,
                            format: format,
                            caption: caption,
                            includeLocation: includeLocation,
                            location: locationMetadata
                        )
                        try Task.checkCancellation()
                        state.setShareSubmissionStatus(.submitted(response.message))
                    } else {
                        let result = try await commerceInventoryStore.uploadSnapshotToProfileFeed(
                            caption: caption,
                            description: description,
                            imageFormat: format,
                            imageData: encoded.data
                        )
                        try Task.checkCancellation()
                        state.setShareSubmissionStatus(.submitted(result.statusMessage))
                    }
                } catch is CancellationError {
                    // Cancelled cleanly.
                } catch {
                    state.setShareSubmissionStatus(.failed(error.localizedDescription))
                }
            }
        }

        private func runSendPostcard() {
            guard let image = capturedImage else { return }
            shareTask?.cancel()
            state.setShareSubmissionStatus(.submitting("Sending Postcard…"))

            let resolution = state.resolution
            let customDims = state.customDimensions
            let framingMode = state.framingMode
            let jpegQuality = state.jpegQuality
            let filter = state.filter
            let recipient = state.postcardRecipientEmail
            let subject = state.postcardSubject
            let message = state.postcardMessage
            let sender = activeSenderName

            shareTask = Task {
                do {
                    let encoded = await Task.detached(priority: .userInitiated) {
                        SnapshotImageRenderer.encodeLocalImageData(
                            source: image,
                            resolution: resolution,
                            customDimensions: customDims,
                            framingMode: framingMode,
                            format: .jpeg,
                            jpegQuality: jpegQuality,
                            filter: filter
                        )
                    }.value
                    try Task.checkCancellation()
                    guard let encoded else {
                        state.setShareSubmissionStatus(.failed("Unable to render snapshot JPEG."))
                        return
                    }
                    let result = try await commerceInventoryStore.sendSnapshotPostcard(
                        to: recipient,
                        subject: subject,
                        message: message,
                        senderName: sender,
                        jpegData: encoded.data
                    )
                    try Task.checkCancellation()
                    state.setShareSubmissionStatus(.submitted(result.statusMessage))
                } catch is CancellationError {
                    // Cancelled cleanly.
                } catch {
                    state.setShareSubmissionStatus(.failed(error.localizedDescription))
                }
            }
        }

        private func scheduleFilteredPreviewUpdate() {
            filterPreviewTask?.cancel()
            guard let source = capturedImage else {
                filteredPreviewImage = nil
                return
            }
            let filter = state.filter
            if filter == .none {
                filteredPreviewImage = source
                return
            }
            filterPreviewTask = Task {
                let rendered = await Task.detached(priority: .userInitiated) {
                    SnapshotImageRenderer.renderFilteredPreview(source: source, filter: filter)
                }.value
                guard !Task.isCancelled else { return }
                filteredPreviewImage = rendered
            }
        }

        private func scheduleFileSizeEstimation() {
            fileSizeEstimateTask?.cancel()
            guard let source = capturedImage else {
                state.setEstimatedFileSizeBytes(nil)
                return
            }
            let resolution = state.resolution
            let customDims = state.customDimensions
            let framingMode = state.framingMode
            let format = state.localFormat
            let jpegQuality = state.jpegQuality
            let filter = state.filter

            fileSizeEstimateTask = Task {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                let byteCount = await Task.detached(priority: .utility) {
                    SnapshotImageRenderer.encodeLocalImageData(
                        source: source,
                        resolution: resolution,
                        customDimensions: customDims,
                        framingMode: framingMode,
                        format: format,
                        jpegQuality: jpegQuality,
                        filter: filter
                    )?.data.count
                }.value
                guard !Task.isCancelled else { return }
                state.setEstimatedFileSizeBytes(byteCount)
            }
        }

        private func syncAutoRefreshTask() {
            autoRefreshTask?.cancel()
            autoRefreshTask = nil
            guard state.autoRefresh || !state.freezeFrame else { return }
            autoRefreshTask = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(1200))
                    guard !Task.isCancelled else { break }
                    guard !state.isBusy, focusedField == nil else { continue }
                    let nextImage = await captureFreshImage()
                    guard !Task.isCancelled, let nextImage else { continue }
                    capturedImage = nextImage
                    state.applyRetake(
                        newSourceDimensions: SnapshotImageRenderer.pixelDimensions(of: nextImage)
                    )
                    scheduleFilteredPreviewUpdate()
                    scheduleFileSizeEstimation()
                }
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

        private func cancelAllBackgroundTasks() {
            cancelQuoteTask()
            shareTask?.cancel()
            shareTask = nil
            filterPreviewTask?.cancel()
            filterPreviewTask = nil
            fileSizeEstimateTask?.cancel()
            fileSizeEstimateTask = nil
            autoRefreshTask?.cancel()
            autoRefreshTask = nil
        }
    }
#endif

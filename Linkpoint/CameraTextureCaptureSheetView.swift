// Linkpoint for iOS — Native AVFoundation square-crop camera texture capture sheet.
//
// Provides:
// - On-demand camera permission request (only when opened via Capture Photo) with
//   clear denied-permission guidance and Settings deep link.
// - Live `AVCaptureSession` viewfinder with a 1:1 square crop guide.
// - Toggleable 2x2 tile-edge preview to inspect seamless tiling before accepting.
// - Power-of-two square PNG output (`256`, `512`, or `1024`) routed into Upload Studio
//   or `LocalTextureRegistry`.

#if canImport(AVFoundation)
    import AVFoundation
#endif
import CoreGraphics
import ImageIO
import SwiftUI
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// SwiftUI sheet for capturing square power-of-two textures with live 2x2 tile preview.
struct CameraTextureCaptureSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let onCapture: (_ pngData: Data, _ fileName: String) -> Void

    @State private var permissionState: CameraPermissionState = .checking
    @State private var targetDimension: Int = 512
    @State private var showTilePreview: Bool = false
    @State private var capturedImage: CGImage?
    @State private var capturedPngData: Data?
    @State private var captureError: String?
    #if os(iOS)
        @StateObject private var controller = CameraCaptureSessionController()
    #endif

    private enum CameraPermissionState {
        case checking
        case authorized
        case denied
        case unavailable
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                previewCard
                controlsSection
                if let captureError {
                    // Session 2075: ThemedInline adoption,
                    // camera capture error (only incumbent
                    // banner in this file). Error stays
                    // assertive via the adoption plan, font
                    // .callout passes through (s2071 host
                    // font/colourblind parity), no bottom
                    // action (action buttons stay separate
                    // siblings below), identifier preserved.
                    let plan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: captureError,
                        tone: plan.tone,
                        announcementOverride:
                            plan.announcementOverride,
                        font: .callout
                    )
                    .accessibilityIdentifier(
                        "camera_capture_error")
                }
                actionButtons
            }
            .padding(16)
        }
        .linkpointSheetChrome(
            title: L10n.Shell.LocalCapture.cameraTitle,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction,
            onDismiss: {
                #if os(iOS)
                    controller.stop()
                #endif
                dismiss()
            }
        )
        .accessibilityIdentifier("camera_texture_capture_sheet")
        .task {
            await requestCameraAccessIfNeeded()
        }
        .onDisappear {
            #if os(iOS)
                controller.stop()
            #endif
        }
    }

    @ViewBuilder
    private var previewCard: some View {
        switch permissionState {
        case .checking:
            ProgressView()
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
        case .denied:
            VStack(spacing: 12) {
                Image(systemName: "camera.fill")
                    .linkpointFont(.title)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(L10n.Shell.LocalCapture.cameraPermissionDenied.key)
                    .linkpointFont(.body)
                    .multilineTextAlignment(.center)
                #if canImport(UIKit)
                    Button(L10n.Shell.LocalCapture.openSettings.key) {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityIdentifier("camera_capture_open_settings_btn")
                #endif
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(theme.scheme.surfaceContainer.color, in: RoundedRectangle(cornerRadius: 14))
        case .unavailable:
            VStack(spacing: 12) {
                Image(systemName: "camera.metering.unknown")
                    .linkpointFont(.title)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(L10n.Shell.LocalCapture.cameraUnavailable.key)
                    .linkpointFont(.body)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(theme.scheme.surfaceContainer.color, in: RoundedRectangle(cornerRadius: 14))
        case .authorized:
            if let capturedImage {
                capturedPreview(capturedImage)
            } else {
                liveViewfinder
            }
        }
    }

    @ViewBuilder
    private var liveViewfinder: some View {
        ZStack {
            #if os(iOS)
                CameraSessionPreviewRepresentable(session: controller.session)
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            #else
                RoundedRectangle(cornerRadius: 14)
                    .fill(theme.scheme.surfaceContainer.color)
                    .aspectRatio(1, contentMode: .fit)
            #endif
            squareCropOverlay
        }
        .accessibilityIdentifier("camera_capture_viewfinder")
    }

    private var squareCropOverlay: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(theme.scheme.onPrimary.color.opacity(0.85), lineWidth: 2)
                if showTilePreview {
                    Path { path in
                        path.move(to: CGPoint(x: side / 2, y: 0))
                        path.addLine(to: CGPoint(x: side / 2, y: side))
                        path.move(to: CGPoint(x: 0, y: side / 2))
                        path.addLine(to: CGPoint(x: side, y: side / 2))
                    }
                    .stroke(theme.scheme.onPrimary.color.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func capturedPreview(_ image: CGImage) -> some View {
        let swiftImage = Image(decorative: image, scale: 1.0)
        return Group {
            if showTilePreview {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        swiftImage.resizable().scaledToFill()
                        swiftImage.resizable().scaledToFill()
                    }
                    HStack(spacing: 0) {
                        swiftImage.resizable().scaledToFill()
                        swiftImage.resizable().scaledToFill()
                    }
                }
            } else {
                swiftImage
                    .resizable()
                    .scaledToFit()
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(theme.scheme.outline.color.opacity(0.4), lineWidth: 1)
        )
        .accessibilityIdentifier("camera_capture_result_preview")
    }

    private var controlsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            AccessibleSwitchRow(
                title: L10n.Shell.LocalCapture.cameraTilePreview.localized(in: locale),
                isOn: $showTilePreview,
                accessibilityIdentifier: "camera_capture_tile_toggle"
            )
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Shell.LocalCapture.cameraSizeLabel.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach([256, 512, 1024], id: \.self) { dim in
                        AccessibleFilterChip(
                            label: "\(dim)×\(dim)",
                            isSelected: targetDimension == dim
                        ) {
                            targetDimension = dim
                        }
                        .accessibilityIdentifier("camera_capture_dim_\(dim)")
                    }
                }
            }
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 12) {
            if capturedPngData != nil {
                Button(L10n.Shell.LocalCapture.cameraRetakeBtn.key) {
                    capturedImage = nil
                    capturedPngData = nil
                    captureError = nil
                    #if os(iOS)
                        controller.startIfConfigured()
                    #endif
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityIdentifier("camera_capture_retake_btn")

                Button(L10n.Shell.LocalCapture.cameraUsePhotoBtn.key) {
                    guard let pngData = capturedPngData else { return }
                    let timestamp = Int(Date().timeIntervalSince1970)
                    onCapture(pngData, "camera_texture_\(timestamp).png")
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .accessibilityIdentifier("camera_capture_use_btn")
            } else {
                Button(L10n.Shell.LocalCapture.cameraCaptureBtn.key) {
                    capturePhoto()
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .disabled(permissionState != .authorized)
                .accessibilityIdentifier("camera_capture_shutter_btn")
            }
        }
    }

    private func requestCameraAccessIfNeeded() async {
        #if os(iOS)
            guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
                || AVCaptureDevice.default(for: .video) != nil else {
                permissionState = .unavailable
                return
            }
            let status = AVCaptureDevice.authorizationStatus(for: .video)
            switch status {
            case .authorized:
                permissionState = .authorized
                controller.configureAndStart()
            case .notDetermined:
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                permissionState = granted ? .authorized : .denied
                if granted {
                    controller.configureAndStart()
                }
            case .denied, .restricted:
                permissionState = .denied
            @unknown default:
                permissionState = .unavailable
            }
        #else
            permissionState = .unavailable
        #endif
    }

    private func capturePhoto() {
        #if os(iOS)
            let dim = CameraTextureCaptureLogic.nearestPowerOfTwoDimension(targetDimension)
            controller.capturePhoto { result in
                DispatchQueue.main.async {
                    switch result {
                    case let .success(rawData):
                        if let processed = Self.cropSquareAndEncodePng(data: rawData, targetDimension: dim) {
                            capturedImage = processed.cgImage
                            capturedPngData = processed.pngData
                            captureError = nil
                            controller.stop()
                        } else {
                            captureError = L10n.Shell.LocalCapture.localTextureDecodeError.localized(in: locale)
                        }
                    case let .failure(error):
                        captureError = error.localizedDescription
                    }
                }
            }
        #endif
    }

    /// Center-crop image bytes to a 1:1 square and resize to a power-of-two PNG.
    static func cropSquareAndEncodePng(
        data: Data,
        targetDimension: Int
    ) -> (cgImage: CGImage, pngData: Data)? {
        let clampedDim = CameraTextureCaptureLogic.nearestPowerOfTwoDimension(targetDimension)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let original = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let width = original.width
        let height = original.height
        let side = min(width, height)
        guard side > 0 else { return nil }
        let cropRect = CGRect(
            x: (width - side) / 2,
            y: (height - side) / 2,
            width: side,
            height: side
        )
        guard let cropped = original.cropping(to: cropRect) else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: clampedDim,
            height: clampedDim,
            bitsPerComponent: 8,
            bytesPerRow: clampedDim * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: clampedDim, height: clampedDim))
        guard let resized = context.makeImage() else { return nil }

        let pngBuffer = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            pngBuffer as CFMutableData,
            "public.png" as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, resized, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return (resized, pngBuffer as Data)
    }
}

#if os(iOS)
    private final class CameraCaptureSessionController: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
        let session = AVCaptureSession()
        private let photoOutput = AVCapturePhotoOutput()
        private let sessionQueue = DispatchQueue(label: "linkpoint.camera-texture-capture")
        private var isConfigured = false
        private var pendingCompletion: ((Result<Data, Error>) -> Void)?

        func configureAndStart() {
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if !self.isConfigured {
                    self.session.beginConfiguration()
                    self.session.sessionPreset = .photo
                    if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                        ?? AVCaptureDevice.default(for: .video),
                       let input = try? AVCaptureDeviceInput(device: device),
                       self.session.canAddInput(input) {
                        self.session.addInput(input)
                    }
                    if self.session.canAddOutput(self.photoOutput) {
                        self.session.addOutput(self.photoOutput)
                    }
                    self.session.commitConfiguration()
                    self.isConfigured = true
                }
                if !self.session.isRunning {
                    self.session.startRunning()
                }
            }
        }

        func startIfConfigured() {
            sessionQueue.async { [weak self] in
                guard let self, self.isConfigured, !self.session.isRunning else { return }
                self.session.startRunning()
            }
        }

        func stop() {
            sessionQueue.async { [weak self] in
                guard let self, self.session.isRunning else { return }
                self.session.stopRunning()
            }
        }

        func capturePhoto(completion: @escaping (Result<Data, Error>) -> Void) {
            sessionQueue.async { [weak self] in
                guard let self else { return }
                self.pendingCompletion = completion
                let settings = AVCapturePhotoSettings()
                self.photoOutput.capturePhoto(with: settings, delegate: self)
            }
        }

        func photoOutput(
            _ output: AVCapturePhotoOutput,
            didFinishProcessingPhoto photo: AVCapturePhoto,
            error: Error?
        ) {
            let completion = pendingCompletion
            pendingCompletion = nil
            if let error {
                completion?(.failure(error))
                return
            }
            if let data = photo.fileDataRepresentation() {
                completion?(.success(data))
            } else {
                completion?(.failure(NSError(domain: "LinkpointCamera", code: -1)))
            }
        }
    }

    private struct CameraSessionPreviewRepresentable: UIViewRepresentable {
        let session: AVCaptureSession

        func makeUIView(context: Context) -> CameraPreviewContainerView {
            let view = CameraPreviewContainerView()
            view.previewLayer?.videoGravity = .resizeAspectFill
            view.previewLayer?.session = session
            return view
        }

        func updateUIView(_ uiView: CameraPreviewContainerView, context: Context) {
            uiView.previewLayer?.session = session
        }
    }

    private final class CameraPreviewContainerView: UIView {
        override static var layerClass: AnyClass {
            AVCaptureVideoPreviewLayer.self
        }

        var previewLayer: AVCaptureVideoPreviewLayer? {
            layer as? AVCaptureVideoPreviewLayer
        }
    }
#endif

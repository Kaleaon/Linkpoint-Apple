// FaceCaptureBridge.swift — Native iOS ARKit TrueDepth face capture bridge and
// Vision photo-landmark fallback for the Avatar Poser Studio.
//
// All ARKit references are strictly guarded by `#if os(iOS) && canImport(ARKit)`
// and runtime `ARFaceTrackingConfiguration.isSupported` checks so macOS, visionOS,
// and iOS Simulator builds compile and degrade cleanly to photo-based capture.

import Foundation
import Observation
import SwiftUI
#if canImport(AVFoundation)
    import AVFoundation
#endif
#if canImport(Vision)
    import Vision
#endif
#if os(iOS) && canImport(ARKit)
    import ARKit
#endif
#if os(iOS) && canImport(SceneKit)
    import SceneKit
#endif
#if canImport(UIKit)
    import UIKit
#endif

/// Runtime capability state for the Poser Drawer's Face Capture sheet.
enum FaceCaptureCapability: Equatable, Sendable {
    /// Device has TrueDepth hardware and camera permission is available/granted.
    case arKitLive
    /// Camera permission was explicitly denied or restricted; user can use photo fallback.
    case cameraPermissionDenied
    /// Device lacks TrueDepth hardware (or running on Simulator/macOS/visionOS); use photo fallback.
    case photoFallback
}

/// Errors thrown during photo-based Vision facial landmark extraction.
enum FaceCapturePhotoError: Error, LocalizedError, Equatable {
    case invalidImageData
    case visionUnavailable
    case noFaceDetected

    var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "Could not decode the selected image."
        case .visionUnavailable:
            return "On-device face landmark detection is unavailable on this platform."
        case .noFaceDetected:
            return "No face was detected in the selected photo. Try a well-lit, front-facing portrait."
        }
    }
}

/// `@MainActor @Observable` coordinator bridging live `ARFaceTrackingConfiguration`
/// streams (on TrueDepth iOS hardware) and Vision photo landmark extraction
/// (on all devices) into `FaceBlendshapeRetargeter`.
@MainActor
@Observable
final class FaceCaptureBridge: NSObject {
    private(set) var capability: FaceCaptureCapability = .photoFallback
    private(set) var isRunningLiveSession: Bool = false
    private(set) var isFrozen: Bool = false
    private(set) var latestFrame: FaceCaptureFrame?
    private(set) var activeBlendshapeCount: Int = 0
    private(set) var lastErrorMessage: String?

    var mirrorCamera: Bool = true
    var enableSmoothing: Bool = true
    var includeHeadRotation: Bool = true

    @ObservationIgnored var onLiveFrame: ((FaceCaptureFrame) -> Void)?

    #if os(iOS) && canImport(ARKit)
        @ObservationIgnored private var arSession: ARSession?
    #endif

    override init() {
        super.init()
        refreshCapability()
    }

    /// Runtime check for TrueDepth `ARFaceTrackingConfiguration` support.
    static var isTrueDepthSupported: Bool {
        #if os(iOS) && canImport(ARKit) && !targetEnvironment(simulator)
            return ARFaceTrackingConfiguration.isSupported
        #else
            return false
        #endif
    }

    /// Re-evaluates hardware support and camera permission status.
    func refreshCapability() {
        guard Self.isTrueDepthSupported else {
            capability = .photoFallback
            return
        }
        #if os(iOS) && canImport(AVFoundation)
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized, .notDetermined:
                capability = .arKitLive
            case .denied, .restricted:
                capability = .cameraPermissionDenied
            @unknown default:
                capability = .photoFallback
            }
        #else
            capability = .photoFallback
        #endif
    }

    /// Requests camera access if undetermined and starts the live ARKit face tracking
    /// session on supported TrueDepth hardware.
    func startLiveCaptureIfAvailable() async {
        lastErrorMessage = nil
        guard Self.isTrueDepthSupported else {
            capability = .photoFallback
            return
        }
        #if os(iOS) && canImport(AVFoundation)
            let status = AVCaptureDevice.authorizationStatus(for: .video)
            if status == .notDetermined {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                if !granted {
                    capability = .cameraPermissionDenied
                    return
                }
            } else if status == .denied || status == .restricted {
                capability = .cameraPermissionDenied
                return
            }
        #endif

        capability = .arKitLive
        startARSession()
    }

    /// Starts or resumes the `ARSession` with `ARFaceTrackingConfiguration`.
    func startARSession() {
        #if os(iOS) && canImport(ARKit) && !targetEnvironment(simulator)
            guard ARFaceTrackingConfiguration.isSupported else {
                capability = .photoFallback
                return
            }
            let session = arSession ?? {
                let created = ARSession()
                created.delegate = self
                arSession = created
                return created
            }()
            let config = ARFaceTrackingConfiguration()
            config.isLightEstimationEnabled = false
            config.maximumNumberOfTrackedFaces = 1
            isFrozen = false
            session.run(config, options: [.resetTracking, .removeExistingAnchors])
            isRunningLiveSession = true
        #else
            capability = .photoFallback
            isRunningLiveSession = false
        #endif
    }

    /// Freezes the current live frame so the user can inspect or apply it cleanly.
    func freezeLiveFrame() {
        isFrozen = true
        pauseARSession()
    }

    /// Pauses the active `ARSession` without clearing `latestFrame`.
    func pauseARSession() {
        #if os(iOS) && canImport(ARKit)
            arSession?.pause()
        #endif
        isRunningLiveSession = false
    }

    /// Stops and tears down the `ARSession`.
    func stopSession() {
        pauseARSession()
        #if os(iOS) && canImport(ARKit)
            arSession?.delegate = nil
            arSession = nil
        #endif
        isFrozen = false
    }

    /// Returns the active `FaceRetargetOptions` configured on this bridge.
    func retargetOptions(forLiveStream: Bool) -> FaceRetargetOptions {
        let alpha: Float = (forLiveStream && enableSmoothing)
            ? FaceRetargetOptions.liveStreamSmoothingAlpha
            : FaceRetargetOptions.defaultSmoothingAlpha
        return FaceRetargetOptions(
            mirrorCamera: mirrorCamera,
            smoothingAlpha: alpha,
            includeHeadRotation: includeHeadRotation
        )
    }

    #if os(iOS) && canImport(ARKit)
        /// Exposes the underlying `ARSession` for the live `ARSCNView` preview.
        var activeARSession: ARSession? {
            arSession
        }
    #endif

    // MARK: - Vision Photo Fallback

    /// Runs on-device Vision `VNDetectFaceLandmarksRequest` on picked photo data and
    /// converts the detected landmarks into a `FaceCaptureFrame` ready for
    /// `FaceBlendshapeRetargeter.retarget`.
    func extractFaceCaptureFrame(from imageData: Data) async throws -> FaceCaptureFrame {
        #if canImport(Vision)
            return try await Task.detached(priority: .userInitiated) {
                let handler = VNImageRequestHandler(data: imageData, options: [:])
                let request = VNDetectFaceLandmarksRequest()
                try handler.perform([request])
                guard let observation = request.results?.first,
                      let landmarks = observation.landmarks else {
                    throw FaceCapturePhotoError.noFaceDetected
                }
                let metrics = Self.computeVisionMetrics(from: observation, landmarks: landmarks)
                return FaceVisionLandmarkEstimator.estimateFrame(from: metrics)
            }.value
        #else
            _ = imageData
            throw FaceCapturePhotoError.visionUnavailable
        #endif
    }

    #if canImport(Vision)
        private nonisolated static func computeVisionMetrics(
            from observation: VNFaceObservation,
            landmarks: VNFaceLandmarks2D
        ) -> FaceVisionLandmarkMetrics {
            var metrics = FaceVisionLandmarkMetrics()

            if let leftEye = landmarks.leftEye?.normalizedPoints, !leftEye.isEmpty {
                metrics.leftEyeAspectRatio = regionAspectRatio(leftEye)
            }
            if let rightEye = landmarks.rightEye?.normalizedPoints, !rightEye.isEmpty {
                metrics.rightEyeAspectRatio = regionAspectRatio(rightEye)
            }

            if let leftEye = landmarks.leftEye?.normalizedPoints,
               let leftBrow = landmarks.leftEyebrow?.normalizedPoints,
               !leftEye.isEmpty, !leftBrow.isEmpty {
                let eyeBounds = boundingBox(leftEye)
                let browCenterY = averageY(leftBrow)
                let eyeWidth = max(eyeBounds.maxX - eyeBounds.minX, 0.01)
                metrics.leftBrowLiftRatio = Float((browCenterY - eyeBounds.maxY) / eyeWidth)
            }

            if let rightEye = landmarks.rightEye?.normalizedPoints,
               let rightBrow = landmarks.rightEyebrow?.normalizedPoints,
               !rightEye.isEmpty, !rightBrow.isEmpty {
                let eyeBounds = boundingBox(rightEye)
                let browCenterY = averageY(rightBrow)
                let eyeWidth = max(eyeBounds.maxX - eyeBounds.minX, 0.01)
                metrics.rightBrowLiftRatio = Float((browCenterY - eyeBounds.maxY) / eyeWidth)
            }

            if let outerLips = landmarks.outerLips?.normalizedPoints, outerLips.count >= 4 {
                let outerBounds = boundingBox(outerLips)
                let mouthWidth = max(outerBounds.maxX - outerBounds.minX, 0.01)

                if let innerLips = landmarks.innerLips?.normalizedPoints, !innerLips.isEmpty {
                    let innerBounds = boundingBox(innerLips)
                    metrics.mouthOpenRatio = Float((innerBounds.maxY - innerBounds.minY) / mouthWidth)
                } else {
                    metrics.mouthOpenRatio = Float((outerBounds.maxY - outerBounds.minY) / mouthWidth) * 0.5
                }

                // Estimate smile/frown from leftmost and rightmost lip corners vs vertical center
                let leftCorner = outerLips.min(by: { $0.x < $1.x }) ?? outerLips[0]
                let rightCorner = outerLips.max(by: { $0.x < $1.x }) ?? outerLips[0]
                let cornerAvgY = 0.5 * (leftCorner.y + rightCorner.y)
                let mouthMidY = 0.5 * (outerBounds.minY + outerBounds.maxY)
                metrics.mouthCornerLiftRatio = Float((cornerAvgY - mouthMidY) / mouthWidth)

                if let leftEye = landmarks.leftEye?.normalizedPoints,
                   let rightEye = landmarks.rightEye?.normalizedPoints,
                   !leftEye.isEmpty, !rightEye.isEmpty {
                    let leftEyeCenterX = averageX(leftEye)
                    let rightEyeCenterX = averageX(rightEye)
                    let interOcular = max(abs(rightEyeCenterX - leftEyeCenterX), 0.02)
                    metrics.mouthWidthRatio = Float(mouthWidth / interOcular)
                }
            }

            let radToDeg: Float = 180.0 / .pi
            let rollDeg = observation.roll.map { Float($0.doubleValue) * radToDeg } ?? 0
            let yawDeg = observation.yaw.map { Float($0.doubleValue) * radToDeg } ?? 0
            let pitchDeg: Float
            if #available(iOS 15.0, macOS 12.0, *) {
                pitchDeg = observation.pitch.map { Float($0.doubleValue) * radToDeg } ?? 0
            } else {
                pitchDeg = 0
            }
            metrics.headEulerDegrees = FaceHeadEulerDegrees(
                pitchDegrees: pitchDeg,
                yawDegrees: yawDeg,
                rollDegrees: rollDeg
            )
            return metrics
        }

        private nonisolated static func boundingBox(_ points: [CGPoint]) -> (minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat) {
            var minX = CGFloat.greatestFiniteMagnitude
            var maxX = -CGFloat.greatestFiniteMagnitude
            var minY = CGFloat.greatestFiniteMagnitude
            var maxY = -CGFloat.greatestFiniteMagnitude
            for pt in points {
                if pt.x < minX { minX = pt.x }
                if pt.x > maxX { maxX = pt.x }
                if pt.y < minY { minY = pt.y }
                if pt.y > maxY { maxY = pt.y }
            }
            return (minX, maxX, minY, maxY)
        }

        private nonisolated static func regionAspectRatio(_ points: [CGPoint]) -> Float {
            let box = boundingBox(points)
            let width = max(box.maxX - box.minX, 0.001)
            let height = max(box.maxY - box.minY, 0)
            return Float(height / width)
        }

        private nonisolated static func averageX(_ points: [CGPoint]) -> CGFloat {
            guard !points.isEmpty else { return 0 }
            return points.reduce(CGFloat(0)) { $0 + $1.x } / CGFloat(points.count)
        }

        private nonisolated static func averageY(_ points: [CGPoint]) -> CGFloat {
            guard !points.isEmpty else { return 0 }
            return points.reduce(CGFloat(0)) { $0 + $1.y } / CGFloat(points.count)
        }
    #endif
}

#if os(iOS) && canImport(ARKit)
    extension FaceCaptureBridge: ARSessionDelegate {
        nonisolated func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
            guard let faceAnchor = anchors.compactMap({ $0 as? ARFaceAnchor }).first else {
                return
            }
            var weights: [String: Float] = [:]
            weights.reserveCapacity(faceAnchor.blendShapes.count)
            for (location, number) in faceAnchor.blendShapes {
                weights[location.rawValue] = number.floatValue
            }
            let t = faceAnchor.transform
            let colMajor: [Float] = [
                t.columns.0.x, t.columns.0.y, t.columns.0.z, t.columns.0.w,
                t.columns.1.x, t.columns.1.y, t.columns.1.z, t.columns.1.w,
                t.columns.2.x, t.columns.2.y, t.columns.2.z, t.columns.2.w,
                t.columns.3.x, t.columns.3.y, t.columns.3.z, t.columns.3.w,
            ]
            let headEuler = FaceBlendshapeRetargeter.extractHeadEulerDegrees(fromColumnMajorMatrix4x4: colMajor)
            let frame = FaceCaptureFrame(blendshapes: weights, headEulerDegrees: headEuler)

            Task { @MainActor [weak self] in
                guard let self, !self.isFrozen else { return }
                self.latestFrame = frame
                self.activeBlendshapeCount = weights.values.filter { $0 >= 0.02 }.count
                self.onLiveFrame?(frame)
            }
        }

        nonisolated func session(_ session: ARSession, didFailWithError error: Error) {
            let message = error.localizedDescription
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.lastErrorMessage = message
                self.isRunningLiveSession = false
            }
        }
    }

    #if canImport(SceneKit) && canImport(UIKit)
        /// Live front-camera `ARSCNView` preview container for TrueDepth iOS devices.
        struct FaceCaptureARPreviewView: UIViewRepresentable {
            let session: ARSession?

            func makeUIView(context: Context) -> ARSCNView {
                let view = ARSCNView(frame: .zero)
                view.automaticallyUpdatesLighting = true
                if let session {
                    view.session = session
                }
                return view
            }

            func updateUIView(_ uiView: ARSCNView, context: Context) {
                if let session, uiView.session !== session {
                    uiView.session = session
                }
            }
        }
    #endif
#endif

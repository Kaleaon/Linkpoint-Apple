import Foundation
@testable import LinkpointCore
import XCTest

final class VideoRecordingAndMotionExportTests: XCTestCase {
    // MARK: - VideoRecordingPolicy (Live Recording)

    func testLiveRecordingHighEndFullBudgetAllows1080pUpTo3Minutes() {
        let decision = VideoRecordingPolicy.evaluate(
            deviceTier: .highEnd,
            graphicsPresetLevel: 3,
            powerLoad: VideoPowerLoadSnapshot(),
            thermalLevel: .none,
            budgetTier: .full,
            availableStorageBytes: 512 * 1024 * 1024
        )
        XCTAssertTrue(decision.allowed)
        XCTAssertNil(decision.blockReason)
        XCTAssertEqual(decision.maxResolution, .fhd1080p)
        XCTAssertEqual(decision.maxDurationMs, 180_000)
        XCTAssertEqual(decision.resolvePreset(.fhd1080p), .fhd1080p)
        XCTAssertEqual(decision.resolveBitrateBps(for: VideoResolutionPreset.fhd1080p), 12_000_000)
    }

    func testLiveRecordingBalancedOrElevatedThermalCapsAt720pOneMinute() {
        let decision = VideoRecordingPolicy.evaluate(
            deviceTier: .standard,
            graphicsPresetLevel: 2,
            powerLoad: VideoPowerLoadSnapshot(),
            thermalLevel: .elevated,
            budgetTier: .full,
            availableStorageBytes: 256 * 1024 * 1024
        )
        XCTAssertTrue(decision.allowed)
        XCTAssertEqual(decision.maxResolution, .hd720p)
        XCTAssertEqual(decision.maxDurationMs, 60_000)
        XCTAssertEqual(decision.resolvePreset(.fhd1080p), .hd720p)
        XCTAssertEqual(decision.resolvePreset(.sd480p), .sd480p)
        XCTAssertEqual(decision.resolveBitrateBps(for: VideoResolutionPreset.fhd1080p), 4_000_000)
    }

    func testLiveRecordingBlocksConstrainedLowGraphicsThermalLowPowerAndStorage() {
        let constrained = VideoRecordingPolicy.evaluate(
            deviceTier: .constrained,
            graphicsPresetLevel: 2,
            availableStorageBytes: 512 * 1024 * 1024
        )
        XCTAssertFalse(constrained.allowed)
        XCTAssertEqual(constrained.blockReason, .constrainedDevice)

        let lowGraphics = VideoRecordingPolicy.evaluate(
            deviceTier: .standard,
            graphicsPresetLevel: 0,
            availableStorageBytes: 512 * 1024 * 1024
        )
        XCTAssertFalse(lowGraphics.allowed)
        XCTAssertEqual(lowGraphics.blockReason, .lowGraphicsPreset)

        let batterySaver = VideoRecordingPolicy.evaluate(
            deviceTier: .highEnd,
            graphicsPresetLevel: 3,
            powerLoad: VideoPowerLoadSnapshot(batterySaverEnabled: true),
            availableStorageBytes: 512 * 1024 * 1024
        )
        XCTAssertFalse(batterySaver.allowed)
        XCTAssertEqual(batterySaver.blockReason, .batterySaver)

        let thermal = VideoRecordingPolicy.evaluate(
            deviceTier: .highEnd,
            graphicsPresetLevel: 3,
            thermalLevel: .throttling,
            availableStorageBytes: 512 * 1024 * 1024
        )
        XCTAssertFalse(thermal.allowed)
        XCTAssertEqual(thermal.blockReason, .thermalThrottling)

        let conserve = VideoRecordingPolicy.evaluate(
            deviceTier: .highEnd,
            graphicsPresetLevel: 3,
            budgetTier: .conserve,
            availableStorageBytes: 512 * 1024 * 1024
        )
        XCTAssertFalse(conserve.allowed)
        XCTAssertEqual(conserve.blockReason, .conserveBudget)

        let lowDisk = VideoRecordingPolicy.evaluate(
            deviceTier: .highEnd,
            graphicsPresetLevel: 3,
            availableStorageBytes: 32 * 1024 * 1024
        )
        XCTAssertFalse(lowDisk.allowed)
        XCTAssertEqual(lowDisk.blockReason, .insufficientStorage)
    }

    func testActiveStopReasonDetectsThermalStorageAndDurationLimit() {
        let decision = VideoRecordingPolicy.evaluate(
            deviceTier: .highEnd,
            graphicsPresetLevel: 3,
            availableStorageBytes: 512 * 1024 * 1024
        )
        XCTAssertNil(
            VideoRecordingPolicy.evaluateActiveStopReason(
                decision: decision,
                activeMaxDurationMs: 180_000,
                elapsedMs: 30_000,
                availableStorageBytes: 256 * 1024 * 1024,
                isSevereThermal: false
            )
        )
        XCTAssertEqual(
            VideoRecordingPolicy.evaluateActiveStopReason(
                decision: decision,
                activeMaxDurationMs: 180_000,
                elapsedMs: 180_000,
                availableStorageBytes: 256 * 1024 * 1024,
                isSevereThermal: false
            ),
            .durationLimit
        )
        XCTAssertEqual(
            VideoRecordingPolicy.evaluateActiveStopReason(
                decision: decision,
                activeMaxDurationMs: 180_000,
                elapsedMs: 10_000,
                availableStorageBytes: 256 * 1024 * 1024,
                isSevereThermal: true
            ),
            .severeThermal
        )
        XCTAssertEqual(
            VideoRecordingPolicy.evaluateActiveStopReason(
                decision: decision,
                activeMaxDurationMs: 180_000,
                elapsedMs: 10_000,
                availableStorageBytes: 16 * 1024 * 1024,
                isSevereThermal: false
            ),
            .lowStorage
        )
    }

    // MARK: - VideoRecordingPolicy (Instant Replay Buffer)

    func testReplayBufferPolicyCapsWindowAndMemoryCeiling() {
        let fullDecision = VideoRecordingPolicy.evaluateReplay(
            deviceTier: .highEnd,
            graphicsPresetLevel: 3,
            thermalLevel: .none,
            budgetTier: .full,
            availableStorageBytes: 512 * 1024 * 1024
        )
        XCTAssertTrue(fullDecision.allowed)
        XCTAssertEqual(fullDecision.maxResolution, .fhd1080p)
        XCTAssertEqual(fullDecision.minWindowSeconds, 10)
        XCTAssertEqual(fullDecision.maxWindowSeconds, 30)
        XCTAssertEqual(fullDecision.maxBufferBytes, 32 * 1024 * 1024)
        XCTAssertEqual(fullDecision.clampWindowSeconds(5), 10)
        XCTAssertEqual(fullDecision.clampWindowSeconds(45), 30)

        let balancedDecision = VideoRecordingPolicy.evaluateReplay(
            deviceTier: .standard,
            graphicsPresetLevel: 2,
            thermalLevel: .elevated,
            budgetTier: .balanced,
            availableStorageBytes: 256 * 1024 * 1024
        )
        XCTAssertTrue(balancedDecision.allowed)
        XCTAssertEqual(balancedDecision.maxResolution, .hd720p)
        XCTAssertEqual(balancedDecision.maxBufferBytes, 16 * 1024 * 1024)

        XCTAssertEqual(
            VideoRecordingPolicy.evaluateActiveReplayDisarmReason(
                decision: balancedDecision,
                availableStorageBytes: 256 * 1024 * 1024,
                isSevereThermal: false,
                activeResolution: .fhd1080p,
                activeBitrateBps: 12_000_000,
                activeBufferMaxBytes: 32 * 1024 * 1024
            ),
            .powerOrThermalPolicy
        )
    }

    func testVideoFramePacerRespects24_30_60Fps() {
        var pacer30 = VideoFramePacer(targetFps: 30)
        XCTAssertTrue(pacer30.shouldCaptureFrame(atTimestampNs: 0))
        XCTAssertFalse(pacer30.shouldCaptureFrame(atTimestampNs: 16_000_000))
        XCTAssertTrue(pacer30.shouldCaptureFrame(atTimestampNs: 34_000_000))

        var pacer24 = VideoFramePacer(targetFps: 24)
        XCTAssertTrue(pacer24.shouldCaptureFrame(atTimestampNs: 0))
        XCTAssertFalse(pacer24.shouldCaptureFrame(atTimestampNs: 35_000_000))
        XCTAssertTrue(pacer24.shouldCaptureFrame(atTimestampNs: 42_000_000))

        var pacer60 = VideoFramePacer(targetFps: 60)
        XCTAssertTrue(pacer60.shouldCaptureFrame(atTimestampNs: 0))
        XCTAssertTrue(pacer60.shouldCaptureFrame(atTimestampNs: 17_000_000))
    }

    // MARK: - GopReplayRingBuffer

    func testGopRingBufferDropsLeadingNonKeyframesUntilFirstIdr() {
        let buffer = GopReplayRingBuffer(windowSeconds: 10, maxBytes: 1024 * 1024)
        XCTAssertFalse(buffer.appendVideo(bytes: Data(repeating: 1, count: 100), presentationTimeUs: 1_000_000, isKeyFrame: false))
        XCTAssertEqual(buffer.gopCount, 0)
        XCTAssertEqual(buffer.totalBytes, 0)

        XCTAssertTrue(buffer.appendVideo(bytes: Data(repeating: 2, count: 200), presentationTimeUs: 2_000_000, isKeyFrame: true))
        XCTAssertTrue(buffer.appendVideo(bytes: Data(repeating: 3, count: 100), presentationTimeUs: 2_033_333, isKeyFrame: false))
        XCTAssertEqual(buffer.gopCount, 1)
        XCTAssertEqual(buffer.totalBytes, 300)
    }

    func testGopRingBufferEvictsWholeGopsOnWindowAndByteCeiling() {
        let buffer = GopReplayRingBuffer(windowSeconds: 10, maxBytes: 1000)

        buffer.appendVideo(bytes: Data(repeating: 1, count: 250), presentationTimeUs: 0, isKeyFrame: true)
        buffer.appendVideo(bytes: Data(repeating: 1, count: 150), presentationTimeUs: 500_000, isKeyFrame: false)
        buffer.appendVideo(bytes: Data(repeating: 2, count: 250), presentationTimeUs: 2_000_000, isKeyFrame: true)
        buffer.appendVideo(bytes: Data(repeating: 2, count: 150), presentationTimeUs: 2_500_000, isKeyFrame: false)
        XCTAssertEqual(buffer.gopCount, 2)
        XCTAssertEqual(buffer.totalBytes, 800)

        buffer.appendVideo(bytes: Data(repeating: 3, count: 250), presentationTimeUs: 4_000_000, isKeyFrame: true)
        buffer.appendVideo(bytes: Data(repeating: 3, count: 150), presentationTimeUs: 4_500_000, isKeyFrame: false)
        XCTAssertEqual(buffer.gopCount, 2)
        XCTAssertEqual(buffer.totalBytes, 800)

        let snap = buffer.snapshotRebased()
        XCTAssertEqual(snap.videoSamples.first?.isKeyFrame, true)
        XCTAssertEqual(snap.videoSamples.first?.presentationTimeUs, 0)
        // Buffer stays intact after snapshot (non-destructive)
        XCTAssertEqual(buffer.gopCount, 2)
        XCTAssertEqual(buffer.totalBytes, 800)
    }

    func testGopRingBufferTrailingSnapshotRebasesMonotonicallyAndStartsOnKeyframe() {
        let buffer = GopReplayRingBuffer(windowSeconds: 30, maxBytes: 16 * 1024 * 1024)

        for gop in 0 ..< 5 {
            let baseUs = Int64(10 + gop) * 1_000_000
            buffer.appendVideo(bytes: Data(repeating: UInt8(gop), count: 500), presentationTimeUs: baseUs, isKeyFrame: true)
            buffer.appendVideo(bytes: Data(repeating: UInt8(gop), count: 200), presentationTimeUs: baseUs + 500_000, isKeyFrame: false)
        }

        let trailing = buffer.snapshotTrailingRebased(trailingDurationMs: 2_000)
        XCTAssertFalse(trailing.isEmpty)
        XCTAssertTrue(trailing.videoSamples.first?.isKeyFrame == true)
        XCTAssertEqual(trailing.videoSamples.first?.presentationTimeUs, 0)

        var prevPts: Int64 = -1
        for sample in trailing.videoSamples {
            XCTAssertGreaterThan(sample.presentationTimeUs, prevPts)
            prevPts = sample.presentationTimeUs
        }

        XCTAssertEqual(buffer.gopCount, 5)
    }

    func testGopRingBufferEvictsStaleGopsBeyondWindowDuration() {
        let buffer = GopReplayRingBuffer(windowSeconds: 10, maxBytes: 16 * 1024 * 1024)
        buffer.appendVideo(bytes: Data(repeating: 1, count: 100), presentationTimeUs: 0, isKeyFrame: true)
        buffer.appendVideo(bytes: Data(repeating: 2, count: 100), presentationTimeUs: 6_000_000, isKeyFrame: true)
        buffer.appendVideo(bytes: Data(repeating: 3, count: 100), presentationTimeUs: 13_000_000, isKeyFrame: true)
        XCTAssertEqual(buffer.gopCount, 2)
        let snap = buffer.snapshotRebased()
        XCTAssertEqual(snap.durationMs, 7_000)
    }

    // MARK: - MotionExportLogic & SnapshotPreviewPolicy

    func testAnimatedLoopDimensionsAreBoundedTo720pAndPortraitAware() {
        let landscape = MotionExportLogic.computeBoundedAnimatedDimensions(srcWidth: 1920, srcHeight: 1080)
        XCTAssertEqual(landscape.width, 1280)
        XCTAssertEqual(landscape.height, 720)

        let portrait = MotionExportLogic.computeBoundedAnimatedDimensions(srcWidth: 1080, srcHeight: 1920)
        XCTAssertEqual(portrait.width, 720)
        XCTAssertEqual(portrait.height, 1280)

        let small = MotionExportLogic.computeBoundedAnimatedDimensions(srcWidth: 640, srcHeight: 360)
        XCTAssertEqual(small.width, 640)
        XCTAssertEqual(small.height, 360)
    }

    func testAnimatedLoopFrameTimestampsRespect15FpsAnd3000msLimits() {
        let timestamps = MotionExportLogic.selectAnimatedSampleTimestampsMs(sourceDurationMs: 10_000, targetFps: 60)
        XCTAssertLessThanOrEqual(timestamps.count, MotionExportLogic.animatedMaxFrameCount)
        XCTAssertEqual(timestamps.first, 0)
        if let last = timestamps.last {
            XCTAssertLessThanOrEqual(last, MotionExportLogic.animatedMaxDurationMs)
        }
        XCTAssertEqual(MotionExportLogic.clampMicroVideoDurationMs(500), 1_000)
        XCTAssertEqual(MotionExportLogic.clampMicroVideoDurationMs(5_000), 3_000)
        XCTAssertEqual(MotionExportLogic.clampMicroVideoDurationMs(2_000), 2_000)
    }

    func testMotionPhotoJpegPackagerInjectsXmpAndAppendsMp4Payload() {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x04, 0x4A, 0x46, 0xFF, 0xD9])
        let mp4 = Data("ftypmp42_mock_video_payload".utf8)

        let packaged = MotionExportLogic.packageMotionPhotoJpeg(
            jpegBytes: jpeg,
            mp4Bytes: mp4,
            presentationTimestampUs: 1_500_000
        )
        XCTAssertNotNil(packaged)
        guard let packaged else { return }

        XCTAssertEqual(packaged[0], 0xFF)
        XCTAssertEqual(packaged[1], 0xD8)
        XCTAssertEqual(packaged.suffix(mp4.count), mp4)

        let utf8 = String(decoding: packaged, as: UTF8.self)
        XCTAssertTrue(utf8.contains("GCamera:MotionPhoto=\"1\""))
        XCTAssertTrue(utf8.contains("GCamera:MotionPhotoPresentationTimestampUs=\"1500000\""))
        XCTAssertTrue(utf8.contains("Item:Length=\"\(mp4.count)\""))
        XCTAssertTrue(utf8.contains("Item:Mime=\"video/mp4\""))
    }

    func testMotionPhotoPackagerRejectsInvalidInputs() {
        XCTAssertNil(MotionExportLogic.packageMotionPhotoJpeg(jpegBytes: Data([0x00, 0x01]), mp4Bytes: Data([1, 2, 3])))
        XCTAssertNil(MotionExportLogic.packageMotionPhotoJpeg(jpegBytes: Data([0xFF, 0xD8, 0xFF, 0xD9]), mp4Bytes: Data()))
    }

    func testLivePhotoContentIdentifierIsNonEmptyUuid() {
        let id = MotionExportLogic.makeLivePhotoContentIdentifier()
        XCTAssertNotNil(UUID(uuidString: id))
    }

    func testSnapshotPreviewPolicyIncludesMotionFormats() {
        XCTAssertEqual(SnapshotPreviewPolicy.LocalFormat.livePhoto.fileExtension, "jpg")
        XCTAssertEqual(SnapshotPreviewPolicy.LocalFormat.animatedLoop.fileExtension, "webp")
        XCTAssertEqual(SnapshotPreviewPolicy.LocalFormat.motionPhoto.fileExtension, "jpg")
        XCTAssertTrue(SnapshotPreviewPolicy.LocalFormat.livePhoto.isMotionFormat)
        XCTAssertTrue(SnapshotPreviewPolicy.LocalFormat.animatedLoop.isMotionFormat)
        XCTAssertTrue(SnapshotPreviewPolicy.LocalFormat.motionPhoto.isMotionFormat)
        XCTAssertFalse(SnapshotPreviewPolicy.LocalFormat.png.isMotionFormat)
        XCTAssertFalse(SnapshotPreviewPolicy.LocalFormat.jpeg.isMotionFormat)
    }

    // MARK: - Consent Enforcement & Director Recording Lifecycle

    func testRecordingConsentSuppressesMutedAndOptedOutAvatars() {
        let consented = SnapshotRecordingConsentEvaluator.avatarRenderDecision(
            liveDecision: .full,
            recordingConsent: true,
            isSelf: false,
            isMuted: false
        )
        XCTAssertEqual(consented, .full)
        XCTAssertTrue(
            SnapshotRecordingConsentEvaluator.shouldShowNameTagInCapture(
                includeNameTags: true,
                recordingConsent: true,
                isSelf: false,
                isMuted: false
            )
        )

        let muted = SnapshotRecordingConsentEvaluator.avatarRenderDecision(
            liveDecision: .full,
            recordingConsent: true,
            isSelf: false,
            isMuted: true
        )
        XCTAssertEqual(muted, .hidden)
        XCTAssertFalse(
            SnapshotRecordingConsentEvaluator.shouldShowNameTagInCapture(
                includeNameTags: true,
                recordingConsent: true,
                isSelf: false,
                isMuted: true
            )
        )

        let optedOut = SnapshotRecordingConsentEvaluator.avatarRenderDecision(
            liveDecision: .full,
            recordingConsent: false,
            isSelf: false,
            isMuted: false
        )
        XCTAssertNotEqual(optedOut, .full)
        XCTAssertFalse(
            SnapshotRecordingConsentEvaluator.shouldShowNameTagInCapture(
                includeNameTags: true,
                recordingConsent: false,
                isSelf: false,
                isMuted: false
            )
        )
    }

    func testCameraDirectorStoreRecordingAndReplayLifecycle() {
        let store = CameraDirectorStore()
        var startedPreset: VideoResolutionPreset?
        var startedFps: Int?
        var stoppedReason: VideoStopReason?
        var armedState: Bool?

        store.onDirectorStartRecording = { preset, fps in
            startedPreset = preset
            startedFps = fps
            return true
        }
        store.onDirectorStopRecording = { reason in
            stoppedReason = reason
        }
        store.onDirectorSetReplayArmed = { armed, _, _ in
            armedState = armed
            return armed
        }

        store.directorSetRecordResolution(.fhd1080p)
        store.directorSetRecordFps(60)
        XCTAssertEqual(store.directorRecordResolution, .fhd1080p)
        XCTAssertEqual(store.directorRecordFps, 60)

        // Ignored when playback is idle
        store.directorSetRecording(true)
        XCTAssertFalse(store.directorIsRecording)
        XCTAssertNil(startedPreset)

        // Create track with 2 keyframes and start playback
        store.directorNewTrack(name: "TestTrack")
        let cam = CameraStateValue(
            position: Vec3Value(x: 128, y: 128, z: 25),
            target: Vec3Value(x: 132, y: 128, z: 25),
            fovDegrees: 60
        )
        store.directorAddKeyframe(camera: cam, timeSeconds: 0.0)
        store.directorAddKeyframe(camera: cam, timeSeconds: 5.0)
        store.directorPlay()

        store.directorSetRecording(true)
        XCTAssertTrue(store.directorIsRecording)
        XCTAssertEqual(startedPreset, .fhd1080p)
        XCTAssertEqual(startedFps, 60)

        store.directorReportRecordingProgress(encodedFrameCount: 42)
        XCTAssertEqual(store.directorEncodedFrameCount, 42)

        store.directorSetRecording(false, stopReason: .userStopped)
        XCTAssertFalse(store.directorIsRecording)
        XCTAssertEqual(stoppedReason, .userStopped)

        // Replay arm/disarm
        store.directorSetReplayWindowSeconds(20)
        XCTAssertEqual(store.directorReplayWindowSeconds, 20)
        store.directorSetReplayArmed(true)
        XCTAssertTrue(store.directorIsReplayArmed)
        XCTAssertEqual(armedState, true)
        store.directorSetReplayArmed(false)
        XCTAssertFalse(store.directorIsReplayArmed)
        XCTAssertEqual(armedState, false)
    }
}

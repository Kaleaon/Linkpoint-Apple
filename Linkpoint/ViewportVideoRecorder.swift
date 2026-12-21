// Linkpoint for iOS — Zero-copy Metal-to-VideoToolbox H.264 video recorder,
// keyframe-bounded GOP Instant Replay extractor, and native Motion Export
// (Live Photo, bounded ImageIO animated loop, and Motion Photo JPEG).
//
// Excluded from SwiftPM `LinkpointCore` in `Package.swift` because it imports
// `AVFoundation`, `VideoToolbox`, `CoreVideo`, `CoreMedia`, `ImageIO`, and `Photos`.
// Zero `ffmpeg` or third-party GPL encoders are used.

#if os(iOS) || os(macOS)
    import AVFoundation
    import CoreGraphics
    import CoreMedia
    import CoreVideo
    import Foundation
    import ImageIO
    import Observation
    import Photos
    import UniformTypeIdentifiers
    import VideoToolbox

    // MARK: - Saved Clip Metadata

    struct SavedVideoClipInfo: Equatable, Sendable {
        let fileURL: URL
        let displayName: String
        let durationMs: Int64
        let resolution: VideoResolutionPreset
        let fps: Int
    }

    // MARK: - Live Photo & Motion Export Payloads

    struct LivePhotoExportPayload: Sendable {
        let photoData: Data
        let pairedVideoURL: URL
        let assetIdentifier: String
    }

    // MARK: - Native Motion Snapshot Exporter

    enum MotionSnapshotExporter {
        /// Injects the Apple MakerNote Live Photo asset identifier (`"17"`) into a
        /// JPEG image via `ImageIO` so Apple Photos pairs `.photo` + `.pairedVideo`.
        static func injectLivePhotoIdentifier(
            intoJpegData jpegData: Data,
            assetIdentifier: String
        ) -> Data? {
            guard let source = CGImageSourceCreateWithData(jpegData as CFData, nil),
                  CGImageSourceGetCount(source) > 0,
                  let uti = CGImageSourceGetType(source) else {
                return nil
            }
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, uti, 1, nil) else {
                return nil
            }
            var properties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
            var makerApple = (properties[kCGImagePropertyMakerAppleDictionary] as? [String: Any]) ?? [:]
            makerApple[MotionExportLogic.appleMakerNoteAssetIdentifierKey] = assetIdentifier
            properties[kCGImagePropertyMakerAppleDictionary] = makerApple
            CGImageDestinationAddImageFromSource(destination, source, 0, properties as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            return output as Data
        }

        /// Writes a QuickTime `.mov` paired video carrying `com.apple.quicktime.content.identifier`
        /// matching the still `.photo` MakerNote so `PHAssetCreationRequest` produces a single
        /// playable Live Photo asset in Apple Photos.
        static func createLivePhotoPairedVideo(
            fromMp4URL sourceMp4URL: URL,
            assetIdentifier: String
        ) async -> URL? {
            let asset = AVURLAsset(url: sourceMp4URL)
            guard let videoTrack = try? await asset.loadTracks(withMediaType: .video).first else {
                return nil
            }
            let formatDescriptions = (try? await videoTrack.load(.formatDescriptions)) ?? []
            guard let sourceFormatDesc = formatDescriptions.first else {
                return nil
            }

            let outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("linkpoint_live_\(UUID().uuidString).mov")
            try? FileManager.default.removeItem(at: outputURL)

            guard let reader = try? AVAssetReader(asset: asset),
                  let writer = try? AVAssetWriter(outputURL: outputURL, fileType: .mov) else {
                return nil
            }

            // Attach shared QuickTime content identifier metadata.
            let identifierItem = AVMutableMetadataItem()
            identifierItem.key = MotionExportLogic.quickTimeContentIdentifierKey as NSString
            identifierItem.keySpace = .quickTimeMetadata
            identifierItem.value = assetIdentifier as NSString
            identifierItem.dataType = kCMMetadataBaseDataType_UTF8 as String
            writer.metadata = [identifierItem]

            let readerOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: nil)
            readerOutput.alwaysCopiesSampleData = false
            guard reader.canAdd(readerOutput) else { return nil }
            reader.add(readerOutput)

            let writerInput = AVAssetWriterInput(
                mediaType: .video,
                outputSettings: nil,
                sourceFormatHint: sourceFormatDesc
            )
            writerInput.expectsMediaDataInRealTime = false
            guard writer.canAdd(writerInput) else { return nil }
            writer.add(writerInput)

            // Add timed still-image-time metadata track expected by Apple Live Photos.
            let stillImageTimeSpec: [String: Any] = [
                kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String:
                    "mdta/\(MotionExportLogic.quickTimeStillImageTimeKey)",
                kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String:
                    kCMMetadataBaseDataType_SInt8 as String,
            ]
            var metadataFormatDesc: CMFormatDescription?
            CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
                allocator: kCFAllocatorDefault,
                metadataType: kCMMetadataFormatType_Boxed,
                metadataSpecifications: [stillImageTimeSpec] as CFArray,
                formatDescriptionOut: &metadataFormatDesc
            )
            var metadataAdaptor: AVAssetWriterInputMetadataAdaptor?
            if let metadataFormatDesc {
                let metadataInput = AVAssetWriterInput(
                    mediaType: .metadata,
                    outputSettings: nil,
                    sourceFormatHint: metadataFormatDesc
                )
                metadataInput.expectsMediaDataInRealTime = false
                if writer.canAdd(metadataInput) {
                    writer.add(metadataInput)
                    metadataAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metadataInput)
                }
            }

            guard reader.startReading(), writer.startWriting() else {
                return nil
            }
            writer.startSession(atSourceTime: .zero)

            if let metadataAdaptor {
                let stillItem = AVMutableMetadataItem()
                stillItem.key = MotionExportLogic.quickTimeStillImageTimeKey as NSString
                stillItem.keySpace = .quickTimeMetadata
                stillItem.value = NSNumber(value: Int8(0))
                stillItem.dataType = kCMMetadataBaseDataType_SInt8 as String
                let timeRange = CMTimeRange(
                    start: .zero,
                    duration: CMTime(value: 1, timescale: 30)
                )
                let group = AVTimedMetadataGroup(items: [stillItem], timeRange: timeRange)
                metadataAdaptor.append(group)
                metadataAdaptor.assetWriterInput.markAsFinished()
            }

            let pumpSucceeded: Bool = await withCheckedContinuation { continuation in
                let queue = DispatchQueue(label: "app.linkpoint.livephoto.remux", qos: .userInitiated)
                writerInput.requestMediaDataWhenReady(on: queue) {
                    while writerInput.isReadyForMoreMediaData {
                        if let sample = readerOutput.copyNextSampleBuffer() {
                            if !writerInput.append(sample) {
                                writerInput.markAsFinished()
                                continuation.resume(returning: false)
                                return
                            }
                        } else {
                            writerInput.markAsFinished()
                            continuation.resume(returning: reader.status == .completed)
                            return
                        }
                    }
                }
            }

            guard pumpSucceeded else {
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: outputURL)
                return nil
            }

            await writer.finishWriting()
            guard writer.status == .completed else {
                try? FileManager.default.removeItem(at: outputURL)
                return nil
            }
            return outputURL
        }

        /// Packages a still JPEG and trailing MP4 into a native Apple Live Photo payload
        /// with a shared asset identifier UUID.
        static func packageLivePhoto(
            jpegData: Data,
            mp4URL: URL
        ) async -> LivePhotoExportPayload? {
            let assetId = MotionExportLogic.makeLivePhotoContentIdentifier()
            guard let taggedJpeg = injectLivePhotoIdentifier(
                intoJpegData: jpegData,
                assetIdentifier: assetId
            ), let pairedMovURL = await createLivePhotoPairedVideo(
                fromMp4URL: mp4URL,
                assetIdentifier: assetId
            ) else {
                return nil
            }
            return LivePhotoExportPayload(
                photoData: taggedJpeg,
                pairedVideoURL: pairedMovURL,
                assetIdentifier: assetId
            )
        }

        /// Exports a bounded animated image loop via `ImageIO` from a trailing MP4 clip,
        /// strictly capped at `1280×720`, `15 fps`, `3000 ms`, and `5 MiB` (matching
        /// `Linkpoint-Android`'s `AnimatedWebpEncoder` ceilings).
        static func exportBoundedAnimatedLoop(
            fromMp4URL mp4URL: URL,
            maxBytes: Int = MotionExportLogic.animatedMaxOutputBytes
        ) async -> Data? {
            let asset = AVURLAsset(url: mp4URL)
            guard let durationTime = try? await asset.load(.duration),
                  let videoTrack = try? await asset.loadTracks(withMediaType: .video).first,
                  let naturalSize = try? await videoTrack.load(.naturalSize) else {
                return nil
            }

            let sourceDurationMs = Int64(max(CMTimeGetSeconds(durationTime) * 1000.0, 1.0))
            let boundedDims = MotionExportLogic.computeBoundedAnimatedDimensions(
                srcWidth: Int(abs(naturalSize.width)),
                srcHeight: Int(abs(naturalSize.height))
            )
            let timestampsMs = MotionExportLogic.selectAnimatedSampleTimestampsMs(
                sourceDurationMs: sourceDurationMs,
                targetFps: MotionExportLogic.animatedMaxFps,
                maxDurationMs: MotionExportLogic.animatedMaxDurationMs,
                maxFrameCount: MotionExportLogic.animatedMaxFrameCount
            )

            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: boundedDims.width, height: boundedDims.height)
            generator.requestedTimeToleranceBefore = CMTime(value: 33, timescale: 1000)
            generator.requestedTimeToleranceAfter = CMTime(value: 33, timescale: 1000)

            var frames: [CGImage] = []
            for tsMs in timestampsMs {
                let time = CMTime(value: tsMs, timescale: 1000)
                if let result = try? await generator.image(at: time) {
                    frames.append(result.image)
                }
            }
            guard !frames.isEmpty else { return nil }

            let clampedDurationMs = min(sourceDurationMs, MotionExportLogic.animatedMaxDurationMs)
            return encodeBoundedAnimatedImage(
                frames: frames,
                totalDurationMs: clampedDurationMs,
                maxBytes: maxBytes
            )
        }

        /// Encodes a sequence of `CGImage` frames into a looping animated image via
        /// `ImageIO` (`UTType.webP` with fallback to `UTType.png` APNG), stepping down
        /// compression quality and thinning frames if needed to stay under `maxBytes` (5 MiB).
        static func encodeBoundedAnimatedImage(
            frames: [CGImage],
            totalDurationMs: Int64,
            maxBytes: Int = MotionExportLogic.animatedMaxOutputBytes
        ) -> Data? {
            guard !frames.isEmpty else { return nil }
            let destinationType: CFString = UTType.webP.identifier as CFString
            let fallbackType: CFString = UTType.png.identifier as CFString

            var activeFrames = Array(frames.prefix(MotionExportLogic.animatedMaxFrameCount))
            while !activeFrames.isEmpty {
                let delaySeconds = MotionExportLogic.frameDelaySeconds(
                    frameCount: activeFrames.count,
                    totalDurationMs: totalDurationMs
                )
                for quality in MotionExportLogic.animatedQualitySteps {
                    if let encoded = encodeFramesWithImageIO(
                        frames: activeFrames,
                        utType: destinationType,
                        frameDelaySeconds: delaySeconds,
                        quality: quality
                    ), encoded.count <= maxBytes {
                        return encoded
                    }
                    if let encoded = encodeFramesWithImageIO(
                        frames: activeFrames,
                        utType: fallbackType,
                        frameDelaySeconds: delaySeconds,
                        quality: quality
                    ), encoded.count <= maxBytes {
                        return encoded
                    }
                }
                if activeFrames.count <= 2 {
                    break
                }
                // Thin every other frame while preserving first and last frame.
                var thinned: [CGImage] = []
                for idx in stride(from: 0, to: activeFrames.count, by: 2) {
                    thinned.append(activeFrames[idx])
                }
                activeFrames = thinned
            }
            return nil
        }

        private static func encodeFramesWithImageIO(
            frames: [CGImage],
            utType: CFString,
            frameDelaySeconds: Double,
            quality: Double
        ) -> Data? {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                data as CFMutableData,
                utType,
                frames.count,
                nil
            ) else {
                return nil
            }

            let containerProperties: [CFString: Any]
            if utType as String == UTType.webP.identifier {
                containerProperties = [
                    kCGImagePropertyWebPDictionary: [
                        kCGImagePropertyWebPLoopCount: 0,
                    ],
                ]
            } else {
                containerProperties = [
                    kCGImagePropertyPNGDictionary: [
                        kCGImagePropertyAPNGLoopCount: 0,
                    ],
                ]
            }
            CGImageDestinationSetProperties(destination, containerProperties as CFDictionary)

            let frameProperties: [CFString: Any]
            if utType as String == UTType.webP.identifier {
                frameProperties = [
                    kCGImageDestinationLossyCompressionQuality: quality,
                    kCGImagePropertyWebPDictionary: [
                        kCGImagePropertyWebPDelayTime: frameDelaySeconds,
                    ],
                ]
            } else {
                frameProperties = [
                    kCGImagePropertyPNGDictionary: [
                        kCGImagePropertyAPNGDelayTime: frameDelaySeconds,
                    ],
                ]
            }

            for frame in frames {
                CGImageDestinationAddImage(destination, frame, frameProperties as CFDictionary)
            }
            guard CGImageDestinationFinalize(destination) else { return nil }
            return data as Data
        }
    }

    // MARK: - Hardware VideoToolbox H.264 Encoder & GOP Replay Coordinator

    @MainActor
    @Observable
    final class ViewportVideoRecorder {
        private(set) var state: VideoRecordingState = .idle
        private(set) var selectedResolution: VideoResolutionPreset = .hd720p
        private(set) var selectedFps: Int = 30
        private(set) var replayWindowSeconds: Int = VideoRecordingPolicy.defaultReplayWindowSeconds
        private(set) var elapsedDurationMs: Int64 = 0
        private(set) var encodedFrameCount: Int64 = 0
        private(set) var replayBufferedDurationMs: Int64 = 0
        private(set) var replayBufferBytes: Int64 = 0
        private(set) var isSavingReplay: Bool = false
        private(set) var lastSavedClip: SavedVideoClipInfo?
        private(set) var statusMessage: String?
        private(set) var errorMessage: String?

        @ObservationIgnored var consentOptedOutProvider: (() -> Set<Int64>)?
        @ObservationIgnored var consentMutedProvider: (() -> Set<Int64>)?
        @ObservationIgnored var graphicsPresetLevelProvider: (() -> Int)?
        @ObservationIgnored var onClipFinalized: ((SavedVideoClipInfo?, String?) -> Void)?

        @ObservationIgnored private let encoderQueue = DispatchQueue(
            label: "app.linkpoint.video.encoder",
            qos: .userInitiated
        )
        @ObservationIgnored private let muxQueue = DispatchQueue(
            label: "app.linkpoint.video.replaymux",
            qos: .utility
        )
        @ObservationIgnored private var compressionSession: VTCompressionSession?
        @ObservationIgnored private var assetWriter: AVAssetWriter?
        @ObservationIgnored private var videoWriterInput: AVAssetWriterInput?
        @ObservationIgnored private var activeOutputURL: URL?
        @ObservationIgnored private var activeResolution: VideoResolutionPreset = .hd720p
        @ObservationIgnored private var activeBitrateBps: Int = 0
        @ObservationIgnored private var activeMaxDurationMs: Int64 = VideoRecordingPolicy.fullMaxDurationMs
        @ObservationIgnored private var activeFps: Int = 30
        @ObservationIgnored private var recordingStartTimestampNs: UInt64?
        @ObservationIgnored private var framePacer = VideoFramePacer(targetFps: 30)
        @ObservationIgnored private var replayBuffer = GopReplayRingBuffer()
        @ObservationIgnored private var latestVideoFormatDescription: CMVideoFormatDescription?
        @ObservationIgnored private var writerSessionStarted = false
        @ObservationIgnored private var activeEncodingMode: EncodingMode = .none
        @ObservationIgnored private var lastPolicyAuditNs: UInt64 = 0

        private enum EncodingMode {
            case none
            case liveRecording
            case armedReplay
        }

        var isRecording: Bool {
            state == .recording
        }

        var isReplayArmed: Bool {
            state == .armedReplay
        }

        func setResolution(_ preset: VideoResolutionPreset) {
            let tier = DeviceTierPolicy.classify(.current())
            selectedResolution = VideoResolutionPreset.clampForTier(preset, tier: tier)
        }

        func setFps(_ fps: Int) {
            guard VideoRecordingPolicy.supportedFrameRates.contains(fps) else { return }
            selectedFps = min(fps, selectedResolution.maxFps)
        }

        func setReplayWindowSeconds(_ seconds: Int) {
            let decision = currentReplayDecision()
            replayWindowSeconds = decision.clampWindowSeconds(seconds)
        }

        // MARK: - Live Viewport / Director Recording

        @discardableResult
        func startLiveRecording(
            resolution: VideoResolutionPreset? = nil,
            fps: Int? = nil
        ) -> Bool {
            if state == .armedReplay {
                disarmInstantReplay(reason: .userStopped)
            }
            guard state == .idle || state == .error else { return false }

            let decision = currentRecordingDecision()
            guard decision.allowed else {
                errorMessage = decision.blockReason?.statusMessage ?? "Video recording is currently unavailable."
                state = .error
                return false
            }

            let requestedPreset = resolution ?? selectedResolution
            let effectivePreset = decision.resolvePreset(requestedPreset)
            let requestedFps = fps ?? selectedFps
            let effectiveFps = min(
                VideoRecordingPolicy.supportedFrameRates.contains(requestedFps) ? requestedFps : 30,
                effectivePreset.maxFps
            )
            let effectiveBitrate = decision.resolveBitrateBps(for: effectivePreset)

            let outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("Linkpoint_Video_\(Int(Date().timeIntervalSince1970)).mp4")
            try? FileManager.default.removeItem(at: outputURL)

            guard let writer = try? AVAssetWriter(outputURL: outputURL, fileType: .mp4) else {
                errorMessage = "Unable to create MP4 writer."
                state = .error
                return false
            }

            state = .starting
            errorMessage = nil
            statusMessage = nil
            elapsedDurationMs = 0
            encodedFrameCount = 0
            recordingStartTimestampNs = nil
            framePacer = VideoFramePacer(targetFps: effectiveFps)
            activeResolution = effectivePreset
            activeBitrateBps = effectiveBitrate
            activeMaxDurationMs = decision.maxDurationMs
            activeFps = effectiveFps
            activeOutputURL = outputURL
            assetWriter = writer
            videoWriterInput = nil
            writerSessionStarted = false
            activeEncodingMode = .liveRecording

            guard createCompressionSession(
                width: effectivePreset.width,
                height: effectivePreset.height,
                fps: effectiveFps,
                bitrateBps: effectiveBitrate
            ) else {
                assetWriter = nil
                activeOutputURL = nil
                activeEncodingMode = .none
                errorMessage = "Unable to initialize VideoToolbox H.264 encoder."
                state = .error
                return false
            }

            state = .recording
            statusMessage = "Recording \(effectivePreset.label) @ \(effectiveFps) fps"
            return true
        }

        func stopLiveRecording(reason: VideoStopReason = .userStopped) {
            guard state == .recording || state == .starting else { return }
            state = .stopping
            let outputURL = activeOutputURL
            let resolution = activeResolution
            let fps = activeFps
            let durationMs = elapsedDurationMs
            let session = compressionSession
            compressionSession = nil
            activeEncodingMode = .none

            encoderQueue.async { [weak self] in
                if let session {
                    VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
                    VTCompressionSessionInvalidate(session)
                }

                guard let self else { return }
                let writer = self.assetWriter
                let input = self.videoWriterInput
                let started = self.writerSessionStarted
                self.assetWriter = nil
                self.videoWriterInput = nil
                self.writerSessionStarted = false
                self.activeOutputURL = nil

                if let writer, started {
                    input?.markAsFinished()
                    let group = DispatchGroup()
                    group.enter()
                    writer.finishWriting {
                        group.leave()
                    }
                    group.wait()

                    let succeeded = writer.status == .completed
                    let writerError = writer.error?.localizedDescription
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if succeeded, let outputURL {
                            let clip = SavedVideoClipInfo(
                                fileURL: outputURL,
                                displayName: outputURL.lastPathComponent,
                                durationMs: durationMs,
                                resolution: resolution,
                                fps: fps
                            )
                            self.lastSavedClip = clip
                            self.statusMessage = self.stopStatusMessage(for: reason, clip: clip)
                            self.errorMessage = nil
                            self.state = .idle
                            self.onClipFinalized?(clip, nil)
                        } else {
                            if let outputURL {
                                try? FileManager.default.removeItem(at: outputURL)
                            }
                            let msg = writerError ?? "Failed to finalize MP4 recording."
                            self.errorMessage = msg
                            self.state = .error
                            self.onClipFinalized?(nil, msg)
                        }
                    }
                } else {
                    writer?.cancelWriting()
                    if let outputURL {
                        try? FileManager.default.removeItem(at: outputURL)
                    }
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.state = .idle
                        self.statusMessage = "Recording cancelled before first frame."
                        self.onClipFinalized?(nil, nil)
                    }
                }
            }
        }

        // MARK: - Instant Replay (GOP Ring Buffer)

        @discardableResult
        func armInstantReplay(
            resolution: VideoResolutionPreset? = nil,
            windowSeconds: Int? = nil
        ) -> Bool {
            guard state == .idle || state == .error else { return false }

            let decision = currentReplayDecision()
            guard decision.allowed else {
                errorMessage = decision.blockReason?.statusMessage ?? "Instant Replay is currently unavailable."
                state = .error
                return false
            }

            let requestedPreset = resolution ?? selectedResolution
            let effectivePreset = decision.resolvePreset(requestedPreset)
            let effectiveBitrate = decision.resolveBitrateBps(for: effectivePreset.policyCap)
            let effectiveWindow = decision.clampWindowSeconds(windowSeconds ?? replayWindowSeconds)
            let effectiveFps = min(30, effectivePreset.maxFps)

            replayWindowSeconds = effectiveWindow
            replayBuffer = GopReplayRingBuffer(
                windowSeconds: effectiveWindow,
                maxBytes: decision.maxBufferBytes
            )
            latestVideoFormatDescription = nil
            replayBufferedDurationMs = 0
            replayBufferBytes = 0
            activeResolution = effectivePreset
            activeBitrateBps = effectiveBitrate
            activeFps = effectiveFps
            recordingStartTimestampNs = nil
            framePacer = VideoFramePacer(targetFps: effectiveFps)
            activeEncodingMode = .armedReplay
            errorMessage = nil

            guard createCompressionSession(
                width: effectivePreset.width,
                height: effectivePreset.height,
                fps: effectiveFps,
                bitrateBps: effectiveBitrate
            ) else {
                activeEncodingMode = .none
                errorMessage = "Unable to initialize VideoToolbox encoder for Instant Replay."
                state = .error
                return false
            }

            state = .armedReplay
            statusMessage = "Instant Replay armed (\(effectiveWindow)s, \(effectivePreset.label))"
            return true
        }

        func disarmInstantReplay(reason: VideoStopReason = .userStopped) {
            guard state == .armedReplay else { return }
            let session = compressionSession
            compressionSession = nil
            activeEncodingMode = .none
            state = .idle

            encoderQueue.async { [weak self] in
                if let session {
                    VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
                    VTCompressionSessionInvalidate(session)
                }
                self?.replayBuffer.clear()
                self?.latestVideoFormatDescription = nil
            }

            replayBufferedDurationMs = 0
            replayBufferBytes = 0
            switch reason {
            case .severeThermal, .powerOrThermalPolicy:
                statusMessage = "Instant Replay disarmed due to thermal or power limits."
            case .lowStorage:
                statusMessage = "Instant Replay disarmed due to low storage."
            case .backgrounded:
                statusMessage = "Instant Replay paused when app entered background."
            default:
                statusMessage = "Instant Replay disarmed."
            }
        }

        /// Non-destructively extracts a trailing MP4 clip (full 10s–30s replay window
        /// when `trailingDurationMs == nil`, or a 1s–3s micro-video payload when specified)
        /// on a background queue without stopping or clearing the armed GOP ring buffer.
        func extractTrailingReplayMp4(
            trailingDurationMs: Int64? = nil
        ) async -> SavedVideoClipInfo? {
            guard state == .armedReplay else { return nil }
            let snapshot: ReplayBufferSnapshot
            if let trailingDurationMs {
                let clampedMs = MotionExportLogic.clampMicroVideoDurationMs(trailingDurationMs)
                snapshot = replayBuffer.snapshotTrailingRebased(trailingDurationMs: clampedMs)
            } else {
                snapshot = replayBuffer.snapshotRebased()
            }

            guard !snapshot.isEmpty, let formatDesc = latestVideoFormatDescription else {
                return nil
            }

            isSavingReplay = true
            defer { isSavingReplay = false }

            let resolution = activeResolution
            let fps = activeFps
            let outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("Linkpoint_Replay_\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(6)).mp4")

            let muxedURL: URL? = await withCheckedContinuation { continuation in
                muxQueue.async {
                    let result = Self.muxReplaySnapshotToMp4(
                        snapshot: snapshot,
                        formatDescription: formatDesc,
                        outputURL: outputURL
                    )
                    continuation.resume(returning: result)
                }
            }

            guard let muxedURL else {
                errorMessage = "Failed to mux Instant Replay MP4."
                return nil
            }

            let clip = SavedVideoClipInfo(
                fileURL: muxedURL,
                displayName: muxedURL.lastPathComponent,
                durationMs: snapshot.durationMs,
                resolution: resolution,
                fps: fps
            )
            if trailingDurationMs == nil {
                lastSavedClip = clip
                statusMessage = "Saved Instant Replay (\(max(snapshot.durationMs / 1000, 1))s)"
            }
            return clip
        }

        // MARK: - Per-Frame Zero-Copy Capture Hook

        /// Called from `FilamentWorldRenderEngine.renderFrame` on the main thread.
        /// Renders a zero-copy IOSurface-backed `CVPixelBuffer` and submits it to
        /// `VTCompressionSession` when paced and allowed by policy.
        func captureFrameIfDue(
            engine: FilamentWorldRenderEngine,
            frameTimestampNs: UInt64
        ) {
            guard state == .recording || state == .armedReplay else { return }

            // Audit thermal, power, storage, and duration policy at ~1 Hz.
            if lastPolicyAuditNs == 0 || frameTimestampNs >= lastPolicyAuditNs + 1_000_000_000 {
                lastPolicyAuditNs = frameTimestampNs
                if auditActivePolicyAndStopIfNeeded(nowNs: frameTimestampNs) {
                    return
                }
            }

            guard framePacer.shouldCaptureFrame(atTimestampNs: frameTimestampNs) else {
                return
            }

            if recordingStartTimestampNs == nil {
                recordingStartTimestampNs = frameTimestampNs
            }
            let originNs = recordingStartTimestampNs ?? frameTimestampNs
            let relativeNs = frameTimestampNs >= originNs ? (frameTimestampNs - originNs) : 0
            elapsedDurationMs = Int64(relativeNs / 1_000_000)

            let optedOutIds = consentOptedOutProvider?() ?? []
            let mutedIds = consentMutedProvider?() ?? []
            guard let pixelBuffer = engine.renderVideoFrame(
                width: activeResolution.width,
                height: activeResolution.height,
                optedOutAvatarLocalIds: optedOutIds,
                mutedAvatarLocalIds: mutedIds,
                includeHuds: false
            ) else {
                return
            }

            let pts = CMTime(value: Int64(relativeNs / 1_000), timescale: 1_000_000)
            let duration = CMTime(value: 1, timescale: CMTimeScale(max(activeFps, 1)))
            submitPixelBuffer(pixelBuffer, pts: pts, duration: duration)

            encodedFrameCount = framePacer.capturedFrameCount
            if state == .armedReplay {
                replayBufferedDurationMs = replayBuffer.bufferedDurationMs
                replayBufferBytes = replayBuffer.totalBytes
            }
        }

        /// Handles `scenePhase` transitions so GPU encoding stops cleanly before iOS
        /// suspends background Metal execution.
        func handleScenePhaseChanged(isActive: Bool) {
            guard !isActive else { return }
            if state == .recording || state == .starting {
                stopLiveRecording(reason: .backgrounded)
            } else if state == .armedReplay {
                disarmInstantReplay(reason: .backgrounded)
            }
        }

        /// Saves a finalized MP4 file to Apple Photos using add-only authorization,
        /// returning `true` on success or `false` when the caller should present a Share Sheet.
        static func saveVideoToPhotos(fileURL: URL) async -> Result<Void, Error> {
            let authStatus = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard authStatus == .authorized || authStatus == .limited else {
                return .failure(
                    NSError(
                        domain: "app.linkpoint.video",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "Photos library access denied."]
                    )
                )
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    let request = PHAssetCreationRequest.forAsset()
                    let options = PHAssetResourceCreationOptions()
                    options.originalFilename = fileURL.lastPathComponent
                    options.uniformTypeIdentifier = UTType.mpeg4Movie.identifier
                    request.addResource(with: .video, fileURL: fileURL, options: options)
                }
                return .success(())
            } catch {
                return .failure(error)
            }
        }

        // MARK: - Private Policy & Hardware Encoder Helpers

        private func currentRecordingDecision() -> VideoRecordingDecision {
            let tier = DeviceTierPolicy.classify(.current())
            let presetLevel = graphicsPresetLevelProvider?() ?? 2
            let thermalState = ProcessInfo.processInfo.thermalState
            let thermal = VideoThermalLevel.from(thermalState)
            let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            let budget: VideoBudgetTier = lowPower ? .balanced : .full
            let powerLoad = VideoPowerLoadSnapshot(
                batterySaverEnabled: lowPower,
                thermalThrottling: thermal == .throttling,
                conserveMode: false,
                gpuOverloaded: false
            )
            return VideoRecordingPolicy.evaluate(
                deviceTier: tier,
                graphicsPresetLevel: presetLevel,
                powerLoad: powerLoad,
                thermalLevel: thermal,
                budgetTier: budget,
                availableStorageBytes: currentAvailableStorageBytes()
            )
        }

        private func currentReplayDecision() -> ReplayBufferDecision {
            let tier = DeviceTierPolicy.classify(.current())
            let presetLevel = graphicsPresetLevelProvider?() ?? 2
            let thermalState = ProcessInfo.processInfo.thermalState
            let thermal = VideoThermalLevel.from(thermalState)
            let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            let budget: VideoBudgetTier = lowPower ? .balanced : .full
            let powerLoad = VideoPowerLoadSnapshot(
                batterySaverEnabled: lowPower,
                thermalThrottling: thermal == .throttling,
                conserveMode: false,
                gpuOverloaded: false
            )
            return VideoRecordingPolicy.evaluateReplay(
                deviceTier: tier,
                graphicsPresetLevel: presetLevel,
                powerLoad: powerLoad,
                thermalLevel: thermal,
                budgetTier: budget,
                availableStorageBytes: currentAvailableStorageBytes()
            )
        }

        private func auditActivePolicyAndStopIfNeeded(nowNs: UInt64) -> Bool {
            let thermalState = ProcessInfo.processInfo.thermalState
            let isSevere = VideoThermalLevel.isSevere(thermalState)
            let storage = currentAvailableStorageBytes()

            if state == .recording {
                let decision = currentRecordingDecision()
                let originNs = recordingStartTimestampNs ?? nowNs
                let elapsedMs = nowNs >= originNs ? Int64((nowNs - originNs) / 1_000_000) : 0
                if let trigger = VideoRecordingPolicy.evaluateActiveStopReason(
                    decision: decision,
                    activeMaxDurationMs: activeMaxDurationMs,
                    elapsedMs: elapsedMs,
                    availableStorageBytes: storage,
                    isSevereThermal: isSevere,
                    activeResolution: activeResolution.policyCap,
                    activeBitrateBps: activeBitrateBps
                ) {
                    stopLiveRecording(reason: mapStopTrigger(trigger))
                    return true
                }
            } else if state == .armedReplay {
                let decision = currentReplayDecision()
                if let trigger = VideoRecordingPolicy.evaluateActiveReplayDisarmReason(
                    decision: decision,
                    availableStorageBytes: storage,
                    isSevereThermal: isSevere,
                    activeResolution: activeResolution.policyCap,
                    activeBitrateBps: activeBitrateBps,
                    activeBufferMaxBytes: replayBuffer.maxBytes
                ) {
                    disarmInstantReplay(reason: mapStopTrigger(trigger))
                    return true
                }
            }
            return false
        }

        private func mapStopTrigger(_ trigger: VideoPolicyStopTrigger) -> VideoStopReason {
            switch trigger {
            case .severeThermal:
                return .severeThermal
            case .powerOrThermalPolicy:
                return .powerOrThermalPolicy
            case .lowStorage:
                return .lowStorage
            case .durationLimit:
                return .durationLimit
            }
        }

        private func stopStatusMessage(for reason: VideoStopReason, clip: SavedVideoClipInfo) -> String {
            let seconds = max(clip.durationMs / 1000, 1)
            switch reason {
            case .durationLimit, .maxDurationReached:
                return "Reached clip limit — saved \(clip.resolution.label) (\(seconds)s)."
            case .severeThermal, .powerOrThermalPolicy:
                return "Stopped for thermal/power safety — saved \(clip.resolution.label) (\(seconds)s)."
            case .lowStorage:
                return "Stopped for low storage — saved \(clip.resolution.label) (\(seconds)s)."
            case .backgrounded:
                return "Finalized recording in background — saved \(clip.resolution.label) (\(seconds)s)."
            default:
                return "Recorded \(clip.resolution.label) @ \(clip.fps) fps (\(seconds)s)."
            }
        }

        private func currentAvailableStorageBytes() -> Int64? {
            let url = FileManager.default.temporaryDirectory
            guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
                  let capacity = values.volumeAvailableCapacityForImportantUsage else {
                return nil
            }
            return capacity
        }

        private func createCompressionSession(
            width: Int,
            height: Int,
            fps: Int,
            bitrateBps: Int
        ) -> Bool {
            var sessionOut: VTCompressionSession?
            let refcon = Unmanaged.passUnretained(self).toOpaque()
            let callback: VTCompressionOutputCallback = { outputCallbackRefCon, _, status, _, sampleBuffer in
                guard status == noErr,
                      let sampleBuffer,
                      let outputCallbackRefCon else {
                    return
                }
                let recorder = Unmanaged<ViewportVideoRecorder>.fromOpaque(outputCallbackRefCon).takeUnretainedValue()
                recorder.handleEncodedSampleBuffer(sampleBuffer)
            }

            let status = VTCompressionSessionCreate(
                allocator: kCFAllocatorDefault,
                width: Int32(width),
                height: Int32(height),
                codecType: kCMVideoCodecType_H264,
                encoderSpecification: nil,
                imageBufferAttributes: nil,
                compressedDataAllocator: nil,
                outputCallback: callback,
                refcon: refcon,
                compressionSessionOut: &sessionOut
            )
            guard status == noErr, let session = sessionOut else {
                return false
            }

            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
            VTSessionSetProperty(
                session,
                key: kVTCompressionPropertyKey_ProfileLevel,
                value: kVTProfileLevel_H264_High_AutoLevel
            )
            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
            VTSessionSetProperty(
                session,
                key: kVTCompressionPropertyKey_MaxKeyFrameInterval,
                value: NSNumber(value: max(fps * 2, 24))
            )
            VTSessionSetProperty(
                session,
                key: kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration,
                value: NSNumber(value: 2.0)
            )
            VTSessionSetProperty(
                session,
                key: kVTCompressionPropertyKey_AverageBitRate,
                value: NSNumber(value: max(bitrateBps, 500_000))
            )
            VTSessionSetProperty(
                session,
                key: kVTCompressionPropertyKey_ExpectedFrameRate,
                value: NSNumber(value: fps)
            )

            guard VTCompressionSessionPrepareToEncodeFrames(session) == noErr else {
                VTCompressionSessionInvalidate(session)
                return false
            }
            compressionSession = session
            return true
        }

        private func submitPixelBuffer(
            _ pixelBuffer: CVPixelBuffer,
            pts: CMTime,
            duration: CMTime
        ) {
            guard let session = compressionSession else { return }
            encoderQueue.async {
                var flagsOut = VTEncodeInfoFlags()
                VTCompressionSessionEncodeFrame(
                    session,
                    imageBuffer: pixelBuffer,
                    presentationTimeStamp: pts,
                    duration: duration,
                    frameProperties: nil,
                    sourceFrameRefcon: nil,
                    infoFlagsOut: &flagsOut
                )
            }
        }

        private nonisolated func handleEncodedSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
            guard CMSampleBufferDataIsReady(sampleBuffer) else { return }
            let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer)

            encoderQueue.async { [weak self] in
                guard let self else { return }
                if let formatDesc {
                    self.latestVideoFormatDescription = formatDesc
                }

                switch self.activeEncodingMode {
                case .none:
                    return

                case .liveRecording:
                    guard let writer = self.assetWriter else { return }
                    if self.videoWriterInput == nil, let formatDesc {
                        // Pass-through compressed H.264 input (optional follow-up audio track
                        // can be added to `writer` before `startWriting()`).
                        let input = AVAssetWriterInput(
                            mediaType: .video,
                            outputSettings: nil,
                            sourceFormatHint: formatDesc
                        )
                        input.expectsMediaDataInRealTime = true
                        if writer.canAdd(input) {
                            writer.add(input)
                            self.videoWriterInput = input
                        }
                    }
                    guard let input = self.videoWriterInput else { return }
                    if !self.writerSessionStarted {
                        guard writer.startWriting() else { return }
                        let startPts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                        writer.startSession(atSourceTime: startPts)
                        self.writerSessionStarted = true
                    }
                    if input.isReadyForMoreMediaData {
                        input.append(sampleBuffer)
                    }

                case .armedReplay:
                    guard let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
                    var lengthAtOffset = 0
                    var totalLength = 0
                    var dataPointer: UnsafeMutablePointer<Int8>?
                    let copyStatus = CMBlockBufferGetDataPointer(
                        dataBuffer,
                        atOffset: 0,
                        lengthAtOffsetOut: &lengthAtOffset,
                        totalLengthOut: &totalLength,
                        dataPointerOut: &dataPointer
                    )
                    guard copyStatus == kCMBlockBufferNoErr, totalLength > 0 else { return }
                    var bytes = Data(count: totalLength)
                    let extractStatus = bytes.withUnsafeMutableBytes { rawBuf -> OSStatus in
                        guard let base = rawBuf.baseAddress else { return kCMBlockBufferBadPointerParameterErr }
                        return CMBlockBufferCopyDataBytes(
                            dataBuffer,
                            atOffset: 0,
                            dataLength: totalLength,
                            destination: base
                        )
                    }
                    guard extractStatus == kCMBlockBufferNoErr else { return }

                    let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                    let duration = CMSampleBufferGetDuration(sampleBuffer)
                    let ptsUs = Int64(max(CMTimeGetSeconds(pts) * 1_000_000.0, 0.0))
                    let durationUs = duration.isNumeric
                        ? Int64(max(CMTimeGetSeconds(duration) * 1_000_000.0, 0.0))
                        : Int64(1_000_000 / max(self.activeFps, 1))
                    let isKeyFrame = Self.isSampleBufferKeyFrame(sampleBuffer)
                    self.replayBuffer.appendVideo(
                        bytes: bytes,
                        presentationTimeUs: ptsUs,
                        durationUs: durationUs,
                        flags: isKeyFrame ? 1 : 0,
                        isKeyFrame: isKeyFrame
                    )
                }
            }
        }

        private nonisolated static func isSampleBufferKeyFrame(_ sampleBuffer: CMSampleBuffer) -> Bool {
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[CFString: Any]],
                let first = attachments.first else {
                return true
            }
            let notSync = (first[kCMSampleAttachmentKey_NotSync] as? Bool) ?? false
            return !notSync
        }

        private nonisolated static func muxReplaySnapshotToMp4(
            snapshot: ReplayBufferSnapshot,
            formatDescription: CMVideoFormatDescription,
            outputURL: URL
        ) -> URL? {
            try? FileManager.default.removeItem(at: outputURL)
            guard let writer = try? AVAssetWriter(outputURL: outputURL, fileType: .mp4) else {
                return nil
            }
            let videoInput = AVAssetWriterInput(
                mediaType: .video,
                outputSettings: nil,
                sourceFormatHint: formatDescription
            )
            videoInput.expectsMediaDataInRealTime = false
            guard writer.canAdd(videoInput) else { return nil }
            writer.add(videoInput)

            guard writer.startWriting() else { return nil }
            writer.startSession(atSourceTime: .zero)

            for sample in snapshot.videoSamples {
                guard let cmSample = makeSampleBuffer(from: sample, formatDescription: formatDescription) else {
                    continue
                }
                while !videoInput.isReadyForMoreMediaData {
                    Thread.sleep(forTimeInterval: 0.002)
                }
                videoInput.append(cmSample)
            }

            videoInput.markAsFinished()
            let group = DispatchGroup()
            group.enter()
            writer.finishWriting {
                group.leave()
            }
            group.wait()

            guard writer.status == .completed else {
                try? FileManager.default.removeItem(at: outputURL)
                return nil
            }
            return outputURL
        }

        private nonisolated static func makeSampleBuffer(
            from sample: EncodedReplaySample,
            formatDescription: CMVideoFormatDescription
        ) -> CMSampleBuffer? {
            let count = sample.bytes.count
            guard count > 0 else { return nil }
            var blockBuffer: CMBlockBuffer?
            let allocStatus = CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault,
                memoryBlock: nil,
                blockLength: count,
                blockAllocator: kCFAllocatorDefault,
                customBlockSource: nil,
                offsetToData: 0,
                dataLength: count,
                flags: 0,
                blockBufferOut: &blockBuffer
            )
            guard allocStatus == kCMBlockBufferNoErr, let blockBuffer else { return nil }

            let replaceStatus = sample.bytes.withUnsafeBytes { rawBuf -> OSStatus in
                guard let base = rawBuf.baseAddress else { return kCMBlockBufferBadPointerParameterErr }
                return CMBlockBufferReplaceDataBytes(
                    with: base,
                    blockBuffer: blockBuffer,
                    offsetIntoDestination: 0,
                    dataLength: count
                )
            }
            guard replaceStatus == kCMBlockBufferNoErr else { return nil }

            var timing = CMSampleTimingInfo(
                duration: CMTime(value: max(sample.durationUs, 1), timescale: 1_000_000),
                presentationTimeStamp: CMTime(value: max(sample.presentationTimeUs, 0), timescale: 1_000_000),
                decodeTimeStamp: .invalid
            )
            var sampleSize = count
            var sampleBuffer: CMSampleBuffer?
            let sbStatus = CMSampleBufferCreateReady(
                allocator: kCFAllocatorDefault,
                dataBuffer: blockBuffer,
                formatDescription: formatDescription,
                sampleCount: 1,
                sampleTimingEntryCount: 1,
                sampleTimingArray: &timing,
                sampleSizeEntryCount: 1,
                sampleSizeArray: &sampleSize,
                sampleBufferOut: &sampleBuffer
            )
            guard sbStatus == noErr, let sampleBuffer else { return nil }

            if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true) {
                let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
                CFDictionarySetValue(
                    dict,
                    Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                    Unmanaged.passUnretained(sample.isKeyFrame ? kCFBooleanFalse : kCFBooleanTrue).toOpaque()
                )
            }
            return sampleBuffer
        }
    }
#endif

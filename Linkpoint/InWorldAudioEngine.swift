// Linkpoint — Dual-path AVAudioEngine in-world 3D spatial audio engine.
//
// Wires both pure-Swift spatial policies into a live AVAudioEngine graph:
//   1. System spatial path: `AVAudioEnvironmentNode` (`.HRTFHQ`) + up to
//      `HeadTrackedSpatialAudioPolicy.maxSpatialVoices` (8) `AVAudioPlayerNode`
//      voices, driven by `CMHeadphoneMotionManager` probes and the six-gate
//      AND in `HeadTrackedSpatialAudioPolicy.Status`.
//   2. Software binaural & stereo fallback path: `AVAudioSourceNode` at
//      44.1 kHz in 256-frame blocks governed by `BinauralHrtfMixerPolicy`
//      (up to 16 voices, quietest-slot stealing, stereo fallback on built-in
//      speakers).
//
// Real-time audio safety:
//   - The `AVAudioSourceNode` render callback performs ZERO heap allocations,
//     ZERO Swift ARC traffic, and ZERO blocking locks.
//   - All 16 voice DSP states and their 64-float delay rings are pre-allocated
//     in contiguous C-style `UnsafeMutablePointer` storage at `init`.
//   - Control-thread updates publish into the render state via
//     `os_unfair_lock_trylock`; if contended, the audio callback renders the
//     previous snapshot without waiting.
//   - WebRTC voice (`IosWebRtcVoiceEngine`) is never rerouted by this engine
//     (`HeadTrackedSpatialAudioPolicy.voiceRerouted == false`).
//
// Excluded from SwiftPM `LinkpointCore` in `Package.swift` (uses `AVFAudio` /
// `CoreMotion`), compiled in `Linkpoint.xcodeproj`.

#if canImport(AVFAudio)
    import AVFAudio
#endif
#if canImport(CoreMotion) && !os(macOS)
    import CoreMotion
#endif
import Foundation
import os

#if canImport(AVFAudio)

    // MARK: - Real-time Zero-Allocation Binaural DSP State

    /// C-layout voice slot rendered inside the `AVAudioSourceNode` callback.
    /// Contains zero Swift reference types, zero Arrays, and zero ARC fields.
    private struct RealtimeBinauralSlot {
        var active: Bool = false
        var channelId: Int32 = 0
        var looping: Bool = false
        var stereoFallback: Bool = false
        var pcmPointer: UnsafePointer<Float>?
        var pcmCount: Int32 = 0
        var readCursor: Int32 = 0
        var tailRemaining: Int32 = 0
        var targetGain: Float = 0
        var currentGain: Float = 0
        var stereoLeftGain: Float = 1
        var stereoRightGain: Float = 1
        var delayLeft: Float = 0
        var delayRight: Float = 0
        var coeffs: BinauralHrtfMixerPolicy.Coefficients = BinauralHrtfMixerPolicy.coefficients(
            azimuthRad: 0,
            elevationRad: 0,
            distanceMeters: 1
        )
        var writeIndex: Int32 = 0
        var hsX1L: Float = 0
        var hsY1L: Float = 0
        var hsX1R: Float = 0
        var hsY1R: Float = 0
        var pX1L: Float = 0
        var pX2L: Float = 0
        var pY1L: Float = 0
        var pY2L: Float = 0
        var pX1R: Float = 0
        var pX2R: Float = 0
        var pY1R: Float = 0
        var pY2R: Float = 0
    }

    /// Pre-allocated unmanaged render context accessed by the real-time
    /// `AVAudioSourceNode` callback without ARC or heap allocations.
    private final class RealtimeBinauralRenderContext {
        let maxSlots: Int
        let ringSize: Int
        let maxScratchFrames: Int
        let lockPtr: UnsafeMutablePointer<os_unfair_lock>
        let slots: UnsafeMutablePointer<RealtimeBinauralSlot>
        /// Contiguous `maxSlots * ringSize` delay ring storage.
        let delayRings: UnsafeMutablePointer<Float>
        /// Interleaved L/R scratch buffer (`maxScratchFrames * 2` floats).
        let scratchMix: UnsafeMutablePointer<Float>
        var suspended: Bool = false
        var masterVolumeScale: Float = 1.0
        var renderGeneration: UInt64 = 0

        init(
            maxSlots: Int = BinauralHrtfMixerPolicy.maxSources,
            ringSize: Int = BinauralHrtfMixerPolicy.delayRingSize,
            maxScratchFrames: Int = 4096
        ) {
            self.maxSlots = maxSlots
            self.ringSize = ringSize
            self.maxScratchFrames = maxScratchFrames

            self.lockPtr = .allocate(capacity: 1)
            self.lockPtr.initialize(to: os_unfair_lock())

            self.slots = .allocate(capacity: maxSlots)
            self.slots.initialize(repeating: RealtimeBinauralSlot(), count: maxSlots)

            self.delayRings = .allocate(capacity: maxSlots * ringSize)
            self.delayRings.initialize(repeating: 0, count: maxSlots * ringSize)

            self.scratchMix = .allocate(capacity: maxScratchFrames * 2)
            self.scratchMix.initialize(repeating: 0, count: maxScratchFrames * 2)
        }

        deinit {
            lockPtr.deinitialize(count: 1)
            lockPtr.deallocate()
            slots.deinitialize(count: maxSlots)
            slots.deallocate()
            delayRings.deinitialize(count: maxSlots * ringSize)
            delayRings.deallocate()
            scratchMix.deinitialize(count: maxScratchFrames * 2)
            scratchMix.deallocate()
        }

        func clearRingLocked(slotIndex: Int) {
            let base = slotIndex * ringSize
            for i in 0 ..< ringSize {
                delayRings[base + i] = 0
            }
        }
    }

    /// Real-time render function executed on CoreAudio's IO thread.
    /// Zero allocations, zero ARC traffic, zero blocking locks.
    @inline(__always)
    private func renderRealtimeBinauralBlock(
        contextPtr: UnsafeMutablePointer<RealtimeBinauralRenderContext>,
        frameCount: Int,
        outLeft: UnsafeMutablePointer<Float>,
        outRight: UnsafeMutablePointer<Float>?
    ) {
        // Zero outputs immediately so early exits produce clean silence.
        for i in 0 ..< frameCount {
            outLeft[i] = 0
            outRight?[i] = 0
        }

        let ctx = contextPtr.pointee
        guard os_unfair_lock_trylock(ctx.lockPtr) else {
            return
        }
        defer { os_unfair_lock_unlock(ctx.lockPtr) }

        ctx.renderGeneration &+= 1
        if ctx.suspended || ctx.masterVolumeScale <= 0 {
            return
        }

        let framesToRender = min(frameCount, ctx.maxScratchFrames)
        let blockSize = BinauralHrtfMixerPolicy.blockFrames
        let mask = Int32(ctx.ringSize - 1)
        let masterScale = ctx.masterVolumeScale

        var offset = 0
        while offset < framesToRender {
            let chunk = min(blockSize, framesToRender - offset)
            let mixCount = chunk * 2
            for i in 0 ..< mixCount {
                ctx.scratchMix[i] = 0
            }

            for slotIdx in 0 ..< ctx.maxSlots {
                if !ctx.slots[slotIdx].active { continue }
                renderSingleRealtimeSlot(
                    slot: &ctx.slots[slotIdx],
                    ringBase: ctx.delayRings.advanced(by: slotIdx * ctx.ringSize),
                    mask: mask,
                    frames: chunk,
                    scratchMix: ctx.scratchMix
                )
            }

            for i in 0 ..< chunk {
                let l = BinauralHrtfMixerPolicy.softLimit(ctx.scratchMix[i * 2] * masterScale)
                let r = BinauralHrtfMixerPolicy.softLimit(ctx.scratchMix[i * 2 + 1] * masterScale)
                outLeft[offset + i] = l
                outRight?[offset + i] = r
            }
            offset += chunk
        }
    }

    @inline(__always)
    private func renderSingleRealtimeSlot(
        slot: inout RealtimeBinauralSlot,
        ringBase: UnsafeMutablePointer<Float>,
        mask: Int32,
        frames: Int,
        scratchMix: UnsafeMutablePointer<Float>
    ) {
        guard let pcm = slot.pcmPointer, slot.pcmCount > 0 else {
            slot.active = false
            return
        }

        let goal = BinauralHrtfMixerPolicy.clamped01(slot.targetGain)
        let invFrames = 1.0 / Float(frames)
        var gain = slot.currentGain
        let gainStep = (goal - gain) * invFrames

        if slot.stereoFallback {
            let lGain = slot.stereoLeftGain
            let rGain = slot.stereoRightGain
            for i in 0 ..< frames {
                let sample: Float
                if slot.readCursor < slot.pcmCount {
                    let raw = pcm[Int(slot.readCursor)]
                    sample = raw.isFinite ? min(1, max(-1, raw)) : 0
                    slot.readCursor += 1
                    if slot.readCursor >= slot.pcmCount && slot.looping {
                        slot.readCursor = 0
                    }
                } else {
                    slot.active = false
                    break
                }
                gain += gainStep
                let scaled = sample * gain
                scratchMix[i * 2] += scaled * lGain
                scratchMix[i * 2 + 1] += scaled * rGain
            }
            slot.currentGain = goal
            return
        }

        let c = slot.coeffs
        var dL = slot.delayLeft
        var dR = slot.delayRight
        let stepL = (c.delayLeft - dL) * invFrames
        let stepR = (c.delayRight - dR) * invFrames

        for i in 0 ..< frames {
            let sample: Float
            if slot.readCursor < slot.pcmCount {
                let raw = pcm[Int(slot.readCursor)]
                sample = raw.isFinite ? min(1, max(-1, raw)) : 0
                slot.readCursor += 1
                if slot.readCursor >= slot.pcmCount && slot.looping {
                    slot.readCursor = 0
                }
            } else if slot.tailRemaining > 0 {
                sample = 0
                slot.tailRemaining -= 1
            } else {
                slot.active = false
                break
            }

            gain += gainStep
            dL += stepL
            dR += stepR

            let wi = slot.writeIndex
            ringBase[Int(wi)] = sample * gain * c.rearGain

            let delayedL = readInterpolatedDelay(
                ringBase: ringBase,
                writeIndex: wi,
                delay: dL,
                mask: mask
            )
            let delayedR = readInterpolatedDelay(
                ringBase: ringBase,
                writeIndex: wi,
                delay: dR,
                mask: mask
            )
            slot.writeIndex = (wi + 1) & mask

            let hsL = c.hsB0Left * delayedL + c.hsB1Left * slot.hsX1L - c.hsA1 * slot.hsY1L
            slot.hsX1L = delayedL
            slot.hsY1L = hsL

            let hsR = c.hsB0Right * delayedR + c.hsB1Right * slot.hsX1R - c.hsA1 * slot.hsY1R
            slot.hsX1R = delayedR
            slot.hsY1R = hsR

            let outL = c.pinnaB0 * hsL + c.pinnaB1 * slot.pX1L + c.pinnaB2 * slot.pX2L
                - c.pinnaA1 * slot.pY1L - c.pinnaA2 * slot.pY2L
            slot.pX2L = slot.pX1L
            slot.pX1L = hsL
            slot.pY2L = slot.pY1L
            slot.pY1L = outL

            let outR = c.pinnaB0 * hsR + c.pinnaB1 * slot.pX1R + c.pinnaB2 * slot.pX2R
                - c.pinnaA1 * slot.pY1R - c.pinnaA2 * slot.pY2R
            slot.pX2R = slot.pX1R
            slot.pX1R = hsR
            slot.pY2R = slot.pY1R
            slot.pY1R = outR

            scratchMix[i * 2] += BinauralHrtfMixerPolicy.finiteOrZero(outL) * c.ildLeft
            scratchMix[i * 2 + 1] += BinauralHrtfMixerPolicy.finiteOrZero(outR) * c.ildRight
        }

        slot.currentGain = goal
        slot.delayLeft = c.delayLeft
        slot.delayRight = c.delayRight
    }

    @inline(__always)
    private func readInterpolatedDelay(
        ringBase: UnsafeMutablePointer<Float>,
        writeIndex: Int32,
        delay: Float,
        mask: Int32
    ) -> Float {
        let clamped = min(Float(mask - 1), max(0, BinauralHrtfMixerPolicy.finiteOrZero(delay)))
        let whole = Int32(clamped)
        let frac = clamped - Float(whole)
        let idx0 = (writeIndex - whole) & mask
        let idx1 = (idx0 - 1) & mask
        let s0 = ringBase[Int(idx0)]
        let s1 = ringBase[Int(idx1)]
        return s0 + (s1 - s0) * frac
    }

    /// Control-thread owner of raw PCM buffers referenced by `RealtimeBinauralSlot`.
    /// Retired buffers are held until the render generation advances so the audio
    /// thread never observes a dangling pointer and never performs ARC.
    private final class PinnedPcmBuffer {
        let pointer: UnsafeMutablePointer<Float>
        let count: Int
        let avBuffer: AVAudioPCMBuffer?

        init(samples: [Float], sampleRateHz: Int) {
            self.count = samples.count
            let allocated: UnsafeMutablePointer<Float> = .allocate(capacity: max(1, samples.count))
            self.pointer = allocated
            if !samples.isEmpty {
                samples.withUnsafeBufferPointer { src in
                    if let base = src.baseAddress {
                        allocated.initialize(from: base, count: samples.count)
                    }
                }
            } else {
                allocated.initialize(to: 0)
            }
            if let format = AVAudioFormat(
                standardFormatWithSampleRate: Double(sampleRateHz),
                channels: 1
            ), let pcmBuf = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: AVAudioFrameCount(max(1, samples.count))
            ) {
                pcmBuf.frameLength = AVAudioFrameCount(samples.count)
                if let ch = pcmBuf.floatChannelData?[0], !samples.isEmpty {
                    ch.update(from: allocated, count: samples.count)
                }
                self.avBuffer = pcmBuf
            } else {
                self.avBuffer = nil
            }
        }

        deinit {
            pointer.deinitialize(count: max(1, count))
            pointer.deallocate()
        }
    }

    // MARK: - Dual-Path InWorldAudioEngine

    /// Manages in-world 3D spatial audio playback over `AVAudioEngine` with
    /// automatic switching between `.HRTFHQ` (`AVAudioEnvironmentNode`) and
    /// software binaural / stereo fallback (`AVAudioSourceNode`).
    @MainActor
    final class InWorldAudioEngine {
        private struct ActiveVoiceRecord {
            let channelId: Int
            let soundId: UUID
            let objectId: UUID
            let ownerId: UUID?
            let channel: InWorldAudioChannel
            var position: BinauralHrtfMixerPolicy.Vec3
            var baseGain: Float
            var looping: Bool
            var softwareSlotIndex: Int?
            var spatialPlayerIndex: Int?
            var pinnedBuffer: PinnedPcmBuffer
        }

        private let audioSessionCoordinator: AvAudioSessionCoordinator
        private let diskCacheProvider: () -> DiskByteCache?
        private let viewerAssetCapabilityProvider: () -> String?
        private let endpointPolicyProvider: () -> EndpointSecurityPolicy
        private let isAssetFetchAllowed: () -> Bool
        private let blacklistedSoundIdsProvider: () -> Set<UUID>
        private let objectPositionProvider: (UUID) -> BinauralHrtfMixerPolicy.Vec3?
        private let soundMetadataProvider: (UUID, UUID?) -> (ownerName: String?, objectName: String?, isAvatar: Bool)
        private let customUrlSession: URLSession?
        private let soundSessionHolder: EndpointPolicySessionHolder

        /// Exposes the active sound `URLSessionConfiguration` for unit tests.
        var soundSessionConfiguration: URLSessionConfiguration {
            customUrlSession?.configuration ?? soundSessionHolder.currentConfiguration
        }

        /// Exposes the active sound `URLSessionDelegate` for unit tests.
        var soundSessionDelegate: URLSessionDelegate? {
            customUrlSession?.delegate ?? soundSessionHolder.currentSession.delegate
        }

        let pcmCache = DecodedPcmLruCache()
        private var stagedClearTracker = StagedSoundClearPolicy.Tracker()
        private var soundRadarTracker = SoundRadarTracker()
        private var soundHistory = SoundExplorerHistoryBuffer(capacity: SoundExplorerHistoryBuffer.defaultCapacity)
        private var pendingHistoryPublishTask: Task<Void, Never>?
        private var previewingSoundId: UUID?

        /// Published whenever the six-gate `HeadTrackedSpatialAudioPolicy.Status` changes.
        var onSpatialStatusChanged: (@MainActor (HeadTrackedSpatialAudioPolicy.Status) -> Void)?
        /// Published on a 0.25s coalesced cadence when active or recent sound history changes.
        var onSoundHistoryChanged: (@MainActor ([SoundExplorerEntry]) -> Void)?

        private let engine = AVAudioEngine()
        private let environmentNode = AVAudioEnvironmentNode()
        private var spatialPlayers: [AVAudioPlayerNode] = []
        private let uiPlayerNode = AVAudioPlayerNode()
        private var softwareSourceNode: AVAudioSourceNode?
        private let renderContext: RealtimeBinauralRenderContext
        private let renderContextStorage: UnsafeMutablePointer<RealtimeBinauralRenderContext>
        private var isGraphConfigured = false

        #if canImport(CoreMotion) && !os(macOS)
            private let headMotionManager = CMHeadphoneMotionManager()
        #endif

        private var soundSettings: SoundAudioSettings = SoundAudioSettingsStore.load()
        private var mediaAudioState: MediaAudioState = .gained
        private var isForeground = true
        private var isInterrupted = false
        private var spatialStatus = HeadTrackedSpatialAudioPolicy.Status()
        private var activeBinauralMode: BinauralHrtfMixerPolicy.Mode = .stereoFallback
        private var headDeltaQuaternion: BinauralHrtfMixerPolicy.Quaternion = .identity

        private var listenerPose = WorldSoundListenerPose()

        private var listenerPosition: BinauralHrtfMixerPolicy.Vec3 {
            get { listenerPose.position }
            set { listenerPose.position = newValue }
        }

        private var listenerForward: BinauralHrtfMixerPolicy.Vec3 {
            get { listenerPose.forward }
            set { listenerPose.forward = newValue }
        }

        private var listenerUp: BinauralHrtfMixerPolicy.Vec3 {
            get { listenerPose.up }
            set { listenerPose.up = newValue }
        }

        private var nextChannelId = 1
        private var voicesByChannel: [Int: ActiveVoiceRecord] = [:]
        private var channelByObjectId: [UUID: Int] = [:]
        private var pinnedBuffersBySoundId: [UUID: PinnedPcmBuffer] = [:]
        private var retiredBuffers: [(buffer: PinnedPcmBuffer, retiredAtGen: UInt64)] = []
        private var inFlightDownloads: Set<UUID> = []
        private var crossfadeTask: Task<Void, Never>?

        private(set) var currentSpatialStatus: HeadTrackedSpatialAudioPolicy.Status {
            get { spatialStatus }
            set { spatialStatus = newValue }
        }

        var currentListenerPosition: BinauralHrtfMixerPolicy.Vec3 {
            listenerPosition
        }

        /// Session 1624: project the active spatial voices into
        /// peripheral sound-radar blips (mirror cycle 800 policy,
        /// previously unreachable). Pose/gain come from the same
        /// `computeSourcePose` the renderer uses, so a blip's
        /// intensity is the audible gain. Speaking voice
        /// participants project the same way (session 1630):
        /// `objectPositionProvider` resolves the participant's
        /// avatar scene object by full id (an avatar object's
        /// full id is its agent id), and a participant with no
        /// avatar object in the scene gets no blip rather than
        /// a guessed azimuth. Gesture
        /// channel sounds are avatar sounds (own-avatar triggers
        /// route there); labels stay empty until object names are
        /// plumbed, the ring's summary uses kind + direction.
        /// Object UUIDs currently emitting spatial sound in the region (used by Sound beacons).
        var activeSoundObjectIds: Set<UUID> {
            Set(voicesByChannel.values.filter { $0.channel.isSpatial }.map(\.objectId))
        }

        func soundRadarBlips(
            nowMs: Int64,
            mutedIds: Set<UUID>,
            enabled: Bool,
            voiceParticipants: [VoiceParticipantRow] = [],
            selfId: UUID? = nil
        ) -> [SoundRadarBlip] {
            let duckScale = Float(mediaAudioState.volumeScale)
            var sources: [SoundRadarSource] = []
            for voice in voicesByChannel.values where voice.channel.isSpatial {
                let channelScale = voice.channel.effectiveGain(
                    from: soundSettings
                ) * duckScale
                let pos = objectPositionProvider(voice.objectId) ?? voice.position
                guard let pose = BinauralHrtfMixerPolicy.computeSourcePose(
                    listenerPosition: listenerPosition,
                    listenerForward: listenerForward,
                    listenerUp: listenerUp,
                    source: pos,
                    gain: voice.baseGain,
                    masterVolume: channelScale
                ) else {
                    continue
                }
                sources.append(SoundRadarSource(
                    soundId: voice.soundId,
                    objectId: voice.objectId,
                    ownerId: voice.ownerId,
                    isAvatar: voice.channel == .gesture,
                    nonSpatial: false,
                    looping: voice.looping,
                    loudness: pose.gain,
                    azimuthRad: pose.azimuthRad,
                    elevationRad: pose.elevationRad,
                    distanceMeters: pose.distance,
                    label: ""
                ))
            }
            var voices: [SoundRadarVoice] = []
            for participant in voiceParticipants where participant.speaking {
                guard let agentId = UUID(uuidString: participant.id),
                      agentId != selfId,
                      !mutedIds.contains(agentId),
                      let pos = objectPositionProvider(agentId),
                      let pose = BinauralHrtfMixerPolicy.computeSourcePose(
                          listenerPosition: listenerPosition,
                          listenerForward: listenerForward,
                          listenerUp: listenerUp,
                          source: pos,
                          gain: SoundRadarTracker.voiceGain(
                              level: participant.level
                          ),
                          masterVolume: 1
                      )
                else {
                    continue
                }
                voices.append(SoundRadarVoice(
                    agentId: agentId,
                    speaking: participant.speaking,
                    level: participant.level,
                    poseGain: pose.gain,
                    azimuthRad: pose.azimuthRad,
                    elevationRad: pose.elevationRad,
                    distanceMeters: pose.distance,
                    label: participant.displayName
                ))
            }
            return soundRadarTracker.update(
                nowMs: nowMs,
                sources: sources,
                voices: voices,
                selfId: selfId,
                mutedIds: mutedIds,
                enabled: enabled
            )
        }

        init(
            audioSessionCoordinator: AvAudioSessionCoordinator,
            diskCacheProvider: @escaping () -> DiskByteCache? = { nil },
            viewerAssetCapabilityProvider: @escaping () -> String? = { nil },
            endpointPolicyProvider: @escaping () -> EndpointSecurityPolicy = { .publicOnly },
            isAssetFetchAllowed: @escaping () -> Bool = { true },
            blacklistedSoundIdsProvider: @escaping () -> Set<UUID> = { [] },
            objectPositionProvider: @escaping (UUID) -> BinauralHrtfMixerPolicy.Vec3? = { _ in nil },
            soundMetadataProvider: @escaping (UUID, UUID?) -> (ownerName: String?, objectName: String?, isAvatar: Bool) = { _, _ in (nil, nil, false) },
            urlSession: URLSession? = nil
        ) {
            self.audioSessionCoordinator = audioSessionCoordinator
            self.diskCacheProvider = diskCacheProvider
            self.viewerAssetCapabilityProvider = viewerAssetCapabilityProvider
            self.endpointPolicyProvider = endpointPolicyProvider
            self.isAssetFetchAllowed = isAssetFetchAllowed
            self.blacklistedSoundIdsProvider = blacklistedSoundIdsProvider
            self.objectPositionProvider = objectPositionProvider
            self.soundMetadataProvider = soundMetadataProvider
            self.customUrlSession = urlSession
            self.soundSessionHolder = EndpointPolicySessionHolder(
                policy: endpointPolicyProvider(),
                timeoutIntervalForRequest: 15
            )

            let ctx = RealtimeBinauralRenderContext()
            self.renderContext = ctx
            self.renderContextStorage = .allocate(capacity: 1)
            self.renderContextStorage.initialize(to: ctx)

            configureAudioGraphIfNeeded()
            reevaluateSpatialRouting(reason: "init")
            // Reap staged decode files orphaned by a previous
            // run's crash/kill (G-694-1); age-gated, so a file
            // staged moments ago is never touched.
            sweepStaleStagedFiles()
        }

        deinit {
            crossfadeTask?.cancel()
            pendingHistoryPublishTask?.cancel()
            engine.stop()
            renderContextStorage.deinitialize(count: 1)
            renderContextStorage.deallocate()
        }

        // MARK: - Graph Setup

        private func configureAudioGraphIfNeeded() {
            guard !isGraphConfigured else { return }
            isGraphConfigured = true

            // 1. System spatial path: AVAudioEnvironmentNode (.HRTFHQ) + 8 player nodes
            environmentNode.renderingAlgorithm = .HRTFHQ
            environmentNode.distanceAttenuationParameters.distanceAttenuationModel = .inverse
            environmentNode.distanceAttenuationParameters.referenceDistance = BinauralHrtfMixerPolicy.referenceDistance
            environmentNode.distanceAttenuationParameters.maximumDistance = BinauralHrtfMixerPolicy.defaultMaxDistance
            environmentNode.distanceAttenuationParameters.rolloffFactor = 1.0
            engine.attach(environmentNode)

            let monoFormat = AVAudioFormat(
                standardFormatWithSampleRate: Double(BinauralHrtfMixerPolicy.sampleRateHz),
                channels: 1
            )
            let stereoFormat = AVAudioFormat(
                standardFormatWithSampleRate: Double(BinauralHrtfMixerPolicy.sampleRateHz),
                channels: 2
            )

            for _ in 0 ..< HeadTrackedSpatialAudioPolicy.maxSpatialVoices {
                let player = AVAudioPlayerNode()
                player.renderingAlgorithm = .HRTFHQ
                engine.attach(player)
                engine.connect(player, to: environmentNode, format: monoFormat)
                spatialPlayers.append(player)
            }
            engine.connect(environmentNode, to: engine.mainMixerNode, format: stereoFormat)

            // 2. Software binaural / stereo fallback path: AVAudioSourceNode at 44.1 kHz
            let ctxStorage = renderContextStorage
            let sourceNode = AVAudioSourceNode(format: stereoFormat!) { _, _, frameCount, audioBufferList -> OSStatus in
                let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
                guard !abl.isEmpty, let leftPtr = abl[0].mData?.assumingMemoryBound(to: Float.self) else {
                    return noErr
                }
                let rightPtr: UnsafeMutablePointer<Float>? = abl.count > 1
                    ? abl[1].mData?.assumingMemoryBound(to: Float.self)
                    : nil
                renderRealtimeBinauralBlock(
                    contextPtr: ctxStorage,
                    frameCount: Int(frameCount),
                    outLeft: leftPtr,
                    outRight: rightPtr
                )
                return noErr
            }
            softwareSourceNode = sourceNode
            engine.attach(sourceNode)
            engine.connect(sourceNode, to: engine.mainMixerNode, format: stereoFormat)

            // 3. Non-spatial UI cue path attached directly to mainMixerNode
            engine.attach(uiPlayerNode)
            engine.connect(uiPlayerNode, to: engine.mainMixerNode, format: monoFormat)

            // Start with software/stereo path audible and environment muted until 6-gate AND passes.
            environmentNode.outputVolume = 0
            sourceNode.volume = 1
        }

        // MARK: - Settings, Lifecycle & Route Coordination

        func applySoundAudioSettings(_ settings: SoundAudioSettings) {
            soundSettings = settings.clamped()
            reevaluateSpatialRouting(reason: "settings")
            refreshAllVoiceGainsAndPoses()
        }

        func applyMediaAudioState(_ state: MediaAudioState, suspension: AudioSuspensionReason) {
            mediaAudioState = state
            isInterrupted = (suspension == .interruption || suspension == .interruptionNeedsRecovery)
            if state == .paused || isInterrupted {
                suspendRendering()
            } else if isForeground {
                reevaluateSpatialRouting(reason: "mediaState")
                resumeEngineIfNeeded()
                refreshAllVoiceGainsAndPoses()
            }
        }

        func handleScenePhaseChanged(isForeground: Bool) {
            self.isForeground = isForeground
            if !isForeground {
                suspendRendering()
                stopHeadMotionUpdates()
            } else {
                reevaluateSpatialRouting(reason: "foreground")
                resumeEngineIfNeeded()
                refreshAllVoiceGainsAndPoses()
            }
        }

        func handleAudioInterruption(_ interrupted: Bool) {
            isInterrupted = interrupted
            if interrupted {
                suspendRendering()
            } else if isForeground {
                reevaluateSpatialRouting(reason: "interruptionEnded")
                resumeEngineIfNeeded()
                refreshAllVoiceGainsAndPoses()
            }
        }

        func handleAudioRouteChanged() {
            reevaluateSpatialRouting(reason: "routeChanged")
            refreshAllVoiceGainsAndPoses()
        }

        func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
            soundSessionHolder.updatePolicy(policy)
        }

        func stopAllAndReset() {
            crossfadeTask?.cancel()
            crossfadeTask = nil
            pendingHistoryPublishTask?.cancel()
            pendingHistoryPublishTask = nil
            previewingSoundId = nil
            stopHeadMotionUpdates()
            soundSessionHolder.resetAndInvalidate(policy: .publicOnly)

            for player in spatialPlayers {
                player.stop()
            }
            uiPlayerNode.stop()

            os_unfair_lock_lock(renderContext.lockPtr)
            for idx in 0 ..< renderContext.maxSlots {
                renderContext.slots[idx].active = false
                renderContext.slots[idx].pcmPointer = nil
                renderContext.clearRingLocked(slotIndex: idx)
            }
            renderContext.suspended = true
            os_unfair_lock_unlock(renderContext.lockPtr)

            voicesByChannel.removeAll()
            channelByObjectId.removeAll()
            inFlightDownloads.removeAll()
            clearCache()
            pinnedBuffersBySoundId.removeAll()
            retiredBuffers.removeAll()
            soundHistory.markAllStopped(atMs: currentTimestampMs())
            publishSoundHistoryImmediately()

            if engine.isRunning {
                engine.pause()
            }
            audioSessionCoordinator.setInWorldAudioWanted(false)
        }

        func clearCache() {
            guard let generation = stagedClearTracker.beginClear(
                preserveInUse: true
            ) else {
                return
            }
            pcmCache.removeAll()
            sweepStaleStagedFiles()
            stagedClearTracker.resolve(
                outcome: .completed,
                generation: generation,
                preserveInUse: true
            )
        }

        /// Staged-file deletion host (G-694-1): delete this
        /// app's stale staged decode files from the temporary
        /// directory under `StagedSoundClearPolicy` selection
        /// (shape + stale age + never in-use). Best-effort: a
        /// file that cannot be listed, dated, or removed is
        /// left for the system temp reaper.
        private func sweepStaleStagedFiles(now: Date = Date()) {
            let fileManager = FileManager.default
            let urls = try? fileManager.contentsOfDirectory(
                at: fileManager.temporaryDirectory,
                includingPropertiesForKeys: [.contentModificationDateKey]
            )
            guard let urls else {
                return
            }
            for url in urls {
                let modifiedAt = (try? url.resourceValues(
                    forKeys: [.contentModificationDateKey]
                ))?.contentModificationDate
                let deletable = StagedSoundClearPolicy
                    .shouldDeleteStagedFile(
                        name: url.lastPathComponent,
                        modifiedAt: modifiedAt,
                        now: now,
                        inUseNames: []
                    )
                if deletable {
                    try? fileManager.removeItem(at: url)
                }
            }
        }

        // MARK: - Listener Pose (honoring earsAtCamera)

        func updateListenerPose(
            position: BinauralHrtfMixerPolicy.Vec3,
            forward: BinauralHrtfMixerPolicy.Vec3,
            up: BinauralHrtfMixerPolicy.Vec3 = BinauralHrtfMixerPolicy.Vec3(x: 0, y: 0, z: 1)
        ) {
            guard position.isFinite else { return }
            listenerPosition = position
            listenerForward = forward.normalizedOr(BinauralHrtfMixerPolicy.Vec3(x: 1, y: 0, z: 0))
            listenerUp = up.normalizedOr(BinauralHrtfMixerPolicy.Vec3(x: 0, y: 0, z: 1))

            environmentNode.listenerPosition = AVAudio3DPoint(
                x: listenerPosition.x,
                y: listenerPosition.z,
                z: -listenerPosition.y
            )
            environmentNode.listenerVectorOrientation = AVAudio3DVectorOrientation(
                forward: AVAudio3DVector(x: listenerForward.x, y: listenerForward.z, z: -listenerForward.y),
                up: AVAudio3DVector(x: listenerUp.x, y: listenerUp.z, z: -listenerUp.y)
            )
            refreshAllVoiceGainsAndPoses()
        }

        // MARK: - Event Dispatch (SoundTrigger, AttachedSound, GainChange, PreloadSound, UiCue)

        func isSoundBlacklisted(_ soundId: UUID) -> Bool {
            blacklistedSoundIdsProvider().contains(soundId)
        }

        func handleEvent(_ event: InWorldAudioEvent) {
            switch event {
            case .preload(let soundIds):
                for id in soundIds where !isSoundBlacklisted(id) {
                    ensureSoundLoaded(id, onReady: nil)
                }

            case .trigger(let soundId, let objectId, let ownerId, let position, let gain, let channel):
                guard gain.isFinite, gain > 0, !isSoundBlacklisted(soundId) else { return }
                if !channel.isSpatial {
                    recordSoundHistoryEntry(
                        soundId: soundId,
                        objectId: objectId,
                        ownerId: ownerId,
                        position: position,
                        channel: channel,
                        playbackKind: .triggered,
                        isPlaying: false,
                        activeChannelId: nil
                    )
                    ensureSoundLoaded(soundId) { [weak self] pinned in
                        self?.playNonSpatialUiCue(gain: gain, pinnedBuffer: pinned)
                    }
                    return
                }
                ensureSoundLoaded(soundId) { [weak self] pinned in
                    self?.startVoice(
                        soundId: soundId,
                        objectId: objectId,
                        ownerId: ownerId,
                        channel: channel,
                        position: position,
                        gain: gain,
                        looping: false,
                        playbackKind: .triggered,
                        pinnedBuffer: pinned
                    )
                }

            case .attached(let soundId, let objectId, let ownerId, let gain, let flags, let explicitPos):
                if flags.contains(.stop) || gain <= 0 {
                    stopAttachedSound(objectId: objectId)
                    return
                }
                guard !isSoundBlacklisted(soundId) else { return }
                let position = explicitPos ?? objectPositionProvider(objectId) ?? listenerPosition
                let looping = flags.contains(.loop)
                let channel: InWorldAudioChannel = looping ? .ambient : .sfx
                let playbackKind: SoundExplorerPlaybackKind = looping ? .looping : .attached
                ensureSoundLoaded(soundId) { [weak self] pinned in
                    self?.startVoice(
                        soundId: soundId,
                        objectId: objectId,
                        ownerId: ownerId,
                        channel: channel,
                        position: position,
                        gain: gain,
                        looping: looping,
                        playbackKind: playbackKind,
                        pinnedBuffer: pinned
                    )
                }

            case .gainChange(let objectId, let gain):
                guard let channelId = channelByObjectId[objectId],
                      var voice = voicesByChannel[channelId]
                else {
                    return
                }
                if !gain.isFinite || gain <= 0 {
                    stopVoice(channelId: channelId)
                    return
                }
                voice.baseGain = BinauralHrtfMixerPolicy.clamped01(gain)
                voicesByChannel[channelId] = voice
                refreshAllVoiceGainsAndPoses()

            case .uiCue(let soundId, let gain):
                guard gain.isFinite, gain > 0, !isSoundBlacklisted(soundId) else { return }
                ensureSoundLoaded(soundId) { [weak self] pinned in
                    self?.playNonSpatialUiCue(gain: gain, pinnedBuffer: pinned)
                }
            }
        }

        // MARK: - Sound Explorer Control Path (Preview, Stop, Blacklist, History)

        func soundHistorySnapshot() -> [SoundExplorerEntry] {
            soundHistory.snapshot
        }

        func previewSoundLocally(_ soundId: UUID, gain: Float = 1.0) {
            previewingSoundId = soundId
            ensureSoundLoaded(soundId, allowBlacklisted: true) { [weak self] pinned in
                guard let self, self.previewingSoundId == soundId else { return }
                self.playNonSpatialUiCue(gain: gain, pinnedBuffer: pinned)
            }
        }

        func stopLocalPreview() {
            previewingSoundId = nil
            if uiPlayerNode.isPlaying {
                uiPlayerNode.stop()
            }
        }

        func stopSounds(matching soundIds: Set<UUID>) {
            guard !soundIds.isEmpty else { return }
            let matchingChannels = voicesByChannel.values
                .filter { soundIds.contains($0.soundId) }
                .map(\.channelId)
            for channelId in matchingChannels {
                stopVoice(channelId: channelId)
            }
            if let previewId = previewingSoundId, soundIds.contains(previewId) {
                stopLocalPreview()
            }
            soundHistory.markStopped(soundIds: soundIds, atMs: currentTimestampMs())
            scheduleSoundHistoryPublish()
        }

        func clearSoundHistory() {
            soundHistory.clear()
            publishSoundHistoryImmediately()
        }

        private func currentTimestampMs() -> Int64 {
            Int64(Date().timeIntervalSince1970 * 1000)
        }

        private func recordSoundHistoryEntry(
            soundId: UUID,
            objectId: UUID,
            ownerId: UUID?,
            position: BinauralHrtfMixerPolicy.Vec3?,
            channel: InWorldAudioChannel,
            playbackKind: SoundExplorerPlaybackKind,
            isPlaying: Bool,
            activeChannelId: Int?
        ) {
            let metadata = soundMetadataProvider(objectId, ownerId)
            let isAvatarSource = metadata.isAvatar
                || channel == .gesture
                || (ownerId != nil && objectId == ownerId)
            let sourceKind: SoundExplorerSourceKind = isAvatarSource ? .avatar : .object
            soundHistory.recordStart(
                soundId: soundId,
                objectId: objectId,
                ownerId: ownerId,
                ownerName: metadata.ownerName,
                objectName: metadata.objectName,
                position: position,
                channel: channel,
                sourceKind: sourceKind,
                playbackKind: playbackKind,
                isPlaying: isPlaying,
                activeChannelId: activeChannelId,
                atMs: currentTimestampMs()
            )
            scheduleSoundHistoryPublish()
        }

        private func scheduleSoundHistoryPublish() {
            guard onSoundHistoryChanged != nil else { return }
            guard pendingHistoryPublishTask == nil else { return }
            pendingHistoryPublishTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(SoundExplorerHistoryBuffer.publishIntervalSeconds))
                guard let self, !Task.isCancelled else { return }
                self.pendingHistoryPublishTask = nil
                self.onSoundHistoryChanged?(self.soundHistory.snapshot)
            }
        }

        private func publishSoundHistoryImmediately() {
            pendingHistoryPublishTask?.cancel()
            pendingHistoryPublishTask = nil
            onSoundHistoryChanged?(soundHistory.snapshot)
        }

        private func playNonSpatialUiCue(gain: Float, pinnedBuffer: PinnedPcmBuffer) {
            guard isForeground, !isInterrupted, mediaAudioState != .paused else { return }
            let effectiveGain = BinauralHrtfMixerPolicy.clamped01(gain)
                * InWorldAudioChannel.ui.effectiveGain(from: soundSettings)
                * Float(mediaAudioState.volumeScale)
            guard effectiveGain > 0, let avBuffer = pinnedBuffer.avBuffer else { return }
            audioSessionCoordinator.setInWorldAudioWanted(true)
            if !engine.isRunning {
                try? engine.start()
            }
            guard engine.isRunning else { return }
            uiPlayerNode.volume = effectiveGain
            uiPlayerNode.scheduleBuffer(avBuffer, at: nil, options: .interrupts, completionHandler: nil)
            uiPlayerNode.play()
        }

        // MARK: - Six-Gate Spatial Routing & Crossfade

        private func buildCurrentSpatialStatus() -> HeadTrackedSpatialAudioPolicy.Status {
            #if canImport(CoreMotion) && !os(macOS)
                let osSupported = true
                let trackerAvailable = headMotionManager.isDeviceMotionAvailable
                let motionAuth = CMHeadphoneMotionManager.authorizationStatus() == .authorized
            #else
                let osSupported = false
                let trackerAvailable = false
                let motionAuth = false
            #endif

            let routeHeadphones = audioSessionCoordinator.currentRouteIsHeadphones
            let systemSpatial = audioSessionCoordinator.isSystemSpatialAudioLikelyAvailable
            return HeadTrackedSpatialAudioPolicy.Status(
                osSupportsHeadTracking: osSupported,
                headTrackerAvailable: trackerAvailable,
                motionAuthorized: motionAuth,
                routeIsHeadphones: routeHeadphones,
                userPreferenceEnabled: soundSettings.headTrackedSpatialAudio,
                spatializerAvailable: isGraphConfigured,
                systemSpatialEnabled: systemSpatial
            )
        }

        private func reevaluateSpatialRouting(reason: String) {
            _ = reason
            let previousStatus = spatialStatus
            let nextStatus = buildCurrentSpatialStatus()
            spatialStatus = nextStatus

            let binauralRoute: BinauralHrtfMixerPolicy.Route
            if audioSessionCoordinator.currentRouteIsBuiltInSpeaker {
                binauralRoute = .builtInSpeaker
            } else if audioSessionCoordinator.currentRouteIsHeadphones {
                binauralRoute = .headphones
            } else {
                binauralRoute = .other
            }

            activeBinauralMode = BinauralHrtfMixerPolicy.mode(
                foreground: isForeground,
                interrupted: isInterrupted,
                route: binauralRoute,
                decoderAvailable: OggVorbisCodec.isNativeCodecAvailable || !pinnedBuffersBySoundId.isEmpty,
                headTrackingAvailable: nextStatus.headTrackerAvailable && nextStatus.motionAuthorized
            )

            let maySpatial = HeadTrackedSpatialAudioPolicy.mayRenderSpatial(
                status: nextStatus,
                isForeground: isForeground,
                sessionInterrupted: isInterrupted
            )

            if maySpatial {
                startHeadMotionUpdatesIfNeeded()
            } else {
                stopHeadMotionUpdates()
            }

            if let transition = HeadTrackedSpatialAudioPolicy.transition(from: previousStatus, to: nextStatus) {
                crossfadeRoutes(transition: transition)
            } else {
                environmentNode.outputVolume = maySpatial ? 1.0 : 0.0
                softwareSourceNode?.volume = maySpatial ? 0.0 : 1.0
            }

            if previousStatus != nextStatus {
                onSpatialStatusChanged?(nextStatus)
            }
        }

        private func crossfadeRoutes(transition: HeadTrackedSpatialAudioPolicy.RouteTransition) {
            crossfadeTask?.cancel()
            let durationMs = max(1, transition.crossfadeMilliseconds)
            let steps = 10
            let toSpatial = (transition.to == .headTrackedHRTF)

            crossfadeTask = Task { @MainActor [weak self] in
                for step in 0 ... steps {
                    guard let self, !Task.isCancelled else { return }
                    let progress = Float(step) / Float(steps)
                    let gains = HeadTrackedSpatialAudioPolicy.crossfadeGains(progress: progress)
                    if toSpatial {
                        self.softwareSourceNode?.volume = gains.out
                        self.environmentNode.outputVolume = gains.into
                    } else {
                        self.environmentNode.outputVolume = gains.out
                        self.softwareSourceNode?.volume = gains.into
                    }
                    if step < steps {
                        try? await Task.sleep(for: .milliseconds(durationMs / steps))
                    }
                }
            }
        }

        private func startHeadMotionUpdatesIfNeeded() {
            #if canImport(CoreMotion) && !os(macOS)
                guard headMotionManager.isDeviceMotionAvailable,
                      !headMotionManager.isDeviceMotionActive
                else {
                    return
                }
                headMotionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
                    guard let self, let q = motion?.attitude.quaternion else { return }
                    let candidate = BinauralHrtfMixerPolicy.Quaternion(
                        x: Float(q.x),
                        y: Float(q.y),
                        z: Float(q.z),
                        w: Float(q.w)
                    )
                    self.headDeltaQuaternion = candidate.normalized() ?? .identity
                }
            #endif
        }

        private func stopHeadMotionUpdates() {
            #if canImport(CoreMotion) && !os(macOS)
                if headMotionManager.isDeviceMotionActive {
                    headMotionManager.stopDeviceMotionUpdates()
                }
            #endif
            headDeltaQuaternion = .identity
        }

        // MARK: - Asset Fetch & Cache (.sounds DiskByteCache + DecodedPcmLruCache)

        private func ensureSoundLoaded(
            _ soundId: UUID,
            allowBlacklisted: Bool = false,
            onReady: (@MainActor (PinnedPcmBuffer) -> Void)?
        ) {
            guard allowBlacklisted || !isSoundBlacklisted(soundId) else { return }

            if let pinned = pinnedBuffersBySoundId[soundId] {
                _ = pcmCache.get(soundId)
                onReady?(pinned)
                return
            }

            if let cachedClip = pcmCache.get(soundId) {
                let pinned = PinnedPcmBuffer(samples: cachedClip.samples, sampleRateHz: cachedClip.sampleRateHz)
                pinnedBuffersBySoundId[soundId] = pinned
                onReady?(pinned)
                return
            }

            let cacheKey = WorldSoundAssetPipeline.diskCacheKey(for: soundId)
            let legacyKey = soundId.uuidString.lowercased()
            if let diskOgg = diskCacheProvider()?.get(key: cacheKey)
                ?? diskCacheProvider()?.get(key: legacyKey) {
                decodeAndCache(soundId: soundId, oggData: diskOgg, onReady: onReady)
                return
            }

            guard isAssetFetchAllowed() else { return }
            guard !inFlightDownloads.contains(soundId) else { return }
            let policy = endpointPolicyProvider()
            guard let capUrl = viewerAssetCapabilityProvider(),
                  let url = ViewerAssetSoundURL.build(
                      capabilityUrl: capUrl,
                      soundId: soundId,
                      policy: policy
                  )
            else {
                return
            }

            soundSessionHolder.updatePolicy(policy)
            inFlightDownloads.insert(soundId)
            let customSession = customUrlSession
            let sessionHolder = soundSessionHolder
            Task.detached(priority: .utility) { [weak self] in
                defer {
                    Task { @MainActor [weak self] in
                        self?.inFlightDownloads.remove(soundId)
                    }
                }
                var request = URLRequest(url: url)
                request.setValue("application/ogg", forHTTPHeaderField: "Accept")
                request.timeoutInterval = 15
                let fetched: (Data, URLResponse)?
                if let customSession {
                    fetched = try? await customSession.boundedData(
                        for: request,
                        maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
                    )
                } else {
                    fetched = try? await sessionHolder.boundedData(
                        for: request,
                        maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
                    )
                }
                guard let (data, response) = fetched,
                      let http = response as? HTTPURLResponse,
                      (200 ... 299).contains(http.statusCode),
                      !data.isEmpty
                else {
                    return
                }
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.diskCacheProvider()?.put(key: cacheKey, data: data)
                    self.decodeAndCache(soundId: soundId, oggData: data, onReady: onReady)
                }
            }
        }

        private func decodeAndCache(
            soundId: UUID,
            oggData: Data,
            onReady: (@MainActor (PinnedPcmBuffer) -> Void)?
        ) {
            Task.detached(priority: .userInitiated) { [weak self] in
                let decodedSamples: [Float]
                let sampleRateHz: Int
                let truncated: Bool
                if let decoded = try? OggVorbisCodec.decodeToMono44100(oggData) {
                    decodedSamples = decoded.samples
                    sampleRateHz = decoded.sampleRateHz
                    truncated = decoded.truncated
                } else if case .success(let clip) = OggVorbisDecoder.decode(soundId: soundId, data: oggData) {
                    decodedSamples = clip.samples
                    sampleRateHz = clip.sampleRateHz
                    truncated = clip.wasTruncated
                } else {
                    return
                }
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    let clip = self.pcmCache.insert(
                        soundId: soundId,
                        samples: decodedSamples,
                        sampleRateHz: sampleRateHz,
                        truncated: truncated
                    )
                    let pinned = PinnedPcmBuffer(samples: clip.samples, sampleRateHz: clip.sampleRateHz)
                    self.retireBufferIfNeeded(self.pinnedBuffersBySoundId[soundId])
                    self.pinnedBuffersBySoundId[soundId] = pinned
                    self.pruneRetiredBuffers()
                    onReady?(pinned)
                }
            }
        }

        private func retireBufferIfNeeded(_ buffer: PinnedPcmBuffer?) {
            guard let buffer else { return }
            os_unfair_lock_lock(renderContext.lockPtr)
            let gen = renderContext.renderGeneration
            os_unfair_lock_unlock(renderContext.lockPtr)
            retiredBuffers.append((buffer: buffer, retiredAtGen: gen))
        }

        private func pruneRetiredBuffers() {
            os_unfair_lock_lock(renderContext.lockPtr)
            let currentGen = renderContext.renderGeneration
            os_unfair_lock_unlock(renderContext.lockPtr)
            retiredBuffers.removeAll { currentGen > $0.retiredAtGen + 2 }
        }

        // MARK: - Voice Admission & Rendering Dispatch

        private func startVoice(
            soundId: UUID,
            objectId: UUID,
            ownerId: UUID?,
            channel: InWorldAudioChannel,
            position: BinauralHrtfMixerPolicy.Vec3,
            gain: Float,
            looping: Bool,
            playbackKind: SoundExplorerPlaybackKind,
            pinnedBuffer: PinnedPcmBuffer
        ) {
            guard isForeground, !isInterrupted, mediaAudioState != .paused else { return }
            guard !isSoundBlacklisted(soundId) else { return }

            if looping, let existingChannel = channelByObjectId[objectId] {
                stopVoice(channelId: existingChannel)
            }

            let channelId = nextChannelId
            nextChannelId += 1

            let effectiveChannelVol = channel.effectiveGain(from: soundSettings) * Float(mediaAudioState.volumeScale)
            let pose = BinauralHrtfMixerPolicy.computeSourcePose(
                listenerPosition: listenerPosition,
                listenerForward: listenerForward,
                listenerUp: listenerUp,
                source: position,
                gain: gain,
                masterVolume: effectiveChannelVol
            )
            let initialGain = pose?.gain ?? 0

            let activePairs = voicesByChannel.values.map { (channel: $0.channelId, gain: $0.baseGain) }
            let decision = BinauralHrtfMixerPolicy.admission(
                active: activePairs,
                newChannel: channelId,
                newGain: initialGain
            )
            switch decision {
            case .rejectSilent:
                return
            case .steal(let stolenChannel):
                stopVoice(channelId: stolenChannel)
            case .reuse, .freeSlot:
                break
            }

            let slotIndex = allocateSoftwareSlot(
                channelId: channelId,
                pinnedBuffer: pinnedBuffer,
                looping: looping,
                pose: pose
            )

            let record = ActiveVoiceRecord(
                channelId: channelId,
                soundId: soundId,
                objectId: objectId,
                ownerId: ownerId,
                channel: channel,
                position: position,
                baseGain: BinauralHrtfMixerPolicy.clamped01(gain),
                looping: looping,
                softwareSlotIndex: slotIndex,
                spatialPlayerIndex: nil,
                pinnedBuffer: pinnedBuffer
            )
            voicesByChannel[channelId] = record
            if looping {
                channelByObjectId[objectId] = channelId
            }

            recordSoundHistoryEntry(
                soundId: soundId,
                objectId: objectId,
                ownerId: ownerId,
                position: position,
                channel: channel,
                playbackKind: playbackKind,
                isPlaying: true,
                activeChannelId: channelId
            )

            audioSessionCoordinator.setInWorldAudioWanted(true)
            resumeEngineIfNeeded()
            refreshAllVoiceGainsAndPoses()
        }

        private func allocateSoftwareSlot(
            channelId: Int,
            pinnedBuffer: PinnedPcmBuffer,
            looping: Bool,
            pose: BinauralHrtfMixerPolicy.SourcePose?
        ) -> Int? {
            os_unfair_lock_lock(renderContext.lockPtr)
            defer { os_unfair_lock_unlock(renderContext.lockPtr) }

            var targetIdx: Int?
            for idx in 0 ..< renderContext.maxSlots
                where !renderContext.slots[idx].active {
                targetIdx = idx
                break
            }
            guard let slotIdx = targetIdx else { return nil }

            renderContext.clearRingLocked(slotIndex: slotIdx)
            let coeffs = BinauralHrtfMixerPolicy.coefficients(
                azimuthRad: pose?.azimuthRad ?? 0,
                elevationRad: pose?.elevationRad ?? 0,
                distanceMeters: pose?.distance ?? 1
            )
            let isStereoFallback = (activeBinauralMode == .stereoFallback)
            var slot = RealtimeBinauralSlot()
            slot.active = true
            slot.channelId = Int32(channelId)
            slot.looping = looping
            slot.stereoFallback = isStereoFallback
            slot.pcmPointer = UnsafePointer(pinnedBuffer.pointer)
            slot.pcmCount = Int32(pinnedBuffer.count)
            slot.readCursor = 0
            slot.tailRemaining = Int32(BinauralHrtfMixerPolicy.tailFlushFrames(coefficients: coeffs))
            slot.targetGain = pose?.gain ?? 0
            slot.currentGain = 0
            slot.coeffs = coeffs
            renderContext.slots[slotIdx] = slot
            return slotIdx
        }

        private func stopAttachedSound(objectId: UUID) {
            if let channelId = channelByObjectId.removeValue(forKey: objectId) {
                stopVoice(channelId: channelId)
            }
        }

        func stopVoice(channelId: Int) {
            guard let removed = voicesByChannel.removeValue(forKey: channelId) else { return }
            if channelByObjectId[removed.objectId] == channelId {
                channelByObjectId.removeValue(forKey: removed.objectId)
            }
            if let spatialIdx = removed.spatialPlayerIndex, spatialPlayers.indices.contains(spatialIdx) {
                spatialPlayers[spatialIdx].stop()
            }
            if let slotIdx = removed.softwareSlotIndex {
                os_unfair_lock_lock(renderContext.lockPtr)
                renderContext.slots[slotIdx].active = false
                renderContext.slots[slotIdx].pcmPointer = nil
                os_unfair_lock_unlock(renderContext.lockPtr)
            }
            soundHistory.markStopped(channelId: channelId, atMs: currentTimestampMs())
            scheduleSoundHistoryPublish()
            if voicesByChannel.isEmpty {
                audioSessionCoordinator.setInWorldAudioWanted(false)
            }
        }

        private func refreshAllVoiceGainsAndPoses() {
            // Reap finished non-looping software slots so Sound Explorer marks them recent.
            var finishedChannels: [Int] = []
            os_unfair_lock_lock(renderContext.lockPtr)
            for (channelId, voice) in voicesByChannel where !voice.looping {
                if let slotIdx = voice.softwareSlotIndex, !renderContext.slots[slotIdx].active {
                    finishedChannels.append(channelId)
                }
            }
            os_unfair_lock_unlock(renderContext.lockPtr)
            for channelId in finishedChannels {
                stopVoice(channelId: channelId)
            }
            let duckScale = Float(mediaAudioState.volumeScale)
            let maySpatial = HeadTrackedSpatialAudioPolicy.mayRenderSpatial(
                status: spatialStatus,
                isForeground: isForeground,
                sessionInterrupted: isInterrupted
            )

            // Collect audible candidates for the 8-voice HRTFHQ cap.
            var candidates: [HeadTrackedSpatialAudioPolicy.VoiceCandidate] = []
            var computedPoses: [Int: BinauralHrtfMixerPolicy.SourcePose] = [:]

            for (channelId, voice) in voicesByChannel {
                let channelScale = voice.channel.effectiveGain(from: soundSettings) * duckScale
                let pos = objectPositionProvider(voice.objectId) ?? voice.position
                if let pose = BinauralHrtfMixerPolicy.computeSourcePose(
                    listenerPosition: listenerPosition,
                    listenerForward: listenerForward,
                    listenerUp: listenerUp,
                    source: pos,
                    gain: voice.baseGain,
                    masterVolume: channelScale
                ) {
                    computedPoses[channelId] = pose
                    candidates.append(
                        HeadTrackedSpatialAudioPolicy.VoiceCandidate(
                            channel: channelId,
                            attenuation: pose.gain
                        )
                    )
                }
            }

            let admitted = HeadTrackedSpatialAudioPolicy.admitSpatialVoices(candidates)
            let spatialSet = Set(maySpatial ? admitted.spatial : [])

            // Update AVAudioEnvironmentNode spatial players for admitted voices.
            for (idx, channelId) in admitted.spatial.enumerated() where maySpatial && idx < spatialPlayers.count {
                guard var voice = voicesByChannel[channelId], let pose = computedPoses[channelId] else { continue }
                let player = spatialPlayers[idx]
                player.position = AVAudio3DPoint(x: pose.position.x, y: pose.position.z, z: -pose.position.y)
                player.volume = pose.gain
                if voice.spatialPlayerIndex != idx {
                    voice.spatialPlayerIndex = idx
                    voicesByChannel[channelId] = voice
                    if let avBuf = voice.pinnedBuffer.avBuffer {
                        player.stop()
                        let opts: AVAudioPlayerNodeBufferOptions = voice.looping ? [.loops] : []
                        player.scheduleBuffer(avBuf, at: nil, options: opts)
                        if engine.isRunning {
                            player.play()
                        }
                    }
                }
            }

            // Update software binaural / stereo fallback slots atomically.
            let isStereoFallback = (activeBinauralMode == .stereoFallback)
            os_unfair_lock_lock(renderContext.lockPtr)
            renderContext.suspended = !isForeground || isInterrupted || mediaAudioState == .paused
            renderContext.masterVolumeScale = soundSettings.mainMuted ? 0 : duckScale

            for (channelId, voice) in voicesByChannel {
                guard let slotIdx = voice.softwareSlotIndex else { continue }
                guard let pose = computedPoses[channelId] else {
                    renderContext.slots[slotIdx].targetGain = 0
                    continue
                }
                let routedToSystemSpatial = spatialSet.contains(channelId)
                let coeffs = BinauralHrtfMixerPolicy.coefficients(
                    azimuthRad: pose.azimuthRad,
                    elevationRad: pose.elevationRad,
                    distanceMeters: pose.distance
                )
                renderContext.slots[slotIdx].stereoFallback = isStereoFallback
                renderContext.slots[slotIdx].coeffs = coeffs
                renderContext.slots[slotIdx].targetGain = routedToSystemSpatial ? 0 : pose.gain
                if isStereoFallback {
                    let pan = sin(pose.azimuthRad)
                    renderContext.slots[slotIdx].stereoLeftGain = sqrt(0.5 * (1 - pan))
                    renderContext.slots[slotIdx].stereoRightGain = sqrt(0.5 * (1 + pan))
                }
            }
            os_unfair_lock_unlock(renderContext.lockPtr)
        }

        private func suspendRendering() {
            os_unfair_lock_lock(renderContext.lockPtr)
            renderContext.suspended = true
            os_unfair_lock_unlock(renderContext.lockPtr)
            for player in spatialPlayers where player.isPlaying {
                player.pause()
            }
            if uiPlayerNode.isPlaying {
                uiPlayerNode.stop()
            }
            if engine.isRunning {
                engine.pause()
            }
        }

        private func resumeEngineIfNeeded() {
            guard isForeground, !isInterrupted, mediaAudioState != .paused, !voicesByChannel.isEmpty else {
                return
            }
            os_unfair_lock_lock(renderContext.lockPtr)
            renderContext.suspended = false
            os_unfair_lock_unlock(renderContext.lockPtr)
            if !engine.isRunning {
                do {
                    try engine.start()
                } catch {
                    // Engine start may fail transiently during route transitions; next tick retries.
                }
            }
        }
    }
#endif

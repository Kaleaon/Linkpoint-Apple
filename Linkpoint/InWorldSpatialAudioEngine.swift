// Linkpoint — Native AVAudioEnvironmentNode spatial audio engine with
// CMHeadphoneMotionManager head tracking and stereo overflow bus.
//
// Excluded from `LinkpointCore` in `Package.swift` because it imports
// `AVFoundation` and `CoreMotion`; all policy math, six-gate status
// derivation, 8-voice admission, tick op ordering, and 250 ms crossfade
// gain math live in `HeadTrackedSpatialAudioPolicy.swift`.
//
// Voice audio is never routed through this engine
// (`HeadTrackedSpatialAudioPolicy.voiceRerouted == false`).

#if canImport(AVFAudio)
    import AVFAudio
#endif
#if canImport(AVFoundation)
    import AVFoundation
#endif
#if canImport(CoreMotion)
    import CoreMotion
#endif
import Foundation

/// Bounded mono 44.1 kHz PCM decoder contract for in-world Ogg Vorbis / WAV assets.
/// Implementations must cap decoded output to `BinauralHrtfMixerPolicy.maxDecodedMonoSamples`
/// (35 s at 44.1 kHz) and return `nil` gracefully when a codec is unavailable.
protocol InWorldAudioDecoder: Sendable {
    func decodeMono44k1(data: Data) -> [Float]?
}

/// Default in-world audio decoder: decodes uncompressed PCM/WAV via `AVAudioFile`
/// with a strict 35 s mono 44.1 kHz cap and returns `nil` gracefully for Ogg Vorbis
/// when no external Vorbis decoder is bundled.
struct DefaultInWorldAudioDecoder: InWorldAudioDecoder {
    func decodeMono44k1(data: Data) -> [Float]? {
        guard !data.isEmpty else { return nil }
        // Ogg Vorbis streams ("OggS") require an external or linkpoint-base decoder.
        if data.count >= 4, String(decoding: data.prefix(4), as: UTF8.self) == "OggS" {
            return nil
        }
        #if canImport(AVFoundation)
            let tempUrl = FileManager.default.temporaryDirectory
                .appendingPathComponent("lp-sound-\(UUID().uuidString).wav")
            do {
                try data.write(to: tempUrl, options: .atomic)
                defer { try? FileManager.default.removeItem(at: tempUrl) }

                let audioFile = try AVAudioFile(forReading: tempUrl)
                let targetRate = Double(BinauralHrtfMixerPolicy.sampleRateHz)
                guard let monoFormat = AVAudioFormat(
                    commonFormat: .pcmFormatFloat32,
                    sampleRate: targetRate,
                    channels: 1,
                    interleaved: false
                ) else {
                    return nil
                }

                let maxFrames = AVAudioFrameCount(BinauralHrtfMixerPolicy.maxDecodedMonoSamples)
                let sourceFrames = AVAudioFrameCount(min(audioFile.length, Int64(maxFrames)))
                guard sourceFrames > 0,
                      let sourceBuffer = AVAudioPCMBuffer(
                          pcmFormat: audioFile.processingFormat,
                          frameCapacity: sourceFrames
                      ) else {
                    return nil
                }
                try audioFile.read(into: sourceBuffer, frameCount: sourceFrames)

                if audioFile.processingFormat.sampleRate == targetRate,
                   audioFile.processingFormat.channelCount == 1,
                   let ptr = sourceBuffer.floatChannelData?[0] {
                    let count = min(Int(sourceBuffer.frameLength), BinauralHrtfMixerPolicy.maxDecodedMonoSamples)
                    return Array(UnsafeBufferPointer(start: ptr, count: count))
                }

                guard let converter = AVAudioConverter(from: audioFile.processingFormat, to: monoFormat),
                      let outBuffer = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: maxFrames) else {
                    return nil
                }
                var supplied = false
                var convertError: NSError?
                converter.convert(to: outBuffer, error: &convertError) { _, outStatus in
                    if supplied {
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    supplied = true
                    outStatus.pointee = .haveData
                    return sourceBuffer
                }
                guard convertError == nil, let ptr = outBuffer.floatChannelData?[0] else {
                    return nil
                }
                let count = min(Int(outBuffer.frameLength), BinauralHrtfMixerPolicy.maxDecodedMonoSamples)
                return Array(UnsafeBufferPointer(start: ptr, count: count))
            } catch {
                return nil
            }
        #else
            return nil
        #endif
    }
}

/// Bounded LRU cache for decoded mono 44.1 kHz PCM buffers
/// (48 entries / 24 MB cap per `BinauralHrtfMixerPolicy`).
final class InWorldPcmCache {
    private struct Entry {
        let samples: [Float]
        let byteSize: Int
    }

    private let maxEntries: Int
    private let maxBytes: Int
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private var lruOrder: [String] = []
    private var totalBytes = 0

    init(
        maxEntries: Int = BinauralHrtfMixerPolicy.maxPcmCacheEntries,
        maxBytes: Int = BinauralHrtfMixerPolicy.maxPcmCacheBytes
    ) {
        self.maxEntries = max(1, maxEntries)
        self.maxBytes = max(4096, maxBytes)
    }

    func samples(forKey key: String) -> [Float]? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[key] else { return nil }
        if let idx = lruOrder.firstIndex(of: key) {
            lruOrder.remove(at: idx)
        }
        lruOrder.append(key)
        return entry.samples
    }

    func insert(_ samples: [Float], forKey key: String) {
        let boundedCount = min(samples.count, BinauralHrtfMixerPolicy.maxDecodedMonoSamples)
        let bounded = boundedCount == samples.count ? samples : Array(samples.prefix(boundedCount))
        let byteSize = bounded.count * MemoryLayout<Float>.stride
        guard byteSize <= maxBytes else { return }

        lock.lock()
        defer { lock.unlock() }

        if let existing = entries.removeValue(forKey: key) {
            totalBytes -= existing.byteSize
            if let idx = lruOrder.firstIndex(of: key) {
                lruOrder.remove(at: idx)
            }
        }

        while (entries.count >= maxEntries || totalBytes + byteSize > maxBytes), !lruOrder.isEmpty {
            let evictedKey = lruOrder.removeFirst()
            if let removed = entries.removeValue(forKey: evictedKey) {
                totalBytes -= removed.byteSize
            }
        }

        entries[key] = Entry(samples: bounded, byteSize: byteSize)
        lruOrder.append(key)
        totalBytes += byteSize
    }

    func clear() {
        lock.lock()
        entries.removeAll()
        lruOrder.removeAll()
        totalBytes = 0
        lock.unlock()
    }
}

/// Channel category for in-world audio volume scaling.
enum InWorldSoundCategory: Equatable {
    case effect
    case ambient
}

/// Snapshot of one active in-world sound emitter submitted each tick.
struct InWorldSoundVoiceSnapshot: Equatable {
    let channel: Int
    let assetKey: String
    let category: InWorldSoundCategory
    let worldPosition: HeadTrackedSpatialAudioPolicy.Vec3
    let distanceMeters: Float
    let attenuation: Float
    let looping: Bool
    let isNew: Bool
}

/// Native `AVAudioEngine` + `AVAudioEnvironmentNode` (`HRTFHQ`) spatial audio engine
/// for in-world object and ambient sounds across iOS, macOS, and visionOS.
final class InWorldSpatialAudioEngine {
    private struct ActiveChannelState {
        var snapshot: InWorldSoundVoiceSnapshot
        var spatialState: HeadTrackedSpatialAudioPolicy.ChannelSpatialState
        var assignedSpatialSlot: Int?
        var assignedStereoSlot: Int?
    }

    private let lock = NSLock()
    private let decoder: any InWorldAudioDecoder
    private let pcmCache = InWorldPcmCache()
    private var soundSettings: SoundAudioSettings = .default
    private var isForeground = true
    private var isSessionInterrupted = false
    private var currentStatus = HeadTrackedSpatialAudioPolicy.Status()
    private var activeChannels: [Int: ActiveChannelState] = [:]
    private var crossfadeTimer: DispatchSourceTimer?
    private var currentSpatialBusGain: Float = 0.0
    private var currentStereoBusGain: Float = 1.0

    #if canImport(AVFoundation)
        private let engine = AVAudioEngine()
        private let environmentNode = AVAudioEnvironmentNode()
        private let stereoMixerNode = AVAudioMixerNode()
        private var spatialSlots: [AVAudioPlayerNode] = []
        private var stereoSlots: [AVAudioPlayerNode] = []
        private var spatialSlotOwners: [Int?] = []
        private var stereoSlotOwners: [Int?] = []
        private var isGraphConfigured = false
    #endif

    #if canImport(CoreMotion) && (os(iOS) || os(macOS))
        private let motionManager = CMHeadphoneMotionManager()
        private let motionQueue: OperationQueue = {
            let queue = OperationQueue()
            queue.name = "app.linkpoint.spatial-audio.headphone-motion"
            queue.maxConcurrentOperationCount = 1
            return queue
        }()

        private var isHeadTrackingRunning = false
    #endif

    /// Called on `@MainActor` whenever the derived `HeadTrackedSpatialAudioPolicy.Status` changes.
    var onStatusChanged: (@MainActor (HeadTrackedSpatialAudioPolicy.Status) -> Void)?

    var status: HeadTrackedSpatialAudioPolicy.Status {
        lock.lock()
        defer { lock.unlock() }
        return currentStatus
    }

    var isSuspended: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !isForeground || isSessionInterrupted
    }

    init(decoder: any InWorldAudioDecoder = DefaultInWorldAudioDecoder()) {
        self.decoder = decoder
        configureAudioGraphIfNeeded()
        refreshStatus()
    }

    deinit {
        stopAndReset()
    }

    // MARK: - Settings & Lifecycle

    func applySoundAudioSettings(_ settings: SoundAudioSettings) {
        lock.lock()
        soundSettings = settings.clamped()
        lock.unlock()

        refreshStatus()
        updateActiveChannelVolumes()
    }

    /// Always suspends `AVAudioEngine` and stops `CMHeadphoneMotionManager` on `.background`
    /// so zero in-world audio or silent buffers run in the background (App Store Guideline 2.5.4).
    func suspendForBackground() {
        lock.lock()
        isForeground = false
        cancelCrossfadeTimerLocked()
        lock.unlock()

        stopHeadTracking()
        pauseEngineAndNodes()
    }

    /// Re-probes spatial status on `.active`, restarts head tracking when permitted,
    /// and resumes active voices if not externally interrupted.
    func resumeFromForeground() {
        lock.lock()
        isForeground = true
        let interrupted = isSessionInterrupted
        let hasActiveVoices = !activeChannels.isEmpty
        lock.unlock()

        refreshStatus()
        guard !interrupted else { return }

        if hasActiveVoices {
            startEngineIfNeeded()
            resumeAttachedNodes()
        }
        reconcileHeadTracking()
    }

    func setAudioInterrupted(_ interrupted: Bool) {
        lock.lock()
        isSessionInterrupted = interrupted
        let foreground = isForeground
        let hasActiveVoices = !activeChannels.isEmpty
        if interrupted {
            cancelCrossfadeTimerLocked()
        }
        lock.unlock()

        if interrupted {
            stopHeadTracking()
            pauseEngineAndNodes()
        } else if foreground {
            refreshStatus()
            if hasActiveVoices {
                startEngineIfNeeded()
                resumeAttachedNodes()
            }
            reconcileHeadTracking()
        }
    }

    func stopAndReset() {
        lock.lock()
        cancelCrossfadeTimerLocked()
        activeChannels.removeAll()
        #if canImport(AVFoundation)
            spatialSlotOwners = Array(repeating: nil, count: spatialSlots.count)
            stereoSlotOwners = Array(repeating: nil, count: stereoSlots.count)
        #endif
        lock.unlock()

        stopHeadTracking()
        #if canImport(AVFoundation)
            for node in spatialSlots {
                node.stop()
            }
            for node in stereoSlots {
                node.stop()
            }
            if engine.isRunning {
                engine.stop()
            }
        #endif
        pcmCache.clear()
    }

    // MARK: - Status Probing & Crossfade Hot-Swap

    /// Probes live OS, headphone route, motion authorization, and head-tracker availability,
    /// updates `HeadTrackedSpatialAudioPolicy.Status`, and triggers a 250 ms constant-power
    /// crossfade if the effective route changed (preserving active voices without restarting).
    func refreshStatus() {
        lock.lock()
        let previous = currentStatus
        let prefEnabled = soundSettings.headTrackedSpatialAudio
        lock.unlock()

        let next = probeStatus(userPreferenceEnabled: prefEnabled)

        lock.lock()
        currentStatus = next
        let foreground = isForeground
        let interrupted = isSessionInterrupted
        lock.unlock()

        if let transition = HeadTrackedSpatialAudioPolicy.transition(from: previous, to: next) {
            beginCrossfade(transition: transition)
        } else {
            let route = HeadTrackedSpatialAudioPolicy.route(for: next)
            applySteadyBusGains(for: route)
        }

        if foreground && !interrupted {
            reconcileHeadTracking()
        } else {
            stopHeadTracking()
        }

        if next != previous {
            Task { @MainActor [weak self] in
                self?.onStatusChanged?(next)
            }
        }
    }

    // MARK: - Asset Decode & Per-Tick Dispatch

    /// Decodes and caches a raw sound asset (WAV/PCM or Ogg Vorbis when a decoder is provided).
    /// Returns `true` if PCM samples are cached and ready for playback, `false` on graceful fallback.
    @discardableResult
    func preloadAsset(key: String, rawData: Data) -> Bool {
        if pcmCache.samples(forKey: key) != nil {
            return true
        }
        guard let decoded = decoder.decodeMono44k1(data: rawData), !decoded.isEmpty else {
            return false
        }
        pcmCache.insert(decoded, forKey: key)
        return true
    }

    /// Processes one in-world audio tick: admits up to `HeadTrackedSpatialAudioPolicy.maxSpatialVoices` (8)
    /// loudest audible voices to `AVAudioEnvironmentNode` (`HRTFHQ`), routes overflow to the stereo
    /// mixer bus, and dispatches `HeadTrackedSpatialAudioPolicy.tickOps` strictly outside `lock`.
    func tick(
        listenerPosition: HeadTrackedSpatialAudioPolicy.Vec3,
        listenerForward: HeadTrackedSpatialAudioPolicy.Vec3,
        listenerUp: HeadTrackedSpatialAudioPolicy.Vec3,
        voices: [InWorldSoundVoiceSnapshot]
    ) {
        lock.lock()
        let canRender = isForeground && !isSessionInterrupted
        let settings = soundSettings
        lock.unlock()

        guard canRender else { return }

        let safeListenerPos = listenerPosition.sanitized()
        #if canImport(AVFoundation)
            environmentNode.listenerPosition = AVAudio3DPoint(
                x: safeListenerPos.x,
                y: safeListenerPos.y,
                z: safeListenerPos.z
            )
        #endif

        let candidates = voices.map {
            HeadTrackedSpatialAudioPolicy.VoiceCandidate(
                channel: $0.channel,
                attenuation: $0.attenuation
            )
        }
        let admitted = HeadTrackedSpatialAudioPolicy.admitSpatialVoices(candidates)
        let spatialSet = Set(admitted.spatial)
        let stereoSet = Set(admitted.stereo)
        let activeSet = spatialSet.union(stereoSet)

        // Build per-channel spatial states and ordered backend ops inside lock, then dispatch outside lock.
        var opsToDispatch: [(HeadTrackedSpatialAudioPolicy.BackendOp, ActiveChannelState, Bool)] = []
        var stoppedNodes: [Int] = []

        lock.lock()
        let removedChannels = activeChannels.keys.filter { !activeSet.contains($0) }
        for channel in removedChannels {
            if let removed = activeChannels.removeValue(forKey: channel) {
                releaseSlotsLocked(for: removed)
                stoppedNodes.append(channel)
            }
        }

        for voice in voices where activeSet.contains(voice.channel) {
            let spatialState = HeadTrackedSpatialAudioPolicy.channelSpatialState(
                listenerPosition: safeListenerPos,
                listenerForward: listenerForward,
                listenerUp: listenerUp,
                source: voice.worldPosition,
                distanceMeters: voice.distanceMeters,
                attenuation: voice.attenuation
            )
            let isSpatial = spatialSet.contains(voice.channel)
            var state = activeChannels[voice.channel] ?? ActiveChannelState(
                snapshot: voice,
                spatialState: spatialState,
                assignedSpatialSlot: nil,
                assignedStereoSlot: nil
            )
            state.snapshot = voice
            state.spatialState = spatialState
            assignSlotsLocked(for: &state, channel: voice.channel, wantsSpatial: isSpatial)
            activeChannels[voice.channel] = state

            let ops = HeadTrackedSpatialAudioPolicy.tickOps(channel: voice.channel, isNew: voice.isNew)
            for op in ops {
                opsToDispatch.append((op, state, isSpatial))
            }
        }
        lock.unlock()

        // Dispatch all AVAudioEngine / AVAudioPlayerNode mutations strictly outside `lock`.
        if !opsToDispatch.isEmpty {
            startEngineIfNeeded()
        }

        for (op, state, isSpatial) in opsToDispatch {
            executeBackendOp(op, state: state, isSpatial: isSpatial, settings: settings)
        }

        if !stoppedNodes.isEmpty {
            #if canImport(AVFoundation)
                for (index, owner) in spatialSlotOwners.enumerated() where owner == nil {
                    spatialSlots[index].stop()
                }
                for (index, owner) in stereoSlotOwners.enumerated() where owner == nil {
                    stereoSlots[index].stop()
                }
            #endif
        }
    }

    // MARK: - Private Audio Graph & Slot Management

    private func configureAudioGraphIfNeeded() {
        #if canImport(AVFoundation)
            guard !isGraphConfigured else { return }
            isGraphConfigured = true

            engine.attach(environmentNode)
            engine.attach(stereoMixerNode)

            environmentNode.distanceAttenuationParameters.distanceAttenuationModel = .inverse
            environmentNode.distanceAttenuationParameters.referenceDistance = BinauralHrtfMixerPolicy.referenceDistance
            environmentNode.distanceAttenuationParameters.maximumDistance = BinauralHrtfMixerPolicy.defaultMaxDistance

            let monoFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: Double(BinauralHrtfMixerPolicy.sampleRateHz),
                channels: 1,
                interleaved: false
            )
            let stereoFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: Double(BinauralHrtfMixerPolicy.sampleRateHz),
                channels: 2,
                interleaved: false
            )

            engine.connect(environmentNode, to: engine.mainMixerNode, format: stereoFormat)
            engine.connect(stereoMixerNode, to: engine.mainMixerNode, format: stereoFormat)

            let spatialCapacity = HeadTrackedSpatialAudioPolicy.maxSpatialVoices
            spatialSlots = (0 ..< spatialCapacity).map { _ in
                let player = AVAudioPlayerNode()
                player.renderingAlgorithm = .HRTFHQ
                engine.attach(player)
                engine.connect(player, to: environmentNode, format: monoFormat)
                return player
            }
            spatialSlotOwners = Array(repeating: nil, count: spatialCapacity)

            let stereoCapacity = HeadTrackedSpatialAudioPolicy.maxSpatialVoices
            stereoSlots = (0 ..< stereoCapacity).map { _ in
                let player = AVAudioPlayerNode()
                engine.attach(player)
                engine.connect(player, to: stereoMixerNode, format: monoFormat)
                return player
            }
            stereoSlotOwners = Array(repeating: nil, count: stereoCapacity)

            environmentNode.outputVolume = currentSpatialBusGain
            stereoMixerNode.outputVolume = currentStereoBusGain
        #endif
    }

    private func assignSlotsLocked(
        for state: inout ActiveChannelState,
        channel: Int,
        wantsSpatial: Bool
    ) {
        #if canImport(AVFoundation)
            if wantsSpatial {
                if state.assignedSpatialSlot == nil,
                   let freeIndex = spatialSlotOwners.firstIndex(where: { $0 == nil }) {
                    spatialSlotOwners[freeIndex] = channel
                    state.assignedSpatialSlot = freeIndex
                }
                // Keep a parallel stereo slot ready so 250 ms route crossfades preserve voices without restarting.
                if state.assignedStereoSlot == nil,
                   let freeStereo = stereoSlotOwners.firstIndex(where: { $0 == nil }) {
                    stereoSlotOwners[freeStereo] = channel
                    state.assignedStereoSlot = freeStereo
                }
            } else {
                if let spatialIdx = state.assignedSpatialSlot {
                    spatialSlotOwners[spatialIdx] = nil
                    state.assignedSpatialSlot = nil
                }
                if state.assignedStereoSlot == nil,
                   let freeStereo = stereoSlotOwners.firstIndex(where: { $0 == nil }) {
                    stereoSlotOwners[freeStereo] = channel
                    state.assignedStereoSlot = freeStereo
                }
            }
        #endif
    }

    private func releaseSlotsLocked(for state: ActiveChannelState) {
        #if canImport(AVFoundation)
            if let spatialIdx = state.assignedSpatialSlot, spatialIdx < spatialSlotOwners.count {
                spatialSlotOwners[spatialIdx] = nil
            }
            if let stereoIdx = state.assignedStereoSlot, stereoIdx < stereoSlotOwners.count {
                stereoSlotOwners[stereoIdx] = nil
            }
        #endif
    }

    private func executeBackendOp(
        _ op: HeadTrackedSpatialAudioPolicy.BackendOp,
        state: ActiveChannelState,
        isSpatial: Bool,
        settings: SoundAudioSettings
    ) {
        #if canImport(AVFoundation)
            let channelGain = effectiveGain(for: state.snapshot, settings: settings)
            let spatialNode = state.assignedSpatialSlot.flatMap { $0 < spatialSlots.count ? spatialSlots[$0] : nil }
            let stereoNode = state.assignedStereoSlot.flatMap { $0 < stereoSlots.count ? stereoSlots[$0] : nil }

            switch op {
            case .play:
                guard let samples = pcmCache.samples(forKey: state.snapshot.assetKey),
                      let buffer = makeMonoBuffer(samples: samples) else {
                    return
                }
                let options: AVAudioPlayerNodeBufferOptions = state.snapshot.looping ? .loops : []
                if isSpatial, let spatialNode {
                    spatialNode.volume = channelGain
                    spatialNode.scheduleBuffer(buffer, at: nil, options: options, completionHandler: nil)
                    if !spatialNode.isPlaying {
                        spatialNode.play()
                    }
                }
                if let stereoNode {
                    stereoNode.volume = channelGain
                    stereoNode.scheduleBuffer(buffer, at: nil, options: options, completionHandler: nil)
                    if !stereoNode.isPlaying {
                        stereoNode.play()
                    }
                }
            case .volume:
                spatialNode?.volume = isSpatial ? channelGain : 0.0
                stereoNode?.volume = channelGain
            case .spatial:
                if let stereoNode {
                    let right = state.spatialState.relativeRight
                    let forward = state.spatialState.relativeForward
                    let horiz = hypot(right, forward)
                    stereoNode.pan = horiz > 1e-4 ? min(1.0, max(-1.0, right / horiz)) : 0.0
                }
            case .sourcePose:
                if isSpatial, let spatialNode {
                    let pos = state.spatialState.worldPosition
                    spatialNode.position = AVAudio3DPoint(x: pos.x, y: pos.y, z: pos.z)
                }
            }
        #endif
    }

    private func effectiveGain(
        for voice: InWorldSoundVoiceSnapshot,
        settings: SoundAudioSettings
    ) -> Float {
        let categoryGain: Float
        switch voice.category {
        case .effect:
            categoryGain = settings.effectiveEffectsGain
        case .ambient:
            categoryGain = settings.effectiveAmbientGain
        }
        let atten = voice.attenuation.isFinite ? min(1.0, max(0.0, voice.attenuation)) : 0.0
        return min(1.0, max(0.0, categoryGain * atten))
    }

    private func updateActiveChannelVolumes() {
        lock.lock()
        let settings = soundSettings
        let snapshotChannels = Array(activeChannels.values)
        lock.unlock()

        #if canImport(AVFoundation)
            for state in snapshotChannels {
                let gain = effectiveGain(for: state.snapshot, settings: settings)
                if let spatialIdx = state.assignedSpatialSlot, spatialIdx < spatialSlots.count {
                    spatialSlots[spatialIdx].volume = gain
                }
                if let stereoIdx = state.assignedStereoSlot, stereoIdx < stereoSlots.count {
                    stereoSlots[stereoIdx].volume = gain
                }
            }
        #endif
    }

    // MARK: - 250 ms Constant-Power Crossfade (Preserve Voices, Never Restart)

    private func beginCrossfade(transition: HeadTrackedSpatialAudioPolicy.RouteTransition) {
        lock.lock()
        cancelCrossfadeTimerLocked()

        let durationMs = max(1, transition.crossfadeMilliseconds)
        let steps = 10
        let intervalMs = max(10, durationMs / steps)
        let targetIsSpatial = (transition.to == .headTrackedHRTF)
        var currentStep = 0

        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(intervalMs))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            currentStep += 1
            let progress = Float(currentStep) / Float(steps)
            let gains = HeadTrackedSpatialAudioPolicy.crossfadeGains(progress: progress)
            let spatialGain = targetIsSpatial ? gains.into : gains.out
            let stereoGain = targetIsSpatial ? gains.out : gains.into

            self.applyBusGains(spatial: spatialGain, stereo: stereoGain)

            if currentStep >= steps {
                self.lock.lock()
                self.cancelCrossfadeTimerLocked()
                self.lock.unlock()
            }
        }
        crossfadeTimer = timer
        timer.resume()
        lock.unlock()
    }

    private func cancelCrossfadeTimerLocked() {
        crossfadeTimer?.cancel()
        crossfadeTimer = nil
    }

    private func applySteadyBusGains(for route: HeadTrackedSpatialAudioPolicy.Route) {
        switch route {
        case .headTrackedHRTF:
            applyBusGains(spatial: 1.0, stereo: 0.0)
        case .stereoFallback:
            applyBusGains(spatial: 0.0, stereo: 1.0)
        }
    }

    private func applyBusGains(spatial: Float, stereo: Float) {
        let clampedSpatial = spatial.isFinite ? min(1.0, max(0.0, spatial)) : 0.0
        let clampedStereo = stereo.isFinite ? min(1.0, max(0.0, stereo)) : 1.0
        lock.lock()
        currentSpatialBusGain = clampedSpatial
        currentStereoBusGain = clampedStereo
        lock.unlock()

        #if canImport(AVFoundation)
            environmentNode.outputVolume = clampedSpatial
            stereoMixerNode.outputVolume = clampedStereo
        #endif
    }

    // MARK: - CMHeadphoneMotionManager & Real-Time Probes

    private func probeStatus(
        userPreferenceEnabled: Bool
    ) -> HeadTrackedSpatialAudioPolicy.Status {
        #if os(iOS)
            let osSupported = true
            let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
            let headphonePorts: Set<AVAudioSession.Port> = [
                .headphones,
                .bluetoothA2DP,
                .bluetoothHFP,
                .bluetoothLE,
                .usbAudio,
            ]
            let routeIsHeadphones = outputs.contains { headphonePorts.contains($0.portType) }
            let systemSpatialEnabled = outputs.contains { $0.isSpatialAudioEnabled }
            let spatializerAvailable = isGraphConfigured && routeIsHeadphones

            #if canImport(CoreMotion)
                let headTrackerAvailable = motionManager.isDeviceMotionAvailable
                let authStatus = CMHeadphoneMotionManager.authorizationStatus()
                let motionAuthorized = (authStatus == .authorized)
            #else
                let headTrackerAvailable = false
                let motionAuthorized = false
            #endif

            return HeadTrackedSpatialAudioPolicy.Status(
                osSupportsHeadTracking: osSupported,
                headTrackerAvailable: headTrackerAvailable,
                motionAuthorized: motionAuthorized,
                routeIsHeadphones: routeIsHeadphones,
                userPreferenceEnabled: userPreferenceEnabled,
                spatializerAvailable: spatializerAvailable,
                systemSpatialEnabled: systemSpatialEnabled
            )
        #elseif os(visionOS)
            let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
            let systemSpatialEnabled = outputs.contains { $0.isSpatialAudioEnabled }
            return HeadTrackedSpatialAudioPolicy.Status(
                osSupportsHeadTracking: true,
                headTrackerAvailable: true,
                motionAuthorized: true,
                routeIsHeadphones: !outputs.isEmpty,
                userPreferenceEnabled: userPreferenceEnabled,
                spatializerAvailable: isGraphConfigured,
                systemSpatialEnabled: systemSpatialEnabled
            )
        #elseif os(macOS)
            #if canImport(CoreMotion)
                let headTrackerAvailable = motionManager.isDeviceMotionAvailable
                let authStatus = CMHeadphoneMotionManager.authorizationStatus()
                let motionAuthorized = (authStatus == .authorized)
            #else
                let headTrackerAvailable = false
                let motionAuthorized = false
            #endif
            return HeadTrackedSpatialAudioPolicy.Status(
                osSupportsHeadTracking: true,
                headTrackerAvailable: headTrackerAvailable,
                motionAuthorized: motionAuthorized,
                routeIsHeadphones: headTrackerAvailable,
                userPreferenceEnabled: userPreferenceEnabled,
                spatializerAvailable: isGraphConfigured && headTrackerAvailable,
                systemSpatialEnabled: headTrackerAvailable
            )
        #else
            return HeadTrackedSpatialAudioPolicy.Status(
                userPreferenceEnabled: userPreferenceEnabled
            )
        #endif
    }

    private func reconcileHeadTracking() {
        #if canImport(CoreMotion) && (os(iOS) || os(macOS))
            lock.lock()
            let statusSnapshot = currentStatus
            let foreground = isForeground
            let interrupted = isSessionInterrupted
            let alreadyRunning = isHeadTrackingRunning
            lock.unlock()

            let shouldTrack = HeadTrackedSpatialAudioPolicy.mayRenderSpatial(
                status: statusSnapshot,
                isForeground: foreground,
                sessionInterrupted: interrupted
            )

            if shouldTrack && !alreadyRunning {
                guard motionManager.isDeviceMotionAvailable else { return }
                lock.lock()
                isHeadTrackingRunning = true
                lock.unlock()
                motionManager.startDeviceMotionUpdates(to: motionQueue) { [weak self] motion, _ in
                    guard let self, let motion else { return }
                    self.handleHeadphoneMotionUpdate(motion)
                }
            } else if !shouldTrack && alreadyRunning {
                stopHeadTracking()
            }
        #endif
    }

    #if canImport(CoreMotion) && (os(iOS) || os(macOS))
        private func handleHeadphoneMotionUpdate(_ motion: CMDeviceMotion) {
            lock.lock()
            let statusSnapshot = currentStatus
            let foreground = isForeground
            let interrupted = isSessionInterrupted
            lock.unlock()

            guard HeadTrackedSpatialAudioPolicy.mayRenderSpatial(
                status: statusSnapshot,
                isForeground: foreground,
                sessionInterrupted: interrupted
            ) else {
                return
            }

            let radToDeg = Float(180.0 / Double.pi)
            let yaw = Float(motion.attitude.yaw) * radToDeg
            let pitch = Float(motion.attitude.pitch) * radToDeg
            let roll = Float(motion.attitude.roll) * radToDeg
            guard yaw.isFinite, pitch.isFinite, roll.isFinite else { return }

            #if canImport(AVFoundation)
                environmentNode.listenerAngularOrientation = AVAudio3DAngularOrientation(
                    yaw: yaw,
                    pitch: pitch,
                    roll: roll
                )
            #endif
        }
    #endif

    private func stopHeadTracking() {
        #if canImport(CoreMotion) && (os(iOS) || os(macOS))
            lock.lock()
            let running = isHeadTrackingRunning
            isHeadTrackingRunning = false
            lock.unlock()

            if running {
                motionManager.stopDeviceMotionUpdates()
            }
        #endif
    }

    // MARK: - Engine Start / Pause Helpers

    private func startEngineIfNeeded() {
        #if canImport(AVFoundation)
            configureAudioGraphIfNeeded()
            guard !engine.isRunning else { return }
            do {
                try engine.start()
            } catch {
                // Best-effort start; stereo/silent fallback remains safe.
            }
        #endif
    }

    private func pauseEngineAndNodes() {
        #if canImport(AVFoundation)
            for node in spatialSlots where node.isPlaying {
                node.pause()
            }
            for node in stereoSlots where node.isPlaying {
                node.pause()
            }
            if engine.isRunning {
                engine.pause()
                engine.stop()
            }
        #endif
    }

    private func resumeAttachedNodes() {
        #if canImport(AVFoundation)
            lock.lock()
            let spatialActiveIndices = spatialSlotOwners.enumerated().compactMap { $0.element != nil ? $0.offset : nil }
            let stereoActiveIndices = stereoSlotOwners.enumerated().compactMap { $0.element != nil ? $0.offset : nil }
            lock.unlock()

            for idx in spatialActiveIndices where idx < spatialSlots.count {
                spatialSlots[idx].play()
            }
            for idx in stereoActiveIndices where idx < stereoSlots.count {
                stereoSlots[idx].play()
            }
        #endif
    }

    #if canImport(AVFoundation)
        private func makeMonoBuffer(samples: [Float]) -> AVAudioPCMBuffer? {
            guard !samples.isEmpty,
                  let format = AVAudioFormat(
                      commonFormat: .pcmFormatFloat32,
                      sampleRate: Double(BinauralHrtfMixerPolicy.sampleRateHz),
                      channels: 1,
                      interleaved: false
                  ),
                  let buffer = AVAudioPCMBuffer(
                      pcmFormat: format,
                      frameCapacity: AVAudioFrameCount(samples.count)
                  ),
                  let channelData = buffer.floatChannelData?[0] else {
                return nil
            }
            buffer.frameLength = AVAudioFrameCount(samples.count)
            for i in 0 ..< samples.count {
                let s = samples[i]
                channelData[i] = s.isFinite ? min(1.0, max(-1.0, s)) : 0.0
            }
            return buffer
        }
    #endif
}

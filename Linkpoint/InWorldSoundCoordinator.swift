// Linkpoint for iOS — native AVAudioEngine + AVAudioEnvironmentNode in-world
// 3D sound coordinator with CMHeadphoneMotionManager head tracking, bounded
// 44.1 kHz mono PCM LRU caching, Ogg Vorbis / WAV decoding, and
// HeadTrackedSpatialAudioPolicy six-gate routing & 250 ms crossfades.
//
// Excluded from `LinkpointCore` in `Package.swift` (matching
// `ParcelAudioStreamCoordinator.swift`) so pure-Swift `swift test` builds stay
// free of AVFoundation and CoreMotion imports. WebRTC voice stays strictly on
// `VoiceParityPolicy.spatialFrame` and is never routed through
// `AVAudioEnvironmentNode`.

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

@MainActor
final class InWorldSoundCoordinator {
    /// Optional async provider for raw sound asset bytes (e.g. from
    /// `ViewerAsset` `?sound_id=<uuid>` or a `linkpoint_base` asset bridge).
    typealias RawSoundAssetProvider = @Sendable (UUID) async -> Data?

    private static let spatialPoolSize = HeadTrackedSpatialAudioPolicy.maxSpatialVoices
    private static let stereoPoolSize = 8
    private static let tickIntervalNanoseconds: UInt64 = 33_000_000 // ~30 Hz

    private let pcmCache = InWorldSoundPcmCache()
    private var stagedClearTracker = StagedSoundClearPolicy.Tracker()
    /// Staged decode files a live `decodeViaAVAudioFile`
    /// still holds; the sweep never deletes these.
    private var inUseStagedFileNames: Set<String> = []
    private let planner = InWorldSoundVoicePlanner()
    private var decoder: InWorldSoundDecoder

    private var settings: SoundAudioSettings = .default
    private var isForeground: Bool = true
    private var isAudioInterrupted: Bool = false
    private var spatialStatus = HeadTrackedSpatialAudioPolicy.Status()
    private var inFlightLoads: Set<UUID> = []
    private var tickTask: Task<Void, Never>?
    private var lastTickUptime: TimeInterval = ProcessInfo.processInfo.systemUptime

    private var cameraPosition: HeadTrackedSpatialAudioPolicy.Vec3?
    private var cameraForward: HeadTrackedSpatialAudioPolicy.Vec3?
    private var cameraUp: HeadTrackedSpatialAudioPolicy.Vec3?
    private var avatarPosition: HeadTrackedSpatialAudioPolicy.Vec3?
    private var avatarForward: HeadTrackedSpatialAudioPolicy.Vec3?

    /// Raw sound asset fetcher wired by `SessionBridge` (defaults to `nil`).
    var rawAssetProvider: RawSoundAssetProvider?

    /// Fired on `@MainActor` whenever `HeadTrackedSpatialAudioPolicy.Status` changes,
    /// along with an optional deduplicated polite atomic VoiceOver announcement.
    var onSpatialStatusChanged: (
        @MainActor (HeadTrackedSpatialAudioPolicy.Status, HeadTrackedSpatialAudioPolicy.Announcement?) -> Void
    )?

    var currentSpatialStatus: HeadTrackedSpatialAudioPolicy.Status {
        spatialStatus
    }

    var cachedClipCount: Int {
        pcmCache.count
    }

    var cachedClipBytes: Int {
        pcmCache.totalBytes
    }

    #if canImport(AVFoundation)
        private let engine = AVAudioEngine()
        private let environmentNode = AVAudioEnvironmentNode()
        private let spatialSubmixer = AVAudioMixerNode()
        private let stereoSubmixer = AVAudioMixerNode()
        private var spatialNodes: [AVAudioPlayerNode] = []
        private var stereoNodes: [AVAudioPlayerNode] = []
        private var activeSpatialSlotByChannel: [Int: Int] = [:]
        private var activeStereoSlotByChannel: [Int: Int] = [:]
        private var monoFormat: AVAudioFormat?
        private var isGraphConfigured = false
    #endif

    #if canImport(CoreMotion) && os(iOS)
        private let headphoneMotionManager = CMHeadphoneMotionManager()
        private let motionQueue: OperationQueue = {
            let queue = OperationQueue()
            queue.name = "linkpoint.ios.headphone-motion"
            queue.maxConcurrentOperationCount = 1
            return queue
        }()

        private var isHeadphoneMotionActive = false
    #endif

    init(externalVorbisDecoder: InWorldSoundDecoder.ExternalVorbisDecode? = nil) {
        self.decoder = InWorldSoundDecoder(externalVorbisDecoder: externalVorbisDecoder)
        refreshSpatialStatus(notify: false)
        // Reap staged decode files orphaned by a previous
        // run's crash/kill (G-694-1); age-gated, so a file
        // staged moments ago is never touched.
        sweepStaleStagedFiles()
    }

    deinit {
        tickTask?.cancel()
        #if canImport(CoreMotion) && os(iOS)
            if isHeadphoneMotionActive {
                headphoneMotionManager.stopDeviceMotionUpdates()
            }
        #endif
        #if canImport(AVFoundation)
            engine.stop()
        #endif
    }

    // MARK: - Settings & External Decoder Registration

    func setExternalVorbisDecoder(_ decode: InWorldSoundDecoder.ExternalVorbisDecode?) {
        decoder.externalVorbisDecoder = decode
    }

    func applySoundAudioSettings(_ next: SoundAudioSettings) {
        let clamped = next.clamped()
        settings = clamped
        planner.updateSettings(clamped)
        refreshListenerPose()
        refreshSpatialStatus(notify: true)
        executeTickNow()
    }

    // MARK: - Listener Pose (Camera / Avatar + Head Tracking)

    func updateListenerPose(
        cameraPosition: HeadTrackedSpatialAudioPolicy.Vec3?,
        cameraForward: HeadTrackedSpatialAudioPolicy.Vec3?,
        cameraUp: HeadTrackedSpatialAudioPolicy.Vec3? = nil,
        avatarPosition: HeadTrackedSpatialAudioPolicy.Vec3?,
        avatarForward: HeadTrackedSpatialAudioPolicy.Vec3?
    ) {
        self.cameraPosition = cameraPosition
        self.cameraForward = cameraForward
        self.cameraUp = cameraUp
        self.avatarPosition = avatarPosition
        self.avatarForward = avatarForward
        refreshListenerPose()
    }

    private func refreshListenerPose() {
        let pose = InWorldListenerPose.resolve(
            earsAtCamera: settings.earsAtCamera,
            cameraPosition: cameraPosition,
            cameraForward: cameraForward,
            cameraUp: cameraUp,
            avatarPosition: avatarPosition,
            avatarForward: avatarForward
        )
        planner.updateListenerPose(pose)
    }

    // MARK: - Lifecycle & Audio Session Integration

    func setForegroundActive(_ foreground: Bool) {
        guard isForeground != foreground else { return }
        isForeground = foreground
        _ = planner.updateLifecycle(isForeground: foreground)
        if !foreground {
            suspendEngineForLifecycle()
        } else if !isAudioInterrupted {
            refreshSpatialStatus(notify: true)
            resumeEngineIfNeeded()
        }
    }

    func handleAudioInterruption(interrupted: Bool, shouldResume: Bool) {
        isAudioInterrupted = interrupted
        _ = planner.updateLifecycle(isInterrupted: interrupted)
        if interrupted {
            suspendEngineForLifecycle()
        } else if shouldResume, isForeground {
            refreshSpatialStatus(notify: true)
            resumeEngineIfNeeded()
        }
    }

    func handleAudioRouteChanged() {
        refreshSpatialStatus(notify: true)
        if isForeground, !isAudioInterrupted {
            executeTickNow()
        }
    }

    func stopAll() {
        tickTask?.cancel()
        tickTask = nil
        planner.removeAllVoices()
        #if canImport(AVFoundation)
            for node in spatialNodes {
                node.stop()
            }
            for node in stereoNodes {
                node.stop()
            }
            activeSpatialSlotByChannel.removeAll()
            activeStereoSlotByChannel.removeAll()
            if engine.isRunning {
                engine.pause()
            }
        #endif
        stopHeadphoneMotionUpdates()
    }

    func clearCache() {
        // Single clear owner (mirror cycle 694): duplicate
        // clears coalesce into the pending generation
        // instead of running a second deletion pass.
        guard let generation = stagedClearTracker.beginClear(
            preserveInUse: true
        ) else {
            return
        }
        pcmCache.removeAll()
        sweepStaleStagedFiles()
        stagedClearTracker.resolve(
            outcome: .completed, generation: generation, preserveInUse: true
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
                    inUseNames: inUseStagedFileNames
                )
            if deletable {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    // MARK: - Second Life Sound Events

    func handleSoundEvent(_ event: InWorldSoundEvent) {
        switch event {
        case .preloadSound(let soundId, _):
            ensureSoundLoaded(soundId)
        case .soundTrigger(let soundId, _, _, _, _, _),
             .attachedSound(let soundId, _, _, _, _, _),
             .gestureSound(let soundId, _, _),
             .uiCue(let soundId, _):
            _ = planner.enqueue(event)
            ensureSoundLoaded(soundId)
            if isForeground, !isAudioInterrupted {
                ensureTickLoopRunning()
                executeTickNow()
            }
        }
    }

    /// Directly registers pre-decoded or raw audio bytes for a sound UUID
    /// (useful for bundled UI cues or `linkpoint_base` asset callbacks).
    @discardableResult
    func ingestRawSoundData(_ data: Data, for soundId: UUID) -> Bool {
        if let decoded = decodeAudioData(data) {
            return pcmCache.insert(decoded, for: soundId)
        }
        return false
    }

    // MARK: - Spatial Status & Six-Gate Evaluation

    func refreshSpatialStatus(notify: Bool) {
        let previous = spatialStatus
        let next = probeSpatialStatus()
        spatialStatus = next
        _ = planner.updateLifecycle(status: next)
        reconcileHeadphoneMotionTracking()
        configureEnvironmentOutputMode()

        if notify {
            let announcement = HeadTrackedSpatialAudioPolicy.announcement(
                for: next,
                previous: previous
            )
            if next != previous || announcement != nil {
                onSpatialStatusChanged?(next, announcement)
            }
        }
    }

    private func probeSpatialStatus() -> HeadTrackedSpatialAudioPolicy.Status {
        var status = HeadTrackedSpatialAudioPolicy.Status()
        status.userPreferenceEnabled = settings.headTrackedSpatialAudioEnabled

        #if os(iOS)
            status.osSupportsHeadTracking = true
            status.spatializerAvailable = true
            let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
            let headphones = outputs.contains { output in
                switch output.portType {
                case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio:
                    return true
                default:
                    return false
                }
            }
            status.routeIsHeadphones = headphones
            status.systemSpatialEnabled = outputs.contains { $0.isSpatialAudioEnabled }
            #if canImport(CoreMotion)
                status.headTrackerAvailable = headphoneMotionManager.isDeviceMotionAvailable
                status.motionAuthorized = CMHeadphoneMotionManager.authorizationStatus() == .authorized
            #endif
        #elseif os(visionOS)
            status.osSupportsHeadTracking = true
            status.spatializerAvailable = true
            status.routeIsHeadphones = true
            status.headTrackerAvailable = true
            status.motionAuthorized = true
            status.systemSpatialEnabled = true
        #else
            status.osSupportsHeadTracking = false
            status.spatializerAvailable = false
        #endif

        return status
    }

    // MARK: - Headphone Motion Tracking (CMHeadphoneMotionManager)

    private func reconcileHeadphoneMotionTracking() {
        #if canImport(CoreMotion) && os(iOS)
            let shouldTrack = HeadTrackedSpatialAudioPolicy.mayRenderSpatial(
                status: spatialStatus,
                isForeground: isForeground,
                sessionInterrupted: isAudioInterrupted
            )
            if shouldTrack, !isHeadphoneMotionActive, headphoneMotionManager.isDeviceMotionAvailable {
                isHeadphoneMotionActive = true
                headphoneMotionManager.startDeviceMotionUpdates(to: motionQueue) { [weak self] motion, _ in
                    guard let motion else { return }
                    let radToDeg = Float(180.0 / Double.pi)
                    let yaw = Float(motion.attitude.yaw) * radToDeg
                    let pitch = Float(motion.attitude.pitch) * radToDeg
                    let roll = Float(motion.attitude.roll) * radToDeg
                    Task { @MainActor [weak self] in
                        self?.applyHeadOrientation(yaw: yaw, pitch: pitch, roll: roll)
                    }
                }
            } else if !shouldTrack, isHeadphoneMotionActive {
                stopHeadphoneMotionUpdates()
            }
        #endif
    }

    private func stopHeadphoneMotionUpdates() {
        #if canImport(CoreMotion) && os(iOS)
            if isHeadphoneMotionActive {
                headphoneMotionManager.stopDeviceMotionUpdates()
                isHeadphoneMotionActive = false
            }
        #endif
        applyHeadOrientation(yaw: 0, pitch: 0, roll: 0)
    }

    private func applyHeadOrientation(yaw: Float, pitch: Float, roll: Float) {
        #if canImport(AVFoundation)
            guard isGraphConfigured else { return }
            let safeYaw = yaw.isFinite ? yaw : 0
            let safePitch = pitch.isFinite ? pitch : 0
            let safeRoll = roll.isFinite ? roll : 0
            environmentNode.listenerAngularOrientation = AVAudio3DAngularOrientation(
                yaw: safeYaw,
                pitch: safePitch,
                roll: safeRoll
            )
        #endif
    }

    // MARK: - AVAudioEngine Graph & Lifecycle

    private func configureGraphIfNeeded() {
        #if canImport(AVFoundation)
            guard !isGraphConfigured else { return }
            guard let format = AVAudioFormat(
                standardFormatWithSampleRate: InWorldSoundDecodedPCM.targetSampleRate,
                channels: 1
            ) else {
                return
            }
            monoFormat = format

            engine.attach(environmentNode)
            engine.attach(spatialSubmixer)
            engine.attach(stereoSubmixer)

            environmentNode.distanceAttenuationParameters.distanceAttenuationModel = .inverse
            environmentNode.distanceAttenuationParameters.referenceDistance =
                InWorldSoundVoicePlanner.referenceDistanceMeters
            environmentNode.distanceAttenuationParameters.maximumDistance =
                InWorldSoundVoicePlanner.maxDistanceMeters
            environmentNode.distanceAttenuationParameters.rolloffFactor = 1.0
            environmentNode.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 0)
            environmentNode.listenerAngularOrientation = AVAudio3DAngularOrientation(
                yaw: 0,
                pitch: 0,
                roll: 0
            )

            spatialNodes = (0 ..< Self.spatialPoolSize).map { _ in
                let node = AVAudioPlayerNode()
                node.renderingAlgorithm = .HRTFHQ
                engine.attach(node)
                engine.connect(node, to: environmentNode, format: format)
                return node
            }

            stereoNodes = (0 ..< Self.stereoPoolSize).map { _ in
                let node = AVAudioPlayerNode()
                engine.attach(node)
                engine.connect(node, to: stereoSubmixer, format: format)
                return node
            }

            engine.connect(environmentNode, to: spatialSubmixer, format: nil)
            engine.connect(spatialSubmixer, to: engine.mainMixerNode, format: nil)
            engine.connect(stereoSubmixer, to: engine.mainMixerNode, format: nil)

            isGraphConfigured = true
            configureEnvironmentOutputMode()
        #endif
    }

    private func configureEnvironmentOutputMode() {
        #if canImport(AVFoundation)
            guard isGraphConfigured else { return }
            let useHrtf = HeadTrackedSpatialAudioPolicy.mayRenderSpatial(
                status: spatialStatus,
                isForeground: isForeground,
                sessionInterrupted: isAudioInterrupted
            )
            environmentNode.outputType = useHrtf ? .headphones : .builtInSpeakers
            let algorithm: AVAudio3DMixingRenderingAlgorithm = useHrtf ? .HRTFHQ : .equalPowerPanning
            for node in spatialNodes {
                node.renderingAlgorithm = algorithm
            }
        #endif
    }

    private func startEngineIfNeeded() -> Bool {
        #if canImport(AVFoundation)
            guard isForeground, !isAudioInterrupted else { return false }
            configureGraphIfNeeded()
            guard isGraphConfigured else { return false }
            if !engine.isRunning {
                engine.prepare()
                do {
                    try engine.start()
                } catch {
                    return false
                }
            }
            return engine.isRunning
        #else
            return false
        #endif
    }

    private func suspendEngineForLifecycle() {
        tickTask?.cancel()
        tickTask = nil
        stopHeadphoneMotionUpdates()
        #if canImport(AVFoundation)
            if engine.isRunning {
                engine.pause()
            }
        #endif
    }

    private func resumeEngineIfNeeded() {
        guard isForeground, !isAudioInterrupted else { return }
        reconcileHeadphoneMotionTracking()
        guard planner.activeVoiceCount > 0 else { return }
        _ = startEngineIfNeeded()
        ensureTickLoopRunning()
        executeTickNow()
    }

    // MARK: - Per-Tick Dispatch (Outside Scene Lock)

    private func ensureTickLoopRunning() {
        guard tickTask == nil else { return }
        lastTickUptime = ProcessInfo.processInfo.systemUptime
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.tickIntervalNanoseconds)
                guard let self, !Task.isCancelled else { break }
                if !self.isForeground || self.isAudioInterrupted || self.planner.activeVoiceCount == 0 {
                    self.tickTask = nil
                    break
                }
                self.executeTickNow()
            }
        }
    }

    private func executeTickNow() {
        let now = ProcessInfo.processInfo.systemUptime
        let deltaMs = max(0, (now - lastTickUptime) * 1_000.0)
        lastTickUptime = now

        let plan = planner.planTick(deltaMilliseconds: deltaMs)
        guard isForeground, !isAudioInterrupted else { return }
        guard !plan.commands.isEmpty else { return }
        guard startEngineIfNeeded() else { return }

        #if canImport(AVFoundation)
            // Smooth 250 ms constant-power crossfade on route changes without
            // restarting active loops.
            if plan.transition != nil {
                spatialSubmixer.outputVolume = plan.spatialCrossfadeGain
                stereoSubmixer.outputVolume = max(plan.stereoCrossfadeGain, 0.25)
            } else {
                spatialSubmixer.outputVolume = 1.0
                stereoSubmixer.outputVolume = 1.0
            }

            let activeChannels = Set(plan.commands.map(\.channel))
            pruneFinishedSlots(activeChannels: activeChannels)

            for command in plan.commands {
                applyVoiceCommand(command)
            }
        #endif
    }

    #if canImport(AVFoundation)
        private func applyVoiceCommand(_ command: InWorldPlannedVoiceCommand) {
            let useSpatialSlot = command.route == .headTrackedHRTF && command.spatialState != nil
            guard let node = resolveNode(for: command.channel, spatial: useSpatialSlot) else {
                return
            }

            // Execute ops strictly in HeadTrackedSpatialAudioPolicy.tickOps order:
            // play/volume -> spatial -> sourcePose.
            for op in command.ops {
                switch op {
                case .play:
                    node.volume = command.effectiveGain
                    scheduleBufferIfCached(
                        soundId: command.soundId,
                        channel: command.channel,
                        looping: command.looping,
                        on: node
                    )
                case .volume:
                    node.volume = command.effectiveGain
                case .spatial:
                    if useSpatialSlot {
                        node.renderingAlgorithm = .HRTFHQ
                    } else {
                        node.pan = command.stereoPan
                    }
                case .sourcePose:
                    if useSpatialSlot, let state = command.spatialState {
                        // Listener-local SL basis (+right, +forward, +up) mapped to
                        // AVAudioEnvironmentNode Y-up coordinates (+X right, +Y up, -Z forward).
                        node.position = AVAudio3DPoint(
                            x: state.relativeRight,
                            y: state.relativeUp,
                            z: -state.relativeForward
                        )
                    }
                }
            }
        }

        private func resolveNode(for channel: Int, spatial: Bool) -> AVAudioPlayerNode? {
            if spatial {
                if let existingSlot = activeSpatialSlotByChannel[channel] {
                    return spatialNodes[existingSlot]
                }
                if let freeSlot = (0 ..< spatialNodes.count).first(where: { slot in
                    !activeSpatialSlotByChannel.values.contains(slot)
                }) {
                    activeSpatialSlotByChannel[channel] = freeSlot
                    return spatialNodes[freeSlot]
                }
            }

            if let existingSlot = activeStereoSlotByChannel[channel] {
                return stereoNodes[existingSlot]
            }
            if let freeSlot = (0 ..< stereoNodes.count).first(where: { slot in
                !activeStereoSlotByChannel.values.contains(slot)
            }) {
                activeStereoSlotByChannel[channel] = freeSlot
                return stereoNodes[freeSlot]
            }
            return nil
        }

        private func pruneFinishedSlots(activeChannels: Set<Int>) {
            for (channel, slot) in activeSpatialSlotByChannel where !activeChannels.contains(channel) {
                spatialNodes[slot].stop()
                activeSpatialSlotByChannel.removeValue(forKey: channel)
            }
            for (channel, slot) in activeStereoSlotByChannel where !activeChannels.contains(channel) {
                stereoNodes[slot].stop()
                activeStereoSlotByChannel.removeValue(forKey: channel)
            }
        }

        private func scheduleBufferIfCached(
            soundId: UUID,
            channel: Int,
            looping: Bool,
            on node: AVAudioPlayerNode
        ) {
            guard let pcm = pcmCache.get(soundId),
                  let buffer = makePcmBuffer(from: pcm) else {
                return
            }
            let options: AVAudioPlayerNodeBufferOptions = looping ? [.loops] : []
            node.scheduleBuffer(buffer, at: nil, options: options) { [weak self] in
                guard !looping else { return }
                Task { @MainActor [weak self] in
                    self?.planner.finishVoice(channel: channel)
                }
            }
            if !node.isPlaying {
                node.play()
            }
        }

        private func makePcmBuffer(from pcm: InWorldSoundDecodedPCM) -> AVAudioPCMBuffer? {
            guard let format = monoFormat,
                  !pcm.samples.isEmpty else {
                return nil
            }
            let frameCount = AVAudioFrameCount(pcm.samples.count)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
                  let channelData = buffer.floatChannelData?[0] else {
                return nil
            }
            buffer.frameLength = frameCount
            pcm.samples.withUnsafeBufferPointer { src in
                guard let base = src.baseAddress else { return }
                channelData.update(from: base, count: pcm.samples.count)
            }
            return buffer
        }
    #endif

    // MARK: - Sound Asset Loading & Decoding

    private func ensureSoundLoaded(_ soundId: UUID) {
        if pcmCache.contains(soundId) || inFlightLoads.contains(soundId) {
            return
        }
        guard let provider = rawAssetProvider else { return }
        inFlightLoads.insert(soundId)
        Task { [weak self] in
            let data = await provider(soundId)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.inFlightLoads.remove(soundId)
                guard let data, !data.isEmpty else { return }
                if self.ingestRawSoundData(data, for: soundId),
                   self.isForeground,
                   !self.isAudioInterrupted {
                    self.executeTickNow()
                }
            }
        }
    }

    private func decodeAudioData(_ data: Data) -> InWorldSoundDecodedPCM? {
        if let decoded = decoder.decode(data) {
            return decoded
        }
        #if canImport(AVFoundation)
            return decodeViaAVAudioFile(data)
        #else
            return nil
        #endif
    }

    #if canImport(AVFoundation)
        private func decodeViaAVAudioFile(_ data: Data) -> InWorldSoundDecodedPCM? {
            let stagedName = StagedSoundClearPolicy
                .stagedFileName(id: UUID())
            let tempUrl = FileManager.default.temporaryDirectory
                .appendingPathComponent(stagedName)
            inUseStagedFileNames.insert(stagedName)
            defer {
                inUseStagedFileNames.remove(stagedName)
                try? FileManager.default.removeItem(at: tempUrl)
            }
            do {
                try data.write(to: tempUrl, options: .atomic)

                let file = try AVAudioFile(forReading: tempUrl)
                let srcFormat = file.processingFormat
                let maxSourceFrames = AVAudioFrameCount(
                    min(
                        Double(file.length),
                        srcFormat.sampleRate * InWorldSoundDecodedPCM.maxDurationSeconds
                    )
                )
                guard maxSourceFrames > 0,
                      let readBuffer = AVAudioPCMBuffer(
                          pcmFormat: srcFormat,
                          frameCapacity: maxSourceFrames
                      ) else {
                    return nil
                }
                try file.read(into: readBuffer, frameCount: maxSourceFrames)
                let framesRead = Int(readBuffer.frameLength)
                let channels = Int(srcFormat.channelCount)
                guard framesRead > 0, channels > 0, let channelData = readBuffer.floatChannelData else {
                    return nil
                }
                var interleaved = [Float](repeating: 0, count: framesRead * channels)
                for frame in 0 ..< framesRead {
                    for ch in 0 ..< channels {
                        interleaved[frame * channels + ch] = channelData[ch][frame]
                    }
                }
                return InWorldSoundDecoder.normalizeToTargetMono(
                    interleaved: interleaved,
                    sourceSampleRate: srcFormat.sampleRate,
                    channels: channels
                )
            } catch {
                return nil
            }
        }
    #endif
}

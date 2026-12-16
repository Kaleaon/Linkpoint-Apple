// Linkpoint for iOS / macOS / visionOS — Hybrid HRTFHQ + software binaural
// in-world sound engine.
//
// Runs one `AVAudioEngine` with two subgraphs:
//   1. `AVAudioEnvironmentNode` (`HRTFHQ`) governed by
//      `HeadTrackedSpatialAudioPolicy` (up to 8 loudest voices with live
//      `CMHeadphoneMotionManager` head orientation when the six-gate AND is active).
//   2. `AVAudioSourceNode` running `BinauralHrtfMixerPolicy.SourceRenderer`
//      (16 slots, 256-frame blocks, zero heap allocations, zero locks on the
//      audio render thread) for standard headphones, built-in speaker stereo
//      fallback, and overflow voices beyond 8.
//
// Constraints & guardrails:
//   - Never reroutes WebRTC voice (`HeadTrackedSpatialAudioPolicy.voiceRerouted == false`).
//   - Never mutates `AVAudioSession` category/mode or interferes with
//     `ParcelAudioPlayerController`.
//   - Suspends immediately on app backgrounding or `AVAudioSession` interruption
//     and re-evaluates routing on foreground return.

#if canImport(AVFAudio)
    import AVFAudio
#endif
#if canImport(CoreMotion) && (os(iOS) || os(macOS))
    import CoreMotion
#endif
import Foundation

@MainActor
final class WorldSoundEngine {
    let sceneController = WorldSoundSceneController()
    private let assetPipeline: WorldSoundAssetPipeline

    /// Invoked on MainActor whenever the derived six-gate spatial status changes.
    var onSpatialStatusChanged: ((HeadTrackedSpatialAudioPolicy.Status) -> Void)?

    #if canImport(AVFAudio)
        private let audioEngine = AVAudioEngine()
        private let environmentNode = AVAudioEnvironmentNode()
        private var hrtfPlayerNodes: [AVAudioPlayerNode] = []
        private var hrtfSlotToChannel: [Int: Int] = [:]
        private var hrtfChannelToSlot: [Int: Int] = [:]
        private var hrtfChannelSoundId: [Int: UUID] = [:]
        private var sourceNode: AVAudioSourceNode?
        private var isGraphConfigured = false
    #endif

    #if canImport(CoreMotion) && (os(iOS) || os(macOS))
        private let headphoneMotionManager = CMHeadphoneMotionManager()
        private let motionQueue: OperationQueue = {
            let q = OperationQueue()
            q.name = "app.linkpoint.world-sound.head-motion"
            q.maxConcurrentOperationCount = 1
            return q
        }()

        private var isMotionActive = false
    #endif

    private var crossfadeTask: Task<Void, Never>?
    private var isForeground = true
    private var isInterrupted = false

    init(assetPipeline: WorldSoundAssetPipeline) {
        self.assetPipeline = assetPipeline
        refreshRouteAndSpatialStatus()
    }

    deinit {
        crossfadeTask?.cancel()
        #if canImport(CoreMotion) && (os(iOS) || os(macOS))
            headphoneMotionManager.stopDeviceMotionUpdates()
        #endif
        #if canImport(AVFAudio)
            audioEngine.stop()
        #endif
    }

    // MARK: - Settings, Lifecycle & Route Changes

    func applySoundAudioSettings(_ settings: SoundAudioSettings) {
        sceneController.applySettings(settings)
        refreshRouteAndSpatialStatus()
        syncHrtfGraph()
        driveCrossfadeIfNeeded()
    }

    func handleRouteChanged() {
        refreshRouteAndSpatialStatus()
        syncHrtfGraph()
        driveCrossfadeIfNeeded()
    }

    func setForeground(_ foreground: Bool) {
        isForeground = foreground
        sceneController.setLifecycle(foreground: foreground, interrupted: isInterrupted)
        if !foreground {
            suspendAudioHardware()
        } else {
            refreshRouteAndSpatialStatus()
            resumeAudioHardwareIfAllowed()
            syncHrtfGraph()
        }
    }

    func setInterrupted(_ interrupted: Bool) {
        isInterrupted = interrupted
        sceneController.setLifecycle(foreground: isForeground, interrupted: interrupted)
        if interrupted {
            suspendAudioHardware()
        } else {
            refreshRouteAndSpatialStatus()
            resumeAudioHardwareIfAllowed()
            syncHrtfGraph()
        }
    }

    func updateListenerPose(_ pose: WorldSoundListenerPose) {
        sceneController.updateListenerPose(pose)
        syncHrtfGraph()
    }

    func stopAllForDisconnect() {
        crossfadeTask?.cancel()
        crossfadeTask = nil
        assetPipeline.cancelInFlight()
        sceneController.stopAll()
        #if canImport(AVFAudio)
            for node in hrtfPlayerNodes {
                node.stop()
            }
            hrtfSlotToChannel.removeAll()
            hrtfChannelToSlot.removeAll()
            hrtfChannelSoundId.removeAll()
        #endif
        suspendAudioHardware()
    }

    // MARK: - In-World Sound Event Dispatch

    func handleEvent(_ event: WorldSoundEvent) {
        switch event {
        case .preloadSound(_, _, let soundIds):
            for soundId in soundIds {
                assetPipeline.preload(soundId: soundId)
            }

        case .attachedSoundGainChange(let objectId, let gain):
            sceneController.handleAttachedSoundGainChange(objectId: objectId, gain: gain)
            syncHrtfGraph()

        case .soundTrigger(let soundId, _, _, let position, let gain, let radius):
            guard !assetPipeline.isBlacklisted(soundId) else { return }
            if let cached = assetPipeline.peekDecoded(soundId: soundId) {
                playLoadedTrigger(
                    soundId: soundId,
                    position: position,
                    gain: gain,
                    radius: radius,
                    clip: cached
                )
            } else {
                Task { [weak self] in
                    guard let self else { return }
                    if case .success(let clip) = await self.assetPipeline.loadClip(soundId: soundId) {
                        self.playLoadedTrigger(
                            soundId: soundId,
                            position: position,
                            gain: gain,
                            radius: radius,
                            clip: clip
                        )
                    }
                }
            }

        case .attachedSound(let objectId, let soundId, _, let position, let gain, let flags, let radius):
            if flags.contains(.stop) {
                sceneController.handleAttachedSound(
                    objectId: objectId,
                    soundId: soundId,
                    position: position,
                    gain: gain,
                    flags: flags,
                    radius: radius,
                    clip: nil
                )
                syncHrtfGraph()
                return
            }
            guard !assetPipeline.isBlacklisted(soundId) else { return }
            if let cached = assetPipeline.peekDecoded(soundId: soundId) {
                playLoadedAttached(
                    objectId: objectId,
                    soundId: soundId,
                    position: position,
                    gain: gain,
                    flags: flags,
                    radius: radius,
                    clip: cached
                )
            } else {
                Task { [weak self] in
                    guard let self else { return }
                    if case .success(let clip) = await self.assetPipeline.loadClip(soundId: soundId) {
                        self.playLoadedAttached(
                            objectId: objectId,
                            soundId: soundId,
                            position: position,
                            gain: gain,
                            flags: flags,
                            radius: radius,
                            clip: clip
                        )
                    }
                }
            }
        }
    }

    // MARK: - Private Playback & Graph Helpers

    private func playLoadedTrigger(
        soundId: UUID,
        position: BinauralHrtfMixerPolicy.Vec3,
        gain: Float,
        radius: Float,
        clip: DecodedSoundClip
    ) {
        resumeAudioHardwareIfAllowed()
        _ = sceneController.playSoundTrigger(
            soundId: soundId,
            position: position,
            gain: gain,
            radius: radius,
            clip: clip
        )
        syncHrtfGraph()
    }

    private func playLoadedAttached(
        objectId: UUID,
        soundId: UUID,
        position: BinauralHrtfMixerPolicy.Vec3,
        gain: Float,
        flags: WorldSoundFlags,
        radius: Float,
        clip: DecodedSoundClip
    ) {
        resumeAudioHardwareIfAllowed()
        _ = sceneController.handleAttachedSound(
            objectId: objectId,
            soundId: soundId,
            position: position,
            gain: gain,
            flags: flags,
            radius: radius,
            clip: clip
        )
        syncHrtfGraph()
    }

    private func refreshRouteAndSpatialStatus() {
        var status = HeadTrackedSpatialAudioPolicy.Status()
        status.userPreferenceEnabled = sceneController.settings.headTrackedSpatialAudioEnabled
        status.spatializerAvailable = true

        var binauralRoute: BinauralHrtfMixerPolicy.Route = .builtInSpeaker

        #if os(iOS) || os(visionOS)
            status.osSupportsHeadTracking = true
            let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
            var hasHeadphones = false
            var spatialEnabled = false
            for port in outputs {
                switch port.portType {
                case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio, .airPlay:
                    hasHeadphones = true
                default:
                    break
                }
                if port.isSpatialAudioEnabled {
                    spatialEnabled = true
                }
            }
            status.routeIsHeadphones = hasHeadphones
            status.systemSpatialEnabled = spatialEnabled
            binauralRoute = hasHeadphones ? .headphones : .builtInSpeaker
        #elseif os(macOS)
            status.osSupportsHeadTracking = true
            let hasTracker = headphoneMotionManager.isDeviceMotionAvailable
            status.routeIsHeadphones = hasTracker
            status.systemSpatialEnabled = hasTracker
            binauralRoute = hasTracker ? .headphones : .builtInSpeaker
        #endif

        #if canImport(CoreMotion) && (os(iOS) || os(macOS))
            status.headTrackerAvailable = headphoneMotionManager.isDeviceMotionAvailable
            let auth = CMHeadphoneMotionManager.authorizationStatus()
            status.motionAuthorized = (auth == .authorized || auth == .notDetermined)
        #else
            status.headTrackerAvailable = false
            status.motionAuthorized = false
        #endif

        sceneController.applySpatialStatus(status, binauralRoute: binauralRoute)
        onSpatialStatusChanged?(status)
        reconcileHeadMotionUpdates()
    }

    private func reconcileHeadMotionUpdates() {
        #if canImport(CoreMotion) && (os(iOS) || os(macOS))
            let shouldTrack = sceneController.mayRenderHrtfHq
                && headphoneMotionManager.isDeviceMotionAvailable
            if shouldTrack && !isMotionActive {
                isMotionActive = true
                headphoneMotionManager.startDeviceMotionUpdates(to: motionQueue) { [weak self] motion, _ in
                    guard let motion else { return }
                    let q = motion.attitude.quaternion
                    let yawDeg = Float(motion.attitude.yaw * 180.0 / Double.pi)
                    let pitchDeg = Float(motion.attitude.pitch * 180.0 / Double.pi)
                    let rollDeg = Float(motion.attitude.roll * 180.0 / Double.pi)
                    let delta = BinauralHrtfMixerPolicy.Quaternion(
                        x: Float(q.x),
                        y: Float(q.y),
                        z: Float(q.z),
                        w: Float(q.w)
                    )
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.sceneController.updateHeadRotation(delta)
                        #if canImport(AVFAudio)
                            self.environmentNode.listenerAngularOrientation = AVAudio3DAngularOrientation(
                                yaw: yawDeg,
                                pitch: pitchDeg,
                                roll: rollDeg
                            )
                        #endif
                    }
                }
            } else if !shouldTrack && isMotionActive {
                headphoneMotionManager.stopDeviceMotionUpdates()
                isMotionActive = false
                sceneController.updateHeadRotation(.identity)
                #if canImport(AVFAudio)
                    environmentNode.listenerAngularOrientation = AVAudio3DAngularOrientation(
                        yaw: 0,
                        pitch: 0,
                        roll: 0
                    )
                #endif
            }
        #endif
    }

    private func configureAudioGraphIfNeeded() {
        #if canImport(AVFAudio)
            guard !isGraphConfigured else { return }
            guard let stereoFormat = AVAudioFormat(
                      standardFormatWithSampleRate: Double(BinauralHrtfMixerPolicy.sampleRateHz),
                      channels: 2
                  ),
                  let monoFormat = AVAudioFormat(
                      standardFormatWithSampleRate: Double(BinauralHrtfMixerPolicy.sampleRateHz),
                      channels: 1
                  )
            else {
                return
            }

            // Subgraph A: AVAudioEnvironmentNode (HRTFHQ, up to 8 spatial player nodes)
            environmentNode.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 0)
            environmentNode.distanceAttenuationParameters.distanceAttenuationModel = .inverse
            environmentNode.distanceAttenuationParameters.referenceDistance = BinauralHrtfMixerPolicy.referenceDistance
            environmentNode.distanceAttenuationParameters.maximumDistance = BinauralHrtfMixerPolicy.defaultMaxDistance
            audioEngine.attach(environmentNode)
            audioEngine.connect(environmentNode, to: audioEngine.mainMixerNode, format: stereoFormat)

            hrtfPlayerNodes = (0 ..< HeadTrackedSpatialAudioPolicy.maxSpatialVoices).map { _ in
                let player = AVAudioPlayerNode()
                player.renderingAlgorithm = .HRTFHQ
                audioEngine.attach(player)
                audioEngine.connect(player, to: environmentNode, format: monoFormat)
                return player
            }

            // Subgraph B: AVAudioSourceNode running lock-free BinauralHrtfMixerPolicy.SourceRenderer
            let renderState = sceneController.renderState
            let node = AVAudioSourceNode(format: stereoFormat) { _, _, frameCount, audioBufferList -> OSStatus in
                let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
                guard abl.count >= 2,
                      let leftPtr = abl[0].mData?.assumingMemoryBound(to: Float.self),
                      let rightPtr = abl[1].mData?.assumingMemoryBound(to: Float.self)
                else {
                    return noErr
                }
                renderState.render(
                    leftOut: leftPtr,
                    rightOut: rightPtr,
                    frameCount: Int(frameCount)
                )
                return noErr
            }
            sourceNode = node
            audioEngine.attach(node)
            audioEngine.connect(node, to: audioEngine.mainMixerNode, format: stereoFormat)
            isGraphConfigured = true
        #endif
    }

    private func resumeAudioHardwareIfAllowed() {
        guard isForeground, !isInterrupted else { return }
        #if canImport(AVFAudio)
            configureAudioGraphIfNeeded()
            guard isGraphConfigured else { return }
            if !audioEngine.isRunning {
                try? audioEngine.start()
            }
        #endif
        reconcileHeadMotionUpdates()
    }

    private func suspendAudioHardware() {
        #if canImport(CoreMotion) && (os(iOS) || os(macOS))
            if isMotionActive {
                headphoneMotionManager.stopDeviceMotionUpdates()
                isMotionActive = false
            }
        #endif
        #if canImport(AVFAudio)
            if audioEngine.isRunning {
                audioEngine.pause()
            }
        #endif
    }

    private func driveCrossfadeIfNeeded() {
        guard sceneController.activeCrossfade != nil else { return }
        crossfadeTask?.cancel()
        crossfadeTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.sceneController.activeCrossfade != nil {
                try? await Task.sleep(nanoseconds: 16_000_000)
                guard !Task.isCancelled else { break }
                self.sceneController.advanceCrossfade(deltaMs: 16)
                self.syncHrtfGraph()
            }
        }
    }

    private func syncHrtfGraph() {
        #if canImport(AVFAudio)
            guard isGraphConfigured else { return }
            environmentNode.outputVolume = sceneController.hrtfSubgraphGain

            let directives = sceneController.lastHrtfHqDirectives
            let activeChannels = Set(directives.map(\.channel))

            // Release HRTFHQ slots whose channels are no longer in the top 8.
            for (channel, slot) in hrtfChannelToSlot where !activeChannels.contains(channel) {
                hrtfPlayerNodes[slot].stop()
                hrtfChannelToSlot.removeValue(forKey: channel)
                hrtfSlotToChannel.removeValue(forKey: slot)
                hrtfChannelSoundId.removeValue(forKey: channel)
            }

            guard sceneController.mayRenderHrtfHq || sceneController.activeCrossfade != nil else {
                return
            }

            for directive in directives {
                let slot: Int
                if let existingSlot = hrtfChannelToSlot[directive.channel] {
                    slot = existingSlot
                } else if let freeSlot = (0 ..< hrtfPlayerNodes.count).first(where: { hrtfSlotToChannel[$0] == nil }) {
                    slot = freeSlot
                    hrtfChannelToSlot[directive.channel] = slot
                    hrtfSlotToChannel[slot] = directive.channel
                } else {
                    continue
                }

                let player = hrtfPlayerNodes[slot]
                // Map SL listener-local (+x right, +y forward, +z up) to AVAudio3DPoint (+x right, +y up, -z forward).
                player.position = AVAudio3DPoint(
                    x: directive.spatialState.relativeRight,
                    y: directive.spatialState.relativeUp,
                    z: -directive.spatialState.relativeForward
                )
                player.volume = directive.gain

                let needsSchedule = hrtfChannelSoundId[directive.channel] != directive.soundId || !player.isPlaying
                if needsSchedule,
                   let clip = assetPipeline.peekDecoded(soundId: directive.soundId),
                   let buffer = makeMonoBuffer(from: clip) {
                    hrtfChannelSoundId[directive.channel] = directive.soundId
                    let options: AVAudioPlayerNodeBufferOptions = directive.loop ? [.loops] : []
                    player.scheduleBuffer(buffer, at: nil, options: options, completionHandler: nil)
                    if audioEngine.isRunning && !player.isPlaying {
                        player.play()
                    }
                }
            }
        #endif
    }

    #if canImport(AVFAudio)
        private func makeMonoBuffer(from clip: DecodedSoundClip) -> AVAudioPCMBuffer? {
            guard !clip.samples.isEmpty,
                  let format = AVAudioFormat(
                      standardFormatWithSampleRate: Double(clip.sampleRateHz),
                      channels: 1
                  ),
                  let buffer = AVAudioPCMBuffer(
                      pcmFormat: format,
                      frameCapacity: AVAudioFrameCount(clip.samples.count)
                  ),
                  let dst = buffer.floatChannelData?[0]
            else {
                return nil
            }
            buffer.frameLength = AVAudioFrameCount(clip.samples.count)
            clip.samples.withUnsafeBufferPointer { src in
                guard let base = src.baseAddress else { return }
                dst.update(from: base, count: src.count)
            }
            return buffer
        }
    #endif
}

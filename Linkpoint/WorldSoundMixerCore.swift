// Linkpoint for iOS — Lock-free software binaural/stereo render core and
// hybrid HRTFHQ + binaural scene/routing controller.
//
// Pure Swift + Foundation + C11 atomics (`CLinkpointVorbis`) so `LinkpointCore`
// compiles and unit-tests on Linux and macOS without AVFoundation.
//
// Guarantees for the real-time `AVAudioSourceNode` render callback:
//   - Zero heap allocations during `render(leftOut:rightOut:frameCount:)`.
//   - Zero locks acquired on the audio render thread (C11 acquire/release SPSC).
//   - All non-finite gains, positions, and PCM samples sanitized via
//     `BinauralHrtfMixerPolicy`.
//   - Never reroutes WebRTC voice (`HeadTrackedSpatialAudioPolicy.voiceRerouted == false`).

#if canImport(CLinkpointVorbis)
    import CLinkpointVorbis
#endif
import Foundation

// MARK: - Lock-Free SPSC Command Ring (Control Thread -> Audio Thread)

/// Fixed-size value-type command passed lock-free from control thread to audio render thread.
struct WorldSoundRenderCommand {
    enum Kind: UInt8 {
        case noop = 0
        case startVoice = 1
        case updateVoice = 2
        case stopVoice = 3
        case setOutputGain = 4
        case setSuspended = 5
    }

    var kind: Kind = .noop
    var slot: Int = 0
    var channel: Int = 0
    var sampleBase: UnsafePointer<Float>?
    var sampleCount: Int = 0
    var startOffset: Int = 0
    var loop: Bool = false
    var useBinaural: Bool = false
    var targetGain: Float = 0
    var panLeftGain: Float = 1
    var panRightGain: Float = 1
    var coefficients: BinauralHrtfMixerPolicy.Coefficients = BinauralHrtfMixerPolicy.coefficients(
        azimuthRad: 0,
        elevationRad: 0,
        distanceMeters: 1
    )
    var suspended: Bool = false
}

/// Lock-free single-producer / single-consumer ring buffer backed by C11
/// acquire/release atomics (`lp_atomic_u32_*`). Zero allocations after `init`.
final class WorldSoundCommandQueue {
    static let capacity = 128 // Power of two
    private static let mask: UInt32 = UInt32(capacity - 1)

    private let buffer: UnsafeMutablePointer<WorldSoundRenderCommand>
    private let head: UnsafeMutablePointer<lp_atomic_u32_t>
    private let tail: UnsafeMutablePointer<lp_atomic_u32_t>

    init() {
        buffer = UnsafeMutablePointer<WorldSoundRenderCommand>.allocate(capacity: Self.capacity)
        buffer.initialize(repeating: WorldSoundRenderCommand(), count: Self.capacity)
        head = UnsafeMutablePointer<lp_atomic_u32_t>.allocate(capacity: 1)
        head.initialize(to: lp_atomic_u32_t(value: 0))
        tail = UnsafeMutablePointer<lp_atomic_u32_t>.allocate(capacity: 1)
        tail.initialize(to: lp_atomic_u32_t(value: 0))
    }

    deinit {
        buffer.deinitialize(count: Self.capacity)
        buffer.deallocate()
        head.deinitialize(count: 1)
        head.deallocate()
        tail.deinitialize(count: 1)
        tail.deallocate()
    }

    /// Producer-only (control thread): enqueues a command if space is available.
    @discardableResult
    func enqueue(_ command: WorldSoundRenderCommand) -> Bool {
        let t = lp_atomic_u32_load_relaxed(tail)
        let next = (t &+ 1) & Self.mask
        let h = lp_atomic_u32_load_acquire(head)
        guard next != h else { return false }
        buffer[Int(t)] = command
        lp_atomic_u32_store_release(tail, next)
        return true
    }

    /// Consumer-only (audio render thread): pops next command, or nil if empty.
    func dequeue() -> WorldSoundRenderCommand? {
        let h = lp_atomic_u32_load_relaxed(head)
        let t = lp_atomic_u32_load_acquire(tail)
        guard h != t else { return nil }
        let cmd = buffer[Int(h)]
        lp_atomic_u32_store_release(head, (h &+ 1) & Self.mask)
        return cmd
    }
}

/// Lock-free SPSC queue of finished channel IDs (Audio Thread -> Control Thread).
final class WorldSoundFinishedQueue {
    static let capacity = 64
    private static let mask: UInt32 = UInt32(capacity - 1)

    private let buffer: UnsafeMutablePointer<Int>
    private let head: UnsafeMutablePointer<lp_atomic_u32_t>
    private let tail: UnsafeMutablePointer<lp_atomic_u32_t>

    init() {
        buffer = UnsafeMutablePointer<Int>.allocate(capacity: Self.capacity)
        buffer.initialize(repeating: 0, count: Self.capacity)
        head = UnsafeMutablePointer<lp_atomic_u32_t>.allocate(capacity: 1)
        head.initialize(to: lp_atomic_u32_t(value: 0))
        tail = UnsafeMutablePointer<lp_atomic_u32_t>.allocate(capacity: 1)
        tail.initialize(to: lp_atomic_u32_t(value: 0))
    }

    deinit {
        buffer.deinitialize(count: Self.capacity)
        buffer.deallocate()
        head.deinitialize(count: 1)
        head.deallocate()
        tail.deinitialize(count: 1)
        tail.deallocate()
    }

    func pushFinished(channel: Int) {
        let t = lp_atomic_u32_load_relaxed(tail)
        let next = (t &+ 1) & Self.mask
        let h = lp_atomic_u32_load_acquire(head)
        guard next != h else { return }
        buffer[Int(t)] = channel
        lp_atomic_u32_store_release(tail, next)
    }

    func drainFinished(into out: inout [Int]) {
        while true {
            let h = lp_atomic_u32_load_relaxed(head)
            let t = lp_atomic_u32_load_acquire(tail)
            if h == t { break }
            out.append(buffer[Int(h)])
            lp_atomic_u32_store_release(head, (h &+ 1) & Self.mask)
        }
    }
}

// MARK: - Zero-Allocation Audio-Thread Render State

/// Real-time audio-thread DSP engine running 16 `BinauralHrtfMixerPolicy.SourceRenderer`
/// slots in 256-frame blocks. Performs zero heap allocations and acquires zero locks.
final class WorldSoundRenderState: @unchecked Sendable {
    private struct RenderSlot {
        var active: Bool = false
        var channel: Int = 0
        var sampleBase: UnsafePointer<Float>?
        var sampleCount: Int = 0
        var cursor: Int = 0
        var loop: Bool = false
        var useBinaural: Bool = false
        var targetGain: Float = 0
        var stereoCurrentGain: Float = 0
        var panLeftGain: Float = 1
        var panRightGain: Float = 1
        var coefficients: BinauralHrtfMixerPolicy.Coefficients = BinauralHrtfMixerPolicy.coefficients(
            azimuthRad: 0,
            elevationRad: 0,
            distanceMeters: 1
        )
        var tailRemaining: Int = 0
        var drainingTail: Bool = false
        var renderer = BinauralHrtfMixerPolicy.SourceRenderer()

        mutating func reset() {
            active = false
            channel = 0
            sampleBase = nil
            sampleCount = 0
            cursor = 0
            loop = false
            useBinaural = false
            targetGain = 0
            stereoCurrentGain = 0
            panLeftGain = 1
            panRightGain = 1
            tailRemaining = 0
            drainingTail = false
            renderer.reset()
        }
    }

    let commandQueue = WorldSoundCommandQueue()
    let finishedQueue = WorldSoundFinishedQueue()

    private let maxSlots = BinauralHrtfMixerPolicy.maxSources
    private let blockFrames = BinauralHrtfMixerPolicy.blockFrames
    private var slots: [RenderSlot]
    private var scratchMono: [Float]
    private var scratchMix: [Float]
    private var outputGain: Float = 1.0
    private var currentOutputGain: Float = 1.0
    private var suspended: Bool = false

    init() {
        slots = Array(repeating: RenderSlot(), count: BinauralHrtfMixerPolicy.maxSources)
        scratchMono = Array(repeating: 0, count: BinauralHrtfMixerPolicy.blockFrames)
        scratchMix = Array(repeating: 0, count: BinauralHrtfMixerPolicy.blockFrames * 2)
    }

    /// Audio-thread render entry point (non-interleaved stereo `leftOut` / `rightOut`).
    /// Zero heap allocations, zero locks, all non-finite inputs sanitized.
    func render(
        leftOut: UnsafeMutablePointer<Float>,
        rightOut: UnsafeMutablePointer<Float>,
        frameCount: Int
    ) {
        drainCommands()

        guard frameCount > 0 else { return }
        if suspended {
            for i in 0 ..< frameCount {
                leftOut[i] = 0
                rightOut[i] = 0
            }
            return
        }

        var rendered = 0
        while rendered < frameCount {
            let chunk = min(blockFrames, frameCount - rendered)
            renderChunk(
                leftOut: leftOut.advanced(by: rendered),
                rightOut: rightOut.advanced(by: rendered),
                frames: chunk
            )
            rendered += chunk
        }
    }

    private func drainCommands() {
        while let cmd = commandQueue.dequeue() {
            switch cmd.kind {
            case .noop:
                break
            case .startVoice:
                guard cmd.slot >= 0, cmd.slot < maxSlots else { continue }
                var slot = slots[cmd.slot]
                let isSameChannel = slot.active && slot.channel == cmd.channel
                if !isSameChannel {
                    slot.reset()
                }
                slot.active = cmd.sampleBase != nil && cmd.sampleCount > 0
                slot.channel = cmd.channel
                slot.sampleBase = cmd.sampleBase
                slot.sampleCount = max(0, cmd.sampleCount)
                slot.cursor = min(max(0, cmd.startOffset), max(0, cmd.sampleCount - 1))
                slot.loop = cmd.loop
                slot.useBinaural = cmd.useBinaural
                slot.targetGain = BinauralHrtfMixerPolicy.clamped01(cmd.targetGain)
                slot.panLeftGain = BinauralHrtfMixerPolicy.clamped01(cmd.panLeftGain)
                slot.panRightGain = BinauralHrtfMixerPolicy.clamped01(cmd.panRightGain)
                slot.coefficients = cmd.coefficients
                slot.drainingTail = false
                slot.tailRemaining = 0
                slots[cmd.slot] = slot
            case .updateVoice:
                guard cmd.slot >= 0, cmd.slot < maxSlots else { continue }
                guard slots[cmd.slot].active, slots[cmd.slot].channel == cmd.channel else { continue }
                slots[cmd.slot].targetGain = BinauralHrtfMixerPolicy.clamped01(cmd.targetGain)
                slots[cmd.slot].useBinaural = cmd.useBinaural
                slots[cmd.slot].panLeftGain = BinauralHrtfMixerPolicy.clamped01(cmd.panLeftGain)
                slots[cmd.slot].panRightGain = BinauralHrtfMixerPolicy.clamped01(cmd.panRightGain)
                slots[cmd.slot].coefficients = cmd.coefficients
            case .stopVoice:
                guard cmd.slot >= 0, cmd.slot < maxSlots else { continue }
                if slots[cmd.slot].active && slots[cmd.slot].channel == cmd.channel {
                    slots[cmd.slot].reset()
                }
            case .setOutputGain:
                outputGain = BinauralHrtfMixerPolicy.clamped01(cmd.targetGain)
            case .setSuspended:
                suspended = cmd.suspended
            }
        }
    }

    private func renderChunk(
        leftOut: UnsafeMutablePointer<Float>,
        rightOut: UnsafeMutablePointer<Float>,
        frames: Int
    ) {
        let mixLen = frames * 2
        for i in 0 ..< mixLen {
            scratchMix[i] = 0
        }

        for slotIdx in 0 ..< maxSlots {
            guard slots[slotIdx].active else { continue }
            renderSlot(index: slotIdx, frames: frames)
        }

        let targetOut = BinauralHrtfMixerPolicy.clamped01(outputGain)
        var gain = currentOutputGain
        let gainStep = (targetOut - gain) / Float(frames)
        for i in 0 ..< frames {
            gain += gainStep
            let l = BinauralHrtfMixerPolicy.softLimit(
                BinauralHrtfMixerPolicy.finiteOrZero(scratchMix[i * 2]) * gain
            )
            let r = BinauralHrtfMixerPolicy.softLimit(
                BinauralHrtfMixerPolicy.finiteOrZero(scratchMix[i * 2 + 1]) * gain
            )
            leftOut[i] = l
            rightOut[i] = r
        }
        currentOutputGain = targetOut
    }

    private func renderSlot(index: Int, frames: Int) {
        var slot = slots[index]
        guard let base = slot.sampleBase, slot.sampleCount > 0 else {
            let finishedChannel = slot.channel
            slot.reset()
            slots[index] = slot
            finishedQueue.pushFinished(channel: finishedChannel)
            return
        }

        var filled = 0
        if !slot.drainingTail {
            while filled < frames {
                if slot.cursor >= slot.sampleCount {
                    if slot.loop {
                        slot.cursor = 0
                    } else {
                        slot.drainingTail = true
                        slot.tailRemaining = slot.useBinaural
                            ? BinauralHrtfMixerPolicy.tailFlushFrames(coefficients: slot.coefficients)
                            : 0
                        break
                    }
                }
                let raw = base[slot.cursor]
                scratchMono[filled] = raw.isFinite ? min(1, max(-1, raw)) : 0
                slot.cursor += 1
                filled += 1
            }
        }

        // Pad remaining frames in block with zeros while draining ITD/filter tail.
        var finishedNow = false
        if filled < frames {
            for i in filled ..< frames {
                scratchMono[i] = 0
            }
            if slot.drainingTail {
                let tailConsumed = frames - filled
                slot.tailRemaining -= tailConsumed
                if slot.tailRemaining <= 0 {
                    finishedNow = true
                }
            }
        }

        if slot.useBinaural {
            // Zero-allocation render using pre-allocated scratchMono/scratchMix.
            // Note: pass full scratchMono/scratchMix only when frames == blockFrames;
            // for partial trailing blocks, zero-tail frames beyond `frames` are ignored
            // by renderChunk reading only `0 ..< frames`.
            if frames == blockFrames {
                slot.renderer.render(
                    mono: scratchMono,
                    targetGain: slot.targetGain,
                    coefficients: slot.coefficients,
                    into: &scratchMix
                )
            } else {
                for i in frames ..< blockFrames {
                    scratchMono[i] = 0
                }
                slot.renderer.render(
                    mono: scratchMono,
                    targetGain: slot.targetGain,
                    coefficients: slot.coefficients,
                    into: &scratchMix
                )
            }
        } else {
            // Constant-power stereo panning (no binaural cues on built-in speaker).
            let goal = BinauralHrtfMixerPolicy.clamped01(slot.targetGain)
            var g = slot.stereoCurrentGain
            let gStep = (goal - g) / Float(frames)
            let pL = slot.panLeftGain
            let pR = slot.panRightGain
            for i in 0 ..< frames {
                g += gStep
                let s = scratchMono[i] * g
                scratchMix[i * 2] += s * pL
                scratchMix[i * 2 + 1] += s * pR
            }
            slot.stereoCurrentGain = goal
        }

        if finishedNow {
            let finishedChannel = slot.channel
            slot.reset()
            slots[index] = slot
            finishedQueue.pushFinished(channel: finishedChannel)
        } else {
            slots[index] = slot
        }
    }
}

// MARK: - Hybrid HRTFHQ + Binaural Scene & Routing Controller

/// Listener pose supplied by `SessionBridge` (camera eye/forward when
/// `earsAtCamera == true`, avatar position/heading when `false`).
struct WorldSoundListenerPose: Equatable, Sendable {
    var position: BinauralHrtfMixerPolicy.Vec3 = .zero
    var forward: BinauralHrtfMixerPolicy.Vec3 = BinauralHrtfMixerPolicy.Vec3(x: 1, y: 0, z: 0)
    var up: BinauralHrtfMixerPolicy.Vec3 = BinauralHrtfMixerPolicy.Vec3(x: 0, y: 0, z: 1)
}

/// Snapshot of an active voice routed to the `AVAudioEnvironmentNode` (`HRTFHQ`) subgraph.
struct HrtfHqVoiceDirective: Equatable {
    let channel: Int
    let soundId: UUID
    let spatialState: HeadTrackedSpatialAudioPolicy.ChannelSpatialState
    let ops: [HeadTrackedSpatialAudioPolicy.BackendOp]
    let loop: Bool
    let gain: Float
}

/// Active route crossfade state driven by `HeadTrackedSpatialAudioPolicy.transition`
/// and `HeadTrackedSpatialAudioPolicy.crossfadeGains(progress:)`.
struct ActiveRouteCrossfade: Equatable {
    let transition: HeadTrackedSpatialAudioPolicy.RouteTransition
    var elapsedMilliseconds: Float = 0

    var progress: Float {
        guard transition.crossfadeMilliseconds > 0 else { return 1 }
        return min(1, max(0, elapsedMilliseconds / Float(transition.crossfadeMilliseconds)))
    }

    var isComplete: Bool {
        progress >= 1.0
    }

    var gains: (out: Float, into: Float) {
        HeadTrackedSpatialAudioPolicy.crossfadeGains(progress: progress)
    }
}

/// Pure-Swift scene and routing controller shared by `WorldSoundEngine` and XCTests.
/// Coordinates `HeadTrackedSpatialAudioPolicy` (six-gate `HRTFHQ`, 8-voice admission,
/// 250 ms crossfade preserving active voices) and `BinauralHrtfMixerPolicy` (16-slot
/// software binaural / stereo fallback, distance + `llSetSoundRadius` attenuation).
final class WorldSoundSceneController {
    struct VoiceRecord {
        let channel: Int
        let objectId: UUID?
        let soundId: UUID
        let kind: WorldSoundChannelKind
        var position: BinauralHrtfMixerPolicy.Vec3
        var baseGain: Float
        var radius: Float
        var loop: Bool
        var clip: DecodedSoundClip
        var renderSlot: Int?
        var assignedToHrtfHq: Bool = false
        var hasStartedOnHrtfHq: Bool = false
    }

    let renderState = WorldSoundRenderState()

    private(set) var settings: SoundAudioSettings = .default
    private(set) var spatialStatus: HeadTrackedSpatialAudioPolicy.Status = .init()
    private(set) var binauralRoute: BinauralHrtfMixerPolicy.Route = .builtInSpeaker
    private(set) var isForeground: Bool = true
    private(set) var isSessionInterrupted: Bool = false
    private(set) var listenerPose: WorldSoundListenerPose = .init()
    private(set) var headRotationDelta: BinauralHrtfMixerPolicy.Quaternion = .identity
    private(set) var activeCrossfade: ActiveRouteCrossfade?
    private(set) var lastHrtfHqDirectives: [HrtfHqVoiceDirective] = []
    private(set) var lastStereoOverflowChannels: [Int] = []
    private(set) var hrtfSubgraphGain: Float = 0
    private(set) var softwareSubgraphGain: Float = 1

    private var nextChannelId: Int = 1
    private var voices: [Int: VoiceRecord] = [:]
    private var attachedByObjectId: [UUID: Int] = [:]
    /// Retains clips recently stopped so the lock-free audio thread never dereferences freed memory.
    private var retiredClips: [DecodedSoundClip] = []
    private var finishedScratch: [Int] = []

    /// Guaranteed invariant: in-world sound never reroutes WebRTC voice.
    var voiceRerouted: Bool {
        HeadTrackedSpatialAudioPolicy.voiceRerouted
    }

    var activeVoiceCount: Int {
        voices.count
    }

    var activeMode: BinauralHrtfMixerPolicy.Mode {
        BinauralHrtfMixerPolicy.mode(
            foreground: isForeground,
            interrupted: isSessionInterrupted,
            route: binauralRoute,
            decoderAvailable: OggVorbisDecoder.isAvailable,
            headTrackingAvailable: spatialStatus.headTrackerAvailable && spatialStatus.motionAuthorized
        )
    }

    var mayRenderHrtfHq: Bool {
        HeadTrackedSpatialAudioPolicy.mayRenderSpatial(
            status: spatialStatus,
            isForeground: isForeground,
            sessionInterrupted: isSessionInterrupted
        )
    }

    // MARK: - Settings, Lifecycle & Route Updates

    func applySettings(_ next: SoundAudioSettings) {
        let clamped = next.clamped()
        settings = clamped
        var updatedStatus = spatialStatus
        updatedStatus.userPreferenceEnabled = clamped.headTrackedSpatialAudioEnabled
        applySpatialStatus(updatedStatus, binauralRoute: binauralRoute)
    }

    func applySpatialStatus(
        _ nextStatus: HeadTrackedSpatialAudioPolicy.Status,
        binauralRoute nextRoute: BinauralHrtfMixerPolicy.Route
    ) {
        let previousStatus = spatialStatus
        spatialStatus = nextStatus
        binauralRoute = nextRoute

        if let transition = HeadTrackedSpatialAudioPolicy.transition(from: previousStatus, to: nextStatus) {
            // Preserve active voices across route changes; never restart them.
            activeCrossfade = ActiveRouteCrossfade(transition: transition, elapsedMilliseconds: 0)
        }
        updateSubgraphGains()
        reconcileScene()
    }

    func setLifecycle(foreground: Bool, interrupted: Bool) {
        isForeground = foreground
        isSessionInterrupted = interrupted
        let suspended = (activeMode == .suspended)
        var cmd = WorldSoundRenderCommand()
        cmd.kind = .setSuspended
        cmd.suspended = suspended
        renderState.commandQueue.enqueue(cmd)
        updateSubgraphGains()
        if !suspended {
            reconcileScene()
        }
    }

    func updateListenerPose(_ pose: WorldSoundListenerPose) {
        listenerPose = pose
        reconcileScene()
    }

    func updateHeadRotation(_ delta: BinauralHrtfMixerPolicy.Quaternion) {
        headRotationDelta = delta.normalized() ?? .identity
        reconcileScene()
    }

    /// Advances an active 250 ms constant-power route crossfade by `deltaMs`.
    func advanceCrossfade(deltaMs: Float) {
        guard var fade = activeCrossfade else { return }
        fade.elapsedMilliseconds += max(0, deltaMs.isFinite ? deltaMs : 0)
        if fade.isComplete {
            activeCrossfade = nil
        } else {
            activeCrossfade = fade
        }
        updateSubgraphGains()
    }

    // MARK: - Sound Events

    @discardableResult
    func playSoundTrigger(
        soundId: UUID,
        position: BinauralHrtfMixerPolicy.Vec3,
        gain: Float,
        radius: Float,
        clip: DecodedSoundClip
    ) -> Int? {
        admitVoice(
            objectId: nil,
            soundId: soundId,
            kind: .sfx,
            position: position,
            baseGain: gain,
            radius: radius,
            loop: false,
            clip: clip
        )
    }

    @discardableResult
    func handleAttachedSound(
        objectId: UUID,
        soundId: UUID,
        position: BinauralHrtfMixerPolicy.Vec3,
        gain: Float,
        flags: WorldSoundFlags,
        radius: Float,
        clip: DecodedSoundClip?
    ) -> Int? {
        if flags.contains(.stop) {
            stopAttachedSound(objectId: objectId)
            return nil
        }
        guard let clip else { return nil }
        if let existingChannel = attachedByObjectId[objectId],
           var existing = voices[existingChannel],
           existing.soundId == soundId {
            // Update in place without restarting an active loop.
            existing.position = position
            existing.baseGain = BinauralHrtfMixerPolicy.clamped01(gain)
            existing.radius = radius
            existing.loop = flags.contains(.loop)
            voices[existingChannel] = existing
            reconcileScene()
            return existingChannel
        }
        stopAttachedSound(objectId: objectId)
        let kind: WorldSoundChannelKind = flags.contains(.loop) ? .ambient : .sfx
        let channel = admitVoice(
            objectId: objectId,
            soundId: soundId,
            kind: kind,
            position: position,
            baseGain: gain,
            radius: radius,
            loop: flags.contains(.loop),
            clip: clip
        )
        if let channel {
            attachedByObjectId[objectId] = channel
        }
        return channel
    }

    func handleAttachedSoundGainChange(objectId: UUID, gain: Float) {
        guard let channel = attachedByObjectId[objectId],
              var voice = voices[channel]
        else { return }
        voice.baseGain = BinauralHrtfMixerPolicy.clamped01(gain)
        voices[channel] = voice
        reconcileScene()
    }

    func stopAttachedSound(objectId: UUID) {
        guard let channel = attachedByObjectId.removeValue(forKey: objectId) else { return }
        stopVoice(channel: channel)
    }

    func stopAll() {
        let allChannels = Array(voices.keys)
        for ch in allChannels {
            stopVoice(channel: ch)
        }
        attachedByObjectId.removeAll()
        lastHrtfHqDirectives = []
        lastStereoOverflowChannels = []
    }

    /// Reconciles active voices against listener pose, settings, and active routing.
    /// Follows `BinauralHrtfMixerPolicy.dispatchOrder` and
    /// `HeadTrackedSpatialAudioPolicy.admitSpatialVoices` / `tickOps`.
    func reconcileScene() {
        // Drain audio-thread finished notifications first.
        finishedScratch.removeAll(keepingCapacity: true)
        renderState.finishedQueue.drainFinished(into: &finishedScratch)
        for finishedChannel in finishedScratch {
            if let removed = voices.removeValue(forKey: finishedChannel) {
                if let objId = removed.objectId, attachedByObjectId[objId] == finishedChannel {
                    attachedByObjectId.removeValue(forKey: objId)
                }
                retainBriefly(removed.clip)
            }
        }

        guard activeMode != .suspended else {
            lastHrtfHqDirectives = []
            lastStereoOverflowChannels = []
            return
        }

        let hrtfActive = mayRenderHrtfHq
        let useSoftwareBinaural: Bool
        switch activeMode {
        case .binaural:
            useSoftwareBinaural = true
        case .stereoFallback, .suspended:
            useSoftwareBinaural = false
        }

        // Compute per-voice source pose (distance attenuation + llSetSoundRadius).
        var posesByChannel: [Int: BinauralHrtfMixerPolicy.SourcePose] = [:]
        var candidates: [HeadTrackedSpatialAudioPolicy.VoiceCandidate] = []
        for (channel, voice) in voices {
            let channelMaster = effectiveChannelGain(for: voice.kind)
            if let pose = BinauralHrtfMixerPolicy.computeSourcePose(
                listenerPosition: listenerPose.position,
                listenerForward: listenerPose.forward,
                listenerUp: listenerPose.up,
                source: voice.position,
                gain: voice.baseGain,
                radius: voice.radius,
                masterVolume: channelMaster
            ) {
                posesByChannel[channel] = pose
                candidates.append(.init(channel: channel, attenuation: pose.gain))
            }
        }

        let admission = HeadTrackedSpatialAudioPolicy.admitSpatialVoices(candidates)
        let hrtfSet: Set<Int> = hrtfActive ? Set(admission.spatial) : []
        lastStereoOverflowChannels = hrtfActive ? admission.stereo : []

        var directives: [HrtfHqVoiceDirective] = []
        let listenerPosHrtf = HeadTrackedSpatialAudioPolicy.Vec3(
            x: listenerPose.position.x,
            y: listenerPose.position.y,
            z: listenerPose.position.z
        )
        let listenerFwdHrtf = HeadTrackedSpatialAudioPolicy.Vec3(
            x: listenerPose.forward.x,
            y: listenerPose.forward.y,
            z: listenerPose.forward.z
        )
        let listenerUpHrtf = HeadTrackedSpatialAudioPolicy.Vec3(
            x: listenerPose.up.x,
            y: listenerPose.up.y,
            z: listenerPose.up.z
        )

        for channel in voices.keys.sorted() {
            guard var voice = voices[channel] else { continue }
            let pose = posesByChannel[channel]
            let isHrtfVoice = hrtfSet.contains(channel)
            voice.assignedToHrtfHq = isHrtfVoice

            if isHrtfVoice, let pose {
                let state = HeadTrackedSpatialAudioPolicy.channelSpatialState(
                    listenerPosition: listenerPosHrtf,
                    listenerForward: listenerFwdHrtf,
                    listenerUp: listenerUpHrtf,
                    source: HeadTrackedSpatialAudioPolicy.Vec3(
                        x: voice.position.x,
                        y: voice.position.y,
                        z: voice.position.z
                    ),
                    distanceMeters: pose.distance,
                    attenuation: pose.gain
                )
                let ops = HeadTrackedSpatialAudioPolicy.tickOps(
                    channel: channel,
                    isNew: !voice.hasStartedOnHrtfHq
                )
                voice.hasStartedOnHrtfHq = true
                directives.append(
                    HrtfHqVoiceDirective(
                        channel: channel,
                        soundId: voice.soundId,
                        spatialState: state,
                        ops: ops,
                        loop: voice.loop,
                        gain: pose.gain
                    )
                )
            }

            // Software subgraph always keeps voice slots alive for overflow,
            // binaural headphones, speaker fallback, and click-free crossfade!
            if let slot = voice.renderSlot {
                var effectiveAz = pose?.azimuthRad ?? 0
                var effectiveEl = pose?.elevationRad ?? 0
                let effectiveDist = pose?.distance ?? 1
                if useSoftwareBinaural, !headRotationDelta.isEffectivelyIdentity, let pose {
                    // Apply inverse head rotation in listener ear space.
                    let horiz = cos(pose.elevationRad)
                    let earVec = BinauralHrtfMixerPolicy.Vec3(
                        x: sin(pose.azimuthRad) * horiz,
                        y: cos(pose.azimuthRad) * horiz,
                        z: sin(pose.elevationRad)
                    )
                    let rotated = BinauralHrtfMixerPolicy.applyingInverseHeadRotation(
                        headRotationDelta,
                        to: earVec
                    )
                    effectiveAz = atan2(rotated.x, rotated.y)
                    effectiveEl = atan2(rotated.z, hypot(rotated.x, rotated.y))
                }
                let coeffs = BinauralHrtfMixerPolicy.coefficients(
                    azimuthRad: effectiveAz,
                    elevationRad: effectiveEl,
                    distanceMeters: effectiveDist
                )
                let panT = min(1, max(0, (sin(effectiveAz) + 1) * 0.5))
                let panL = cos(panT * Float.pi * 0.5)
                let panR = sin(panT * Float.pi * 0.5)

                // Mute voice in software subgraph ONLY when HRTFHQ is fully active
                // (no crossfade in progress) and this voice is among the 8 HRTFHQ voices.
                let muteInSoftware = isHrtfVoice && activeCrossfade == nil
                let targetGain = muteInSoftware ? 0 : (pose?.gain ?? 0)

                var cmd = WorldSoundRenderCommand()
                cmd.kind = .updateVoice
                cmd.slot = slot
                cmd.channel = channel
                cmd.targetGain = targetGain
                cmd.useBinaural = useSoftwareBinaural && !isHrtfVoice
                cmd.panLeftGain = panL
                cmd.panRightGain = panR
                cmd.coefficients = coeffs
                renderState.commandQueue.enqueue(cmd)
            }

            voices[channel] = voice
        }

        lastHrtfHqDirectives = directives
    }

    // MARK: - Private Helpers

    private func effectiveChannelGain(for kind: WorldSoundChannelKind) -> Float {
        switch kind {
        case .sfx:
            return settings.effectiveSfxGain
        case .ambient:
            return settings.effectiveAmbientGain
        case .ui:
            return settings.effectiveUiGain
        }
    }

    private func updateSubgraphGains() {
        guard activeMode != .suspended else {
            hrtfSubgraphGain = 0
            softwareSubgraphGain = 0
            var cmd = WorldSoundRenderCommand()
            cmd.kind = .setOutputGain
            cmd.targetGain = 0
            renderState.commandQueue.enqueue(cmd)
            return
        }

        if let fade = activeCrossfade {
            let gains = fade.gains
            if fade.transition.to == .headTrackedHRTF {
                hrtfSubgraphGain = gains.into
                softwareSubgraphGain = max(gains.out, lastStereoOverflowChannels.isEmpty ? 0 : 1)
            } else {
                hrtfSubgraphGain = gains.out
                softwareSubgraphGain = gains.into
            }
        } else if mayRenderHrtfHq {
            hrtfSubgraphGain = 1
            softwareSubgraphGain = 1 // Overflow voices play at unity; HRTFHQ voices are zeroed per-slot
        } else {
            hrtfSubgraphGain = 0
            softwareSubgraphGain = 1
        }

        var cmd = WorldSoundRenderCommand()
        cmd.kind = .setOutputGain
        cmd.targetGain = softwareSubgraphGain
        renderState.commandQueue.enqueue(cmd)
    }

    private func admitVoice(
        objectId: UUID?,
        soundId: UUID,
        kind: WorldSoundChannelKind,
        position: BinauralHrtfMixerPolicy.Vec3,
        baseGain: Float,
        radius: Float,
        loop: Bool,
        clip: DecodedSoundClip
    ) -> Int? {
        guard !clip.samples.isEmpty else { return nil }
        let channel = nextChannelId
        nextChannelId += 1

        let activeList: [(channel: Int, gain: Float)] = voices.values.compactMap { v in
            guard v.renderSlot != nil else { return nil }
            return (channel: v.channel, gain: v.baseGain * effectiveChannelGain(for: v.kind))
        }
        let newEffective = BinauralHrtfMixerPolicy.clamped01(baseGain) * effectiveChannelGain(for: kind)
        let decision = BinauralHrtfMixerPolicy.admission(
            active: activeList,
            newChannel: channel,
            newGain: newEffective
        )

        let chosenSlot: Int
        switch decision {
        case .rejectSilent:
            return nil
        case .reuse(let existingCh):
            chosenSlot = voices[existingCh]?.renderSlot ?? 0
        case .freeSlot:
            let used = Set(voices.values.compactMap(\.renderSlot))
            chosenSlot = (0 ..< BinauralHrtfMixerPolicy.maxSources).first { !used.contains($0) } ?? 0
        case .steal(let stolenChannel):
            chosenSlot = voices[stolenChannel]?.renderSlot ?? 0
            stopVoice(channel: stolenChannel)
        }

        let record = VoiceRecord(
            channel: channel,
            objectId: objectId,
            soundId: soundId,
            kind: kind,
            position: position,
            baseGain: BinauralHrtfMixerPolicy.clamped01(baseGain),
            radius: radius,
            loop: loop,
            clip: clip,
            renderSlot: chosenSlot
        )
        voices[channel] = record

        let useBinaural: Bool
        switch activeMode {
        case .binaural: useBinaural = true
        case .stereoFallback, .suspended: useBinaural = false
        }

        clip.samples.withUnsafeBufferPointer { buf in
            guard let ptr = buf.baseAddress else { return }
            var cmd = WorldSoundRenderCommand()
            cmd.kind = .startVoice
            cmd.slot = chosenSlot
            cmd.channel = channel
            cmd.sampleBase = ptr
            cmd.sampleCount = buf.count
            cmd.startOffset = 0
            cmd.loop = loop
            cmd.useBinaural = useBinaural
            cmd.targetGain = newEffective
            renderState.commandQueue.enqueue(cmd)
        }

        reconcileScene()
        return channel
    }

    private func stopVoice(channel: Int) {
        guard let removed = voices.removeValue(forKey: channel) else { return }
        if let slot = removed.renderSlot {
            var cmd = WorldSoundRenderCommand()
            cmd.kind = .stopVoice
            cmd.slot = slot
            cmd.channel = channel
            renderState.commandQueue.enqueue(cmd)
        }
        retainBriefly(removed.clip)
    }

    private func retainBriefly(_ clip: DecodedSoundClip) {
        retiredClips.append(clip)
        if retiredClips.count > 32 {
            retiredClips.removeFirst(retiredClips.count - 32)
        }
    }
}

// Linkpoint for iOS — pure-Swift in-world sound engine core:
// sound events, ViewerAsset URL builder, bounded 44.1 kHz mono PCM LRU cache,
// Ogg/Vorbis & WAV decoder bridge, distance attenuation, listener pose selection,
// 8-voice spatial admission with stereo overflow, ordered tick dispatch, and
// 250 ms constant-power route crossfade state.
//
// Kept strictly free of AVFoundation, CoreMotion, and UIKit imports so
// `LinkpointCore` compiles and unit-tests cleanly under `swift test`.

import Foundation

/// Logical audio channels controlled independently in `SoundSettingsView`.
enum InWorldSoundChannel: Equatable {
    case sfx
    case ambient
    case ui
    case gesture

    func effectiveGain(from settings: SoundAudioSettings) -> Float {
        switch self {
        case .sfx, .gesture:
            return settings.effectiveSfxGain
        case .ambient:
            return settings.effectiveAmbientGain
        case .ui:
            return settings.effectiveUiGain
        }
    }
}

/// Second Life attached-sound flag bitmask (`LLSoundFlags`).
struct InWorldSoundFlags: OptionSet, Equatable {
    let rawValue: UInt8

    static let loop = InWorldSoundFlags(rawValue: 0x01)
    static let syncMaster = InWorldSoundFlags(rawValue: 0x02)
    static let syncSlave = InWorldSoundFlags(rawValue: 0x04)
    static let syncPending = InWorldSoundFlags(rawValue: 0x08)
    static let queue = InWorldSoundFlags(rawValue: 0x10)
    static let stop = InWorldSoundFlags(rawValue: 0x20)
}

/// Normalized Second Life in-world sound events bridged from `SessionBridge`
/// into `InWorldSoundCoordinator`.
enum InWorldSoundEvent: Equatable {
    case soundTrigger(
        soundId: UUID,
        objectId: UUID?,
        ownerId: UUID?,
        position: HeadTrackedSpatialAudioPolicy.Vec3,
        gain: Float,
        isAmbient: Bool = false
    )
    case attachedSound(
        soundId: UUID,
        objectId: UUID,
        ownerId: UUID?,
        position: HeadTrackedSpatialAudioPolicy.Vec3,
        gain: Float,
        flags: InWorldSoundFlags
    )
    case preloadSound(soundId: UUID, objectId: UUID?)
    case gestureSound(
        soundId: UUID,
        position: HeadTrackedSpatialAudioPolicy.Vec3?,
        gain: Float = 1.0
    )
    case uiCue(soundId: UUID, gain: Float = 1.0)
}

/// Decoded 44.1 kHz mono Float32 PCM buffer ready to upload into an
/// `AVAudioPCMBuffer` on Apple platforms.
struct InWorldSoundDecodedPCM: Equatable {
    static let targetSampleRate: Double = 44_100.0
    static let maxDurationSeconds: Double = 35.0
    static let maxFrames: Int = Int(targetSampleRate * maxDurationSeconds)

    let sampleRate: Double
    let samples: [Float]

    var frameCount: Int { samples.count }
    var byteSize: Int { samples.count * MemoryLayout<Float>.size }
    var durationSeconds: Double {
        guard sampleRate > 0 else { return 0 }
        return Double(samples.count) / sampleRate
    }

    init(samples: [Float], sampleRate: Double = InWorldSoundDecodedPCM.targetSampleRate) {
        let safeRate = (sampleRate.isFinite && sampleRate > 0) ? sampleRate : Self.targetSampleRate
        self.sampleRate = safeRate
        if samples.count > Self.maxFrames {
            self.samples = Array(samples.prefix(Self.maxFrames))
        } else {
            self.samples = samples
        }
    }
}

/// Bounded LRU cache for decoded 44.1 kHz mono PCM buffers:
/// 48 entries max, 24 MB byte cap, 35 s max duration per clip.
final class InWorldSoundPcmCache {
    static let defaultMaxEntries = 48
    static let defaultMaxBytes = 24 * 1024 * 1024

    let maxEntries: Int
    let maxBytes: Int

    private let lock = NSLock()
    private var storage: [UUID: InWorldSoundDecodedPCM] = [:]
    private var lruOrder: [UUID] = []
    private var currentBytes: Int = 0

    init(
        maxEntries: Int = InWorldSoundPcmCache.defaultMaxEntries,
        maxBytes: Int = InWorldSoundPcmCache.defaultMaxBytes
    ) {
        self.maxEntries = max(1, maxEntries)
        self.maxBytes = max(MemoryLayout<Float>.size, maxBytes)
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage.count
    }

    var totalBytes: Int {
        lock.lock()
        defer { lock.unlock() }
        return currentBytes
    }

    func get(_ id: UUID) -> InWorldSoundDecodedPCM? {
        lock.lock()
        defer { lock.unlock() }
        guard let pcm = storage[id] else { return nil }
        touchLocked(id)
        return pcm
    }

    func contains(_ id: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage[id] != nil
    }

    @discardableResult
    func insert(_ pcm: InWorldSoundDecodedPCM, for id: UUID) -> Bool {
        guard !pcm.samples.isEmpty, pcm.byteSize <= maxBytes else {
            return false
        }
        lock.lock()
        defer { lock.unlock() }
        if let existing = storage[id] {
            currentBytes -= existing.byteSize
            lruOrder.removeAll { $0 == id }
        }
        storage[id] = pcm
        lruOrder.append(id)
        currentBytes += pcm.byteSize
        evictIfNeededLocked()
        return storage[id] != nil
    }

    func remove(_ id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        guard let removed = storage.removeValue(forKey: id) else { return }
        currentBytes -= removed.byteSize
        lruOrder.removeAll { $0 == id }
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll()
        lruOrder.removeAll()
        currentBytes = 0
    }

    private func touchLocked(_ id: UUID) {
        if let idx = lruOrder.firstIndex(of: id) {
            lruOrder.remove(at: idx)
        }
        lruOrder.append(id)
    }

    private func evictIfNeededLocked() {
        while storage.count > maxEntries || currentBytes > maxBytes, !lruOrder.isEmpty {
            let oldest = lruOrder.removeFirst()
            if let evicted = storage.removeValue(forKey: oldest) {
                currentBytes -= evicted.byteSize
            }
        }
    }
}

/// Parsed Ogg Vorbis identification header metadata.
struct OggVorbisHeaderInfo: Equatable {
    let channels: Int
    let sampleRate: Int
    let serialNumber: UInt32
    let pageCount: Int
}

/// Pure-Swift sound asset decoder bridging Second Life Ogg Vorbis assets
/// (via an injectable native/base Vorbis decoder hook or container parser)
/// and WAV/PCM fallback data into bounded 44.1 kHz mono Float32 PCM.
struct InWorldSoundDecoder {
    /// Optional external Ogg Vorbis decoder (e.g., `linkpoint_base` decode bridge
    /// or platform Vorbis decoder) returning interleaved Float32 samples, sample rate,
    /// and channel count.
    typealias ExternalVorbisDecode = (Data) -> (samples: [Float], sampleRate: Double, channels: Int)?

    var externalVorbisDecoder: ExternalVorbisDecode?

    init(externalVorbisDecoder: ExternalVorbisDecode? = nil) {
        self.externalVorbisDecoder = externalVorbisDecoder
    }

    /// Inspects an Ogg bitstream for the `"OggS"` capture pattern and Vorbis
    /// identification header (`"\x01vorbis"`), returning channel count and sample rate.
    static func parseOggVorbisHeader(_ data: Data) -> OggVorbisHeaderInfo? {
        let bytes = [UInt8](data)
        guard bytes.count >= 28 else { return nil }
        guard bytes[0] == 0x4F, bytes[1] == 0x67, bytes[2] == 0x67, bytes[3] == 0x53 else {
            return nil
        }

        var offset = 0
        var pageCount = 0
        var firstSerial: UInt32 = 0
        var channels = 0
        var sampleRate = 0

        while offset + 27 <= bytes.count {
            guard bytes[offset] == 0x4F,
                  bytes[offset + 1] == 0x67,
                  bytes[offset + 2] == 0x67,
                  bytes[offset + 3] == 0x53 else {
                break
            }
            let serial = readUInt32LE(bytes, at: offset + 14)
            let segmentCount = Int(bytes[offset + 26])
            let tableStart = offset + 27
            let payloadStart = tableStart + segmentCount
            guard payloadStart <= bytes.count else { break }

            var payloadLength = 0
            for idx in 0 ..< segmentCount {
                payloadLength += Int(bytes[tableStart + idx])
            }
            guard payloadStart + payloadLength <= bytes.count else { break }

            if pageCount == 0 {
                firstSerial = serial
                if payloadLength >= 16,
                   bytes[payloadStart] == 0x01,
                   bytes[payloadStart + 1] == 0x76, // 'v'
                   bytes[payloadStart + 2] == 0x6F, // 'o'
                   bytes[payloadStart + 3] == 0x72, // 'r'
                   bytes[payloadStart + 4] == 0x62, // 'b'
                   bytes[payloadStart + 5] == 0x69, // 'i'
                   bytes[payloadStart + 6] == 0x73 { // 's'
                    channels = Int(bytes[payloadStart + 11])
                    sampleRate = Int(readUInt32LE(bytes, at: payloadStart + 12))
                }
            }

            pageCount += 1
            offset = payloadStart + payloadLength
        }

        guard pageCount > 0, channels > 0, sampleRate > 0 else { return nil }
        return OggVorbisHeaderInfo(
            channels: channels,
            sampleRate: sampleRate,
            serialNumber: firstSerial,
            pageCount: pageCount
        )
    }

    /// Decodes raw asset bytes (Ogg Vorbis via external decoder bridge, or RIFF WAV PCM)
    /// into normalized 44.1 kHz mono Float32 PCM capped at 35 seconds.
    func decode(_ data: Data) -> InWorldSoundDecodedPCM? {
        guard !data.isEmpty else { return nil }

        if Self.parseOggVorbisHeader(data) != nil {
            if let decoded = externalVorbisDecoder?(data),
               !decoded.samples.isEmpty,
               decoded.sampleRate.isFinite,
               decoded.sampleRate > 0,
               decoded.channels > 0 {
                return Self.normalizeToTargetMono(
                    interleaved: decoded.samples,
                    sourceSampleRate: decoded.sampleRate,
                    channels: decoded.channels
                )
            }
            return nil
        }

        if let wav = Self.decodeWavPCM(data) {
            return wav
        }
        return nil
    }

    /// Decodes uncompressed RIFF/WAVE PCM (16-bit integer or 32-bit IEEE float)
    /// into 44.1 kHz mono Float32 PCM.
    static func decodeWavPCM(_ data: Data) -> InWorldSoundDecodedPCM? {
        let bytes = [UInt8](data)
        guard bytes.count >= 44 else { return nil }
        // "RIFF" ... "WAVE"
        guard bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
              bytes[8] == 0x57, bytes[9] == 0x41, bytes[10] == 0x56, bytes[11] == 0x45 else {
            return nil
        }

        var audioFormat: UInt16 = 0
        var channels: Int = 0
        var sampleRate: Double = 0
        var bitsPerSample: UInt16 = 0
        var pcmOffset: Int?
        var pcmLength: Int = 0

        var offset = 12
        while offset + 8 <= bytes.count {
            let chunkId = (bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
            let chunkSize = Int(readUInt32LE(bytes, at: offset + 4))
            let chunkDataStart = offset + 8
            guard chunkSize >= 0, chunkDataStart + chunkSize <= bytes.count else { break }

            if chunkId == (0x66, 0x6D, 0x74, 0x20), chunkSize >= 16 { // "fmt "
                audioFormat = readUInt16LE(bytes, at: chunkDataStart)
                channels = Int(readUInt16LE(bytes, at: chunkDataStart + 2))
                sampleRate = Double(readUInt32LE(bytes, at: chunkDataStart + 4))
                bitsPerSample = readUInt16LE(bytes, at: chunkDataStart + 14)
            } else if chunkId == (0x64, 0x61, 0x74, 0x61) { // "data"
                pcmOffset = chunkDataStart
                pcmLength = chunkSize
                break
            }

            offset = chunkDataStart + chunkSize + (chunkSize % 2)
        }

        guard let start = pcmOffset,
              pcmLength > 0,
              channels > 0,
              sampleRate > 0 else {
            return nil
        }

        var interleaved: [Float] = []
        if audioFormat == 1, bitsPerSample == 16 {
            let sampleCount = pcmLength / 2
            interleaved.reserveCapacity(sampleCount)
            for idx in 0 ..< sampleCount {
                let raw = Int16(bitPattern: readUInt16LE(bytes, at: start + idx * 2))
                interleaved.append(Float(raw) / 32_768.0)
            }
        } else if audioFormat == 3, bitsPerSample == 32 {
            let sampleCount = pcmLength / 4
            interleaved.reserveCapacity(sampleCount)
            for idx in 0 ..< sampleCount {
                let bits = readUInt32LE(bytes, at: start + idx * 4)
                let val = Float(bitPattern: bits)
                interleaved.append(val.isFinite ? min(1, max(-1, val)) : 0)
            }
        } else {
            return nil
        }

        return normalizeToTargetMono(
            interleaved: interleaved,
            sourceSampleRate: sampleRate,
            channels: channels
        )
    }

    /// Downmixes multi-channel interleaved Float32 samples to mono, linearly
    /// resamples to 44.1 kHz, sanitizes non-finite values, and caps at 35 s.
    static func normalizeToTargetMono(
        interleaved: [Float],
        sourceSampleRate: Double,
        channels: Int
    ) -> InWorldSoundDecodedPCM? {
        guard !interleaved.isEmpty,
              sourceSampleRate.isFinite,
              sourceSampleRate > 0,
              channels > 0 else {
            return nil
        }

        let sourceFrames = interleaved.count / channels
        guard sourceFrames > 0 else { return nil }

        var mono = [Float](repeating: 0, count: sourceFrames)
        let invChannels = 1.0 / Float(channels)
        for frame in 0 ..< sourceFrames {
            var sum: Float = 0
            let base = frame * channels
            for ch in 0 ..< channels {
                let sample = interleaved[base + ch]
                if sample.isFinite {
                    sum += min(1, max(-1, sample))
                }
            }
            mono[frame] = sum * invChannels
        }

        let targetRate = InWorldSoundDecodedPCM.targetSampleRate
        if abs(sourceSampleRate - targetRate) < 1.0 {
            let capped = mono.count > InWorldSoundDecodedPCM.maxFrames
                ? Array(mono.prefix(InWorldSoundDecodedPCM.maxFrames))
                : mono
            return InWorldSoundDecodedPCM(samples: capped, sampleRate: targetRate)
        }

        let ratio = sourceSampleRate / targetRate
        // Session 1457: saturate at the 35 s cap in Double
        // before any conversion — Int(Double) trapped on an
        // extreme source rate (tiny rate -> huge scaled
        // count) before the cap could apply, the s1456
        // resample trap class in this second resampler.
        // Session 1579: round to nearest, never floor — exact
        // durations land a hair under the integer in Double
        // (480 frames at 48 kHz -> 440.999... at 44.1 kHz) and
        // flooring silently dropped the final frame.
        let scaled = Double(sourceFrames) / ratio
        let outFrames: Int
        if scaled.isFinite, scaled < Double(InWorldSoundDecodedPCM.maxFrames) {
            outFrames = min(max(1, Int(scaled.rounded())), InWorldSoundDecodedPCM.maxFrames)
        } else {
            outFrames = InWorldSoundDecodedPCM.maxFrames
        }
        var resampled = [Float](repeating: 0, count: outFrames)
        let maxIdx = sourceFrames - 1
        for i in 0 ..< outFrames {
            let srcPos = min(Double(maxIdx), Double(i) * ratio)
            let idx0 = Int(srcPos)
            let idx1 = min(idx0 + 1, maxIdx)
            let frac = Float(srcPos - Double(idx0))
            resampled[i] = mono[idx0] * (1 - frac) + mono[idx1] * frac
        }
        return InWorldSoundDecodedPCM(samples: resampled, sampleRate: targetRate)
    }

    private static func readUInt16LE(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}

/// Listener pose in Second Life world coordinates (Z-up: +X east, +Y north, +Z up).
struct InWorldListenerPose: Equatable {
    var position: HeadTrackedSpatialAudioPolicy.Vec3
    var forward: HeadTrackedSpatialAudioPolicy.Vec3
    var up: HeadTrackedSpatialAudioPolicy.Vec3

    static let `default` = InWorldListenerPose(
        position: .zero,
        forward: HeadTrackedSpatialAudioPolicy.Vec3(x: 0, y: 1, z: 0),
        up: HeadTrackedSpatialAudioPolicy.Vec3(x: 0, y: 0, z: 1)
    )

    static func resolve(
        earsAtCamera: Bool,
        cameraPosition: HeadTrackedSpatialAudioPolicy.Vec3?,
        cameraForward: HeadTrackedSpatialAudioPolicy.Vec3?,
        cameraUp: HeadTrackedSpatialAudioPolicy.Vec3? = nil,
        avatarPosition: HeadTrackedSpatialAudioPolicy.Vec3?,
        avatarForward: HeadTrackedSpatialAudioPolicy.Vec3?
    ) -> InWorldListenerPose {
        let defaultFwd = HeadTrackedSpatialAudioPolicy.Vec3(x: 0, y: 1, z: 0)
        let defaultUp = HeadTrackedSpatialAudioPolicy.Vec3(x: 0, y: 0, z: 1)

        if earsAtCamera, let camPos = cameraPosition, camPos.isFinite {
            let fwd = (cameraForward?.normalizedOrZero()).flatMap { $0 == .zero ? nil : $0 } ?? defaultFwd
            let up = (cameraUp?.normalizedOrZero()).flatMap { $0 == .zero ? nil : $0 } ?? defaultUp
            return InWorldListenerPose(position: camPos, forward: fwd, up: up)
        }
        let pos = (avatarPosition?.isFinite == true ? avatarPosition : cameraPosition)?.sanitized() ?? .zero
        let fwd = (avatarForward?.normalizedOrZero()).flatMap { $0 == .zero ? nil : $0 }
            ?? (cameraForward?.normalizedOrZero()).flatMap { $0 == .zero ? nil : $0 }
            ?? defaultFwd
        return InWorldListenerPose(position: pos, forward: fwd, up: defaultUp)
    }
}

/// One active in-world sound voice tracked by `InWorldSoundVoicePlanner`.
struct InWorldSoundVoice: Equatable {
    let channel: Int
    var soundId: UUID
    var objectId: UUID?
    var category: InWorldSoundChannel
    var worldPosition: HeadTrackedSpatialAudioPolicy.Vec3?
    var baseGain: Float
    var looping: Bool
    var isNew: Bool

    var isSpatialCandidate: Bool {
        worldPosition != nil && category != .ui
    }
}

/// Planned per-voice audio backend state computed outside the scene lock.
struct InWorldPlannedVoiceCommand: Equatable {
    let channel: Int
    let soundId: UUID
    let looping: Bool
    let effectiveGain: Float
    let route: HeadTrackedSpatialAudioPolicy.Route
    let spatialState: HeadTrackedSpatialAudioPolicy.ChannelSpatialState?
    let stereoPan: Float
    let ops: [HeadTrackedSpatialAudioPolicy.BackendOp]
}

/// Snapshot of a single tick produced by `InWorldSoundVoicePlanner`.
struct InWorldSoundTickPlan: Equatable {
    let spatialActive: Bool
    let route: HeadTrackedSpatialAudioPolicy.Route
    let transition: HeadTrackedSpatialAudioPolicy.RouteTransition?
    let spatialCrossfadeGain: Float
    let stereoCrossfadeGain: Float
    let commands: [InWorldPlannedVoiceCommand]
}

/// Pure-Swift sound scene & tick planner implementing:
/// - distance attenuation (1 m reference, 96 m max distance fade)
/// - per-channel gain scaling & master mute
/// - `HeadTrackedSpatialAudioPolicy.admitSpatialVoices` (8 spatial slots + stereo overflow)
/// - `HeadTrackedSpatialAudioPolicy.tickOps` ordering outside the scene lock
/// - `HeadTrackedSpatialAudioPolicy.transition` + 250 ms constant-power crossfade
/// - `HeadTrackedSpatialAudioPolicy.mayRenderSpatial` lifecycle gate
final class InWorldSoundVoicePlanner {
    static let referenceDistanceMeters: Float = 1.0
    static let maxDistanceMeters: Float = 96.0
    static let silentThreshold: Float = 0.001

    private let lock = NSLock()
    private var nextChannelId: Int = 1
    private var voices: [Int: InWorldSoundVoice] = [:]
    private var attachedVoiceByObject: [UUID: Int] = [:]
    private var settings: SoundAudioSettings = .default
    private var listenerPose: InWorldListenerPose = .default
    private var spatialStatus = HeadTrackedSpatialAudioPolicy.Status()
    private var isForeground: Bool = true
    private var isInterrupted: Bool = false
    private var activeCrossfade: (
        transition: HeadTrackedSpatialAudioPolicy.RouteTransition,
        elapsedMs: Double
    )?

    var activeVoiceCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return voices.count
    }

    func updateSettings(_ next: SoundAudioSettings) {
        lock.lock()
        settings = next.clamped()
        lock.unlock()
    }

    func updateListenerPose(_ pose: InWorldListenerPose) {
        lock.lock()
        listenerPose = pose
        lock.unlock()
    }

    @discardableResult
    func updateLifecycle(
        status: HeadTrackedSpatialAudioPolicy.Status? = nil,
        isForeground: Bool? = nil,
        isInterrupted: Bool? = nil
    ) -> HeadTrackedSpatialAudioPolicy.RouteTransition? {
        lock.lock()
        defer { lock.unlock() }
        let previous = spatialStatus
        if let status {
            spatialStatus = status
        }
        if let isForeground {
            self.isForeground = isForeground
        }
        if let isInterrupted {
            self.isInterrupted = isInterrupted
        }
        if let transition = HeadTrackedSpatialAudioPolicy.transition(from: previous, to: spatialStatus) {
            activeCrossfade = (transition: transition, elapsedMs: 0)
            return transition
        }
        return nil
    }

    @discardableResult
    func enqueue(_ event: InWorldSoundEvent) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        switch event {
        case .preloadSound:
            return nil
        case .soundTrigger(let soundId, let objectId, _, let position, let gain, let isAmbient):
            let channel = allocateChannelLocked()
            voices[channel] = InWorldSoundVoice(
                channel: channel,
                soundId: soundId,
                objectId: objectId,
                category: isAmbient ? .ambient : .sfx,
                worldPosition: position.sanitized(),
                baseGain: Self.clampGain(gain),
                looping: false,
                isNew: true
            )
            return channel
        case .attachedSound(let soundId, let objectId, _, let position, let gain, let flags):
            if flags.contains(.stop) {
                if let existing = attachedVoiceByObject.removeValue(forKey: objectId) {
                    voices.removeValue(forKey: existing)
                }
                return nil
            }
            if let existing = attachedVoiceByObject[objectId], var voice = voices[existing] {
                let sameAsset = voice.soundId == soundId
                voice.soundId = soundId
                voice.worldPosition = position.sanitized()
                voice.baseGain = Self.clampGain(gain)
                voice.looping = flags.contains(.loop)
                voice.isNew = !sameAsset
                voices[existing] = voice
                return existing
            }
            let channel = allocateChannelLocked()
            voices[channel] = InWorldSoundVoice(
                channel: channel,
                soundId: soundId,
                objectId: objectId,
                category: flags.contains(.loop) ? .ambient : .sfx,
                worldPosition: position.sanitized(),
                baseGain: Self.clampGain(gain),
                looping: flags.contains(.loop),
                isNew: true
            )
            attachedVoiceByObject[objectId] = channel
            return channel
        case .gestureSound(let soundId, let position, let gain):
            let channel = allocateChannelLocked()
            voices[channel] = InWorldSoundVoice(
                channel: channel,
                soundId: soundId,
                objectId: nil,
                category: .gesture,
                worldPosition: position?.sanitized(),
                baseGain: Self.clampGain(gain),
                looping: false,
                isNew: true
            )
            return channel
        case .uiCue(let soundId, let gain):
            let channel = allocateChannelLocked()
            voices[channel] = InWorldSoundVoice(
                channel: channel,
                soundId: soundId,
                objectId: nil,
                category: .ui,
                worldPosition: nil,
                baseGain: Self.clampGain(gain),
                looping: false,
                isNew: true
            )
            return channel
        }
    }

    func finishVoice(channel: Int) {
        lock.lock()
        defer { lock.unlock() }
        if let removed = voices.removeValue(forKey: channel),
           let objectId = removed.objectId,
           attachedVoiceByObject[objectId] == channel {
            attachedVoiceByObject.removeValue(forKey: objectId)
        }
    }

    func removeAllVoices() {
        lock.lock()
        defer { lock.unlock() }
        voices.removeAll()
        attachedVoiceByObject.removeAll()
    }

    /// Returns the object UUIDs currently emitting sound triggers or attached sounds.
    func activeSoundObjectIds() -> Set<UUID> {
        lock.lock()
        defer { lock.unlock() }
        var ids = Set(attachedVoiceByObject.keys)
        for voice in voices.values {
            if let objectId = voice.objectId {
                ids.insert(objectId)
            }
        }
        return ids
    }

    /// Computes distance attenuation in `[0.0, 1.0]` using inverse distance
    /// rolloff from 1 m reference with smooth fade-out in the outer quarter
    /// up to 96 m max distance.
    static func distanceAttenuation(distanceMeters: Float) -> Float {
        guard distanceMeters.isFinite else { return 0 }
        let d = max(0, distanceMeters)
        guard d < maxDistanceMeters else { return 0 }
        let inv = d <= referenceDistanceMeters ? 1.0 : (referenceDistanceMeters / d)
        let fadeStart = maxDistanceMeters * 0.75
        let edgeFactor: Float
        if d > fadeStart {
            edgeFactor = max(0, 1 - (d - fadeStart) / (maxDistanceMeters - fadeStart))
        } else {
            edgeFactor = 1.0
        }
        let gain = inv * edgeFactor
        return gain >= silentThreshold ? min(1, max(0, gain)) : 0
    }

    /// Snapshots scene state under the lock, marks new voices as dispatched,
    /// and returns all backend commands to execute strictly OUTSIDE the lock.
    func planTick(deltaMilliseconds: Double = 16.0) -> InWorldSoundTickPlan {
        let snapshotVoices: [InWorldSoundVoice]
        let snapshotSettings: SoundAudioSettings
        let snapshotPose: InWorldListenerPose
        let snapshotStatus: HeadTrackedSpatialAudioPolicy.Status
        let snapshotForeground: Bool
        let snapshotInterrupted: Bool
        let transition: HeadTrackedSpatialAudioPolicy.RouteTransition?
        let spatialCrossfadeGain: Float
        let stereoCrossfadeGain: Float

        lock.lock()
        snapshotVoices = Array(voices.values)
        for voice in snapshotVoices where voice.isNew {
            voices[voice.channel]?.isNew = false
        }
        snapshotSettings = settings
        snapshotPose = listenerPose
        snapshotStatus = spatialStatus
        snapshotForeground = isForeground
        snapshotInterrupted = isInterrupted

        if var crossfade = activeCrossfade {
            let safeDelta = deltaMilliseconds.isFinite ? max(0, deltaMilliseconds) : 0
            crossfade.elapsedMs += safeDelta
            let duration = Double(max(1, crossfade.transition.crossfadeMilliseconds))
            let progress = Float(min(1.0, crossfade.elapsedMs / duration))
            let gains = HeadTrackedSpatialAudioPolicy.crossfadeGains(progress: progress)
            transition = crossfade.transition
            if crossfade.transition.to == .headTrackedHRTF {
                spatialCrossfadeGain = gains.into
                stereoCrossfadeGain = gains.out
            } else {
                spatialCrossfadeGain = gains.out
                stereoCrossfadeGain = gains.into
            }
            if progress >= 1.0 {
                activeCrossfade = nil
            } else {
                activeCrossfade = crossfade
            }
        } else {
            transition = nil
            let canSpatial = HeadTrackedSpatialAudioPolicy.mayRenderSpatial(
                status: snapshotStatus,
                isForeground: snapshotForeground,
                sessionInterrupted: snapshotInterrupted
            )
            spatialCrossfadeGain = canSpatial ? 1.0 : 0.0
            stereoCrossfadeGain = canSpatial ? 0.0 : 1.0
        }
        lock.unlock()

        // Everything below executes strictly OUTSIDE the scene lock.
        let spatialAllowed = HeadTrackedSpatialAudioPolicy.mayRenderSpatial(
            status: snapshotStatus,
            isForeground: snapshotForeground,
            sessionInterrupted: snapshotInterrupted
        )
        let activeRoute: HeadTrackedSpatialAudioPolicy.Route = spatialAllowed
            ? .headTrackedHRTF
            : .stereoFallback

        var spatialStates: [Int: HeadTrackedSpatialAudioPolicy.ChannelSpatialState] = [:]
        var gainsByChannel: [Int: Float] = [:]
        var spatialCandidates: [HeadTrackedSpatialAudioPolicy.VoiceCandidate] = []

        for voice in snapshotVoices {
            let channelGain = voice.category.effectiveGain(from: snapshotSettings)
            let baseScaled = voice.baseGain * channelGain
            if let sourcePos = voice.worldPosition {
                let delta = sourcePos - snapshotPose.position
                let dist = sqrt(delta.dot(delta))
                let distAtten = Self.distanceAttenuation(distanceMeters: dist)
                let finalGain = min(1, max(0, baseScaled * distAtten))
                gainsByChannel[voice.channel] = finalGain
                let state = HeadTrackedSpatialAudioPolicy.channelSpatialState(
                    listenerPosition: snapshotPose.position,
                    listenerForward: snapshotPose.forward,
                    listenerUp: snapshotPose.up,
                    source: sourcePos,
                    distanceMeters: dist,
                    attenuation: finalGain
                )
                spatialStates[voice.channel] = state
                if voice.isSpatialCandidate {
                    spatialCandidates.append(
                        HeadTrackedSpatialAudioPolicy.VoiceCandidate(
                            channel: voice.channel,
                            attenuation: finalGain
                        )
                    )
                }
            } else {
                gainsByChannel[voice.channel] = min(1, max(0, baseScaled))
            }
        }

        let admitted = HeadTrackedSpatialAudioPolicy.admitSpatialVoices(spatialCandidates)
        let admittedSpatialSet = Set(admitted.spatial)

        let sortedVoices = snapshotVoices.sorted { $0.channel < $1.channel }
        let commands: [InWorldPlannedVoiceCommand] = sortedVoices.map { voice in
            let gain = gainsByChannel[voice.channel] ?? 0
            let spatialState = spatialStates[voice.channel]
            let route: HeadTrackedSpatialAudioPolicy.Route
            if spatialAllowed, admittedSpatialSet.contains(voice.channel), spatialState != nil {
                route = .headTrackedHRTF
            } else {
                route = .stereoFallback
            }

            let stereoPan: Float
            if let state = spatialState {
                let horiz = hypot(state.relativeRight, state.relativeForward)
                stereoPan = horiz > 1e-4 ? min(1, max(-1, state.relativeRight / horiz)) : 0
            } else {
                stereoPan = 0
            }

            let ops = HeadTrackedSpatialAudioPolicy.tickOps(
                channel: voice.channel,
                isNew: voice.isNew
            )
            return InWorldPlannedVoiceCommand(
                channel: voice.channel,
                soundId: voice.soundId,
                looping: voice.looping,
                effectiveGain: gain,
                route: route,
                spatialState: spatialState,
                stereoPan: stereoPan,
                ops: ops
            )
        }

        return InWorldSoundTickPlan(
            spatialActive: spatialAllowed,
            route: activeRoute,
            transition: transition,
            spatialCrossfadeGain: spatialCrossfadeGain,
            stereoCrossfadeGain: stereoCrossfadeGain,
            commands: commands
        )
    }

    private func allocateChannelLocked() -> Int {
        let id = nextChannelId
        nextChannelId += 1
        return id
    }

    private static func clampGain(_ gain: Float) -> Float {
        guard gain.isFinite else { return 0 }
        return min(1, max(0, gain))
    }
}

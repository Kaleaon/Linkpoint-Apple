// Linkpoint — pure-Swift in-world audio event model, channel routing, and
// bounded decoded-PCM LRU cache.
//
// Kept free of UIKit / AVFAudio / CoreMotion / linkpoint_base imports so
// `LinkpointCore` compiles and tests cleanly under `swift test`.

import Foundation

/// Logical in-world sound channel for independent volume mixing in
/// `SoundSettingsView` and `InWorldAudioEngine`.
enum InWorldAudioChannel: String, CaseIterable, Equatable, Sendable {
    case sfx
    case ambient
    case gesture

    /// Effective linear gain in `[0, 1]` from `SoundAudioSettings`.
    func effectiveGain(from settings: SoundAudioSettings) -> Float {
        switch self {
        case .sfx:
            return settings.effectiveSfxGain
        case .ambient:
            return settings.effectiveAmbientGain
        case .gesture:
            return settings.effectiveGestureGain
        }
    }
}

/// Second Life `AttachedSound` bitmask flags (`app.linkpoint.core.scene.SoundFlags`).
struct InWorldSoundFlags: OptionSet, Equatable, Sendable {
    let rawValue: Int

    static let loop = InWorldSoundFlags(rawValue: 1 << 0)
    static let syncMaster = InWorldSoundFlags(rawValue: 1 << 1)
    static let syncSlave = InWorldSoundFlags(rawValue: 1 << 2)
    static let syncPending = InWorldSoundFlags(rawValue: 1 << 3)
    static let queue = InWorldSoundFlags(rawValue: 1 << 4)
    static let stop = InWorldSoundFlags(rawValue: 1 << 5)
}

/// Pure-Swift representation of simulator sound events bridged from
/// `linkpoint_base.SoundEvent`.
enum InWorldAudioEvent: Equatable, Sendable {
    case trigger(
        soundId: UUID,
        objectId: UUID,
        ownerId: UUID,
        position: BinauralHrtfMixerPolicy.Vec3,
        gain: Float,
        channel: InWorldAudioChannel = .sfx
    )
    case attached(
        soundId: UUID,
        objectId: UUID,
        gain: Float,
        flags: InWorldSoundFlags,
        position: BinauralHrtfMixerPolicy.Vec3? = nil
    )
    case gainChange(objectId: UUID, gain: Float)
    case preload(soundIds: [UUID])
}

/// Decoded 44.1 kHz mono PCM clip stored in `DecodedPcmLruCache`.
struct DecodedPcmClip: Equatable, Sendable {
    let soundId: UUID
    let sampleRateHz: Int
    let samples: [Float]
    let truncated: Bool

    var byteCount: Int {
        samples.count * MemoryLayout<Float>.size
    }

    var durationSeconds: Float {
        guard sampleRateHz > 0 else { return 0 }
        return Float(samples.count) / Float(sampleRateHz)
    }
}

/// Thread-safe bounded LRU cache for decoded mono 44.1 kHz PCM clips.
///
/// Enforces `BinauralHrtfMixerPolicy` caps:
/// - `maxPcmCacheEntries` = 48
/// - `maxPcmCacheBytes` = 24 MB
/// - `maxDecodedMonoSamples` = 35 s @ 44.1 kHz (1,543,500 samples)
final class DecodedPcmLruCache: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [UUID: DecodedPcmClip] = [:]
    /// Oldest-first LRU key order.
    private var lruOrder: [UUID] = []
    private var totalBytes: Int = 0
    private(set) var hits: Int = 0
    private(set) var misses: Int = 0

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return storage.count
    }

    var cachedBytes: Int {
        lock.lock(); defer { lock.unlock() }
        return totalBytes
    }

    func get(_ soundId: UUID) -> DecodedPcmClip? {
        lock.lock(); defer { lock.unlock() }
        guard let clip = storage[soundId] else {
            misses += 1
            return nil
        }
        hits += 1
        touchLocked(soundId)
        return clip
    }

    func contains(_ soundId: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return storage[soundId] != nil
    }

    @discardableResult
    func insert(
        soundId: UUID,
        samples: [Float],
        sampleRateHz: Int = BinauralHrtfMixerPolicy.sampleRateHz,
        truncated: Bool = false
    ) -> DecodedPcmClip {
        let cap = BinauralHrtfMixerPolicy.maxDecodedMonoSamples
        let sanitized = OggVorbisCodec.sanitizeSamples(samples, cap: cap)
        let clip = DecodedPcmClip(
            soundId: soundId,
            sampleRateHz: sampleRateHz > 0 ? sampleRateHz : BinauralHrtfMixerPolicy.sampleRateHz,
            samples: sanitized,
            truncated: truncated || samples.count > cap
        )

        lock.lock(); defer { lock.unlock() }
        if let existing = storage[soundId] {
            totalBytes -= existing.byteCount
        }
        storage[soundId] = clip
        totalBytes += clip.byteCount
        touchLocked(soundId)
        evictIfNeededLocked(preserving: soundId)
        return clip
    }

    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        storage.removeAll()
        lruOrder.removeAll()
        totalBytes = 0
    }

    private func touchLocked(_ id: UUID) {
        if let idx = lruOrder.firstIndex(of: id) {
            lruOrder.remove(at: idx)
        }
        lruOrder.append(id)
    }

    private func evictIfNeededLocked(preserving keepId: UUID) {
        let candidates: [(id: String, bytes: Int)] = lruOrder.compactMap { id in
            guard let clip = storage[id] else { return nil }
            return (id: id.uuidString, bytes: clip.byteCount)
        }
        let toEvict = Set(BinauralHrtfMixerPolicy.cacheEvictions(lruOldestFirst: candidates))
        guard !toEvict.isEmpty else { return }
        for idString in toEvict {
            guard let id = UUID(uuidString: idString), id != keepId else { continue }
            if let removed = storage.removeValue(forKey: id) {
                totalBytes = max(0, totalBytes - removed.byteCount)
            }
            if let idx = lruOrder.firstIndex(of: id) {
                lruOrder.remove(at: idx)
            }
        }
    }
}

/// Pure-Swift helper that builds `ViewerAsset` sound download URLs (`?sound_id=<uuid>`).
enum ViewerAssetSoundURL {
    static func build(
        capabilityUrl: String,
        soundId: UUID,
        policy: EndpointSecurityPolicy = .publicOnly
    ) -> URL? {
        let trimmed = capabilityUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              (try? policy.validateUrl(trimmed)) != nil
        else {
            return nil
        }
        let separator = trimmed.contains("?") ? "&" : "?"
        let candidate = "\(trimmed)\(separator)sound_id=\(soundId.uuidString.lowercased())"
        return try? policy.validateUrl(candidate)
    }
}

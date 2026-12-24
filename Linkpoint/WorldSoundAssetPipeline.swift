// Linkpoint for iOS — Two-level in-world sound asset pipeline:
//   1. In-memory decoded PCM LRU cache (48 entries / 24 MB, governed by
//      `BinauralHrtfMixerPolicy.cacheEvictions`).
//   2. Persistent `.sounds` disk bucket (`StreamingCache` / `DiskByteCache`)
//      storing compressed `.ogg` payloads.
//   3. `ViewerAsset` HTTP fetcher (`?sound_id=<uuid>`) honoring
//      `No-Asset-Fetch`, `EndpointSecurityPolicy`, and
//      `AssetBlacklistSnapshot.soundIds`.
//
// Pure Swift + Foundation so `LinkpointCore` compiles under SwiftPM.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Errors emitted by `WorldSoundAssetPipeline` when a sound cannot be loaded.
enum WorldSoundFetchError: Error, Equatable {
    case sentinelSoundId
    case blacklisted
    case assetFetchDisabled
    case noCapability
    case invalidCapabilityUrl
    case httpStatus(Int)
    case networkFailure(String)
    case emptyPayload
    case decodeFailed(OggVorbisDecodeError)
}

/// Thread-safe in-memory LRU cache of decoded 44.1 kHz mono `DecodedSoundClip`s.
/// Strictly enforces the 48-entry and 24 MB caps through
/// `BinauralHrtfMixerPolicy.cacheEvictions(lruOldestFirst:)`.
final class SoundPcmCache: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String: DecodedSoundClip] = [:]
    /// Ordered oldest-first (index 0 = least recently used).
    private var lruOrder: [String] = []
    private(set) var evictionCount: Int = 0

    var count: Int {
        lock.withLock { entries.count }
    }

    var totalBytes: Int {
        lock.withLock {
            entries.values.reduce(0) { $0 + $1.byteCount }
        }
    }

    func get(soundId: UUID) -> DecodedSoundClip? {
        // Session 1871 (Android 4bf5604c): sentinel
        // texture ids name no sound; never serve a
        // poisoned PCM entry for one. Mirror cycle
        // 1029 (Android 56a3bedc): the set includes
        // the default-avatar texture UUID, inherited
        // via isSentinelMaterialId (s1904) -- every
        // sound door (peek/put/load/preload) shares
        // CapabilityAssetSentinelPolicy, so no
        // separate isSentinelSoundId predicate.
        guard CapabilityAssetSentinelPolicy.mayServePeek(id: soundId)
        else { return nil }
        let key = soundId.uuidString.lowercased()
        return lock.withLock {
            guard let clip = entries[key] else { return nil }
            touchLocked(key)
            return clip
        }
    }

    func put(_ clip: DecodedSoundClip) {
        guard CapabilityAssetSentinelPolicy.mayRequest(id: clip.soundId)
        else { return }
        let key = clip.soundId.uuidString.lowercased()
        lock.withLock {
            entries[key] = clip
            touchLocked(key)
            enforceBoundsLocked()
        }
    }

    func remove(soundId: UUID) {
        let key = soundId.uuidString.lowercased()
        lock.withLock {
            entries.removeValue(forKey: key)
            lruOrder.removeAll { $0 == key }
        }
    }

    func clear() {
        lock.withLock {
            entries.removeAll()
            lruOrder.removeAll()
        }
    }

    private func touchLocked(_ key: String) {
        lruOrder.removeAll { $0 == key }
        lruOrder.append(key)
    }

    private func enforceBoundsLocked() {
        let snapshot: [(id: String, bytes: Int)] = lruOrder.compactMap { key in
            guard let clip = entries[key] else { return nil }
            return (id: key, bytes: clip.byteCount)
        }
        let toEvict = BinauralHrtfMixerPolicy.cacheEvictions(lruOldestFirst: snapshot)
        guard !toEvict.isEmpty else { return }
        let evictSet = Set(toEvict)
        for key in toEvict {
            entries.removeValue(forKey: key)
        }
        lruOrder.removeAll { evictSet.contains($0) }
        evictionCount += toEvict.count
    }
}

/// Fetches, caches, and decodes Ogg Vorbis sound assets over `ViewerAsset`.
@MainActor
final class WorldSoundAssetPipeline {
    typealias DataLoader = @Sendable (URL) async throws -> (Data, Int)

    let pcmCache: SoundPcmCache
    private let diskCacheProvider: () -> DiskByteCache?
    private let capabilityUrlProvider: () -> String?
    private let policyProvider: () -> EndpointSecurityPolicy
    private let isAssetFetchAllowed: () -> Bool
    private let blacklistedSoundIdsProvider: () -> Set<UUID>
    private let sessionHolder: EndpointPolicySessionHolder?
    private let dataLoader: DataLoader

    /// Exposes the active sound `URLSessionConfiguration` for unit tests.
    var soundSessionConfiguration: URLSessionConfiguration? {
        sessionHolder?.currentConfiguration
    }

    /// Exposes the active sound `URLSessionDelegate` for unit tests.
    var soundSessionDelegate: URLSessionDelegate? {
        sessionHolder?.currentSession.delegate
    }

    private var inFlight: [UUID: Task<Result<DecodedSoundClip, WorldSoundFetchError>, Never>] = [:]

    init(
        pcmCache: SoundPcmCache = SoundPcmCache(),
        diskCacheProvider: @escaping () -> DiskByteCache? = { nil },
        capabilityUrlProvider: @escaping () -> String?,
        policyProvider: @escaping () -> EndpointSecurityPolicy = { .publicOnly },
        isAssetFetchAllowed: @escaping () -> Bool = { true },
        blacklistedSoundIdsProvider: @escaping () -> Set<UUID> = { [] },
        dataLoader: DataLoader? = nil
    ) {
        self.pcmCache = pcmCache
        self.diskCacheProvider = diskCacheProvider
        self.capabilityUrlProvider = capabilityUrlProvider
        self.policyProvider = policyProvider
        self.isAssetFetchAllowed = isAssetFetchAllowed
        self.blacklistedSoundIdsProvider = blacklistedSoundIdsProvider
        if let dataLoader {
            self.sessionHolder = nil
            self.dataLoader = dataLoader
        } else {
            let holder = EndpointPolicySessionHolder(
                policy: policyProvider(),
                timeoutIntervalForRequest: 15
            )
            self.sessionHolder = holder
            self.dataLoader = { url in
                var request = URLRequest(url: url)
                request.httpMethod = "GET"
                request.setValue("application/ogg", forHTTPHeaderField: "Accept")
                request.timeoutInterval = 15.0
                let (data, response) = try await holder.boundedData(
                    for: request,
                    maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
                )
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                return (data, status)
            }
        }
    }

    /// Updates the active endpoint security policy for sound asset fetches.
    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        sessionHolder?.updatePolicy(policy)
    }

    /// Synchronous peek into the in-memory decoded PCM cache.
    func peekDecoded(soundId: UUID) -> DecodedSoundClip? {
        guard CapabilityAssetSentinelPolicy.mayServePeek(id: soundId),
              !isBlacklisted(soundId) else { return nil }
        return pcmCache.get(soundId: soundId)
    }

    /// Returns true if `soundId` is listed in `AssetBlacklistSnapshot.soundIds`.
    func isBlacklisted(_ soundId: UUID) -> Bool {
        blacklistedSoundIdsProvider().contains(soundId)
    }

    /// Loads and decodes a sound clip (PCM cache -> `.sounds` disk bucket ->
    /// `ViewerAsset` HTTP fetch). Deduplicates concurrent requests per `soundId`.
    func loadClip(soundId: UUID) async -> Result<DecodedSoundClip, WorldSoundFetchError> {
        // Sentinel refusal lands before blacklist, PCM,
        // disk, and capability lookup (Android 4bf5604c).
        guard CapabilityAssetSentinelPolicy.mayFetch(id: soundId) else {
            return .failure(.sentinelSoundId)
        }
        guard !isBlacklisted(soundId) else {
            return .failure(.blacklisted)
        }
        if let cached = pcmCache.get(soundId: soundId) {
            return .success(cached)
        }

        if let existing = inFlight[soundId] {
            return await existing.value
        }

        let diskCache = diskCacheProvider()
        let allowFetch = isAssetFetchAllowed()
        let capabilityUrl = capabilityUrlProvider()
        let policy = policyProvider()
        sessionHolder?.updatePolicy(policy)
        let pcmCache = self.pcmCache
        let dataLoader = self.dataLoader

        let created = Task.detached(priority: .utility) { () -> Result<DecodedSoundClip, WorldSoundFetchError> in
            await Self.fetchAndDecodeOffActor(
                soundId: soundId,
                pcmCache: pcmCache,
                diskCache: diskCache,
                allowFetch: allowFetch,
                capabilityUrl: capabilityUrl,
                policy: policy,
                dataLoader: dataLoader
            )
        }
        inFlight[soundId] = created
        let outcome = await created.value
        if inFlight[soundId] == created {
            inFlight.removeValue(forKey: soundId)
        }
        return outcome
    }

    /// Prefetches and decodes a sound asset into both `.sounds` disk cache and
    /// in-memory PCM LRU cache without triggering playback.
    func preload(soundId: UUID) {
        guard CapabilityAssetSentinelPolicy.mayRequest(id: soundId),
              !isBlacklisted(soundId), pcmCache.get(soundId: soundId) == nil else {
            return
        }
        Task { [weak self] in
            _ = await self?.loadClip(soundId: soundId)
        }
    }

    /// Cancels all in-flight fetches and resets the redirect-guarded session
    /// back to `.publicOnly` (e.g. on logout/disconnect or grid switch).
    func cancelInFlight() {
        let tasks = Array(inFlight.values)
        inFlight.removeAll()
        for task in tasks {
            task.cancel()
        }
        sessionHolder?.resetAndInvalidate(policy: .publicOnly)
    }

    private static func fetchAndDecodeOffActor(
        soundId: UUID,
        pcmCache: SoundPcmCache,
        diskCache: DiskByteCache?,
        allowFetch: Bool,
        capabilityUrl: String?,
        policy: EndpointSecurityPolicy,
        dataLoader: DataLoader
    ) async -> Result<DecodedSoundClip, WorldSoundFetchError> {
        guard CapabilityAssetSentinelPolicy.mayFetch(id: soundId) else {
            return .failure(.sentinelSoundId)
        }
        if let cached = pcmCache.get(soundId: soundId) {
            return .success(cached)
        }

        let cacheKey = Self.diskCacheKey(for: soundId)

        // 1. Check compressed `.ogg` disk cache (`.sounds` bucket).
        if let diskData = diskCache?.get(key: cacheKey), !diskData.isEmpty {
            switch OggVorbisDecoder.decode(soundId: soundId, data: diskData) {
            case .success(let clip):
                pcmCache.put(clip)
                return .success(clip)
            case .failure:
                // Corrupt cached bytes; fall through to re-fetch if allowed.
                break
            }
        }

        // 2. Enforce No-Asset-Fetch mode before touching the network.
        guard allowFetch else {
            return .failure(.assetFetchDisabled)
        }

        // 3. Validate ViewerAsset capability URL with EndpointSecurityPolicy.
        guard let capUrl = capabilityUrl,
              !capUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return .failure(.noCapability)
        }
        guard let url = ViewerAssetSoundURL.build(
            capabilityUrl: capUrl,
            soundId: soundId,
            policy: policy
        ) else {
            return .failure(.invalidCapabilityUrl)
        }

        // 4. Download compressed Ogg Vorbis bytes.
        let data: Data
        let status: Int
        do {
            (data, status) = try await dataLoader(url)
        } catch {
            return .failure(.networkFailure(error.localizedDescription))
        }

        guard (200 ... 299).contains(status) else {
            return .failure(.httpStatus(status))
        }
        guard !data.isEmpty else {
            return .failure(.emptyPayload)
        }

        // 5. Decode into 44.1 kHz mono PCM (capped at 35 s).
        switch OggVorbisDecoder.decode(soundId: soundId, data: data) {
        case .success(let clip):
            diskCache?.put(key: cacheKey, data: data)
            pcmCache.put(clip)
            return .success(clip)
        case .failure(let error):
            return .failure(.decodeFailed(error))
        }
    }

    static func diskCacheKey(for soundId: UUID) -> String {
        "sound_\(soundId.uuidString.lowercased()).ogg"
    }
}

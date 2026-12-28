// Linkpoint for iOS — ViewerAsset HTTP texture fetch & Apple ImageIO J2K decoder.
//
// Implements `TextureFetchSource` (from `SharedTextureStreamer.swift`) using
// foreground-only `URLSessionConfiguration.ephemeral` networking over the region
// `ViewerAsset` capability (`?texture_id=<uuid>`) and Apple's native `ImageIO`
// (`CGImageSource`) JPEG 2000 decoder.
//
// Pure Foundation + CoreGraphics + ImageIO (no UIKit or `linkpoint_base` import)
// so `Package.swift` compiles and unit-tests it directly on macOS.

import CoreGraphics
import Foundation
import ImageIO

/// Builds the `ViewerAsset` texture request URL (`?texture_id=<uuid>` or
/// `&texture_id=<uuid>` when the capability URL already carries query items).
enum ViewerAssetTextureURL {
    static func build(
        capabilityUrl: String,
        textureId: UUID,
        policy: EndpointSecurityPolicy = .publicOnly
    ) -> URL? {
        let trimmed = capabilityUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              (try? policy.validateUrl(trimmed)) != nil else { return nil }
        let separator = trimmed.contains("?") ? "&" : "?"
        let fullString = "\(trimmed)\(separator)texture_id=\(textureId.uuidString.lowercased())"
        return try? policy.validateUrl(fullString)
    }
}

/// Builds the `ViewerAsset` EEP settings request plan (`?settings_id=<uuid>`,
/// `Accept: application/llsd+xml`, 30 s timeout) via `EepSettingsPolicy`.
enum ViewerAssetSettingsURL {
    static func plan(
        capabilityUrl: String?,
        assetId: UUID?
    ) -> EepFetchPlanResult {
        EepSettingsPolicy.fetchPlan(capability: capabilityUrl, assetID: assetId)
    }
}

/// Errors produced while fetching or decoding a texture over `ViewerAsset`.
enum ViewerAssetTextureError: LocalizedError, Equatable {
    case assetFetchDisabled
    case noCapability
    case invalidCapabilityUrl(String)
    case httpStatus(Int)
    case networkFailure(String)
    case decodeFailed
    case emptyImage

    var errorDescription: String? {
        switch self {
        case .assetFetchDisabled:
            return "Texture preview is disabled while No-Asset-Fetch mode is enabled."
        case .noCapability:
            return "This region does not offer the ViewerAsset capability."
        case .invalidCapabilityUrl:
            return "The ViewerAsset capability URL is not usable."
        case .httpStatus(let code):
            return "Could not download texture (HTTP \(code))."
        case .networkFailure(let message):
            return "Could not download texture: \(message)"
        case .decodeFailed:
            return "Could not decode JPEG 2000 texture image."
        case .emptyImage:
            return "Decoded texture image was empty."
        }
    }
}

/// Upright decoded texture frame produced by `ImageIOTextureDecoder`.
struct DecodedTextureImage {
    let cgImage: CGImage
    let width: Int
    let height: Int
    let hasAlpha: Bool
    let rgba8: Data

    /// Converts this decoded frame into a `PooledTextureData` entry for
    /// `SharedTextureStreamer` / `SharedRenderResourcePool`.
    func toPooledTextureData(isPreviewMip: Bool, targetMaxDimension: Int) -> PooledTextureData {
        PooledTextureData(
            width: width,
            height: height,
            hasAlpha: hasAlpha,
            levels: [rgba8],
            isPreviewMip: isPreviewMip,
            targetMaxDimension: targetMaxDimension
        )
    }
}

/// Decodes JPEG 2000 (and standard image formats) using Apple's native
/// `ImageIO` (`CGImageSource`) framework — no bundled C/C++ J2K decoder.
enum ImageIOTextureDecoder {
    static func decode(data: Data, maxDimension: Int = 1024) -> DecodedTextureImage? {
        guard !data.isEmpty else {
            return nil
        }
        switch J2kSizValidationPolicy.validate(data) {
        case .ok, .notJpeg2000:
            break
        case .invalidInput, .unsupported, .imageTooLarge:
            return nil
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }

        let decoded: CGImage?
        if maxDimension > 0 {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxDimension,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(source, 0, nil)
        } else {
            decoded = CGImageSourceCreateImageAtIndex(source, 0, nil)
        }

        guard let cgImage = decoded, cgImage.width > 0, cgImage.height > 0 else {
            return nil
        }

        let width = cgImage.width
        let height = cgImage.height
        let alphaInfo = cgImage.alphaInfo
        let hasAlpha: Bool
        switch alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly:
            hasAlpha = true
        default:
            hasAlpha = false
        }

        let bytesPerRow = width * 4
        var rgba = Data(count: bytesPerRow * height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue

        let rendered: Bool = rgba.withUnsafeMutableBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }

        guard rendered else { return nil }

        return DecodedTextureImage(
            cgImage: cgImage,
            width: width,
            height: height,
            hasAlpha: hasAlpha,
            rgba8: rgba
        )
    }
}

/// Doubly-linked-list LRU cache supporting entry-count and/or byte-cost caps.
/// Not thread-safe on its own; callers must synchronize access (e.g. via `NSLock`).
private final class BoundedLRUCache<Key: Hashable, Value> {
    private final class Node {
        let key: Key
        var value: Value
        var cost: Int
        weak var prev: Node?
        var next: Node?

        init(key: Key, value: Value, cost: Int) {
            self.key = key
            self.value = value
            self.cost = cost
        }
    }

    private let maxCount: Int?
    private let maxCost: Int?
    private var map: [Key: Node] = [:]
    private var head: Node?
    private var tail: Node?
    private(set) var totalCost: Int = 0

    var count: Int {
        map.count
    }

    init(maxCount: Int? = nil, maxCost: Int? = nil) {
        self.maxCount = maxCount.map { max($0, 0) }
        self.maxCost = maxCost.map { max($0, 0) }
    }

    func contains(_ key: Key) -> Bool {
        map[key] != nil
    }

    func get(_ key: Key) -> Value? {
        guard let node = map[key] else { return nil }
        moveToHead(node)
        return node.value
    }

    func set(_ value: Value, forKey key: Key, cost: Int = 1) {
        let safeCost = max(cost, 0)
        if let maxCount, maxCount == 0 {
            removeValue(forKey: key)
            return
        }
        if let maxCost, safeCost > maxCost {
            removeValue(forKey: key)
            return
        }
        if let existing = map[key] {
            totalCost += (safeCost - existing.cost)
            existing.value = value
            existing.cost = safeCost
            moveToHead(existing)
        } else {
            let node = Node(key: key, value: value, cost: safeCost)
            map[key] = node
            totalCost += safeCost
            insertAtHead(node)
        }
        evictIfNeeded()
    }

    @discardableResult
    func removeValue(forKey key: Key) -> Value? {
        guard let node = map.removeValue(forKey: key) else { return nil }
        unlink(node)
        totalCost -= node.cost
        return node.value
    }

    func removeAll() {
        var cursor = head
        while let current = cursor {
            let next = current.next
            current.prev = nil
            current.next = nil
            cursor = next
        }
        head = nil
        tail = nil
        map.removeAll()
        totalCost = 0
    }

    private func insertAtHead(_ node: Node) {
        node.prev = nil
        node.next = head
        head?.prev = node
        head = node
        if tail == nil {
            tail = node
        }
    }

    private func moveToHead(_ node: Node) {
        guard head !== node else { return }
        unlink(node)
        insertAtHead(node)
    }

    private func unlink(_ node: Node) {
        let prev = node.prev
        let next = node.next
        if let prev {
            prev.next = next
        } else {
            head = next
        }
        if let next {
            next.prev = prev
        } else {
            tail = prev
        }
        node.prev = nil
        node.next = nil
    }

    private func evictIfNeeded() {
        while let lru = tail {
            let exceedsCount = maxCount.map { map.count > $0 } ?? false
            let exceedsCost = maxCost.map { totalCost > $0 } ?? false
            guard exceedsCount || exceedsCost else { break }
            map.removeValue(forKey: lru.key)
            unlink(lru)
            totalCost -= lru.cost
        }
    }
}

/// Foreground-only `TextureFetchSource` backed by the region `ViewerAsset`
/// capability and Apple `ImageIO` JPEG 2000 decoding.
///
/// Honors `isAssetFetchAllowed()` (wired to `!textModePreferences.noAssetFetch`)
/// before issuing any network request.
final class ViewerAssetTextureFetchSource: TextureFetchSource {
    typealias DataLoader = (URL) async throws -> (Data, Int)
    typealias ImageDecoder = (Data, Int) -> DecodedTextureImage?

    static let defaultMaxRawCacheBytes: Int = HttpResponseCapPolicy.maxTextureResponseBytes
    static let defaultMaxFullCacheEntries: Int = 64
    static let defaultMaxMipCacheEntries: Int = 128
    static let defaultMaxDecodedImageCacheEntries: Int = 64

    private struct DecodeKey: Hashable {
        let id: UUID
        let maxDimension: Int
    }

    private struct InFlightRawFetch {
        let token: UInt64
        let task: Task<Result<Data, ViewerAssetTextureError>, Never>
    }

    private struct InFlightDecode {
        let token: UInt64
        let task: Task<Result<DecodedTextureImage, ViewerAssetTextureError>, Never>
    }

    private struct CachedDecodedImage {
        let image: DecodedTextureImage
        let targetMaxDimension: Int

        func satisfies(effectiveMax: Int) -> Bool {
            targetMaxDimension >= effectiveMax || max(image.width, image.height) >= effectiveMax
        }
    }

    private let baseMaxDimension: Int
    private var dynamicMaxDimension: Int?
    private let capabilityUrlProvider: () -> String?
    private let isAssetFetchAllowed: () -> Bool
    private let policyProvider: () -> EndpointSecurityPolicy
    private let onBytesTransferred: ((Int64) -> Void)?
    private let sessionHolder: EndpointPolicySessionHolder?
    private let dataLoader: DataLoader
    private let imageDecoder: ImageDecoder

    var maxDimension: Int {
        lock.lock()
        defer { lock.unlock() }
        return dynamicMaxDimension ?? baseMaxDimension
    }

    private let lock = NSLock()
    private let fullCache: BoundedLRUCache<UUID, PooledTextureData>
    private let mipCache: BoundedLRUCache<UUID, PooledTextureData>
    private let decodedImageCache: BoundedLRUCache<UUID, CachedDecodedImage>
    private let rawByteCache: BoundedLRUCache<UUID, Data>
    private var inFlightRawFetches: [UUID: InFlightRawFetch] = [:]
    private var inFlightDecodes: [DecodeKey: InFlightDecode] = [:]
    private var nextTaskToken: UInt64 = 1
    private var cacheEpoch: UInt64 = 0
    private var idGenerations: [UUID: UInt64] = [:]

    /// Exposes cache entry/byte counts for unit tests and benchmarks.
    var cachedFullCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return fullCache.count
    }

    var cachedMipCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return mipCache.count
    }

    var cachedDecodedImageCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return decodedImageCache.count
    }

    var cachedRawByteCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return rawByteCache.totalCost
    }

    /// Foreground-only URLSession (`.ephemeral`, never `.background`) guarded
    /// by `EndpointPolicyRedirectDelegate`.
    static func makeForegroundSession(policy: EndpointSecurityPolicy = .publicOnly) -> URLSession {
        EndpointPolicySessionFactory.makeSession(
            policy: policy,
            timeoutIntervalForRequest: 30,
            timeoutIntervalForResource: 60
        )
    }

    /// Exposes the active foreground `URLSessionConfiguration` for unit tests.
    var foregroundSessionConfiguration: URLSessionConfiguration? {
        sessionHolder?.currentConfiguration
    }

    /// Exposes the active foreground `URLSessionDelegate` for unit tests.
    var foregroundSessionDelegate: URLSessionDelegate? {
        sessionHolder?.currentSession.delegate
    }

    init(
        maxDimension: Int = 1024,
        capabilityUrlProvider: @escaping () -> String?,
        isAssetFetchAllowed: @escaping () -> Bool = { true },
        policyProvider: @escaping () -> EndpointSecurityPolicy = { .publicOnly },
        onBytesTransferred: ((Int64) -> Void)? = nil,
        dataLoader: DataLoader? = nil,
        maxRawCacheBytes: Int = ViewerAssetTextureFetchSource.defaultMaxRawCacheBytes,
        maxFullCacheEntries: Int = ViewerAssetTextureFetchSource.defaultMaxFullCacheEntries,
        maxMipCacheEntries: Int = ViewerAssetTextureFetchSource.defaultMaxMipCacheEntries,
        maxDecodedImageCacheEntries: Int = ViewerAssetTextureFetchSource.defaultMaxDecodedImageCacheEntries,
        imageDecoder: ImageDecoder? = nil
    ) {
        self.baseMaxDimension = max(maxDimension, 64)
        self.capabilityUrlProvider = capabilityUrlProvider
        self.isAssetFetchAllowed = isAssetFetchAllowed
        self.policyProvider = policyProvider
        self.onBytesTransferred = onBytesTransferred
        self.fullCache = BoundedLRUCache(maxCount: maxFullCacheEntries)
        self.mipCache = BoundedLRUCache(maxCount: maxMipCacheEntries)
        self.decodedImageCache = BoundedLRUCache(maxCount: maxDecodedImageCacheEntries)
        self.rawByteCache = BoundedLRUCache(maxCost: maxRawCacheBytes)
        self.imageDecoder = imageDecoder ?? { data, dim in
            ImageIOTextureDecoder.decode(data: data, maxDimension: dim)
        }
        if let dataLoader {
            self.sessionHolder = nil
            self.dataLoader = dataLoader
        } else {
            let holder = EndpointPolicySessionHolder(
                policy: policyProvider(),
                timeoutIntervalForRequest: 30,
                timeoutIntervalForResource: 60
            )
            self.sessionHolder = holder
            self.dataLoader = { url in
                holder.updatePolicy(policyProvider())
                let (data, response) = try await holder.boundedData(
                    from: url,
                    maxResponseBytes: HttpResponseCapPolicy.maxTextureResponseBytes
                )
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                return (data, status)
            }
        }
    }

    /// Updates the dynamic decode dimension ceiling (e.g., from Data Saver caps).
    func setMaxDimension(_ dimension: Int) {
        lock.lock()
        dynamicMaxDimension = max(dimension, 64)
        lock.unlock()
    }

    /// Updates the active grid `EndpointSecurityPolicy` on the foreground session.
    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        sessionHolder?.updatePolicy(policy)
    }

    /// Invalidates the foreground `URLSession`, resets its policy, clears all
    /// caches, and cancels in-flight tasks (called on logout/grid switch).
    func invalidateSession(resettingPolicyTo policy: EndpointSecurityPolicy = .publicOnly) {
        resetCachesAndInFlightTasks()
        sessionHolder?.resetAndInvalidate(policy: policy)
    }

    // MARK: - TextureFetchSource

    func peek(id: UUID) -> PooledTextureData? {
        // Android a59b5124 (s1894): a stale null/BoM
        // sentinel entry is never served.
        guard TextureFetcherNullIdPolicy
            .mayServePeek(id: id) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return fullCache.get(id)
    }

    func peekMip(id: UUID) -> PooledTextureData? {
        guard TextureFetcherNullIdPolicy
            .mayServePeek(id: id) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return mipCache.get(id)
    }

    func hasAny(id: UUID) -> Bool {
        guard TextureFetcherNullIdPolicy
            .mayReportState(id: id) else { return false }
        lock.lock()
        defer { lock.unlock() }
        return fullCache.contains(id) || mipCache.contains(id)
    }

    func release(id: UUID) {
        lock.lock()
        fullCache.removeValue(forKey: id)
        decodedImageCache.removeValue(forKey: id)
        lock.unlock()
    }

    func releaseMip(id: UUID) {
        lock.lock()
        mipCache.removeValue(forKey: id)
        lock.unlock()
    }

    func clearAll() {
        resetCachesAndInFlightTasks()
    }

    /// Evicts only the specified non-local texture UUIDs from all in-memory caches,
    /// cancels matching in-flight raw fetches and decodes, and bumps per-UUID
    /// generation counters so stale completions cannot repopulate the cache.
    func invalidate(ids: Set<UUID>) {
        let targetIds = Set(ids.filter { !LocalTextureRegistry.isLocalTextureId($0) })
        guard !targetIds.isEmpty else { return }

        var rawTasks: [Task<Result<Data, ViewerAssetTextureError>, Never>] = []
        var decodeTasks: [Task<Result<DecodedTextureImage, ViewerAssetTextureError>, Never>] = []

        lock.lock()
        for id in targetIds {
            idGenerations[id, default: 0] &+= 1
            fullCache.removeValue(forKey: id)
            mipCache.removeValue(forKey: id)
            decodedImageCache.removeValue(forKey: id)
            rawByteCache.removeValue(forKey: id)
            if let inFlightRaw = inFlightRawFetches.removeValue(forKey: id) {
                rawTasks.append(inFlightRaw.task)
            }
        }
        let matchingDecodeKeys = inFlightDecodes.keys.filter { targetIds.contains($0.id) }
        for key in matchingDecodeKeys {
            if let inFlightDecode = inFlightDecodes.removeValue(forKey: key) {
                decodeTasks.append(inFlightDecode.task)
            }
        }
        lock.unlock()

        for task in rawTasks {
            task.cancel()
        }
        for task in decodeTasks {
            task.cancel()
        }
    }

    @discardableResult
    func observeFullAsync(
        id: UUID,
        targetMaxDimension: Int,
        highPriority: Bool,
        onReady: @escaping (PooledTextureData) -> Void,
        onFailed: @escaping () -> Void
    ) -> Bool {
        let dim = min(max(targetMaxDimension, 64), maxDimension)
        if let cached = peek(id: id), cached.targetMaxDimension >= dim {
            onReady(cached)
            return true
        }
        let policy = policyProvider()
        guard isAssetFetchAllowed(),
              let cap = capabilityUrlProvider(),
              ViewerAssetTextureURL.build(capabilityUrl: cap, textureId: id, policy: policy) != nil else {
            return false
        }
        Task(priority: highPriority ? .userInitiated : .utility) {
            let result = await self.fetchDecodedImage(id: id, maxDimension: dim, isPreviewMip: false)
            switch result {
            case .success(let decoded):
                onReady(decoded.toPooledTextureData(isPreviewMip: false, targetMaxDimension: dim))
            case .failure:
                onFailed()
            }
        }
        return true
    }

    @discardableResult
    func observeMipAsync(
        id: UUID,
        targetMaxDimension: Int,
        onReady: @escaping (PooledTextureData) -> Void,
        onFailed: @escaping () -> Void
    ) -> Bool {
        let dim = min(max(targetMaxDimension, 32), maxDimension)
        if let cached = peekMip(id: id), cached.targetMaxDimension >= dim {
            onReady(cached)
            return true
        }
        let policy = policyProvider()
        guard isAssetFetchAllowed(),
              let cap = capabilityUrlProvider(),
              ViewerAssetTextureURL.build(capabilityUrl: cap, textureId: id, policy: policy) != nil else {
            return false
        }
        Task(priority: .utility) {
            let result = await self.fetchDecodedImage(id: id, maxDimension: dim, isPreviewMip: true)
            switch result {
            case .success(let decoded):
                onReady(decoded.toPooledTextureData(isPreviewMip: true, targetMaxDimension: dim))
            case .failure:
                onFailed()
            }
        }
        return true
    }

    // MARK: - Async preview fetch

    /// Fetches and decodes a texture for inline preview (or streaming),
    /// honoring `isAssetFetchAllowed()` before touching the network.
    func fetchDecodedImage(
        id: UUID,
        maxDimension requestedMax: Int? = nil,
        isPreviewMip: Bool = false
    ) async -> Result<DecodedTextureImage, ViewerAssetTextureError> {
        let currentMax = maxDimension
        let effectiveMax = min(max(requestedMax ?? currentMax, 32), currentMax)

        let (startEpoch, startGeneration, cachedDecoded): (UInt64, UInt64, CachedDecodedImage?) = lock.withLock {
            (cacheEpoch, idGenerations[id, default: 0], decodedImageCache.get(id))
        }
        if let cachedDecoded, cachedDecoded.satisfies(effectiveMax: effectiveMax) {
            return .success(cachedDecoded.image)
        }

        guard isAssetFetchAllowed() else {
            return .failure(.assetFetchDisabled)
        }

        guard let cap = capabilityUrlProvider(), !cap.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.noCapability)
        }

        let policy = policyProvider()
        guard let url = ViewerAssetTextureURL.build(capabilityUrl: cap, textureId: id, policy: policy),
              (try? policy.validateUrl(url.absoluteString)) != nil else {
            return .failure(.invalidCapabilityUrl("blocked"))
        }

        let decodeKey = DecodeKey(id: id, maxDimension: effectiveMax)
        let decodeLookup: (cached: DecodedTextureImage?, task: Task<Result<DecodedTextureImage, ViewerAssetTextureError>, Never>?) = lock.withLock {
            if let cached = decodedImageCache.get(id), cached.satisfies(effectiveMax: effectiveMax) {
                return (cached.image, nil)
            }
            if let existing = inFlightDecodes[decodeKey] {
                return (nil, existing.task)
            }
            let token = nextTaskToken
            nextTaskToken &+= 1
            let task = Task<Result<DecodedTextureImage, ViewerAssetTextureError>, Never> {
                let rawResult = await self.fetchRawBytes(
                    id: id,
                    url: url,
                    startEpoch: startEpoch,
                    startGeneration: startGeneration
                )
                let decodeResult: Result<DecodedTextureImage, ViewerAssetTextureError>
                switch rawResult {
                case .failure(let error):
                    decodeResult = .failure(error)
                case .success(let data):
                    if Task.isCancelled {
                        decodeResult = .failure(.networkFailure("Cancelled"))
                    } else if let decoded = self.imageDecoder(data, effectiveMax) {
                        decodeResult = .success(decoded)
                    } else {
                        decodeResult = .failure(.decodeFailed)
                    }
                }

                self.lock.withLock {
                    if self.inFlightDecodes[decodeKey]?.token == token {
                        self.inFlightDecodes.removeValue(forKey: decodeKey)
                    }
                }
                return decodeResult
            }
            inFlightDecodes[decodeKey] = InFlightDecode(token: token, task: task)
            return (nil, task)
        }

        if let cached = decodeLookup.cached {
            return .success(cached)
        }
        guard let decodeTask = decodeLookup.task else {
            return .failure(.decodeFailed)
        }

        let result = await decodeTask.value
        if case .success(let decoded) = result {
            let pooled = decoded.toPooledTextureData(isPreviewMip: isPreviewMip, targetMaxDimension: effectiveMax)
            lock.withLock {
                if cacheEpoch == startEpoch,
                   idGenerations[id, default: 0] == startGeneration,
                   !Task.isCancelled {
                    if isPreviewMip {
                        mipCache.set(pooled, forKey: id)
                    } else {
                        fullCache.set(pooled, forKey: id)
                        let existingTarget = decodedImageCache.get(id)?.targetMaxDimension ?? 0
                        if effectiveMax >= existingTarget {
                            decodedImageCache.set(
                                CachedDecodedImage(image: decoded, targetMaxDimension: effectiveMax),
                                forKey: id
                            )
                        }
                    }
                }
            }
        }

        return result
    }

    // MARK: - Private helpers

    private func fetchRawBytes(
        id: UUID,
        url: URL,
        startEpoch: UInt64,
        startGeneration: UInt64
    ) async -> Result<Data, ViewerAssetTextureError> {
        let rawLookup: (cached: Data?, task: Task<Result<Data, ViewerAssetTextureError>, Never>?) = lock.withLock {
            if cacheEpoch == startEpoch,
               idGenerations[id, default: 0] == startGeneration,
               let cachedRaw = rawByteCache.get(id) {
                return (cachedRaw, nil)
            }
            if let existing = inFlightRawFetches[id] {
                return (nil, existing.task)
            }
            let token = nextTaskToken
            nextTaskToken &+= 1
            let task = Task<Result<Data, ViewerAssetTextureError>, Never> {
                let result: Result<Data, ViewerAssetTextureError>
                do {
                    let (data, status) = try await self.dataLoader(url)
                    if !data.isEmpty {
                        self.onBytesTransferred?(Int64(data.count))
                    }
                    if !(200 ... 299).contains(status) {
                        result = .failure(.httpStatus(status))
                    } else if data.isEmpty {
                        result = .failure(.emptyImage)
                    } else {
                        result = .success(data)
                    }
                } catch {
                    result = .failure(.networkFailure(error.localizedDescription))
                }

                self.lock.withLock {
                    if self.inFlightRawFetches[id]?.token == token {
                        self.inFlightRawFetches.removeValue(forKey: id)
                    }
                    if case .success(let data) = result,
                       self.cacheEpoch == startEpoch,
                       self.idGenerations[id, default: 0] == startGeneration,
                       !Task.isCancelled {
                        self.rawByteCache.set(data, forKey: id, cost: data.count)
                    }
                }
                return result
            }
            inFlightRawFetches[id] = InFlightRawFetch(token: token, task: task)
            return (nil, task)
        }

        if let cachedRaw = rawLookup.cached {
            return .success(cachedRaw)
        }
        guard let rawTask = rawLookup.task else {
            return .failure(.emptyImage)
        }

        return await rawTask.value
    }

    private func resetCachesAndInFlightTasks() {
        lock.lock()
        cacheEpoch &+= 1
        idGenerations.removeAll()
        fullCache.removeAll()
        mipCache.removeAll()
        decodedImageCache.removeAll()
        rawByteCache.removeAll()
        let rawTasks = inFlightRawFetches.values.map(\.task)
        let decodeTasks = inFlightDecodes.values.map(\.task)
        inFlightRawFetches.removeAll()
        inFlightDecodes.removeAll()
        lock.unlock()

        for task in rawTasks {
            task.cancel()
        }
        for task in decodeTasks {
            task.cancel()
        }
    }
}

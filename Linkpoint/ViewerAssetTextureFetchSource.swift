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

/// Foreground-only `TextureFetchSource` backed by the region `ViewerAsset`
/// capability and Apple `ImageIO` JPEG 2000 decoding.
///
/// Honors `isAssetFetchAllowed()` (wired to `!textModePreferences.noAssetFetch`)
/// before issuing any network request.
final class ViewerAssetTextureFetchSource: TextureFetchSource {
    typealias DataLoader = (URL) async throws -> (Data, Int)

    private let baseMaxDimension: Int
    private var dynamicMaxDimension: Int?
    private let capabilityUrlProvider: () -> String?
    private let isAssetFetchAllowed: () -> Bool
    private let policyProvider: () -> EndpointSecurityPolicy
    private let onBytesTransferred: ((Int64) -> Void)?
    private let sessionHolder: EndpointPolicySessionHolder?
    private let dataLoader: DataLoader

    var maxDimension: Int {
        lock.lock()
        defer { lock.unlock() }
        return dynamicMaxDimension ?? baseMaxDimension
    }

    private let lock = NSLock()
    private var fullCache: [UUID: PooledTextureData] = [:]
    private var mipCache: [UUID: PooledTextureData] = [:]
    private var decodedImageCache: [UUID: DecodedTextureImage] = [:]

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
        dataLoader: DataLoader? = nil
    ) {
        self.baseMaxDimension = max(maxDimension, 64)
        self.capabilityUrlProvider = capabilityUrlProvider
        self.isAssetFetchAllowed = isAssetFetchAllowed
        self.policyProvider = policyProvider
        self.onBytesTransferred = onBytesTransferred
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

    /// Invalidates the foreground `URLSession` and resets its policy (called on logout/grid switch).
    func invalidateSession(resettingPolicyTo policy: EndpointSecurityPolicy = .publicOnly) {
        sessionHolder?.resetAndInvalidate(policy: policy)
    }

    // MARK: - TextureFetchSource

    func peek(id: UUID) -> PooledTextureData? {
        lock.lock()
        defer { lock.unlock() }
        return fullCache[id]
    }

    func peekMip(id: UUID) -> PooledTextureData? {
        lock.lock()
        defer { lock.unlock() }
        return mipCache[id]
    }

    func hasAny(id: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return fullCache[id] != nil || mipCache[id] != nil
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
        lock.lock()
        fullCache.removeAll()
        mipCache.removeAll()
        decodedImageCache.removeAll()
        lock.unlock()
    }

    @discardableResult
    func observeFullAsync(
        id: UUID,
        targetMaxDimension: Int,
        highPriority: Bool,
        onReady: @escaping (PooledTextureData) -> Void,
        onFailed: @escaping () -> Void
    ) -> Bool {
        if let cached = peek(id: id) {
            onReady(cached)
            return true
        }
        let policy = policyProvider()
        guard isAssetFetchAllowed(),
              let cap = capabilityUrlProvider(),
              ViewerAssetTextureURL.build(capabilityUrl: cap, textureId: id, policy: policy) != nil else {
            return false
        }
        let dim = min(max(targetMaxDimension, 64), maxDimension)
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
        if let cached = peekMip(id: id) {
            onReady(cached)
            return true
        }
        let policy = policyProvider()
        guard isAssetFetchAllowed(),
              let cap = capabilityUrlProvider(),
              ViewerAssetTextureURL.build(capabilityUrl: cap, textureId: id, policy: policy) != nil else {
            return false
        }
        let dim = min(max(targetMaxDimension, 32), maxDimension)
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

        if !isPreviewMip {
            lock.lock()
            let cached = decodedImageCache[id]
            lock.unlock()
            if let cached {
                return .success(cached)
            }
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

        let data: Data
        let status: Int
        do {
            (data, status) = try await dataLoader(url)
        } catch {
            return .failure(.networkFailure(error.localizedDescription))
        }

        if !data.isEmpty {
            onBytesTransferred?(Int64(data.count))
        }

        guard (200 ... 299).contains(status) else {
            return .failure(.httpStatus(status))
        }

        guard !data.isEmpty else {
            return .failure(.emptyImage)
        }

        guard let decoded = ImageIOTextureDecoder.decode(data: data, maxDimension: effectiveMax) else {
            return .failure(.decodeFailed)
        }

        let pooled = decoded.toPooledTextureData(isPreviewMip: isPreviewMip, targetMaxDimension: effectiveMax)
        lock.lock()
        if isPreviewMip {
            mipCache[id] = pooled
        } else {
            fullCache[id] = pooled
            decodedImageCache[id] = decoded
        }
        lock.unlock()

        return .success(decoded)
    }
}

// Linkpoint for iOS — Concrete iOS TextureFetchSource (J2K decode) & Filament Metal Uploader.
//
// Implements `TextureFetchSource` (`SharedTextureStreamer.swift:L79-L107`) using
// native iOS ImageIO / CoreGraphics (`CGImageSourceCreateWithData`), which
// natively decodes Second Life JPEG 2000 (`.j2k` / `.jp2`) codestreams into
// RGBA8 `PooledTextureData` without third-party wrappers.
//
// `FilamentTextureUploader` drains `SharedTextureStreamer.readyForGpuQueue` on
// the Metal render thread using Filament 1.81's level-0 + `generateMipmaps`
// 2D upload path and 9-arg per-face cubemap upload path (`zoffset = face, depth = 1`),
// updating `GpuTextureStore` accounting and destroying evicted GPU textures.

import CoreGraphics
import Foundation
import ImageIO

/// Concrete iOS `TextureFetchSource` with native ImageIO JPEG 2000 decoding,
/// bounded memory cache, and background pause/resume gating.
final class IosTextureFetchSource: TextureFetchSource {
    /// Raw encoded texture bytes (J2K/JP2/PNG) provider for a given texture UUID.
    typealias RawTextureProvider = (UUID) -> Data?

    let maxDimension: Int

    private let lock = NSLock()
    private let decodeQueue = DispatchQueue(
        label: "linkpoint.ios.j2k-decode",
        qos: .userInitiated,
        attributes: .concurrent
    )
    private let rawProvider: RawTextureProvider
    private var fullCache: [UUID: PooledTextureData] = [:]
    private var mipCache: [UUID: PooledTextureData] = [:]
    private var inFlightFull: Set<UUID> = []
    private var inFlightMip: Set<UUID> = []
    private var paused: Bool = false

    init(
        maxDimension: Int = 512,
        rawProvider: @escaping RawTextureProvider = { _ in nil }
    ) {
        self.maxDimension = max(maxDimension, TextureDistancePolicy.minPreloadMipDimension)
        self.rawProvider = rawProvider
    }

    /// Pause or resume background J2K decode activity when iOS backgrounds the app.
    func setPaused(_ isPaused: Bool) {
        lock.lock()
        paused = isPaused
        lock.unlock()
    }

    /// Clear cached decoded textures on logout or memory pressure.
    func clearAll() {
        lock.lock()
        fullCache.removeAll()
        mipCache.removeAll()
        inFlightFull.removeAll()
        inFlightMip.removeAll()
        lock.unlock()
    }

    // MARK: - TextureFetchSource

    func peek(id: UUID) -> PooledTextureData? {
        lock.lock(); defer { lock.unlock() }
        return fullCache[id]
    }

    func peekMip(id: UUID) -> PooledTextureData? {
        lock.lock(); defer { lock.unlock() }
        return mipCache[id]
    }

    func hasAny(id: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return fullCache[id] != nil || mipCache[id] != nil
    }

    func release(id: UUID) {
        lock.lock()
        fullCache.removeValue(forKey: id)
        lock.unlock()
    }

    func releaseMip(id: UUID) {
        lock.lock()
        mipCache.removeValue(forKey: id)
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
        lock.lock()
        if paused {
            lock.unlock()
            return false
        }
        if let cached = fullCache[id], cached.targetMaxDimension >= targetMaxDimension {
            lock.unlock()
            onReady(cached)
            return true
        }
        if inFlightFull.contains(id) {
            lock.unlock()
            return true
        }
        inFlightFull.insert(id)
        lock.unlock()

        let clampedTarget = min(max(targetMaxDimension, TextureDistancePolicy.minPreloadMipDimension), maxDimension)
        let qos: DispatchQoS = highPriority ? .userInitiated : .utility
        decodeQueue.async(qos: qos) { [weak self] in
            guard let self else { return }
            defer {
                self.lock.lock()
                self.inFlightFull.remove(id)
                self.lock.unlock()
            }
            guard let raw = self.rawProvider(id),
                  let decoded = Self.decodeImageToRgba8(
                      data: raw,
                      maxPixelSize: clampedTarget,
                      isPreviewMip: false
                  ) else {
                onFailed()
                return
            }
            self.lock.lock()
            self.fullCache[id] = decoded
            self.lock.unlock()
            onReady(decoded)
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
        lock.lock()
        if paused {
            lock.unlock()
            return false
        }
        if let cached = mipCache[id] {
            lock.unlock()
            onReady(cached)
            return true
        }
        if inFlightMip.contains(id) {
            lock.unlock()
            return true
        }
        inFlightMip.insert(id)
        lock.unlock()

        let clampedTarget = min(max(targetMaxDimension, TextureDistancePolicy.minPreloadMipDimension), maxDimension)
        decodeQueue.async(qos: .utility) { [weak self] in
            guard let self else { return }
            defer {
                self.lock.lock()
                self.inFlightMip.remove(id)
                self.lock.unlock()
            }
            guard let raw = self.rawProvider(id),
                  let decoded = Self.decodeImageToRgba8(
                      data: raw,
                      maxPixelSize: clampedTarget,
                      isPreviewMip: true
                  ) else {
                onFailed()
                return
            }
            self.lock.lock()
            self.mipCache[id] = decoded
            self.lock.unlock()
            onReady(decoded)
        }
        return true
    }

    // MARK: - Native ImageIO J2K / JP2 / Image Decoder

    /// Decodes JPEG 2000 (`.j2k` codestream or `.jp2` container) or standard image
    /// data into top-down RGBA8 bytes suitable for Metal level-0 texture upload.
    static func decodeImageToRgba8(
        data: Data,
        maxPixelSize: Int,
        isPreviewMip: Bool
    ) -> PooledTextureData? {
        guard !data.isEmpty else { return nil }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: false,
            kCGImageSourceThumbnailMaxPixelSize: max(maxPixelSize, 1),
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        let alphaInfo = cgImage.alphaInfo
        let hasAlpha: Bool
        switch alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast:
            hasAlpha = true
        default:
            hasAlpha = false
        }

        let bytesPerRow = width * 4
        var rgba = Data(count: bytesPerRow * height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        let rendered: Bool = rgba.withUnsafeMutableBytes { ptr in
            guard let baseAddress = ptr.baseAddress,
                  let ctx = CGContext(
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
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return nil }

        return PooledTextureData(
            width: width,
            height: height,
            hasAlpha: hasAlpha,
            levels: [rgba],
            isPreviewMip: isPreviewMip,
            targetMaxDimension: max(width, height)
        )
    }
}

#if os(iOS)
    /// Uploads decoded textures from `SharedTextureStreamer.readyForGpuQueue` into
    /// `LPFilamentMetalHostBridge` on the main/render thread and synchronizes `GpuTextureStore`.
    final class FilamentTextureUploader {
        private unowned let metalBridge: LPFilamentMetalHostBridge
        private let gpuTextures: GpuTextureStore

        init(metalBridge: LPFilamentMetalHostBridge, gpuTextures: GpuTextureStore) {
            self.metalBridge = metalBridge
            self.gpuTextures = gpuTextures
        }

        /// Uploads a 2D texture entry at level 0 with hardware mipmap generation
        /// and destroys any textures evicted by `GpuTextureStore`.
        @discardableResult
        func upload2D(id: UUID, entry: SharedTextureEntry) -> Bool {
            guard !metalBridge.isDestroyed else { return false }
            let level0 = entry.duplicateMetalTopDownLevel0() ?? entry.data.levels.first
            guard let rgba = level0, !rgba.isEmpty else { return false }

            let key = id.uuidString
            do {
                try metalBridge.uploadTexture2D(
                    forKey: key,
                    width: UInt32(entry.data.width),
                    height: UInt32(entry.data.height),
                    hasAlpha: entry.data.hasAlpha,
                    rgbaData: rgba
                )
                let evicted = gpuTextures.noteUpload(
                    id: id,
                    levelSizes: [Int(entry.data.gpuBytes())]
                )
                for victim in evicted {
                    metalBridge.destroyTexture(forKey: victim.uuidString)
                }
                return true
            } catch {
                return false
            }
        }

        /// Uploads a single cubemap face using Filament 1.81's 9-arg per-face upload
        /// (`zoffset = face, depth = 1`).
        @discardableResult
        func uploadCubemapFace(
            key: String,
            face: UInt32,
            size: UInt32,
            rgbaData: Data
        ) -> Bool {
            guard !metalBridge.isDestroyed else { return false }
            do {
                try metalBridge.uploadCubemapFace(
                    forKey: key,
                    face: face,
                    size: size,
                    rgbaData: rgbaData
                )
                return true
            } catch {
                return false
            }
        }

        /// Evicts all textures unused this frame (e.g. on `didReceiveMemoryWarning`)
        /// and destroys their Filament GPU handles.
        func handleMemoryWarning() {
            let victims = gpuTextures.evictAllUnusedThisFrame()
            for victim in victims {
                metalBridge.destroyTexture(forKey: victim.uuidString)
            }
        }
    }
#endif

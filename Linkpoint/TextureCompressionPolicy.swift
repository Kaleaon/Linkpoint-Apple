// Linkpoint for iOS — hardware texture compression policy.
//
// Mirror cycle 508: Android PR #391 (merge 38a8ddb0, feature 53b1c766)
// ASTC 4x4 / ETC2 hardware texture compression. #331 ahead of it in
// the queue is CI/tooling only, nothing to mirror. This is the exact
// decision layer: pixel-format table (cache tags, wire ids, block
// geometry), compression-profile selection, mip/pyramid byte math,
// the versioned compressed disk-cache codec, and the block-compressor
// seam with result validation.
//
// iOS translation (never a copy of the Android shell): support is
// probed through an injected closure the Filament/Metal layer will
// back with Texture.isTextureFormatSupported — this policy asserts
// nothing about which formats a given Apple GPU exposes. ASTC is
// preferred for both opaque and alpha exactly as Android; ETC2 is
// only selected when the probe says the backend supports it.
// Prior credit: TextureEviction.swift already owns victim selection
// and levelSizes byte summation; this file adds the format-aware
// pyramid math Android PR #391 added to TextureEviction.kt.
// UNVERIFIED-ON-APPLE: no Xcode on this VM; Appetize proof owed.
// Live wiring (native compressor, fetcher/disk-cache integration,
// Filament upload) is base/renderer-owned and NOT claimed here.

import Foundation

/// Pixel/block storage format of a texture's mip levels.
/// RGBA8 stores 4 bytes/texel; block formats store top-down 4x4
/// blocks ready for Filament compressed upload with a full mip chain.
enum TexturePixelFormat: CaseIterable, Equatable {
    case rgba8
    case astc4x4
    case etc2EacRgba8
    case etc2Rgb8

    /// Short identifier embedded in compressed disk-cache keys.
    var cacheTag: String {
        switch self {
        case .rgba8: return "rgba8"
        case .astc4x4: return "astc4x4"
        case .etc2EacRgba8: return "etc2rgba8"
        case .etc2Rgb8: return "etc2rgb8"
        }
    }

    /// Stable wire id stored in CompressedTextureCacheCodec headers.
    var wireId: UInt8 {
        switch self {
        case .rgba8: return 0
        case .astc4x4: return 1
        case .etc2EacRgba8: return 2
        case .etc2Rgb8: return 3
        }
    }

    /// Bytes per compressed block (0 for uncompressed per-texel).
    var blockBytes: Int64 {
        switch self {
        case .rgba8: return 0
        case .astc4x4, .etc2EacRgba8: return 16
        case .etc2Rgb8: return 8
        }
    }

    var blockWidth: Int64 { self == .rgba8 ? 1 : 4 }
    var blockHeight: Int64 { self == .rgba8 ? 1 : 4 }
    var isCompressed: Bool { blockBytes > 0 }

    static func fromWireId(_ wireId: UInt8) -> TexturePixelFormat? {
        allCases.first { $0.wireId == wireId }
    }

    /// Exact GPU byte size of one mip level. Dimensions clamp to at
    /// least 1 exactly as Android; the result saturates instead of
    /// trapping/overflowing on absurd dimensions (defect not copied:
    /// Android's Long math can wrap for gigantic inputs).
    func mipLevelBytes(width: Int, height: Int) -> Int64 {
        let w = Int64(max(width, 1))
        let h = Int64(max(height, 1))
        if !isCompressed {
            let (px, o1) = w.multipliedReportingOverflow(by: h)
            let (bytes, o2) = px.multipliedReportingOverflow(by: 4)
            return (o1 || o2) ? Int64.max : bytes
        }
        let blocksX = (w + blockWidth - 1) / blockWidth
        let blocksY = (h + blockHeight - 1) / blockHeight
        let (blocks, o1) = blocksX.multipliedReportingOverflow(by: blocksY)
        let (bytes, o2) = blocks.multipliedReportingOverflow(by: blockBytes)
        return (o1 || o2) ? Int64.max : bytes
    }

    /// Filament InternalFormat name for this format (string seam so
    /// the policy needs no Filament import; renderer maps it).
    var filamentInternalFormatName: String {
        switch self {
        case .rgba8: return "RGBA8"
        case .astc4x4: return "RGBA_ASTC_4x4"
        case .etc2EacRgba8: return "ETC2_EAC_RGBA8"
        case .etc2Rgb8: return "ETC2_RGB8"
        }
    }

    /// Filament CompressedType name, nil for uncompressed RGBA8.
    var filamentCompressedTypeName: String? {
        self == .rgba8 ? nil : filamentInternalFormatName
    }
}

/// Hardware-supported compressed target pair probed once at startup.
struct TextureCompressionProfile: Equatable {
    let opaqueFormat: TexturePixelFormat
    let alphaFormat: TexturePixelFormat

    var isEnabled: Bool { opaqueFormat.isCompressed || alphaFormat.isCompressed }

    func formatFor(hasAlpha: Bool) -> TexturePixelFormat {
        hasAlpha ? alphaFormat : opaqueFormat
    }

    var cacheKeySuffix: String { "\(opaqueFormat.cacheTag)_\(alphaFormat.cacheTag)" }

    static let uncompressed = TextureCompressionProfile(opaqueFormat: .rgba8, alphaFormat: .rgba8)

    /// Exact Android priority: ASTC 4x4 for both when supported;
    /// else ETC2_RGB8 opaque (falling back to ETC2_EAC_RGBA8 when
    /// only that exists) + ETC2_EAC_RGBA8 alpha; RGBA8 otherwise.
    /// Partial ETC2 support therefore yields EAC/EAC or RGB8/RGBA8.
    static func select(supports: (TexturePixelFormat) -> Bool) -> TextureCompressionProfile {
        if supports(.astc4x4) {
            return TextureCompressionProfile(opaqueFormat: .astc4x4, alphaFormat: .astc4x4)
        }
        let hasEtc2Rgba = supports(.etc2EacRgba8)
        let hasEtc2Rgb = supports(.etc2Rgb8)
        let opaque: TexturePixelFormat = hasEtc2Rgb ? .etc2Rgb8 : (hasEtc2Rgba ? .etc2EacRgba8 : .rgba8)
        let alpha: TexturePixelFormat = hasEtc2Rgba ? .etc2EacRgba8 : .rgba8
        return TextureCompressionProfile(opaqueFormat: opaque, alphaFormat: alpha)
    }
}

/// Format-aware GPU byte accounting (Android TextureEviction delta).
enum TextureCompressionBytes {
    /// Exact bytes of a full mip pyramid width x height down to 1x1:
    /// RGBA8 4.0 B/px, ASTC/EAC 1.0 B/px, ETC2_RGB8 0.5 B/px.
    static func gpuBytes(width: Int, height: Int, format: TexturePixelFormat = .rgba8) -> Int64 {
        var sum: Int64 = 0
        var w = max(width, 1)
        var h = max(height, 1)
        while true {
            let (next, overflow) = sum.addingReportingOverflow(format.mipLevelBytes(width: w, height: h))
            if overflow { return Int64.max }
            sum = next
            if w <= 1 && h <= 1 { break }
            w = max(w / 2, 1)
            h = max(h / 2, 1)
        }
        return sum
    }

    /// Number of levels in a full pyramid down to 1x1 (16x16 -> 5).
    static func mipLevelCount(width: Int, height: Int) -> Int {
        var count = 0
        var w = max(width, 1)
        var h = max(height, 1)
        while true {
            count += 1
            if w <= 1 && h <= 1 { break }
            w = max(w / 2, 1)
            h = max(h / 2, 1)
        }
        return count
    }
}

/// Pluggable block compressor: top-down RGBA8 level 0 into a full
/// compressed mip pyramid down to 1x1, nil when unavailable so
/// callers fall back cleanly to uncompressed RGBA8.
protocol TextureBlockCompressor {
    func compressMipChain(rgbaTopDown: [UInt8], width: Int, height: Int,
                          format: TexturePixelFormat) -> [[UInt8]]?
}

enum TextureBlockCompression {
    /// Validated compression seam. Defects not copied: Android
    /// trusted the native result blindly. Here the input must be
    /// exactly width*height*4, the format compressed, dimensions
    /// positive, and the result a complete pyramid whose every
    /// level is exactly mipLevelBytes for its dimensions —
    /// anything else is nil (RGBA8 fallback), never a bad upload.
    static func compressValidated(_ compressor: TextureBlockCompressor,
                                  rgbaTopDown: [UInt8], width: Int, height: Int,
                                  format: TexturePixelFormat) -> [[UInt8]]? {
        guard format.isCompressed, width > 0, height > 0 else { return nil }
        let (px, o1) = Int64(width).multipliedReportingOverflow(by: Int64(height))
        let (expectedInput, o2) = px.multipliedReportingOverflow(by: 4)
        guard !o1, !o2, Int64(rgbaTopDown.count) == expectedInput else { return nil }
        guard let levels = compressor.compressMipChain(
                  rgbaTopDown: rgbaTopDown, width: width, height: height, format: format
              ),
              levels.count == TextureCompressionBytes.mipLevelCount(width: width, height: height)
        else { return nil }
        var w = width
        var h = height
        for level in levels {
            guard Int64(level.count) == format.mipLevelBytes(width: w, height: h) else { return nil }
            w = max(w / 2, 1)
            h = max(h / 2, 1)
        }
        return levels
    }
}

/// Metadata + levels carried by the compressed disk-cache codec.
struct CompressedTextureData: Equatable {
    let width: Int
    let height: Int
    let hasAlpha: Bool
    let levels: [[UInt8]]
    let isFullyTransparent: Bool
    let isPreviewMip: Bool
    let pixelFormat: TexturePixelFormat
}

/// Versioned binary serializer for disk-cached compressed mip chains.
/// Header (20 bytes, little-endian): magic "LPTC", version u16,
/// wireId u8, flags u8 (bit0 hasAlpha, bit1 fullyTransparent,
/// bit2 previewMip), width/height/levelCount i32; then per level
/// [i32 byteLength][raw block bytes]. Byte-identical to Android.
enum CompressedTextureCacheCodec {
    static let formatVersion: UInt16 = 1
    static let cacheVersionTag = "v1"
    static let headerBytes = 20
    static let maxDimension = 16384
    static let maxLevels = 16
    private static let magic: UInt32 = 0x4354_504C // "LPTC" LE
    private static let knownFlags: UInt8 = 0b111

    static func encode(_ data: CompressedTextureData) -> [UInt8]? {
        guard data.pixelFormat.isCompressed, !data.levels.isEmpty,
              data.width > 0, data.height > 0,
              data.width <= maxDimension, data.height <= maxDimension,
              data.levels.count <= maxLevels,
              data.levels.count == TextureCompressionBytes.mipLevelCount(width: data.width, height: data.height)
        else { return nil }
        // Defect not copied: Android encoded levels of any size,
        // producing entries its own decoder then rejected. Every
        // level must match the exact expected size for its mip.
        var w = data.width
        var h = data.height
        for level in data.levels {
            guard Int64(level.count) == data.pixelFormat.mipLevelBytes(width: w, height: h) else { return nil }
            w = max(w / 2, 1)
            h = max(h / 2, 1)
        }
        var flags: UInt8 = 0
        if data.hasAlpha { flags |= 1 }
        if data.isFullyTransparent { flags |= 2 }
        if data.isPreviewMip { flags |= 4 }
        var out: [UInt8] = []
        appendLE32(magic, to: &out)
        appendLE16(formatVersion, to: &out)
        out.append(data.pixelFormat.wireId)
        out.append(flags)
        appendLE32(UInt32(data.width), to: &out)
        appendLE32(UInt32(data.height), to: &out)
        appendLE32(UInt32(data.levels.count), to: &out)
        for level in data.levels {
            appendLE32(UInt32(level.count), to: &out)
            out.append(contentsOf: level)
        }
        return out
    }

    static func decode(_ bytes: [UInt8]) -> CompressedTextureData? {
        guard bytes.count >= headerBytes else { return nil }
        var offset = 0
        func read32() -> UInt32? {
            guard offset + 4 <= bytes.count else { return nil }
            defer { offset += 4 }
            return UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8
                | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
        }
        guard read32() == magic else { return nil }
        let version = UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
        offset += 2
        guard version == formatVersion else { return nil }
        guard let format = TexturePixelFormat.fromWireId(bytes[offset]), format.isCompressed else { return nil }
        offset += 1
        let flags = bytes[offset]
        offset += 1
        // Unknown flag bits mean a newer writer; version guards
        // layout, so reject rather than silently misread.
        guard flags & ~knownFlags == 0 else { return nil }
        guard let widthRaw = read32(), let heightRaw = read32(), let countRaw = read32() else { return nil }
        let width = Int(widthRaw)
        let height = Int(heightRaw)
        let levelCount = Int(countRaw)
        guard width > 0, height > 0, width <= maxDimension, height <= maxDimension,
              levelCount > 0, levelCount <= maxLevels,
              levelCount == TextureCompressionBytes.mipLevelCount(width: width, height: height)
        else { return nil }
        var levels: [[UInt8]] = []
        var w = width
        var h = height
        for _ in 0 ..< levelCount {
            guard let lenRaw = read32() else { return nil }
            let len = Int(lenRaw)
            guard len > 0,
                  Int64(len) == format.mipLevelBytes(width: w, height: h),
                  offset + len <= bytes.count else { return nil }
            levels.append(Array(bytes[offset ..< (offset + len)]))
            offset += len
            w = max(w / 2, 1)
            h = max(h / 2, 1)
        }
        guard offset == bytes.count else { return nil }
        return CompressedTextureData(
            width: width, height: height,
            hasAlpha: flags & 1 != 0, levels: levels,
            isFullyTransparent: flags & 2 != 0,
            isPreviewMip: flags & 4 != 0, pixelFormat: format
        )
    }

    private static func appendLE16(_ value: UInt16, to out: inout [UInt8]) {
        out.append(UInt8(value & 0xFF))
        out.append(UInt8((value >> 8) & 0xFF))
    }

    private static func appendLE32(_ value: UInt32, to out: inout [UInt8]) {
        out.append(UInt8(value & 0xFF))
        out.append(UInt8((value >> 8) & 0xFF))
        out.append(UInt8((value >> 16) & 0xFF))
        out.append(UInt8((value >> 24) & 0xFF))
    }
}

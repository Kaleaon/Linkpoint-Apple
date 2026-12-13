// Mirror cycle 508 — XCTest mirror of Android PR #391
// TextureCompressionTest / GpuTextureCompressionTest semantics.
// Not executed: no Xcode on this VM — Apple proof pending.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class TextureCompressionPolicyTests: XCTestCase {
    private struct FakeCompressor: TextureBlockCompressor {
        var corruptLevel = false
        var dropLastLevel = false
        func compressMipChain(rgbaTopDown: [UInt8], width: Int, height: Int,
                              format: TexturePixelFormat) -> [[UInt8]]? {
            guard format.isCompressed else { return nil }
            var out: [[UInt8]] = []
            var w = max(width, 1)
            var h = max(height, 1)
            var level = 0
            while true {
                let size = Int(format.mipLevelBytes(width: w, height: h))
                out.append((0 ..< size).map { UInt8(($0 + level + Int(format.wireId)) & 0xFF) })
                if w <= 1 && h <= 1 { break }
                w = max(w / 2, 1)
                h = max(h / 2, 1)
                level += 1
            }
            if corruptLevel, !out.isEmpty { out[0] = Array(out[0].dropLast()) }
            if dropLastLevel, !out.isEmpty { out.removeLast() }
            return out
        }
    }

    func testSelectPrioritizesAstcOverEtc2() {
        let profile = TextureCompressionProfile.select { _ in true }
        XCTAssertEqual(profile.opaqueFormat, .astc4x4)
        XCTAssertEqual(profile.alphaFormat, .astc4x4)
        XCTAssertTrue(profile.isEnabled)
        XCTAssertEqual(profile.cacheKeySuffix, "astc4x4_astc4x4")
    }

    func testSelectFallsBackToEtc2Pair() {
        let profile = TextureCompressionProfile.select { $0 == .etc2EacRgba8 || $0 == .etc2Rgb8 }
        XCTAssertEqual(profile.opaqueFormat, .etc2Rgb8)
        XCTAssertEqual(profile.alphaFormat, .etc2EacRgba8)
        XCTAssertEqual(profile.formatFor(hasAlpha: true), .etc2EacRgba8)
        XCTAssertEqual(profile.formatFor(hasAlpha: false), .etc2Rgb8)
    }

    func testSelectPartialEtc2Support() {
        let rgbaOnly = TextureCompressionProfile.select { $0 == .etc2EacRgba8 }
        XCTAssertEqual(rgbaOnly.opaqueFormat, .etc2EacRgba8)
        XCTAssertEqual(rgbaOnly.alphaFormat, .etc2EacRgba8)
        let rgbOnly = TextureCompressionProfile.select { $0 == .etc2Rgb8 }
        XCTAssertEqual(rgbOnly.opaqueFormat, .etc2Rgb8)
        XCTAssertEqual(rgbOnly.alphaFormat, .rgba8)
        XCTAssertTrue(rgbOnly.isEnabled)
    }

    func testSelectNothingSupportedIsUncompressed() {
        let profile = TextureCompressionProfile.select { _ in false }
        XCTAssertEqual(profile, .uncompressed)
        XCTAssertFalse(profile.isEnabled)
    }

    func testFormatTableAndFilamentNames() {
        XCTAssertEqual(TexturePixelFormat.rgba8.wireId, 0)
        XCTAssertEqual(TexturePixelFormat.astc4x4.wireId, 1)
        XCTAssertEqual(TexturePixelFormat.etc2EacRgba8.wireId, 2)
        XCTAssertEqual(TexturePixelFormat.etc2Rgb8.wireId, 3)
        XCTAssertEqual(TexturePixelFormat.fromWireId(2), .etc2EacRgba8)
        XCTAssertNil(TexturePixelFormat.fromWireId(9))
        XCTAssertEqual(TexturePixelFormat.astc4x4.filamentInternalFormatName, "RGBA_ASTC_4x4")
        XCTAssertEqual(TexturePixelFormat.etc2Rgb8.filamentCompressedTypeName, "ETC2_RGB8")
        XCTAssertNil(TexturePixelFormat.rgba8.filamentCompressedTypeName)
    }

    func testMipLevelAndPyramidBytes() {
        XCTAssertEqual(TexturePixelFormat.rgba8.mipLevelBytes(width: 16, height: 16), 1024)
        XCTAssertEqual(TexturePixelFormat.astc4x4.mipLevelBytes(width: 16, height: 16), 256)
        XCTAssertEqual(TexturePixelFormat.etc2Rgb8.mipLevelBytes(width: 16, height: 16), 128)
        // Non-multiple-of-4 dimensions round up to whole blocks.
        XCTAssertEqual(TexturePixelFormat.astc4x4.mipLevelBytes(width: 5, height: 3), 32)
        XCTAssertEqual(TextureCompressionBytes.mipLevelCount(width: 16, height: 16), 5)
        XCTAssertEqual(TextureCompressionBytes.gpuBytes(width: 16, height: 16, format: .astc4x4),
                       256 + 64 + 16 + 16 + 16)
        XCTAssertEqual(TextureCompressionBytes.gpuBytes(width: 4, height: 4, format: .etc2Rgb8),
                       8 + 8 + 8)
    }

    func testCodecRoundTripPreservesMetadataAndBytes() {
        let levels = FakeCompressor().compressMipChain(
            rgbaTopDown: [UInt8](repeating: 0, count: 16 * 16 * 4),
            width: 16, height: 16, format: .astc4x4
        )!
        let original = CompressedTextureData(
            width: 16, height: 16, hasAlpha: true, levels: levels,
            isFullyTransparent: false, isPreviewMip: true, pixelFormat: .astc4x4
        )
        let encoded = CompressedTextureCacheCodec.encode(original)
        XCTAssertNotNil(encoded)
        XCTAssertEqual(Array(encoded![0 ..< 4]), Array("LPTC".utf8))
        XCTAssertEqual(CompressedTextureCacheCodec.decode(encoded!), original)
    }

    func testCodecRejectsCorruption() {
        let levels = FakeCompressor().compressMipChain(
            rgbaTopDown: [UInt8](repeating: 0, count: 8 * 8 * 4),
            width: 8, height: 8, format: .etc2Rgb8
        )!
        let original = CompressedTextureData(
            width: 8, height: 8, hasAlpha: false, levels: levels,
            isFullyTransparent: false, isPreviewMip: false, pixelFormat: .etc2Rgb8
        )
        let encoded = CompressedTextureCacheCodec.encode(original)!
        var wrongVersion = encoded
        wrongVersion[4] = UInt8(CompressedTextureCacheCodec.formatVersion + 1)
        XCTAssertNil(CompressedTextureCacheCodec.decode(wrongVersion))
        var wrongMagic = encoded
        wrongMagic[0] = 0
        XCTAssertNil(CompressedTextureCacheCodec.decode(wrongMagic))
        XCTAssertNil(CompressedTextureCacheCodec.decode(Array(encoded.dropLast())))
        XCTAssertNil(CompressedTextureCacheCodec.decode(encoded + [0]))
        var unknownFlag = encoded
        unknownFlag[7] |= 0x08
        XCTAssertNil(CompressedTextureCacheCodec.decode(unknownFlag))
    }

    func testCodecRefusesUncompressedAndMalformedLevels() {
        let rgba = CompressedTextureData(
            width: 4, height: 4, hasAlpha: false, levels: [[UInt8](repeating: 0, count: 64)],
            isFullyTransparent: false, isPreviewMip: false, pixelFormat: .rgba8
        )
        XCTAssertNil(CompressedTextureCacheCodec.encode(rgba))
        // Level size the decoder would reject must not encode.
        let bad = CompressedTextureData(
            width: 8, height: 8, hasAlpha: false,
            levels: [[UInt8](repeating: 0, count: 7)],
            isFullyTransparent: false, isPreviewMip: false, pixelFormat: .etc2Rgb8
        )
        XCTAssertNil(CompressedTextureCacheCodec.encode(bad))
    }

    func testValidatedCompressionSeam() {
        let input = [UInt8](repeating: 0, count: 16 * 16 * 4)
        let ok = TextureBlockCompression.compressValidated(
            FakeCompressor(), rgbaTopDown: input, width: 16, height: 16, format: .etc2Rgb8
        )
        XCTAssertEqual(ok?.count, 5)
        XCTAssertNil(TextureBlockCompression.compressValidated(
            FakeCompressor(), rgbaTopDown: input, width: 16, height: 16, format: .rgba8
        ))
        XCTAssertNil(TextureBlockCompression.compressValidated(
            FakeCompressor(), rgbaTopDown: Array(input.dropLast()),
            width: 16, height: 16, format: .etc2Rgb8
        ))
        XCTAssertNil(TextureBlockCompression.compressValidated(
            FakeCompressor(corruptLevel: true), rgbaTopDown: input,
            width: 16, height: 16, format: .etc2Rgb8
        ))
        XCTAssertNil(TextureBlockCompression.compressValidated(
            FakeCompressor(dropLastLevel: true), rgbaTopDown: input,
            width: 16, height: 16, format: .etc2Rgb8
        ))
        XCTAssertNil(TextureBlockCompression.compressValidated(
            FakeCompressor(), rgbaTopDown: [], width: 0, height: 16, format: .etc2Rgb8
        ))
    }
}

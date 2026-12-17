// Linkpoint for iOS — JPEG 2000 SIZ pre-validation (mirror cycle 679).
//
// Android PR #1196 (76d88170) hardened its native OpenJPEG decoder by
// validating the main-header SIZ marker (0xFF51) BEFORE opj_read_header(),
// so hostile headers cannot trigger large tile/component allocations inside
// the decoder. iOS decodes through ImageIO instead, but the same hostile
// header reaches CGImageSource unvalidated today. This policy is the iOS
// translation of that contract: the same limits (components, precision,
// subsampling, tile count, source-pixel ceiling, overflow-safe arithmetic),
// checked in pure Swift before any ImageIO call. It is a safety guard, not
// protocol behaviour: a codestream that passes here decodes exactly as
// before, and non-JPEG-2000 data (PNG/JPEG snapshots) is not applicable
// and passes through untouched.

import Foundation

enum J2kSizValidationPolicy {
    enum Result: Equatable {
        /// Valid SIZ within every limit; safe to hand to the decoder.
        case ok
        /// Not a JPEG 2000 codestream or JP2 container; caller decodes
        /// through its normal path (PNG/JPEG etc.).
        case notJpeg2000
        /// Malformed marker structure (truncated, bad segment lengths,
        /// SOT/EOC before SIZ, impossible offsets).
        case invalidInput
        /// Well-formed but outside the supported envelope (too many
        /// components, precision above 16, subsampling, too many tiles).
        case unsupported
        /// Source dimensions exceed the pixel ceiling.
        case imageTooLarge
    }

    /// Android `kMaxComponents` / `kMaxPrecision` / `kMaxTiles` (PR #1196).
    static let maxComponents = 4
    static let maxPrecision = 16
    static let maxTiles: UInt64 = 4096
    /// Source-pixel ceiling: Second Life textures top out at 2048x2048, so
    /// anything larger is hostile or corrupt, never a legitimate texture.
    static let defaultMaxSourcePixels: UInt64 = 2048 * 2048

    /// Validate `data` if it is a raw J2K codestream (SOC 0xFF4F) or a JP2
    /// container (signature box + `jp2c` codestream box).
    static func validate(
        _ data: Data,
        maxSourcePixels: UInt64 = defaultMaxSourcePixels
    ) -> Result {
        let bytes = [UInt8](data)
        if bytes.count >= 2, bytes[0] == 0xFF, bytes[1] == 0x4F {
            return validateCodestream(bytes, maxSourcePixels: maxSourcePixels)
        }
        if isJp2Container(bytes) {
            guard let codestream = jp2Codestream(bytes) else {
                return .invalidInput
            }
            return validateCodestream(codestream, maxSourcePixels: maxSourcePixels)
        }
        return .notJpeg2000
    }

    // MARK: - JP2 container

    /// JP2 signature box: length 12, type "jP  ", contents 0x0D0A870A.
    private static func isJp2Container(_ bytes: [UInt8]) -> Bool {
        let signature: [UInt8] = [
            0x00, 0x00, 0x00, 0x0C, 0x6A, 0x50, 0x20, 0x20,
            0x0D, 0x0A, 0x87, 0x0A,
        ]
        return bytes.count >= signature.count
            && Array(bytes[0 ..< signature.count]) == signature
    }

    /// Walk top-level boxes (bounded) to the contiguous codestream box.
    private static func jp2Codestream(_ bytes: [UInt8]) -> [UInt8]? {
        var pos = 0
        while pos + 8 <= bytes.count {
            let length = UInt64(readBe32(bytes, pos))
            let type = Array(bytes[(pos + 4) ..< (pos + 8)])
            let boxLength: UInt64
            let headerLength: Int
            if length == 1 {
                guard pos + 16 <= bytes.count else { return nil }
                boxLength = readBe64(bytes, pos + 8)
                headerLength = 16
            } else if length == 0 {
                boxLength = UInt64(bytes.count - pos)
                headerLength = 8
            } else {
                boxLength = length
                headerLength = 8
            }
            guard boxLength >= UInt64(headerLength),
                  boxLength <= UInt64(bytes.count - pos) else {
                return nil
            }
            if type == [0x6A, 0x70, 0x32, 0x63] { // "jp2c"
                let start = pos + headerLength
                let end = pos + Int(boxLength)
                guard start < end else { return nil }
                return Array(bytes[start ..< end])
            }
            pos += Int(boxLength)
        }
        return nil
    }

    // MARK: - Codestream SIZ (mirrors Android validate_siz_header)

    private static func validateCodestream(
        _ bytes: [UInt8],
        maxSourcePixels: UInt64
    ) -> Result {
        guard bytes.count >= 4, readBe16(bytes, 0) == 0xFF4F else {
            return .invalidInput
        }
        let pixelLimit = maxSourcePixels > 0 ? maxSourcePixels : 1
        var pos = 2
        while pos + 2 <= bytes.count {
            let marker = readBe16(bytes, pos)
            pos += 2
            if marker == 0xFF90 || marker == 0xFFD9 {
                break // SOT or EOC reached before SIZ.
            }
            if marker == 0xFF01 || (0xFF30 ... 0xFF3F).contains(marker) {
                continue // Standalone markers carry no segment.
            }
            guard pos + 2 <= bytes.count else { return .invalidInput }
            let segmentLength = Int(readBe16(bytes, pos))
            guard segmentLength >= 2, segmentLength <= bytes.count - pos else {
                return .invalidInput
            }
            if marker == 0xFF51 {
                return validateSizSegment(
                    bytes, segmentStart: pos, segmentLength: segmentLength,
                    pixelLimit: pixelLimit
                )
            }
            pos += segmentLength
        }
        return .invalidInput
    }

    private static func validateSizSegment(
        _ bytes: [UInt8],
        segmentStart pos: Int,
        segmentLength: Int,
        pixelLimit: UInt64
    ) -> Result {
        // Layout after the marker: [0..1] Lsiz, [2..3] Rsiz, [4..7] Xsiz,
        // [8..11] Ysiz, [12..15] XOsiz, [16..19] YOsiz, [20..23] XTsiz,
        // [24..27] YTsiz, [28..31] XTOsiz, [32..35] YTOsiz, [36..37] Csiz,
        // [38..] components (3 bytes each: Ssiz, XRsiz, YRsiz).
        guard segmentLength >= 38 else { return .invalidInput }
        let componentCount = Int(readBe16(bytes, pos + 36))
        guard componentCount > 0, componentCount <= maxComponents else {
            return .unsupported
        }
        guard segmentLength >= 38 + componentCount * 3 else {
            return .invalidInput
        }
        for index in 0 ..< componentCount {
            let q = pos + 38 + index * 3
            let precision = Int(bytes[q] & 0x7F) + 1
            let dx = bytes[q + 1]
            let dy = bytes[q + 2]
            guard dx == 1, dy == 1, precision <= maxPrecision else {
                return .unsupported
            }
        }

        let xSiz = UInt64(readBe32(bytes, pos + 4))
        let ySiz = UInt64(readBe32(bytes, pos + 8))
        let xOffset = UInt64(readBe32(bytes, pos + 12))
        let yOffset = UInt64(readBe32(bytes, pos + 16))
        let xTile = UInt64(readBe32(bytes, pos + 20))
        let yTile = UInt64(readBe32(bytes, pos + 24))
        let xTileOffset = UInt64(readBe32(bytes, pos + 28))
        let yTileOffset = UInt64(readBe32(bytes, pos + 32))

        guard xTile > 0, yTile > 0 else { return .invalidInput }
        guard xTileOffset <= xOffset, xOffset < xSiz,
              yTileOffset <= yOffset, yOffset < ySiz else {
            return .invalidInput
        }
        guard xOffset < xTileOffset + xTile,
              yOffset < yTileOffset + yTile else {
            return .invalidInput
        }

        let sourceWidth = xSiz - xOffset
        let sourceHeight = ySiz - yOffset
        guard sourceWidth > 0, sourceHeight > 0 else { return .invalidInput }
        guard sourceWidth <= pixelLimit, sourceHeight <= pixelLimit,
              sourceWidth <= pixelLimit / sourceHeight else {
            return .imageTooLarge
        }

        let tilesX = (xSiz - xTileOffset - 1) / xTile + 1
        let tilesY = (ySiz - yTileOffset - 1) / yTile + 1
        guard tilesX > 0, tilesY > 0,
              tilesX <= maxTiles, tilesY <= maxTiles,
              tilesX <= maxTiles / tilesY else {
            return .unsupported
        }
        return .ok
    }

    // MARK: - Big-endian readers (callers bounds-check first)

    private static func readBe16(_ bytes: [UInt8], _ pos: Int) -> UInt16 {
        (UInt16(bytes[pos]) << 8) | UInt16(bytes[pos + 1])
    }

    private static func readBe32(_ bytes: [UInt8], _ pos: Int) -> UInt32 {
        (UInt32(bytes[pos]) << 24) | (UInt32(bytes[pos + 1]) << 16)
            | (UInt32(bytes[pos + 2]) << 8) | UInt32(bytes[pos + 3])
    }

    private static func readBe64(_ bytes: [UInt8], _ pos: Int) -> UInt64 {
        (UInt64(readBe32(bytes, pos)) << 32) | UInt64(readBe32(bytes, pos + 4))
    }
}

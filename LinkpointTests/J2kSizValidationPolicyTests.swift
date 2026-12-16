// Mirror cycle 679 (iOS): Android PR #1196 J2K SIZ pre-validation tests.
// UNVERIFIED-ON-APPLE (no Xcode here; Appetize/CI verdict owed).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class J2kSizValidationPolicyTests: XCTestCase {
    typealias P = J2kSizValidationPolicy

    /// Build a minimal codestream: SOC + SIZ segment with the given fields.
    private func codestream(
        width: UInt32 = 512, height: UInt32 = 512,
        xOffset: UInt32 = 0, yOffset: UInt32 = 0,
        tileWidth: UInt32 = 512, tileHeight: UInt32 = 512,
        tileXOffset: UInt32 = 0, tileYOffset: UInt32 = 0,
        components: [(precision: UInt8, dx: UInt8, dy: UInt8)] = [
            (8, 1, 1), (8, 1, 1), (8, 1, 1), (8, 1, 1),
        ]
    ) -> Data {
        var bytes: [UInt8] = [0xFF, 0x4F, 0xFF, 0x51]
        let segmentLength = 38 + components.count * 3
        func append16(_ value: Int) {
            bytes.append(UInt8((value >> 8) & 0xFF))
            bytes.append(UInt8(value & 0xFF))
        }
        func append32(_ value: UInt32) {
            bytes.append(UInt8((value >> 24) & 0xFF))
            bytes.append(UInt8((value >> 16) & 0xFF))
            bytes.append(UInt8((value >> 8) & 0xFF))
            bytes.append(UInt8(value & 0xFF))
        }
        append16(segmentLength)
        append16(0) // Rsiz
        append32(width + xOffset)
        append32(height + yOffset)
        append32(xOffset)
        append32(yOffset)
        append32(tileWidth)
        append32(tileHeight)
        append32(tileXOffset)
        append32(tileYOffset)
        append16(components.count)
        for component in components {
            bytes.append(component.precision - 1)
            bytes.append(component.dx)
            bytes.append(component.dy)
        }
        return Data(bytes)
    }

    func testValidCodestreamPasses() {
        XCTAssertEqual(P.validate(codestream()), .ok)
        XCTAssertEqual(
            P.validate(codestream(components: [(8, 1, 1), (8, 1, 1), (8, 1, 1)])),
            .ok
        )
        XCTAssertEqual(P.validate(codestream(width: 2048, height: 2048)), .ok)
    }

    func testNonJpeg2000PassesThrough() {
        XCTAssertEqual(P.validate(Data([0x89, 0x50, 0x4E, 0x47])), .notJpeg2000)
        XCTAssertEqual(P.validate(Data()), .notJpeg2000)
    }

    func testTooManyComponentsUnsupported() {
        let five = Array(repeating: (precision: UInt8(8), dx: UInt8(1), dy: UInt8(1)), count: 5)
        XCTAssertEqual(P.validate(codestream(components: five)), .unsupported)
        XCTAssertEqual(P.validate(codestream(components: [])), .unsupported)
    }

    func testPrecisionAndSubsamplingUnsupported() {
        XCTAssertEqual(
            P.validate(codestream(components: [(17, 1, 1)])),
            .unsupported
        )
        XCTAssertEqual(
            P.validate(codestream(components: [(8, 2, 1)])),
            .unsupported
        )
        XCTAssertEqual(
            P.validate(codestream(components: [(16, 1, 1)])),
            .ok
        )
    }

    func testOversizeSourceRejected() {
        XCTAssertEqual(
            P.validate(codestream(width: 4096, height: 4096)),
            .imageTooLarge
        )
        XCTAssertEqual(
            P.validate(codestream(width: 512, height: 512), maxSourcePixels: 1024),
            .imageTooLarge
        )
    }

    func testTileCountCeiling() {
        // 512x512 image in 1x1 tiles = 262144 tiles, past the 4096 ceiling.
        XCTAssertEqual(
            P.validate(codestream(tileWidth: 1, tileHeight: 1)),
            .unsupported
        )
        // 64x64 tiles over 512x512 = 64 tiles, within the ceiling.
        XCTAssertEqual(
            P.validate(codestream(tileWidth: 64, tileHeight: 64)),
            .ok
        )
    }

    func testMalformedStructureInvalid() {
        XCTAssertEqual(P.validate(Data([0xFF, 0x4F])), .invalidInput)
        // SOT before SIZ.
        XCTAssertEqual(
            P.validate(Data([0xFF, 0x4F, 0xFF, 0x90, 0x00, 0x0A])),
            .invalidInput
        )
        // Truncated SIZ segment.
        var truncated = codestream()
        truncated.removeLast(4)
        XCTAssertEqual(P.validate(truncated), .invalidInput)
        // Zero tile size.
        XCTAssertEqual(
            P.validate(codestream(tileWidth: 0)),
            .invalidInput
        )
        // Offset at/past the image edge.
        XCTAssertEqual(
            P.validate(codestream(width: 0)),
            .invalidInput
        )
    }

    func testJp2ContainerCodestreamValidated() {
        let signature: [UInt8] = [
            0x00, 0x00, 0x00, 0x0C, 0x6A, 0x50, 0x20, 0x20,
            0x0D, 0x0A, 0x87, 0x0A,
        ]
        func jp2(_ codestream: Data) -> Data {
            var bytes = signature
            let boxLength = 8 + codestream.count
            bytes += [
                UInt8((boxLength >> 24) & 0xFF), UInt8((boxLength >> 16) & 0xFF),
                UInt8((boxLength >> 8) & 0xFF), UInt8(boxLength & 0xFF),
                0x6A, 0x70, 0x32, 0x63, // "jp2c"
            ]
            bytes += [UInt8](codestream)
            return Data(bytes)
        }
        XCTAssertEqual(P.validate(jp2(codestream())), .ok)
        XCTAssertEqual(
            P.validate(jp2(codestream(width: 4096, height: 4096))),
            .imageTooLarge
        )
        // Signature with no codestream box is malformed, not a pass.
        XCTAssertEqual(P.validate(Data(signature)), .invalidInput)
    }
}

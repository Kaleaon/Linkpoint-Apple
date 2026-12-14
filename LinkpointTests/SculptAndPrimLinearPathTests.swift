import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 551 — Android PR #545 (merge dbd057fc, head
/// f28d38c6): sculpt seam wrapping / invert winding, and linear
/// prim taper/shear. UNVERIFIED-ON-APPLE until Xcode/Appetize runs
/// these.
final class SculptAndPrimLinearPathTests: XCTestCase {
    /// 4x2 RGB image whose left/right edge columns differ.
    private func openEdgeImage() -> SculptImage {
        var data: [UInt8] = []
        for row in 0 ..< 2 {
            for col in 0 ..< 4 {
                data += [UInt8(col * 60), UInt8(row * 200), 128]
            }
        }
        return SculptImage(width: 4, height: 2, components: 3, data: data)
    }

    func testCylinderDuplicatesSeamColumnWhenEdgesDiffer() {
        let face = Sculpt.build(image: openEdgeImage(), sculptType: 4)
        // 4 sampled columns + 1 duplicated seam column, 2 rows.
        XCTAssertEqual(face.vertexCount, 10)
        XCTAssertEqual(face.indices.count, 4 * 1 * 6)
        // Duplicated seam vertex copies first column position, u=1.
        XCTAssertEqual(face.positions[4 * 3], face.positions[0], accuracy: 1e-6)
        XCTAssertEqual(face.uvs[4 * 2], 1, accuracy: 1e-6)
        XCTAssertEqual(face.uvs[0], 0, accuracy: 1e-6)
    }

    func testCoincidentEdgesGetNoDuplicateSeamColumn() {
        var image = openEdgeImage()
        // Make last column identical to first in both rows.
        for row in 0 ..< 2 {
            let first = (row * 4) * 3
            let last = (row * 4 + 3) * 3
            for k in 0 ..< 3 {
                image.data[last + k] = image.data[first + k]
            }
        }
        let face = Sculpt.build(image: image, sculptType: 4)
        XCTAssertEqual(face.vertexCount, 8)
    }

    func testPlaneDoesNotWrap() {
        let face = Sculpt.build(image: openEdgeImage(), sculptType: 3)
        XCTAssertEqual(face.vertexCount, 8)
        XCTAssertEqual(face.indices.count, 3 * 1 * 6)
    }

    func testTorusWrapsBothAxes() {
        let face = Sculpt.build(image: openEdgeImage(), sculptType: 2)
        // +1 seam column and +1 seam row: 5 x 3.
        XCTAssertEqual(face.vertexCount, 15)
    }

    func testInvertFlipsWindingNotSampling() {
        let normal = Sculpt.build(image: openEdgeImage(), sculptType: 3)
        let inverted = Sculpt.build(image: openEdgeImage(), sculptType: 3 | 0x40)
        XCTAssertEqual(normal.positions, inverted.positions)
        XCTAssertEqual(Array(normal.indices.prefix(3)), [0, 1, 4])
        XCTAssertEqual(Array(inverted.indices.prefix(3)), [0, 4, 1])
    }

    func testMirrorNegatesXAndFlipsWinding() {
        let normal = Sculpt.build(image: openEdgeImage(), sculptType: 3)
        let mirrored = Sculpt.build(image: openEdgeImage(), sculptType: 3 | 0x80)
        XCTAssertEqual(mirrored.positions[0], -normal.positions[0], accuracy: 1e-6)
        XCTAssertEqual(Array(mirrored.indices.prefix(3)), [0, 4, 1])
        // Mirror + invert cancel: winding back to normal.
        let both = Sculpt.build(image: openEdgeImage(), sculptType: 3 | 0x80 | 0x40)
        XCTAssertEqual(Array(both.indices.prefix(3)), [0, 1, 4])
    }

    func testInvalidImageYieldsEmptyFaceInsteadOfCrashing() {
        let truncated = SculptImage(width: 4, height: 4, components: 3, data: [1, 2, 3])
        XCTAssertEqual(Sculpt.build(image: truncated, sculptType: 1).vertexCount, 0)
        let zero = SculptImage(width: 0, height: 0, components: 0, data: [])
        XCTAssertEqual(Sculpt.build(image: zero, sculptType: 1).vertexCount, 0)
    }

    func testLinearShearIsCentredOnPathMidpoint() {
        let bounds = PrimVolume.build(params: PrimParams(shearX: 0.4)).bounds()!
        // Centred shear: x extent symmetric about 0.
        XCTAssertEqual(bounds[0], -bounds[3], accuracy: 1e-3)
        XCTAssertEqual(bounds[3], 0.7, accuracy: 1e-3)
    }

    func testLinearTopSizeComposesThroughTaperCurve() {
        // pathScaleX 0.5 alone: top face half-width 0.5 * 0.5 = 0.25.
        let scaled = PrimVolume.build(params: PrimParams(pathScaleX: 0.5))
        let top = scaled.faces.first { $0.faceIndex == 0 }!
        let topHalf = (0 ..< top.vertexCount).map { abs(top.positions[$0 * 3]) }.max()!
        XCTAssertEqual(topHalf, 0.25, accuracy: 1e-3)
        // Adding taperX 0.5 multiplies again: 0.5 * 0.5 * 0.5.
        let both = PrimVolume.build(params: PrimParams(pathScaleX: 0.5, taperX: 0.5))
        let bothTop = both.faces.first { $0.faceIndex == 0 }!
        let bothHalf = (0 ..< bothTop.vertexCount).map { abs(bothTop.positions[$0 * 3]) }.max()!
        XCTAssertEqual(bothHalf, 0.125, accuracy: 1e-3)
    }
}

// Linkpoint for iOS — unit tests for ViewerAssetTextureFetchSource & ImageIO decoding.

import CoreGraphics
import Foundation
import ImageIO
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ViewerAssetTextureFetchSourceTests: XCTestCase {
    /// Generates a small in-memory PNG image via ImageIO so tests exercise real
    /// `ImageIOTextureDecoder.decode` without relying on bundled fixture files.
    private func makeTestImageData(width: Int = 8, height: Int = 8) -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            pixels[i] = 0x20
            pixels[i + 1] = 0x80
            pixels[i + 2] = 0xE0
            pixels[i + 3] = 0xFF
        }
        let cgImage: CGImage = pixels.withUnsafeMutableBytes { buf in
            let ctx = CGContext(
                data: buf.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )!
            return ctx.makeImage()!
        }
        let mutableData = NSMutableData()
        let dest = CGImageDestinationCreateWithData(mutableData, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cgImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return mutableData as Data
    }

    func testViewerAssetTextureURLAppendsTextureIdQuery() {
        let id = UUID(uuidString: "11223344-5566-7788-99aa-bbccddeeff00")!

        let plain = ViewerAssetTextureURL.build(
            capabilityUrl: "https://sim.example.com/cap/viewer-asset",
            textureId: id
        )
        XCTAssertEqual(
            plain?.absoluteString,
            "https://sim.example.com/cap/viewer-asset?texture_id=11223344-5566-7788-99aa-bbccddeeff00"
        )

        let withExistingQuery = ViewerAssetTextureURL.build(
            capabilityUrl: "https://sim.example.com/cap/viewer-asset?auth=abc",
            textureId: id
        )
        XCTAssertEqual(
            withExistingQuery?.absoluteString,
            "https://sim.example.com/cap/viewer-asset?auth=abc&texture_id=11223344-5566-7788-99aa-bbccddeeff00"
        )

        XCTAssertNil(ViewerAssetTextureURL.build(capabilityUrl: "   ", textureId: id))
    }

    func testNoAssetFetchGateBlocksNetworkRequests() async {
        var loaderCalls = 0
        let source = ViewerAssetTextureFetchSource(
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { false },
            dataLoader: { _ in
                loaderCalls += 1
                return (Data(), 200)
            }
        )

        let id = UUID()
        let result = await source.fetchDecodedImage(id: id)
        if case .failure(let error) = result {
            XCTAssertEqual(error, .assetFetchDisabled)
        } else {
            XCTFail("Expected .assetFetchDisabled when noAssetFetch gate is active")
        }
        XCTAssertEqual(loaderCalls, 0)

        let started = source.observeFullAsync(
            id: id,
            targetMaxDimension: 256,
            highPriority: true,
            onReady: { _ in XCTFail("Should not succeed when gate is active") },
            onFailed: { XCTFail("Should return false synchronously") }
        )
        XCTAssertFalse(started)
    }

    func testFetchDecodedImageCachesAndReleaseClears() async {
        let pngData = makeTestImageData(width: 16, height: 16)
        var requestedUrls: [URL] = []

        let source = ViewerAssetTextureFetchSource(
            maxDimension: 512,
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            dataLoader: { url in
                requestedUrls.append(url)
                return (pngData, 200)
            }
        )

        let id = UUID()
        let first = await source.fetchDecodedImage(id: id)
        switch first {
        case .success(let decoded):
            XCTAssertEqual(decoded.width, 16)
            XCTAssertEqual(decoded.height, 16)
            XCTAssertEqual(decoded.rgba8.count, 16 * 16 * 4)
        case .failure(let error):
            XCTFail("Unexpected failure: \(error)")
        }

        XCTAssertTrue(source.hasAny(id: id))
        XCTAssertNotNil(source.peek(id: id))
        XCTAssertEqual(requestedUrls.count, 1)
        XCTAssertTrue(requestedUrls[0].absoluteString.contains("texture_id=\(id.uuidString.lowercased())"))

        // Second fetch hits memory cache without another network call.
        let second = await source.fetchDecodedImage(id: id)
        if case .failure(let error) = second {
            XCTFail("Expected cache hit, got \(error)")
        }
        XCTAssertEqual(requestedUrls.count, 1)

        // Release clears cached texture.
        source.release(id: id)
        XCTAssertFalse(source.hasAny(id: id))
        XCTAssertNil(source.peek(id: id))
    }

    func testMissingCapabilityAndHttpErrorSurfaceTypedErrors() async {
        let noCapSource = ViewerAssetTextureFetchSource(
            capabilityUrlProvider: { nil },
            isAssetFetchAllowed: { true }
        )
        let noCapResult = await noCapSource.fetchDecodedImage(id: UUID())
        if case .failure(let error) = noCapResult {
            XCTAssertEqual(error, .noCapability)
        } else {
            XCTFail("Expected .noCapability")
        }

        let httpErrorSource = ViewerAssetTextureFetchSource(
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            dataLoader: { _ in (Data(), 404) }
        )
        let httpResult = await httpErrorSource.fetchDecodedImage(id: UUID())
        if case .failure(let error) = httpResult {
            XCTAssertEqual(error, .httpStatus(404))
        } else {
            XCTFail("Expected .httpStatus(404)")
        }
    }

    func testViewerAssetTextureURLAndFetchEnforceEndpointSecurityPolicy() async {
        let id = UUID(uuidString: "11223344-5566-7788-99aa-bbccddeeff00")!
        let disallowedUnderPublicOnly = [
            "http://127.0.0.1:8080/cap/viewer-asset",
            "http://localhost/cap/viewer-asset",
            "http://[::1]/cap/viewer-asset",
            "https://192.168.1.1/cap/viewer-asset",
            "https://10.0.0.1/cap/viewer-asset",
            "http://169.254.169.254/latest/meta-data",
            "file:///etc/passwd",
            "ftp://sim.example.com/cap/viewer-asset",
        ]
        for cap in disallowedUnderPublicOnly {
            XCTAssertNil(
                ViewerAssetTextureURL.build(capabilityUrl: cap, textureId: id, policy: .publicOnly),
                "Expected .publicOnly to reject \(cap)"
            )
            XCTAssertNil(
                ViewerAssetTextureURL.build(capabilityUrl: cap, textureId: id),
                "Expected default policy to reject \(cap)"
            )
        }

        // Under .publicOnly, fetchDecodedImage rejects non-public capability URLs without network I/O.
        var loaderCalls = 0
        let blockedSource = ViewerAssetTextureFetchSource(
            capabilityUrlProvider: { "http://127.0.0.1:8080/cap/secret-token" },
            isAssetFetchAllowed: { true },
            policyProvider: { .publicOnly },
            dataLoader: { _ in
                loaderCalls += 1
                return (Data(), 200)
            }
        )
        let blockedResult = await blockedSource.fetchDecodedImage(id: id)
        if case .failure(let error) = blockedResult {
            XCTAssertEqual(error, .invalidCapabilityUrl("blocked"))
            XCTAssertFalse(error.localizedDescription.contains("secret-token"))
        } else {
            XCTFail("Expected .invalidCapabilityUrl for loopback cap under .publicOnly")
        }
        XCTAssertEqual(loaderCalls, 0)

        // Under .allowLocal, explicit local OpenSimulator grids continue to work.
        let localCap = "http://127.0.0.1:9000/cap/viewer-asset"
        XCTAssertNotNil(ViewerAssetTextureURL.build(capabilityUrl: localCap, textureId: id, policy: .allowLocal))
        let pngData = makeTestImageData(width: 8, height: 8)
        let localSource = ViewerAssetTextureFetchSource(
            capabilityUrlProvider: { localCap },
            isAssetFetchAllowed: { true },
            policyProvider: { .allowLocal },
            dataLoader: { _ in
                loaderCalls += 1
                return (pngData, 200)
            }
        )
        let localResult = await localSource.fetchDecodedImage(id: id)
        if case .failure(let error) = localResult {
            XCTFail("Expected local texture fetch to succeed under .allowLocal, got \(error)")
        }
        XCTAssertEqual(loaderCalls, 1)

        // Foreground session must be ephemeral with EndpointPolicyRedirectDelegate attached.
        let session = ViewerAssetTextureFetchSource.makeForegroundSession(policy: .publicOnly)
        defer { session.invalidateAndCancel() }
        XCTAssertNil(session.configuration.urlCache)
        XCTAssertNil(session.configuration.httpCookieStorage)
        XCTAssertEqual(session.configuration.requestCachePolicy, .reloadIgnoringLocalCacheData)
        let delegate = session.delegate as? EndpointPolicyRedirectDelegate
        XCTAssertNotNil(delegate)
        XCTAssertEqual(delegate?.policy, .publicOnly)
    }
}

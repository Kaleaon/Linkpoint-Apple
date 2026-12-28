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

    func testHighPrioritySharedTextureStreamerPumpsCoalesceToSingleDownloadPerTexture() async {
        let pngData = makeTestImageData(width: 32, height: 32)
        let counter = LockedCounter()
        let source = ViewerAssetTextureFetchSource(
            maxDimension: 512,
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            dataLoader: { _ in
                counter.increment()
                try? await Task.sleep(nanoseconds: 10_000_000)
                return (pngData, 200)
            }
        )

        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 16 * 1024 * 1024,
            maxGeometryPoolBytes: 1024 * 1024
        )
        defer { pool.shutdown() }

        let ids = (0 ..< 10).map { _ in UUID() }
        for (index, id) in ids.enumerated() {
            XCTAssertNil(pool.requestTextureAsync(
                fetcher: source,
                id: id,
                priorityTier: TexturePriorityTier.selfAvatar,
                distanceSq: Float(index + 1),
                targetMaxDimension: 256,
                highPriority: true
            ))
        }

        let dispatched = pool.pumpAsyncStreams(fetcher: source, maxDispatches: 16)
        XCTAssertEqual(dispatched, 10)

        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            let allFull = ids.allSatisfy { id in
                guard let entry = pool.peekTexture(id: id) else { return false }
                return !entry.data.isPreviewMip
            }
            if allFull {
                break
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }

        for id in ids {
            let entry = pool.peekTexture(id: id)
            XCTAssertNotNil(entry, "Expected high-priority texture \(id) to be pooled")
            XCTAssertFalse(entry?.data.isPreviewMip == true)
        }
        // High-priority pump dispatches both observeMipAsync and observeFullAsync;
        // coalescing + raw-byte reuse must result in exactly 10 network fetches, not 20.
        XCTAssertEqual(counter.value, 10)
    }

    func testPrefetchMipPromotedToFullReusesRawBytesWithoutRedownload() async {
        let pngData = makeTestImageData(width: 32, height: 32)
        let counter = LockedCounter()
        let source = ViewerAssetTextureFetchSource(
            maxDimension: 512,
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            dataLoader: { _ in
                counter.increment()
                try? await Task.sleep(nanoseconds: 5_000_000)
                return (pngData, 200)
            }
        )

        let pool = SharedRenderResourcePool(
            maxTexturePoolBytes: 16 * 1024 * 1024,
            maxGeometryPoolBytes: 1024 * 1024
        )
        defer { pool.shutdown() }

        let ids = (0 ..< 10).map { _ in UUID() }
        for (index, id) in ids.enumerated() {
            XCTAssertTrue(pool.prefetchTextureMipAsync(
                fetcher: source,
                id: id,
                targetMaxDimension: 64,
                priorityScore: Float(index + 1)
            ))
        }

        // Pump prefetches in batches respecting maxConcurrentPrefetchActive until all 10 land as preview mips.
        let prefetchDeadline = Date().addingTimeInterval(5)
        while Date() < prefetchDeadline {
            _ = pool.pumpAsyncStreams(
                fetcher: source,
                maxDispatches: 16,
                maxConcurrentPrefetchActive: 10
            )
            if ids.allSatisfy({ pool.peekTexture(id: $0)?.data.isPreviewMip == true }) {
                break
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        for id in ids {
            XCTAssertTrue(pool.peekTexture(id: id)?.data.isPreviewMip == true)
        }
        XCTAssertEqual(counter.value, 10)

        // Promote all 10 prefetched textures to full resolution.
        for (index, id) in ids.enumerated() {
            _ = pool.requestTextureAsync(
                fetcher: source,
                id: id,
                priorityTier: TexturePriorityTier.worldNear,
                distanceSq: Float(index + 1),
                targetMaxDimension: 256,
                highPriority: false
            )
        }

        let promoteDispatched = pool.pumpAsyncStreams(fetcher: source, maxDispatches: 16)
        XCTAssertEqual(promoteDispatched, 10)

        let fullDeadline = Date().addingTimeInterval(5)
        while Date() < fullDeadline {
            let allFull = ids.allSatisfy { id in
                guard let entry = pool.peekTexture(id: id) else { return false }
                return !entry.data.isPreviewMip
            }
            if allFull {
                break
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }

        for id in ids {
            let entry = pool.peekTexture(id: id)
            XCTAssertNotNil(entry)
            XCTAssertFalse(entry?.data.isPreviewMip == true)
        }
        // Raw bytes cached during prefetch must serve all 10 full promotions without re-downloading.
        XCTAssertEqual(counter.value, 10)
    }

    func testConcurrentFetchDecodedImageCoalescesNetworkAndDecode() async {
        let pngData = makeTestImageData(width: 24, height: 24)
        let loaderCalls = LockedCounter()
        let decodeCalls = LockedCounter()

        let source = ViewerAssetTextureFetchSource(
            maxDimension: 1024,
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            dataLoader: { _ in
                loaderCalls.increment()
                try? await Task.sleep(nanoseconds: 25_000_000)
                return (pngData, 200)
            },
            imageDecoder: { data, maxDim in
                decodeCalls.increment()
                return ImageIOTextureDecoder.decode(data: data, maxDimension: maxDim)
            }
        )

        let id = UUID()
        let results = await withTaskGroup(of: Result<DecodedTextureImage, ViewerAssetTextureError>.self) { group in
            for _ in 0 ..< 8 {
                group.addTask {
                    await source.fetchDecodedImage(id: id, maxDimension: 512)
                }
            }
            var collected: [Result<DecodedTextureImage, ViewerAssetTextureError>] = []
            for await result in group {
                collected.append(result)
            }
            return collected
        }

        XCTAssertEqual(results.count, 8)
        for result in results {
            switch result {
            case .success(let decoded):
                XCTAssertEqual(decoded.width, 24)
                XCTAssertEqual(decoded.height, 24)
            case .failure(let error):
                XCTFail("Expected .success for concurrent caller, got \(error)")
            }
        }
        XCTAssertEqual(loaderCalls.value, 1)
        XCTAssertEqual(decodeCalls.value, 1)
    }

    func testFailedFetchDoesNotPoisonSubsequentRetry() async {
        struct TransientNetworkError: LocalizedError {
            var errorDescription: String? { "Transient connection reset" }
        }

        let pngData = makeTestImageData(width: 12, height: 12)
        let attempts = LockedCounter()
        let source = ViewerAssetTextureFetchSource(
            maxDimension: 512,
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            dataLoader: { _ in
                let attempt = attempts.incrementAndGet()
                if attempt == 1 {
                    return (Data(), 500)
                }
                if attempt == 2 {
                    throw TransientNetworkError()
                }
                return (pngData, 200)
            }
        )

        let id = UUID()
        let first = await source.fetchDecodedImage(id: id, maxDimension: 256)
        if case .failure(let error) = first {
            XCTAssertEqual(error, .httpStatus(500))
        } else {
            XCTFail("Expected HTTP 500 failure on first attempt")
        }

        let second = await source.fetchDecodedImage(id: id, maxDimension: 256)
        if case .failure(let error) = second {
            if case .networkFailure = error {
                // Expected transient network error.
            } else {
                XCTFail("Expected .networkFailure on second attempt, got \(error)")
            }
        } else {
            XCTFail("Expected network failure on second attempt")
        }

        let third = await source.fetchDecodedImage(id: id, maxDimension: 256)
        switch third {
        case .success(let decoded):
            XCTAssertEqual(decoded.width, 12)
            XCTAssertEqual(decoded.height, 12)
        case .failure(let error):
            XCTFail("Expected recovery on third attempt, got \(error)")
        }
        XCTAssertEqual(attempts.value, 3)
    }

    func testClearAllAndInvalidateSessionClearCachesAndPreventCrossGridReuse() async {
        let gridAPng = makeTestImageData(width: 8, height: 8)
        let gridBPng = makeTestImageData(width: 16, height: 16)
        let gridCPng = makeTestImageData(width: 24, height: 24)
        let state = LockedValue(0)
        let loaderCalls = LockedCounter()

        let source = ViewerAssetTextureFetchSource(
            maxDimension: 512,
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            dataLoader: { _ in
                loaderCalls.increment()
                switch state.value {
                case 0: return (gridAPng, 200)
                case 1: return (gridBPng, 200)
                default: return (gridCPng, 200)
                }
            }
        )

        let sharedId = UUID()
        let fromGridA = await source.fetchDecodedImage(id: sharedId, maxDimension: 256)
        if case .success(let img) = fromGridA {
            XCTAssertEqual(img.width, 8)
        } else {
            XCTFail("Expected grid A fetch to succeed")
        }
        XCTAssertGreaterThan(source.cachedRawByteCount, 0)
        XCTAssertEqual(source.cachedDecodedImageCount, 1)

        // Switching grids via clearAll() must evict both decoded and raw caches.
        state.value = 1
        source.clearAll()
        XCTAssertEqual(source.cachedRawByteCount, 0)
        XCTAssertEqual(source.cachedDecodedImageCount, 0)
        XCTAssertEqual(source.cachedFullCount, 0)
        XCTAssertEqual(source.cachedMipCount, 0)

        let fromGridB = await source.fetchDecodedImage(id: sharedId, maxDimension: 256)
        if case .success(let img) = fromGridB {
            XCTAssertEqual(img.width, 16)
        } else {
            XCTFail("Expected grid B fetch to succeed after clearAll")
        }

        // Switching grids via invalidateSession() must also clear both decoded and raw caches.
        state.value = 2
        source.invalidateSession(resettingPolicyTo: .publicOnly)
        XCTAssertEqual(source.cachedRawByteCount, 0)
        XCTAssertEqual(source.cachedDecodedImageCount, 0)
        XCTAssertEqual(source.cachedFullCount, 0)
        XCTAssertEqual(source.cachedMipCount, 0)

        let fromGridC = await source.fetchDecodedImage(id: sharedId, maxDimension: 256)
        if case .success(let img) = fromGridC {
            XCTAssertEqual(img.width, 24)
        } else {
            XCTFail("Expected grid C fetch to succeed after invalidateSession")
        }
        XCTAssertEqual(loaderCalls.value, 3)
    }

    func testBoundedLRUCapsAndDecodedImageReuseForPreviewMip() async {
        let pngData = makeTestImageData(width: 16, height: 16)
        let loaderCalls = LockedCounter()
        let decodeCalls = LockedCounter()
        let cap = 4

        let source = ViewerAssetTextureFetchSource(
            maxDimension: 512,
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            dataLoader: { _ in
                loaderCalls.increment()
                return (pngData, 200)
            },
            maxRawCacheBytes: pngData.count * 2,
            maxFullCacheEntries: cap,
            maxMipCacheEntries: cap,
            maxDecodedImageCacheEntries: cap,
            imageDecoder: { data, maxDim in
                decodeCalls.increment()
                return ImageIOTextureDecoder.decode(data: data, maxDimension: maxDim)
            }
        )

        // Fetch 10 distinct textures; caches must stay bounded to configured caps.
        let ids = (0 ..< 10).map { _ in UUID() }
        for id in ids {
            let result = await source.fetchDecodedImage(id: id, maxDimension: 256)
            if case .failure(let error) = result {
                XCTFail("Unexpected failure: \(error)")
            }
            XCTAssertLessThanOrEqual(source.cachedDecodedImageCount, cap)
            XCTAssertLessThanOrEqual(source.cachedFullCount, cap)
            XCTAssertLessThanOrEqual(source.cachedRawByteCount, pngData.count * 2)
        }

        // Most recently fetched ID is still in decodedImageCache; a preview mip
        // request for a smaller dimension must reuse it without downloading or decoding.
        let recentId = ids[9]
        let loaderBeforeMip = loaderCalls.value
        let decodeBeforeMip = decodeCalls.value
        let mipResult = await source.fetchDecodedImage(id: recentId, maxDimension: 64, isPreviewMip: true)
        if case .failure(let error) = mipResult {
            XCTFail("Expected preview mip to reuse cached full decode, got \(error)")
        }
        XCTAssertEqual(loaderCalls.value, loaderBeforeMip)
        XCTAssertEqual(decodeCalls.value, decodeBeforeMip)

        // Single raw payload exceeding maxRawCacheBytes must not be stored in rawByteCache.
        let tinyBudgetSource = ViewerAssetTextureFetchSource(
            maxDimension: 512,
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            dataLoader: { _ in (pngData, 200) },
            maxRawCacheBytes: max(pngData.count - 1, 1)
        )
        let oversizeId = UUID()
        let oversizeResult = await tinyBudgetSource.fetchDecodedImage(id: oversizeId, maxDimension: 128)
        if case .failure(let error) = oversizeResult {
            XCTFail("Expected decode to succeed even when raw payload exceeds raw cache budget, got \(error)")
        }
        XCTAssertEqual(tinyBudgetSource.cachedRawByteCount, 0)
    }

    func testCoalescingAndRawByteReuseBenchmark() async {
        let pngData = makeTestImageData(width: 32, height: 32)
        let concurrentCallers = 8
        let rounds = 3
        let decodedCap = 6

        // Simulated shared-bandwidth network loader: concurrent transfers contend
        // on the same link, mirroring real mobile/Wi-Fi texture fetch latency.
        func simulatedNetworkFetch(activeCounter: LockedCounter) async -> (Data, Int) {
            let active = activeCounter.incrementAndGet()
            defer { activeCounter.decrement() }
            let delayNs = UInt64(active) * 6_000_000
            try? await Task.sleep(nanoseconds: delayNs)
            return (pngData, 200)
        }

        // Baseline (before): uncoalesced independent fetch + decode per caller.
        let baselineLoaderCalls = LockedCounter()
        let baselineDecodeCalls = LockedCounter()
        var baselineDurationsNs: [UInt64] = []
        for _ in 0 ..< rounds {
            let active = LockedCounter()
            let start = DispatchTime.now().uptimeNanoseconds
            await withTaskGroup(of: Void.self) { group in
                for _ in 0 ..< concurrentCallers {
                    group.addTask {
                        baselineLoaderCalls.increment()
                        let (data, _) = await simulatedNetworkFetch(activeCounter: active)
                        baselineDecodeCalls.increment()
                        _ = ImageIOTextureDecoder.decode(data: data, maxDimension: 512)
                    }
                }
            }
            baselineDurationsNs.append(DispatchTime.now().uptimeNanoseconds - start)
        }

        // Coalesced (after): ViewerAssetTextureFetchSource with in-flight coalescing.
        let coalescedLoaderCalls = LockedCounter()
        let coalescedDecodeCalls = LockedCounter()
        var coalescedDurationsNs: [UInt64] = []
        var peakDecodedEntries = 0
        let active = LockedCounter()

        let source = ViewerAssetTextureFetchSource(
            maxDimension: 1024,
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            dataLoader: { _ in
                coalescedLoaderCalls.increment()
                return await simulatedNetworkFetch(activeCounter: active)
            },
            maxDecodedImageCacheEntries: decodedCap,
            imageDecoder: { data, maxDim in
                coalescedDecodeCalls.increment()
                return ImageIOTextureDecoder.decode(data: data, maxDimension: maxDim)
            }
        )

        for _ in 0 ..< rounds {
            let id = UUID()
            let start = DispatchTime.now().uptimeNanoseconds
            await withTaskGroup(of: Void.self) { group in
                for _ in 0 ..< concurrentCallers {
                    group.addTask {
                        let result = await source.fetchDecodedImage(id: id, maxDimension: 512)
                        if case .failure(let error) = result {
                            XCTFail("Unexpected failure in coalesced benchmark: \(error)")
                        }
                    }
                }
            }
            coalescedDurationsNs.append(DispatchTime.now().uptimeNanoseconds - start)
            peakDecodedEntries = max(peakDecodedEntries, source.cachedDecodedImageCount)
        }

        // Also populate past decodedCap to verify peak decoded cache entries stay bounded.
        for _ in 0 ..< (decodedCap + 4) {
            _ = await source.fetchDecodedImage(id: UUID(), maxDimension: 256)
            peakDecodedEntries = max(peakDecodedEntries, source.cachedDecodedImageCount)
        }

        let baselineMedian = baselineDurationsNs.sorted()[baselineDurationsNs.count / 2]
        let coalescedMedian = coalescedDurationsNs.sorted()[coalescedDurationsNs.count / 2]

        XCTAssertEqual(baselineLoaderCalls.value, rounds * concurrentCallers)
        XCTAssertEqual(baselineDecodeCalls.value, rounds * concurrentCallers)
        XCTAssertEqual(coalescedLoaderCalls.value, rounds + decodedCap + 4)
        XCTAssertEqual(coalescedDecodeCalls.value, rounds + decodedCap + 4)
        XCTAssertLessThanOrEqual(peakDecodedEntries, decodedCap)
        XCTAssertLessThan(
            coalescedMedian,
            baselineMedian,
            "Coalesced median (\(coalescedMedian) ns) should be faster than uncoalesced baseline (\(baselineMedian) ns)"
        )
    }

    func testInvalidateIdsEvictsTargetCachesAndPreservesUnrelatedTextures() async {
        let pngData = makeTestImageData(width: 8, height: 8)
        let loaderCalls = LockedCounter()
        let source = ViewerAssetTextureFetchSource(
            maxDimension: 512,
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            dataLoader: { _ in
                loaderCalls.increment()
                return (pngData, 200)
            }
        )

        let targetId = UUID()
        let unrelatedId = UUID()

        _ = await source.fetchDecodedImage(id: targetId, maxDimension: 256, isPreviewMip: false)
        _ = await source.fetchDecodedImage(id: targetId, maxDimension: 64, isPreviewMip: true)
        _ = await source.fetchDecodedImage(id: unrelatedId, maxDimension: 256, isPreviewMip: false)
        _ = await source.fetchDecodedImage(id: unrelatedId, maxDimension: 64, isPreviewMip: true)

        XCTAssertNotNil(source.peek(id: targetId))
        XCTAssertNotNil(source.peek(id: unrelatedId))
        XCTAssertEqual(loaderCalls.value, 2)

        source.invalidate(ids: [targetId])

        XCTAssertNil(source.peek(id: targetId))
        XCTAssertNil(source.peekMip(id: targetId))
        XCTAssertFalse(source.hasAny(id: targetId))

        XCTAssertNotNil(source.peek(id: unrelatedId))
        XCTAssertTrue(source.hasAny(id: unrelatedId))
        XCTAssertEqual(source.cachedFullCount, 1)
        XCTAssertEqual(source.cachedDecodedImageCount, 1)
        XCTAssertEqual(source.cachedRawByteCount, pngData.count)

        // Re-fetching targetId must hit the network again; unrelatedId stays cached.
        _ = await source.fetchDecodedImage(id: unrelatedId, maxDimension: 256, isPreviewMip: false)
        XCTAssertEqual(loaderCalls.value, 2)

        _ = await source.fetchDecodedImage(id: targetId, maxDimension: 256, isPreviewMip: false)
        XCTAssertEqual(loaderCalls.value, 3)
        XCTAssertNotNil(source.peek(id: targetId))
    }

    func testInvalidateIdsCancelsInFlightFetchAndBlocksStaleCacheRepopulation() async {
        let stalePng = makeTestImageData(width: 8, height: 8)
        let freshPng = makeTestImageData(width: 16, height: 16)
        let loaderCalls = LockedCounter()
        let firstFetchStarted = expectation(description: "first fetch started")
        let allowFirstFinish = LockedValue(false)

        let source = ViewerAssetTextureFetchSource(
            maxDimension: 512,
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            dataLoader: { _ in
                let call = loaderCalls.incrementAndGet()
                if call == 1 {
                    firstFetchStarted.fulfill()
                    while !allowFirstFinish.value {
                        try? await Task.sleep(nanoseconds: 5_000_000)
                    }
                    return (stalePng, 200)
                }
                return (freshPng, 200)
            }
        )

        let id = UUID()
        let inFlightTask = Task {
            await source.fetchDecodedImage(id: id, maxDimension: 256, isPreviewMip: false)
        }

        await fulfillment(of: [firstFetchStarted], timeout: 2.0)

        // Invalidate while the first fetch is still in flight.
        source.invalidate(ids: [id])
        allowFirstFinish.value = true
        _ = await inFlightTask.value

        // Stale completion must NOT repopulate any cache.
        XCTAssertNil(source.peek(id: id))
        XCTAssertEqual(source.cachedFullCount, 0)
        XCTAssertEqual(source.cachedDecodedImageCount, 0)
        XCTAssertEqual(source.cachedRawByteCount, 0)

        // Subsequent fetch starts fresh and caches the new 16x16 texture.
        let freshResult = await source.fetchDecodedImage(id: id, maxDimension: 256, isPreviewMip: false)
        if case .success(let decoded) = freshResult {
            XCTAssertEqual(decoded.width, 16)
            XCTAssertEqual(decoded.height, 16)
        } else {
            XCTFail("Expected fresh fetch to succeed after invalidation")
        }
        XCTAssertEqual(loaderCalls.value, 2)
        XCTAssertEqual(source.peek(id: id)?.width, 16)
    }

    func testInvalidateIdsPreservesSyntheticLocalTextureIds() async {
        let pngData = makeTestImageData(width: 8, height: 8)
        let source = ViewerAssetTextureFetchSource(
            maxDimension: 512,
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            dataLoader: { _ in (pngData, 200) }
        )

        let localId = UUID(uuidString: "4c504c54-4c54-4001-8000-000000000001")!
        XCTAssertTrue(LocalTextureRegistry.isLocalTextureId(localId))

        _ = await source.fetchDecodedImage(id: localId, maxDimension: 128, isPreviewMip: false)
        XCTAssertNotNil(source.peek(id: localId))

        source.invalidate(ids: [localId])
        XCTAssertNotNil(source.peek(id: localId))
    }

    func testSharedTextureStreamerEvictTracksSubtractsReadyForGpuBytes() {
        let pool = SharedRenderResourcePool()
        let streamer = SharedTextureStreamer(pool: pool)
        let idA = UUID()
        let idB = UUID()

        streamer.enqueueReadyForGpuBounded(
            id: idA,
            priorityTier: TexturePriorityTier.hero,
            distanceSq: 4,
            targetMaxDimension: 256,
            highPriority: true,
            entryBytes: 4096
        )
        streamer.enqueueReadyForGpuBounded(
            id: idB,
            priorityTier: TexturePriorityTier.hero,
            distanceSq: 9,
            targetMaxDimension: 256,
            highPriority: false,
            entryBytes: 2048
        )
        XCTAssertEqual(streamer.readyForGpuBytes, 6144)

        streamer.evictTracks([idA])
        XCTAssertEqual(streamer.readyForGpuBytes, 2048)

        streamer.evictTracks([idB])
        XCTAssertEqual(streamer.readyForGpuBytes, 0)
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func increment() {
        lock.lock()
        storage += 1
        lock.unlock()
    }

    func incrementAndGet() -> Int {
        lock.lock()
        storage += 1
        let current = storage
        lock.unlock()
        return current
    }

    func decrement() {
        lock.lock()
        storage -= 1
        lock.unlock()
    }
}

private final class LockedValue<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: T

    init(_ initial: T) {
        self.storage = initial
    }

    var value: T {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            storage = newValue
            lock.unlock()
        }
    }
}

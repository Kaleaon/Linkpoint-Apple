import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class CachingHttpTestURLProtocol: URLProtocol {
    struct StubResponse {
        let statusCode: Int
        let headers: [String: String]
        let body: Data
    }

    private static let lock = NSLock()
    private static var handlers: [String: (URLRequest) -> StubResponse] = [:]

    static func register(url: URL, handler: @escaping (URLRequest) -> StubResponse) {
        lock.lock()
        handlers[url.absoluteString] = handler
        lock.unlock()
    }

    static func unregister(url: URL) {
        lock.lock()
        handlers.removeValue(forKey: url.absoluteString)
        lock.unlock()
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.lock.lock()
        let handler = Self.handlers[url.absoluteString]
        Self.lock.unlock()
        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let stub = handler(request)
        let response = HTTPURLResponse(
            url: url,
            statusCode: stub.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: stub.headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !stub.body.isEmpty {
            client?.urlProtocol(self, didLoad: stub.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class CacheUpdatesAndPaymentsTests: XCTestCase {
    // MARK: - Streaming Cache, CachingHttp & Budget Slider (Mirror Cycle 75)

    func testDiskByteCacheLruEvictionAndSha256FileNames() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-cache-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = DiskByteCache(directory: tempDir, maxBytes: 10)
        cache.put(key: "a", data: Data([1, 2, 3, 4]))
        cache.put(key: "b", data: Data([5, 6, 7, 8]))
        XCTAssertEqual(cache.bytesUsed(), 8)
        XCTAssertEqual(cache.entryCount(), 2)

        // Touch "a" so "b" becomes least-recently-used.
        XCTAssertEqual(cache.get(key: "a"), Data([1, 2, 3, 4]))
        cache.put(key: "c", data: Data([9, 10, 11, 12]))

        XCTAssertTrue(cache.contains(key: "a"))
        XCTAssertFalse(cache.contains(key: "b"))
        XCTAssertTrue(cache.contains(key: "c"))
        XCTAssertEqual(cache.bytesUsed(), 8)

        // Keys must never appear in plaintext on disk — only SHA-256 hex + .dat.
        let files = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        XCTAssertEqual(files.count, 2)
        for name in files {
            XCTAssertTrue(name.hasSuffix(".dat"))
            XCTAssertEqual(name.count, 64 + 4)
        }
    }

    func testAssetCacheManagerWeightsSliderAndCachingHttpRules() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-mgr-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let totalWeight = CacheBucket.allCases.reduce(0.0) { $0 + $1.weight }
        XCTAssertEqual(totalWeight, 1.0, accuracy: 1e-9)

        let manager = AssetCacheManager(rootDir: tempDir, totalLimitBytes: 1000)
        XCTAssertEqual(manager.totalLimitBytes(), 1000)
        // Cycle 120 rebalance (trunk 6bb511b5): textures 0.30, streaming 0.20.
        XCTAssertEqual(manager.bucketLimitBytes(.textures), 300)
        XCTAssertEqual(manager.bucketLimitBytes(.streaming), 200)

        // Disabling streaming (0.20) reallocates its weight proportionally across active buckets (0.80).
        manager.setBucketEnabled(.streaming, enabled: false)
        XCTAssertEqual(manager.bucketLimitBytes(.streaming), 0)
        XCTAssertEqual(manager.bucketLimitBytes(.textures), 375)

        // Slider round-trip at boundaries and presets.
        XCTAssertEqual(cacheSliderPosition(forMb: 256), 0.0, accuracy: 1e-9)
        XCTAssertEqual(cacheSliderPosition(forMb: 102_400), 1.0, accuracy: 1e-9)
        XCTAssertEqual(cacheSliderMb(forPosition: 0.0), 256)
        XCTAssertEqual(cacheSliderMb(forPosition: 1.0), 102_400)
        let pos2Gb = cacheSliderPosition(forMb: 2048)
        XCTAssertEqual(cacheSliderMb(forPosition: pos2Gb), 2048)

        // CachingHttp bypasses Authorization headers, no-store, and live grid RPCs.
        let assetUrl = URL(string: "https://asset-cdn.glb.agni.lindenlab.com/asset/1234")!
        XCTAssertTrue(CachingHttp.isCacheableGet(url: assetUrl))
        XCTAssertFalse(CachingHttp.isCacheableGet(url: assetUrl, headers: ["Authorization": "Bearer secret"]))
        XCTAssertFalse(CachingHttp.isCacheableGet(url: assetUrl, headers: ["cache-control": "private, no-store"]))
        XCTAssertFalse(CachingHttp.isCacheableGet(url: URL(string: "https://sim.example/cap/EventQueueGet")!))
        XCTAssertFalse(CachingHttp.isCacheableGet(url: URL(string: "https://sim.example/cap/SpatialVoiceModerationRequest")!))

        // Finite stream rule rejects chunked, infinite, and unknown-length streams.
        XCTAssertTrue(StreamingCacheController.shouldCacheStreamResponse(
            contentLength: 1_048_576, transferEncodingChunked: false, isInfinite: false
        ))
        XCTAssertFalse(StreamingCacheController.shouldCacheStreamResponse(
            contentLength: nil, transferEncodingChunked: false, isInfinite: false
        ))
        XCTAssertFalse(StreamingCacheController.shouldCacheStreamResponse(
            contentLength: 1_048_576, transferEncodingChunked: true, isInfinite: false
        ))
        XCTAssertFalse(StreamingCacheController.shouldCacheStreamResponse(
            contentLength: 1_048_576, transferEncodingChunked: false, isInfinite: true
        ))
    }

    func testAssetCacheManagerReopenPreservesPersistedEntriesAcrossAllBuckets() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-mgr-reopen-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let soundData = Data(repeating: 0x11, count: 120)
        let textureData = Data(repeating: 0x22, count: 240)
        let meshData = Data(repeating: 0x33, count: 180)
        let gltfData = Data(repeating: 0x44, count: 160)
        let downloadData = Data(repeating: 0x55, count: 100)

        let manager = AssetCacheManager(rootDir: tempDir, totalLimitBytes: 10_000)
        manager.sounds.put(key: "sound-1", data: soundData)
        manager.textures.put(key: "tex-1", data: textureData)
        manager.meshesAssets.put(key: "mesh-1", data: meshData)
        manager.gltfAssets.put(key: "gltf-1", data: gltfData)
        manager.downloads.put(key: "dl-1", data: downloadData)

        let reopened = AssetCacheManager(rootDir: tempDir, totalLimitBytes: 10_000)
        XCTAssertEqual(reopened.sounds.entryCount(), 1)
        XCTAssertEqual(reopened.sounds.bytesUsed(), Int64(soundData.count))
        XCTAssertEqual(reopened.sounds.maxBytes(), reopened.bucketLimitBytes(.sounds))
        XCTAssertEqual(reopened.sounds.get(key: "sound-1"), soundData)

        XCTAssertEqual(reopened.textures.entryCount(), 1)
        XCTAssertEqual(reopened.textures.bytesUsed(), Int64(textureData.count))
        XCTAssertEqual(reopened.textures.maxBytes(), reopened.bucketLimitBytes(.textures))
        XCTAssertEqual(reopened.textures.get(key: "tex-1"), textureData)

        XCTAssertEqual(reopened.meshesAssets.entryCount(), 1)
        XCTAssertEqual(reopened.meshesAssets.bytesUsed(), Int64(meshData.count))
        XCTAssertEqual(reopened.meshesAssets.maxBytes(), reopened.bucketLimitBytes(.meshesAssets))
        XCTAssertEqual(reopened.meshesAssets.get(key: "mesh-1"), meshData)

        XCTAssertEqual(reopened.gltfAssets.entryCount(), 1)
        XCTAssertEqual(reopened.gltfAssets.bytesUsed(), Int64(gltfData.count))
        XCTAssertEqual(reopened.gltfAssets.maxBytes(), reopened.bucketLimitBytes(.gltfAssets))
        XCTAssertEqual(reopened.gltfAssets.get(key: "gltf-1"), gltfData)

        XCTAssertEqual(reopened.downloads.entryCount(), 1)
        XCTAssertEqual(reopened.downloads.bytesUsed(), Int64(downloadData.count))
        XCTAssertEqual(reopened.downloads.maxBytes(), reopened.bucketLimitBytes(.downloads))
        XCTAssertEqual(reopened.downloads.get(key: "dl-1"), downloadData)

        let expectedTotal = Int64(
            soundData.count + textureData.count + meshData.count + gltfData.count + downloadData.count
        )
        XCTAssertEqual(reopened.overview().totalBytesUsed, expectedTotal)
    }

    func testAssetCacheManagerReopenWithDisabledBucketAndZeroLimit() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-mgr-disabled-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // With streaming disabled (weight 0.20), textures receives 0.30 / 0.80 = 375 bytes
        // out of 1000 — larger than its default 300-byte share.
        let largeTexture = Data(repeating: 0xAA, count: 350)
        let soundPayload = Data(repeating: 0xBB, count: 60)

        let initial = AssetCacheManager(
            rootDir: tempDir,
            totalLimitBytes: 1000,
            bucketEnabled: [.streaming: false]
        )
        XCTAssertEqual(initial.bucketLimitBytes(.textures), 375)
        initial.textures.put(key: "tex-large", data: largeTexture)
        initial.sounds.put(key: "sound-old", data: soundPayload)
        XCTAssertEqual(initial.textures.entryCount(), 1)
        XCTAssertEqual(initial.sounds.entryCount(), 1)

        // Reopen with both streaming and sounds disabled: sounds is trimmed to 0, while
        // textures receives the reallocated budget (417 bytes) before init trims so the
        // 350-byte texture survives.
        let reopened = AssetCacheManager(
            rootDir: tempDir,
            totalLimitBytes: 1000,
            bucketEnabled: [.streaming: false, .sounds: false]
        )
        XCTAssertFalse(reopened.isBucketEnabled(.streaming))
        XCTAssertFalse(reopened.isBucketEnabled(.sounds))
        XCTAssertFalse(reopened.sounds.enabled)
        XCTAssertEqual(reopened.sounds.maxBytes(), 0)
        XCTAssertEqual(reopened.sounds.entryCount(), 0)
        XCTAssertEqual(reopened.sounds.bytesUsed(), 0)

        XCTAssertEqual(reopened.bucketLimitBytes(.textures), 417)
        XCTAssertEqual(reopened.textures.maxBytes(), 417)
        XCTAssertEqual(reopened.textures.entryCount(), 1)
        XCTAssertEqual(reopened.textures.bytesUsed(), Int64(largeTexture.count))
        XCTAssertEqual(reopened.textures.get(key: "tex-large"), largeTexture)

        // Reopening with global caching disabled (totalLimitBytes == 0) trims persisted files.
        let disabledAll = AssetCacheManager(rootDir: tempDir, totalLimitBytes: 0)
        XCTAssertEqual(disabledAll.textures.maxBytes(), 0)
        XCTAssertEqual(disabledAll.textures.entryCount(), 0)
        XCTAssertEqual(disabledAll.textures.bytesUsed(), 0)
    }

    func testDiskByteCacheTrimToSizeLinearBulkEviction() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-trim-linear-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let payload = Data(repeating: 0x7F, count: 16)

        func measureFullTrim(fileCount: Int, subdir: String) -> TimeInterval {
            let dir = tempDir.appendingPathComponent(subdir)
            let totalBytes = Int64(fileCount * payload.count)
            let cache = DiskByteCache(directory: dir, maxBytes: totalBytes)
            for idx in 0 ..< fileCount {
                cache.putImmediate(key: "k-\(idx)", data: payload, timestampMs: Int64(1_000_000 + idx))
            }
            XCTAssertEqual(cache.entryCount(), fileCount)
            XCTAssertEqual(cache.bytesUsed(), totalBytes)

            let start = Date()
            let result = cache.trimToSize(0)
            let elapsed = Date().timeIntervalSince(start)

            XCTAssertEqual(result.filesRemoved, fileCount)
            XCTAssertEqual(result.bytesFreed, totalBytes)
            XCTAssertEqual(cache.entryCount(), 0)
            XCTAssertEqual(cache.bytesUsed(), 0)
            return elapsed
        }

        // Verify partial bulk eviction preserves the newest entries in LRU order.
        let partialDir = tempDir.appendingPathComponent("partial")
        let partialCount = 400
        let keepCount = 100
        let partialCache = DiskByteCache(
            directory: partialDir,
            maxBytes: Int64(partialCount * payload.count)
        )
        for idx in 0 ..< partialCount {
            partialCache.putImmediate(key: "p-\(idx)", data: payload, timestampMs: Int64(2_000_000 + idx))
        }
        let partialResult = partialCache.trimToSize(Int64(keepCount * payload.count))
        XCTAssertEqual(partialResult.filesRemoved, partialCount - keepCount)
        XCTAssertEqual(partialResult.bytesFreed, Int64((partialCount - keepCount) * payload.count))
        XCTAssertEqual(partialCache.entryCount(), keepCount)
        XCTAssertEqual(partialCache.bytesUsed(), Int64(keepCount * payload.count))
        XCTAssertFalse(partialCache.contains(key: "p-0"))
        XCTAssertFalse(partialCache.contains(key: "p-\(partialCount - keepCount - 1)"))
        XCTAssertTrue(partialCache.contains(key: "p-\(partialCount - keepCount)"))
        XCTAssertTrue(partialCache.contains(key: "p-\(partialCount - 1)"))

        // Compare bulk trim duration for 200 vs 600 files (3x scale) to guard against
        // quadratic regression while staying resilient to CI filesystem jitter.
        let smallElapsed = measureFullTrim(fileCount: 200, subdir: "small")
        let largeElapsed = measureFullTrim(fileCount: 600, subdir: "large")
        XCTAssertLessThan(largeElapsed, max(smallElapsed * 10.0, 5.0))
    }

    func testCacheDirectoryRejectsDotOnlyAccountKeysAndEnforcesContainment() throws {
        XCTAssertEqual(CacheDirectory.accountKey(gridKey: "", name: ".."), "anonymous")
        XCTAssertEqual(CacheDirectory.accountKey(gridKey: "!!!", name: ".."), "anonymous")
        XCTAssertEqual(CacheDirectory.accountKey(gridKey: "", name: "."), "anonymous")
        XCTAssertEqual(CacheDirectory.accountKey(gridKey: "", name: "..."), "anonymous")
        XCTAssertEqual(CacheDirectory.accountKey(gridKey: "", name: ""), "anonymous")

        // Valid account keys with dots retain their existing directory names.
        XCTAssertEqual(
            CacheDirectory.accountKey(gridKey: "grid.osgrid.org", name: "first.last"),
            "grid.osgrid.org_first.last"
        )
        XCTAssertEqual(
            CacheDirectory.accountKey(gridKey: "agni", name: "First Last"),
            "agni_first_last"
        )

        let caches = try XCTUnwrap(
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        )
        let basePrefix = caches
            .appendingPathComponent("LinkpointCache", isDirectory: true)
            .standardizedFileURL.path + "/"

        for hostile in ["..", ".", "...", "", "../escape", "a/b"] {
            let root = CacheDirectory.rootURL(accountKey: hostile)
            XCTAssertTrue(
                root.standardizedFileURL.path.hasPrefix(basePrefix),
                "Expected \(root.standardizedFileURL.path) to stay strictly inside \(basePrefix)"
            )
            XCTAssertNotEqual(root.lastPathComponent, "..")
            XCTAssertNotEqual(root.lastPathComponent, ".")
        }
        XCTAssertEqual(CacheDirectory.rootURL(accountKey: "..").lastPathComponent, "anonymous")
        XCTAssertEqual(CacheDirectory.rootURL(accountKey: ".").lastPathComponent, "anonymous")
    }

    // MARK: - App Store Update Check (Mirror Cycle 76)

    func testAppUpdateLookupParsingAndVersionComparison() {
        XCTAssertEqual(compareVersions("2.0", "2.0.0"), .orderedSame)
        XCTAssertEqual(compareVersions("2.0.0", "2.0.1"), .orderedAscending)
        XCTAssertEqual(compareVersions("2.0.10", "2.0.2"), .orderedDescending)
        XCTAssertNil(compareVersions("2.0.beta", "2.0.0"))

        XCTAssertTrue(isUpdateAvailable(appStoreVersion: "2.0.1", installedVersion: "2.0.0", skippedVersion: nil))
        XCTAssertFalse(isUpdateAvailable(appStoreVersion: "2.0.1", installedVersion: "2.0.0", skippedVersion: "2.0.1"))
        XCTAssertTrue(isUpdateAvailable(appStoreVersion: "2.0.2", installedVersion: "2.0.0", skippedVersion: "2.0.1"))
        XCTAssertFalse(isUpdateAvailable(appStoreVersion: "2.0.0", installedVersion: "2.0.0", skippedVersion: nil))

        XCTAssertEqual(parseLookupJson(#"{"resultCount":0,"results":[]}"#), .notListed)
        XCTAssertEqual(parseLookupJson("not-json"), .invalid)

        let listed = parseLookupJson("""
        {
          "resultCount": 1,
          "results": [
            {
              "version": "2.1.0",
              "trackName": "Linkpoint Viewer",
              "trackViewUrl": "https://apps.apple.com/us/app/linkpoint/id123456789"
            }
          ]
        }
        """)
        XCTAssertEqual(
            listed,
            .release(AppStoreRelease(
                version: "2.1.0",
                name: "Linkpoint Viewer",
                appStoreURL: URL(string: "https://apps.apple.com/us/app/linkpoint/id123456789")!
            ))
        )
    }

    // MARK: - Confirmed L$ Payment Validation & PayPriceReply Rules (Mirror Cycle 77)

    func testLindenPaymentValidationOrderPayPriceButtonsAndTwoStepGate() {
        let selfId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let otherId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let objId = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!

        // Self-transfer check comes first even when balance is nil.
        XCTAssertEqual(
            PaymentValidator.validate(
                amount: 10,
                rawInputEmpty: false,
                currentBalance: nil,
                isResident: true,
                targetId: selfId,
                selfId: selfId
            ),
            .selfTransferNotAllowed
        )

        // PayPriceReply button resolution: PAY_HIDE (-1) omitted, PAY_DEFAULT (-2) -> [1, 5, 10, 20][slot].
        let vendorPrice = ObjectPayPrice(
            objectId: objId,
            defaultPayPrice: ObjectPayPrice.payHide,
            rawButtons: [ObjectPayPrice.payDefault, 25, ObjectPayPrice.payHide, ObjectPayPrice.payDefault]
        )
        XCTAssertFalse(vendorPrice.allowCustomAmount)
        XCTAssertEqual(vendorPrice.visiblePresetButtons, [1, 25, 20])
        XCTAssertTrue(vendorPrice.isPayable)

        // Custom input when PAY_HIDE is rejected before balance check.
        XCTAssertEqual(
            PaymentValidator.validate(
                amount: 15,
                rawInputEmpty: false,
                currentBalance: 500,
                isResident: false,
                targetId: objId,
                selfId: selfId,
                payPrice: vendorPrice,
                usingCustomInput: true
            ),
            .customAmountHidden
        )

        // Insufficient balance vs valid draft + mandatory two-step entry -> confirm gate.
        XCTAssertEqual(
            PaymentValidator.validate(
                amount: 600,
                rawInputEmpty: false,
                currentBalance: 500,
                isResident: true,
                targetId: otherId,
                selfId: selfId
            ),
            .insufficientBalance(available: 500, requested: 600)
        )

        let valid = PaymentValidator.validate(
            amount: 25,
            rawInputEmpty: false,
            currentBalance: 500,
            isResident: false,
            targetId: objId,
            selfId: selfId,
            payPrice: vendorPrice,
            usingCustomInput: false
        )
        XCTAssertEqual(valid, .valid(amount: 25))
        XCTAssertTrue(LindenPaymentModalDefaults.canAdvanceToConfirmation(step: .entry, validation: valid))
        XCTAssertFalse(LindenPaymentModalDefaults.canTransmitMoneyTransfer(step: .entry, validation: valid))
        XCTAssertTrue(LindenPaymentModalDefaults.canTransmitMoneyTransfer(step: .confirm, validation: valid))

        // UTF-8 multi-byte scalar boundary truncation (never splits a 4-byte emoji).
        let emojiNote = String(repeating: "🎁", count: 70) // 280 UTF-8 bytes > 254
        let truncated = PaymentValidator.sanitizeDescription(emojiNote)
        XCTAssertLessThanOrEqual(truncated.utf8.count, PaymentValidator.maxDescriptionBytes)
        XCTAssertEqual(truncated.utf8.count % 4, 0)
    }

    func testBalancePillLabelAndBuyLindenUrl() {
        XCTAssertEqual(LindenPaymentModalDefaults.balancePillLabel(for: nil), "L$ —")
        XCTAssertEqual(LindenPaymentModalDefaults.balancePillLabel(for: 0), "L$ 0")
        XCTAssertEqual(LindenPaymentModalDefaults.balancePillLabel(for: 250), "L$ 250")
        XCTAssertEqual(LindenPaymentModalDefaults.balancePillLabel(for: 100_000), "L$ 100000")

        XCTAssertEqual(LindenPaymentModalDefaults.buyLindenUrl.scheme, "https")
        XCTAssertEqual(LindenPaymentModalDefaults.buyLindenUrl.host, "secondlife.com")
        XCTAssertEqual(
            LindenPaymentModalDefaults.buyLindenUrl.absoluteString,
            "https://secondlife.com/my/lindex/buy.php"
        )
    }

    // MARK: - Group-Owned Object Owner Resolution (Mirror Cycle 86, PR #18)

    func testGroupOwnedObjectOwnerResolverAndZeroUuidFallback() {
        let nilId = GroupOwnedObjectOwnerResolver.nilUUID
        let objId = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        let otherObjId = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
        let groupId = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!

        // Zero-UUID knownOwnerId falls back to objectOwnerId.
        let target = PaymentTarget.objectTarget(
            id: objId, name: "Donation Jar", localId: 42, knownOwnerId: nilId, objectOwnerId: groupId
        )
        XCTAssertEqual(target.ownerId, groupId)

        // Group-owned object shows "Group-owned" before name arrives, then "<Group Name> (Group)".
        XCTAssertEqual(
            GroupOwnedObjectOwnerResolver.knownObjectOwnerName(
                objectId: objId,
                ownerId: groupId,
                groupOwnedObjectIds: [objId],
                groupNames: [:],
                membershipNames: [groupId: "—"],
                knownAgentNames: [:]
            ),
            "Group-owned"
        )
        XCTAssertEqual(
            GroupOwnedObjectOwnerResolver.knownObjectOwnerName(
                objectId: objId,
                ownerId: groupId,
                groupOwnedObjectIds: [objId],
                groupNames: [:],
                membershipNames: [groupId: "Creators Guild"],
                knownAgentNames: [:]
            ),
            "Creators Guild (Group)"
        )

        // PR #18 regression: group-ownership is checked on objectId, NEVER on ownerId!
        XCTAssertNil(
            GroupOwnedObjectOwnerResolver.knownObjectOwnerName(
                objectId: otherObjId,
                ownerId: objId,
                groupOwnedObjectIds: [objId],
                groupNames: [objId: "Wrong Group"],
                membershipNames: [:],
                knownAgentNames: [:]
            )
        )

        // Fresh demand selection skips nilUUID, known groups, already requested, and duplicates.
        let fresh = GroupOwnedObjectOwnerResolver.freshGroupNameRequests(
            wanted: [nilId, groupId, otherObjId, groupId],
            knownGroupIds: [otherObjId],
            alreadyRequested: []
        )
        XCTAssertEqual(fresh, [groupId])
    }

    func testLindenTransferGridPolicyAgniAditiGatedAndOpenSimAllowed() {
        // Fail-closed for unknown/empty grid keys and live SL grids (Agni/Aditi).
        XCTAssertTrue(LindenTransferGridPolicy.isMaintainerRestrictedGrid(nil))
        XCTAssertTrue(LindenTransferGridPolicy.isMaintainerRestrictedGrid(""))
        XCTAssertTrue(LindenTransferGridPolicy.isMaintainerRestrictedGrid("agni"))
        XCTAssertTrue(LindenTransferGridPolicy.isMaintainerRestrictedGrid(" Aditi "))
        XCTAssertTrue(LindenTransferGridPolicy.isMaintainerRestrictedGrid("secondlife"))
        XCTAssertFalse(LindenTransferGridPolicy.allowsLiveTransfer(gridKey: "agni", maintainerFlagEnabled: false))
        XCTAssertFalse(LindenTransferGridPolicy.allowsLiveTransfer(gridKey: "aditi", maintainerFlagEnabled: false))
        XCTAssertFalse(LindenTransferGridPolicy.allowsLiveTransfer(gridKey: nil, maintainerFlagEnabled: false))

        // Maintainer flag unlocks Agni and Aditi explicitly.
        XCTAssertTrue(LindenTransferGridPolicy.allowsLiveTransfer(gridKey: "agni", maintainerFlagEnabled: true))
        XCTAssertTrue(LindenTransferGridPolicy.allowsLiveTransfer(gridKey: "aditi", maintainerFlagEnabled: true))

        // OpenSim and local/test grids are allowed by default even with maintainer flag off.
        XCTAssertFalse(LindenTransferGridPolicy.isMaintainerRestrictedGrid("osgrid"))
        XCTAssertFalse(LindenTransferGridPolicy.isMaintainerRestrictedGrid("kitely"))
        XCTAssertFalse(LindenTransferGridPolicy.isMaintainerRestrictedGrid("local-region"))
        XCTAssertFalse(LindenTransferGridPolicy.isMaintainerRestrictedGrid("opensim-local"))
        XCTAssertTrue(LindenTransferGridPolicy.allowsLiveTransfer(gridKey: "osgrid", maintainerFlagEnabled: false))
        XCTAssertTrue(LindenTransferGridPolicy.allowsLiveTransfer(gridKey: "kitely", maintainerFlagEnabled: false))
        XCTAssertTrue(LindenTransferGridPolicy.allowsLiveTransfer(gridKey: "local-region", maintainerFlagEnabled: false))
    }

    @MainActor
    func testCommerceInventoryStoreCanSendLiveLindenTransfer() {
        let selfId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let store = CommerceInventoryStore()
        store.maintainerLiveTransfersEnabled = false

        // Fail-closed when unbound (nil activeGridKey).
        XCTAssertFalse(store.canSendLiveLindenTransfer)

        // Restricted Second Life grids stay blocked without maintainer override.
        for restrictedGrid in ["agni", "aditi", "secondlife"] {
            store.bindSession(gridKey: restrictedGrid, name: "Tester Resident", agentId: selfId)
            XCTAssertFalse(
                store.canSendLiveLindenTransfer,
                "Expected \(restrictedGrid) to disallow live L$ transfers when maintainer override is disabled"
            )
        }

        // Maintainer override unlocks restricted grids.
        store.maintainerLiveTransfersEnabled = true
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: selfId)
        XCTAssertTrue(store.canSendLiveLindenTransfer)
        store.bindSession(gridKey: "aditi", name: "Tester Resident", agentId: selfId)
        XCTAssertTrue(store.canSendLiveLindenTransfer)

        // OpenSim and local test grids remain allowed even with maintainer override disabled.
        store.maintainerLiveTransfersEnabled = false
        for openSimGrid in ["osgrid", "kitely", "local-region"] {
            store.bindSession(gridKey: openSimGrid, name: "Tester Resident", agentId: selfId)
            XCTAssertTrue(
                store.canSendLiveLindenTransfer,
                "Expected \(openSimGrid) to allow live L$ transfers"
            )
        }
    }

    @MainActor
    func testCommerceInventoryStoreSubmitConfirmedPaymentGridGatingAndNotices() {
        let selfId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let residentId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let objectId = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!

        let store = CommerceInventoryStore()
        store.maintainerLiveTransfersEnabled = false
        var sentResidentPayments: [(UUID, Int, String)] = []
        var sentObjectPayments: [(UUID, Int, String)] = []
        var balanceRefreshes = 0
        store.onPayResident = { sentResidentPayments.append(($0, $1, $2)) }
        store.onPayObject = { sentObjectPayments.append(($0, $1, $2)) }
        store.onRequestBalanceRefresh = { balanceRefreshes += 1 }

        // Agni with maintainer flag off blocks transmission cleanly.
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: selfId)
        store.applyLindenBalance(500)
        let agniResult = store.submitConfirmedPayment(
            target: .resident(id: residentId, name: "Alice Resident"),
            amount: 50,
            isResident: true,
            ownerName: nil,
            description: "Thanks!",
            usingCustomInput: true,
            payPrice: nil
        )
        if case .transferGated = agniResult {
            // Expected
        } else {
            XCTFail("Expected .transferGated on Agni with maintainer flag disabled")
        }
        XCTAssertTrue(sentResidentPayments.isEmpty)
        XCTAssertEqual(balanceRefreshes, 0)
        XCTAssertTrue(store.paymentNotices.isEmpty)

        // OpenSim allows confirmed payment, sends packet, refreshes balance, and appends notice.
        store.bindSession(gridKey: "osgrid", name: "Tester Resident", agentId: selfId)
        store.applyLindenBalance(500)
        let osgridResult = store.submitConfirmedPayment(
            target: .resident(id: residentId, name: "Alice Resident"),
            amount: 75,
            isResident: true,
            ownerName: nil,
            description: "Tip",
            usingCustomInput: true,
            payPrice: nil
        )
        if case .sent(let notice) = osgridResult {
            XCTAssertEqual(notice.amount, 75)
            XCTAssertEqual(notice.targetId, residentId)
            XCTAssertEqual(notice.balanceAfter, 425)
            XCTAssertEqual(notice.paymentTarget, .resident(id: residentId, name: "Alice Resident"))
        } else {
            XCTFail("Expected .sent on osgrid")
        }
        XCTAssertEqual(sentResidentPayments.count, 1)
        XCTAssertEqual(sentResidentPayments[0].0, residentId)
        XCTAssertEqual(sentResidentPayments[0].1, 75)
        XCTAssertEqual(balanceRefreshes, 1)
        XCTAssertEqual(store.paymentNotices.count, 1)

        // Object payment on OpenSim routes to onPayObject with object name.
        let payPrice = ObjectPayPrice(objectId: objectId, defaultPayPrice: 10, rawButtons: [10, 25, -1, -1])
        let objResult = store.submitConfirmedPayment(
            target: .inWorldObject(id: objectId, name: "Tip Jar", localId: 42, ownerId: residentId),
            amount: 25,
            isResident: false,
            ownerName: "Alice Resident",
            description: "",
            usingCustomInput: false,
            payPrice: payPrice
        )
        if case .sent(let notice) = objResult {
            XCTAssertEqual(notice.amount, 25)
            XCTAssertFalse(notice.isResident)
            XCTAssertEqual(notice.ownerName, "Alice Resident")
        } else {
            XCTFail("Expected .sent for object payment on osgrid")
        }
        XCTAssertEqual(sentObjectPayments.count, 1)
        XCTAssertEqual(sentObjectPayments[0].0, objectId)
        XCTAssertEqual(sentObjectPayments[0].1, 25)
        XCTAssertEqual(sentObjectPayments[0].2, "Tip Jar")
        XCTAssertEqual(balanceRefreshes, 2)
    }

    @MainActor
    func testCommerceInventoryStorePayPriceOwnerResolutionAndTransactionHistoryNotices() async {
        let selfId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let ownerId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let objId = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        let groupObjId = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
        let groupId = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!

        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "osgrid", name: "Tester Resident", agentId: selfId)

        // Without core pay-price callback, returns .pendingCoreVerb while warming object properties.
        store.onRequestObjectProperties = { id in
            guard id == objId else { return nil }
            return ObjectSaleMetadata(
                objectId: objId,
                name: "Coffee Vendor",
                description: "Fresh brew",
                ownerId: ownerId,
                groupId: GroupOwnedObjectOwnerResolver.nilUUID,
                saleType: 2,
                salePrice: 15
            )
        }
        let pendingOutcome = await store.requestObjectPayPrice(objectId: objId, ownerId: nil)
        XCTAssertEqual(pendingOutcome, .pendingCoreVerb)

        // Owner resolution resolves resident owner from knownAgentNames and group owner from memberships.
        store.applyKnownAgentNames([ownerId: "Barista Resident"])
        let residentOwnedTarget = PaymentTarget.inWorldObject(id: objId, name: "Coffee Vendor", localId: 10, ownerId: nil)
        XCTAssertEqual(store.paymentOwnerName(for: residentOwnedTarget), "Barista Resident")

        store.applyGroupMemberships([GroupMembership(id: groupId, name: "Builders Guild", acceptNotices: true)])
        store.applyObjectSaleMetadata(
            ObjectSaleMetadata(
                objectId: groupObjId,
                name: "Guild Donation Box",
                description: "",
                ownerId: GroupOwnedObjectOwnerResolver.nilUUID,
                groupId: groupId,
                saleType: 0,
                salePrice: 0
            )
        )
        let groupOwnedTarget = PaymentTarget.inWorldObject(id: groupObjId, name: "Guild Donation Box", localId: 11, ownerId: nil)
        XCTAssertEqual(store.paymentOwnerName(for: groupOwnedTarget), "Builders Guild (Group)")

        // Wired pay-price callback returns .loaded and .loadFailed cleanly.
        let expectedPayPrice = ObjectPayPrice(objectId: objId, defaultPayPrice: 15, rawButtons: [5, 15, 25, -1])
        store.onRequestObjectPayPrice = { _ in .loaded(expectedPayPrice) }
        let loadedOutcome = await store.requestObjectPayPrice(objectId: objId, ownerId: ownerId)
        XCTAssertEqual(loadedOutcome, .loaded(expectedPayPrice))

        store.onRequestObjectPayPrice = { _ in .loadFailed(reason: "timeout") }
        let failedOutcome = await store.requestObjectPayPrice(objectId: objId, ownerId: ownerId)
        XCTAssertEqual(failedOutcome, .loadFailed(reason: "timeout"))

        // TransactionHistory records map to tappable PaymentNotices in BalanceAndPaymentsView.
        store.applyTransactionHistoryRecords([
            PaymentTransactionRecord(
                id: 2,
                incoming: true,
                success: true,
                amount: 100,
                transactionType: PaymentValidator.transGift,
                counterpartId: ownerId,
                counterpartIsGroup: false,
                itemDescription: "Refund",
                balanceAfter: 600,
                timestampMs: 1_700_000_200_000
            ),
            PaymentTransactionRecord(
                id: 1,
                incoming: false,
                success: false,
                amount: 999,
                transactionType: PaymentValidator.transPayObject,
                counterpartId: objId,
                counterpartIsGroup: false,
                itemDescription: "Insufficient funds",
                balanceAfter: 500,
                timestampMs: 1_700_000_100_000
            ),
        ])
        XCTAssertEqual(store.paymentNotices.count, 2)
        XCTAssertEqual(store.paymentNotices[0].direction, .incoming)
        XCTAssertEqual(store.paymentNotices[0].status, .received)
        XCTAssertEqual(store.paymentNotices[0].targetName, "Barista Resident")
        XCTAssertEqual(store.paymentNotices[0].paymentTarget, .resident(id: ownerId, name: "Barista Resident"))
        XCTAssertEqual(store.paymentNotices[1].direction, .outgoing)
        XCTAssertEqual(store.paymentNotices[1].status, .failed)
        XCTAssertEqual(store.paymentNotices[1].targetName, "Coffee Vendor")
        XCTAssertFalse(store.paymentNotices[1].isResident)
    }

    // MARK: - Split Cache Lock, O(1) LRU & Async Overview

    func testAssetCacheManagerOverviewQueriesFreeSpaceOnce() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-overview-statfs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let countLock = NSLock()
        var freeSpaceCalls = 0
        let manager = AssetCacheManager(
            rootDir: tempDir,
            totalLimitBytes: 1024 * 1024,
            freeSpaceProvider: { _ in
                countLock.withLock { freeSpaceCalls += 1 }
                return 256 * AssetCacheManager.bytesPerMib
            }
        )

        let overview = manager.overview()
        XCTAssertEqual(countLock.withLock { freeSpaceCalls }, 1)
        XCTAssertEqual(overview.freeDiskBytes, 256 * AssetCacheManager.bytesPerMib)
        // Default minFreeDiskMB is 512 MiB, so 256 MiB free triggers diskPressureActive.
        XCTAssertTrue(overview.diskPressureActive)

        _ = manager.overview()
        XCTAssertEqual(countLock.withLock { freeSpaceCalls }, 2)
    }

    func testDiskByteCacheMtimeCooldownAndDirectorySwitch() throws {
        let rootDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-mtime-test-\(UUID().uuidString)")
        let dirA = rootDir.appendingPathComponent("a")
        let dirB = rootDir.appendingPathComponent("b")
        defer { try? FileManager.default.removeItem(at: rootDir) }

        let cache = DiskByteCache(directory: dirA, maxBytes: 1024)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        // Recent entry (10s old) should NOT rewrite on-disk mtime on hit (60s cooldown).
        let recentTsMs = nowMs - 10_000
        cache.put(key: "recent", data: Data([1, 2, 3]), timestampMs: recentTsMs)
        let recentFile = dirA.appendingPathComponent(DiskByteCache.hashedFileName(key: "recent"))
        let recentMtimeBefore = (try FileManager.default.attributesOfItem(atPath: recentFile.path)[.modificationDate] as? Date)
        XCTAssertEqual(cache.get(key: "recent"), Data([1, 2, 3]))
        let recentMtimeAfter = (try FileManager.default.attributesOfItem(atPath: recentFile.path)[.modificationDate] as? Date)
        XCTAssertEqual(recentMtimeBefore, recentMtimeAfter)

        // Older entry (120s old) SHOULD refresh on-disk mtime on hit.
        let oldTsMs = nowMs - 120_000
        cache.put(key: "stale", data: Data([4, 5, 6]), timestampMs: oldTsMs)
        let oldFile = dirA.appendingPathComponent(DiskByteCache.hashedFileName(key: "stale"))
        let oldMtimeBefore = try XCTUnwrap(
            FileManager.default.attributesOfItem(atPath: oldFile.path)[.modificationDate] as? Date
        )
        XCTAssertEqual(cache.get(key: "stale"), Data([4, 5, 6]))
        let oldMtimeAfter = try XCTUnwrap(
            FileManager.default.attributesOfItem(atPath: oldFile.path)[.modificationDate] as? Date
        )
        XCTAssertGreaterThan(oldMtimeAfter.timeIntervalSince1970, oldMtimeBefore.timeIntervalSince1970 + 60.0)

        // Switching directories clears previous directory and resets byte count cleanly.
        cache.switchDirectory(dirB, clearPreviousDir: true)
        XCTAssertEqual(cache.entryCount(), 0)
        XCTAssertEqual(cache.bytesUsed(), 0)
        let remainingInA = (try? FileManager.default.contentsOfDirectory(atPath: dirA.path)) ?? []
        XCTAssertTrue(remainingInA.isEmpty)
    }

    @MainActor
    func testCacheOverviewAsyncRefreshCoalescingAndPrecomputedPublish() async {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-async-overview-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let gateLock = NSLock()
        var overviewCalls = 0
        var overviewCalledOnMainThread = false
        let manager = AssetCacheManager(
            rootDir: tempDir,
            totalLimitBytes: 1024 * 1024,
            freeSpaceProvider: { _ in
                let callIndex: Int = gateLock.withLock {
                    overviewCalls += 1
                    if Thread.isMainThread { overviewCalledOnMainThread = true }
                    return overviewCalls
                }
                // Make the first snapshot slower so a rapid second refresh can overtake it.
                if callIndex == 1 {
                    Thread.sleep(forTimeInterval: 0.05)
                }
                return Int64(callIndex) * AssetCacheManager.bytesPerMib
            }
        )

        let coordinator = CacheOverviewRefreshCoordinator()
        var published: [CacheOverview?] = []

        // Overlapping refreshes: call 1 is superseded by call 2 via sequence counter.
        coordinator.refresh(
            manager: manager,
            isCurrentManager: { $0 === manager },
            apply: { published.append($0) }
        )
        coordinator.refresh(
            manager: manager,
            isCurrentManager: { $0 === manager },
            apply: { published.append($0) }
        )

        // Wait for background refresh to complete on MainActor.
        for _ in 0 ..< 40 where published.isEmpty {
            try? await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertFalse(overviewCalledOnMainThread, "overview() must run off @MainActor")
        XCTAssertEqual(published.count, 1, "Older overlapping snapshot must be coalesced")
        XCTAssertNotNil(published.first ?? nil)

        // Precomputed overview (from BackgroundAssetCacheEngine.onOverviewChanged) must be
        // published directly without invoking manager.overview() again.
        let callsBeforePrecomputed = gateLock.withLock { overviewCalls }
        let precomputed = CacheOverview(
            totalBytesUsed: 4096,
            totalLimitBytes: 1024 * 1024,
            freeDiskBytes: 999 * AssetCacheManager.bytesPerMib,
            externalLocation: false,
            rootPath: tempDir.path,
            buckets: []
        )
        coordinator.publishPrecomputed(
            precomputed,
            from: manager,
            isCurrentManager: { $0 === manager },
            apply: { published.append($0) }
        )
        XCTAssertEqual(gateLock.withLock { overviewCalls }, callsBeforePrecomputed)
        XCTAssertEqual(published.last ?? nil, precomputed)
    }

    func testDiskByteCacheConcurrentStressNoRacesOrTmpLeaks() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-stress-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = AssetCacheManager(rootDir: tempDir, totalLimitBytes: 4 * 1024 * 1024)
        let cache = manager.textures
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "linkpoint.cache.stress", attributes: .concurrent)

        let payloadA = Data(repeating: 0xAA, count: 4096)
        let payloadB = Data(repeating: 0xBB, count: 8192)
        let baseMs = Int64(Date().timeIntervalSince1970 * 1000)

        // Concurrent writers
        for worker in 0 ..< 4 {
            group.enter()
            queue.async {
                defer { group.leave() }
                for i in 0 ..< 60 {
                    let key = "asset_\(i % 24)"
                    let data = (worker + i).isMultiple(of: 2) ? payloadA : payloadB
                    let ts = baseMs - Int64((i % 5) * 10_000)
                    if i.isMultiple(of: 3) {
                        cache.putImmediate(key: key, data: data, timestampMs: ts)
                    } else {
                        cache.put(key: key, data: data, timestampMs: ts)
                    }
                }
            }
        }

        // Concurrent readers
        for _ in 0 ..< 4 {
            group.enter()
            queue.async {
                defer { group.leave() }
                for i in 0 ..< 120 {
                    let key = "asset_\(i % 24)"
                    if let bytes = cache.get(key: key) {
                        XCTAssertTrue(bytes == payloadA || bytes == payloadB)
                    }
                    _ = cache.contains(key: key)
                }
            }
        }

        // Concurrent purgers, clears, and overview readers
        group.enter()
        queue.async {
            defer { group.leave() }
            for i in 0 ..< 20 {
                _ = cache.purgeOlderThan(baseMs - 15_000)
                if i == 7 || i == 15 {
                    cache.clear()
                }
                let overview = manager.overview()
                XCTAssertGreaterThanOrEqual(overview.totalBytesUsed, 0)
                for bucket in overview.buckets {
                    XCTAssertGreaterThanOrEqual(bucket.bytesUsed, 0)
                    XCTAssertGreaterThanOrEqual(bucket.entryCount, 0)
                }
            }
        }

        let waitResult = group.wait(timeout: .now() + 30)
        XCTAssertEqual(waitResult, .success, "Concurrent cache stress test timed out")

        XCTAssertGreaterThanOrEqual(cache.bytesUsed(), 0)
        XCTAssertGreaterThanOrEqual(cache.entryCount(), 0)
        XCTAssertLessThanOrEqual(cache.bytesUsed(), cache.maxBytes())

        // No stale .tmp files may remain after concurrent writes and clears complete.
        let diskFiles = (try? FileManager.default.contentsOfDirectory(atPath: cache.directory().path)) ?? []
        let leftoverTmps = diskFiles.filter { $0.hasSuffix(".tmp") }
        XCTAssertTrue(leftoverTmps.isEmpty, "Found leaked temporary files: \(leftoverTmps)")
    }

    @MainActor
    func testDiskByteCacheEvictionAndRefreshBenchmarks() async {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-bench-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Benchmark 1: Main-actor refreshCacheOverview dispatch latency during an active 16 MiB write.
        let manager = AssetCacheManager(rootDir: tempDir, totalLimitBytes: 128 * 1024 * 1024)
        let coordinator = CacheOverviewRefreshCoordinator()
        let largePayload = Data(repeating: 0x5A, count: 16 * 1024 * 1024)

        let writeStarted = DispatchSemaphore(value: 0)
        let writeFinished = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            writeStarted.signal()
            manager.textures.putImmediate(key: "large_16mb_asset", data: largePayload)
            writeFinished.signal()
        }
        _ = writeStarted.wait(timeout: .now() + 5)

        var refreshedOverview: CacheOverview?
        let refreshStart = ProcessInfo.processInfo.systemUptime
        coordinator.refresh(
            manager: manager,
            isCurrentManager: { $0 === manager },
            apply: { refreshedOverview = $0 }
        )
        let mainActorDispatchMs = (ProcessInfo.processInfo.systemUptime - refreshStart) * 1000.0
        // Dispatching an async overview refresh on @MainActor must not block on the 16 MiB write.
        XCTAssertLessThan(mainActorDispatchMs, 100.0, "Main-actor refresh dispatch took \(mainActorDispatchMs) ms")

        _ = writeFinished.wait(timeout: .now() + 30)
        for _ in 0 ..< 100 where refreshedOverview == nil {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNotNil(refreshedOverview)

        // Benchmark 2: O(N) bulk purgeOlderThan and trimToSize over 2,000 entries.
        let benchDir = tempDir.appendingPathComponent("bulk_lru_2000")
        let entryCount = 2_000
        let entrySize = 64
        let cache = DiskByteCache(directory: benchDir, maxBytes: Int64(entryCount * entrySize * 2))
        let smallPayload = Data(repeating: 0x3C, count: entrySize)
        let baseTsMs: Int64 = 1_700_000_000_000

        for i in 0 ..< entryCount {
            cache.putImmediate(key: "bulk_\(i)", data: smallPayload, timestampMs: baseTsMs + Int64(i))
        }
        XCTAssertEqual(cache.entryCount(), entryCount)

        // Purge the oldest 1,000 entries via purgeOlderThan (O(N) linked-list walk + off-lock unlink).
        let purgeStart = ProcessInfo.processInfo.systemUptime
        let purgeResult = cache.purgeOlderThan(baseTsMs + 1_000)
        let purgeElapsedMs = (ProcessInfo.processInfo.systemUptime - purgeStart) * 1000.0
        XCTAssertEqual(purgeResult.filesRemoved, 1_000)
        XCTAssertEqual(cache.entryCount(), 1_000)

        // Trim the remaining 1,000 entries to 0 via trimToSize (O(N) head pops + off-lock unlink).
        let trimStart = ProcessInfo.processInfo.systemUptime
        let trimResult = cache.trimToSize(0)
        let trimElapsedMs = (ProcessInfo.processInfo.systemUptime - trimStart) * 1000.0
        XCTAssertEqual(trimResult.filesRemoved, 1_000)
        XCTAssertEqual(cache.entryCount(), 0)
        XCTAssertEqual(cache.bytesUsed(), 0)

        // Sanity upper bounds confirming linear scaling (no O(N^2) stalls).
        XCTAssertLessThan(purgeElapsedMs, 10_000.0, "purgeOlderThan(1000/2000) took \(purgeElapsedMs) ms")
        XCTAssertLessThan(trimElapsedMs, 10_000.0, "trimToSize(1000->0) took \(trimElapsedMs) ms")
    }

    // MARK: - BackgroundAssetCacheEngine Serial Queue & Lifecycle

    private final class StubSceneSource: BackgroundAssetSceneSource {
        private let lock = NSLock()
        private var version: Int64 = 1
        private var pollCount: Int = 0

        var sceneVersionReads: Int {
            lock.withLock { pollCount }
        }

        func bumpVersion() {
            lock.withLock { version += 1 }
        }

        func snapshotObjects() -> [AvatarPrefetchObject] { [] }
        func sceneVersion() -> Int64 {
            lock.withLock {
                pollCount += 1
                return version
            }
        }

        func worldPosition(of localId: Int64) -> SIMD3<Float>? { nil }
        func attachmentRoot(of object: AvatarPrefetchObject) -> AvatarPrefetchObject? { nil }
        func object(localId: Int64) -> AvatarPrefetchObject? { nil }
        func avatarAppearance(for fullId: UUID) -> AvatarAppearanceSnapshot? { nil }
    }

    func testBackgroundCacheAsyncWriteBehindPendingReaderAndFlush() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-bgcache-flush-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = AssetCacheManager(rootDir: tempDir, totalLimitBytes: 4 * 1024 * 1024)
        let engine = BackgroundAssetCacheEngine(cacheManager: manager, sweepIntervalMs: 60_000)

        let callbackLock = NSLock()
        var reentrantFlushRan = false
        engine.telemetryDidChange = { [weak engine] _ in
            // Re-entrant flush from telemetryDidChange on writerQueue must not deadlock.
            engine?.flushPendingWrites()
            callbackLock.withLock { reentrantFlushRan = true }
        }

        engine.start()
        // Repeated start() must be an idempotent no-op.
        engine.start()
        XCTAssertTrue(engine.telemetry.running)
        XCTAssertNotNil(manager.textures.backgroundWriter)
        XCTAssertNotNil(manager.textures.pendingReader)

        let texPayload = Data(repeating: 0xAB, count: 2048)
        let gltfPayload = Data(repeating: 0xCD, count: 4096)
        manager.textures.put(key: "tex-1", data: texPayload)
        engine.cacheGltfAsset(assetKey: "mesh-1", payloadBytes: gltfPayload)

        // Immediate reads succeed via pendingReader (in-flight) or disk once flushed.
        XCTAssertEqual(manager.textures.get(key: "tex-1"), texPayload)
        XCTAssertEqual(engine.getCachedGltfAsset(assetKey: "mesh-1"), gltfPayload)

        // Drain all queued writes via serial queue barrier (no sleep polling).
        engine.flushPendingWrites()
        XCTAssertTrue(callbackLock.withLock { reentrantFlushRan })
        XCTAssertEqual(engine.telemetry.pendingWrites, 0)
        XCTAssertEqual(engine.telemetry.completedWrites, 2)
        XCTAssertEqual(engine.telemetry.gltfAssetsCached, 1)
        XCTAssertEqual(engine.writerLoopWakeups, 2)

        // Pending markers are cleared after flush, while data remains persisted on disk.
        XCTAssertNil(manager.textures.pendingReader?("tex-1"))
        XCTAssertEqual(manager.textures.get(key: "tex-1"), texPayload)
        XCTAssertEqual(engine.getCachedGltfAsset(assetKey: "mesh-1"), gltfPayload)

        engine.stop()
        XCTAssertFalse(engine.telemetry.running)
        XCTAssertNil(manager.textures.backgroundWriter)
        XCTAssertNil(manager.textures.pendingReader)
    }

    func testBackgroundCachePauseFallbackToSyncWritesAndResume() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-bgcache-pause-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = AssetCacheManager(rootDir: tempDir, totalLimitBytes: 4 * 1024 * 1024)
        let engine = BackgroundAssetCacheEngine(cacheManager: manager, sweepIntervalMs: 60_000)
        let sceneSource = StubSceneSource()

        // Calling pause() or resume() before start() is a safe no-op.
        engine.pause()
        engine.resume()
        XCTAssertFalse(engine.telemetry.running)

        engine.start()
        engine.startAvatarPrefetcher(
            sceneProvider: { sceneSource },
            selfIdProvider: { nil },
            hooks: AvatarPrefetchHooks(),
            pollIntervalMs: 50
        )

        let prePausePayload = Data(repeating: 0x11, count: 1024)
        manager.textures.put(key: "before-pause", data: prePausePayload)

        // Pause detaches backgroundWriter immediately and drains queued blocks before detaching pendingReader.
        engine.pause()
        XCTAssertFalse(engine.telemetry.running)
        XCTAssertNil(manager.textures.backgroundWriter)

        engine.flushPendingWrites()
        XCTAssertNil(manager.textures.pendingReader)
        XCTAssertEqual(manager.textures.get(key: "before-pause"), prePausePayload)
        let completedBeforeSyncWrite = engine.telemetry.completedWrites
        XCTAssertEqual(completedBeforeSyncWrite, 1)

        // Writes while paused fall back to synchronous disk persistence without dropping data.
        let syncPayload = Data(repeating: 0x22, count: 1024)
        manager.textures.put(key: "during-pause", data: syncPayload)
        XCTAssertEqual(manager.textures.get(key: "during-pause"), syncPayload)
        XCTAssertEqual(engine.telemetry.completedWrites, completedBeforeSyncWrite)

        // Resume re-attaches hooks and restarts monitor + prefetcher timers.
        let pollsBeforeResume = sceneSource.sceneVersionReads
        engine.resume()
        XCTAssertTrue(engine.telemetry.running)
        XCTAssertNotNil(manager.textures.backgroundWriter)
        XCTAssertNotNil(manager.textures.pendingReader)

        // Second resume() when already running is a no-op.
        engine.resume()

        let postResumePayload = Data(repeating: 0x33, count: 1024)
        manager.textures.put(key: "after-resume", data: postResumePayload)
        engine.flushPendingWrites()
        XCTAssertEqual(engine.telemetry.completedWrites, completedBeforeSyncWrite + 1)
        XCTAssertEqual(manager.textures.get(key: "after-resume"), postResumePayload)

        // Verify the avatar prefetcher timer restarted after resume.
        let deadline = Date().addingTimeInterval(1.0)
        while sceneSource.sceneVersionReads <= pollsBeforeResume && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        XCTAssertGreaterThan(sceneSource.sceneVersionReads, pollsBeforeResume)

        engine.stop()
        // resume() after stop() must remain stopped.
        engine.resume()
        XCTAssertFalse(engine.telemetry.running)
    }

    func testBackgroundCacheIdleZeroWakeupsBenchmark() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-bgcache-bench-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        func processCpuTimeSeconds() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            let user = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1_000_000.0
            let sys = Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1_000_000.0
            return user + sys
        }

        let manager = AssetCacheManager(rootDir: tempDir, totalLimitBytes: 4 * 1024 * 1024)
        let engine = BackgroundAssetCacheEngine(cacheManager: manager, sweepIntervalMs: 60_000)

        // Measure event-driven serial DispatchQueue while idle for 100 ms.
        engine.start()
        let idleCpuStart = processCpuTimeSeconds()
        Thread.sleep(forTimeInterval: 0.10)
        let idleCpuElapsed = processCpuTimeSeconds() - idleCpuStart
        let idleWakeups = engine.writerLoopWakeups
        engine.stop()

        // Compare against legacy 5 ms Thread.sleep polling loop acquiring stateLock twice per iteration.
        let legacyLock = NSLock()
        var legacyLockAcquisitions = 0
        let legacyCpuStart = processCpuTimeSeconds()
        let legacyEnd = Date().addingTimeInterval(0.10)
        while Date() < legacyEnd {
            legacyLock.withLock { legacyLockAcquisitions += 1 }
            legacyLock.withLock { legacyLockAcquisitions += 1 }
            Thread.sleep(forTimeInterval: 0.005)
        }
        let legacyCpuElapsed = processCpuTimeSeconds() - legacyCpuStart

        // Event-driven writerQueue triggers zero wakeups and zero writer lock acquisitions while idle.
        XCTAssertEqual(idleWakeups, 0)
        XCTAssertGreaterThan(legacyLockAcquisitions, 0)
        XCTAssertGreaterThanOrEqual(idleCpuElapsed, 0)
        XCTAssertGreaterThanOrEqual(legacyCpuElapsed, 0)
    }

    // MARK: - Serial Cache Operations Coordinator & Off-Main-Actor Mutations

    private final class RecordedCacheOperations: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [(op: String, isMainThread: Bool)] = []
        private var armedReconfigureGate = false

        func record(op: String, isMainThread: Bool) {
            lock.withLock {
                entries.append((op: op, isMainThread: isMainThread))
            }
        }

        func armReconfigureGate() {
            lock.withLock {
                armedReconfigureGate = true
            }
        }

        func consumeReconfigureGate() -> Bool {
            lock.withLock {
                guard armedReconfigureGate else { return false }
                armedReconfigureGate = false
                return true
            }
        }

        func snapshot() -> [(op: String, isMainThread: Bool)] {
            lock.withLock { entries }
        }
    }

    func testAssetCacheManagerApplyPreferencesAtomicUpdate() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-apply-prefs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = AssetCacheManager(rootDir: tempDir, totalLimitBytes: 10_000)
        manager.sounds.put(key: "s1", data: Data(repeating: 0x01, count: 100))
        manager.textures.put(key: "t1", data: Data(repeating: 0x02, count: 200))
        XCTAssertEqual(manager.sounds.entryCount(), 1)
        XCTAssertEqual(manager.textures.entryCount(), 1)

        // Atomically disable streaming + sounds and shrink total limit to 1,000 bytes.
        manager.applyPreferences(
            totalLimitBytes: 1_000,
            bucketEnabled: [
                .sounds: false,
                .streaming: false,
                .textures: true,
                .meshesAssets: true,
                .gltfAssets: true,
                .downloads: true,
            ]
        )

        XCTAssertEqual(manager.totalLimitBytes(), 1_000)
        XCTAssertFalse(manager.isBucketEnabled(.sounds))
        XCTAssertFalse(manager.isBucketEnabled(.streaming))
        XCTAssertFalse(manager.sounds.enabled)
        XCTAssertEqual(manager.sounds.maxBytes(), 0)
        XCTAssertEqual(manager.sounds.entryCount(), 0)
        XCTAssertEqual(manager.bucketLimitBytes(.streaming), 0)
        // Active weights: textures 0.30 + meshes 0.20 + gltf 0.15 + downloads 0.07 = 0.72 -> 300/0.72 = 417
        XCTAssertEqual(manager.bucketLimitBytes(.textures), 417)
        XCTAssertEqual(manager.textures.maxBytes(), 417)
        XCTAssertTrue(manager.textures.enabled)
        XCTAssertEqual(manager.textures.entryCount(), 1)
    }

    func testStreamingCacheControllerReconfigureResizesInPlaceAndPreservesMinimums() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-stream-inplace-\(UUID().uuidString)")
        let altDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-stream-alt-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: tempDir)
            try? FileManager.default.removeItem(at: altDir)
        }

        let mib: Int64 = 1024 * 1024
        let controller = StreamingCacheController(
            rootDir: tempDir,
            streamingLimitBytes: 4 * mib,
            downloadsLimitBytes: 6 * mib,
            streamingEnabled: true,
            downloadsEnabled: true
        )

        guard let initialStream = controller.streamingCache,
              let initialHttp = controller.downloadsHttpCache,
              let initialImage = controller.downloadsImageCache
        else {
            XCTFail("Expected all three streaming/download caches to be initialized above 1 MiB")
            return
        }

        let payload = Data(repeating: 0x7E, count: 1024)
        initialStream.putImmediate(key: "seg-1", data: payload)
        initialHttp.putImmediate(key: "http-1", data: payload)
        initialImage.putImmediate(key: "img-1", data: payload)

        // Resize with unchanged rootDir and limits >= 1 MiB: stores must be resized in place.
        controller.reconfigure(
            newRootDir: tempDir,
            newStreamingLimitBytes: 8 * mib,
            newDownloadsLimitBytes: 9 * mib,
            newStreamingEnabled: true,
            newDownloadsEnabled: true
        )

        XCTAssertTrue(controller.streamingCache === initialStream)
        XCTAssertTrue(controller.downloadsHttpCache === initialHttp)
        XCTAssertTrue(controller.downloadsImageCache === initialImage)
        XCTAssertEqual(controller.streamingCache?.maxBytes(), 8 * mib)
        XCTAssertEqual(controller.downloadsHttpCache?.maxBytes(), 3 * mib)
        XCTAssertEqual(controller.downloadsImageCache?.maxBytes(), 3 * mib)
        XCTAssertEqual(controller.streamingCache?.get(key: "seg-1"), payload)

        // Dropping below the 1 MiB minimum or disabling clears the live store references.
        controller.reconfigure(
            newRootDir: tempDir,
            newStreamingLimitBytes: 512 * 1024,
            newDownloadsLimitBytes: 9 * mib,
            newStreamingEnabled: true,
            newDownloadsEnabled: false
        )
        XCTAssertNil(controller.streamingCache)
        XCTAssertNil(controller.downloadsHttpCache)
        XCTAssertNil(controller.downloadsImageCache)

        // Switching rootDir creates new DiskByteCache instances under the new root.
        controller.reconfigure(
            newRootDir: altDir,
            newStreamingLimitBytes: 4 * mib,
            newDownloadsLimitBytes: 6 * mib,
            newStreamingEnabled: true,
            newDownloadsEnabled: true
        )
        XCTAssertNotNil(controller.streamingCache)
        XCTAssertFalse(controller.streamingCache === initialStream)
        XCTAssertEqual(
            controller.streamingCache?.directory().path,
            altDir.appendingPathComponent(StreamingCacheController.streamingDir).path
        )
    }

    @MainActor
    func testCacheOperationsRunOffMainThreadAndCoalescePreferences() async {
        let gridKey = "agni"
        let accountName = "cache-offmain-\(UUID().uuidString)"
        let accountKey = CacheDirectory.accountKey(gridKey: gridKey, name: accountName)
        let rootDir = CacheDirectory.rootURL(accountKey: accountKey)
        defer {
            try? FileManager.default.removeItem(at: rootDir)
            UserDefaults.standard.removeObject(
                forKey: CachePreferences.prefsKey(gridKey: gridKey, name: accountName)
            )
        }

        let store = RenderingSettingsStore()
        let recorded = RecordedCacheOperations()
        let firstReconfigureEntered = DispatchSemaphore(value: 0)
        let releaseFirstReconfigure = DispatchSemaphore(value: 0)

        store.onCacheOperationExecuted = { op, isMainThread in
            recorded.record(op: op, isMainThread: isMainThread)
            if op == "reconfigure", recorded.consumeReconfigureGate() {
                firstReconfigureEntered.signal()
                _ = releaseFirstReconfigure.wait(timeout: .now() + 5)
            }
        }

        store.loadCachePreferences(gridKey: gridKey, name: accountName)
        await store.waitForPendingCacheOperations()
        XCTAssertTrue(store.isCacheReady)
        XCTAssertTrue(store.cacheReady)
        XCTAssertNotNil(store.cacheOverview)

        // Arm the gate so the first reconfigure holds the serial worker while
        // five rapid preference mutations arrive and coalesce on @MainActor.
        recorded.armReconfigureGate()
        store.setCacheTotalLimitMb(512)
        XCTAssertEqual(firstReconfigureEntered.wait(timeout: .now() + 5), .success)

        store.setCacheTotalLimitMb(768)
        store.setCacheTotalLimitMb(1024)
        store.setCacheTotalLimitMb(1536)
        store.setCacheBucketEnabled(.sounds, enabled: false)
        store.setCacheTotalLimitMb(2048)

        releaseFirstReconfigure.signal()
        await store.waitForPendingCacheOperations()

        // Final preferences and on-disk limits must converge on the latest burst state.
        XCTAssertEqual(store.cachePreferences.totalLimitMb, 2048)
        XCTAssertFalse(store.cachePreferences.isBucketEnabled(.sounds))
        XCTAssertEqual(
            store.cacheOverview?.totalLimitBytes,
            Int64(2048) * AssetCacheManager.bytesPerMib
        )
        let soundsStats = store.cacheOverview?.buckets.first { $0.bucket == .sounds }
        XCTAssertEqual(soundsStats?.enabled, false)
        XCTAssertEqual(soundsStats?.limitBytes, 0)

        let reconfigureCount = recorded.snapshot().filter { $0.op == "reconfigure" }.count
        XCTAssertEqual(reconfigureCount, 2, "Expected 5 queued preference updates to coalesce into 1 trailing reconfigure")

        store.clearCacheBucket(.textures)
        store.clearAllCaches()
        await store.waitForPendingCacheOperations()

        let ops = recorded.snapshot()
        let opNames = Set(ops.map(\.op))
        XCTAssertTrue(opNames.contains("setup"))
        XCTAssertTrue(opNames.contains("reconfigure"))
        XCTAssertTrue(opNames.contains("clearBucket"))
        XCTAssertTrue(opNames.contains("clearAll"))
        for entry in ops {
            XCTAssertFalse(
                entry.isMainThread,
                "Cache operation '\(entry.op)' unexpectedly executed on the main thread"
            )
        }
    }

    @MainActor
    func testResetForLogoutCancelsInFlightCacheLoad() async {
        let gridKey = "agni"
        let accountName = "cache-logout-race-\(UUID().uuidString)"
        let accountKey = CacheDirectory.accountKey(gridKey: gridKey, name: accountName)
        let rootDir = CacheDirectory.rootURL(accountKey: accountKey)
        defer {
            try? FileManager.default.removeItem(at: rootDir)
            UserDefaults.standard.removeObject(
                forKey: CachePreferences.prefsKey(gridKey: gridKey, name: accountName)
            )
        }

        let store = RenderingSettingsStore()
        let setupEntered = DispatchSemaphore(value: 0)
        let releaseSetup = DispatchSemaphore(value: 0)

        store.onCacheOperationExecuted = { op, isMainThread in
            XCTAssertFalse(isMainThread)
            if op == "setup" {
                setupEntered.signal()
                _ = releaseSetup.wait(timeout: .now() + 5)
            }
        }

        store.loadCachePreferences(gridKey: gridKey, name: accountName)
        XCTAssertEqual(setupEntered.wait(timeout: .now() + 5), .success)
        XCTAssertFalse(store.isCacheReady)

        // Log out while the background cache setup is still running.
        store.resetForLogout()
        releaseSetup.signal()
        await store.waitForPendingCacheOperations()

        XCTAssertFalse(store.isCacheReady)
        XCTAssertFalse(store.cacheReady)
        XCTAssertNil(store.cacheOverview)
    }

    @MainActor
    func testRenderingSettingsStoreCacheDispatchBenchmark2000Files() async {
        let gridKey = "agni"
        let accountName = "cache-bench-2000-\(UUID().uuidString)"
        let accountKey = CacheDirectory.accountKey(gridKey: gridKey, name: accountName)
        let rootDir = CacheDirectory.rootURL(accountKey: accountKey)
        defer {
            try? FileManager.default.removeItem(at: rootDir)
            UserDefaults.standard.removeObject(
                forKey: CachePreferences.prefsKey(gridKey: gridKey, name: accountName)
            )
        }

        // Seed 2,000 cached files across all five file-backed buckets (400 per bucket).
        let seedManager = AssetCacheManager(rootDir: rootDir, totalLimitBytes: 512 * 1024 * 1024)
        let payload = Data(repeating: 0x42, count: 64)
        let fileBuckets: [(String, DiskByteCache)] = [
            ("sound", seedManager.sounds),
            ("tex", seedManager.textures),
            ("mesh", seedManager.meshesAssets),
            ("gltf", seedManager.gltfAssets),
            ("dl", seedManager.downloads),
        ]
        for (prefix, cache) in fileBuckets {
            for idx in 0 ..< 400 {
                cache.putImmediate(key: "\(prefix)_\(idx)", data: payload)
            }
        }
        XCTAssertEqual(seedManager.overview().buckets.reduce(0) { $0 + $1.entryCount }, 2_000)

        let store = RenderingSettingsStore()

        let loadStart = ProcessInfo.processInfo.systemUptime
        store.loadCachePreferences(gridKey: gridKey, name: accountName)
        let loadDispatchMs = (ProcessInfo.processInfo.systemUptime - loadStart) * 1000.0
        XCTAssertLessThan(loadDispatchMs, 10.0, "loadCachePreferences @MainActor dispatch took \(loadDispatchMs) ms")

        await store.waitForPendingCacheOperations()
        XCTAssertTrue(store.isCacheReady)
        XCTAssertEqual(store.cacheOverview?.buckets.reduce(0) { $0 + $1.entryCount }, 2_000)

        var updatedPrefs = store.cachePreferences
        updatedPrefs.totalLimitMb = 1024
        let updateStart = ProcessInfo.processInfo.systemUptime
        store.updateCachePreferences(updatedPrefs)
        let updateDispatchMs = (ProcessInfo.processInfo.systemUptime - updateStart) * 1000.0
        XCTAssertLessThan(updateDispatchMs, 10.0, "updateCachePreferences @MainActor dispatch took \(updateDispatchMs) ms")

        let clearBucketStart = ProcessInfo.processInfo.systemUptime
        store.clearCacheBucket(.textures)
        let clearBucketDispatchMs = (ProcessInfo.processInfo.systemUptime - clearBucketStart) * 1000.0
        XCTAssertLessThan(clearBucketDispatchMs, 10.0, "clearCacheBucket @MainActor dispatch took \(clearBucketDispatchMs) ms")

        let clearAllStart = ProcessInfo.processInfo.systemUptime
        store.clearAllCaches()
        let clearAllDispatchMs = (ProcessInfo.processInfo.systemUptime - clearAllStart) * 1000.0
        XCTAssertLessThan(clearAllDispatchMs, 10.0, "clearAllCaches @MainActor dispatch took \(clearAllDispatchMs) ms")

        await store.waitForPendingCacheOperations()
        XCTAssertEqual(store.cacheOverview?.totalBytesUsed, 0)
        XCTAssertEqual(store.cacheOverview?.buckets.reduce(0) { $0 + $1.entryCount }, 0)
    }

    func testCachingHttpCachesPlainGetAndBypassesAuthorizationPostAndNon2xx() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-caching-http-e2e-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CachingHttpTestURLProtocol.self]
        let session = URLSession(configuration: config)
        let cache = DiskByteCache(directory: tempDir, maxBytes: 1024 * 1024)
        let client = CachingHttp(session: session, diskCache: cache, endpointPolicy: .publicOnly)

        let assetUrl = URL(string: "https://asset-cdn.example/asset/\(UUID().uuidString)")!
        let authUrl = URL(string: "https://asset-cdn.example/private/\(UUID().uuidString)")!
        let missingUrl = URL(string: "https://asset-cdn.example/missing/\(UUID().uuidString)")!
        defer {
            CachingHttpTestURLProtocol.unregister(url: assetUrl)
            CachingHttpTestURLProtocol.unregister(url: authUrl)
            CachingHttpTestURLProtocol.unregister(url: missingUrl)
        }

        let lock = NSLock()
        var assetFetches = 0
        var authFetches = 0
        var missingFetches = 0

        CachingHttpTestURLProtocol.register(url: assetUrl) { _ in
            lock.lock()
            assetFetches += 1
            lock.unlock()
            return CachingHttpTestURLProtocol.StubResponse(
                statusCode: 200,
                headers: [:],
                body: Data("cached-payload".utf8)
            )
        }
        CachingHttpTestURLProtocol.register(url: authUrl) { _ in
            lock.lock()
            authFetches += 1
            lock.unlock()
            return CachingHttpTestURLProtocol.StubResponse(
                statusCode: 200,
                headers: [:],
                body: Data("secret-payload".utf8)
            )
        }
        CachingHttpTestURLProtocol.register(url: missingUrl) { _ in
            lock.lock()
            missingFetches += 1
            lock.unlock()
            return CachingHttpTestURLProtocol.StubResponse(
                statusCode: 404,
                headers: [:],
                body: Data("not-found".utf8)
            )
        }

        // Plain GET populates cache and serves second request from disk.
        let firstGet = try await client.get(url: assetUrl)
        let secondGet = try await client.get(url: assetUrl)
        XCTAssertEqual(firstGet.statusCode, 200)
        XCTAssertEqual(secondGet.statusCode, 200)
        XCTAssertEqual(secondGet.body, Data("cached-payload".utf8))
        XCTAssertEqual(assetFetches, 1)

        // Authorization header bypasses cache completely (never read or written).
        _ = try await client.get(url: authUrl, headers: ["Authorization": "Bearer token"])
        _ = try await client.get(url: authUrl, headers: ["Authorization": "Bearer token"])
        XCTAssertEqual(authFetches, 2)
        XCTAssertFalse(cache.contains(key: CachingHttp.keyPrefix + authUrl.absoluteString))

        // POST always bypasses cache.
        _ = try await client.post(url: assetUrl, body: Data("req".utf8), contentType: "text/plain")
        XCTAssertEqual(assetFetches, 2)

        // Non-2xx responses are never stored in disk cache.
        let miss = try await client.get(url: missingUrl)
        XCTAssertEqual(miss.statusCode, 404)
        XCTAssertEqual(missingFetches, 1)
        XCTAssertFalse(cache.contains(key: CachingHttp.keyPrefix + missingUrl.absoluteString))
    }

    // MARK: - CachingHttp Redirect Delegate & SSRF Hardening

    func testCachingHttpRedirectDelegateEnforcesPolicyHeadersRewriteAndBounds() {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }

        func evaluateRedirect(
            delegate: CachingHttpRedirectDelegate,
            task: URLSessionTask,
            status: Int,
            currentUrl: URL,
            location: String,
            newRequest: URLRequest
        ) -> URLRequest? {
            let response = HTTPURLResponse(
                url: currentUrl,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": location]
            )!
            var decided: URLRequest?
            delegate.urlSession(
                session,
                task: task,
                willPerformHTTPRedirection: response,
                newRequest: newRequest
            ) { next in
                decided = next
            }
            return decided
        }

        let publicDelegate = CachingHttp.makeRedirectDelegate(endpointPolicy: .publicOnly)
        let startUrl = URL(string: "https://a.example.com/start")!

        // 1. Redirect hops to loopback / non-canonical IPv4 literals are blocked under .publicOnly.
        for target in [
            "https://127.0.0.1/secret",
            "https://localhost./secret",
            "https://sub.localhost/secret",
            "https://127.1/secret",
            "https://2130706433/secret",
            "https://0x7f000001/secret",
            "https://0177.0.0.1/secret",
        ] {
            let task = session.dataTask(with: URLRequest(url: startUrl))
            let proposed = URLRequest(url: URL(string: target)!)
            let next = evaluateRedirect(
                delegate: publicDelegate,
                task: task,
                status: 302,
                currentUrl: startUrl,
                location: target,
                newRequest: proposed
            )
            XCTAssertNil(next, "Expected redirect to \(target) to be blocked")
            publicDelegate.urlSession(session, task: task, didCompleteWithError: nil)
        }

        // 2. HTTPS-to-HTTP downgrade is blocked.
        let downgradeTask = session.dataTask(with: URLRequest(url: startUrl))
        let downgradeUrl = URL(string: "http://a.example.com/next")!
        XCTAssertNil(
            evaluateRedirect(
                delegate: publicDelegate,
                task: downgradeTask,
                status: 302,
                currentUrl: startUrl,
                location: downgradeUrl.absoluteString,
                newRequest: URLRequest(url: downgradeUrl)
            )
        )
        publicDelegate.urlSession(session, task: downgradeTask, didCompleteWithError: nil)

        // 3. Cross-host redirect strips Authorization and Cookie while preserving other headers.
        let crossTask = session.dataTask(with: URLRequest(url: startUrl))
        var crossProposed = URLRequest(url: URL(string: "https://b.example.com/next")!)
        crossProposed.setValue("Bearer secret-token", forHTTPHeaderField: "Authorization")
        crossProposed.setValue("sid=abc123", forHTTPHeaderField: "Cookie")
        crossProposed.setValue("application/json", forHTTPHeaderField: "Accept")
        let crossNext = evaluateRedirect(
            delegate: publicDelegate,
            task: crossTask,
            status: 307,
            currentUrl: startUrl,
            location: "https://b.example.com/next",
            newRequest: crossProposed
        )
        XCTAssertEqual(crossNext?.url?.absoluteString, "https://b.example.com/next")
        XCTAssertEqual(crossNext?.httpMethod, "GET")
        XCTAssertNil(crossNext?.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(crossNext?.value(forHTTPHeaderField: "Cookie"))
        XCTAssertEqual(crossNext?.value(forHTTPHeaderField: "Accept"), "application/json")
        publicDelegate.urlSession(session, task: crossTask, didCompleteWithError: nil)

        // 4. Same-host redirect preserves Authorization and Cookie.
        let sameHostTask = session.dataTask(with: URLRequest(url: startUrl))
        var sameHostProposed = URLRequest(url: URL(string: "https://a.example.com/next")!)
        sameHostProposed.setValue("Bearer secret-token", forHTTPHeaderField: "Authorization")
        sameHostProposed.setValue("sid=abc123", forHTTPHeaderField: "Cookie")
        let sameHostNext = evaluateRedirect(
            delegate: publicDelegate,
            task: sameHostTask,
            status: 307,
            currentUrl: startUrl,
            location: "https://a.example.com/next",
            newRequest: sameHostProposed
        )
        XCTAssertEqual(sameHostNext?.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
        XCTAssertEqual(sameHostNext?.value(forHTTPHeaderField: "Cookie"), "sid=abc123")
        publicDelegate.urlSession(session, task: sameHostTask, didCompleteWithError: nil)

        // 5. Same-host POST 302 rewrites to GET and drops body; cross-host POST 302 is blocked.
        var postInitial = URLRequest(url: startUrl)
        postInitial.httpMethod = "POST"
        postInitial.httpBody = Data("payload".utf8)
        let postTask = session.dataTask(with: postInitial)
        var postProposed = URLRequest(url: URL(string: "https://a.example.com/done")!)
        postProposed.httpMethod = "POST"
        postProposed.httpBody = Data("payload".utf8)
        postProposed.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        postProposed.setValue("7", forHTTPHeaderField: "Content-Length")
        let postNext = evaluateRedirect(
            delegate: publicDelegate,
            task: postTask,
            status: 302,
            currentUrl: startUrl,
            location: "https://a.example.com/done",
            newRequest: postProposed
        )
        XCTAssertEqual(postNext?.httpMethod, "GET")
        XCTAssertNil(postNext?.httpBody)
        XCTAssertNil(postNext?.value(forHTTPHeaderField: "Content-Type"))
        XCTAssertNil(postNext?.value(forHTTPHeaderField: "Content-Length"))
        publicDelegate.urlSession(session, task: postTask, didCompleteWithError: nil)

        let crossPostTask = session.dataTask(with: postInitial)
        let crossPostNext = evaluateRedirect(
            delegate: publicDelegate,
            task: crossPostTask,
            status: 302,
            currentUrl: startUrl,
            location: "https://b.example.com/done",
            newRequest: URLRequest(url: URL(string: "https://b.example.com/done")!)
        )
        XCTAssertNil(crossPostNext)
        publicDelegate.urlSession(session, task: crossPostTask, didCompleteWithError: nil)

        // 6. Max redirect bound blocks the (maxRedirects + 1)th hop and resets on completion.
        let chainTask = session.dataTask(with: URLRequest(url: startUrl))
        for hop in 0 ..< EndpointSecurityPolicy.maxRedirects {
            let nextUrl = URL(string: "https://a.example.com/hop/\(hop)")!
            let next = evaluateRedirect(
                delegate: publicDelegate,
                task: chainTask,
                status: 302,
                currentUrl: startUrl,
                location: nextUrl.absoluteString,
                newRequest: URLRequest(url: nextUrl)
            )
            XCTAssertNotNil(next, "Hop \(hop) should be allowed")
        }
        let overflowUrl = URL(string: "https://a.example.com/hop/overflow")!
        XCTAssertNil(
            evaluateRedirect(
                delegate: publicDelegate,
                task: chainTask,
                status: 302,
                currentUrl: startUrl,
                location: overflowUrl.absoluteString,
                newRequest: URLRequest(url: overflowUrl)
            )
        )
        publicDelegate.urlSession(session, task: chainTask, didCompleteWithError: nil)
        XCTAssertNotNil(
            evaluateRedirect(
                delegate: publicDelegate,
                task: chainTask,
                status: 302,
                currentUrl: startUrl,
                location: overflowUrl.absoluteString,
                newRequest: URLRequest(url: overflowUrl)
            )
        )
        publicDelegate.urlSession(session, task: chainTask, didCompleteWithError: nil)

        // 7. Explicit .allowLocal policy permits local redirect targets.
        let localDelegate = CachingHttp.makeRedirectDelegate(endpointPolicy: .allowLocal)
        let localStart = URL(string: "http://127.0.0.1:9000/start")!
        let localNextUrl = URL(string: "http://127.0.0.1:9000/next")!
        let localTask = session.dataTask(with: URLRequest(url: localStart))
        let localNext = evaluateRedirect(
            delegate: localDelegate,
            task: localTask,
            status: 302,
            currentUrl: localStart,
            location: localNextUrl.absoluteString,
            newRequest: URLRequest(url: localNextUrl)
        )
        XCTAssertEqual(localNext?.url, localNextUrl)
        localDelegate.urlSession(session, task: localTask, didCompleteWithError: nil)
    }

    func testCachingHttpRejectsNonCanonicalLoopbackUrlsBeforeFetch() async {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-http-ssrf-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = DiskByteCache(directory: tempDir, maxBytes: 1024 * 1024)
        let http = CachingHttp(diskCache: cache, endpointPolicy: .publicOnly)
        XCTAssertEqual(http.redirectDelegate.endpointPolicy, .publicOnly)

        for raw in [
            "https://localhost./asset",
            "https://sub.localhost/asset",
            "https://127.0.0.1./asset",
            "https://127.1/asset",
            "https://2130706433/asset",
            "https://0x7f000001/asset",
            "https://0177.0.0.1/asset",
        ] {
            let url = URL(string: raw)!
            do {
                _ = try await http.get(url: url)
                XCTFail("Expected CachingHttp.get to block \(raw)")
            } catch is EndpointBlockedError {
                // Expected.
            } catch {
                XCTFail("Expected EndpointBlockedError for \(raw), got \(error)")
            }
        }
    }

    // MARK: - CacheOperationStatusLabels (session 1635)

    func testCacheOperationStatusLabels() {
        let labels = CacheOperationStatusLabels.english
        XCTAssertEqual(
            labels.text(for: .clearingAll),
            "Clearing all grid caches…"
        )
        XCTAssertEqual(
            labels.text(for: .clearedAll),
            "Cleared all grid caches."
        )
        XCTAssertEqual(
            labels.text(for: .clearingBucket("Textures")),
            "Clearing Textures cache…"
        )
        XCTAssertEqual(
            labels.text(for: .clearedBucket("Textures")),
            "Cleared Textures cache."
        )
        // Blank / raw-key catalog values degrade to English.
        var broken = labels
        broken.clearAllSuccess = ""
        broken.clearRunning =
            "shell.cache.operation_clear_running"
        XCTAssertEqual(
            broken.text(for: .clearedAll),
            "Cleared all grid caches."
        )
        XCTAssertEqual(
            broken.text(for: .clearingBucket("Sounds")),
            "Clearing Sounds cache…"
        )
        XCTAssertTrue(
            L10n.Shell.Cache.allKeys.contains(
                L10n.Shell.Cache.operationClearAllRunning
            )
        )
        XCTAssertTrue(
            L10n.Shell.Cache.allKeys.contains(
                L10n.Shell.Cache.operationClearSuccess
            )
        )
        // Mirror cycle 835: move/purge/remove ellipsis
        // labels + purged plural (Android 744f3da9).
        XCTAssertEqual(
            labels.moveRunningText(external: true),
            "Moving cache to external storage\u{2026}"
        )
        XCTAssertEqual(
            labels.moveRunningText(external: false),
            "Moving cache to internal storage\u{2026}"
        )
        XCTAssertEqual(
            labels.purgeRunningText,
            "Purging older cached assets\u{2026}"
        )
        XCTAssertEqual(
            labels.removeRunningText(name: "Agni"),
            "Removing Agni\u{2026}"
        )
        XCTAssertEqual(
            labels.removeRunningText(name: "  "),
            "Removing item\u{2026}"
        )
        XCTAssertEqual(
            labels.purgedText(count: 1, reason: "age"),
            "Purged 1 older cached file (age)."
        )
        XCTAssertEqual(
            labels.purgedText(count: -3, reason: ""),
            "Purged 0 older cached files."
        )
        let german = CacheOperationStatusLabels.localized(
            in: Locale(identifier: "de")
        )
        XCTAssertFalse(
            german.purgedText(count: 2, reason: "quota")
                .contains("%")
        )
        var broken835 = labels
        broken835.purgeRunning =
            "shell.cache.operation_purge_running"
        broken835.removeRunning = "Removing"
        XCTAssertEqual(
            broken835.purgeRunningText,
            "Purging older cached assets\u{2026}"
        )
        XCTAssertEqual(
            broken835.removeRunningText(name: "Agni"),
            "Removing item\u{2026}"
        )
        for key in [
            L10n.Shell.Cache.operationMoveRunningExternal,
            L10n.Shell.Cache.operationMoveRunningInternal,
            L10n.Shell.Cache.operationPurgeRunning,
            L10n.Shell.Cache.operationPurged,
            L10n.Shell.Cache.operationRemoveRunning,
        ] {
            XCTAssertTrue(L10n.Shell.Cache.allKeys.contains(key))
        }
    }

    // MARK: - CacheBucketAndSizeLabels (session 1649)

    func testCacheBucketAndSizeLabels() {
        let labels = CacheBucketAndSizeLabels.english
        // Preset labels reproduce the exact English chips.
        XCTAssertEqual(labels.presetLabel(mb: 512), "512 MB")
        XCTAssertEqual(labels.presetLabel(mb: 2048), "2 GB")
        XCTAssertEqual(labels.presetLabel(mb: 10240), "10 GB")
        XCTAssertEqual(labels.presetLabel(mb: 102400), "100 GB")
        XCTAssertEqual(cacheBudgetPresetsMb, [512, 2048, 10240, 25600, 51200, 102400])
        // Bucket fragments keep their separator.
        XCTAssertEqual(labels.disabledText, "Disabled")
        XCTAssertEqual(labels.itemsFragment(count: 3), " · 3 items")
        XCTAssertEqual(
            labels.hitsMissesFragment(hits: 4, misses: 1),
            " · 4 hits / 1 misses"
        )
        // Singular forms (Android 60d6af71 plurals) and
        // Int64 hits/misses past Int32 range.
        XCTAssertEqual(labels.itemsFragment(count: 1), " · 1 item")
        XCTAssertEqual(
            labels.hitsMissesFragment(hits: 1, misses: 2),
            " · 1 hit / 2 misses"
        )
        XCTAssertEqual(
            labels.hitsMissesFragment(hits: 3_000_000_000, misses: 1),
            " · 3000000000 hits / 1 misses"
        )
        // Localized plurals resolve through the catalog.
        let english = CacheBucketAndSizeLabels.localized(
            in: Locale(identifier: "en")
        )
        XCTAssertEqual(english.itemsFragment(count: 1), " · 1 item")
        XCTAssertEqual(english.itemsFragment(count: 3), " · 3 items")
        XCTAssertEqual(
            english.hitsMissesFragment(hits: 1, misses: 2),
            " · 1 hit / 2 misses"
        )
        let german = CacheBucketAndSizeLabels.localized(
            in: Locale(identifier: "de")
        )
        XCTAssertEqual(german.itemsFragment(count: 1), " · 1 Element")
        XCTAssertEqual(german.itemsFragment(count: 3), " · 3 Elemente")
        // Background-queue fragment (Android 60d6af71
        // settings_cache_bg_queued): English one/other
        // identical verbatim; localized plural resolves.
        XCTAssertEqual(labels.bgQueuedFragment(count: 1), " · 1 queued")
        XCTAssertEqual(labels.bgQueuedFragment(count: 0), " · 0 queued")
        XCTAssertEqual(
            german.bgQueuedFragment(count: 2),
            " · 2 in Warteschlange"
        )
        XCTAssertTrue(
            L10n.Shell.Cache.allKeys.contains(
                L10n.Shell.Cache.bgQueued
            )
        )
        // Localized templates resolve through the same paths.
        var french = labels
        french.sizeGb = "%1$lld Go"
        french.sizeMb = "%1$lld Mo"
        XCTAssertEqual(french.presetLabel(mb: 2048), "2 Go")
        XCTAssertEqual(french.presetLabel(mb: 512), "512 Mo")
        // Blank / raw-key / malformed templates degrade.
        var broken = labels
        broken.bucketDisabled = "shell.cache.bucket_disabled"
        broken.bucketItems = "items"
        broken.bgQueued = "shell.cache.bg_queued"
        broken.bucketHitsMisses = " · %1$lld hits"
        broken.sizeGb = "%1$@ GB"
        XCTAssertEqual(broken.disabledText, "Disabled")
        XCTAssertEqual(broken.bgQueuedFragment(count: 5), " · 5 queued")
        XCTAssertEqual(broken.itemsFragment(count: 3), " · 3 items")
        XCTAssertEqual(
            broken.hitsMissesFragment(hits: 4, misses: 1),
            " · 4 hits / 1 misses"
        )
        XCTAssertEqual(broken.presetLabel(mb: 2048), "2 GB")
        XCTAssertTrue(
            L10n.Shell.Cache.allKeys.contains(
                L10n.Shell.Cache.bucketItems
            )
        )
        XCTAssertTrue(
            L10n.Shell.Cache.allKeys.contains(
                L10n.Shell.Cache.sizeGb
            )
        )
    }
}

final class CacheSwitchRootTargetLabelsTests: XCTestCase {
    func testEnglishAndDegradation() {
        XCTAssertEqual(
            CacheSwitchRootTargetLabels.target(
                external: true, template: "external target"
            ),
            "external target"
        )
        XCTAssertEqual(
            CacheSwitchRootTargetLabels.target(
                external: true,
                template: "settings_cache_switch_root_target_external"
            ),
            "app-private external storage"
        )
        XCTAssertEqual(
            CacheSwitchRootTargetLabels.target(
                external: false, template: " "
            ),
            "internal app cache"
        )
    }
}

// Mirror cycle 901: avatar-prefetch reactive cap wiring.
// The timer re-reads maxAvatarsProvider every poll; a
// negative provider value must clamp, never trap.
final class AvatarPrefetchCapTests: XCTestCase {
    func testDefaultCapIs24() {
        XCTAssertEqual(
            BackgroundAssetCacheEngine.defaultPrefetchMaxAvatars,
            24
        )
        XCTAssertEqual(
            ReactivePreloadingPolicy.avatarPrefetchMaxAvatars(
                isConstrainedTier: false
            ), 24
        )
        XCTAssertEqual(
            ReactivePreloadingPolicy.avatarPrefetchMaxAvatars(
                isConstrainedTier: true
            ), 8
        )
    }

    @MainActor
    func testStoreStarterReturnsFalseWithoutEngine() {
        let store = RenderingSettingsStore()
        XCTAssertNil(store.backgroundCacheEngine)
        XCTAssertFalse(
            store.startAvatarPrefetcher(
                sceneProvider: { nil },
                selfIdProvider: { nil },
                hooks: AvatarPrefetchHooks()
            )
        )
    }

    @MainActor
    func testInstallBackgroundCacheEngineStartsAndReplaces() {
        let store = RenderingSettingsStore()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "linkpoint-engine-test-\(UUID().uuidString)"
            )
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let manager = AssetCacheManager(
            rootDir: tempDir, totalLimitBytes: 1000
        )
        let engine = store.installBackgroundCacheEngine(
            manager: manager
        )
        XCTAssertTrue(store.backgroundCacheEngine === engine)
        XCTAssertTrue(engine.telemetry.running)
        XCTAssertTrue(
            store.startAvatarPrefetcher(
                sceneProvider: { nil },
                selfIdProvider: { nil },
                hooks: AvatarPrefetchHooks()
            )
        )
        let replacement = store.installBackgroundCacheEngine(
            manager: manager
        )
        XCTAssertFalse(engine.telemetry.running)
        XCTAssertTrue(replacement.telemetry.running)
        XCTAssertTrue(
            store.backgroundCacheEngine === replacement
        )
        replacement.stop()
    }
}

/// Session 2034: cancellable update check (Android 8041a326
/// cancellable self-update download, iOS parameters -- the
/// lookup is the cancellable unit, there is no download).
final class AppUpdateCancelCheck2034Tests: XCTestCase {
    @MainActor
    private func makeController() -> AppUpdateController {
        let defaults = UserDefaults(
            suiteName: "linkpoint-test-\(UUID().uuidString)"
        )!
        return AppUpdateController(defaults: defaults)
    }

    @MainActor
    func testCancelCheckNoOpWhenNotChecking() {
        let controller = makeController()
        XCTAssertEqual(controller.state, .idle)
        XCTAssertFalse(controller.cancelCheck())
        XCTAssertEqual(controller.state, .idle)
    }

    @MainActor
    func testCancelCheckReturnsToIdleAndSecondCancelNoOps() {
        let controller = makeController()
        controller.setStateForTest(.checking)
        XCTAssertTrue(controller.cancelCheck())
        XCTAssertEqual(controller.state, .idle)
        XCTAssertFalse(controller.cancelCheck())
        XCTAssertEqual(controller.state, .idle)
    }

    @MainActor
    func testDismissWhileCheckingCancelsToIdle() {
        let controller = makeController()
        controller.setStateForTest(.checking)
        controller.dismiss()
        XCTAssertEqual(controller.state, .idle)
    }

    func testShouldApplyCheckResultGenerationGuard() {
        XCTAssertTrue(AppUpdateController.shouldApplyCheckResult(
            generation: 3, currentGeneration: 3, isCancelled: false))
        XCTAssertFalse(AppUpdateController.shouldApplyCheckResult(
            generation: 3, currentGeneration: 4, isCancelled: false))
        XCTAssertFalse(AppUpdateController.shouldApplyCheckResult(
            generation: 3, currentGeneration: 3, isCancelled: true))
        XCTAssertFalse(AppUpdateController.shouldApplyCheckResult(
            generation: 3, currentGeneration: 4, isCancelled: true))
    }

    func testCheckerCancellationIsNotInvalid() {
        XCTAssertEqual(
            AppUpdateChecker.result(for: CancellationError()),
            .cancelled)
        XCTAssertEqual(
            AppUpdateChecker.result(for: URLError(.cancelled)),
            .cancelled)
        XCTAssertEqual(
            AppUpdateChecker.result(
                for: URLError(.notConnectedToInternet)),
            .invalid)
    }
}

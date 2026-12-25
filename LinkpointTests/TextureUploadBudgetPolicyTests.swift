// XCTest goldens for TextureUploadBudgetPolicy.swift
// (mirror cycle 525, Android PR #359 nanoClock slice
// f043f78e). UNVERIFIED-ON-APPLE: no Xcode on this VM;
// goldens cross-checked by python replica.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class TextureUploadBudgetPolicyTests: XCTestCase {
    /// Mutable fake monotonic clock, shared coordinator/budget.
    private final class FakeClock {
        var nowNanos: Int64 = 1_000_000_000
        func read() -> Int64 { nowNanos }
    }

    func testDefaultsMatchAndroid() {
        XCTAssertEqual(TextureUploadBudget.defaultMaxUploadsPerFrame, 8)
        XCTAssertEqual(
            TextureUploadBudget.defaultMaxPreloadUploadsPerFrame, 4
        )
        XCTAssertEqual(
            TextureUploadBudget.defaultMaxBytesPerFrame, 4 * 1024 * 1024
        )
        XCTAssertEqual(TextureUploadBudget.defaultMaxTimeBudgetNs, 4_000_000)
    }

    func testFirstUploadAlwaysAdmittedOversize() {
        let clock = FakeClock()
        let budget = TextureUploadBudget(nanoClock: clock.read)
        budget.beginFrame()
        XCTAssertTrue(budget.canUpload(estimatedBytes: Int64.max / 2))
    }

    func testSlowBackendDefersSecondThenNextFrameReadmits() {
        // Android coordinator test parity: advance past the
        // time budget, second texture defers, admission
        // returns after the next beginFrameBudget.
        let clock = FakeClock()
        let coordinator = TextureUploadFrameCoordinator(
            nanoClock: clock.read
        )
        coordinator.beginFrameBudget()
        XCTAssertTrue(
            coordinator.canAcceptForegroundUpload(estimatedBytes: 1024)
        )
        coordinator.budget.recordUpload(estimatedBytes: 1024)
        clock.nowNanos +=
            TextureUploadBudget.defaultMaxTimeBudgetNs + 1
        XCTAssertFalse(
            coordinator.canAcceptForegroundUpload(estimatedBytes: 1024)
        )
        coordinator.budget.markDeferred()
        XCTAssertTrue(coordinator.budget.deferredThisFrame)
        coordinator.beginFrameBudget()
        XCTAssertTrue(
            coordinator.canAcceptForegroundUpload(estimatedBytes: 1024)
        )
        XCTAssertFalse(coordinator.budget.deferredThisFrame)
    }

    func testCountCapEnforced() {
        let clock = FakeClock()
        let budget = TextureUploadBudget(nanoClock: clock.read)
        budget.beginFrame(
            timeBudgetNs: 0, maxUploads: 2, maxPreloadUploads: 1,
            maxBytes: 1024 * 1024, nowNanos: clock.nowNanos
        )
        budget.recordUpload(estimatedBytes: 1)
        XCTAssertTrue(budget.canUpload(estimatedBytes: 1))
        budget.recordUpload(estimatedBytes: 1)
        XCTAssertFalse(budget.canUpload(estimatedBytes: 1))
    }

    func testByteCapEnforcedAfterFirst() {
        let clock = FakeClock()
        let budget = TextureUploadBudget(nanoClock: clock.read)
        budget.beginFrame(
            timeBudgetNs: 0, maxUploads: 8, maxPreloadUploads: 4,
            maxBytes: 64 * 1024, nowNanos: clock.nowNanos
        )
        budget.recordUpload(estimatedBytes: 64 * 1024)
        XCTAssertFalse(budget.canUpload(estimatedBytes: 1))
        XCTAssertTrue(budget.canUpload(estimatedBytes: 0))
    }

    func testConfigureClamps() {
        let clock = FakeClock()
        let budget = TextureUploadBudget(nanoClock: clock.read)
        budget.beginFrame(
            timeBudgetNs: -5, maxUploads: 0, maxPreloadUploads: -1,
            maxBytes: 1, nowNanos: clock.nowNanos
        )
        // maxUploads clamped to 1: first admitted, second not.
        XCTAssertTrue(budget.canUpload(estimatedBytes: 1))
        budget.recordUpload(estimatedBytes: 1)
        XCTAssertFalse(budget.canUpload(estimatedBytes: 1))
        // maxPreload clamped to 0: preload never admitted.
        XCTAssertFalse(budget.canPreload(estimatedBytes: 1))
    }

    func testPreloadAntiStarvationAndCap() {
        let clock = FakeClock()
        let budget = TextureUploadBudget(nanoClock: clock.read)
        budget.beginFrame()
        XCTAssertTrue(budget.canPreload(estimatedBytes: Int64.max / 2))
        budget.recordUpload(estimatedBytes: 1024)
        budget.recordUpload(estimatedBytes: 1024)
        budget.recordUpload(estimatedBytes: 1024)
        budget.recordUpload(estimatedBytes: 1024)
        XCTAssertFalse(budget.canPreload(estimatedBytes: 1))
    }

    func testRegressingClockGuarded() {
        let clock = FakeClock()
        let budget = TextureUploadBudget(nanoClock: clock.read)
        budget.beginFrame()
        budget.recordUpload(estimatedBytes: 1024)
        clock.nowNanos -= 10_000_000
        XCTAssertEqual(budget.elapsedFrameNanos(), 0)
        // Zero elapsed is within budget, but the frame
        // start never rewound: returning to the original
        // reading still measures from the true start.
        clock.nowNanos += 10_000_000
        clock.nowNanos += TextureUploadBudget.defaultMaxTimeBudgetNs
        XCTAssertFalse(budget.canUpload(estimatedBytes: 1024))
    }

    func testElapsedUsesInjectedClock() {
        let clock = FakeClock()
        let budget = TextureUploadBudget(nanoClock: clock.read)
        budget.beginFrame()
        clock.nowNanos += 123_456
        XCTAssertEqual(budget.elapsedFrameNanos(), 123_456)
    }

    func testHostileEstimateDoesNotTrapOrOverflow() {
        let clock = FakeClock()
        let budget = TextureUploadBudget(nanoClock: clock.read)
        budget.beginFrame()
        budget.recordUpload(estimatedBytes: Int64.max)
        XCTAssertEqual(budget.bytesUploadedThisFrame, Int64.max)
        XCTAssertFalse(budget.canUpload(estimatedBytes: Int64.max))
        budget.recordUpload(estimatedBytes: -1)
        XCTAssertEqual(budget.bytesUploadedThisFrame, Int64.max)
    }

    func testSceneInactiveClosesAdmission() {
        let clock = FakeClock()
        let budget = TextureUploadBudget(nanoClock: clock.read)
        budget.beginFrame()
        budget.isSceneActive = false
        XCTAssertFalse(budget.canUpload(estimatedBytes: 1))
        XCTAssertFalse(budget.canPreload(estimatedBytes: 1))
        budget.isSceneActive = true
        budget.beginFrame()
        XCTAssertTrue(budget.canUpload(estimatedBytes: 1))
    }

    func testZeroTimeBudgetDisablesTimeGate() {
        let clock = FakeClock()
        let budget = TextureUploadBudget(
            maxTimeBudgetNs: 0, nanoClock: clock.read
        )
        budget.beginFrame()
        budget.recordUpload(estimatedBytes: 1024)
        clock.nowNanos += 60_000_000_000
        XCTAssertTrue(budget.canUpload(estimatedBytes: 1024))
    }
}

// Mirror cycle 1047: pending texture upload index
// (Android f2247af9 retained draw patching).
final class PendingTextureUploadIndex1047Tests: XCTestCase {
    private let baked = UUID(
        uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
    private let attachment = UUID(
        uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
    private let unrelated = UUID(
        uuidString: "CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC")!

    func testUploadOutsideSceneDrainNotifiesWaiters() {
        let index = PendingTextureUploadIndex()
        index.record(textureId: baked, localId: 10)
        index.record(textureId: attachment, localId: 11)
        XCTAssertTrue(index.isNotEmpty)
        XCTAssertEqual(index.trackedTextureCount, 2)
        // Another pass uploads baked; unrelated too.
        index.recordUploadedTexture(baked)
        index.recordUploadedTexture(unrelated)
        var affected: Set<Int64> = []
        XCTAssertTrue(
            index.collectRecordedUploads(into: &affected))
        XCTAssertEqual(affected, [10])
        // Consumed once: no repeat notification.
        affected.removeAll()
        XCTAssertFalse(
            index.collectRecordedUploads(into: &affected))
        XCTAssertTrue(affected.isEmpty)
        // Pending entries survive collect until cleared.
        XCTAssertEqual(index.trackedTextureCount, 2)
    }

    func testCollectAffectedAndClearObject() {
        let index = PendingTextureUploadIndex()
        index.record(textureId: baked, localId: 10)
        index.record(textureId: baked, localId: 12)
        index.record(textureId: attachment, localId: 12)
        var affected: Set<Int64> = []
        XCTAssertTrue(index.collectAffectedObjects(
            uploadedIds: [baked, unrelated],
            into: &affected))
        XCTAssertEqual(affected, [10, 12])
        XCTAssertFalse(index.collectAffectedObjects(
            uploadedIds: [], into: &affected))
        index.clearObject(12)
        XCTAssertEqual(index.trackedTextureCount, 1)
        affected.removeAll()
        XCTAssertTrue(index.collectAffectedObjects(
            uploadedIds: [baked], into: &affected))
        XCTAssertEqual(affected, [10])
        index.clearObject(999)
        XCTAssertEqual(index.trackedTextureCount, 1)
    }

    func testClearResetsRecordedNotifications() {
        let index = PendingTextureUploadIndex()
        index.record(textureId: baked, localId: 10)
        index.recordUploadedTexture(baked)
        index.clear()
        XCTAssertFalse(index.isNotEmpty)
        var affected: Set<Int64> = []
        XCTAssertFalse(
            index.collectRecordedUploads(into: &affected))
        // Upload after clear is unrelated: not remembered.
        index.recordUploadedTexture(baked)
        XCTAssertFalse(
            index.collectRecordedUploads(into: &affected))
    }
}

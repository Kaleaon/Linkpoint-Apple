// Mirror cycle 736 (iOS): XCTest for the UI-sound cache
// publish policy (Android LocalUiSounds contract B).
// UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class UiSoundCachePublishPolicyTests: XCTestCase {
    private final class FakePool {}

    private func publishSteps(
        _ decision: UiSoundCachePublishDecision,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> (steps: [UiSoundCachePublishStep], generation: Int) {
        guard case let .publish(steps, generation) = decision else {
            XCTFail("expected publish, got \(decision)", file: file, line: line)
            return ([], -1)
        }
        return (steps, generation)
    }

    func testFirstPublishPrunesInsideLockAfterSynthesis() {
        var policy = UiSoundCachePublishPolicy()
        let (steps, generation) = publishSteps(policy.planPublish(
            effectKey: "click", cancelledBeforeLock: false,
            tempUniqueName: "click.tmp-1"
        ))
        XCTAssertEqual(generation, 1)
        XCTAssertEqual(steps, [
            .synthesizeOutsideLock,
            .acquirePublishLock,
            .pruneOnce,
            .writeTemp(uniqueName: "click.tmp-1"),
            .renamePublish,
            .releasePublishLock,
        ])
        XCTAssertTrue(
            UiSoundCachePublishPolicy.stepsHonourAtomicity(steps)
        )
    }

    func testLaterPublishesSkipPruneButKeepAtomicSection() {
        var policy = UiSoundCachePublishPolicy()
        _ = policy.planPublish(
            effectKey: "click", cancelledBeforeLock: false,
            tempUniqueName: "click.tmp-1"
        )
        let (steps, generation) = publishSteps(policy.planPublish(
            effectKey: "ding", cancelledBeforeLock: false,
            tempUniqueName: "ding.tmp-2"
        ))
        XCTAssertEqual(generation, 2)
        XCTAssertFalse(steps.contains(.pruneOnce))
        XCTAssertTrue(
            UiSoundCachePublishPolicy.stepsHonourAtomicity(steps)
        )
    }

    func testCancelledBeforeLockAbandonsWithoutConsumingPrune() {
        var policy = UiSoundCachePublishPolicy()
        XCTAssertEqual(
            policy.planPublish(
                effectKey: "click", cancelledBeforeLock: true,
                tempUniqueName: "click.tmp-1"
            ),
            .abandoned(.cancelledBeforeLock)
        )
        XCTAssertFalse(policy.prunePlanned)
        XCTAssertEqual(policy.generation, 0)
        let (steps, _) = publishSteps(policy.planPublish(
            effectKey: "click", cancelledBeforeLock: false,
            tempUniqueName: "click.tmp-2"
        ))
        XCTAssertTrue(steps.contains(.pruneOnce))
    }

    func testConcurrentSameEffectPublishesBothProceed() {
        var policy = UiSoundCachePublishPolicy()
        let first = publishSteps(policy.planPublish(
            effectKey: "click", cancelledBeforeLock: false,
            tempUniqueName: "click.tmp-a"
        ))
        let second = publishSteps(policy.planPublish(
            effectKey: "click", cancelledBeforeLock: false,
            tempUniqueName: "click.tmp-b"
        ))
        // Last atomic rename wins; neither is suppressed and
        // temp names never collide.
        XCTAssertEqual(first.generation, 1)
        XCTAssertEqual(second.generation, 2)
        XCTAssertNotEqual(first.steps, second.steps)
    }

    func testDuplicateReleaseIdentityGuard() {
        let chosen = FakePool()
        let other = FakePool()
        XCTAssertFalse(UiSoundCachePublishPolicy.shouldReleaseDuplicate(
            chosen: chosen, duplicate: chosen
        ))
        XCTAssertTrue(UiSoundCachePublishPolicy.shouldReleaseDuplicate(
            chosen: chosen, duplicate: other
        ))
        XCTAssertFalse(UiSoundCachePublishPolicy.shouldReleaseDuplicate(
            chosen: chosen, duplicate: nil
        ))
        XCTAssertTrue(UiSoundCachePublishPolicy.shouldReleaseDuplicate(
            chosen: nil, duplicate: other
        ))
    }

    func testAtomicityCheckerRejectsPruneOutsideLock() {
        XCTAssertFalse(UiSoundCachePublishPolicy.stepsHonourAtomicity([
            .synthesizeOutsideLock,
            .pruneOnce,
            .acquirePublishLock,
            .writeTemp(uniqueName: "x.tmp"),
            .renamePublish,
            .releasePublishLock,
        ]))
        XCTAssertFalse(UiSoundCachePublishPolicy.stepsHonourAtomicity([
            .acquirePublishLock,
            .synthesizeOutsideLock,
            .writeTemp(uniqueName: "x.tmp"),
            .renamePublish,
            .releasePublishLock,
        ]))
    }

    // MARK: - Host store (session 1499)

    private func makeStore() throws -> (UiSoundCacheStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "uisound-\(UUID().uuidString)", isDirectory: true
            )
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return (UiSoundCacheStore(directory: dir), dir)
    }

    func testStorePublishThenCachedURLReusesValidWav() throws {
        let (store, dir) = try makeStore()
        XCTAssertNil(store.cachedURL(effectKey: "IM Received"))
        let wav = UiSoundCacheStore.encodeMonoWav(pcm: [0, 1200, -1200, 0])
        let outcome = try store.publish(
            effectKey: "IM Received", wavData: wav
        )
        guard case let .published(url, generation) = outcome else {
            return XCTFail("expected published, got \(outcome)")
        }
        XCTAssertEqual(generation, 1)
        XCTAssertEqual(url.lastPathComponent, "im_received_v1.wav")
        XCTAssertEqual(url.deletingLastPathComponent().path, dir.path)
        XCTAssertEqual(store.cachedURL(effectKey: "im received"), url)
        XCTAssertEqual(try Data(contentsOf: url), wav)
        XCTAssertEqual(store.totalBytes(), Int64(wav.count))
    }

    func testStorePruneOnceRemovesStaleTempAndInvalidWavs() throws {
        let (store, dir) = try makeStore()
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true
        )
        let valid = UiSoundCacheStore.encodeMonoWav(pcm: [1, 2, 3])
        try valid.write(to: dir.appendingPathComponent("keep_v1.wav"))
        try Data("junk".utf8).write(
            to: dir.appendingPathComponent("old_v0.wav")
        )
        try Data("junk".utf8).write(
            to: dir.appendingPathComponent("broken_v1.wav")
        )
        try Data("junk".utf8).write(
            to: dir.appendingPathComponent("click_v1.wav.123.tmp")
        )
        try Data("keep".utf8).write(
            to: dir.appendingPathComponent("notes.txt")
        )
        _ = try store.publish(effectKey: "click", wavData: valid)
        let names = try FileManager.default
            .contentsOfDirectory(atPath: dir.path).sorted()
        XCTAssertEqual(names, ["click_v1.wav", "keep_v1.wav", "notes.txt"])
        // Second publish does not prune again.
        try Data("junk".utf8).write(
            to: dir.appendingPathComponent("late.tmp")
        )
        _ = try store.publish(effectKey: "ding", wavData: valid)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent("late.tmp").path
        ))
    }

    func testStoreCancelledPublishLeavesCacheUntouched() throws {
        let (store, dir) = try makeStore()
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true
        )
        try Data("junk".utf8).write(
            to: dir.appendingPathComponent("stale.tmp")
        )
        let wav = UiSoundCacheStore.encodeMonoWav(pcm: [7])
        XCTAssertEqual(
            try store.publish(
                effectKey: "click", wavData: wav,
                cancelledBeforeLock: true
            ),
            .abandoned
        )
        XCTAssertNil(store.cachedURL(effectKey: "click"))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent("stale.tmp").path
        ))
        // Prune was not consumed: the real publish prunes.
        _ = try store.publish(effectKey: "click", wavData: wav)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent("stale.tmp").path
        ))
    }

    func testStoreOverwriteLastRenameWinsAndClear() throws {
        let (store, _) = try makeStore()
        let first = UiSoundCacheStore.encodeMonoWav(pcm: [1])
        let second = UiSoundCacheStore.encodeMonoWav(pcm: [2, 3])
        _ = try store.publish(effectKey: "click", wavData: first)
        let outcome = try store.publish(
            effectKey: "click", wavData: second
        )
        guard case let .published(url, generation) = outcome else {
            return XCTFail("expected published, got \(outcome)")
        }
        XCTAssertEqual(generation, 2)
        XCTAssertEqual(try Data(contentsOf: url), second)
        try store.clear()
        XCTAssertNil(store.cachedURL(effectKey: "click"))
        XCTAssertEqual(store.totalBytes(), 0)
    }

    func testStoreInvalidKeyAndWavValidation() throws {
        let (store, _) = try makeStore()
        XCTAssertEqual(
            try store.publish(
                effectKey: "!!!", wavData: Data()
            ),
            .invalidEffectKey
        )
        XCTAssertNil(UiSoundCacheStore.fileName(effectKey: "  "))
        XCTAssertEqual(
            UiSoundCacheStore.fileName(effectKey: "Teleport!"),
            "teleport_v1.wav"
        )
        let wav = UiSoundCacheStore.encodeMonoWav(pcm: [0, 42])
        XCTAssertTrue(UiSoundCacheStore.isValidMonoWavHeader(
            wav, fileLength: Int64(wav.count)
        ))
        var truncated = wav
        truncated.removeLast()
        XCTAssertFalse(UiSoundCacheStore.isValidMonoWavHeader(
            truncated, fileLength: Int64(truncated.count)
        ))
        var wrongRate = [UInt8](wav)
        wrongRate[24] = 0x45
        XCTAssertFalse(UiSoundCacheStore.isValidMonoWavHeader(
            Data(wrongRate), fileLength: Int64(wav.count)
        ))
    }
}

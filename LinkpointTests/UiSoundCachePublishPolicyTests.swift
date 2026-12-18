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
}

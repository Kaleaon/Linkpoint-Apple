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

    // MARK: - Effect synthesiser + gate (session 1500)

    func testEffectVocabularyMatchesAndroid() {
        XCTAssertEqual(UiSoundEffect.allCases.count, 11)
        XCTAssertEqual(
            UiSoundEffect.allCases.map(\.cacheKey),
            [
                "im_received", "chat_message", "group_notice",
                "offer_received", "payment",
                "inventory_unpacked", "teleport",
                "snapshot_shutter", "friend_online", "alert",
                "keyword_alert",
            ]
        )
        XCTAssertEqual(UiSoundEffect.imReceived.category, .imAndGroups)
        XCTAssertEqual(UiSoundEffect.chatMessage.category, .chat)
        XCTAssertEqual(
            UiSoundEffect.snapshotShutter.category, .cameraAndUi
        )
        XCTAssertEqual(UiSoundEffect.teleport.durationMs, 420)
        XCTAssertEqual(UiSoundEffect.teleport.cooldownMs, 300)
        XCTAssertEqual(UiSoundEffect.chatMessage.cooldownMs, 150)
    }

    func testSynthesizedFrameCountsAndPeaks() {
        let expectedFrames: [UiSoundEffect: Int] = [
            .imReceived: 12789, .chatMessage: 1984,
            .groupNotice: 11466, .offerReceived: 12348,
            .payment: 9040, .inventoryUnpacked: 14994,
            .teleport: 18522, .snapshotShutter: 3307,
            .friendOnline: 10143, .alert: 7056,
            .keywordAlert: 10584,
        ]
        for effect in UiSoundEffect.allCases {
            let pcm = UiSoundSynthesizer.synthesize(effect)
            XCTAssertEqual(
                pcm.count, expectedFrames[effect],
                "\(effect.cacheKey) frames"
            )
            let peak = pcm.map { abs(Int($0)) }.max() ?? 0
            XCTAssertGreaterThan(peak, 1000, effect.cacheKey)
            XCTAssertLessThanOrEqual(peak, 32767, effect.cacheKey)
            // Deterministic: same effect, same bytes.
            XCTAssertEqual(
                pcm, UiSoundSynthesizer.synthesize(effect)
            )
            let wav = UiSoundSynthesizer.wavData(effect)
            XCTAssertTrue(UiSoundCacheStore.isValidMonoWavHeader(
                wav, fileLength: Int64(wav.count)
            ))
        }
    }

    func testStoreURLSynthesisesOnceThenReuses() throws {
        let (store, _) = try makeStore()
        let first = try store.url(for: .imReceived)
        XCTAssertEqual(first?.lastPathComponent, "im_received_v1.wav")
        let bytes = try Data(contentsOf: XCTUnwrap(first))
        XCTAssertEqual(bytes, UiSoundSynthesizer.wavData(.imReceived))
        XCTAssertEqual(try store.url(for: .imReceived), first)
        XCTAssertEqual(store.totalBytes(), Int64(bytes.count))
    }

    func testEffectGateCooldownAndSettings() {
        var gate = UiSoundEffectGate()
        var settings = SoundAudioSettings.default
        XCTAssertTrue(gate.shouldPlay(
            .imReceived, nowMs: 1000, settings: settings
        ))
        // Inside the 200 ms cooldown, and a backwards clock.
        XCTAssertFalse(gate.shouldPlay(
            .imReceived, nowMs: 1150, settings: settings
        ))
        XCTAssertFalse(gate.shouldPlay(
            .imReceived, nowMs: 900, settings: settings
        ))
        // A different effect is not cooled down.
        XCTAssertTrue(gate.shouldPlay(
            .alert, nowMs: 1150, settings: settings
        ))
        XCTAssertTrue(gate.shouldPlay(
            .imReceived, nowMs: 1200, settings: settings
        ))
        // UI sounds off silences; master mute does not.
        settings.uiSoundsOn = false
        XCTAssertFalse(gate.shouldPlay(
            .teleport, nowMs: 5000, settings: settings
        ))
        settings.uiSoundsOn = true
        settings.mainMuted = true
        XCTAssertTrue(gate.shouldPlay(
            .teleport, nowMs: 5000, settings: settings
        ))
        // Inaudible UI volume silences.
        settings.uiVolume = 0
        XCTAssertFalse(gate.shouldPlay(
            .payment, nowMs: 9000, settings: settings
        ))
    }

    func testEffectGateEveryEffectIsolatedAtSameInstant() {
        // Mirror cycle 746 (Android 4d898205): the Android
        // concurrent test coupled 11 effects into 7 shared
        // cooldown buckets, so a delayed worker was
        // cooldown-rejected by a bucket-mate. The iOS gate
        // is per-effect by construction; pin that every
        // effect is accepted at the same instant, and each
        // is then cooled down only against itself.
        var gate = UiSoundEffectGate()
        let settings = SoundAudioSettings.default
        XCTAssertEqual(UiSoundEffect.allCases.count, 11)
        for effect in UiSoundEffect.allCases {
            XCTAssertTrue(gate.shouldPlay(
                effect, nowMs: 1000, settings: settings
            ))
        }
        for effect in UiSoundEffect.allCases {
            XCTAssertFalse(gate.shouldPlay(
                effect, nowMs: 1001, settings: settings
            ))
        }
    }

    func testPlayerPoolEvictsOldestAndIgnoresStaleRelease() {
        var pool = UiSoundPlayerPoolPolicy(capacity: 2)
        let first = pool.acquire(.chatMessage, nowMs: 100)
        let second = pool.acquire(.alert, nowMs: 200)
        XCTAssertEqual(first.slot, 0)
        XCTAssertEqual(second.slot, 1)
        XCTAssertNil(first.evicted)
        XCTAssertEqual(pool.activeCount, 2)
        // Full pool: oldest-started slot is evicted.
        let third = pool.acquire(.teleport, nowMs: 300)
        XCTAssertEqual(third.slot, 0)
        XCTAssertEqual(third.evicted, .chatMessage)
        // The evicted player's late finish frees nothing.
        XCTAssertFalse(pool.release(
            slot: first.slot, generation: first.generation
        ))
        XCTAssertEqual(pool.activeCount, 2)
        // The current occupant's finish frees its slot,
        // and the next cue reuses the lowest free slot.
        XCTAssertTrue(pool.release(
            slot: third.slot, generation: third.generation
        ))
        let fourth = pool.acquire(.payment, nowMs: 400)
        XCTAssertEqual(fourth.slot, 0)
        XCTAssertNil(fourth.evicted)
    }

    func testPlayerPoolCapacityFloorAndStopAll() {
        var pool = UiSoundPlayerPoolPolicy(capacity: 0)
        XCTAssertEqual(pool.capacity, 1)
        let only = pool.acquire(.alert, nowMs: 0)
        let next = pool.acquire(.imReceived, nowMs: 10)
        XCTAssertEqual(next.slot, only.slot)
        XCTAssertEqual(next.evicted, .alert)
        pool.stopAll()
        XCTAssertEqual(pool.activeCount, 0)
        XCTAssertFalse(pool.release(
            slot: next.slot, generation: next.generation
        ))
        // Out-of-range release is a no-op, never a trap.
        XCTAssertFalse(pool.release(slot: 99, generation: 1))
    }

    // MARK: - Host entry gate (session 1501)

    func testEffectPlayerGatedOffStaysSilent() throws {
        #if canImport(AVFoundation)
            let (store, _) = try makeStore()
            let player = UiSoundPlayer(store: store)
            var settings = SoundAudioSettings.default
            settings.uiSoundsOn = false
            XCTAssertFalse(player.play(
                .imReceived, settings: settings, nowMs: 1000
            ))
            settings.uiSoundsOn = true
            settings.uiVolume = 0
            XCTAssertFalse(player.play(
                .alert, settings: settings, nowMs: 2000
            ))
            // Nothing was synthesised or published for a
            // gated-off cue: the gate runs before the store.
            XCTAssertEqual(store.totalBytes(), 0)
            player.stopAll()
        #endif
    }

    // MARK: - Event cue call-site policy (session 1503)

    func testEventCuePolicyChatAndOffer() {
        // New incoming chat/IM cues; own words, history
        // replay, RLVa suppression and system lines do not.
        XCTAssertEqual(UiSoundEventCuePolicy.effect(
            forChat: .local, outgoing: false,
            history: false, suppressed: false
        ), .chatMessage)
        XCTAssertEqual(UiSoundEventCuePolicy.effect(
            forChat: .objectIm, outgoing: false,
            history: false, suppressed: false
        ), .chatMessage)
        XCTAssertEqual(UiSoundEventCuePolicy.effect(
            forChat: .im, outgoing: false,
            history: false, suppressed: false
        ), .imReceived)
        for event in [UiSoundChatEvent.local, .im] {
            XCTAssertNil(UiSoundEventCuePolicy.effect(
                forChat: event, outgoing: true,
                history: false, suppressed: false
            ))
            XCTAssertNil(UiSoundEventCuePolicy.effect(
                forChat: event, outgoing: false,
                history: true, suppressed: false
            ))
            XCTAssertNil(UiSoundEventCuePolicy.effect(
                forChat: event, outgoing: false,
                history: false, suppressed: true
            ))
        }
        XCTAssertNil(UiSoundEventCuePolicy.effect(
            forChat: .system, outgoing: false,
            history: false, suppressed: false
        ))
        // Offers: only a newly surfaced offer after the
        // silent first-emission seed cues, and only once.
        XCTAssertNil(UiSoundEventCuePolicy.effectForNewOffer(
            isFirstEmission: true, alreadySeen: false
        ))
        XCTAssertNil(UiSoundEventCuePolicy.effectForNewOffer(
            isFirstEmission: false, alreadySeen: true
        ))
        XCTAssertEqual(UiSoundEventCuePolicy.effectForNewOffer(
            isFirstEmission: false, alreadySeen: false
        ), .offerReceived)
    }

    // MARK: - Friend/teleport cue policy (session 1504)

    func testEventCuePolicyFriendOnlineAndTeleport() {
        // Only known offline -> known online cues.
        XCTAssertEqual(UiSoundEventCuePolicy
            .effectForFriendOnline(
                previousOnline: false, currentOnline: true
            ), .friendOnline)
        for (previous, current) in [
            (Bool?.none, Bool?.some(true)),
            (.some(true), .some(true)),
            (.some(false), .some(false)),
            (.some(true), .some(false)),
            (.some(false), .none),
            (.none, .none),
        ] {
            XCTAssertNil(UiSoundEventCuePolicy
                .effectForFriendOnline(
                    previousOnline: previous,
                    currentOnline: current
                ))
        }
        // Only entering completed from a known
        // non-completed phase cues.
        XCTAssertEqual(UiSoundEventCuePolicy
            .effectForTeleportCompletion(
                previousWasCompleted: false,
                isCompleted: true
            ), .teleport)
        for (previous, completed) in [
            (Bool?.none, true),
            (.some(true), true),
            (.some(false), false),
            (.some(true), false),
            (.none, false),
        ] {
            XCTAssertNil(UiSoundEventCuePolicy
                .effectForTeleportCompletion(
                    previousWasCompleted: previous,
                    isCompleted: completed
                ))
        }
    }

    // MARK: - Payment cue policy (session 1505)

    func testEventCuePolicyPayment() {
        // A newly recorded successful non-zero
        // transaction cues, either direction (the
        // policy takes no direction input).
        XCTAssertEqual(UiSoundEventCuePolicy
            .effectForNewPayment(
                isFirstEmission: false,
                alreadySeen: false,
                success: true,
                amount: 250
            ), .payment)
        XCTAssertEqual(UiSoundEventCuePolicy
            .effectForNewPayment(
                isFirstEmission: false,
                alreadySeen: false,
                success: true,
                amount: -250
            ), .payment)
        // Login backlog seed, already-seen rows,
        // failed transfers and zero-amount rows
        // stay silent.
        for (first, seen, success, amount) in [
            (true, false, true, 250),
            (false, true, true, 250),
            (false, false, false, 250),
            (false, false, true, 0),
        ] {
            XCTAssertNil(UiSoundEventCuePolicy
                .effectForNewPayment(
                    isFirstEmission: first,
                    alreadySeen: seen,
                    success: success,
                    amount: amount
                ))
        }
    }

    // MARK: - Group-notice cue policy (session 1506)

    func testEventCuePolicyGroupNotice() {
        let now: Int64 = 1_800_000_000
        // A newly appearing fresh notice cues, at
        // the freshness boundary and inside the
        // future clock-skew allowance.
        for timestamp in [now - 60, now - 900, now + 300] {
            XCTAssertEqual(UiSoundEventCuePolicy
                .effectForNewGroupNotice(
                    isFirstEmission: false,
                    alreadySeen: false,
                    noticeTimestampSec: timestamp,
                    nowSec: now
                ), .groupNotice)
        }
        // Login seed, already-seen ids, fetched
        // backlog past the window, implausibly
        // future timestamps and missing timestamps
        // stay silent.
        for (first, seen, timestamp) in [
            (true, false, now - 60),
            (false, true, now - 60),
            (false, false, now - 901),
            (false, false, now - 86_400),
            (false, false, now + 301),
            (false, false, Int64(0)),
            (false, false, Int64(-1)),
        ] {
            XCTAssertNil(UiSoundEventCuePolicy
                .effectForNewGroupNotice(
                    isFirstEmission: first,
                    alreadySeen: seen,
                    noticeTimestampSec: timestamp,
                    nowSec: now
                ))
        }
    }

    // MARK: - Snapshot-shutter cue policy (session 1507)

    func testEventCuePolicySnapshotCapture() {
        // A captured frame cues the shutter; a
        // failed capture (empty preview) is silent.
        XCTAssertEqual(UiSoundEventCuePolicy
            .effectForSnapshotCapture(
                capturedFrame: true
            ), .snapshotShutter)
        XCTAssertNil(UiSoundEventCuePolicy
            .effectForSnapshotCapture(
                capturedFrame: false
            ))
    }

    // MARK: - Inventory-unpacked cue policy (session 1508)

    func testEventCuePolicyUnpackCompletion() {
        // Entering done cues; every other
        // transition (working steps, unconfirmed,
        // error, done re-observed) is silent.
        XCTAssertEqual(UiSoundEventCuePolicy
            .effectForUnpackCompletion(
                previousWasDone: false,
                isDone: true
            ), .inventoryUnpacked)
        for (wasDone, isDone) in [
            (false, false),
            (true, true),
            (true, false),
        ] {
            XCTAssertNil(UiSoundEventCuePolicy
                .effectForUnpackCompletion(
                    previousWasDone: wasDone,
                    isDone: isDone
                ))
        }
    }

    // MARK: - Alert cue policy (session 1509)

    func testEventCuePolicyAlertFeedback() {
        // Unmuted alert feedback cues .alert;
        // master mute silences it (the player UI
        // gate alone would not).
        XCTAssertEqual(UiSoundEventCuePolicy
            .effectForAlertFeedback(
                mainMuted: false
            ), .alert)
        XCTAssertNil(UiSoundEventCuePolicy
            .effectForAlertFeedback(
                mainMuted: true
            ))
    }

    // MARK: - Keyword alerts (session 1510)

    func testKeywordAlertParseAndCue() {
        XCTAssertEqual(
            KeywordAlertMatcher.parseKeywords(
                "  Kalea, music , , \n event\r\n"
                    + "MUSIC,\n  teleport  "
            ),
            ["Kalea", "music", "event", "teleport"]
        )
        XCTAssertTrue(KeywordAlertMatcher
            .parseKeywords("   , \n ,  ").isEmpty)
        XCTAssertTrue(KeywordAlertMatcher
            .parseKeywords("").isEmpty)
        XCTAssertEqual(
            KeywordHighlightStyle.fromKey(" Primary "),
            .primary
        )
        XCTAssertEqual(
            KeywordHighlightStyle.fromKey("bogus"),
            .amber
        )
        XCTAssertEqual(
            KeywordHighlightStyle.fromKey(nil), .amber
        )
        XCTAssertEqual(UiSoundEventCuePolicy
            .effectForKeywordMatch(matched: true),
            .keywordAlert)
        XCTAssertNil(UiSoundEventCuePolicy
            .effectForKeywordMatch(matched: false))
    }

    func testKeywordAlertMatching() {
        let matcher = KeywordAlertMatcher.compile(
            config: KeywordAlertConfig(
                enabled: true,
                rawKeywords: "event, music, teleport",
                includeAvatarName: false,
                wholeWordsOnly: true
            )
        )
        XCTAssertTrue(matcher.matches(
            "The EVENT! starts soon", scope: .localChat
        ))
        XCTAssertTrue(matcher.matches(
            "Live (Music) tonight", scope: .localChat
        ))
        XCTAssertFalse(matcher.matches(
            "Eventually we will arrive",
            scope: .localChat
        ))
        XCTAssertFalse(matcher.matches(
            "Musical chairs", scope: .localChat
        ))
        XCTAssertFalse(matcher.matches(
            "Teleporting now", scope: .localChat
        ))

        let substring = KeywordAlertMatcher.compile(
            config: KeywordAlertConfig(
                enabled: true,
                rawKeywords: "music, tele",
                includeAvatarName: false,
                wholeWordsOnly: false
            )
        )
        XCTAssertTrue(substring.matches(
            "Musical chairs", scope: .groupChat
        ))
        XCTAssertTrue(substring.matches(
            "Teleporting now", scope: .groupChat
        ))
    }

    func testKeywordAlertAvatarScopeAndSpans() {
        let avatar = KeywordAlertMatcher.compile(
            config: KeywordAlertConfig(
                enabled: true,
                rawKeywords: "",
                includeAvatarName: true,
                wholeWordsOnly: true
            ),
            avatarName: "Kalea Resident"
        )
        XCTAssertEqual(
            avatar.effectiveKeywords,
            ["Kalea Resident", "Kalea"]
        )
        XCTAssertTrue(avatar.matches(
            "Hey Kalea, are you here?",
            scope: .localChat
        ))
        XCTAssertTrue(avatar.matches(
            "Welcome Kalea Resident!",
            scope: .localChat
        ))
        XCTAssertFalse(avatar.matches(
            "Hey Kaleidoscope!", scope: .localChat
        ))

        var scopedConfig = KeywordAlertConfig(
            enabled: true,
            rawKeywords: "plaza",
            includeAvatarName: false
        )
        scopedConfig.watchPrivateIm = false
        scopedConfig.watchGroupChat = false
        let scoped = KeywordAlertMatcher.compile(
            config: scopedConfig
        )
        XCTAssertTrue(scoped.matches(
            "Meet at the plaza", scope: .localChat
        ))
        XCTAssertFalse(scoped.matches(
            "Meet at the plaza", scope: .privateIm
        ))
        XCTAssertFalse(scoped.matches(
            "Meet at the plaza", scope: .groupChat
        ))
        var disabledConfig = scopedConfig
        disabledConfig.enabled = false
        let disabled = KeywordAlertMatcher.compile(
            config: disabledConfig
        )
        XCTAssertFalse(disabled.matches(
            "Meet at the plaza", scope: .localChat
        ))
        XCTAssertTrue(disabled.findMatches(
            "Meet at the plaza", scope: .localChat
        ).isEmpty)
        XCTAssertEqual(disabled.findMatchesForPreview(
            "Meet at the plaza"
        ).count, 1)

        let escaped = KeywordAlertMatcher.compile(
            config: KeywordAlertConfig(
                enabled: true,
                rawKeywords:
                    "L$100, [VIP], live music, music",
                includeAvatarName: false,
                wholeWordsOnly: true
            )
        )
        XCTAssertTrue(escaped.matches(
            "Prize is L$100 today", scope: .localChat
        ))
        XCTAssertTrue(escaped.matches(
            "Welcome [VIP] guest", scope: .localChat
        ))
        XCTAssertFalse(escaped.matches(
            "Welcome VIP guest", scope: .localChat
        ))
        let spans = escaped.findMatches(
            "Hey, the live music and more music!",
            scope: .localChat
        )
        XCTAssertEqual(spans, [
            KeywordMatchSpan(
                start: 9, end: 19,
                matchedText: "live music"
            ),
            KeywordMatchSpan(
                start: 29, end: 34,
                matchedText: "music"
            ),
        ])
    }

    func testKeywordAlertSettingsStore() {
        let suite = "linkpoint.keywordAlerts.tests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer {
            defaults.removePersistentDomain(
                forName: suite
            )
        }
        // Empty store: Android Prefs defaults.
        XCTAssertEqual(
            KeywordAlertSettingsStore.load(
                defaults: defaults
            ),
            KeywordAlertConfig()
        )
        // Round-trip every field.
        var config = KeywordAlertConfig(
            enabled: true,
            rawKeywords: "plaza, live music",
            includeAvatarName: false,
            wholeWordsOnly: false,
            watchLocalChat: false,
            watchPrivateIm: true,
            watchGroupChat: false,
            highlightStyle: .tertiary
        )
        KeywordAlertSettingsStore.save(
            config, defaults: defaults
        )
        XCTAssertEqual(
            KeywordAlertSettingsStore.load(
                defaults: defaults
            ),
            config
        )
        // Unknown style key falls back to amber;
        // other fields survive.
        defaults.set(
            "bogus",
            forKey: "linkpoint.keywordAlerts.highlightStyle"
        )
        config.highlightStyle = .amber
        XCTAssertEqual(
            KeywordAlertSettingsStore.load(
                defaults: defaults
            ),
            config
        )
        // Mistyped values fall back per-field and
        // can never turn alerts on.
        defaults.set(
            "yes",
            forKey: "linkpoint.keywordAlerts.enabled"
        )
        defaults.set(
            42,
            forKey: "linkpoint.keywordAlerts.list"
        )
        let loaded = KeywordAlertSettingsStore.load(
            defaults: defaults
        )
        XCTAssertFalse(loaded.enabled)
        XCTAssertEqual(loaded.rawKeywords, "")
        XCTAssertFalse(loaded.includeAvatarName)
    }

    func testKeywordChatEntryCueDecision() {
        // Scope mapping: local chat, private vs group
        // IM; object IMs and system lines unwatched.
        XCTAssertEqual(
            UiSoundEventCuePolicy.keywordAlertScope(
                forChat: .local, isGroupSession: false
            ),
            .localChat
        )
        XCTAssertEqual(
            UiSoundEventCuePolicy.keywordAlertScope(
                forChat: .im, isGroupSession: false
            ),
            .privateIm
        )
        XCTAssertEqual(
            UiSoundEventCuePolicy.keywordAlertScope(
                forChat: .im, isGroupSession: true
            ),
            .groupChat
        )
        XCTAssertNil(
            UiSoundEventCuePolicy.keywordAlertScope(
                forChat: .objectIm, isGroupSession: false
            )
        )
        XCTAssertNil(
            UiSoundEventCuePolicy.keywordAlertScope(
                forChat: .system, isGroupSession: true
            )
        )
        // Entry decision: matched incoming live entry
        // cues; every exclusion silences it.
        XCTAssertEqual(
            UiSoundEventCuePolicy.effectForKeywordChatEntry(
                matched: true,
                outgoing: false,
                history: false,
                suppressed: false
            ),
            .keywordAlert
        )
        for (matched, outgoing, history, suppressed) in [
            (false, false, false, false),
            (true, true, false, false),
            (true, false, true, false),
            (true, false, false, true),
        ] {
            XCTAssertNil(
                UiSoundEventCuePolicy
                    .effectForKeywordChatEntry(
                        matched: matched,
                        outgoing: outgoing,
                        history: history,
                        suppressed: suppressed
                    )
            )
        }
    }

    func testKeywordPreviewSegments() {
        // Matcher spans drive the preview segmentation
        // (session 1513), even while alerts are off:
        // the preview is ungated by design.
        var config = KeywordAlertConfig()
        config.rawKeywords = "event"
        let matcher = KeywordAlertMatcher.compile(
            config: config,
            avatarName: nil
        )
        let sample = "the event tonight"
        let segments = KeywordAlertPreviewPolicy.segments(
            text: sample,
            spans: matcher.findMatchesForPreview(sample)
        )
        XCTAssertEqual(
            segments,
            [
                KeywordPreviewSegment(
                    text: "the ", isMatch: false
                ),
                KeywordPreviewSegment(
                    text: "event", isMatch: true
                ),
                KeywordPreviewSegment(
                    text: " tonight", isMatch: false
                ),
            ]
        )
        // No spans: one plain segment; empty text: none.
        XCTAssertEqual(
            KeywordAlertPreviewPolicy.segments(
                text: "plain", spans: []
            ),
            [KeywordPreviewSegment(
                text: "plain", isMatch: false
            )]
        )
        XCTAssertEqual(
            KeywordAlertPreviewPolicy.segments(
                text: "", spans: []
            ),
            []
        )
        // Overlapping and out-of-range spans are
        // sorted, clamped and trimmed, never slicing
        // out of bounds or double-rendering.
        XCTAssertEqual(
            KeywordAlertPreviewPolicy.segments(
                text: "abcdef",
                spans: [
                    KeywordMatchSpan(
                        start: 4, end: 99, matchedText: "ef"
                    ),
                    KeywordMatchSpan(
                        start: 1, end: 5, matchedText: "bcde"
                    ),
                    KeywordMatchSpan(
                        start: -3, end: 1, matchedText: "a"
                    ),
                ]
            ),
            [
                KeywordPreviewSegment(
                    text: "a", isMatch: true
                ),
                KeywordPreviewSegment(
                    text: "bcde", isMatch: true
                ),
                KeywordPreviewSegment(
                    text: "f", isMatch: true
                ),
            ]
        )
    }

    func testKeywordChatHighlightPolicy() {
        // Incoming, enabled, watched: spans drive the
        // transcript highlight + badge (session 1514).
        var config = KeywordAlertConfig()
        config.enabled = true
        config.rawKeywords = "event"
        let matcher = KeywordAlertMatcher.compile(
            config: config, avatarName: nil
        )
        let spans = KeywordChatHighlightPolicy.spans(
            matcher: matcher,
            scope: .privateIm,
            text: "the event tonight",
            outgoing: false
        )
        XCTAssertEqual(spans.map(\.matchedText), ["event"])
        // Your own words never alert you.
        XCTAssertTrue(
            KeywordChatHighlightPolicy.spans(
                matcher: matcher,
                scope: .privateIm,
                text: "the event tonight",
                outgoing: true
            ).isEmpty
        )
        // No matcher or no scope: plain rendering.
        XCTAssertTrue(
            KeywordChatHighlightPolicy.spans(
                matcher: nil,
                scope: .privateIm,
                text: "the event tonight",
                outgoing: false
            ).isEmpty
        )
        XCTAssertTrue(
            KeywordChatHighlightPolicy.spans(
                matcher: matcher,
                scope: nil,
                text: "the event tonight",
                outgoing: false
            ).isEmpty
        )
        // Disabled alerts and unwatched scopes stay
        // plain even with a matcher supplied.
        var disabled = config
        disabled.enabled = false
        XCTAssertTrue(
            KeywordChatHighlightPolicy.spans(
                matcher: KeywordAlertMatcher.compile(
                    config: disabled, avatarName: nil
                ),
                scope: .privateIm,
                text: "the event tonight",
                outgoing: false
            ).isEmpty
        )
        var unwatched = config
        unwatched.watchGroupChat = false
        XCTAssertTrue(
            KeywordChatHighlightPolicy.spans(
                matcher: KeywordAlertMatcher.compile(
                    config: unwatched, avatarName: nil
                ),
                scope: .groupChat,
                text: "the event tonight",
                outgoing: false
            ).isEmpty
        )
    }

    func testKeywordLocalChatHighlightPolicy() {
        // Genuine local lines match under .localChat
        // (session 1515).
        var config = KeywordAlertConfig()
        config.enabled = true
        config.rawKeywords = "event"
        let matcher = KeywordAlertMatcher.compile(
            config: config, avatarName: nil
        )
        XCTAssertEqual(
            KeywordChatHighlightPolicy.localChatSpans(
                matcher: matcher,
                text: "the event tonight",
                outgoing: false,
                isLocalKind: true
            ).map(\.matchedText),
            ["event"]
        )
        // Object IM and system lines in the same
        // transcript never alert.
        XCTAssertTrue(
            KeywordChatHighlightPolicy.localChatSpans(
                matcher: matcher,
                text: "the event tonight",
                outgoing: false,
                isLocalKind: false
            ).isEmpty
        )
        // Your own local words never alert you.
        XCTAssertTrue(
            KeywordChatHighlightPolicy.localChatSpans(
                matcher: matcher,
                text: "the event tonight",
                outgoing: true,
                isLocalKind: true
            ).isEmpty
        )
        // Unwatched local scope stays plain.
        var unwatched = config
        unwatched.watchLocalChat = false
        XCTAssertTrue(
            KeywordChatHighlightPolicy.localChatSpans(
                matcher: KeywordAlertMatcher.compile(
                    config: unwatched, avatarName: nil
                ),
                text: "the event tonight",
                outgoing: false,
                isLocalKind: true
            ).isEmpty
        )
    }
}

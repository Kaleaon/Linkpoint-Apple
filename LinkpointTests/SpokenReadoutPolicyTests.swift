import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SpokenReadoutPolicyTests: XCTestCase {
    // MARK: - Normalization & 240-Char Word-Boundary Truncation

    func testNormalizeCollapsesWhitespaceAndControlCharacters() {
        let raw = "  Hello\t\tworld\n\nfrom   Second Life!  "
        XCTAssertEqual(SpokenReadoutPolicy.normalize(raw), "Hello world from Second Life!")
    }

    func testTruncatePreservesShortTextAndBreaksAtWordBoundaryWithEllipsis() {
        let shortText = "Short message."
        XCTAssertEqual(SpokenReadoutPolicy.truncate(shortText), shortText)

        let repeated = Array(repeating: "linkpoint", count: 40).joined(separator: " ")
        let truncated = SpokenReadoutPolicy.truncate(
            repeated,
            maxChars: SpokenReadoutPolicy.defaultMaxUtteranceChars
        )
        XCTAssertLessThanOrEqual(truncated.count, SpokenReadoutPolicy.defaultMaxUtteranceChars)
        XCTAssertTrue(truncated.hasSuffix("…"))
        // Word boundary: should not end mid-word like "linkpo…"
        let withoutEllipsis = String(truncated.dropLast())
        XCTAssertTrue(withoutEllipsis.hasSuffix("linkpoint"))
    }

    // MARK: - Script Dialog, Radar Alert, RLVa & Privacy Shield

    func testFormatScriptDialogFormatsChoicesAndTextBox() {
        let dialog = SpokenReadoutPolicy.formatScriptDialog(
            objectName: "Security Orb",
            message: "Choose an action",
            visibleButtons: ["Allow", "Eject", "Cancel"],
            isTextBox: false
        )
        XCTAssertTrue(dialog.contains("Dialog from Security Orb."))
        XCTAssertTrue(dialog.contains("Choose an action."))
        XCTAssertTrue(dialog.contains("Choices: Allow, Eject, Cancel."))

        let textBox = SpokenReadoutPolicy.formatScriptDialog(
            objectName: "Tip Jar",
            message: "Enter your note",
            visibleButtons: [],
            isTextBox: true
        )
        XCTAssertTrue(textBox.contains("Dialog from Tip Jar."))
        XCTAssertTrue(textBox.contains("Text reply requested."))
    }

    func testFormatRadarAlertRespectsRlvaNamesAndLocation() {
        let event = RadarAlertEvent(
            residentId: UUID(),
            residentName: "Bob Resident",
            kind: .range(band: .chat, transition: .entered, distanceMetres: 18.2),
            timestampMs: 1_000
        )

        let full = SpokenReadoutPolicy.formatRadarAlert(
            event: event,
            canShowNames: true,
            canShowLocation: true
        )
        XCTAssertTrue(full.contains("Bob Resident"))
        XCTAssertTrue(full.contains("18 m"))

        let restricted = SpokenReadoutPolicy.formatRadarAlert(
            event: event,
            canShowNames: false,
            canShowLocation: false
        )
        XCTAssertFalse(restricted.contains("Bob Resident"))
        XCTAssertFalse(restricted.contains("18 m"))
        XCTAssertTrue(restricted.contains("Someone"))
        XCTAssertTrue(restricted.contains("nearby"))
    }

    func testRlvaCanShowNamesMasksSenderInQueue() {
        var queue = SpokenReadoutQueue()
        let senderId = UUID()
        let item = SpokenReadoutItem(
            channel: .localChat,
            priority: .low,
            rawText: "Meet me at the plaza.",
            senderId: senderId,
            senderName: "Alice Resident",
            enqueuedAtMs: 1_000
        )
        let context = openContext(canShowNames: false)
        XCTAssertTrue(queue.enqueue(item, context: context))
        let next = queue.popNextIfReady(nowMs: 1_100, context: context)
        XCTAssertEqual(next?.spokenText, "Someone: Meet me at the plaza.")
    }

    func testPrivacyShieldRedactsPublicChannelsAndSuppressesPrivateImAndKeywords() {
        var queue = SpokenReadoutQueue()
        let context = openContext(isPrivacyShieldActive: true, appLocale: Locale(identifier: "en"))

        let privateIm = SpokenReadoutItem(
            channel: .privateIm,
            priority: .high,
            rawText: "Secret password 1234",
            senderId: UUID(),
            senderName: "Alice",
            enqueuedAtMs: 1_000
        )
        XCTAssertFalse(queue.enqueue(privateIm, context: context))

        let keywordAlert = SpokenReadoutItem(
            channel: .localChat,
            priority: .high,
            rawText: "Secret keyword hit",
            senderId: UUID(),
            senderName: "Alice",
            isKeywordAlert: true,
            enqueuedAtMs: 1_100
        )
        XCTAssertFalse(queue.enqueue(keywordAlert, context: context))

        let localChat = SpokenReadoutItem(
            channel: .localChat,
            priority: .low,
            rawText: "Alice private message",
            senderId: UUID(),
            senderName: "Alice",
            enqueuedAtMs: 1_200
        )
        XCTAssertTrue(queue.enqueue(localChat, context: context))
        let popped = queue.popNextIfReady(nowMs: 1_300, context: context)
        XCTAssertEqual(popped?.redacted, true)
        XCTAssertEqual(
            popped?.spokenText,
            PrivacyShieldRedactedSpokenLabels.label(channel: .localChat, in: Locale(identifier: "en"))
        )
    }

    // MARK: - Queueing, Coalescing, Pruning, Eviction & Gating

    func testCoalescesSameSenderWithinFourSeconds() {
        var queue = SpokenReadoutQueue()
        let context = openContext()
        let senderId = UUID()

        let first = SpokenReadoutItem(
            channel: .localChat,
            priority: .low,
            rawText: "Hello",
            senderId: senderId,
            senderName: "Alice",
            enqueuedAtMs: 1_000
        )
        let second = SpokenReadoutItem(
            channel: .localChat,
            priority: .low,
            rawText: "Are you there?",
            senderId: senderId,
            senderName: "Alice",
            enqueuedAtMs: 4_500
        )

        XCTAssertTrue(queue.enqueue(first, context: context))
        XCTAssertTrue(queue.enqueue(second, context: context))
        XCTAssertEqual(queue.items.count, 1)

        let dequeued = queue.popNextIfReady(nowMs: 4_600, context: context)
        XCTAssertEqual(dequeued?.spokenText, "Alice: Hello. Are you there?")
    }

    func testDoesNotCoalesceOutsideFourSecondWindowOrDifferentSender() {
        var queue = SpokenReadoutQueue()
        let context = openContext()
        let alice = UUID()
        let bob = UUID()

        XCTAssertTrue(queue.enqueue(
            SpokenReadoutItem(
                channel: .localChat,
                priority: .low,
                rawText: "First",
                senderId: alice,
                senderName: "Alice",
                enqueuedAtMs: 1_000
            ),
            context: context
        ))
        XCTAssertTrue(queue.enqueue(
            SpokenReadoutItem(
                channel: .localChat,
                priority: .low,
                rawText: "Later",
                senderId: alice,
                senderName: "Alice",
                enqueuedAtMs: 6_000
            ),
            context: context
        ))
        XCTAssertTrue(queue.enqueue(
            SpokenReadoutItem(
                channel: .localChat,
                priority: .low,
                rawText: "Hi",
                senderId: bob,
                senderName: "Bob",
                enqueuedAtMs: 6_500
            ),
            context: context
        ))

        XCTAssertEqual(queue.items.count, 3)
    }

    func testPrunesStaleLowPriorityAfterFifteenSeconds() {
        var queue = SpokenReadoutQueue()
        let context = openContext()

        XCTAssertTrue(queue.enqueue(
            SpokenReadoutItem(
                channel: .localChat,
                priority: .low,
                rawText: "Old local chat",
                senderId: UUID(),
                senderName: "Alice",
                enqueuedAtMs: 1_000
            ),
            context: context
        ))
        XCTAssertTrue(queue.enqueue(
            SpokenReadoutItem(
                channel: .privateIm,
                priority: .high,
                rawText: "Urgent IM",
                senderId: UUID(),
                senderName: "Bob",
                enqueuedAtMs: 1_000
            ),
            context: context
        ))

        queue.pruneStaleLowPriority(nowMs: 17_000)
        XCTAssertEqual(queue.items.count, 1)
        XCTAssertEqual(queue.popNextIfReady(nowMs: 17_000, context: context)?.spokenText, "Bob: Urgent IM")
    }

    func testQueueEnforcesMaxDepthSixteenAndPrioritizesHighItems() {
        var queue = SpokenReadoutQueue()
        let context = openContext()

        for index in 0 ..< 20 {
            let item = SpokenReadoutItem(
                channel: .localChat,
                priority: .low,
                rawText: "Msg \(index)",
                senderId: UUID(),
                senderName: "User\(index)",
                enqueuedAtMs: Int64(index * 100)
            )
            _ = queue.enqueue(item, context: context)
        }

        XCTAssertEqual(queue.items.count, SpokenReadoutPolicy.defaultMaxQueueDepth)

        let urgent = SpokenReadoutItem(
            channel: .scriptDialogs,
            priority: .urgent,
            rawText: "Dialog from Door Script. Choose an option.",
            senderName: nil,
            enqueuedAtMs: 5_000
        )
        XCTAssertTrue(queue.enqueue(urgent, context: context))
        XCTAssertEqual(queue.items.count, SpokenReadoutPolicy.defaultMaxQueueDepth)
        let firstOut = queue.popNextIfReady(nowMs: 5_100, context: context)
        XCTAssertEqual(firstOut?.channel, .scriptDialogs)
        XCTAssertEqual(firstOut?.priority, .urgent)
    }

    func testGatingFiltersDndMutedSenderHeadsetVoiceDictationMuteAndChannel() {
        var queue = SpokenReadoutQueue()
        var settings = enabledSettings()
        settings.spokenReadoutHeadsetOnly = true
        settings.spokenReadoutGroupChat = false

        let senderId = UUID()
        let baseItem = SpokenReadoutItem(
            channel: .privateIm,
            priority: .high,
            rawText: "Hello",
            senderId: senderId,
            senderName: "Alice",
            enqueuedAtMs: 1_000
        )

        // DND blocks
        XCTAssertFalse(queue.enqueue(baseItem, context: openContext(settings: settings, isDoNotDisturb: true)))
        // Muted sender blocks
        XCTAssertFalse(queue.enqueue(baseItem, context: openContext(settings: settings, mutedIds: [senderId])))
        // Headset-only without headphones blocks
        XCTAssertFalse(queue.enqueue(baseItem, context: openContext(settings: settings, isHeadsetConnected: false)))
        // Active voice call blocks
        XCTAssertFalse(queue.enqueue(baseItem, context: openContext(settings: settings, isVoiceOrRingingActive: true)))

        // Disabled group chat channel blocks
        let groupItem = SpokenReadoutItem(
            channel: .groupChat,
            priority: .low,
            rawText: "Group hi",
            senderId: UUID(),
            senderName: "Bob",
            enqueuedAtMs: 2_000
        )
        XCTAssertFalse(queue.enqueue(groupItem, context: openContext(settings: settings)))

        // Dictation suppression blocks
        _ = queue.setDictationListening(true)
        XCTAssertFalse(queue.enqueue(baseItem, context: openContext(settings: settings)))
        _ = queue.setDictationListening(false)

        // Transient mute blocks
        _ = queue.setMuted(true)
        XCTAssertFalse(queue.enqueue(baseItem, context: openContext(settings: settings)))
        _ = queue.setMuted(false)

        XCTAssertEqual(queue.items.count, 0)

        // Allowed when headset is connected and all gates clear
        XCTAssertTrue(queue.enqueue(baseItem, context: openContext(settings: settings, isHeadsetConnected: true)))
        XCTAssertEqual(queue.items.count, 1)
    }

    func testMissingLanguageTagIsTrackedWhenVoiceUnavailable() {
        var queue = SpokenReadoutQueue()
        let context = openContext(appLocale: Locale(identifier: "en-US"))
        let item = SpokenReadoutItem(
            channel: .localChat,
            priority: .low,
            rawText: "Bonjour",
            senderId: UUID(),
            senderName: "Claire",
            enqueuedAtMs: 1_000,
            explicitLocaleTag: "fr-FR"
        )
        XCTAssertTrue(queue.enqueue(
            item,
            context: context,
            detectedLocaleTag: "fr",
            isLanguageSupported: { $0 == "en-US" }
        ))
        XCTAssertEqual(queue.lastMissingLocaleTag, "fr-FR")
        let next = queue.popNextIfReady(nowMs: 1_100, context: context)
        XCTAssertEqual(next?.localeTag, "en-US")
    }

    // MARK: - SoundAudioSettings Persistence & Clamping

    func testSoundAudioSettingsStorePersistsAndClampsAllNineSpokenReadoutFields() {
        let suiteName = "SpokenReadoutSettingsTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertFalse(initial.spokenReadoutEnabled)
        XCTAssertEqual(initial.spokenReadoutVolume, 0.85, accuracy: 0.0001)
        XCTAssertEqual(initial.spokenReadoutRate, 1.0, accuracy: 0.0001)
        XCTAssertTrue(initial.spokenReadoutHeadsetOnly)
        XCTAssertTrue(initial.spokenReadoutLocalChat)
        XCTAssertTrue(initial.spokenReadoutPrivateIm)
        XCTAssertFalse(initial.spokenReadoutGroupChat)
        XCTAssertTrue(initial.spokenReadoutRadarAlerts)
        XCTAssertTrue(initial.spokenReadoutScriptDialogs)

        var updated = initial
        updated.spokenReadoutEnabled = true
        updated.spokenReadoutVolume = 1.8 // clamps to 1.0
        updated.spokenReadoutRate = 3.2 // clamps to 2.0
        updated.spokenReadoutHeadsetOnly = false
        updated.spokenReadoutLocalChat = false
        updated.spokenReadoutPrivateIm = false
        updated.spokenReadoutGroupChat = true
        updated.spokenReadoutRadarAlerts = false
        updated.spokenReadoutScriptDialogs = false
        SoundAudioSettingsStore.save(updated, defaults: defaults)

        let reloaded = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertTrue(reloaded.spokenReadoutEnabled)
        XCTAssertEqual(reloaded.spokenReadoutVolume, 1.0, accuracy: 0.0001)
        XCTAssertEqual(reloaded.spokenReadoutRate, 2.0, accuracy: 0.0001)
        XCTAssertFalse(reloaded.spokenReadoutHeadsetOnly)
        XCTAssertFalse(reloaded.spokenReadoutLocalChat)
        XCTAssertFalse(reloaded.spokenReadoutPrivateIm)
        XCTAssertTrue(reloaded.spokenReadoutGroupChat)
        XCTAssertFalse(reloaded.spokenReadoutRadarAlerts)
        XCTAssertFalse(reloaded.spokenReadoutScriptDialogs)

        // Lower bound clamping
        var low = reloaded
        low.spokenReadoutVolume = -0.5
        low.spokenReadoutRate = 0.1
        SoundAudioSettingsStore.save(low, defaults: defaults)

        let reloadedLow = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertEqual(reloadedLow.spokenReadoutVolume, 0.0, accuracy: 0.0001)
        XCTAssertEqual(reloadedLow.spokenReadoutRate, 0.5, accuracy: 0.0001)
    }

    // MARK: - AudioFocusArbiter & AudioFocusCoordinatorCore Spoken-Audio Lane

    func testSpokenAudioDucksParcelMediaAtPointTwoAndRestoresOnEnd() {
        var arbiter = AudioFocusArbiter()
        _ = arbiter.setMediaWanted(true)

        let startActions = arbiter.requestSpokenAudio(owner: "spoken")
        XCTAssertEqual(startActions, [.activateSpokenAudioSession, .duckParcelStreams])
        XCTAssertTrue(arbiter.spokenAudioActive)
        XCTAssertEqual(arbiter.mediaState, .ducked)
        XCTAssertEqual(arbiter.mediaState.volumeScale, 0.2, accuracy: 0.0001)

        let endActions = arbiter.endSpokenAudio(owner: "spoken")
        XCTAssertEqual(endActions, [.activateMediaSession, .restoreParcelStreams])
        XCTAssertFalse(arbiter.spokenAudioActive)
        XCTAssertEqual(arbiter.mediaState, .gained)
        XCTAssertEqual(arbiter.mediaState.volumeScale, 1.0, accuracy: 0.0001)
    }

    func testSpokenAudioYieldsToVoiceAndCannotStartDuringActiveVoice() {
        var arbiter = AudioFocusArbiter()
        _ = arbiter.setMediaWanted(true)
        _ = arbiter.requestSpokenAudio(owner: "spoken")
        XCTAssertTrue(arbiter.spokenAudioActive)

        // Voice preempts spoken audio
        let voiceActions = arbiter.requestVoice(owner: "voice")
        XCTAssertEqual(voiceActions, [.activateVoiceSession, .duckParcelStreams])
        XCTAssertFalse(arbiter.spokenAudioActive)

        // Spoken audio cannot activate while voice owns focus
        let denied = arbiter.requestSpokenAudio(owner: "spoken")
        XCTAssertTrue(denied.isEmpty)
        XCTAssertFalse(arbiter.spokenAudioActive)
    }

    func testSpokenAudioSessionPolicyRespectsGuideline254() {
        let session = AudioFocusPolicy.spokenAudioSession
        XCTAssertEqual(session.category, "playback")
        XCTAssertEqual(session.mode, "spokenAudio")
        XCTAssertTrue(session.options.contains("duckOthers"))
        XCTAssertTrue(session.options.contains("interruptSpokenAudioAndMixWithOthers"))
        XCTAssertFalse(session.requiresBackgroundAudioMode)
    }

    func testCoordinatorPreemptsSpokenAudioOnVoice() {
        final class MockBackend: AudioSessionFocusBackend {
            var spokenActivations = 0
            func activateMediaSession() -> Bool { true }
            func activateVoiceSession(managedByCallKit: Bool) -> Bool { true }
            func activateSpokenAudioSession() -> Bool {
                spokenActivations += 1
                return true
            }
            func deactivateSessionNotifyOthers() {}
        }

        let backend = MockBackend()
        let coordinator = AudioFocusCoordinatorCore(backend: backend)
        var preemptCount = 0
        coordinator.onSpokenAudioPreempted = { preemptCount += 1 }

        XCTAssertTrue(coordinator.requestSpokenAudio())
        XCTAssertTrue(coordinator.spokenAudioActive)
        XCTAssertEqual(backend.spokenActivations, 1)

        _ = coordinator.requestVoice()
        XCTAssertFalse(coordinator.spokenAudioActive)
        XCTAssertEqual(preemptCount, 1)
    }

    // MARK: - Speech Rate Mapping

    func testSpeechRateMappingStaysWithinAppleBounds() {
        let slow = SpokenReadoutPolicy.mapSpeechRate(
            userMultiplier: 0.5,
            minimumRate: 0.0,
            defaultRate: 0.5,
            maximumRate: 1.0
        )
        let normal = SpokenReadoutPolicy.mapSpeechRate(
            userMultiplier: 1.0,
            minimumRate: 0.0,
            defaultRate: 0.5,
            maximumRate: 1.0
        )
        let fast = SpokenReadoutPolicy.mapSpeechRate(
            userMultiplier: 2.0,
            minimumRate: 0.0,
            defaultRate: 0.5,
            maximumRate: 1.0
        )

        XCTAssertEqual(slow, 0.0, accuracy: 0.0001)
        XCTAssertEqual(normal, 0.5, accuracy: 0.0001)
        XCTAssertEqual(fast, 1.0, accuracy: 0.0001)
    }

    // MARK: - Helpers

    private func enabledSettings() -> SoundAudioSettings {
        var settings = SoundAudioSettings.default
        settings.spokenReadoutEnabled = true
        settings.spokenReadoutHeadsetOnly = false
        return settings
    }

    private func openContext(
        settings: SoundAudioSettings? = nil,
        isDoNotDisturb: Bool = false,
        mutedIds: Set<UUID> = [],
        isHeadsetConnected: Bool = true,
        isVoiceOrRingingActive: Bool = false,
        isPrivacyShieldActive: Bool = false,
        canShowNames: Bool = true,
        canShowLocation: Bool = true,
        appLocale: Locale = Locale(identifier: "en")
    ) -> SpokenReadoutContext {
        SpokenReadoutContext(
            settings: settings ?? enabledSettings(),
            isDoNotDisturb: isDoNotDisturb,
            mutedIds: mutedIds,
            isHeadsetConnected: isHeadsetConnected,
            isVoiceOrRingingActive: isVoiceOrRingingActive,
            isPrivacyShieldActive: isPrivacyShieldActive,
            canShowNames: canShowNames,
            canShowLocation: canShowLocation,
            appLocale: appLocale
        )
    }
}

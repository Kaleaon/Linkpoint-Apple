// EventReminderStoreTests.swift — Pure-Swift unit tests for
// `EventReminderStore`, `ScheduledEventReminder`, `EventSlurlBuilder`,
// `EventCalendarPayload`, and `EventReminderNotificationCoordinator`.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class EventReminderStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "app.linkpoint.tests.event_reminders.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    // MARK: - Dual SLurl Generation & Coordinate Clamping

    func testDualSlurlBuilderFormatsHttpsAndSchemeSlurls() {
        let pair = EventSlurlBuilder.dualSlurlPair(
            region: "Sandbox Cordova",
            x: 128,
            y: 64,
            z: 35
        )
        XCTAssertNotNil(pair)
        XCTAssertEqual(
            pair?.httpsUrl,
            "https://maps.secondlife.com/secondlife/Sandbox%20Cordova/128/64/35"
        )
        XCTAssertEqual(
            pair?.schemeUrl,
            "secondlife://Sandbox%20Cordova/128/64/35"
        )
    }

    func testDualSlurlBuilderClampsCoordinatesAndRejectsBlankRegion() {
        XCTAssertNil(EventSlurlBuilder.dualSlurlPair(region: "   ", x: 10, y: 10, z: 10))
        XCTAssertEqual(
            EventSlurlBuilder.httpsMapSlurl(region: "Ahern", x: -5, y: 999, z: 9_999),
            "https://maps.secondlife.com/secondlife/Ahern/0/255/4095"
        )
        XCTAssertEqual(
            EventSlurlBuilder.schemeSlurl(region: "Ahern", x: -5, y: 999, z: -20),
            "secondlife://Ahern/0/255/0"
        )
    }

    func testParseRegionAndCoordinatesFromSlurls() {
        let fromScheme = EventSlurlBuilder.parseRegionAndCoordinates(
            from: "secondlife://Welcome%20Hub/120/80/26"
        )
        XCTAssertEqual(fromScheme?.region, "Welcome Hub")
        XCTAssertEqual(fromScheme?.x, 120)
        XCTAssertEqual(fromScheme?.y, 80)
        XCTAssertEqual(fromScheme?.z, 26)

        let fromHttps = EventSlurlBuilder.parseRegionAndCoordinates(
            from: "https://maps.secondlife.com/secondlife/Ahern/128/128/30"
        )
        XCTAssertEqual(fromHttps?.region, "Ahern")
        XCTAssertEqual(fromHttps?.x, 128)
        XCTAssertEqual(fromHttps?.y, 128)
        XCTAssertEqual(fromHttps?.z, 30)
    }

    // MARK: - Lead-Time Math & Fire Time Clamping

    @MainActor
    func testLeadTimeOptionsAndFireTimeComputation() {
        let nowMs: Int64 = 1_765_550_000_000
        let startMs: Int64 = nowMs + 7_200_000 // +2 hours

        XCTAssertEqual(EventReminderLeadTime.allCases.map(\.minutes), [15, 30, 60])

        for lead in EventReminderLeadTime.allCases {
            let fireMs = EventReminderStore.computeFireTimeUtcMs(
                startTimeUtcMs: startMs,
                leadTimeMinutes: lead.minutes,
                nowUtcMs: nowMs
            )
            XCTAssertEqual(fireMs, startMs - lead.milliseconds)
        }

        // Near-term event starting in 5 minutes with 30-min lead clamps to now + 5s.
        let nearStartMs = nowMs + 300_000
        let clampedFireMs = EventReminderStore.computeFireTimeUtcMs(
            startTimeUtcMs: nearStartMs,
            leadTimeMinutes: EventReminderLeadTime.thirtyMinutes.minutes,
            nowUtcMs: nowMs
        )
        XCTAssertEqual(clampedFireMs, nowMs + EventReminderStore.minimumLeadDelayMs)
    }

    // MARK: - Snooze Rescheduling

    @MainActor
    func testSnoozeReschedulesTenMinutesOutAndIncrementsCount() {
        let baseNow = Date(timeIntervalSince1970: 1_765_550_000)
        var currentNow = baseNow
        let store = EventReminderStore(userDefaults: defaults, clock: { currentNow })

        let reminder = ScheduledEventReminder(
            id: "event_42",
            title: "Jazz at Midnight",
            regionName: "Ahern",
            x: 100,
            y: 120,
            z: 25,
            startTimeUtcMs: Int64((baseNow.addingTimeInterval(3_600).timeIntervalSince1970 * 1_000).rounded()),
            durationMinutes: 60,
            leadTimeMinutes: 15,
            source: .directoryEvent
        )
        store.schedule(reminder)

        var scheduledCallbacks: [ScheduledEventReminder] = []
        store.onReminderScheduled = { scheduledCallbacks.append($0) }

        currentNow = baseNow.addingTimeInterval(2_700) // T-15m
        let snoozed = store.snooze(id: "event_42", byMinutes: 10)
        XCTAssertNotNil(snoozed)
        XCTAssertEqual(snoozed?.snoozeCount, 1)
        let expectedFireMs = Int64((currentNow.addingTimeInterval(600).timeIntervalSince1970 * 1_000).rounded())
        XCTAssertEqual(snoozed?.fireTimeUtcMs, expectedFireMs)
        XCTAssertEqual(scheduledCallbacks.count, 1)
        XCTAssertEqual(store.reminder(forId: "event_42")?.snoozeCount, 1)

        // Snoozing with notify: false updates persistence without triggering
        // a duplicate onReminderScheduled callback (used by notification response handler).
        currentNow = currentNow.addingTimeInterval(600)
        let silentSnoozed = store.snooze(id: "event_42", byMinutes: 10, notify: false)
        XCTAssertEqual(silentSnoozed?.snoozeCount, 2)
        XCTAssertEqual(scheduledCallbacks.count, 1)
    }

    // MARK: - Expiry Pruning & JSON Persistence Round-Trip

    @MainActor
    func testJsonPersistenceRoundTripAndAutomaticExpiryPruning() {
        let now = Date(timeIntervalSince1970: 1_765_550_000)
        let nowMs = Int64((now.timeIntervalSince1970 * 1_000).rounded())

        let upcoming = ScheduledEventReminder(
            id: "event_upcoming",
            title: "Live DJ Set",
            eventDescription: "Bring glowsticks",
            regionName: "Club Horizon",
            x: 64,
            y: 192,
            z: 40,
            startTimeUtcMs: nowMs + 3_600_000,
            durationMinutes: 60,
            leadTimeMinutes: 30,
            source: .directoryEvent
        )
        let expired = ScheduledEventReminder(
            id: "event_expired",
            title: "Past Meetup",
            regionName: "Ahern",
            startTimeUtcMs: nowMs - 7_200_000,
            durationMinutes: 60,
            leadTimeMinutes: 15,
            source: .manual
        )
        let inProgress = ScheduledEventReminder(
            id: "event_live",
            title: "Ongoing Class",
            regionName: "Builders Brewery",
            startTimeUtcMs: nowMs - 900_000, // started 15m ago, 60m duration -> still active
            durationMinutes: 60,
            leadTimeMinutes: 15,
            source: .groupNotice
        )

        let store = EventReminderStore(userDefaults: defaults, clock: { now })
        store.schedule(upcoming)
        store.schedule(inProgress)
        store.schedule(expired)

        // Reload in a fresh store instance using the same UserDefaults suite.
        let reloaded = EventReminderStore(userDefaults: defaults, clock: { now })
        XCTAssertEqual(reloaded.reminders.map(\.id), ["event_live", "event_upcoming"])
        XCTAssertEqual(reloaded.reminder(forId: "event_upcoming"), upcoming)
        XCTAssertNil(reloaded.reminder(forId: "event_expired"))

        // Advance time past inProgress end (45m+ later) and verify pruning.
        let later = now.addingTimeInterval(3_000)
        let pruned = reloaded.pruneExpired(now: later)
        XCTAssertEqual(pruned, ["event_live"])
        XCTAssertEqual(reloaded.reminders.map(\.id), ["event_upcoming"])

        // Cancel removes from store and persistence.
        reloaded.cancel(id: "event_upcoming")
        let afterCancel = EventReminderStore(userDefaults: defaults, clock: { later })
        XCTAssertTrue(afterCancel.reminders.isEmpty)
    }

    @MainActor
    func testCorruptPersistencePayloadFailsSafelyToEmpty() {
        defaults.set(Data("not valid json".utf8), forKey: EventReminderStore.storageKey)
        let store = EventReminderStore(userDefaults: defaults)
        XCTAssertTrue(store.reminders.isEmpty)
    }

    // MARK: - Countdown Labels & SLT Formatting

    func testCountdownLabelFormattingAcrossRanges() {
        let now = Date(timeIntervalSince1970: 1_765_550_000)
        let nowMs = Int64((now.timeIntervalSince1970 * 1_000).rounded())
        let enLocale = Locale(identifier: "en_US")

        let twoDaysOut = ScheduledEventReminder(
            id: "d",
            title: "Festival",
            startTimeUtcMs: nowMs + (2 * 24 + 3) * 3_600_000,
            durationMinutes: 60
        )
        XCTAssertEqual(twoDaysOut.countdownLabel(now: now, locale: enLocale), "In 2d 3h")

        let oneHourTwenty = ScheduledEventReminder(
            id: "h",
            title: "Concert",
            startTimeUtcMs: nowMs + (80 * 60_000),
            durationMinutes: 60
        )
        XCTAssertEqual(oneHourTwenty.countdownLabel(now: now, locale: enLocale), "In 1h 20m")

        let tenMinutes = ScheduledEventReminder(
            id: "m",
            title: "Talk",
            startTimeUtcMs: nowMs + (10 * 60_000),
            durationMinutes: 60
        )
        XCTAssertEqual(tenMinutes.countdownLabel(now: now, locale: enLocale), "In 10m")

        let startingNow = ScheduledEventReminder(
            id: "s",
            title: "Now",
            startTimeUtcMs: nowMs + 30_000,
            durationMinutes: 60
        )
        XCTAssertFalse(startingNow.countdownLabel(now: now, locale: enLocale).isEmpty)

        let inProgress = ScheduledEventReminder(
            id: "p",
            title: "Live",
            startTimeUtcMs: nowMs - 600_000,
            durationMinutes: 60
        )
        XCTAssertFalse(inProgress.countdownLabel(now: now, locale: enLocale).isEmpty)

        let sltText = twoDaysOut.formattedSltStart(locale: enLocale)
        XCTAssertTrue(sltText.hasSuffix("SLT"))
    }

    // MARK: - Notification Payload & Calendar Payload

    @MainActor
    func testNotificationPayloadIncludesCategoryAndDualSlurls() {
        let start = Date(timeIntervalSince1970: 1_765_555_200)
        let reminder = ScheduledEventReminder(
            id: "event_99",
            title: "Rooftop Symphony",
            eventDescription: "Formal attire",
            regionName: "Caledon Oxbridge",
            x: 140,
            y: 90,
            z: 28,
            startTimeUtcMs: Int64((start.timeIntervalSince1970 * 1_000).rounded()),
            durationMinutes: 90,
            leadTimeMinutes: 30,
            source: .directoryEvent
        )

        let payload = EventReminderNotificationCoordinator.makePayload(
            for: reminder,
            locale: Locale(identifier: "en_US"),
            timeZone: TimeZone(secondsFromGMT: 0) ?? .current
        )
        XCTAssertEqual(payload.identifier, "linkpoint.event.reminder.event_99")
        XCTAssertEqual(payload.categoryIdentifier, EventReminderNotificationCoordinator.categoryIdentifier)
        XCTAssertEqual(payload.title, "Rooftop Symphony")
        XCTAssertTrue(payload.body.contains("Caledon Oxbridge"))
        XCTAssertEqual(
            payload.userInfo[EventReminderNotificationCoordinator.userInfoSlurl],
            "secondlife://Caledon%20Oxbridge/140/90/28"
        )
        XCTAssertEqual(
            payload.userInfo[EventReminderNotificationCoordinator.userInfoHttpsSlurl],
            "https://maps.secondlife.com/secondlife/Caledon%20Oxbridge/140/90/28"
        )
        XCTAssertEqual(
            EventReminderNotificationCoordinator.extractSlurl(from: payload.userInfo),
            "secondlife://Caledon%20Oxbridge/140/90/28"
        )
    }

    func testCalendarPayloadIncludesDualSlurlsAndUtcStartFromDirectoryEvent() {
        let expectedEpoch: UInt32 = 1_765_555_200
        let event = GridSearchEventResult(
            id: 777,
            name: "Gala Opening",
            category: "Arts",
            dateText: "12/12/2025 08:00 AM",
            dateUtc: expectedEpoch,
            durationMinutes: 120,
            coverAmount: 0,
            description: "Gallery tour and music",
            simName: "New Babbage",
            globalX: 256_000 + 120,
            globalY: 256_000 + 80,
            globalZ: 32,
            flags: 0
        )

        let payload = EventCalendarPayload.fromDirectoryEvent(event, reminderMinutes: 30)
        XCTAssertEqual(payload.title, "Gala Opening")
        XCTAssertEqual(payload.startDate.timeIntervalSince1970, TimeInterval(expectedEpoch), accuracy: 0.001)
        XCTAssertEqual(payload.endDate.timeIntervalSince(payload.startDate), 7_200, accuracy: 0.001)
        XCTAssertEqual(
            payload.url?.absoluteString,
            "https://maps.secondlife.com/secondlife/New%20Babbage/120/80/32"
        )
        XCTAssertTrue(payload.notes.contains("https://maps.secondlife.com/secondlife/New%20Babbage/120/80/32"))
        XCTAssertTrue(payload.notes.contains("secondlife://New%20Babbage/120/80/32"))
        XCTAssertEqual(payload.reminderMinutes, 30)

        let fallbackDraft = payload.toCalendarEventDraft()
        XCTAssertTrue(fallbackDraft.canExport)
        XCTAssertNotNil(fallbackDraft.buildIcs(now: Date(timeIntervalSince1970: 1_765_550_000)))

        // Custom non-preset reminderMinutes and nil are preserved without quantizing.
        let customPayload = EventCalendarPayload.fromDirectoryEvent(event, reminderMinutes: 45)
        XCTAssertEqual(customPayload.reminderMinutes, 45)
        let nilReminderPayload = EventCalendarPayload.fromDirectoryEvent(event, reminderMinutes: nil)
        XCTAssertNil(nilReminderPayload.reminderMinutes)
    }

    // MARK: - Nil Lead-Time Handling, Async Scheduling Outcomes & Undo Restoration

    func testLeadTimeMatchingPreservesNilAndDraftRequiresNonNilReminder() {
        XCTAssertNil(EventReminderLeadTime.matching(minutes: nil))
        XCTAssertEqual(EventReminderLeadTime.matching(minutes: 5), .fifteenMinutes)
        XCTAssertEqual(EventReminderLeadTime.matching(minutes: 15), .fifteenMinutes)
        XCTAssertEqual(EventReminderLeadTime.matching(minutes: 30), .thirtyMinutes)
        XCTAssertEqual(EventReminderLeadTime.matching(minutes: 60), .oneHour)

        let draftWithNone = CalendarEventDraft(
            title: "Gallery Opening",
            reminderMinutes: nil
        )
        XCTAssertTrue(draftWithNone.canExport)
        XCTAssertFalse(draftWithNone.hasReminderLeadTime)
        XCTAssertNil(draftWithNone.resolvedReminderLeadTime)
        XCTAssertFalse(draftWithNone.canScheduleReminder)

        let draftWithLeadTime = CalendarEventDraft(
            title: "Gallery Opening",
            reminderMinutes: 30
        )
        XCTAssertTrue(draftWithLeadTime.canExport)
        XCTAssertTrue(draftWithLeadTime.hasReminderLeadTime)
        XCTAssertEqual(draftWithLeadTime.resolvedReminderLeadTime, .thirtyMinutes)
        XCTAssertTrue(draftWithLeadTime.canScheduleReminder)
    }

    @MainActor
    func testAsyncScheduleReminderReturnsDistinctOutcomesAndAvoidsDoubleScheduling() async {
        let now = Date(timeIntervalSince1970: 1_765_550_000)
        let nowMs = Int64((now.timeIntervalSince1970 * 1_000).rounded())
        let store = EventReminderStore(userDefaults: defaults, clock: { now })
        let enLocale = Locale(identifier: "en_US")

        var fireAndForgetCallbacks = 0
        store.onReminderScheduled = { _ in
            fireAndForgetCallbacks += 1
        }

        let reminder = ScheduledEventReminder(
            id: "event_async_1",
            title: "Midnight Jazz",
            regionName: "Ahern",
            startTimeUtcMs: nowMs + 3_600_000,
            durationMinutes: 60,
            leadTimeMinutes: 15,
            source: .manual
        )

        // 1. Authorized + scheduler succeeds -> .scheduled
        let authorizedCoordinator = EventReminderNotificationCoordinator(
            authorizationStatusProvider: { .authorized },
            notificationScheduler: { _, _ in true }
        )
        let scheduledResult = await store.schedule(
            reminder,
            using: authorizedCoordinator,
            now: now,
            locale: enLocale
        )
        XCTAssertEqual(scheduledResult, .scheduled(reminder))
        XCTAssertTrue(scheduledResult.isNotificationScheduled)
        XCTAssertEqual(authorizedCoordinator.authorizationState, .authorized)
        XCTAssertEqual(store.reminder(forId: reminder.id), reminder)
        XCTAssertEqual(fireAndForgetCallbacks, 0)
        let scheduledFeedback = scheduledResult.feedback(locale: enLocale)
        XCTAssertEqual(scheduledFeedback.tone, .status)

        // 2. Denied authorization -> .savedWithoutPermission(.denied)
        let deniedCoordinator = EventReminderNotificationCoordinator(
            authorizationStatusProvider: { .denied },
            notificationScheduler: { _, _ in
                XCTFail("Scheduler should not run when permission is denied")
                return false
            }
        )
        let deniedResult = await store.schedule(
            reminder,
            using: deniedCoordinator,
            now: now,
            locale: enLocale
        )
        XCTAssertEqual(deniedResult, .savedWithoutPermission(reminder, .denied))
        XCTAssertFalse(deniedResult.isNotificationScheduled)
        XCTAssertEqual(deniedCoordinator.authorizationState, .denied)
        XCTAssertEqual(store.reminder(forId: reminder.id), reminder)
        let deniedFeedback = deniedResult.feedback(locale: enLocale)
        XCTAssertEqual(deniedFeedback.tone, .warning)
        XCTAssertNotEqual(deniedFeedback.message, scheduledFeedback.message)

        // 3. Authorized but notification center add fails -> .notificationFailed
        let failingCoordinator = EventReminderNotificationCoordinator(
            authorizationStatusProvider: { .authorized },
            notificationScheduler: { _, _ in false }
        )
        let failedResult = await store.schedule(
            reminder,
            using: failingCoordinator,
            now: now,
            locale: enLocale
        )
        XCTAssertEqual(failedResult, .notificationFailed(reminder))
        XCTAssertFalse(failedResult.isNotificationScheduled)
        XCTAssertEqual(store.reminder(forId: reminder.id), reminder)
        let failedFeedback = failedResult.feedback(locale: enLocale)
        XCTAssertEqual(failedFeedback.tone, .error)
        XCTAssertNotEqual(failedFeedback.message, scheduledFeedback.message)
        XCTAssertNotEqual(failedFeedback.message, deniedFeedback.message)
        XCTAssertEqual(fireAndForgetCallbacks, 0)
    }

    @MainActor
    func testCancelAndUndoRestoresReminderAndReschedulesNotification() async {
        let now = Date(timeIntervalSince1970: 1_765_550_000)
        let nowMs = Int64((now.timeIntervalSince1970 * 1_000).rounded())
        let store = EventReminderStore(userDefaults: defaults, clock: { now })
        let enLocale = Locale(identifier: "en_US")

        let reminder = ScheduledEventReminder(
            id: "event_undo_1",
            title: "Builders Meetup",
            regionName: "Builders Brewery",
            x: 128,
            y: 128,
            z: 25,
            startTimeUtcMs: nowMs + 3_600_000,
            durationMinutes: 60,
            leadTimeMinutes: 30,
            source: .manual
        )

        var scheduledPayloadIds: [String] = []
        var cancelledIds: [String] = []
        store.onReminderCancelled = { cancelledIds.append($0) }

        let coordinator = EventReminderNotificationCoordinator(
            authorizationStatusProvider: { .authorized },
            notificationScheduler: { payload, _ in
                await MainActor.run {
                    scheduledPayloadIds.append(payload.identifier)
                }
                return true
            }
        )

        let initialResult = await coordinator.scheduleReminder(
            reminder,
            in: store,
            now: now,
            locale: enLocale
        )
        XCTAssertEqual(initialResult, .scheduled(reminder))
        XCTAssertEqual(scheduledPayloadIds.count, 1)

        // Cancel removes the reminder and records cancellation.
        let deletedSnapshot = store.reminder(forId: reminder.id)
        XCTAssertEqual(deletedSnapshot, reminder)
        store.cancel(id: reminder.id)
        XCTAssertNil(store.reminder(forId: reminder.id))
        XCTAssertEqual(cancelledIds, [reminder.id])

        // Undo restores the exact reminder and reschedules its notification.
        guard let deletedSnapshot else {
            XCTFail("Expected deleted snapshot to exist")
            return
        }
        let restoredResult = await coordinator.scheduleReminder(
            deletedSnapshot,
            in: store,
            now: now,
            locale: enLocale
        )
        XCTAssertEqual(restoredResult, .scheduled(reminder))
        XCTAssertEqual(store.reminder(forId: reminder.id), reminder)
        XCTAssertEqual(scheduledPayloadIds.count, 2)
        XCTAssertEqual(
            scheduledPayloadIds.last,
            EventReminderNotificationCoordinator.notificationIdentifier(for: reminder.id)
        )
    }

    func testExtremePersistedValuesSaturateInsteadOfTrapping() {
        // Synthesized Codable decoding bypasses the clamping
        // initializer; pruneExpired() at store init must not trap
        // on extreme stored duration/start/lead values.
        let reminder = ScheduledEventReminder(
            id: "event_extreme",
            title: "Extreme",
            startTimeUtcMs: Int64.max - 1_000,
            durationMinutes: Int.max,
            leadTimeMinutes: Int.max,
            snoozeCount: Int.max,
            source: .manual
        )
        XCTAssertEqual(reminder.endTimeUtcMs, Int64.max)
        XCTAssertEqual(reminder.fireTimeUtcMs, -1_000)
        XCTAssertFalse(reminder.isExpired(now: Date(timeIntervalSince1970: 0)))
        XCTAssertTrue(reminder.countdownLabel(
            now: Date(timeIntervalSince1970: 0),
            locale: Locale(identifier: "en_US")
        ).hasPrefix("In "))
        XCTAssertEqual(reminder.snoozed().snoozeCount, Int.max)
        XCTAssertEqual(
            EventReminderStore.computeFireTimeUtcMs(
                startTimeUtcMs: Int64.min,
                leadTimeMinutes: Int.max,
                nowUtcMs: Int64.max
            ),
            Int64.max
        )
        // Ordinary values are unchanged.
        let normal = ScheduledEventReminder(
            id: "event_normal",
            title: "Normal",
            startTimeUtcMs: 1_700_000_000_000,
            durationMinutes: 60,
            leadTimeMinutes: 15,
            source: .manual
        )
        XCTAssertEqual(normal.endTimeUtcMs, 1_700_003_600_000)
        XCTAssertEqual(normal.fireTimeUtcMs, 1_699_999_100_000)
    }
}

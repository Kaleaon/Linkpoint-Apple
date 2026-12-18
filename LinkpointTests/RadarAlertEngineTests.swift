// RadarAlertEngineTests.swift — Pure-Swift XCTest suite for Radar range-crossing
// diffing, login/teleport baseline suppression, avatar age parsing from `bornOn`,
// young-avatar alerts, and `RadarResident` age badges / VoiceOver labels.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class RadarAlertEngineTests: XCTestCase {
    // MARK: - Helpers

    private func makeMarker(
        id: String,
        name: String? = "Alice",
        kind: MinimapMarkerKind = .other,
        distance: Double?
    ) -> MinimapMarker {
        MinimapMarker(
            id: id,
            name: name,
            kind: kind,
            x: 128,
            y: 128,
            z: 25,
            distanceMetres: distance,
            bearingDegrees: 0,
            altitudeMark: .none,
            isLeader: false,
            pingType: nil
        )
    }

    private func makeSnapshot(
        regionName: String = "Ahern",
        regionHandle: Int64 = 1001,
        markers: [MinimapMarker]
    ) -> MinimapSnapshot {
        MinimapSnapshot(
            regionName: regionName,
            regionHandle: regionHandle,
            selfPosition: (128, 128, 25),
            markers: markers,
            waypoint: nil,
            isVectorGrid: false
        )
    }

    private func makeUtcDate(year: Int, month: Int, day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let components = DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: year,
            month: month,
            day: day,
            hour: 12
        )
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }

    // MARK: - Range Transitions

    func testChatDrawAndRegionEnterLeaveEmitOncePerTransition() {
        var engine = RadarAlertEngine()
        let allEnabled = RadarAlertSettings(
            reportChatRangeEnter: true,
            reportChatRangeLeave: true,
            reportDrawRangeEnter: true,
            reportDrawRangeLeave: true,
            reportRegionEnter: true,
            reportRegionLeave: true
        )
        let aliceId = UUID().uuidString

        // Establish empty baseline at t = 0.
        let initial = engine.processSnapshot(
            makeSnapshot(markers: []),
            settings: allEnabled,
            drawRangeMetres: 96,
            now: 0,
            gracePeriodSeconds: 5
        )
        XCTAssertTrue(initial.isEmpty)

        // Alice enters the region at 150 m (outside draw range 96 m and chat range 20 m).
        let regionEnter = engine.processSnapshot(
            makeSnapshot(markers: [makeMarker(id: aliceId, name: "Alice", distance: 150)]),
            settings: allEnabled,
            drawRangeMetres: 96,
            now: 10,
            gracePeriodSeconds: 5
        )
        XCTAssertEqual(regionEnter.count, 1)
        XCTAssertEqual(regionEnter[0].kind, .range(band: .region, transition: .entered, distanceMetres: 150))
        XCTAssertTrue(regionEnter[0].message.contains("Alice"))
        XCTAssertTrue(regionEnter[0].message.contains("150 m"))

        // Repeated sweep at 140 m (no band crossed) emits nothing.
        let steadyOutside = engine.processSnapshot(
            makeSnapshot(markers: [makeMarker(id: aliceId, name: "Alice", distance: 140)]),
            settings: allEnabled,
            drawRangeMetres: 96,
            now: 12,
            gracePeriodSeconds: 5
        )
        XCTAssertTrue(steadyOutside.isEmpty)

        // Alice enters draw range (80 m).
        let drawEnter = engine.processSnapshot(
            makeSnapshot(markers: [makeMarker(id: aliceId, name: "Alice", distance: 80)]),
            settings: allEnabled,
            drawRangeMetres: 96,
            now: 14,
            gracePeriodSeconds: 5
        )
        XCTAssertEqual(drawEnter.map(\.kind), [.range(band: .draw, transition: .entered, distanceMetres: 80)])

        // Alice enters chat range (15 m).
        let chatEnter = engine.processSnapshot(
            makeSnapshot(markers: [makeMarker(id: aliceId, name: "Alice", distance: 15)]),
            settings: allEnabled,
            drawRangeMetres: 96,
            now: 16,
            gracePeriodSeconds: 5
        )
        XCTAssertEqual(chatEnter.map(\.kind), [.range(band: .chat, transition: .entered, distanceMetres: 15)])

        // Alice stays in chat range (10 m) -> no duplicate alert.
        let steadyChat = engine.processSnapshot(
            makeSnapshot(markers: [makeMarker(id: aliceId, name: "Alice", distance: 10)]),
            settings: allEnabled,
            drawRangeMetres: 96,
            now: 18,
            gracePeriodSeconds: 5
        )
        XCTAssertTrue(steadyChat.isEmpty)

        // Alice leaves chat range (35 m) while still inside draw range.
        let chatLeave = engine.processSnapshot(
            makeSnapshot(markers: [makeMarker(id: aliceId, name: "Alice", distance: 35)]),
            settings: allEnabled,
            drawRangeMetres: 96,
            now: 20,
            gracePeriodSeconds: 5
        )
        XCTAssertEqual(chatLeave.map(\.kind), [.range(band: .chat, transition: .left, distanceMetres: 35)])

        // Alice leaves draw range (120 m) while still in region.
        let drawLeave = engine.processSnapshot(
            makeSnapshot(markers: [makeMarker(id: aliceId, name: "Alice", distance: 120)]),
            settings: allEnabled,
            drawRangeMetres: 96,
            now: 22,
            gracePeriodSeconds: 5
        )
        XCTAssertEqual(drawLeave.map(\.kind), [.range(band: .draw, transition: .left, distanceMetres: 120)])

        // Alice leaves the region completely.
        let regionLeave = engine.processSnapshot(
            makeSnapshot(markers: []),
            settings: allEnabled,
            drawRangeMetres: 96,
            now: 24,
            gracePeriodSeconds: 5
        )
        XCTAssertEqual(regionLeave.map(\.kind), [.range(band: .region, transition: .left, distanceMetres: nil)])
    }

    func testDisabledTogglesSuppressAlerts() {
        var engine = RadarAlertEngine()
        let onlyChatEnter = RadarAlertSettings(reportChatRangeEnter: true)
        let bobId = UUID().uuidString

        _ = engine.processSnapshot(makeSnapshot(markers: []), settings: onlyChatEnter, now: 0, gracePeriodSeconds: 0)

        // Bob arrives directly in chat range (12 m): only chat enter fires, not region or draw.
        let entered = engine.processSnapshot(
            makeSnapshot(markers: [makeMarker(id: bobId, name: "Bob", distance: 12)]),
            settings: onlyChatEnter,
            now: 10,
            gracePeriodSeconds: 0
        )
        XCTAssertEqual(entered.map(\.kind), [.range(band: .chat, transition: .entered, distanceMetres: 12)])

        // Bob leaves completely: chat leave is disabled so zero alerts fire.
        let left = engine.processSnapshot(
            makeSnapshot(markers: []),
            settings: onlyChatEnter,
            now: 12,
            gracePeriodSeconds: 0
        )
        XCTAssertTrue(left.isEmpty)
    }

    // MARK: - Login & Teleport Baseline Suppression

    func testLoginAndTeleportSuppressInitialBurstAlerts() {
        var engine = RadarAlertEngine()
        let allEnabled = RadarAlertSettings(
            reportChatRangeEnter: true,
            reportChatRangeLeave: true,
            reportDrawRangeEnter: true,
            reportDrawRangeLeave: true,
            reportRegionEnter: true,
            reportRegionLeave: true
        )
        let alice = makeMarker(id: UUID().uuidString, name: "Alice", distance: 10)
        let bob = makeMarker(id: UUID().uuidString, name: "Bob", distance: 50)
        let carol = makeMarker(id: UUID().uuidString, name: "Carol", distance: 15)

        // Login into populated region: region info arrives first (empty), then initial residents at t = 1s.
        XCTAssertTrue(engine.processSnapshot(
            makeSnapshot(regionName: "Ahern", regionHandle: 1001, markers: []),
            settings: allEnabled,
            now: 0,
            gracePeriodSeconds: 5
        ).isEmpty)
        XCTAssertTrue(engine.processSnapshot(
            makeSnapshot(regionName: "Ahern", regionHandle: 1001, markers: [alice, bob]),
            settings: allEnabled,
            now: 1,
            gracePeriodSeconds: 5
        ).isEmpty)

        // Teleport to a different populated region: no burst alerts during grace window.
        XCTAssertTrue(engine.processSnapshot(
            makeSnapshot(regionName: "Morris", regionHandle: 2002, markers: [carol]),
            settings: allEnabled,
            now: 20,
            gracePeriodSeconds: 5
        ).isEmpty)

        // After grace window expires in Morris, a new arrival DOES emit alerts.
        let dave = makeMarker(id: UUID().uuidString, name: "Dave", distance: 180)
        let arrival = engine.processSnapshot(
            makeSnapshot(regionName: "Morris", regionHandle: 2002, markers: [carol, dave]),
            settings: allEnabled,
            drawRangeMetres: 128,
            now: 26,
            gracePeriodSeconds: 5
        )
        XCTAssertEqual(arrival.count, 1)
        XCTAssertEqual(arrival[0].residentName, "Dave")
        XCTAssertEqual(arrival[0].kind, .range(band: .region, transition: .entered, distanceMetres: 180))
    }

    // MARK: - Avatar Age Parsing & Young Avatar Alerts

    func testBornOnAgeCalculationAcrossFormats() {
        let ref = makeUtcDate(year: 2026, month: 12, day: 18)

        XCTAssertEqual(RadarAvatarAgeParser.ageDays(from: "2026-12-08", referenceDate: ref), 10)
        XCTAssertEqual(RadarAvatarAgeParser.ageDays(from: "2026-12-08T04:15:00Z", referenceDate: ref), 10)
        XCTAssertEqual(RadarAvatarAgeParser.ageDays(from: "12/08/2026", referenceDate: ref), 10)
        XCTAssertEqual(RadarAvatarAgeParser.ageDays(from: "2026/12/08", referenceDate: ref), 10)
        XCTAssertEqual(RadarAvatarAgeParser.ageDays(from: "2026-12-18", referenceDate: ref), 0)
        // Future date due to timezone skew clamps safely to 0.
        XCTAssertEqual(RadarAvatarAgeParser.ageDays(from: "2026-12-19", referenceDate: ref), 0)
        // Invalid or blank dates return nil.
        XCTAssertNil(RadarAvatarAgeParser.ageDays(from: nil, referenceDate: ref))
        XCTAssertNil(RadarAvatarAgeParser.ageDays(from: "   ", referenceDate: ref))
        XCTAssertNil(RadarAvatarAgeParser.ageDays(from: "2026-02-30", referenceDate: ref))
        XCTAssertNil(RadarAvatarAgeParser.ageDays(from: "not-a-date", referenceDate: ref))
    }

    func testYoungAvatarThresholdAndPerRegionDeduplication() {
        let ref = makeUtcDate(year: 2026, month: 12, day: 18)
        XCTAssertTrue(RadarAvatarAgeParser.isYoungAvatar(ageDays: 0, thresholdDays: 30))
        XCTAssertTrue(RadarAvatarAgeParser.isYoungAvatar(ageDays: 29, thresholdDays: 30))
        XCTAssertFalse(RadarAvatarAgeParser.isYoungAvatar(ageDays: 30, thresholdDays: 30))
        XCTAssertFalse(RadarAvatarAgeParser.isYoungAvatar(ageDays: nil, thresholdDays: 30))

        var engine = RadarAlertEngine()
        let settings = RadarAlertSettings(ageAlertEnabled: true, ageAlertThresholdDays: 30)
        let newbieId = UUID().uuidString

        _ = engine.processSnapshot(
            makeSnapshot(regionName: "Ahern", regionHandle: 1001, markers: []),
            settings: settings,
            now: 0
        )

        // First evaluation triggers once.
        let first = engine.evaluateYoungAvatarAlert(
            residentId: newbieId,
            residentName: "Newbie",
            bornOn: "2026-12-10",
            settings: settings,
            referenceDate: ref
        )
        XCTAssertEqual(first?.kind, .youngAvatar(ageDays: 8, thresholdDays: 30))

        // Repeat evaluation in the same region visit does not re-alert.
        let duplicate = engine.evaluateYoungAvatarAlert(
            residentId: newbieId,
            residentName: "Newbie",
            bornOn: "2026-12-10",
            settings: settings,
            referenceDate: ref
        )
        XCTAssertNil(duplicate)

        // Changing regions clears per-region deduplication so the alert can fire again in the new region.
        _ = engine.processSnapshot(
            makeSnapshot(regionName: "Morris", regionHandle: 2002, markers: []),
            settings: settings,
            now: 10
        )
        let afterTeleport = engine.evaluateYoungAvatarAlert(
            residentId: newbieId,
            residentName: "Newbie",
            bornOn: "2026-12-10",
            settings: settings,
            referenceDate: ref
        )
        XCTAssertEqual(afterTeleport?.kind, .youngAvatar(ageDays: 8, thresholdDays: 30))
    }

    func testRadarResidentAgeBadgeAndAccessibilityLabel() {
        let marker = makeMarker(id: UUID().uuidString, name: "Newbie", distance: 12)
        let youngResident = RadarResident(marker: marker, ageDays: 5, isYoungAvatarAlert: true)
        XCTAssertEqual(youngResident.ageBadgeText, "5d")
        XCTAssertTrue(youngResident.accessibilityLabel.contains("young avatar warning, 5 days old"))

        let veteranResident = RadarResident(marker: marker, ageDays: 400, isYoungAvatarAlert: false)
        XCTAssertEqual(veteranResident.ageBadgeText, "400d")
        XCTAssertTrue(veteranResident.accessibilityLabel.contains("400 days old"))
        XCTAssertFalse(veteranResident.accessibilityLabel.contains("young avatar warning"))
    }

    func testRadarAlertPreferencesPersistenceRoundTrip() {
        let suiteName = "RadarAlertEngineTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Could not create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let saved = RadarAlertSettings(
            reportChatRangeEnter: true,
            reportDrawRangeLeave: true,
            reportRegionEnter: true,
            ageAlertEnabled: true,
            ageAlertThresholdDays: 45
        )
        RadarAlertPreferences.save(saved, defaults: defaults)
        let loaded = RadarAlertPreferences.load(defaults: defaults)
        XCTAssertEqual(loaded, saved)
    }
}

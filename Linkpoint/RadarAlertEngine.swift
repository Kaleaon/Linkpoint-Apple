// RadarAlertEngine.swift — Pure-Swift radar range-crossing diff engine,
// avatar age parser, and alert settings model for Linkpoint Radar.
//
// Foundation-only and included in `LinkpointCore` so SwiftPM and Xcode
// unit tests exercise the exact same transition, suppression, and age
// calculation logic without UIKit or `linkpoint_base`.

import Foundation

// MARK: - Alert Bands, Transitions & Settings

/// Distance band tracked by `RadarAlertEngine`, matching Firestorm's
/// `FSRadar` chat (20 m), draw distance, and region boundary categories.
public enum RadarAlertBand: String, CaseIterable, Equatable, Hashable, Sendable {
    case chat
    case draw
    case region

    public var displayName: String {
        switch self {
        case .chat: return "chat range"
        case .draw: return "draw range"
        case .region: return "the region"
        }
    }
}

/// Direction of a range boundary crossing.
public enum RadarAlertTransition: String, Equatable, Hashable, Sendable {
    case entered
    case left
}

/// User-configurable radar alert toggles and young-avatar age threshold.
public struct RadarAlertSettings: Equatable, Codable, Sendable {
    public static let defaultAgeThresholdDays = 30
    public static let minAgeThresholdDays = 1
    public static let maxAgeThresholdDays = 365

    public var reportChatRangeEnter: Bool
    public var reportChatRangeLeave: Bool
    public var reportDrawRangeEnter: Bool
    public var reportDrawRangeLeave: Bool
    public var reportRegionEnter: Bool
    public var reportRegionLeave: Bool
    public var ageAlertEnabled: Bool
    public var ageAlertThresholdDays: Int

    public init(
        reportChatRangeEnter: Bool = false,
        reportChatRangeLeave: Bool = false,
        reportDrawRangeEnter: Bool = false,
        reportDrawRangeLeave: Bool = false,
        reportRegionEnter: Bool = false,
        reportRegionLeave: Bool = false,
        ageAlertEnabled: Bool = false,
        ageAlertThresholdDays: Int = RadarAlertSettings.defaultAgeThresholdDays
    ) {
        self.reportChatRangeEnter = reportChatRangeEnter
        self.reportChatRangeLeave = reportChatRangeLeave
        self.reportDrawRangeEnter = reportDrawRangeEnter
        self.reportDrawRangeLeave = reportDrawRangeLeave
        self.reportRegionEnter = reportRegionEnter
        self.reportRegionLeave = reportRegionLeave
        self.ageAlertEnabled = ageAlertEnabled
        self.ageAlertThresholdDays = Self.clampedThresholdDays(ageAlertThresholdDays)
    }

    public static func clampedThresholdDays(_ value: Int) -> Int {
        min(max(value, minAgeThresholdDays), maxAgeThresholdDays)
    }

    public var hasAnyRangeAlertEnabled: Bool {
        reportChatRangeEnter
            || reportChatRangeLeave
            || reportDrawRangeEnter
            || reportDrawRangeLeave
            || reportRegionEnter
            || reportRegionLeave
    }

    public func isEnabled(band: RadarAlertBand, transition: RadarAlertTransition) -> Bool {
        switch (band, transition) {
        case (.chat, .entered): return reportChatRangeEnter
        case (.chat, .left): return reportChatRangeLeave
        case (.draw, .entered): return reportDrawRangeEnter
        case (.draw, .left): return reportDrawRangeLeave
        case (.region, .entered): return reportRegionEnter
        case (.region, .left): return reportRegionLeave
        }
    }
}

/// UserDefaults persistence helper for `RadarAlertSettings`.
public enum RadarAlertPreferences {
    public static let storageKey = "linkpoint.radar.alertSettings.v1"

    public static func load(defaults: UserDefaults = .standard) -> RadarAlertSettings {
        guard let data = defaults.data(forKey: storageKey),
              var decoded = try? JSONDecoder().decode(RadarAlertSettings.self, from: data) else {
            return RadarAlertSettings()
        }
        decoded.ageAlertThresholdDays = RadarAlertSettings.clampedThresholdDays(decoded.ageAlertThresholdDays)
        return decoded
    }

    public static func save(_ settings: RadarAlertSettings, defaults: UserDefaults = .standard) {
        var normalized = settings
        normalized.ageAlertThresholdDays = RadarAlertSettings.clampedThresholdDays(settings.ageAlertThresholdDays)
        guard let data = try? JSONEncoder().encode(normalized) else { return }
        defaults.set(data, forKey: storageKey)
    }
}

// MARK: - Alert Event

/// A single radar alert emitted when a resident crosses a configured band
/// or triggers a young-avatar age warning.
public struct RadarAlertEvent: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case range(band: RadarAlertBand, transition: RadarAlertTransition, distanceMetres: Double?)
        case youngAvatar(ageDays: Int, thresholdDays: Int)
    }

    public let id: UUID
    public let residentId: String
    public let residentName: String
    public let kind: Kind
    public let message: String

    public init(
        id: UUID = UUID(),
        residentId: String,
        residentName: String,
        kind: Kind
    ) {
        self.id = id
        self.residentId = residentId
        self.residentName = residentName
        self.kind = kind
        self.message = Self.formatMessage(residentName: residentName, kind: kind)
    }

    public static func formatMessage(residentName: String, kind: Kind) -> String {
        let name = residentName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = name.isEmpty ? "Unknown resident" : name
        switch kind {
        case .range(let band, let transition, let distanceMetres):
            let verb = transition == .entered ? "entered" : "left"
            if let distanceMetres, distanceMetres.isFinite, distanceMetres >= 0 {
                let rounded = RadarScreenIntPolicy.rounded(distanceMetres)
                return "\(resolvedName) \(verb) \(band.displayName) (\(rounded) m)."
            }
            return "\(resolvedName) \(verb) \(band.displayName)."
        case .youngAvatar(let ageDays, let thresholdDays):
            let ageUnit = ageDays == 1 ? "day" : "days"
            let thresholdUnit = thresholdDays == 1 ? "day" : "days"
            return "Young avatar alert: \(resolvedName) is \(ageDays) \(ageUnit) old (under \(thresholdDays) \(thresholdUnit))."
        }
    }
}

// MARK: - Avatar Age Parser

/// Pure-Swift parser for `ResidentProfileDetails.bornOn` dates across
/// Second Life HTTP/LLSD (`YYYY-MM-DD`, ISO-8601) and UDP (`MM/DD/YYYY`)
/// profile payloads.
public enum RadarAvatarAgeParser {
    private static let secondsPerDay: TimeInterval = 86_400

    /// Parse a profile `bornOn` string into a UTC `Date`, or `nil` if invalid.
    public static func parseDate(from rawBornOn: String?) -> Date? {
        guard let rawBornOn else { return nil }
        let trimmed = rawBornOn.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Strip time suffix if present (e.g. "2026-11-20T14:30:00Z" -> "2026-11-20").
        let dateToken: String
        if let tIndex = trimmed.firstIndex(of: "T") {
            dateToken = String(trimmed[..<tIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let spaceIndex = trimmed.firstIndex(of: " ") {
            dateToken = String(trimmed[..<spaceIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            dateToken = trimmed
        }

        if let date = parseYearMonthDay(dateToken, separator: "-") {
            return date
        }
        if let date = parseSlashDate(dateToken) {
            return date
        }
        return nil
    }

    /// Compute non-negative avatar age in whole days from `bornOn`, or `nil`
    /// when `bornOn` is missing or unparseable.
    public static func ageDays(from rawBornOn: String?, referenceDate: Date = Date()) -> Int? {
        guard let bornDate = parseDate(from: rawBornOn) else { return nil }
        let delta = referenceDate.timeIntervalSince(bornDate)
        if !delta.isFinite { return nil }
        if delta <= 0 { return 0 }
        return Int(floor(delta / secondsPerDay))
    }

    /// Returns `true` when the resident's age is strictly younger than
    /// `thresholdDays` (and `thresholdDays > 0`).
    public static func isYoungAvatar(ageDays: Int?, thresholdDays: Int) -> Bool {
        guard thresholdDays > 0, let ageDays, ageDays >= 0 else { return false }
        return ageDays < thresholdDays
    }

    /// Format a compact age badge string (e.g. `"5d"`, `"0d"`).
    public static func ageBadgeText(ageDays: Int?) -> String? {
        guard let ageDays, ageDays >= 0 else { return nil }
        return "\(ageDays)d"
    }

    private static func parseYearMonthDay(_ token: String, separator: Character) -> Date? {
        let parts = token.split(separator: separator, omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        return makeUtcDate(year: year, month: month, day: day)
    }

    private static func parseSlashDate(_ token: String) -> Date? {
        let parts = token.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        if parts[0].count == 4,
           let year = Int(parts[0]),
           let month = Int(parts[1]),
           let day = Int(parts[2]) {
            return makeUtcDate(year: year, month: month, day: day)
        }
        if parts[2].count == 4,
           let month = Int(parts[0]),
           let day = Int(parts[1]),
           let year = Int(parts[2]) {
            return makeUtcDate(year: year, month: month, day: day)
        }
        return nil
    }

    private static func makeUtcDate(year: Int, month: Int, day: Int) -> Date? {
        guard (1990 ... 9999).contains(year),
              (1 ... 12).contains(month),
              (1 ... 31).contains(day) else {
            return nil
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = 0
        components.minute = 0
        components.second = 0
        guard let date = calendar.date(from: components) else { return nil }
        // Verify calendar did not silently roll over an invalid day (e.g. Feb 30).
        let roundTrip = calendar.dateComponents([.year, .month, .day], from: date)
        guard roundTrip.year == year, roundTrip.month == month, roundTrip.day == day else {
            return nil
        }
        return date
    }
}

// MARK: - Radar Sweep Diff Engine

/// Pure-Swift stateful diff engine comparing consecutive `MinimapSnapshot`
/// updates to emit range-crossing and young-avatar alerts without false
/// bursts on login or region teleports.
public struct RadarAlertEngine: Equatable, Sendable {
    public static let chatRangeMetres: Double = 20.0
    public static let defaultDrawRangeMetres: Double = 128.0
    public static let defaultTeleportSuppressionSeconds: TimeInterval = 5.0

    private static let residentKinds: Set<MinimapMarkerKind> = [.friend, .other, .party]

    private struct TrackedResident: Equatable, Sendable {
        let id: String
        let name: String
        let inChatRange: Bool
        let inDrawRange: Bool
        let lastDistanceMetres: Double?
    }

    private var currentRegionKey: String?
    private var hasBaseline = false
    private var suppressionDeadline: TimeInterval?
    private var trackedResidents: [String: TrackedResident] = [:]
    private var alertedYoungResidentIds: Set<String> = []

    public init() {}

    /// Clears all baseline, region, and young-avatar alert state (called on
    /// logout or session disconnect).
    public mutating func reset() {
        currentRegionKey = nil
        hasBaseline = false
        suppressionDeadline = nil
        trackedResidents = [:]
        alertedYoungResidentIds = []
    }

    /// Compares `snapshot` against the previously observed resident state and
    /// returns any enabled range-crossing alerts.
    ///
    /// On the first sweep after `reset()` or after a region change, the engine
    /// initializes its baseline silently (and continues absorbing initial
    /// arrivals for `gracePeriodSeconds`) so login and teleport arrivals do not
    /// trigger a burst of false enter alerts.
    mutating func processSnapshot(
        _ snapshot: MinimapSnapshot,
        settings: RadarAlertSettings,
        drawRangeMetres: Double = RadarAlertEngine.defaultDrawRangeMetres,
        now: TimeInterval = 0,
        gracePeriodSeconds: TimeInterval = RadarAlertEngine.defaultTeleportSuppressionSeconds,
        displayNameTransform: ((String?) -> String)? = nil
    ) -> [RadarAlertEvent] {
        let regionKey = Self.regionKey(for: snapshot)
        if regionKey != currentRegionKey {
            currentRegionKey = regionKey
            hasBaseline = false
            suppressionDeadline = now + max(0, gracePeriodSeconds)
            trackedResidents = [:]
            alertedYoungResidentIds = []
        }

        let effectiveDrawRange = (drawRangeMetres.isFinite && drawRangeMetres > 0)
            ? drawRangeMetres
            : Self.defaultDrawRangeMetres

        var current: [String: TrackedResident] = [:]
        for marker in snapshot.markers where Self.residentKinds.contains(marker.kind) {
            let resolvedName: String
            if let displayNameTransform {
                resolvedName = displayNameTransform(marker.name)
            } else {
                let trimmed = marker.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                resolvedName = trimmed.isEmpty ? "Unknown resident" : trimmed
            }
            let distance = Self.validDistance(marker.distanceMetres)
            let inChat = distance.map { $0 <= Self.chatRangeMetres } ?? false
            let inDraw = distance.map { $0 <= effectiveDrawRange } ?? false
            current[marker.id] = TrackedResident(
                id: marker.id,
                name: resolvedName,
                inChatRange: inChat,
                inDrawRange: inDraw,
                lastDistanceMetres: distance
            )
        }

        let inGraceWindow = suppressionDeadline.map { now < $0 } ?? false
        if !hasBaseline || inGraceWindow {
            trackedResidents = current
            hasBaseline = true
            return []
        }

        var events: [RadarAlertEvent] = []

        // Check arrivals and range transitions for currently present residents.
        let sortedCurrent = current.values.sorted { lhs, rhs in
            if lhs.name != rhs.name {
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
            return lhs.id < rhs.id
        }

        for resident in sortedCurrent {
            if let previous = trackedResidents[resident.id] {
                if !previous.inDrawRange && resident.inDrawRange && settings.reportDrawRangeEnter {
                    events.append(RadarAlertEvent(
                        residentId: resident.id,
                        residentName: resident.name,
                        kind: .range(band: .draw, transition: .entered, distanceMetres: resident.lastDistanceMetres)
                    ))
                } else if previous.inDrawRange && !resident.inDrawRange && settings.reportDrawRangeLeave {
                    events.append(RadarAlertEvent(
                        residentId: resident.id,
                        residentName: resident.name,
                        kind: .range(band: .draw, transition: .left, distanceMetres: resident.lastDistanceMetres)
                    ))
                }

                if !previous.inChatRange && resident.inChatRange && settings.reportChatRangeEnter {
                    events.append(RadarAlertEvent(
                        residentId: resident.id,
                        residentName: resident.name,
                        kind: .range(band: .chat, transition: .entered, distanceMetres: resident.lastDistanceMetres)
                    ))
                } else if previous.inChatRange && !resident.inChatRange && settings.reportChatRangeLeave {
                    events.append(RadarAlertEvent(
                        residentId: resident.id,
                        residentName: resident.name,
                        kind: .range(band: .chat, transition: .left, distanceMetres: resident.lastDistanceMetres)
                    ))
                }
            } else {
                if settings.reportRegionEnter {
                    events.append(RadarAlertEvent(
                        residentId: resident.id,
                        residentName: resident.name,
                        kind: .range(band: .region, transition: .entered, distanceMetres: resident.lastDistanceMetres)
                    ))
                }
                if resident.inDrawRange && settings.reportDrawRangeEnter {
                    events.append(RadarAlertEvent(
                        residentId: resident.id,
                        residentName: resident.name,
                        kind: .range(band: .draw, transition: .entered, distanceMetres: resident.lastDistanceMetres)
                    ))
                }
                if resident.inChatRange && settings.reportChatRangeEnter {
                    events.append(RadarAlertEvent(
                        residentId: resident.id,
                        residentName: resident.name,
                        kind: .range(band: .chat, transition: .entered, distanceMetres: resident.lastDistanceMetres)
                    ))
                }
            }
        }

        // Check departures for residents no longer present in the region.
        let departed = trackedResidents.values
            .filter { current[$0.id] == nil }
            .sorted { lhs, rhs in
                if lhs.name != rhs.name {
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                }
                return lhs.id < rhs.id
            }

        for previous in departed {
            if previous.inChatRange && settings.reportChatRangeLeave {
                events.append(RadarAlertEvent(
                    residentId: previous.id,
                    residentName: previous.name,
                    kind: .range(band: .chat, transition: .left, distanceMetres: nil)
                ))
            }
            if previous.inDrawRange && settings.reportDrawRangeLeave {
                events.append(RadarAlertEvent(
                    residentId: previous.id,
                    residentName: previous.name,
                    kind: .range(band: .draw, transition: .left, distanceMetres: nil)
                ))
            }
            if settings.reportRegionLeave {
                events.append(RadarAlertEvent(
                    residentId: previous.id,
                    residentName: previous.name,
                    kind: .range(band: .region, transition: .left, distanceMetres: nil)
                ))
            }
        }

        trackedResidents = current
        return events
    }

    /// Evaluates whether a resident's cached `bornOn` date should trigger a
    /// young-avatar alert. Fires at most once per resident per region visit.
    public mutating func evaluateYoungAvatarAlert(
        residentId: String,
        residentName: String,
        bornOn: String?,
        settings: RadarAlertSettings,
        referenceDate: Date = Date()
    ) -> RadarAlertEvent? {
        guard settings.ageAlertEnabled else { return nil }
        guard !alertedYoungResidentIds.contains(residentId) else { return nil }
        guard let ageDays = RadarAvatarAgeParser.ageDays(from: bornOn, referenceDate: referenceDate) else {
            return nil
        }
        guard RadarAvatarAgeParser.isYoungAvatar(ageDays: ageDays, thresholdDays: settings.ageAlertThresholdDays) else {
            return nil
        }
        alertedYoungResidentIds.insert(residentId)
        return RadarAlertEvent(
            residentId: residentId,
            residentName: residentName,
            kind: .youngAvatar(ageDays: ageDays, thresholdDays: settings.ageAlertThresholdDays)
        )
    }

    private static func regionKey(for snapshot: MinimapSnapshot) -> String {
        if snapshot.regionHandle != 0 {
            return "handle:\(snapshot.regionHandle)"
        }
        let name = snapshot.regionName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return "name:\(name)"
    }

    private static func validDistance(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }
}

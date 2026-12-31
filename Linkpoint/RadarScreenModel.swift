// RadarScreenModel.swift — Pure-Swift model, projection, hit-testing,
// action routing, and VoiceOver spatial summary for RadarScreenView.
//
// Keeps all geometry delegated to `RadarMapGeometry` (no duplicated
// coordinate math) and stays free of UIKit / linkpoint_base /
// SessionBridge dependencies so both SwiftPM (`LinkpointCore`) and
// Xcode (`Linkpoint`) unit tests exercise the exact same code.

import CoreGraphics
import Foundation

/// Saturating Double -> Int rounding for radar labels and hit-test
/// coordinates. Marker positions/distances come from the grid and
/// are not range-checked on the way in: a finite `1e30` distance
/// passes the `isFinite` guards below and a NaN/inf coordinate
/// reaches the hit-test conversion, and bare `Int(_:)` traps on
/// all of those. In-range rounding is unchanged.
enum RadarScreenIntPolicy {
    static func rounded(_ value: Double) -> Int {
        guard value.isFinite else {
            if value.isNaN { return 0 }
            return value > 0 ? Int.max : Int.min
        }
        if value >= Double(Int.max) { return Int.max }
        if value <= Double(Int.min) { return Int.min }
        return Int(value.rounded())
    }
}

// MARK: - Resident row & canvas dot models

/// Filter modes for the nearby residents list on Radar, matching Android's `RadarAvatarFilter`.
enum RadarAvatarFilter: String, CaseIterable, Identifiable, Equatable, Hashable {
    case all
    case chatRange
    case friends
    case sameAltitude

    var id: String { rawValue }
}

/// Sort modes for the nearby residents list on Radar, matching Android's `RadarAvatarSort`.
enum RadarAvatarSort: String, CaseIterable, Identifiable, Equatable, Hashable {
    case distance
    case name
    case altitude
    case friendsFirst

    var id: String { rawValue }
}

/// One nearby resident shown on the radar scope and in the
/// resident list below it.
struct RadarResident: Identifiable, Equatable {
    let id: String
    let uuid: UUID?
    let name: String?
    let kind: MinimapMarkerKind
    let x: Double
    let y: Double
    let z: Double
    let distanceMetres: Double?
    let bearingDegrees: Double?
    let altitudeMark: MinimapAltitudeMark
    let ageDays: Int?
    let isYoungAvatarAlert: Bool
    let firstSeenAt: Date?
    let isTyping: Bool
    let isSitting: Bool

    init(
        id: String,
        name: String?,
        kind: MinimapMarkerKind,
        x: Double,
        y: Double,
        z: Double,
        distanceMetres: Double?,
        bearingDegrees: Double?,
        altitudeMark: MinimapAltitudeMark,
        ageDays: Int? = nil,
        isYoungAvatarAlert: Bool = false,
        firstSeenAt: Date? = nil,
        isTyping: Bool = false,
        isSitting: Bool = false
    ) {
        self.id = id
        // Session 1973 (iOS): the nil UUID parses
        // successfully, but it is no agent identity
        // (mirror cycle 1078 contact gate): a nil-id
        // radar resident must not pass hasValidUUID /
        // action guards addressed to the nil agent.
        self.uuid = RadarResident.isNilUUIDString(id)
            ? nil : UUID(uuidString: id)
        self.name = name
        self.kind = kind
        self.x = x
        self.y = y
        self.z = z
        self.distanceMetres = distanceMetres
        self.bearingDegrees = bearingDegrees
        self.altitudeMark = altitudeMark
        self.ageDays = ageDays
        self.isYoungAvatarAlert = isYoungAvatarAlert
        self.firstSeenAt = firstSeenAt
        self.isTyping = isTyping
        self.isSitting = isSitting
    }

    init(
        marker: MinimapMarker,
        ageDays: Int? = nil,
        isYoungAvatarAlert: Bool = false,
        firstSeenAt: Date? = nil,
        isTyping: Bool? = nil,
        isSitting: Bool? = nil
    ) {
        self.init(
            id: marker.id,
            name: marker.name,
            kind: marker.kind,
            x: marker.x,
            y: marker.y,
            z: marker.z,
            distanceMetres: marker.distanceMetres,
            bearingDegrees: marker.bearingDegrees,
            altitudeMark: marker.altitudeMark,
            ageDays: ageDays,
            isYoungAvatarAlert: isYoungAvatarAlert,
            firstSeenAt: firstSeenAt ?? marker.firstSeenAt,
            isTyping: isTyping ?? marker.isTyping,
            isSitting: isSitting ?? marker.isSitting
        )
    }

    /// Mirror cycle 1082 (Android 90887b1a
    /// nearbyWithIdentity): the nil UUID is no
    /// identity. A nil-id resident cannot be
    /// counted, keyed, selected or acted on, and
    /// duplicate nil entries collide on the list
    /// key, so every radar/people surface drops
    /// it. Partial-zero ids are real and kept;
    /// unparseable legacy ids are kept verbatim
    /// (no invented validation -- s1973 action
    /// guards still refuse them).
    static func isNilUUIDString(_ id: String) -> Bool {
        UUID(uuidString: id)?.uuidString.lowercased()
            == "00000000-0000-0000-0000-000000000000"
    }

    var isNilIdentity: Bool {
        RadarResident.isNilUUIDString(id)
    }

    var isFriend: Bool { kind == .friend }
    var isParty: Bool { kind == .party }

    /// Compact avatar age badge text (e.g. `"12d"`), or `nil` when not loaded.
    var ageBadgeText: String? {
        RadarAvatarAgeParser.ageBadgeText(ageDays: ageDays)
    }

    /// Compact seen-duration text (e.g. `"45s"`, `"3m"`, `"1h 20m"`), or `nil` when unknown.
    func seenDurationText(referenceDate: Date = Date()) -> String? {
        RadarScreenModel.formatSeenDuration(since: firstSeenAt, referenceDate: referenceDate)
    }

    /// Display name with a safe fallback when the grid has not
    /// resolved the resident's name yet.
    var displayName: String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Unknown resident" : trimmed
    }

    /// Rounded metre label for the row, or "—" when unknown.
    var distanceText: String {
        guard let distanceMetres, distanceMetres.isFinite, distanceMetres >= 0 else {
            return "—"
        }
        return "\(RadarScreenIntPolicy.rounded(distanceMetres)) m"
    }

    /// 8-point compass direction when bearing is known.
    var bearingWord: String? {
        guard let bearingDegrees, bearingDegrees.isFinite else { return nil }
        return MinimapGeometry.directionWord(bearingDegrees: bearingDegrees)
    }

    /// Relative altitude glyph (`^` above, `v` below, empty within ±10 m).
    var altitudeGlyph: String { altitudeMark.glyph }

    /// Spoken altitude phrase for VoiceOver.
    var altitudeSpoken: String? {
        switch altitudeMark {
        case .none: return nil
        case .above: return "above"
        case .below: return "below"
        }
    }

    /// Accessible button label for the resident row: name, friend/party
    /// indicator, avatar age warning, distance, bearing, and relative altitude.
    var accessibilityLabel: String {
        var parts: [String] = [displayName]
        if isFriend {
            parts.append("Friend")
        } else if isParty {
            parts.append("Party")
        }
        if let ageDays, ageDays >= 0 {
            let unit = ageDays == 1 ? "day" : "days"
            if isYoungAvatarAlert {
                parts.append("young avatar warning, \(ageDays) \(unit) old")
            } else {
                parts.append("\(ageDays) \(unit) old")
            }
        }
        if let distanceMetres, distanceMetres.isFinite, distanceMetres >= 0 {
            let meters = RadarScreenIntPolicy.rounded(distanceMetres)
            let unit = meters == 1 ? "meter" : "meters"
            parts.append("\(meters) \(unit)")
        } else {
            parts.append("distance unknown")
        }
        if let bearingWord {
            parts.append(bearingWord)
        }
        if let altitudeSpoken {
            parts.append(altitudeSpoken)
        }
        if isTyping {
            parts.append("typing")
        }
        if isSitting {
            parts.append("sitting")
        }
        return parts.joined(separator: ", ")
    }
}

/// A resident projected onto the radar scope canvas via
/// `RadarMapGeometry.regionCoordsToCanvasOffset`.
struct RadarCanvasDot: Identifiable, Equatable {
    var id: String { resident.id }
    let resident: RadarResident
    let canvasX: Float
    let canvasY: Float
}

/// Value-typed 3D coordinates for equatable action results.
struct RadarCoords: Equatable {
    let x: Float
    let y: Float
    let z: Float
}

// MARK: - Resident actions & availability

/// Social and spatial actions available from the radar resident
/// action sheet.
enum RadarActionKind: String, CaseIterable, Equatable, Hashable {
    case instantMessage
    case pay
    case teleportToAvatar
    case follow
    case profile
    case mute

    var title: String {
        switch self {
        case .instantMessage: return "Send IM"
        case .pay: return "Pay L$"
        case .teleportToAvatar: return "Teleport to Avatar"
        case .follow: return "Follow"
        case .profile: return "View Profile"
        case .mute: return "Mute"
        }
    }
}

/// Runtime availability for each resident action. When a base
/// framework export for profile, mute, or direct teleport is absent
/// at runtime, `disabledReason(for:)` returns an explicit user-facing
/// explanation rather than failing silently.
struct RadarActionAvailability: Equatable {
    var isConnected: Bool
    var hasSelfPosition: Bool
    var hasValidUUID: Bool
    var directTeleportSupported: Bool
    var profileLookupSupported: Bool
    var avatarMuteSupported: Bool
    var isFollowingTarget: Bool

    static let profileMissingExportReason =
        "Resident profile lookup is unavailable in this build (linkpoint_base profile export not yet available)."
    static let muteMissingExportReason =
        "Avatar mute is unavailable in this build (linkpoint_base resident mute-list export not yet available)."
    static let directTeleportMissingExportReason =
        "Direct teleport to avatar is unavailable in this build (linkpoint_base direct teleport export not yet available)."

    func isEnabled(_ action: RadarActionKind) -> Bool {
        disabledReason(for: action) == nil
    }

    func followChipLabel(in locale: Locale) -> String {
        PeoplePresenceAndFollowLabels.localized(in: locale)
            .followLabel(isFollowing: isFollowingTarget)
    }

    func disabledReason(for action: RadarActionKind) -> String? {
        guard isConnected else {
            return "Not connected to a session."
        }
        switch action {
        case .instantMessage:
            return hasValidUUID ? nil : "Resident ID is unavailable for instant messaging."
        case .pay:
            return hasValidUUID ? nil : "Resident ID is unavailable for L$ payments."
        case .teleportToAvatar:
            if !directTeleportSupported {
                return Self.directTeleportMissingExportReason
            }
            return hasSelfPosition ? nil : "Current region position is not available yet."
        case .follow:
            if isFollowingTarget { return nil }
            guard hasValidUUID else {
                return "Resident ID is unavailable for following."
            }
            return hasSelfPosition ? nil : "Current region position is not available yet."
        case .profile:
            if !profileLookupSupported {
                return Self.profileMissingExportReason
            }
            return hasValidUUID ? nil : "Resident ID is unavailable for profile lookup."
        case .mute:
            if !avatarMuteSupported {
                return Self.muteMissingExportReason
            }
            return hasValidUUID ? nil : "Resident ID is unavailable for muting."
        }
    }
}

/// Result of routing a resident action from the radar action sheet.
enum RadarActionDispatchResult: Equatable {
    case sentInstantMessage(partnerId: UUID, text: String)
    case openedPayment(PaymentTarget)
    case startedTeleport(destination: String, coords: RadarCoords)
    case startedFollow(targetId: UUID, targetName: String)
    case stoppedFollow
    case requestedProfile(agentId: UUID)
    case mutedAvatar(agentId: UUID)
    case disabled(reason: String)
    case failed(reason: String)
}

/// Pure closure table used by `RadarScreenModel.routeAction` so
/// unit tests can verify action sheet routing without UIKit or
/// `SessionBridge`.
struct RadarActionHandlers {
    var sendInstantMessage: (UUID, String) -> Bool
    /// RLVa `@sendim=n` blocked-send notice for a target, or
    /// nil when the IM may be sent (session 1478, s1477
    /// residue). Consulted only after a refused send, so a
    /// per-target `@sendim:<uuid>=add` exception (nil) keeps
    /// the generic failure wording and a blocked target
    /// reports the restriction, never a fake send failure.
    var imSendBlockedNotice: (UUID) -> String?
    var openPaymentModal: (PaymentTarget) -> Void
    var teleportToAvatar: (RadarResident, RadarCoords) -> String?
    var followAvatar: (UUID, String?, (x: Float, y: Float, z: Float)) -> Bool
    var stopFollowing: () -> Void
    var requestProfile: (UUID, String?) -> RadarActionDispatchResult
    var muteAvatar: (UUID, String?) -> RadarActionDispatchResult

    init(
        sendInstantMessage: @escaping (UUID, String) -> Bool = { _, _ in false },
        imSendBlockedNotice: @escaping (UUID) -> String? = { _ in nil },
        openPaymentModal: @escaping (PaymentTarget) -> Void = { _ in },
        teleportToAvatar: @escaping (RadarResident, RadarCoords) -> String? = { _, _ in nil },
        followAvatar: @escaping (UUID, String?, (x: Float, y: Float, z: Float)) -> Bool = { _, _, _ in false },
        stopFollowing: @escaping () -> Void = {},
        requestProfile: @escaping (UUID, String?) -> RadarActionDispatchResult = { _, _ in
            .disabled(reason: RadarActionAvailability.profileMissingExportReason)
        },
        muteAvatar: @escaping (UUID, String?) -> RadarActionDispatchResult = { _, _ in
            .disabled(reason: RadarActionAvailability.muteMissingExportReason)
        }
    ) {
        self.sendInstantMessage = sendInstantMessage
        self.imSendBlockedNotice = imSendBlockedNotice
        self.openPaymentModal = openPaymentModal
        self.teleportToAvatar = teleportToAvatar
        self.followAvatar = followAvatar
        self.stopFollowing = stopFollowing
        self.requestProfile = requestProfile
        self.muteAvatar = muteAvatar
    }
}

// MARK: - Pure RadarScreenModel helpers

enum RadarScreenModel {
    /// Default touch hit radius on the radar canvas (22 pt radius =
    /// 44 pt diameter, meeting iOS minimum touch target guidelines).
    static let defaultHitRadiusPx: Float = 22

    /// Local Say chat range in metres (matches Android `RadarAccessibility.SAY_RANGE_METERS`).
    static let chatRangeMetres: Double = 20.0

    /// Same-altitude threshold in metres (matches the 4 m coarse-location z quantization step).
    static let sameAltitudeThresholdMetres: Double = 4.0

    /// Avatar marker kinds shown on the radar (excludes self, ping
    /// pins, and waypoint flags).
    private static let residentKinds: Set<MinimapMarkerKind> = [.friend, .other, .party]

    private static let compassDirections = [
        "North", "North-East", "East", "South-East",
        "South", "South-West", "West", "North-West",
    ]

    static func effectiveAvatarSearchQuery(_ query: String, hideNames: Bool) -> String {
        hideNames ? "" : query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func effectiveAvatarFilter(
        _ filter: RadarAvatarFilter,
        hideLocation: Bool
    ) -> RadarAvatarFilter {
        if hideLocation && filter == .sameAltitude {
            return .all
        }
        return filter
    }

    static func effectiveAvatarSort(
        _ sort: RadarAvatarSort,
        hideNames: Bool,
        hideLocation: Bool
    ) -> RadarAvatarSort {
        if hideNames && sort == .name {
            return .distance
        }
        if hideLocation && sort == .altitude {
            return .distance
        }
        return sort
    }

    static func isSameAltitude(targetZ: Double, selfZ: Double) -> Bool {
        guard targetZ.isFinite, selfZ.isFinite else { return false }
        let delta = abs(targetZ - selfZ)
        return delta.isFinite && delta <= sameAltitudeThresholdMetres
    }

    static func formatSeenDuration(since firstSeenAt: Date?, referenceDate: Date = Date()) -> String? {
        guard let firstSeenAt else { return nil }
        let elapsed = referenceDate.timeIntervalSince(firstSeenAt)
        guard elapsed.isFinite else { return nil }
        let totalSeconds = max(0, RadarScreenIntPolicy.rounded(elapsed))
        if totalSeconds < 60 {
            return "\(totalSeconds)s"
        }
        let totalMinutes = totalSeconds / 60
        if totalMinutes < 60 {
            return "\(totalMinutes)m"
        }
        let hours = totalMinutes / 60
        let remainingMinutes = totalMinutes % 60
        if remainingMinutes == 0 {
            return "\(hours)h"
        }
        return "\(hours)h \(remainingMinutes)m"
    }

    /// Filter and sort nearby residents matching Android's `RadarFilterSortLogic.filterAndSortAvatars`,
    /// enforcing RLVa `@shownames=n` (`hideNames`) and `@showloc=n` (`hideLocation`) gates so
    /// restricted names or altitudes never leak via search, filter chips, or sort order.
    static func filterAndSortResidents(
        _ residents: [RadarResident],
        query: String = "",
        filter: RadarAvatarFilter = .all,
        sort: RadarAvatarSort = .distance,
        selfZ: Double? = nil,
        hideNames: Bool = false,
        hideLocation: Bool = false
    ) -> [RadarResident] {
        let needle = effectiveAvatarSearchQuery(query, hideNames: hideNames).lowercased()
        let activeFilter = effectiveAvatarFilter(filter, hideLocation: hideLocation)
        let activeSort = effectiveAvatarSort(sort, hideNames: hideNames, hideLocation: hideLocation)

        let filtered = residents.filter { resident in
            if !needle.isEmpty {
                let candidate = (resident.name ?? "").lowercased()
                if !candidate.contains(needle) {
                    return false
                }
            }
            switch activeFilter {
            case .all:
                return true
            case .chatRange:
                guard let dist = resident.distanceMetres, dist.isFinite, dist >= 0 else {
                    return false
                }
                return dist <= chatRangeMetres
            case .friends:
                return resident.isFriend
            case .sameAltitude:
                guard let selfZ else { return false }
                return isSameAltitude(targetZ: resident.z, selfZ: selfZ)
            }
        }

        return filtered.sorted { lhs, rhs in
            let ld = lhs.distanceMetres?.isFinite == true ? (lhs.distanceMetres ?? .greatestFiniteMagnitude) : .greatestFiniteMagnitude
            let rd = rhs.distanceMetres?.isFinite == true ? (rhs.distanceMetres ?? .greatestFiniteMagnitude) : .greatestFiniteMagnitude

            func compareNames(_ a: RadarResident, _ b: RadarResident) -> ComparisonResult {
                let an = a.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let bn = b.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if an.isEmpty && bn.isEmpty { return .orderedSame }
                if an.isEmpty { return .orderedDescending }
                if bn.isEmpty { return .orderedAscending }
                return an.localizedCaseInsensitiveCompare(bn)
            }

            func tieBreak(_ a: RadarResident, _ b: RadarResident) -> Bool {
                if !hideNames {
                    let cmp = compareNames(a, b)
                    if cmp != .orderedSame { return cmp == .orderedAscending }
                }
                return a.id < b.id
            }

            switch activeSort {
            case .distance:
                if ld != rd { return ld < rd }
                return tieBreak(lhs, rhs)
            case .name:
                let cmp = compareNames(lhs, rhs)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                if ld != rd { return ld < rd }
                return lhs.id < rhs.id
            case .altitude:
                let lDelta: Double
                let rDelta: Double
                if let selfZ, selfZ.isFinite {
                    lDelta = lhs.z.isFinite ? (lhs.z - selfZ) : .greatestFiniteMagnitude
                    rDelta = rhs.z.isFinite ? (rhs.z - selfZ) : .greatestFiniteMagnitude
                } else {
                    lDelta = lhs.z.isFinite ? lhs.z : .greatestFiniteMagnitude
                    rDelta = rhs.z.isFinite ? rhs.z : .greatestFiniteMagnitude
                }
                let lAbs = lDelta.isFinite ? abs(lDelta) : .greatestFiniteMagnitude
                let rAbs = rDelta.isFinite ? abs(rDelta) : .greatestFiniteMagnitude
                if lAbs != rAbs { return lAbs < rAbs }
                if lDelta != rDelta { return lDelta < rDelta }
                if ld != rd { return ld < rd }
                return tieBreak(lhs, rhs)
            case .friendsFirst:
                if lhs.isFriend != rhs.isFriend { return lhs.isFriend }
                if ld != rd { return ld < rd }
                return tieBreak(lhs, rhs)
            }
        }
    }

    /// Extract nearby residents from a `MinimapSnapshot`, sorted by
    /// distance ascending (nearest first; nil distance last; name/id
    /// tie-breaker for deterministic ordering).
    static func residents(from snapshot: MinimapSnapshot) -> [RadarResident] {
        snapshot.markers
            .filter {
                residentKinds.contains($0.kind)
                    && !RadarResident.isNilUUIDString($0.id)
            }
            .map { RadarResident(marker: $0) }
            .sorted { lhs, rhs in
                let ld = lhs.distanceMetres ?? .greatestFiniteMagnitude
                let rd = rhs.distanceMetres ?? .greatestFiniteMagnitude
                if ld != rd { return ld < rd }
                if lhs.displayName != rhs.displayName {
                    return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
                }
                return lhs.id < rhs.id
            }
    }

    /// Project the self position to unit canvas coordinates (0...1)
    /// for `RadarScopeOverlayView.selfPoint` via
    /// `RadarMapGeometry.regionCoordsToCanvasOffset`.
    static func selfCanvasUnitPoint(
        from snapshot: MinimapSnapshot?,
        fallback: CGPoint = CGPoint(x: 0.5, y: 0.5)
    ) -> CGPoint {
        guard let selfPos = snapshot?.selfPosition,
              selfPos.x.isFinite, selfPos.y.isFinite else {
            return fallback
        }
        let offset = RadarMapGeometry.regionCoordsToCanvasOffset(
            regionX: Float(selfPos.x),
            regionY: Float(selfPos.y),
            canvasWidth: 1,
            canvasHeight: 1
        )
        return CGPoint(x: CGFloat(offset.x), y: CGFloat(offset.y))
    }

    /// Project the self position onto a radar canvas of the given
    /// pixel dimensions via `RadarMapGeometry.regionCoordsToCanvasOffset`.
    static func selfCanvasPoint(
        from snapshot: MinimapSnapshot?,
        canvasWidth: Float,
        canvasHeight: Float
    ) -> (x: Float, y: Float)? {
        guard let selfPos = snapshot?.selfPosition,
              selfPos.x.isFinite, selfPos.y.isFinite,
              canvasWidth > 0, canvasHeight > 0 else {
            return nil
        }
        return RadarMapGeometry.regionCoordsToCanvasOffset(
            regionX: Float(selfPos.x),
            regionY: Float(selfPos.y),
            canvasWidth: canvasWidth,
            canvasHeight: canvasHeight
        )
    }

    /// Project every nearby resident onto the radar canvas using
    /// `RadarMapGeometry.regionCoordsToCanvasOffset`.
    static func projectedDots(
        from residents: [RadarResident],
        canvasWidth: Float,
        canvasHeight: Float
    ) -> [RadarCanvasDot] {
        guard canvasWidth > 0, canvasHeight > 0 else { return [] }
        return residents.filter { !$0.isNilIdentity }.map { resident in
            let offset = RadarMapGeometry.regionCoordsToCanvasOffset(
                regionX: Float(resident.x),
                regionY: Float(resident.y),
                canvasWidth: canvasWidth,
                canvasHeight: canvasHeight
            )
            return RadarCanvasDot(
                resident: resident,
                canvasX: offset.x,
                canvasY: offset.y
            )
        }
    }

    /// Hit-test a canvas tap against nearby residents using
    /// `RadarMapGeometry.hitTestAvatarOnCanvas`.
    static func hitTestResident(
        tapX: Float,
        tapY: Float,
        canvasWidth: Float,
        canvasHeight: Float,
        residents: [RadarResident],
        hitRadiusPx: Float = defaultHitRadiusPx
    ) -> RadarResident? {
        guard canvasWidth > 0, canvasHeight > 0, !residents.isEmpty else {
            return nil
        }
        var lookup: [UUID: RadarResident] = [:]
        var nearby: [RadarNearbyAvatar] = []
        nearby.reserveCapacity(residents.count)
        for resident in residents where !resident.isNilIdentity {
            let key = resident.uuid ?? UUID()
            lookup[key] = resident
            nearby.append(RadarNearbyAvatar(
                id: key,
                name: resident.name,
                x: RadarScreenIntPolicy.rounded(resident.x),
                y: RadarScreenIntPolicy.rounded(resident.y),
                z: RadarScreenIntPolicy.rounded(resident.z)
            ))
        }
        guard let hit = RadarMapGeometry.hitTestAvatarOnCanvas(
            tapX: tapX,
            tapY: tapY,
            canvasWidth: canvasWidth,
            canvasHeight: canvasHeight,
            nearby: nearby,
            hitRadiusPx: hitRadiusPx
        ) else {
            return nil
        }
        return lookup[hit.id]
    }

    /// Compute a teleport-to-avatar destination exclusively via
    /// `RadarMapGeometry.teleportToAvatarDestination`.
    static func teleportDestination(
        for resident: RadarResident,
        myPosition: (x: Double, y: Double, z: Double),
        targetIsCoarse: Bool = true
    ) -> RadarCoords {
        let dest = RadarMapGeometry.teleportToAvatarDestination(
            target: (x: Float(resident.x), y: Float(resident.y), z: Float(resident.z)),
            myPosition: (x: Float(myPosition.x), y: Float(myPosition.y), z: Float(myPosition.z)),
            targetIsCoarse: targetIsCoarse
        )
        return RadarCoords(x: dest.x, y: dest.y, z: dest.z)
    }

    /// Route a resident action sheet selection through availability
    /// checks and the supplied session handlers.
    static func routeAction(
        _ action: RadarActionKind,
        for resident: RadarResident,
        availability: RadarActionAvailability,
        myPosition: (x: Double, y: Double, z: Double)? = nil,
        messageText: String = "",
        targetIsCoarse: Bool = true,
        handlers: RadarActionHandlers
    ) -> RadarActionDispatchResult {
        if let reason = availability.disabledReason(for: action) {
            return .disabled(reason: reason)
        }
        switch action {
        case .instantMessage:
            guard let uuid = resident.uuid else {
                return .disabled(reason: "Resident ID is unavailable for instant messaging.")
            }
            let trimmed = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return .failed(reason: "Enter a message before sending.")
            }
            if handlers.sendInstantMessage(uuid, trimmed) {
                return .sentInstantMessage(partnerId: uuid, text: trimmed)
            }
            return .failed(
                reason: handlers.imSendBlockedNotice(uuid)
                    ?? "Could not send instant message."
            )

        case .pay:
            guard let uuid = resident.uuid else {
                return .disabled(reason: "Resident ID is unavailable for L$ payments.")
            }
            let target = PaymentTarget.resident(id: uuid, name: resident.displayName)
            handlers.openPaymentModal(target)
            return .openedPayment(target)

        case .teleportToAvatar:
            guard let myPosition else {
                return .disabled(reason: "Current region position is not available yet.")
            }
            let coords = teleportDestination(
                for: resident,
                myPosition: myPosition,
                targetIsCoarse: targetIsCoarse
            )
            if let destination = handlers.teleportToAvatar(resident, coords) {
                return .startedTeleport(destination: destination, coords: coords)
            }
            return .failed(reason: "Could not start teleport to \(resident.displayName).")

        case .follow:
            if availability.isFollowingTarget {
                handlers.stopFollowing()
                return .stoppedFollow
            }
            guard let uuid = resident.uuid else {
                return .disabled(reason: "Resident ID is unavailable for following.")
            }
            let targetPos = (x: Float(resident.x), y: Float(resident.y), z: Float(resident.z))
            if handlers.followAvatar(uuid, resident.name, targetPos) {
                return .startedFollow(targetId: uuid, targetName: resident.displayName)
            }
            return .failed(reason: "\(resident.displayName) is not nearby to follow.")

        case .profile:
            guard let uuid = resident.uuid else {
                return .disabled(reason: "Resident ID is unavailable for profile lookup.")
            }
            return handlers.requestProfile(uuid, resident.name)

        case .mute:
            guard let uuid = resident.uuid else {
                return .disabled(reason: "Resident ID is unavailable for muting.")
            }
            return handlers.muteAvatar(uuid, resident.name)
        }
    }

    /// VoiceOver spatial summary matching `RadarAccessibility.summarizeMinimap`
    /// verbatim (pure Swift, no UIKit dependency so `LinkpointCore`
    /// tests can verify it directly alongside iOS).
    static func spatialSummary(from snapshot: MinimapSnapshot?) -> String {
        guard let snapshot else {
            return "Region radar: not connected"
        }
        let avatars = snapshot.markers.filter {
            [.selfMarker, .friend, .other, .party].contains($0.kind)
                && !RadarResident.isNilUUIDString($0.id)
        }
        if avatars.isEmpty {
            return "Region radar: 0 other avatars nearby"
        }
        let countLabel = avatars.count == 1
            ? "1 avatar nearby"
            : "\(avatars.count) avatars nearby"
        let selfKnown: (x: Double, y: Double, z: Double)? = {
            guard let s = snapshot.selfPosition, s.x.isFinite, s.y.isFinite else { return nil }
            return s
        }()

        func effectiveDistance(_ marker: MinimapMarker) -> Double? {
            if let d = marker.distanceMetres, d.isFinite, d >= 0 { return d }
            guard let s = selfKnown else { return nil }
            let dx = marker.x - s.x
            let dy = marker.y - s.y
            let computed: Double
            if s.z.isFinite {
                let dz = marker.z - s.z
                computed = hypot(hypot(dx, dy), dz)
            } else {
                computed = hypot(dx, dy)
            }
            // Extreme/NaN marker coordinates make the computed
            // distance inf/NaN; that is unknown, not a number the
            // summary may convert or sort by.
            return computed.isFinite ? computed : nil
        }

        guard let nearest = avatars.min(
            by: { (effectiveDistance($0) ?? Double.greatestFiniteMagnitude)
                < (effectiveDistance($1) ?? Double.greatestFiniteMagnitude)
            }
        ) else {
            return "Region radar: \(countLabel)"
        }
        let nearestDistance = effectiveDistance(nearest)
        guard let s = selfKnown else {
            guard let d = nearestDistance else {
                return "Region radar: \(countLabel)"
            }
            let meters = RadarScreenIntPolicy.rounded(d)
            return "Region radar: \(countLabel), nearest \(meters) \(meters == 1 ? "meter" : "meters")"
        }
        guard let nearestDistance else {
            return "Region radar: \(countLabel)"
        }
        let dx = nearest.x - s.x
        let dy = nearest.y - s.y
        let meters = RadarScreenIntPolicy.rounded(nearestDistance)
        let unit = meters == 1 ? "meter" : "meters"
        guard dx.isFinite, dy.isFinite else {
            return "Region radar: \(countLabel), nearest \(meters) \(unit)"
        }
        if dx == 0 && dy == 0 {
            return "Region radar: \(countLabel), nearest \(meters) \(unit) at current position"
        }
        let deg = atan2(dx, dy) * 180 / Double.pi
        let normalized = ((deg.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
        let sector = Int(floor((normalized + 22.5) / 45.0)) % 8
        return "Region radar: \(countLabel), nearest \(meters) \(unit) \(compassDirections[sector])"
    }
}

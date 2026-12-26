// RadarPolarScopeModel.swift — Pure-Swift self-centered square-root polar
// radar projection, distance-band classification, avatar/object polar
// hit-testing, elevation badges, nearest-target summary, and inline action /
// moderation availability models.
//
// Free of UIKit and linkpoint_base dependencies so both SwiftPM
// (`LinkpointCore`) and Xcode (`Linkpoint`) test targets exercise the exact
// same math and policies.

import CoreGraphics
import Foundation

// MARK: - Distance bands

/// Second Life chat / radar distance bands:
/// - `whisper`: <= 10 m
/// - `chat`: <= 20 m
/// - `shout`: <= 100 m
/// - `outOfRange`: > 100 m (or non-finite / negative)
public enum RadarDistanceBand: String, CaseIterable, Equatable, Hashable, Sendable {
    case whisper
    case chat
    case shout
    case outOfRange

    /// Upper distance threshold in metres for the ring (`nil` for `.outOfRange`).
    public var thresholdMetres: Double? {
        switch self {
        case .whisper: return RadarPolarScopeModel.whisperRangeMetres
        case .chat: return RadarPolarScopeModel.chatRangeMetres
        case .shout: return RadarPolarScopeModel.shoutRangeMetres
        case .outOfRange: return nil
        }
    }

    /// Ring badge label shown on the polar scope and legend.
    public var ringLabel: String {
        switch self {
        case .whisper: return "WHISPER 10m"
        case .chat: return "CHAT 20m"
        case .shout: return "SHOUT 100m"
        case .outOfRange: return "> 100m"
        }
    }

    /// Typed localization key for the ring badge label.
    public var ringLabelKey: L10nKey {
        switch self {
        case .whisper: return L10n.Shell.Typed.RadarBand.whisperRing
        case .chat: return L10n.Shell.Typed.RadarBand.chatRing
        case .shout: return L10n.Shell.Typed.RadarBand.shoutRing
        case .outOfRange: return L10n.Shell.Typed.RadarBand.outOfRangeRing
        }
    }

    /// Short human-readable band name for rows and nearest-target readouts.
    public var shortLabel: String {
        switch self {
        case .whisper: return "Whisper"
        case .chat: return "Chat"
        case .shout: return "Shout"
        case .outOfRange: return "Out of Range"
        }
    }

    /// Typed localization key for the short band name.
    public var shortLabelKey: L10nKey {
        switch self {
        case .whisper: return L10n.Shell.Typed.RadarBand.whisper
        case .chat: return L10n.Shell.Typed.RadarBand.chat
        case .shout: return L10n.Shell.Typed.RadarBand.shout
        case .outOfRange: return L10n.Shell.Typed.RadarBand.outOfRange
        }
    }
}

/// Classify a horizontal or 3D distance in metres into `RadarDistanceBand`.
public func classifyDistanceBand(_ distanceMetres: Double) -> RadarDistanceBand {
    RadarPolarScopeModel.classifyDistanceBand(distanceMetres)
}

/// Float overload for `classifyDistanceBand`.
public func classifyDistanceBand(_ distanceMetres: Float) -> RadarDistanceBand {
    RadarPolarScopeModel.classifyDistanceBand(Double(distanceMetres))
}

// MARK: - Polar marker shapes & objects

/// Distinct marker shapes on the polar scope for shape + colour redundancy:
/// Friend diamond, Resident circle, Blocked crossed square, Object square.
public enum RadarMarkerShape: Equatable, Hashable, Sendable {
    case friendDiamond
    case residentCircle
    case blockedCrossedSquare
    case objectSquare

    public var accessibilityDescription: String {
        switch self {
        case .friendDiamond: return "Friend"
        case .residentCircle: return "Resident"
        case .blockedCrossedSquare: return "Blocked resident"
        case .objectSquare: return "Object"
        }
    }
}

/// Nearby in-world object projected onto the polar radar scope and object list.
public struct RadarPolarObject: Identifiable, Equatable, Sendable {
    public let localId: Int64
    public let fullId: String?
    public let uuid: UUID?
    public let name: String
    public let ownerName: String?
    public let x: Double
    public let y: Double
    public let z: Double
    public let distanceMetres: Double?
    public let isAnimeshRoot: Bool

    public var id: Int64 { localId }

    public init(
        localId: Int64,
        fullId: String? = nil,
        name: String,
        ownerName: String? = nil,
        x: Double,
        y: Double,
        z: Double,
        distanceMetres: Double? = nil,
        isAnimeshRoot: Bool = false
    ) {
        self.localId = localId
        self.fullId = fullId
        self.uuid = fullId.flatMap(UUID.init(uuidString:))
        self.name = name
        self.ownerName = ownerName
        self.x = x
        self.y = y
        self.z = z
        self.distanceMetres = distanceMetres
        self.isAnimeshRoot = isAnimeshRoot
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Object \(localId)" : trimmed
    }

    public var distanceText: String {
        guard let distanceMetres, distanceMetres.isFinite, distanceMetres >= 0 else {
            return "—"
        }
        return "\(Int(distanceMetres.rounded())) m"
    }
}

/// Target resolved by polar scope hit-testing (either a resident or an object).
enum RadarPolarHitTarget: Equatable {
    case avatar(RadarResident)
    case object(RadarPolarObject)
}

/// Summary of the nearest radar target for the bottom-left scope readout.
public struct RadarNearestTargetSummary: Equatable, Sendable {
    public let targetName: String?
    public let isObject: Bool
    public let distanceMetres: Double?
    public let band: RadarDistanceBand?
    public let elevationBadge: String?
    public let readoutText: String
    public let accessibilityLabel: String

    public init(
        targetName: String?,
        isObject: Bool,
        distanceMetres: Double?,
        band: RadarDistanceBand?,
        elevationBadge: String?,
        readoutText: String,
        accessibilityLabel: String
    ) {
        self.targetName = targetName
        self.isObject = isObject
        self.distanceMetres = distanceMetres
        self.band = band
        self.elevationBadge = elevationBadge
        self.readoutText = readoutText
        self.accessibilityLabel = accessibilityLabel
    }
}

// MARK: - Inline everyday & moderation actions

/// Everyday inline actions shown when expanding a resident row on Radar.
public enum RadarAvatarInlineAction: String, CaseIterable, Identifiable, Equatable, Sendable {
    case profile
    case im
    case track
    case teleportTo
    case offerTeleport
    case follow
    case lookAt
    case addFriend
    case pay

    public var id: String { rawValue }

    public func title(isFollowing: Bool = false) -> String {
        switch self {
        case .profile: return "Profile"
        case .im: return "IM"
        case .track: return "Track"
        case .teleportTo: return "Teleport To"
        case .offerTeleport: return "Offer Teleport"
        case .follow: return isFollowing ? "Stop Follow" : "Follow"
        case .lookAt: return "Look At"
        case .addFriend: return "Add Friend"
        case .pay: return "Pay"
        }
    }

    public func systemImage(isFollowing: Bool = false) -> String {
        switch self {
        case .profile: return "person.text.rectangle"
        case .im: return "bubble.left"
        case .track: return "location.north.line"
        case .teleportTo: return "bolt.fill"
        case .offerTeleport: return "paperplane"
        case .follow: return isFollowing ? "figure.stand" : "figure.walk"
        case .lookAt: return "eye"
        case .addFriend: return "person.badge.plus"
        case .pay: return "dollarsign.circle"
        }
    }
}

/// Everyday inline actions shown when expanding a nearby object row on Radar.
public enum RadarObjectInlineAction: String, CaseIterable, Identifiable, Equatable, Sendable {
    case inspect
    case touch
    case mute
    case derender
    case track
    case focus

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .inspect: return "Inspect"
        case .touch: return "Touch"
        case .mute: return "Mute"
        case .derender: return "Derender"
        case .track: return "Track"
        case .focus: return "Focus"
        }
    }

    public var systemImage: String {
        switch self {
        case .inspect: return "info.circle"
        case .touch: return "hand.tap"
        case .mute: return "speaker.slash"
        case .derender: return "eye.slash"
        case .track: return "location.north.line"
        case .focus: return "viewfinder"
        }
    }
}

/// Moderation actions revealed in the accessible Moderation Bar toggle & context menu.
public enum RadarModerationAction: String, CaseIterable, Identifiable, Equatable, Sendable {
    case muteOrUnblock
    case derender
    case freeze
    case eject
    case ban
    case returnObjects
    case report

    public var id: String { rawValue }

    public func title(isBlocked: Bool = false) -> String {
        switch self {
        case .muteOrUnblock: return isBlocked ? "Unblock" : "Mute"
        case .derender: return "Derender"
        case .freeze: return "Freeze"
        case .eject: return "Eject"
        case .ban: return "Ban"
        case .returnObjects: return "Return"
        case .report: return "Report"
        }
    }

    public func systemImage(isBlocked: Bool = false) -> String {
        switch self {
        case .muteOrUnblock: return isBlocked ? "speaker.wave.2" : "speaker.slash"
        case .derender: return "eye.slash"
        case .freeze: return "snowflake"
        case .eject: return DirectionalSymbol.externalLink.systemName
        case .ban: return "hand.raised.slash"
        case .returnObjects: return "arrow.uturn.backward"
        case .report: return "exclamationmark.bubble"
        }
    }

    public var isDestructive: Bool {
        switch self {
        case .muteOrUnblock, .derender, .freeze, .eject, .ban, .returnObjects, .report:
            return true
        }
    }

    /// Whether this moderation action requires parcel/estate land moderation authority.
    public var requiresLandModeration: Bool {
        switch self {
        case .freeze, .eject, .ban, .returnObjects:
            return true
        case .muteOrUnblock, .derender, .report:
            return false
        }
    }
}

/// Capability gate for moderation actions on a resident.
public struct RadarModerationAvailability: Equatable, Sendable {
    public let isConnected: Bool
    public let hasValidUUID: Bool
    public let canModerateLand: Bool
    public let isBlocked: Bool
    public let supportedLandModerationActions: Set<RadarModerationAction>

    public init(
        isConnected: Bool,
        hasValidUUID: Bool,
        canModerateLand: Bool,
        isBlocked: Bool = false,
        supportedLandModerationActions: Set<RadarModerationAction> = []
    ) {
        self.isConnected = isConnected
        self.hasValidUUID = hasValidUUID
        self.canModerateLand = canModerateLand
        self.isBlocked = isBlocked
        self.supportedLandModerationActions = supportedLandModerationActions
    }

    public var hasUnsupportedLandModerationActions: Bool {
        RadarModerationAction.allCases.contains { action in
            action.requiresLandModeration && !supportedLandModerationActions.contains(action)
        }
    }

    public func isEnabled(_ action: RadarModerationAction) -> Bool {
        disabledReason(for: action) == nil
    }

    public func disabledReason(for action: RadarModerationAction) -> String? {
        guard isConnected else {
            return "Not connected to a session."
        }
        guard hasValidUUID else {
            return "Resident ID is unavailable."
        }
        if action.requiresLandModeration {
            guard supportedLandModerationActions.contains(action) else {
                return Self.unsupportedLandModerationReason(for: action)
            }
            guard canModerateLand else {
                return "Requires parcel or estate moderation permissions."
            }
        }
        return nil
    }

    public static func unsupportedLandModerationReason(for action: RadarModerationAction) -> String {
        "\(action.title()) is not supported by the simulator backend yet."
    }

    public static let unsupportedLandModerationSummary =
        "Freeze, eject, ban, and return objects are disabled until simulator moderation commands are supported."
}

// MARK: - Top-level sqrt polar projection functions

/// Square-root polar ring radius for a distance in metres.
/// `r = scopeRadius * sqrt(min(max(distanceMetres, 0) / maxRangeMetres, 1))`.
public func polarRingRadius(
    distanceMetres: Double,
    maxRangeMetres: Double = RadarPolarScopeModel.defaultMaxRangeMetres,
    scopeRadius: CGFloat
) -> CGFloat {
    RadarPolarScopeModel.polarRingRadius(
        distanceMetres: distanceMetres,
        maxRangeMetres: maxRangeMetres,
        scopeRadius: scopeRadius
    )
}

/// Project a target's region `(x, y)` onto a self-centered sqrt polar scope canvas.
/// Self is always anchored at `(canvasWidth / 2, canvasHeight / 2)` even when in
/// a region corner. North is `+Y` (up on canvas, smaller `canvasY`); East is `+X`.
public func polarCoordsToCanvasOffset(
    targetX: Float,
    targetY: Float,
    selfX: Float,
    selfY: Float,
    canvasWidth: Float,
    canvasHeight: Float,
    maxRangeMetres: Float = Float(RadarPolarScopeModel.defaultMaxRangeMetres),
    scopeRadiusFactor: Float = Float(RadarPolarScopeModel.defaultScopeRadiusFactor)
) -> (x: Float, y: Float) {
    RadarPolarScopeModel.polarCoordsToCanvasOffset(
        targetX: targetX,
        targetY: targetY,
        selfX: selfX,
        selfY: selfY,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
        maxRangeMetres: maxRangeMetres,
        scopeRadiusFactor: scopeRadiusFactor
    )
}

/// Invert a canvas tap `(tapX, tapY)` on the self-centered sqrt polar scope back
/// to clamped region coordinates `(0...256, 0...256)`.
public func polarCanvasOffsetToRegionCoords(
    tapX: Float,
    tapY: Float,
    selfX: Float,
    selfY: Float,
    canvasWidth: Float,
    canvasHeight: Float,
    maxRangeMetres: Float = Float(RadarPolarScopeModel.defaultMaxRangeMetres),
    scopeRadiusFactor: Float = Float(RadarPolarScopeModel.defaultScopeRadiusFactor)
) -> (x: Float, y: Float) {
    RadarPolarScopeModel.polarCanvasOffsetToRegionCoords(
        tapX: tapX,
        tapY: tapY,
        selfX: selfX,
        selfY: selfY,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
        maxRangeMetres: maxRangeMetres,
        scopeRadiusFactor: scopeRadiusFactor
    )
}

// MARK: - Polar scope model namespace

public enum RadarPolarScopeModel {
    /// Standard Second Life chat range thresholds in metres.
    public static let whisperRangeMetres: Double = 10.0
    public static let chatRangeMetres: Double = 20.0
    public static let shoutRangeMetres: Double = 100.0
    /// Full region span (256 m) mapped to the outer rim of the sqrt polar scope.
    public static let defaultMaxRangeMetres: Double = 256.0
    /// Scope radius as a fraction of `min(width, height)` matching `RadarScopeStyle.scopeRadius`.
    public static let defaultScopeRadiusFactor: Double = 0.46
    /// Region edge length in metres for coordinate clamping.
    public static let regionSizeMetres: Float = 256.0
    /// Default hit-test radius in points (24 pt radius = 48 pt diameter).
    public static let defaultHitRadiusPx: Float = 24.0
    /// Minimum elevation difference in metres before rendering a `+N`/`-N` badge.
    public static let elevationBadgeThresholdMetres: Double = 2.0

    /// Classify a distance in metres into `RadarDistanceBand`.
    public static func classifyDistanceBand(_ distanceMetres: Double) -> RadarDistanceBand {
        guard distanceMetres.isFinite, distanceMetres >= 0 else {
            return .outOfRange
        }
        if distanceMetres <= whisperRangeMetres {
            return .whisper
        }
        if distanceMetres <= chatRangeMetres {
            return .chat
        }
        if distanceMetres <= shoutRangeMetres {
            return .shout
        }
        return .outOfRange
    }

    /// Square-root polar ring radius in points.
    /// Gives generous visual separation for nearby whisper (10m) and chat (20m)
    /// rings while keeping shout (100m) and region-wide (256m) targets inside the scope.
    public static func polarRingRadius(
        distanceMetres: Double,
        maxRangeMetres: Double = defaultMaxRangeMetres,
        scopeRadius: CGFloat
    ) -> CGFloat {
        guard scopeRadius > 0,
              distanceMetres.isFinite,
              maxRangeMetres.isFinite,
              maxRangeMetres > 0,
              distanceMetres > 0 else {
            return 0
        }
        let normalized = min(distanceMetres / maxRangeMetres, 1.0)
        return scopeRadius * CGFloat(sqrt(normalized))
    }

    /// Project a target's region `(x, y)` onto a self-centered sqrt polar scope canvas.
    public static func polarCoordsToCanvasOffset(
        targetX: Float,
        targetY: Float,
        selfX: Float,
        selfY: Float,
        canvasWidth: Float,
        canvasHeight: Float,
        maxRangeMetres: Float = Float(defaultMaxRangeMetres),
        scopeRadiusFactor: Float = Float(defaultScopeRadiusFactor)
    ) -> (x: Float, y: Float) {
        let centerX = canvasWidth * 0.5
        let centerY = canvasHeight * 0.5
        let scopeRadius = min(canvasWidth, canvasHeight) * scopeRadiusFactor
        guard scopeRadius > 0,
              maxRangeMetres > 0,
              targetX.isFinite, targetY.isFinite,
              selfX.isFinite, selfY.isFinite else {
            return (centerX, centerY)
        }
        let dx = Double(targetX - selfX)
        let dy = Double(targetY - selfY)
        let dist = hypot(dx, dy)
        guard dist > 1e-5 else {
            return (centerX, centerY)
        }
        let r = Double(polarRingRadius(
            distanceMetres: dist,
            maxRangeMetres: Double(maxRangeMetres),
            scopeRadius: CGFloat(scopeRadius)
        ))
        let ux = dx / dist
        let uy = dy / dist
        // East (+X) is right (+canvasX), North (+Y) is up (-canvasY).
        return (
            x: centerX + Float(ux * r),
            y: centerY - Float(uy * r)
        )
    }

    /// Invert a tap on the self-centered sqrt polar scope back to clamped region coordinates.
    public static func polarCanvasOffsetToRegionCoords(
        tapX: Float,
        tapY: Float,
        selfX: Float,
        selfY: Float,
        canvasWidth: Float,
        canvasHeight: Float,
        maxRangeMetres: Float = Float(defaultMaxRangeMetres),
        scopeRadiusFactor: Float = Float(defaultScopeRadiusFactor)
    ) -> (x: Float, y: Float) {
        let clampedSelfX = min(max(selfX.isFinite ? selfX : 128, 0), regionSizeMetres)
        let clampedSelfY = min(max(selfY.isFinite ? selfY : 128, 0), regionSizeMetres)
        let scopeRadius = min(canvasWidth, canvasHeight) * scopeRadiusFactor
        guard scopeRadius > 0,
              maxRangeMetres > 0,
              tapX.isFinite, tapY.isFinite else {
            return (clampedSelfX, clampedSelfY)
        }
        let centerX = canvasWidth * 0.5
        let centerY = canvasHeight * 0.5
        let cdx = Double(tapX - centerX)
        let cdy = Double(centerY - tapY) // Invert canvas Y back to North-up (+Y).
        let cr = hypot(cdx, cdy)
        guard cr > 1e-5 else {
            return (clampedSelfX, clampedSelfY)
        }
        let frac = min(cr / Double(scopeRadius), 1.0)
        let dist = Double(maxRangeMetres) * frac * frac
        let rx = Double(clampedSelfX) + (cdx / cr) * dist
        let ry = Double(clampedSelfY) + (cdy / cr) * dist
        return (
            x: min(max(Float(rx), 0), regionSizeMetres),
            y: min(max(Float(ry), 0), regionSizeMetres)
        )
    }

    /// Determine the marker shape for a resident given friend/blocked state.
    static func markerShape(for resident: RadarResident, isBlocked: Bool) -> RadarMarkerShape {
        if isBlocked {
            return .blockedCrossedSquare
        }
        if resident.isFriend {
            return .friendDiamond
        }
        return .residentCircle
    }

    /// Format a compact relative elevation badge (`+12`, `-8`), or `nil` when
    /// within ±`elevationBadgeThresholdMetres` or when `selfZ` is unknown.
    public static func formatElevationBadge(targetZ: Double, selfZ: Double?) -> String? {
        guard let selfZ, targetZ.isFinite, selfZ.isFinite else { return nil }
        let delta = targetZ - selfZ
        guard abs(delta) >= elevationBadgeThresholdMetres else { return nil }
        let rounded = Int(delta.rounded())
        guard rounded != 0 else { return nil }
        return rounded > 0 ? "+\(rounded)" : "\(rounded)"
    }

    /// Hit-test a canvas tap against nearby residents on the self-centered sqrt polar scope.
    static func hitTestPolarResident(
        tapX: Float,
        tapY: Float,
        canvasWidth: Float,
        canvasHeight: Float,
        selfX: Float,
        selfY: Float,
        residents: [RadarResident],
        hitRadiusPx: Float = defaultHitRadiusPx,
        maxRangeMetres: Float = Float(defaultMaxRangeMetres)
    ) -> RadarResident? {
        guard canvasWidth > 0, canvasHeight > 0, hitRadiusPx >= 0, !residents.isEmpty else {
            return nil
        }
        var best: RadarResident?
        var bestDist = hitRadiusPx
        for resident in residents {
            let pos = polarCoordsToCanvasOffset(
                targetX: Float(resident.x),
                targetY: Float(resident.y),
                selfX: selfX,
                selfY: selfY,
                canvasWidth: canvasWidth,
                canvasHeight: canvasHeight,
                maxRangeMetres: maxRangeMetres
            )
            let dist = Float(hypot(Double(pos.x - tapX), Double(pos.y - tapY)))
            if dist <= bestDist {
                bestDist = dist
                best = resident
            }
        }
        return best
    }

    /// Hit-test a canvas tap against nearby objects on the self-centered sqrt polar scope.
    public static func hitTestPolarObject(
        tapX: Float,
        tapY: Float,
        canvasWidth: Float,
        canvasHeight: Float,
        selfX: Float,
        selfY: Float,
        objects: [RadarPolarObject],
        hitRadiusPx: Float = defaultHitRadiusPx,
        maxRangeMetres: Float = Float(defaultMaxRangeMetres)
    ) -> RadarPolarObject? {
        guard canvasWidth > 0, canvasHeight > 0, hitRadiusPx >= 0, !objects.isEmpty else {
            return nil
        }
        var best: RadarPolarObject?
        var bestDist = hitRadiusPx
        for object in objects {
            let pos = polarCoordsToCanvasOffset(
                targetX: Float(object.x),
                targetY: Float(object.y),
                selfX: selfX,
                selfY: selfY,
                canvasWidth: canvasWidth,
                canvasHeight: canvasHeight,
                maxRangeMetres: maxRangeMetres
            )
            let dist = Float(hypot(Double(pos.x - tapX), Double(pos.y - tapY)))
            if dist <= bestDist {
                bestDist = dist
                best = object
            }
        }
        return best
    }

    /// Hit-test a canvas tap against both residents and nearby objects on the polar scope.
    /// Chooses the closest marker within `hitRadiusPx` (ties favor residents over objects).
    static func hitTestPolarTarget(
        tapX: Float,
        tapY: Float,
        canvasWidth: Float,
        canvasHeight: Float,
        selfX: Float,
        selfY: Float,
        residents: [RadarResident],
        objects: [RadarPolarObject] = [],
        hitRadiusPx: Float = defaultHitRadiusPx,
        maxRangeMetres: Float = Float(defaultMaxRangeMetres)
    ) -> RadarPolarHitTarget? {
        guard canvasWidth > 0, canvasHeight > 0, hitRadiusPx >= 0 else {
            return nil
        }
        var bestTarget: RadarPolarHitTarget?
        var bestDist = hitRadiusPx

        for object in objects {
            let pos = polarCoordsToCanvasOffset(
                targetX: Float(object.x),
                targetY: Float(object.y),
                selfX: selfX,
                selfY: selfY,
                canvasWidth: canvasWidth,
                canvasHeight: canvasHeight,
                maxRangeMetres: maxRangeMetres
            )
            let dist = Float(hypot(Double(pos.x - tapX), Double(pos.y - tapY)))
            if dist <= bestDist {
                bestDist = dist
                bestTarget = .object(object)
            }
        }

        for resident in residents {
            let pos = polarCoordsToCanvasOffset(
                targetX: Float(resident.x),
                targetY: Float(resident.y),
                selfX: selfX,
                selfY: selfY,
                canvasWidth: canvasWidth,
                canvasHeight: canvasHeight,
                maxRangeMetres: maxRangeMetres
            )
            let dist = Float(hypot(Double(pos.x - tapX), Double(pos.y - tapY)))
            if dist <= bestDist {
                bestDist = dist
                bestTarget = .avatar(resident)
            }
        }

        return bestTarget
    }

    /// Build the nearest-target readout shown at the bottom-left of the polar scope.
    static func nearestTargetSummary(
        residents: [RadarResident],
        objects: [RadarPolarObject] = [],
        selfPosition: (x: Double, y: Double, z: Double)? = nil
    ) -> RadarNearestTargetSummary {
        struct Candidate {
            let name: String
            let isObject: Bool
            let distance: Double
            let z: Double
        }

        func resolveDistance(
            explicit: Double?,
            x: Double,
            y: Double,
            z: Double
        ) -> Double? {
            if let explicit, explicit.isFinite, explicit >= 0 {
                return explicit
            }
            guard let selfPosition,
                  selfPosition.x.isFinite,
                  selfPosition.y.isFinite,
                  x.isFinite,
                  y.isFinite else {
                return nil
            }
            let dx = x - selfPosition.x
            let dy = y - selfPosition.y
            if selfPosition.z.isFinite, z.isFinite {
                return hypot(hypot(dx, dy), z - selfPosition.z)
            }
            return hypot(dx, dy)
        }

        var candidates: [Candidate] = []
        candidates.reserveCapacity(residents.count + objects.count)

        for resident in residents where !resident.isNilIdentity {
            if let dist = resolveDistance(
                explicit: resident.distanceMetres,
                x: resident.x,
                y: resident.y,
                z: resident.z
            ) {
                candidates.append(Candidate(
                    name: resident.displayName,
                    isObject: false,
                    distance: dist,
                    z: resident.z
                ))
            }
        }

        for object in objects {
            if let dist = resolveDistance(
                explicit: object.distanceMetres,
                x: object.x,
                y: object.y,
                z: object.z
            ) {
                candidates.append(Candidate(
                    name: object.displayName,
                    isObject: true,
                    distance: dist,
                    z: object.z
                ))
            }
        }

        guard let nearest = candidates.min(by: { lhs, rhs in
            if lhs.distance != rhs.distance { return lhs.distance < rhs.distance }
            if lhs.isObject != rhs.isObject { return !lhs.isObject }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }) else {
            return RadarNearestTargetSummary(
                targetName: nil,
                isObject: false,
                distanceMetres: nil,
                band: nil,
                elevationBadge: nil,
                readoutText: "No targets nearby",
                accessibilityLabel: "No targets nearby"
            )
        }

        let band = classifyDistanceBand(nearest.distance)
        let roundedMeters = Int(nearest.distance.rounded())
        let elevation = formatElevationBadge(targetZ: nearest.z, selfZ: selfPosition?.z)
        let elevationSuffix = elevation.map { " \($0)m" } ?? ""
        let readout = "Nearest: \(nearest.name) · \(roundedMeters) m\(elevationSuffix) (\(band.shortLabel))"
        let kindWord = nearest.isObject ? "object" : "resident"
        let unit = roundedMeters == 1 ? "meter" : "meters"
        let a11y = "Nearest \(kindWord): \(nearest.name), \(roundedMeters) \(unit), \(band.shortLabel)"
        return RadarNearestTargetSummary(
            targetName: nearest.name,
            isObject: nearest.isObject,
            distanceMetres: nearest.distance,
            band: band,
            elevationBadge: elevation,
            readoutText: readout,
            accessibilityLabel: a11y
        )
    }

    /// Convert nearby `TextModeObject` items with valid coordinates into `RadarPolarObject`s
    /// sorted by distance ascending.
    static func polarObjects(
        from objects: [TextModeObject],
        selfPosition: (x: Double, y: Double, z: Double)?,
        excludeAvatars: Bool = true
    ) -> [RadarPolarObject] {
        objects.compactMap { object in
            if excludeAvatars && object.isAvatar { return nil }
            guard let x = object.x, let y = object.y, let z = object.z,
                  x.isFinite, y.isFinite, z.isFinite else {
                return nil
            }
            let dist: Double? = {
                guard let selfPosition,
                      selfPosition.x.isFinite,
                      selfPosition.y.isFinite else {
                    return nil
                }
                let dx = x - selfPosition.x
                let dy = y - selfPosition.y
                if selfPosition.z.isFinite {
                    return hypot(hypot(dx, dy), z - selfPosition.z)
                }
                return hypot(dx, dy)
            }()
            return RadarPolarObject(
                localId: object.localId,
                fullId: object.fullId,
                name: object.displayName,
                ownerName: object.ownerName,
                x: x,
                y: y,
                z: z,
                distanceMetres: dist,
                isAnimeshRoot: object.isAnimeshRoot
            )
        }
        .sorted { lhs, rhs in
            let ld = lhs.distanceMetres ?? .greatestFiniteMagnitude
            let rd = rhs.distanceMetres ?? .greatestFiniteMagnitude
            if ld != rd { return ld < rd }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }
}

/// Typed localization keys for polar radar scope chrome so views avoid raw string literals.
enum RadarPolarScopeCopy {
    static let ringLegendAccessibility = L10n.Shell.Typed.RadarCopy.ringLegendAccessibility
    static let moderationBarShow = L10n.Shell.Typed.RadarCopy.moderationBarShow
    static let moderationBarHide = L10n.Shell.Typed.RadarCopy.moderationBarHide
    static let nearbyObjectsHeading = L10n.Shell.Typed.RadarCopy.nearbyObjectsHeading
    static let noNearbyObjectsHint = L10n.Shell.Typed.RadarCopy.noNearbyObjectsHint
    static let trackWaypointSetPrefix = L10n.Shell.Typed.RadarCopy.trackWaypointSetPrefix
    static let reportSubmittedPrefix = L10n.Shell.Typed.RadarCopy.reportSubmittedPrefix
    static let focusPrefix = L10n.Shell.Typed.RadarCopy.focusPrefix
    static let derenderedPrefix = L10n.Shell.Typed.RadarCopy.derenderedPrefix
    static let mutedPrefix = L10n.Shell.Typed.RadarCopy.mutedPrefix
    static let touchedPrefix = L10n.Shell.Typed.RadarCopy.touchedPrefix
}

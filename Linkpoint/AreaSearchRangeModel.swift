// AreaSearchRangeModel.swift — Pure-Swift region-wide range filtering,
// coordinate rounding/formatting, subtitle formatting, and local-teleport
// availability checks for Area Search.
//
// Included in `LinkpointCore` so SwiftPM and Xcode unit tests verify the
// exact same logic without UIKit or `linkpoint_base`.

import Foundation

/// Distance range filter chips for Area Search.
/// Defaults to `.region` (`.infinity`) so skyboxes and avatars up to 4096 m
/// altitude appear immediately without manual range widening.
public enum AreaSearchRangeFilter: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case region
    case m256
    case m512

    public var id: String { rawValue }

    /// Maximum 3D distance in metres (`.infinity` for region-wide).
    public var maxDistanceMetres: Double {
        switch self {
        case .region: return .infinity
        case .m256: return 256.0
        case .m512: return 512.0
        }
    }

    /// Compact label displayed on the filter chip.
    public var chipLabel: String {
        switch self {
        case .region: return "Region"
        case .m256: return "256 m"
        case .m512: return "512 m"
        }
    }

    /// VoiceOver label for the filter chip.
    public var accessibilityLabel: String {
        switch self {
        case .region: return "Search entire region"
        case .m256: return "Search within 256 meters"
        case .m512: return "Search within 512 meters"
        }
    }
}

/// Availability verdict for the one-tap Teleport button on an Area Search row.
public enum AreaSearchTeleportAvailability: Equatable, Sendable {
    case allowed
    case hiddenForLocalAvatar
    case disconnected(reason: String)
    case blockedByRlva(reason: String)
    case missingCoordinates(reason: String)

    public var isVisible: Bool {
        self != .hiddenForLocalAvatar
    }

    public var isAllowed: Bool {
        self == .allowed
    }

    public var blockedReason: String? {
        switch self {
        case .allowed, .hiddenForLocalAvatar:
            return nil
        case .disconnected(let reason),
             .blockedByRlva(let reason),
             .missingCoordinates(let reason):
            return reason
        }
    }
}

/// Format 3D region coordinates rounded to whole metres as `"(x, y, z)"`.
public func formatAreaSearchCoordinates(x: Double, y: Double, z: Double) -> String {
    AreaSearchRangeModel.formatAreaSearchCoordinates(x: x, y: y, z: z)
}

/// Pure-Swift Area Search range, coordinate, subtitle, and teleport helpers.
public enum AreaSearchRangeModel {
    /// Default range filter is region-wide (`.infinity`) so 4096 m skyboxes
    /// and high-altitude avatars appear immediately.
    public static let defaultRangeFilter: AreaSearchRangeFilter = .region

    /// Maximum standard Second Life altitude in metres.
    public static let maxRegionAltitudeMetres: Double = 4096.0

    /// Label for the one-tap Focus camera button.
    public static let focusButtonLabel = "Focus"

    /// Label for the one-tap Teleport button.
    public static let teleportButtonLabel = "Teleport"

    /// Accessibility label for the range filter chip group.
    public static let rangeFilterGroupLabel = "Search range"

    /// Accessibility label for a row's one-tap Focus camera button.
    public static func focusButtonAccessibilityLabel(for name: String) -> String {
        "Focus camera on \(name)"
    }

    /// Polite status message announced when focusing the 3D camera on an Area Search result.
    public static func focusStartedStatus(for name: String, coordinates: String) -> String {
        "Focusing camera on \(name) at \(coordinates)."
    }

    /// Accessibility label for a row's one-tap Teleport button.
    public static func teleportButtonAccessibilityLabel(for name: String) -> String {
        "Teleport to \(name)"
    }

    /// Polite status message announced when a local Area Search teleport starts.
    public static func teleportStartedStatus(for name: String, coordinates: String) -> String {
        "Teleporting to \(name) at \(coordinates)."
    }

    /// Polite status message when region metadata is not yet available for teleport.
    public static let missingRegionReason = "Teleport unavailable: current region is not loaded yet."

    /// Return true when an item at `distanceMetres` satisfies `filter`.
    /// Under `.region` (`.infinity`), every item matches — including 4096 m
    /// skyboxes and items whose distance has not been resolved yet.
    public static func matchesRange(
        _ distanceMetres: Double?,
        filter: AreaSearchRangeFilter = defaultRangeFilter
    ) -> Bool {
        if filter.maxDistanceMetres.isInfinite {
            return true
        }
        guard let distanceMetres, distanceMetres.isFinite, distanceMetres >= 0 else {
            return false
        }
        return distanceMetres <= filter.maxDistanceMetres
    }

    /// Compute 3D Euclidean distance in metres between `selfPosition` and a target.
    public static func distanceMetres(
        from selfPosition: (x: Double, y: Double, z: Double)?,
        to target: (x: Double?, y: Double?, z: Double?)
    ) -> Double? {
        guard let selfPosition,
              selfPosition.x.isFinite, selfPosition.y.isFinite, selfPosition.z.isFinite,
              let tx = target.x, let ty = target.y, let tz = target.z,
              tx.isFinite, ty.isFinite, tz.isFinite else {
            return nil
        }
        let dx = tx - selfPosition.x
        let dy = ty - selfPosition.y
        let dz = tz - selfPosition.z
        return hypot(hypot(dx, dy), dz)
    }

    /// Round coordinates to whole metres and format as `"(x, y, z)"`.
    public static func formatAreaSearchCoordinates(x: Double, y: Double, z: Double) -> String {
        let rx = x.isFinite ? Int(x.rounded()) : 0
        let ry = y.isFinite ? Int(y.rounded()) : 0
        let rz = z.isFinite ? Int(z.rounded()) : 0
        return "(\(rx), \(ry), \(rz))"
    }

    /// Optional overload returning `nil` when any coordinate is missing or non-finite.
    public static func formatAreaSearchCoordinates(x: Double?, y: Double?, z: Double?) -> String? {
        guard let x, let y, let z, x.isFinite, y.isFinite, z.isFinite else {
            return nil
        }
        return formatAreaSearchCoordinates(x: x, y: y, z: z)
    }

    /// Format distance alongside rounded `(x, y, z)` coordinates for a result row.
    public static func formatDistanceAndCoordinates(
        distanceMetres: Double?,
        x: Double?,
        y: Double?,
        z: Double?
    ) -> String? {
        let distPart: String? = {
            guard let distanceMetres, distanceMetres.isFinite, distanceMetres >= 0 else {
                return nil
            }
            return "\(Int(distanceMetres.rounded())) m"
        }()
        let coordPart = formatAreaSearchCoordinates(x: x, y: y, z: z)
        switch (distPart, coordPart) {
        case (let d?, let c?):
            return "\(d) · \(c)"
        case (let d?, nil):
            return d
        case (nil, let c?):
            return c
        case (nil, nil):
            return nil
        }
    }

    /// Format the Area Search match count subtitle:
    /// - `.region`: `"<N> matches in region"` (or `"1 match in region"`)
    /// - `.m256`: `"<N> matches within 256 m"` (or `"1 match within 256 m"`)
    /// - `.m512`: `"<N> matches within 512 m"` (or `"1 match within 512 m"`)
    public static func formatAreaSearchSubtitle(
        matchCount: Int,
        rangeFilter: AreaSearchRangeFilter
    ) -> String {
        let count = max(0, matchCount)
        let noun = count == 1 ? "match" : "matches"
        switch rangeFilter {
        case .region:
            return "\(count) \(noun) in region"
        case .m256:
            return "\(count) \(noun) within 256 m"
        case .m512:
            return "\(count) \(noun) within 512 m"
        }
    }

    /// Determine whether the one-tap Teleport action is visible and permitted for a result row.
    public static func evaluateTeleportAvailability(
        isLocalAvatar: Bool,
        isConnected: Bool,
        isRlvaTeleportAllowed: Bool,
        hasCoordinates: Bool
    ) -> AreaSearchTeleportAvailability {
        if isLocalAvatar {
            return .hiddenForLocalAvatar
        }
        if !isConnected {
            return .disconnected(reason: "Teleport unavailable: not connected to a region.")
        }
        if !isRlvaTeleportAllowed {
            return .blockedByRlva(reason: "Teleport blocked by RLVa local teleport restriction.")
        }
        if !hasCoordinates {
            return .missingCoordinates(reason: "Teleport unavailable: object coordinates are not loaded yet.")
        }
        return .allowed
    }

    /// Determine whether a `TextModeObject` represents the currently signed-in local avatar.
    static func isLocalAvatar(object: TextModeObject, localAgentId: UUID?) -> Bool {
        guard object.isAvatar,
              let localAgentId,
              let fullId = object.fullId,
              let objectUuid = UUID(uuidString: fullId) else {
            return false
        }
        return objectUuid == localAgentId
    }
}

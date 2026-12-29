// Linkpoint for Apple — Pure-Swift Second Life Classic Avatar UV Wireframe Templates.
//
// Mirror of Android `SecondLifeUvTemplates.kt` (PR #3070 + PR #5979):
// - Non-destructive Head, Upper Body, and Lower Body UV guide polylines in normalized
//   `[0, 1]` UV space (`u` left-to-right, `v` top-to-bottom in canvas coordinates).
// - Rendered only as a SwiftUI `Canvas` HUD overlay and never rasterized into exported
//   RGBA8 or PNG bytes.

import Foundation

/// Toggleable Second Life classic avatar UV wireframe guide channels for Bakes on Mesh alignment.
enum SecondLifeUvOverlay: String, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case none
    case head
    case upper
    case lower

    var id: String { rawValue }

    /// Map a Second Life `ETextureIndex` baked TE slot to its matching classic UV wireframe guide.
    static func fromBakedSlot(_ bakedSlot: Int?) -> SecondLifeUvOverlay {
        guard let bakedSlot else { return .none }
        switch bakedSlot {
        case AvatarTextureSlots.headBaked:
            return .head
        case AvatarTextureSlots.upperBaked:
            return .upper
        case AvatarTextureSlots.lowerBaked:
            return .lower
        default:
            return .none
        }
    }

    /// Map a canonical `BakedTextureChannel` to its matching classic UV wireframe guide.
    static func fromChannel(_ channel: BakedTextureChannel?) -> SecondLifeUvOverlay {
        guard let channel else { return .none }
        switch channel {
        case .head:
            return .head
        case .upper:
            return .upper
        case .lower:
            return .lower
        default:
            return .none
        }
    }
}

/// Normalized `[0, 1]` UV point (`u` left-to-right, `v` top-to-bottom in canvas coordinates).
struct UvPoint: Equatable, Hashable, Sendable {
    let u: Float
    let v: Float
}

/// One wireframe guide polyline (open or closed) in normalized `[0, 1]` UV space.
struct UvWireframePolyline: Equatable, Hashable, Sendable {
    let points: [UvPoint]
    let closed: Bool

    init(points: [UvPoint], closed: Bool = false) {
        self.points = points
        self.closed = closed
    }
}

/// Pure, non-destructive Second Life classic avatar UV wireframe guide templates for Head,
/// Upper Body, and Lower Body BoM channels.
enum SecondLifeUvTemplates {
    static func polylines(for overlay: SecondLifeUvOverlay) -> [UvWireframePolyline] {
        switch overlay {
        case .none:
            return []
        case .head:
            return headPolylines
        case .upper:
            return upperPolylines
        case .lower:
            return lowerPolylines
        }
    }

    private static func poly(closed: Bool, _ coords: [Float]) -> UvWireframePolyline {
        precondition(coords.count >= 4 && coords.count % 2 == 0, "UV polyline requires at least 2 (u, v) pairs")
        var points: [UvPoint] = []
        points.reserveCapacity(coords.count / 2)
        var index = 0
        while index < coords.count {
            points.append(UvPoint(u: coords[index], v: coords[index + 1]))
            index += 2
        }
        return UvWireframePolyline(points: points, closed: closed)
    }

    /// Classic Second Life Head UV layout:
    /// - Center face region (forehead, brow, eyes, nose bridge, lips, chin)
    /// - Left & right cheek/ear/jawline seams
    /// - Upper scalp/cranium & lower neck seam guides
    private static let headPolylines: [UvWireframePolyline] = [
        // Outer head/scalp UV boundary
        poly(closed: true, [0.10, 0.14, 0.30, 0.06, 0.70, 0.06, 0.90, 0.14, 0.92, 0.50, 0.80, 0.84, 0.50, 0.94, 0.20, 0.84, 0.08, 0.50]),
        // Face oval
        poly(closed: true, [0.30, 0.26, 0.50, 0.20, 0.70, 0.26, 0.74, 0.52, 0.66, 0.74, 0.50, 0.82, 0.34, 0.74, 0.26, 0.52]),
        // Center symmetry axis
        poly(closed: false, [0.50, 0.06, 0.50, 0.94]),
        // Brow line
        poly(closed: false, [0.28, 0.38, 0.44, 0.36, 0.50, 0.38, 0.56, 0.36, 0.72, 0.38]),
        // Left eye socket
        poly(closed: true, [0.31, 0.45, 0.37, 0.42, 0.44, 0.45, 0.37, 0.48]),
        // Right eye socket
        poly(closed: true, [0.56, 0.45, 0.63, 0.42, 0.69, 0.45, 0.63, 0.48]),
        // Nose bridge & nostrils
        poly(closed: false, [0.48, 0.44, 0.46, 0.57, 0.50, 0.59, 0.54, 0.57, 0.52, 0.44]),
        // Lips / mouth contour
        poly(closed: true, [0.39, 0.67, 0.46, 0.64, 0.50, 0.66, 0.54, 0.64, 0.61, 0.67, 0.54, 0.71, 0.46, 0.71]),
        // Left & right ear guides
        poly(closed: true, [0.14, 0.44, 0.21, 0.42, 0.22, 0.58, 0.15, 0.56]),
        poly(closed: true, [0.79, 0.42, 0.86, 0.44, 0.85, 0.56, 0.78, 0.58]),
        // Neck seam
        poly(closed: false, [0.24, 0.86, 0.50, 0.90, 0.76, 0.86]),
    ]

    /// Classic Second Life Upper Body UV layout:
    /// - Front torso (left half) and Back torso (right half)
    /// - Neckline, shoulder seams, waist seam
    /// - Lower arm / forearm & hand UV islands
    private static let upperPolylines: [UvWireframePolyline] = [
        // Front torso island (upper-left quadrant)
        poly(closed: true, [0.06, 0.10, 0.46, 0.10, 0.48, 0.54, 0.04, 0.54]),
        // Front torso centerline & bust/chest guide
        poly(closed: false, [0.26, 0.10, 0.26, 0.54]),
        poly(closed: false, [0.06, 0.28, 0.46, 0.28]),
        // Front neckline
        poly(closed: false, [0.18, 0.10, 0.26, 0.17, 0.34, 0.10]),
        // Back torso island (upper-right quadrant)
        poly(closed: true, [0.54, 0.10, 0.94, 0.10, 0.96, 0.54, 0.52, 0.54]),
        // Back torso centerline & shoulder blade guide
        poly(closed: false, [0.74, 0.10, 0.74, 0.54]),
        poly(closed: false, [0.54, 0.26, 0.94, 0.26]),
        // Back neckline
        poly(closed: false, [0.66, 0.10, 0.74, 0.14, 0.82, 0.10]),
        // Arm / sleeve UV island (lower-left)
        poly(closed: true, [0.06, 0.62, 0.58, 0.62, 0.58, 0.92, 0.06, 0.92]),
        // Elbow & wrist seams on arm
        poly(closed: false, [0.28, 0.62, 0.28, 0.92]),
        poly(closed: false, [0.48, 0.62, 0.48, 0.92]),
        // Hand UV island (lower-right)
        poly(closed: true, [0.66, 0.62, 0.94, 0.62, 0.94, 0.92, 0.66, 0.92]),
        poly(closed: false, [0.80, 0.62, 0.80, 0.92]),
    ]

    /// Classic Second Life Lower Body UV layout:
    /// - Front pelvis & legs (left half), Back pelvis & legs (right half)
    /// - Waist, hip, knee, and ankle seams
    /// - Foot UV islands along bottom edge
    private static let lowerPolylines: [UvWireframePolyline] = [
        // Front lower body / legs island (left half)
        poly(closed: true, [0.06, 0.08, 0.46, 0.08, 0.46, 0.78, 0.06, 0.78]),
        // Front center leg split
        poly(closed: false, [0.26, 0.24, 0.26, 0.78]),
        // Front hip & knee seams
        poly(closed: false, [0.06, 0.24, 0.46, 0.24]),
        poly(closed: false, [0.06, 0.52, 0.46, 0.52]),
        // Back lower body / legs island (right half)
        poly(closed: true, [0.54, 0.08, 0.94, 0.08, 0.94, 0.78, 0.54, 0.78]),
        // Back center leg split
        poly(closed: false, [0.74, 0.24, 0.74, 0.78]),
        // Back hip & knee seams
        poly(closed: false, [0.54, 0.24, 0.94, 0.24]),
        poly(closed: false, [0.54, 0.52, 0.94, 0.52]),
        // Left & right foot UV islands
        poly(closed: true, [0.08, 0.82, 0.44, 0.82, 0.44, 0.95, 0.08, 0.95]),
        poly(closed: true, [0.56, 0.82, 0.92, 0.82, 0.92, 0.95, 0.56, 0.95]),
    ]
}

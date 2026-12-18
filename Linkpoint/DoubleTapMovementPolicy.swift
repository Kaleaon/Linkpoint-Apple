// DoubleTapMovementPolicy.swift — Pure-Swift routing and guardrail policy for
// 3D viewport double-tap (iOS) and double-click (macOS) movement.
//
// Evaluates the active `DoubleTapMovementMode`, object pick interactivity,
// pending build rez mode, blocking overlays, and RLVa `@tploc` restrictions so
// all routing rules are unit-tested headlessly in `LinkpointCore`.

import Foundation

/// Action decided by `DoubleTapMovementPolicy` for a 3D surface double-tap or
/// double-click gesture.
enum DoubleTapMovementDecision: Equatable {
    /// Ignore the double-tap and allow normal tap behavior.
    case ignore
    /// Block a double-tap teleport because RLVa `@tploc` is active.
    case blockedByRlva(notice: String)
    /// Dispatch a same-region teleport to the resolved 3D target position.
    case teleport(position: SIMD3<Float>, label: String)
    /// Dispatch Auto-Pilot walk to the resolved 3D target position.
    case walk(position: SIMD3<Float>, label: String)
}

/// Pure-Swift policy deciding whether a 3D viewport double-tap/double-click
/// should teleport, start Auto-Pilot walk, surface an RLVa `@tploc` notice, or
/// be ignored.
enum DoubleTapMovementPolicy {
    /// Standard English RLVa restriction notice when `@tploc` blocks a
    /// double-tap teleport.
    static let rlvaTeleportLocationBlockedNotice =
        "Location teleports are blocked by an RLVa restriction (@tploc)."

    /// Maximum interval (milliseconds) between two touch taps on iOS to count
    /// as a double-tap when `UITouch.tapCount` is not already 2.
    private static let touchDoubleTapMaxIntervalMs: Double = 350

    /// Maximum Manhattan distance (points) between the two touch taps on iOS
    /// to count as a double-tap.
    private static let touchDoubleTapMaxSlopPt: Double = 32

    /// Returns true when a touch-up event should be recognized as a double-tap
    /// without delaying single-tap delivery.
    static func shouldRecognizeTouchDoubleTap(
        tapCount: Int,
        previousTapTimestamp: Double,
        currentTimestamp: Double,
        previousX: Double,
        previousY: Double,
        currentX: Double,
        currentY: Double
    ) -> Bool {
        if tapCount == 2 {
            if previousTapTimestamp <= 0 {
                return true
            }
            let distance = abs(currentX - previousX) + abs(currentY - previousY)
            return distance <= touchDoubleTapMaxSlopPt
        }
        guard previousTapTimestamp > 0 else { return false }
        let elapsedMs = (currentTimestamp - previousTapTimestamp) * 1000
        guard elapsedMs >= 0 && elapsedMs <= touchDoubleTapMaxIntervalMs else {
            return false
        }
        let distance = abs(currentX - previousX) + abs(currentY - previousY)
        return distance <= touchDoubleTapMaxSlopPt
    }

    /// Evaluates whether a double-tap/double-click on the 3D surface should
    /// dispatch movement, show an RLVa block notice, or be ignored.
    static func evaluate(
        mode: DoubleTapMovementMode,
        pick: WorldPickResult?,
        terrainPoint: SIMD3<Float>?,
        hasPendingRezPreset: Bool,
        isBlockingOverlayOpen: Bool,
        isRlvaTeleportLocationRestricted: Bool,
        rlvaBlockedNotice: String = DoubleTapMovementPolicy.rlvaTeleportLocationBlockedNotice
    ) -> DoubleTapMovementDecision {
        guard mode != .off else { return .ignore }
        guard !hasPendingRezPreset, !isBlockingOverlayOpen else { return .ignore }

        let targetPosition: SIMD3<Float>
        let targetLabel: String

        if let pick {
            // Never intercept HUD prims, scripted interactive objects, or avatars.
            if pick.isHudPrim || pick.isScripted || pick.isAvatar {
                return .ignore
            }
            targetPosition = pick.worldPosition
            let trimmed = pick.label.trimmingCharacters(in: .whitespacesAndNewlines)
            targetLabel = trimmed.isEmpty ? formattedCoordinates(targetPosition) : trimmed
        } else if let terrainPoint {
            targetPosition = terrainPoint
            targetLabel = formattedCoordinates(terrainPoint)
        } else {
            return .ignore
        }

        guard targetPosition.x.isFinite,
              targetPosition.y.isFinite,
              targetPosition.z.isFinite else {
            return .ignore
        }

        switch mode {
        case .off:
            return .ignore
        case .teleport:
            if isRlvaTeleportLocationRestricted {
                return .blockedByRlva(notice: rlvaBlockedNotice)
            }
            return .teleport(position: targetPosition, label: targetLabel)
        case .walk:
            return .walk(position: targetPosition, label: targetLabel)
        }
    }

    /// Formats a 3D world position as `(x, y, z)` using safe saturating ints.
    static func formattedCoordinates(_ position: SIMD3<Float>) -> String {
        let x = NavigationCoordinateIntPolicy.rounded(position.x)
        let y = NavigationCoordinateIntPolicy.rounded(position.y)
        let z = NavigationCoordinateIntPolicy.rounded(position.z)
        return "(\(x), \(y), \(z))"
    }

    /// Formats brief status banner text when a double-tap teleport starts.
    static func teleportStatusMessage(for position: SIMD3<Float>) -> String {
        "Teleporting to \(formattedCoordinates(position))…"
    }

    /// Formats brief status banner text when a double-tap Auto-Pilot walk starts.
    static func walkStatusMessage(for position: SIMD3<Float>) -> String {
        "Walking to \(formattedCoordinates(position))…"
    }
}

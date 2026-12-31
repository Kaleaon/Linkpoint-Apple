// Pure-Swift motion contract policy aligned with Linkpoint Design
// `docs/motion-contracts.v1.json` (schema v1).
//
// Defines the canonical `MotionProfile` enum (`REDUCED`, `STANDARD`,
// `EXPRESSIVE`), per-profile timing and SwiftUI spring parameters,
// layout-pack profile assignments across all 21 canonical layouts and
// Apple aliases, and WCAG 2.2 C39 / SCR40 reduced-motion policies.
// Screen-transition timing remains `PLATFORM_RESERVED` (owned by UIKit
// / SwiftUI navigation containers).

import Foundation

/// Canonical motion intensity profile (`docs/motion-contracts.v1.json`).
enum MotionProfile: String, Equatable, CaseIterable {
    case reduced = "REDUCED"
    case standard = "STANDARD"
    case expressive = "EXPRESSIVE"
}

/// Reduced-motion fallback modes (`docs/motion-contracts.v1.json#reducedMotionPolicy`).
enum ReducedMotionMode: String, Equatable, CaseIterable {
    case instant = "INSTANT"
    case disabled = "DISABLED"
    case crossfade = "CROSSFADE"
}

/// Timing and SwiftUI spring parameters for a single `MotionProfile`.
struct MotionProfileTokens: Equatable {
    let settleDuration: Double
    let pressDuration: Double
    let reflowDuration: Double
    let toggleSlideDuration: Double
    let overlayDuration: Double
    let springEnabled: Bool
    let springResponse: Double
    let springDampingFraction: Double
}

/// Pure-Swift mirror of `docs/motion-contracts.v1.json`.
enum MotionTokenPolicy {
    static let contractVersion = 1

    /// Reduced-motion overlay crossfade duration (150 ms, WCAG 2.2 C39).
    static let reducedOverlayDuration: Double = 0.15

    /// Reduced-motion policy modes by animation category.
    static let reducedImperativeMode: ReducedMotionMode = .instant
    static let reducedSpatialMode: ReducedMotionMode = .instant
    static let reducedInfiniteMode: ReducedMotionMode = .disabled
    static let reducedOverlayMode: ReducedMotionMode = .crossfade

    private static let standardTokens = MotionProfileTokens(
        settleDuration: 0.28,
        pressDuration: 0.12,
        reflowDuration: 0.20,
        toggleSlideDuration: 0.18,
        overlayDuration: 0.20,
        springEnabled: false,
        springResponse: 0.28,
        springDampingFraction: 1.0
    )

    private static let expressiveTokens = MotionProfileTokens(
        settleDuration: 0.34,
        pressDuration: 0.10,
        reflowDuration: 0.24,
        toggleSlideDuration: 0.22,
        overlayDuration: 0.24,
        springEnabled: true,
        springResponse: 0.32,
        springDampingFraction: 0.75
    )

    private static let reducedTokens = MotionProfileTokens(
        settleDuration: 0.0,
        pressDuration: 0.0,
        reflowDuration: 0.0,
        toggleSlideDuration: 0.0,
        overlayDuration: 0.0,
        springEnabled: false,
        springResponse: 0.0,
        springDampingFraction: 1.0
    )

    private static let expressiveLayoutKeys: Set<String> = [
        "modern_glass",
        "liquid_glass",
        "material3",
        "m3_expressive",
        "cyberpunk",
        "orbital",
        "stargate",
        "psp_xmb",
    ]

    /// Returns the canonical `MotionProfile` for any layout pack key or alias.
    /// Unknown keys default safely to `.standard`.
    static func motionProfile(forLayoutKey key: String) -> MotionProfile {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = SemanticLookPrimitivesPolicy.canonicalAliases[trimmed] ?? trimmed
        if expressiveLayoutKeys.contains(trimmed) || expressiveLayoutKeys.contains(resolved) {
            return .expressive
        }
        return .standard
    }

    /// Returns the canonical timing and spring parameters for `profile`.
    static func tokens(for profile: MotionProfile) -> MotionProfileTokens {
        switch profile {
        case .standard:
            return standardTokens
        case .expressive:
            return expressiveTokens
        case .reduced:
            return reducedTokens
        }
    }
}

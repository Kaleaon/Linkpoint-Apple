// Linkpoint for iOS — Six-category Beacons & Highlight Transparent overlay model.
//
// Pure Swift (`Foundation` + `simd`): compiles in both SwiftPM (`LinkpointCore`)
// and Xcode (`Linkpoint`).
//
// Mirrors Firestorm Viewer's six object beacon categories (`LLFloaterBeacons` in
// `llfloaterbeacons.cpp` and `floater_beacons.xml`): Physical, Scripted, Touch-only,
// Sound sources, Particle sources, and Media-on-a-Prim (MOAP) sources, along with
// beacon lines, highlight boxes, and configurable beam width (1...16).

import Foundation
import simd

/// The six Firestorm-parity in-world object beacon categories.
enum BeaconCategory: String, CaseIterable, Equatable, Hashable, Identifiable {
    case physical
    case scripted
    case touchOnly
    case sound
    case particle
    case media

    var id: String { rawValue }

    /// Firestorm-aligned RGBA beam and highlight box tint.
    var color: SIMD4<Float> {
        switch self {
        case .physical:
            return SIMD4<Float>(0.15, 0.95, 0.25, 0.90)
        case .scripted:
            return SIMD4<Float>(1.0, 0.18, 0.18, 0.90)
        case .touchOnly:
            return SIMD4<Float>(1.0, 0.85, 0.12, 0.90)
        case .sound:
            return SIMD4<Float>(1.0, 0.55, 0.10, 0.90)
        case .particle:
            return SIMD4<Float>(0.15, 0.88, 1.0, 0.90)
        case .media:
            return SIMD4<Float>(0.82, 0.25, 1.0, 0.90)
        }
    }

    /// SF Symbol representing this beacon category in the Beacons panel.
    var systemImage: String {
        switch self {
        case .physical:
            return "cube.fill"
        case .scripted:
            return "scroll.fill"
        case .touchOnly:
            return "hand.tap.fill"
        case .sound:
            return "speaker.wave.2.fill"
        case .particle:
            return "sparkles"
        case .media:
            return "play.tv.fill"
        }
    }

    /// Accessibility identifier for the category switch row.
    var accessibilityIdentifier: String {
        "beacons_category_\(rawValue)_toggle"
    }

    /// Localization key for the category display label.
    var labelKey: L10nKey {
        switch self {
        case .physical:
            return L10n.Shell.Beacons.physicalObjects
        case .scripted:
            return L10n.Shell.Beacons.scriptedObjects
        case .touchOnly:
            return L10n.Shell.Beacons.touchOnlyObjects
        case .sound:
            return L10n.Shell.Beacons.soundSources
        case .particle:
            return L10n.Shell.Beacons.particleSources
        case .media:
            return L10n.Shell.Beacons.mediaSources
        }
    }
}

/// Live in-memory configuration for the Beacons overlay.
///
/// Intentionally non-persisted: always defaults to all categories disabled on a
/// fresh launch so normal viewing stays clean.
struct BeaconOverlaySettings: Equatable, Hashable {
    static let minLineWidth = 1
    static let maxLineWidth = 16
    static let defaultLineWidth = 2

    /// Currently active beacon object categories.
    var enabledCategories: Set<BeaconCategory> = []
    /// Render vertical pulsing `beacon.filamat` beams above matching objects.
    var showBeaconLines: Bool = true
    /// Render color-coded translucent highlight boxes around matching objects.
    var showHighlights: Bool = true
    /// Beacon beam width in Firestorm's 1...16 scale.
    var lineWidth: Int = defaultLineWidth

    static let `default` = BeaconOverlaySettings()

    /// True when at least one category and at least one visual mode (lines or highlights) is enabled.
    var hasActiveBeacon: Bool {
        !enabledCategories.isEmpty && (showBeaconLines || showHighlights)
    }

    /// Clamped beam width in `minLineWidth...maxLineWidth`.
    var clampedLineWidth: Int {
        min(max(lineWidth, Self.minLineWidth), Self.maxLineWidth)
    }

    mutating func toggle(_ category: BeaconCategory) {
        if enabledCategories.contains(category) {
            enabledCategories.remove(category)
        } else {
            enabledCategories.insert(category)
        }
    }

    mutating func setCategory(_ category: BeaconCategory, enabled: Bool) {
        if enabled {
            enabledCategories.insert(category)
        } else {
            enabledCategories.remove(category)
        }
    }

    mutating func setLineWidth(_ width: Int) {
        lineWidth = min(max(width, Self.minLineWidth), Self.maxLineWidth)
    }

    mutating func clearAll() {
        enabledCategories.removeAll()
    }
}

/// A resolved 3D beacon target matching one or more enabled `BeaconCategory` filters.
struct BeaconTargetMatch: Equatable {
    let localId: Int64
    let position: SIMD3<Float>
    let scale: SIMD3<Float>
    let rotation: simd_quatf
    let category: BeaconCategory
    let color: SIMD4<Float>
}

/// Deterministic evaluator mapping live scene metadata and `BeaconOverlaySettings`
/// to 3D beacon beam & highlight box targets.
enum BeaconOverlayEvaluator {
    /// Converts Firestorm's `1...16` beacon line width into a world-space beam width in metres.
    static func beamWidthMeters(forLineWidth lineWidth: Int) -> Float {
        let clamped = min(
            max(lineWidth, BeaconOverlaySettings.minLineWidth),
            BeaconOverlaySettings.maxLineWidth
        )
        return 0.06 + Float(clamped - 1) * 0.03
    }

    /// Evaluates whether a single world prim matches the given `BeaconCategory`.
    static func matches(
        prim: WorldRenderPrim,
        category: BeaconCategory,
        particleEmitterLocalIds: Set<Int64>,
        activeSoundObjectIds: Set<UUID>
    ) -> Bool {
        guard !prim.isAvatar, !isHudAttachmentPoint(prim.attachmentPoint) else {
            return false
        }
        switch category {
        case .physical:
            return prim.isPhysical
        case .scripted:
            return prim.isScripted
        case .touchOnly:
            return prim.isTouchScripted || (prim.isScripted && prim.clickAction == 0) || prim.clickAction == 1
        case .sound:
            if prim.hasSound {
                return true
            }
            if let fullId = prim.fullId, activeSoundObjectIds.contains(fullId) {
                return true
            }
            return false
        case .particle:
            return prim.hasParticles || particleEmitterLocalIds.contains(prim.localId)
        case .media:
            return prim.hasMedia
        }
    }

    /// Returns all world prims matching at least one enabled beacon category.
    /// When an object matches multiple active categories, the first matching category
    /// in `BeaconCategory.allCases` priority order determines its beam/highlight color.
    static func matchingTargets(
        prims: [WorldRenderPrim],
        particleEmitters: [WorldParticleEmitterSpec],
        activeSoundObjectIds: Set<UUID>,
        settings: BeaconOverlaySettings
    ) -> [BeaconTargetMatch] {
        guard settings.hasActiveBeacon else { return [] }
        let emitterIds = Set(particleEmitters.map(\.sourceLocalId))
        let orderedEnabled = BeaconCategory.allCases.filter { settings.enabledCategories.contains($0) }
        guard !orderedEnabled.isEmpty else { return [] }

        var results: [BeaconTargetMatch] = []
        results.reserveCapacity(min(prims.count, 64))
        for prim in prims {
            guard !prim.isAvatar, !isHudAttachmentPoint(prim.attachmentPoint) else {
                continue
            }
            for category in orderedEnabled {
                if matches(
                    prim: prim,
                    category: category,
                    particleEmitterLocalIds: emitterIds,
                    activeSoundObjectIds: activeSoundObjectIds
                ) {
                    results.append(BeaconTargetMatch(
                        localId: prim.localId,
                        position: prim.position,
                        scale: prim.scale,
                        rotation: prim.rotation,
                        category: category,
                        color: category.color
                    ))
                    break
                }
            }
        }
        return results
    }
}

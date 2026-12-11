// Linkpoint for iOS — CinematicLook core contract
// (mirror cycle 417, STAGED).
//
// Swift translation of Android 087c87c7 CinematicLook core
// contract as briefed by the mirror coordinator: PhotoLookFilter
// presets, ToneMapperCurve, StudioBackdropMode, defaults,
// resolve clamps, circle-of-confusion, and >0.02 active
// thresholds. Landing is BLOCKED on the s896 execution-risk
// flag — this file is staged only, not landed to
// Kaleaon/Linkpoint-Apple.
//
// iOS parameters (translation, never a copy of Android/macOS
// shell): Swift/SwiftUI, touch, single-window phone/tablet,
// safe areas owned by the shell, Filament on Metal over the
// iosArm64/iosSimulatorArm64 XCFramework. Pure value-type
// policy — no SwiftUI/UIKit, no Filament/Metal calls. The shell
// binds sliders/pickers (44pt minimum touch targets, controls
// inside the safe area), persists state, and feeds the resolved
// values to the Metal post chain / depth-of-field pass; that
// live wiring is catch-up, not claimed here.
//
// Preset tuple order is (exposure, contrast, saturation,
// temperature). Resolve combines preset with manual controls:
// exposure/temperature add, contrast/saturation multiply, then
// clamp — Neutral is the identity, so defaults resolve neutral.
// Verify this combination rule against Android source at
// landing (gap G-417-2 in CINEMATIC-LOOK-IOS.md).

import Foundation

enum PhotoLookFilter: String, CaseIterable, Equatable {
    case neutral = "NEUTRAL"
    case goldenFilm = "GOLDEN_FILM"
    case noir = "NOIR"
    case cyberNeon = "CYBER_NEON"
    case pastelDream = "PASTEL_DREAM"
    case arcticFrost = "ARCTIC_FROST"

    var label: String {
        switch self {
        case .neutral: return "Neutral"
        case .goldenFilm: return "Golden Film"
        case .noir: return "Noir B&W"
        case .cyberNeon: return "Cyber Neon"
        case .pastelDream: return "Pastel Dream"
        case .arcticFrost: return "Arctic Frost"
        }
    }

    var exposure: Double {
        switch self {
        case .neutral: return 0
        case .goldenFilm: return 0.12
        case .noir: return 0.05
        case .cyberNeon: return 0.08
        case .pastelDream: return 0.22
        case .arcticFrost: return 0.06
        }
    }

    var contrast: Double {
        switch self {
        case .neutral: return 1
        case .goldenFilm: return 1.08
        case .noir: return 1.32
        case .cyberNeon: return 1.20
        case .pastelDream: return 0.90
        case .arcticFrost: return 1.06
        }
    }

    var saturation: Double {
        switch self {
        case .neutral: return 1
        case .goldenFilm: return 1.14
        case .noir: return 0.04
        case .cyberNeon: return 1.38
        case .pastelDream: return 0.86
        case .arcticFrost: return 0.88
        }
    }

    var temperature: Double {
        switch self {
        case .neutral: return 0
        case .goldenFilm: return 0.26
        case .noir: return -0.05
        case .cyberNeon: return -0.18
        case .pastelDream: return 0.10
        case .arcticFrost: return -0.34
        }
    }
}

enum ToneMapperCurve: String, CaseIterable, Equatable {
    case neutral = "NEUTRAL"
    case aces = "ACES"
    case filmic = "FILMIC"
    case linear = "LINEAR"

    var label: String {
        switch self {
        case .neutral: return "Neutral"
        case .aces: return "ACES"
        case .filmic: return "Filmic"
        case .linear: return "Linear"
        }
    }
}

/// Tuple order is (isolatesSubject, red, green, blue); WORLD
/// keeps the live scene, studio modes replace the backdrop.
enum StudioBackdropMode: String, CaseIterable, Equatable {
    case world = "WORLD"
    case studioBlack = "STUDIO_BLACK"
    case studioWhite = "STUDIO_WHITE"
    case chromaGreen = "CHROMA_GREEN"
    case softSlate = "SOFT_SLATE"

    var label: String {
        switch self {
        case .world: return "World"
        case .studioBlack: return "Studio Black"
        case .studioWhite: return "Studio White"
        case .chromaGreen: return "Chroma Green"
        case .softSlate: return "Soft Slate"
        }
    }

    var isolatesSubject: Bool { self != .world }

    var red: Double {
        switch self {
        case .world: return 0
        case .studioBlack: return 0.02
        case .studioWhite: return 0.96
        case .chromaGreen: return 0.02
        case .softSlate: return 0.14
        }
    }

    var green: Double {
        switch self {
        case .world: return 0
        case .studioBlack: return 0.02
        case .studioWhite: return 0.96
        case .chromaGreen: return 0.78
        case .softSlate: return 0.17
        }
    }

    var blue: Double {
        switch self {
        case .world: return 0
        case .studioBlack: return 0.03
        case .studioWhite: return 0.98
        case .chromaGreen: return 0.14
        case .softSlate: return 0.22
        }
    }
}

struct CinematicLookState: Equatable {
    var filter: PhotoLookFilter = .neutral
    var toneMapper: ToneMapperCurve = .neutral
    var exposure: Double = 0
    var contrast: Double = 1
    var saturation: Double = 1
    var temperature: Double = 0
    var depthOfFieldEnabled: Bool = false
    var focusDistanceMeters: Double = 4.0
    var fStop: Double = 2.8
    var isolateSubject: Bool = false
    var backdrop: StudioBackdropMode = .world

    /// Deviation above which a grade term counts as active.
    static let activeThreshold = 0.02

    func resolve() -> ResolvedCinematicLook {
        let exposure = Self.clamp(exposure + filter.exposure,
                                  -2.5, 2.5, fallback: 0)
        let contrast = Self.clamp(contrast * filter.contrast,
                                  0.4, 2, fallback: 1)
        let saturation = Self.clamp(saturation * filter.saturation,
                                    0, 2, fallback: 1)
        let temperature = Self.clamp(temperature + filter.temperature,
                                     -1, 1, fallback: 0)
        let focus = Self.clamp(focusDistanceMeters, 0.5, 120, fallback: 4.0)
        let fStop = Self.clamp(self.fStop, 1.4, 16, fallback: 2.8)
        let coc = Self.clamp(2.8 / fStop, 0.18, 2.2, fallback: 1)
        let backdropActive = isolateSubject && backdrop.isolatesSubject
        let gradeActive = filter != .neutral
            || toneMapper != .neutral
            || abs(exposure) > Self.activeThreshold
            || abs(contrast - 1) > Self.activeThreshold
            || abs(saturation - 1) > Self.activeThreshold
            || abs(temperature) > Self.activeThreshold
        return ResolvedCinematicLook(
            filter: filter, toneMapper: toneMapper,
            exposure: exposure, contrast: contrast,
            saturation: saturation, temperature: temperature,
            depthOfFieldEnabled: depthOfFieldEnabled,
            focusDistanceMeters: focus, fStop: fStop,
            circleOfConfusion: coc,
            isolateSubject: isolateSubject,
            backdrop: backdropActive ? backdrop : .world,
            backdropActive: backdropActive,
            gradeActive: gradeActive,
            isActive: gradeActive || depthOfFieldEnabled || backdropActive
        )
    }

    /// Non-finite input resolves to the neutral fallback rather
    /// than poisoning the post chain (iOS hardening; sliders
    /// cannot produce NaN, restored prefs could).
    static func clamp(_ value: Double, _ lower: Double,
                      _ upper: Double, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, lower), upper)
    }
}

struct ResolvedCinematicLook: Equatable {
    let filter: PhotoLookFilter
    let toneMapper: ToneMapperCurve
    let exposure: Double
    let contrast: Double
    let saturation: Double
    let temperature: Double
    let depthOfFieldEnabled: Bool
    let focusDistanceMeters: Double
    let fStop: Double
    let circleOfConfusion: Double
    let isolateSubject: Bool
    /// Effective backdrop: WORLD unless isolation is on and a
    /// studio mode is selected.
    let backdrop: StudioBackdropMode
    let backdropActive: Bool
    let gradeActive: Bool
    let isActive: Bool
}

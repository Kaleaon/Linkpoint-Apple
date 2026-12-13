// Linkpoint for iOS — graphics & render settings (mirror cycle 116).
//
// Swift-side mirror of the RENDER SETTINGS half of Linkpoint-Android
// trunk commit `6bb511b5` ("feat: add asset upload workflow and render
// settings", parent `d7fb4747`, tree `c10fd43f`, committed 2026-12-03
// 16:08:01 CST). Only the render-settings half is mirrored here — the
// asset-upload half, haptics, the world chat bar, and the misc UI
// touches in the same trunk commit are queued for later cycles.
//
// Trunk sources, SHA-verified by recomputing the git blob hash of the
// fetched content (see `docs/RENDER-SETTINGS-IOS.md`, F116.1):
// - `Prefs.kt` (blob `0f5942f8…`, 22,138 bytes) — the render pref keys
// - `GraphicsSettingsSection.kt` (blob `6c2c1acc…`, 30,203 bytes) —
//   the SL-style Graphics & Quality panel
// - `WorldRenderOptimization.kt` (blob `6806e6f1…`, 21,222 bytes) —
//   the 7-step presets, clamps, resolution profile, frame gate
// - `AdaptiveVSyncController.kt` (blob `54076733…`, 14,893 bytes) —
//   V-Sync modes + adaptive pacing
// - `DevicePowerDisplayMonitor.kt` (blob `dcf4f7cd…`, 8,226 bytes) —
//   live display/power telemetry (Android-only observer; the iOS
//   snapshot below is its translation, not a copy)
// - `WorldRenderer.kt` (blob `390573c0…`, 142,507 bytes) — the
//   optimization hooks (shadow-caster filter, resolution profile,
//   vsync frame gate, streaming tiers, predictive preload call)
// - Tests: `WorldRenderOptimizationTest.kt` (blob `9b489e0e…`,
//   14,703 bytes, 10 @Test) + `AdaptiveVSyncControllerTest.kt`
//   (blob `4265ef6a…`, 8,159 bytes, 6 @Test) — transliterated as
//   vectors C1–C24 in `docs/RENDER-SETTINGS-IOS.md`, not as XCTest:
//   no Xcode here, and the trunk tests are JVM tests the same way.
// - `PredictiveTexturePreloader.kt` (blob `a75463f1…`, 22,957 bytes)
//   read as supporting evidence for the `predictiveTexturePreloading`
//   pref only — the preloader engine itself has NO iOS equivalent
//   yet (O116.6); only its on/off pref is mirrored.
// - `SettingsThemeStyle.kt` (blob `4be47350…`) is NOT re-mirrored —
//   covered by the cycle-115 equivalents.
//
// TRUNK VALUES GOVERN — A BRIEF-NUMBERS TRAP (F116.2, documented,
// not silently followed): the cycle-116 coordinator brief states
// draw distance 64–256 m default 160, max objects 300–2000 default
// 1200, LOD 0.5–2.0x default 1.0x. The fetched trunk code says
// otherwise, and the code is the source: draw 32–512 m default 128
// (`DEFAULT_DRAW_DISTANCE_METERS`), objects 300–2500 default 1000,
// LOD 0.5–4.0x default 1.25 (`DEFAULT_LOD_FACTOR`). This file pins
// the CODE values. The brief's numbers match no trunk constant —
// 160 m is the Mid-High preset's draw distance, not a default.
//
// iOS PARAMETERS (translation, never a copy of Android code):
// - Swift + SwiftUI, Filament on Metal — the Metal renderer does
//   not exist yet, so these settings persist and the settings UI
//   edits them; the renderer leg applies them (O116.5). Nothing
//   here claims a Metal vsync semantic: the V-Sync modes resolve
//   to a CADisplayLink / preferredFramesPerSecond translation
//   (see `VSyncDecision.iosFramePacing`), documented as a mapping.
// - Battery Saver maps onto iOS Low Power Mode awareness
//   (`ProcessInfo.isLowPowerModeEnabled` + `UIDevice` battery +
//   `ProcessInfo.thermalState`) — no invented battery API: every
//   read below is a real iOS API, and the thermal mapping
//   (serious/critical → throttling) is a labelled Linkpoint choice.
// - Persistence is per account (the shell's settings-store
//   pattern — one JSON blob per grid + avatar name in
//   UserDefaults, same as `LodPreferences` / `AnimeshPreferences`).
//   The trunk stores flat SharedPreferences keys
//   (`draw_distance_meters`, …); iOS stores one blob — the KEYS
//   are pinned in the doc for cross-platform debugging, the blob
//   is the iOS store.
// - `hapticFeedbackEnabled` is persisted per account (default
//   true, trunk parity) and injected into SwiftUI via
//   `@Environment(\.hapticsEnabled)` to gate all app haptics.
//
// RELATIONSHIP TO `LodPreferences` (F116.3, a trap, not a merge):
// iOS already has `LodPreferences` (cycle 14) with VIEWER defaults
// — draw distance 192 m, LOD factor 1.0, ranges 16–512 m /
// 0.01–4.0x. The trunk's new mobile defaults (128 m / 1.25x,
// 32–512 m / 0.5–4.0x) are DIFFERENT values for the same two
// quantities. This cycle does NOT merge them and does NOT rewire
// `LodPreferences`: the renderer leg must pick one source of truth
// (O116.1). Until then the two stores coexist and the Graphics
// panel is the SL-style panel while the LOD sheet stays the
// viewer-default sheet.

import Foundation
#if canImport(UIKit)
    import UIKit
#endif

// MARK: - SSAO quality (mirror cycle 514, Android PR #386)

/// Screen-space ambient occlusion quality for Filament's
/// `View.ambientOcclusionOptions` (Metal on iOS). Keys, labels,
/// default, and the preset ladder below are verbatim from Android
/// PR #386 (`SsaoQuality` in `WorldRenderOptimization.kt`, merge
/// dbda1e28); AA (FXAA/TAA/MSAA) and SSR from the same PR are the
/// recorded remainder of this slice, not silently dropped.
enum SsaoQuality: String, CaseIterable, Codable, Equatable {
    case off
    case low
    case medium
    case high

    var key: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Off"
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }

    var shortLabel: String {
        switch self {
        case .medium: return "Med"
        default: return label
        }
    }

    /// Ladder rank for nearest-preset scoring (Android `ordinal`).
    var ordinal: Int {
        switch self {
        case .off: return 0
        case .low: return 1
        case .medium: return 2
        case .high: return 3
        }
    }

    static let `default`: SsaoQuality = .medium

    /// Trunk `byKey`: case-insensitive, unknown/nil -> default.
    static func byKey(_ key: String?) -> SsaoQuality {
        guard let key else { return .default }
        return SsaoQuality.allCases.first { $0.key.lowercased() == key.lowercased() } ?? .default
    }
}

// MARK: - Anti-aliasing mode (mirror cycle 515, Android PR #386)

/// Anti-aliasing mode for Filament post-processing / MSAA
/// (Metal on iOS). Keys, default, and the preset ladder below
/// mirror Android PR #386 (`AntiAliasingMode`, merge dbda1e28):
/// none / fxaa (default) / taa / msaa_4x. This is the AA slice
/// recorded as remainder G-514-1 in docs/MIRROR-CYCLE-514.md;
/// SSR from the same PR remains the recorded remainder.
enum AntiAliasingMode: String, CaseIterable, Codable, Equatable {
    case none
    case fxaa
    case taa
    case msaa4x = "msaa_4x"

    var key: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Off"
        case .fxaa: return "FXAA"
        case .taa: return "TAA"
        case .msaa4x: return "MSAA 4x"
        }
    }

    /// Ladder rank for nearest-preset scoring (Android `ordinal`).
    var ordinal: Int {
        switch self {
        case .none: return 0
        case .fxaa: return 1
        case .taa: return 2
        case .msaa4x: return 3
        }
    }

    /// MSAA sample count this mode requests before gating.
    var requestedMsaaSamples: Int { self == .msaa4x ? 4 : 1 }

    static let `default`: AntiAliasingMode = .fxaa

    /// Trunk `byKey`: case-insensitive, unknown/nil -> default.
    static func byKey(_ key: String?) -> AntiAliasingMode {
        guard let key else { return .default }
        return AntiAliasingMode.allCases.first { $0.key.lowercased() == key.lowercased() } ?? .default
    }
}

// MARK: - Graphics presets (trunk `GraphicsPreset`, verbatim)

/// Second Life–standard 7-step Quality & Speed graphics presets
/// (`Low` through `Ultra`), matching the official SL Viewer and
/// Firestorm Preferences → Graphics ladder while staying within
/// safe mobile Filament GPU budgets. Every value below is verbatim
/// from `WorldRenderOptimization.kt` at trunk `6bb511b5`.
enum GraphicsPreset: Int, CaseIterable, Codable, Equatable {
    case low = 0
    case lowMid = 1
    case mid = 2
    case midHigh = 3
    case high = 4
    case highUltra = 5
    case ultra = 6

    var key: String {
        switch self {
        case .low: return "low"
        case .lowMid: return "low_mid"
        case .mid: return "mid"
        case .midHigh: return "mid_high"
        case .high: return "high"
        case .highUltra: return "high_ultra"
        case .ultra: return "ultra"
        }
    }

    var label: String {
        switch self {
        case .low: return "Low"
        case .lowMid: return "Low-Mid"
        case .mid: return "Mid"
        case .midHigh: return "Mid-High"
        case .high: return "High"
        case .highUltra: return "High+"
        case .ultra: return "Ultra"
        }
    }

    /// The short label the trunk shows on the tier chips. Note the
    /// trunk's `shortLabel` for High-Ultra is "High+" (not "High-Ultra").
    var shortLabel: String {
        switch self {
        case .highUltra: return "High+"
        default: return label
        }
    }

    var summary: String {
        switch self {
        case .low: return "64m draw · 500 objects · 0.75x LOD · no shadows · max battery"
        case .lowMid: return "96m draw · 750 objects · 1.0x LOD · dynamic sky · no shadows"
        case .mid: return "128m draw · 1000 objects · 1.25x LOD · sun shadows · glow on"
        case .midHigh: return "160m draw · 1300 objects · 1.5x LOD · crisp sun shadows · dynamic res"
        case .high: return "224m draw · 1600 objects · 2.0x LOD · sun + projector shadows · native res"
        case .highUltra: return "320m draw · 2000 objects · 2.5x LOD · high-res shadows & projectors"
        case .ultra: return "512m draw · 2500 objects · 4.0x LOD · max shadows, VRAM & avatars"
        }
    }

    var drawDistanceMeters: Float {
        switch self {
        case .low: return 64
        case .lowMid: return 96
        case .mid: return 128
        case .midHigh: return 160
        case .high: return 224
        case .highUltra: return 320
        case .ultra: return 512
        }
    }

    var maxDrawnObjects: Int {
        switch self {
        case .low: return 500
        case .lowMid: return 750
        case .mid: return 1000
        case .midHigh: return 1300
        case .high: return 1600
        case .highUltra: return 2000
        case .ultra: return 2500
        }
    }

    var lodFactor: Float {
        switch self {
        case .low: return 0.75
        case .lowMid: return 1.0
        case .mid: return 1.25
        case .midHigh: return 1.5
        case .high: return 2.0
        case .highUltra: return 2.5
        case .ultra: return 4.0
        }
    }

    var dynamicResolutionEnabled: Bool {
        switch self {
        case .low, .lowMid, .mid, .midHigh: return true
        case .high, .highUltra, .ultra: return false
        }
    }

    var dynamicResolutionMinScale: Float {
        switch self {
        case .low: return 0.60
        case .lowMid: return 0.65
        case .mid: return 0.70
        case .midHigh: return 0.75
        case .high: return 0.85
        case .highUltra: return 0.90
        case .ultra: return 1.0
        }
    }

    /// 0 = none, 1 = Sun/Moon, 2 = Sun/Moon + projectors.
    var shadowDetail: Int {
        switch self {
        case .low, .lowMid: return 0
        case .mid, .midHigh: return 1
        case .high, .highUltra, .ultra: return 2
        }
    }

    var shadowResolutionScale: Float {
        switch self {
        case .low: return 0.5
        case .lowMid, .mid: return 0.75
        case .midHigh, .high: return 1.0
        case .highUltra: return 1.25
        case .ultra: return 1.5
        }
    }

    var glowOn: Bool {
        switch self {
        case .low, .lowMid: return false
        case .mid, .midHigh, .high, .highUltra, .ultra: return true
        }
    }

    var dynamicSkyIbl: Bool {
        switch self {
        case .low: return false
        case .lowMid, .mid, .midHigh, .high, .highUltra, .ultra: return true
        }
    }

    var gpuSkinningEnabled: Bool { true }

    /// SSAO rung of the ladder (Android PR #386): Low off,
    /// Low-Mid low, Mid/Mid-High medium, High and up high.
    var ssaoQuality: SsaoQuality {
        switch self {
        case .low: return .off
        case .lowMid: return .low
        case .mid, .midHigh: return .medium
        case .high, .highUltra, .ultra: return .high
        }
    }

    /// AA rung of the ladder (Android PR #386): FXAA for the
    /// first four tiers (Low through Mid-High), TAA for the
    /// top three (High and up). MSAA 4x is a user pick only,
    /// never a preset rung.
    var antiAliasingMode: AntiAliasingMode {
        switch self {
        case .low, .lowMid, .mid, .midHigh: return .fxaa
        case .high, .highUltra, .ultra: return .taa
        }
    }

    /// SSR rung of the ladder (Android PR #386): off for the
    /// first four tiers (Low through Mid-High), on for the top
    /// three (High and up). A plain Bool like Android's
    /// `ssrEnabled` — PR #386 has no SSR quality enum.
    var ssrEnabled: Bool {
        switch self {
        case .low, .lowMid, .mid, .midHigh: return false
        case .high, .highUltra, .ultra: return true
        }
    }

    var vramBudgetMb: Int {
        switch self {
        case .low: return 128
        case .lowMid: return 192
        case .mid: return 256
        case .midHigh: return 320
        case .high: return 512
        case .highUltra: return 768
        case .ultra: return 1024
        }
    }

    var maxAvatarComplexity: Int {
        switch self {
        case .low: return 50_000
        case .lowMid: return 80_000
        case .mid: return 120_000
        case .midHigh: return 160_000
        case .high: return 200_000
        case .highUltra: return 260_000
        case .ultra: return 350_000
        }
    }

    func toSnapshot() -> GraphicsQualitySnapshot {
        GraphicsQualitySnapshot(
            drawDistanceMeters: drawDistanceMeters,
            maxDrawnObjects: maxDrawnObjects,
            lodFactor: lodFactor,
            dynamicResolutionEnabled: dynamicResolutionEnabled,
            shadowDetail: shadowDetail,
            shadowResolutionScale: shadowResolutionScale,
            glowOn: glowOn,
            dynamicSkyIbl: dynamicSkyIbl,
            gpuSkinningEnabled: gpuSkinningEnabled,
            vramBudgetMb: vramBudgetMb,
            maxAvatarComplexity: maxAvatarComplexity,
            ssaoQuality: ssaoQuality,
            antiAliasingMode: antiAliasingMode,
            ssrEnabled: ssrEnabled
        )
    }

    /// The trunk's recommended preset (`GraphicsPreset.RECOMMENDED`).
    static let recommended: GraphicsPreset = .mid

    /// Trunk `byLevel`: out-of-range levels clamp to the ends.
    static func byLevel(_ level: Int) -> GraphicsPreset {
        GraphicsPreset(rawValue: min(max(level, 0), 6)) ?? .mid
    }

    /// Trunk `byKey`: "balanced" is an alias for Mid; anything
    /// unknown falls back to the recommended preset (never nil).
    static func byKey(_ key: String?) -> GraphicsPreset {
        guard let key else { return .recommended }
        if key.lowercased() == "balanced" { return .mid }
        return GraphicsPreset.allCases.first { $0.key.lowercased() == key.lowercased() } ?? .recommended
    }
}

// MARK: - Quality snapshot (trunk `GraphicsQualitySnapshot`)

/// Complete snapshot of all Second Life–style 3D graphics settings
/// for preset matching, user-saved custom presets (Firestorm / SL
/// Viewer parity), and live diagnostics. Field-for-field the trunk
/// `GraphicsQualitySnapshot`.
struct GraphicsQualitySnapshot: Codable, Equatable {
    var drawDistanceMeters: Float
    var maxDrawnObjects: Int
    var lodFactor: Float
    var dynamicResolutionEnabled: Bool
    var shadowDetail: Int
    var shadowResolutionScale: Float
    var glowOn: Bool
    var dynamicSkyIbl: Bool
    var gpuSkinningEnabled: Bool
    var vramBudgetMb: Int
    var maxAvatarComplexity: Int
    /// SSAO quality (Android PR #386). Defaulted so existing
    /// memberwise constructions keep compiling; the saved-preset
    /// codec defaults a legacy blob without `ssao` to `.medium`,
    /// exactly like Android's `optString` fallback.
    var ssaoQuality: SsaoQuality = .medium
    /// Anti-aliasing mode (Android PR #386). Defaulted like
    /// `ssaoQuality`; the codec defaults a legacy blob without
    /// `aa` to `.fxaa`, Android's `optString` fallback.
    var antiAliasingMode: AntiAliasingMode = .fxaa
    /// Screen-space reflections toggle (Android PR #386).
    /// Defaulted like `antiAliasingMode`; the codec defaults a
    /// legacy blob without `ssr` to false, Android's
    /// `optBoolean("ssr", false)` fallback.
    var ssrEnabled: Bool = false

    func clamped() -> GraphicsQualitySnapshot {
        GraphicsQualitySnapshot(
            drawDistanceMeters: WorldRenderOptimization.clampDrawDistance(drawDistanceMeters),
            maxDrawnObjects: WorldRenderOptimization.clampMaxObjects(maxDrawnObjects),
            lodFactor: WorldRenderOptimization.clampLodFactor(lodFactor),
            dynamicResolutionEnabled: dynamicResolutionEnabled,
            shadowDetail: min(max(shadowDetail, 0), 2),
            shadowResolutionScale: min(max(shadowResolutionScale, 0.5), 1.5),
            glowOn: glowOn,
            dynamicSkyIbl: dynamicSkyIbl,
            gpuSkinningEnabled: gpuSkinningEnabled,
            vramBudgetMb: min(max(vramBudgetMb, 64), 1024),
            maxAvatarComplexity: min(max(maxAvatarComplexity, 20_000), 350_000),
            ssaoQuality: ssaoQuality,
            antiAliasingMode: antiAliasingMode,
            ssrEnabled: ssrEnabled
        )
    }

    /// Trunk `approxEquals`: 1 m draw tolerance, 0.05 LOD /
    /// shadow-scale tolerance, exact match on everything else.
    func approxEquals(_ other: GraphicsQualitySnapshot) -> Bool {
        abs(drawDistanceMeters - other.drawDistanceMeters) < 1
            && maxDrawnObjects == other.maxDrawnObjects
            && abs(lodFactor - other.lodFactor) < 0.05
            && dynamicResolutionEnabled == other.dynamicResolutionEnabled
            && shadowDetail == other.shadowDetail
            && abs(shadowResolutionScale - other.shadowResolutionScale) < 0.05
            && glowOn == other.glowOn
            && dynamicSkyIbl == other.dynamicSkyIbl
            && gpuSkinningEnabled == other.gpuSkinningEnabled
            && vramBudgetMb == other.vramBudgetMb
            && maxAvatarComplexity == other.maxAvatarComplexity
            && ssaoQuality == other.ssaoQuality
            && antiAliasingMode == other.antiAliasingMode
            && ssrEnabled == other.ssrEnabled
    }
}

// MARK: - Saved presets + JSON codec (trunk `SavedGraphicsPresetCodec`)

/// A user-saved named graphics preset (e.g. "Clubbing",
/// "Photography", "Sailing"), mirroring Second Life / Firestorm's
/// Save/Load Graphics Preset workflow.
struct SavedGraphicsPreset: Codable, Equatable {
    var name: String
    var snapshot: GraphicsQualitySnapshot
}

/// Pure JSON codec for persisting user-saved graphics presets. The
/// wire keys (`draw`, `objs`, `lod`, `dynRes`, `shadows`,
/// `shadowScale`, `glow`, `skyIbl`, `gpuSkin`, `vram`, `arc`) are
/// verbatim from the trunk codec so a preset blob means the same
/// thing on both platforms. Decode is FAIL-OPEN: malformed JSON, a
/// non-object entry, or an empty name drops that entry (or the whole
/// list), never crashes and never throws — exactly like the trunk's
/// `runCatching { … }.getOrDefault(emptyList())`.
enum SavedGraphicsPresetCodec {
    static let maxSavedPresets = 12
    static let maxPresetNameLength = 32

    /// Trunk `sanitizeName`: trim, collapse inner whitespace to
    /// single spaces, cap at 32 characters.
    static func sanitizeName(_ raw: String) -> String {
        let collapsed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return String(collapsed.prefix(maxPresetNameLength))
    }

    /// Encode at most 12 presets; each snapshot is clamped first.
    /// The trunk writes JSON numbers as doubles for the floats.
    static func encode(_ presets: [SavedGraphicsPreset]) -> String {
        let clipped = presets.prefix(maxSavedPresets).map { preset in
            SavedGraphicsPreset(name: sanitizeName(preset.name), snapshot: preset.snapshot.clamped())
        }
        let array: [[String: Any]] = clipped.map { preset in
            let s = preset.snapshot
            return [
                "name": preset.name,
                "draw": Double(s.drawDistanceMeters),
                "objs": s.maxDrawnObjects,
                "lod": Double(s.lodFactor),
                "dynRes": s.dynamicResolutionEnabled,
                "shadows": s.shadowDetail,
                "shadowScale": Double(s.shadowResolutionScale),
                "glow": s.glowOn,
                "skyIbl": s.dynamicSkyIbl,
                "gpuSkin": s.gpuSkinningEnabled,
                "vram": s.vramBudgetMb,
                "arc": s.maxAvatarComplexity,
                "ssao": s.ssaoQuality.key,
                "aa": s.antiAliasingMode.key,
                "ssr": s.ssrEnabled,
            ]
        }
        guard
            let data = try? JSONSerialization.data(withJSONObject: array, options: []),
            let text = String(data: data, encoding: .utf8)
        else { return "[]" }
        return text
    }

    /// Decode a stored preset blob. Fail-open: anything unparseable
    /// returns an empty list. Per-entry decode defaults are the
    /// trunk's `opt*` defaults (draw 128, objs 1000, lod 1.25,
    /// dynRes true, shadows 1, shadowScale 1.0, glow true,
    /// skyIbl true, gpuSkin true, vram 256, arc 120000); each
    /// decoded snapshot is clamped, and the list caps at 12.
    static func decode(_ raw: String?) -> [SavedGraphicsPreset] {
        guard
            let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let data = raw.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data, options: []),
            let array = json as? [[String: Any]]
        else { return [] }
        var out: [SavedGraphicsPreset] = []
        for obj in array {
            guard let name = obj["name"] as? String else { continue }
            let clean = sanitizeName(name)
            guard !clean.isEmpty else { continue }
            let snap = GraphicsQualitySnapshot(
                drawDistanceMeters: Float((obj["draw"] as? Double) ?? Double(WorldRenderOptimization.defaultDrawDistanceMeters)),
                maxDrawnObjects: (obj["objs"] as? Int) ?? WorldRenderOptimization.defaultDrawnObjects,
                lodFactor: Float((obj["lod"] as? Double) ?? Double(WorldRenderOptimization.defaultLodFactor)),
                dynamicResolutionEnabled: (obj["dynRes"] as? Bool) ?? true,
                shadowDetail: (obj["shadows"] as? Int) ?? 1,
                shadowResolutionScale: Float((obj["shadowScale"] as? Double) ?? 1.0),
                glowOn: (obj["glow"] as? Bool) ?? true,
                dynamicSkyIbl: (obj["skyIbl"] as? Bool) ?? true,
                gpuSkinningEnabled: (obj["gpuSkin"] as? Bool) ?? true,
                vramBudgetMb: (obj["vram"] as? Int) ?? 256,
                maxAvatarComplexity: (obj["arc"] as? Int) ?? 120_000,
                ssaoQuality: SsaoQuality.byKey(obj["ssao"] as? String),
                antiAliasingMode: AntiAliasingMode.byKey(obj["aa"] as? String),
                // Only a JSON Bool enables SSR: a legacy blob
                // without `ssr`, or a mistyped value ("true",
                // 1), reads false — never silently on.
                ssrEnabled: (obj["ssr"] as? Bool) ?? false
            ).clamped()
            out.append(SavedGraphicsPreset(name: clean, snapshot: snap))
        }
        return Array(out.prefix(maxSavedPresets))
    }
}

// MARK: - Render optimization (trunk `WorldRenderOptimization`)

/// Pure, testable heuristics for mobile Filament 3D rendering
/// optimization: SL-standard bounds clamping, preset matching, and
/// dynamic resolution scale. Only the settings-consumable pure
/// functions are mirrored here: `shouldCastShadows` needs the
/// trunk's `SimObject`/`PCode` scene model and
/// `faceRequiresCpuSkinning` / `canUseOpaqueGpuSkinning` need the
/// rigged-mesh model — neither exists on iOS yet, so both stay
/// with the renderer leg (O116.5), not silently stubbed.
enum WorldRenderOptimization {
    static let minDrawDistanceMeters: Float = 32
    static let maxDrawDistanceMeters: Float = 512
    static let defaultDrawDistanceMeters: Float = 128

    static let minDrawnObjects = 300
    static let maxDrawnObjects = 2500
    static let defaultDrawnObjects = 1000

    static let minLodFactor: Float = 0.5
    static let maxLodFactor: Float = 4.0
    static let defaultLodFactor: Float = 1.25

    static let defaultDynamicResMinScale: Float = 0.70
    static let batterySaverTargetFps = 30
    static let batterySaverFrameIntervalNs: Int64 = 1_000_000_000 / 30
    static let batterySaverFrameToleranceNs: Int64 = 2_000_000
    static let batterySaverMinResScale: Float = 0.50
    static let batterySaverMaxResScale: Float = 0.72
    static let streamingSyncIntervalNs: Int64 = 120_000_000
    static let idleSyncIntervalNs: Int64 = 500_000_000
    static let priorityAvatarRangeMeters: Float = 32

    /// Resolved Filament dynamic-resolution scaling profile for the
    /// active graphics + power mode.
    struct RenderResolutionProfile: Equatable {
        var enabled: Bool
        var minScale: Float
        var maxScale: Float
        var highQualityUpscaling: Bool
    }

    static func clampDrawDistance(_ meters: Float) -> Float {
        min(max(meters, minDrawDistanceMeters), maxDrawDistanceMeters)
    }

    static func clampMaxObjects(_ count: Int) -> Int {
        min(max(count, minDrawnObjects), maxDrawnObjects)
    }

    static func clampLodFactor(_ factor: Float) -> Float {
        min(max(factor, minLodFactor), maxLodFactor)
    }

    /// Resolve the minimum dynamic-resolution scale factor for
    /// Filament's `DynamicResolutionOptions`. Lower draw/object
    /// budgets scale slightly more aggressively under GPU load.
    static func dynamicResolutionMinScale(drawDistanceMeters: Float, maxDrawnObjects: Int) -> Float {
        if drawDistanceMeters <= 104 || maxDrawnObjects <= 750 { return 0.60 }
        if drawDistanceMeters >= 220 && maxDrawnObjects >= 1600 { return 0.80 }
        return defaultDynamicResMinScale
    }

    /// Resolve the active 3D render resolution profile. When
    /// Battery Saver is active it FORCES reduced resolution capped
    /// at 72% linear / ~52% fragment fill-rate with a 50% floor
    /// and lightweight upscaling — even if dynamic resolution is
    /// off. That override is the battery-saver vs dynamic-resolution
    /// interaction trap (F116.4): the UI shows the dynamic-resolution
    /// toggle as managed-by-Battery-Saver while it is on, exactly
    /// like the trunk panel does.
    static func resolveRenderResolutionProfile(
        dynamicResolutionEnabled: Bool,
        drawDistanceMeters: Float,
        maxDrawnObjects: Int,
        batterySaverEnabled: Bool
    ) -> RenderResolutionProfile {
        if batterySaverEnabled {
            return RenderResolutionProfile(
                enabled: true,
                minScale: batterySaverMinResScale,
                maxScale: batterySaverMaxResScale,
                highQualityUpscaling: false
            )
        }
        return RenderResolutionProfile(
            enabled: dynamicResolutionEnabled,
            minScale: dynamicResolutionMinScale(drawDistanceMeters: drawDistanceMeters, maxDrawnObjects: maxDrawnObjects),
            maxScale: 1.0,
            highQualityUpscaling: true
        )
    }

    /// Pure frame-pacing gate. When Battery Saver is on, skips
    /// intermediate display vsyncs so 3D scene updates stay capped
    /// at 30 FPS across 60/90/120 Hz displays. Uses a 2 ms
    /// tolerance so normal vsync jitter does not drop steady 60 Hz
    /// pacing to 20 FPS. Cubemap capture bypasses the cap, a zero
    /// last-rendered frame always renders, and a negative elapsed
    /// time (clock jump) renders rather than stalling.
    static func shouldRenderFrame(
        frameTimeNanos: Int64,
        lastRenderedFrameNanos: Int64,
        batterySaverEnabled: Bool,
        capturingCubemap: Bool = false
    ) -> Bool {
        if !batterySaverEnabled || capturingCubemap || lastRenderedFrameNanos == 0 { return true }
        let elapsedNs = frameTimeNanos - lastRenderedFrameNanos
        if elapsedNs < 0 { return true }
        return elapsedNs >= (batterySaverFrameIntervalNs - batterySaverFrameToleranceNs)
    }

    /// Why the effective SSAO quality differs from the requested
    /// one (or `.none`). Ordered by the resolver's priority.
    enum SsaoGateReason: Equatable {
        case none
        case userOff
        case sceneInactive
        case batterySaver
        case lowPowerMode
        case thermalThrottled
        case thermalPreThrottleCap
        case drawableCap
    }

    /// Resolved Filament SSAO options for one frame configuration.
    /// Numeric fields are Android PR #386's exact
    /// `resolveQualityPostOptions` SSAO arm; the gates around them
    /// are the iOS translation (see `resolveSsao`).
    struct SsaoProfile: Equatable {
        var requestedQuality: SsaoQuality
        var effectiveQuality: SsaoQuality
        var enabled: Bool
        var resolution: Float
        var radius: Float
        var intensity: Float
        var bilateralThreshold: Float
        var reason: SsaoGateReason
        /// SSAO shades the whole Metal drawable, including under
        /// the notch/Dynamic Island and home indicator — safe-area
        /// insets never shrink it (they inset SwiftUI chrome only).
        var coversFullDrawable: Bool
    }

    /// Long-edge drawable cap above which High SSAO drops to
    /// half resolution on iOS. Android runs High at 1.0x; an
    /// iPhone/iPad drawable at native scale is far larger than
    /// the Android viewports PR #386 tuned for, so the iOS
    /// parameter caps the SSAO buffer instead of the quality
    /// label (radius/intensity stay High). Labelled iOS choice.
    static let ssaoFullResolutionMaxLongEdgePixels = 2048

    /// Resolve SSAO for the iOS shell. Android gates (exact):
    /// Battery Saver or thermal throttling force SSAO off.
    /// iOS translations, never copies: OS Low Power Mode
    /// (`ProcessInfo.isLowPowerModeEnabled`) is a second,
    /// system-owned battery gate beside the in-app toggle;
    /// `ThermalHeadroomTier.preThrottle` (thermalState `.fair`,
    /// cycle 509) caps High to Medium before throttling forces
    /// off; an inactive/background scene renders nothing, so
    /// SSAO resolves off rather than holding GPU buffers through
    /// suspension; the drawable cap above bounds buffer size on
    /// large native-scale drawables. Single-window touch shell:
    /// no per-window or pointer parameter exists to honour.
    static func resolveSsao(
        quality: SsaoQuality,
        batterySaverEnabled: Bool = false,
        lowPowerModeEnabled: Bool = false,
        thermalTier: ThermalHeadroomTier = .normal,
        isSceneActive: Bool = true,
        drawableLongEdgePixels: Int = 0
    ) -> SsaoProfile {
        var effective = quality
        var reason: SsaoGateReason = quality == .off ? .userOff : .none
        if quality != .off {
            if !isSceneActive {
                effective = .off; reason = .sceneInactive
            } else if batterySaverEnabled {
                effective = .off; reason = .batterySaver
            } else if lowPowerModeEnabled {
                effective = .off; reason = .lowPowerMode
            } else if thermalTier == .throttled {
                effective = .off; reason = .thermalThrottled
            } else if thermalTier == .preThrottle && effective == .high {
                effective = .medium; reason = .thermalPreThrottleCap
            }
        }
        var resolution: Float = effective == .high ? 1.0 : 0.5
        if effective == .high && drawableLongEdgePixels > ssaoFullResolutionMaxLongEdgePixels {
            resolution = 0.5
            if reason == .none { reason = .drawableCap }
        }
        let radius: Float
        let intensity: Float
        let bilateral: Float
        switch effective {
        case .off: radius = 0.30; intensity = 0; bilateral = 0.05
        case .low: radius = 0.30; intensity = 0.85; bilateral = 0.08
        case .medium: radius = 0.35; intensity = 1.0; bilateral = 0.05
        case .high: radius = 0.40; intensity = 1.15; bilateral = 0.04
        }
        return SsaoProfile(
            requestedQuality: quality,
            effectiveQuality: effective,
            enabled: effective != .off,
            resolution: resolution,
            radius: radius,
            intensity: intensity,
            bilateralThreshold: bilateral,
            reason: reason,
            coversFullDrawable: true
        )
    }

    /// Why the effective AA mode differs from the requested
    /// one (or `.none`). Ordered by the resolver's priority.
    enum AntiAliasingGateReason: Equatable {
        case none
        case userOff
        case sceneInactive
        case batterySaver
        case lowPowerMode
        case thermalThrottled
        case thermalPreThrottleCap
    }

    /// Resolved Filament AA options for one frame configuration:
    /// FXAA/TAA post-processing flags plus the MSAA sample
    /// count for the render target. Exactly one of the three
    /// mechanisms is ever active; `.none` means all three off.
    struct AntiAliasingProfile: Equatable {
        var requestedMode: AntiAliasingMode
        var effectiveMode: AntiAliasingMode
        var fxaaEnabled: Bool
        var taaEnabled: Bool
        var msaaSamples: Int
        var reason: AntiAliasingGateReason
        /// AA covers the whole Metal drawable, including under
        /// the notch/Dynamic Island and home indicator — safe-area
        /// insets never shrink it (they inset SwiftUI chrome only).
        var coversFullDrawable: Bool
    }

    /// Resolve anti-aliasing for the iOS shell. Android PR #386
    /// gates (exact): thermal throttling forces TAA off, drops
    /// MSAA to 1 sample, and FXAA stays. Two Android defects
    /// are NOT copied, by design: (1) its TAA-to-MSAA fallback
    /// is dead code (the fallback branch can never run), so a
    /// throttled TAA user silently loses AA — here the fallback
    /// is live and lands on FXAA, the cheap post pass that
    /// survives every gate, and a throttled MSAA pick likewise
    /// falls back to FXAA at 1 sample instead of no AA at all;
    /// (2) its Phototools path treats Battery Saver
    /// inconsistently with the throttle path — here battery,
    /// Low Power Mode, and thermal throttling are one coherent
    /// gate with identical effect, differing only in the
    /// reported reason. iOS translations, never copies: OS Low
    /// Power Mode is a second, system-owned battery gate;
    /// `ThermalHeadroomTier.preThrottle` (thermalState `.fair`,
    /// cycle 509) caps TAA to FXAA before throttling (MSAA 4x
    /// is left alone pre-throttle — it has no temporal history
    /// buffers to shed); an inactive/background scene resolves
    /// AA off rather than holding GPU buffers through
    /// suspension. Single-window touch shell: no per-window or
    /// pointer parameter exists to honour.
    static func resolveAntiAliasing(
        mode: AntiAliasingMode,
        batterySaverEnabled: Bool = false,
        lowPowerModeEnabled: Bool = false,
        thermalTier: ThermalHeadroomTier = .normal,
        isSceneActive: Bool = true
    ) -> AntiAliasingProfile {
        var effective = mode
        var reason: AntiAliasingGateReason = mode == .none ? .userOff : .none
        if mode != .none {
            if !isSceneActive {
                effective = .none; reason = .sceneInactive
            } else if batterySaverEnabled || lowPowerModeEnabled || thermalTier == .throttled {
                // One coherent power/thermal gate: TAA off, MSAA
                // samples drop to 1, FXAA stays (and is the live
                // fallback for both expensive modes).
                if effective == .taa || effective == .msaa4x { effective = .fxaa }
                reason = batterySaverEnabled ? .batterySaver
                    : (lowPowerModeEnabled ? .lowPowerMode : .thermalThrottled)
            } else if thermalTier == .preThrottle && effective == .taa {
                effective = .fxaa; reason = .thermalPreThrottleCap
            }
        }
        return AntiAliasingProfile(
            requestedMode: mode,
            effectiveMode: effective,
            fxaaEnabled: effective == .fxaa,
            taaEnabled: effective == .taa,
            msaaSamples: effective.requestedMsaaSamples,
            reason: reason,
            coversFullDrawable: true
        )
    }

    /// Why effective SSR differs from the requested toggle
    /// (or `.none`). Ordered by the resolver's priority.
    enum SsrGateReason: Equatable {
        case none
        case userOff
        case sceneInactive
        case batterySaver
        case lowPowerMode
        case thermalThrottled
        case backendUnsupported
        case dynamicSkyIblOff
    }

    /// Resolved Filament screen-space-reflections options for
    /// one frame configuration. The ray-march parameters are
    /// Android PR #386's exact conservative mobile values,
    /// returned whether or not SSR ends up enabled (Android's
    /// profile does the same; its renderer only applies them
    /// when enabled, and so must the Metal leg).
    struct SsrProfile: Equatable {
        var requestedEnabled: Bool
        var enabled: Bool
        var thickness: Float
        var bias: Float
        var maxDistance: Float
        var stride: Float
        /// SSR needs the post-processing pass: Android sets
        /// `requiresPostProcessing` whenever effective SSR (or
        /// TAA) is on so `syncGlow()` keeps post-processing
        /// active with a neutral tone mapper. Here it is the
        /// SSR arm exactly — true iff SSR is effective.
        var requiresPostProcessing: Bool
        var reason: SsrGateReason
        /// SSR shades the whole Metal drawable, including under
        /// the notch/Dynamic Island and home indicator —
        /// safe-area insets never shrink it (they inset
        /// SwiftUI chrome only).
        var coversFullDrawable: Bool
    }

    /// Android PR #386 SSR ray-march parameters, verbatim.
    static let ssrThickness: Float = 0.10
    static let ssrBias: Float = 0.01
    static let ssrMaxDistance: Float = 3.0
    static let ssrStride: Float = 2.0

    /// Resolve SSR for the iOS shell, following Android
    /// PR #386 semantics exactly where Android has a rule:
    /// Battery Saver or thermal throttling force SSR off, and
    /// SSR runs only with Dynamic Sky IBL active (reflection
    /// rays need the IBL fallback). Thermal *pre-throttle*
    /// deliberately does NOT cap SSR — Android's
    /// `resolveQualityPostOptions` leaves it on there, unlike
    /// the cycle-514/515 SSAO/AA pre-throttle caps; recorded
    /// as a non-divergence, not an oversight. Two Android
    /// defects are NOT copied: (1) its GLES renderer accepts
    /// `ssrEnabled` and silently does nothing with it — here
    /// an unsupported backend resolves off with the explicit
    /// `.backendUnsupported` reason, never a silent no-op;
    /// (2) its Phototools toggle ignores Battery Saver in
    /// its checked state while the resolver forces SSR off —
    /// here battery, Low Power Mode, and thermal throttling
    /// are one coherent gate (cycle-515 rule), differing only
    /// in the reported reason, so any future toggle reads
    /// this same profile. iOS translations, never copies: OS
    /// Low Power Mode is a second, system-owned battery
    /// gate; an inactive/background scene resolves SSR off
    /// rather than holding GPU buffers through suspension.
    /// Single-window touch shell: no per-window or pointer
    /// parameter exists to honour. Policy only — live
    /// Filament Metal wiring (`screenSpaceReflectionsOptions`)
    /// and the settings toggle are catch-up, not faked here.
    static func resolveSsr(
        enabled: Bool,
        dynamicSkyIbl: Bool = true,
        filamentBackendSupported: Bool = true,
        batterySaverEnabled: Bool = false,
        lowPowerModeEnabled: Bool = false,
        thermalTier: ThermalHeadroomTier = .normal,
        isSceneActive: Bool = true
    ) -> SsrProfile {
        var effective = enabled
        var reason: SsrGateReason = enabled ? .none : .userOff
        if enabled {
            if !isSceneActive {
                effective = false; reason = .sceneInactive
            } else if batterySaverEnabled {
                effective = false; reason = .batterySaver
            } else if lowPowerModeEnabled {
                effective = false; reason = .lowPowerMode
            } else if thermalTier == .throttled {
                effective = false; reason = .thermalThrottled
            } else if !filamentBackendSupported {
                effective = false; reason = .backendUnsupported
            } else if !dynamicSkyIbl {
                effective = false; reason = .dynamicSkyIblOff
            }
        }
        return SsrProfile(
            requestedEnabled: enabled,
            enabled: effective,
            thickness: ssrThickness,
            bias: ssrBias,
            maxDistance: ssrMaxDistance,
            stride: ssrStride,
            requiresPostProcessing: effective,
            reason: reason,
            coversFullDrawable: true
        )
    }

    /// Detect which SL `GraphicsPreset` matches the current
    /// settings, or `nil` if customized.
    static func matchingPreset(_ snapshot: GraphicsQualitySnapshot) -> GraphicsPreset? {
        GraphicsPreset.allCases.first { preset in
            abs(preset.drawDistanceMeters - snapshot.drawDistanceMeters) < 1
                && preset.maxDrawnObjects == snapshot.maxDrawnObjects
                && abs(preset.lodFactor - snapshot.lodFactor) < 0.05
                && preset.dynamicResolutionEnabled == snapshot.dynamicResolutionEnabled
                && preset.shadowDetail == snapshot.shadowDetail
                && preset.glowOn == snapshot.glowOn
                && preset.dynamicSkyIbl == snapshot.dynamicSkyIbl
                && preset.ssaoQuality == snapshot.ssaoQuality
                && preset.antiAliasingMode == snapshot.antiAliasingMode
                && preset.ssrEnabled == snapshot.ssrEnabled
        }
    }

    /// Estimate the nearest SL quality slider step (0–6) for
    /// display when settings are customized. Scoring weights are
    /// verbatim from the trunk: draw / 64, objects / 400,
    /// LOD × 1.2, shadow detail × 1.6, sky mismatch 1.2,
    /// glow mismatch 0.8, dynamic-resolution mismatch 0.6.
    static func nearestPresetLevel(_ snapshot: GraphicsQualitySnapshot) -> Int {
        if let exact = matchingPreset(snapshot) { return exact.rawValue }
        var best = GraphicsPreset.mid
        var bestScore = Float.greatestFiniteMagnitude
        for preset in GraphicsPreset.allCases {
            let score =
                abs(preset.drawDistanceMeters - snapshot.drawDistanceMeters) / 64
                    + Float(abs(preset.maxDrawnObjects - snapshot.maxDrawnObjects)) / 400
                    + abs(preset.lodFactor - snapshot.lodFactor) * 1.2
                    + Float(abs(preset.shadowDetail - snapshot.shadowDetail)) * 1.6
                    + (preset.dynamicSkyIbl == snapshot.dynamicSkyIbl ? 0 : 1.2)
                    + (preset.glowOn == snapshot.glowOn ? 0 : 0.8)
                    + (preset.dynamicResolutionEnabled == snapshot.dynamicResolutionEnabled ? 0 : 0.6)
                    + Float(abs(preset.ssaoQuality.ordinal - snapshot.ssaoQuality.ordinal)) * 0.4
                    + Float(abs(preset.antiAliasingMode.ordinal - snapshot.antiAliasingMode.ordinal)) * 0.4
                    + (preset.ssrEnabled == snapshot.ssrEnabled ? 0 : 0.6)
            if score < bestScore {
                bestScore = score
                best = preset
            }
        }
        return best.rawValue
    }

    /// Streaming priority tier for 3D scene candidate ordering:
    /// 0 = own avatar / own body attachments (always first),
    /// 1 = nearby other avatars and their body attachments
    /// (within 32 m), 2 = world prims/meshes and distant avatars.
    static func avatarStreamingPriorityTier(
        isAvatar: Bool,
        isSelfAvatar: Bool,
        isBodyAttachment: Bool,
        isSelfAttachment: Bool,
        distSq: Float
    ) -> Int {
        if isSelfAvatar || isSelfAttachment { return 0 }
        if (isAvatar || isBodyAttachment) && distSq <= priorityAvatarRangeMeters * priorityAvatarRangeMeters {
            return 1
        }
        return 2
    }

    /// Scene-sync polling interval: faster while meshes or
    /// textures are still streaming in.
    static func syncIntervalNanos(hasPendingStreams: Bool) -> Int64 {
        hasPendingStreams ? streamingSyncIntervalNs : idleSyncIntervalNs
    }
}

// MARK: - V-Sync (trunk `VSyncMode` / `AdaptiveVSyncController`)

/// User-selectable V-Sync and frame-pacing policy for the 3D
/// viewport. Keys, labels, and summaries are verbatim from the
/// trunk; `byKey` falls back to Adaptive on unknown keys (the
/// vsync-fallback trap, F116.5 — a stored key the build does not
/// know can never strand the renderer on a missing mode).
enum VSyncMode: String, CaseIterable, Codable, Equatable {
    case adaptive
    case strict
    case lowLatency = "low_latency"

    var key: String { rawValue }

    var label: String {
        switch self {
        case .adaptive: return "Adaptive V-Sync"
        case .strict: return "Strict V-Sync"
        case .lowLatency: return "Low Latency"
        }
    }

    var shortLabel: String {
        switch self {
        case .adaptive: return "Adaptive"
        case .strict: return "Strict"
        case .lowLatency: return "Low Latency"
        }
    }

    var summary: String {
        switch self {
        case .adaptive: return "Dynamically balances frame latency and tearing prevention from live display refresh rate, battery/thermal state, and GPU load"
        case .strict: return "Locks every frame to display V-Sync with extra GPU headroom to prevent tearing and micro-stutter"
        case .lowLatency: return "Minimizes frame queuing and presentation headroom for fastest camera and touch response"
        }
    }

    static let `default`: VSyncMode = .adaptive

    static func byKey(_ key: String?) -> VSyncMode {
        guard let key else { return .default }
        return VSyncMode.allCases.first { $0.key.lowercased() == key.lowercased() } ?? .default
    }
}

/// Snapshot of current device power and thermal conditions used by
/// `AdaptiveVSyncController`. Field-for-field the trunk
/// `DevicePowerState` (defaults: not charging, 100% battery).
struct DevicePowerState: Equatable {
    var isCharging: Bool = false
    var batteryPercent: Int = 100
    var osPowerSaveMode: Bool = false
    var thermalThrottling: Bool = false
    var appBatterySaver: Bool = false

    /// True when OS/app power saving, thermal pressure, or low
    /// unplugged battery warrants 30 FPS eco pacing.
    var isPowerConstrained: Bool {
        appBatterySaver
            || osPowerSaveMode
            || thermalThrottling
            || (!isCharging && (1 ... DevicePowerState.lowBatteryThresholdPercent).contains(batteryPercent))
    }

    /// True when running unplugged on normal battery without
    /// thermal or power-save pressure.
    var isUnpluggedNormal: Bool {
        !isCharging && !isPowerConstrained
    }

    static let lowBatteryThresholdPercent = 20
    static let moderateBatteryThresholdPercent = 40

    /// The iOS translation of the trunk's `DevicePowerDisplayMonitor`
    /// snapshot. Every read is a real iOS API — no invented battery
    /// API: `UIDevice` battery state/level, `ProcessInfo`
    /// Low Power Mode, `ProcessInfo.thermalState`, and
    /// `UIScreen.maximumFramesPerSecond` for the display rate.
    /// The thermal mapping is a labelled Linkpoint choice: the
    /// trunk throttles at Android `THERMAL_STATUS_MODERATE` and
    /// iOS has no exact twin, so `serious`/`critical` count as
    /// throttling and `fair` does not (O116.4). Battery monitoring
    /// is enabled to read the level (the documented `UIDevice`
    /// requirement) and left enabled.
    static func current(appBatterySaver: Bool) -> DevicePowerState {
        #if canImport(UIKit)
            let device = UIDevice.current
            device.isBatteryMonitoringEnabled = true
            let isCharging: Bool
            switch device.batteryState {
            case .charging, .full: isCharging = true
            case .unplugged, .unknown: isCharging = false
            @unknown default: isCharging = false
            }
            let level = device.batteryLevel
            let batteryPercent: Int
            if level >= 0 {
                batteryPercent = Int((level * 100).rounded())
            } else {
                batteryPercent = 100
            }
        #else
            // No UIKit (SwiftPM on macOS): battery state is unreadable;
            // report the same fallback the unknown-level branch uses.
            let isCharging = false
            let batteryPercent = 100
        #endif
        let process = ProcessInfo.processInfo
        let thermalThrottling: Bool
        switch process.thermalState {
        case .serious, .critical: thermalThrottling = true
        case .nominal, .fair: thermalThrottling = false
        @unknown default: thermalThrottling = false
        }
        return DevicePowerState(
            isCharging: isCharging,
            batteryPercent: min(max(batteryPercent, 0), 100),
            osPowerSaveMode: process.isLowPowerModeEnabled,
            thermalThrottling: thermalThrottling,
            appBatterySaver: appBatterySaver
        )
    }

    /// Live display refresh rate from the active `UIWindowScene` screen
    /// (60 Hz, or 120 Hz on ProMotion), falling back to 60 Hz if no window
    /// scene is connected. Sanitized to the trunk's 24–240 Hz window.
    @MainActor
    static func currentDisplayRefreshHz() -> Float {
        #if canImport(UIKit)
            let windowScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let activeScene = windowScenes.first { $0.activationState == .foregroundActive }
                ?? windowScenes.first { $0.activationState == .foregroundInactive }
                ?? windowScenes.first
            let rawHz = activeScene.map { Float($0.screen.maximumFramesPerSecond) }
                ?? AdaptiveVSyncController.defaultRefreshHz
            return AdaptiveVSyncController.sanitizeRefreshHz(rawHz)
        #else
            // No UIKit (SwiftPM on macOS): no display to query; 60 Hz is the
            // standard fallback and already inside the 24–240 Hz window.
            return AdaptiveVSyncController.sanitizeRefreshHz(60.0)
        #endif
    }
}

/// Resolved frame-pacing parameters. The trunk's `VSyncDecision`
/// carries Filament `Renderer.FrameRateOptions` fields
/// (`headRoomRatio`, `scaleRate`, `historySize`) and an Android
/// `Surface.setFrameRate` hint plus a
/// `FRAME_RATE_COMPATIBILITY_FIXED_SOURCE` flag — none of those
/// have Metal equivalents, so they are carried as the resolved
/// numbers (the renderer leg maps them) and the iOS pacing
/// translation is `iosFramePacing` below, not a claimed Metal
/// vsync semantic.
struct VSyncDecision: Equatable {
    var mode: VSyncMode
    var displayRefreshHz: Float
    /// Integer V-Sync divisor (1 = full refresh, 2 = half refresh,
    /// 4 = 30 FPS on 120 Hz).
    var vsyncInterval: Int
    /// Effective presentation target in frames per second.
    var targetFps: Float
    /// Android `Surface.setFrameRate` hint (0 = leave unchanged).
    /// Carried, not applied — no iOS equivalent.
    var surfaceFrameRateHint: Float
    /// Filament `Renderer.FrameRateOptions.headRoomRatio`. Carried.
    var headRoomRatio: Float
    /// Filament `Renderer.FrameRateOptions.scaleRate`. Carried.
    var scaleRate: Float
    /// Filament `Renderer.FrameRateOptions.history`. Carried.
    var historySize: Int
    /// Android fixed-source compatibility request. Carried.
    var fixedSourceCompatibility: Bool
    /// True when adaptive load backpressure stepped the interval
    /// down to prevent tearing/judder.
    var steppedDownForLoad: Bool
    /// Compact telemetry tag for Settings and the 3D HUD strip.
    var statusBadge: String

    /// iOS frame-pacing translation (documented mapping, NOT a
    /// Metal vsync claim): the CADisplayLink cadence the renderer
    /// leg should request. `preferredFramesPerSecond` is an
    /// integer FPS the display link honours on ProMotion panels;
    /// a target below the display rate becomes a whole-number
    /// divisor of it, matching the trunk's integer-divisor rule.
    /// `frameInterval` is the CADisplayLink frame-skip count
    /// (1 = every vsync). Confirm at the first Metal renderer run
    /// (O116.5) — no Metal vsync semantic is claimed here.
    var iosFramePacing: (preferredFramesPerSecond: Int, frameInterval: Int) {
        let fps = max(1, Int(targetFps.rounded()))
        return (preferredFramesPerSecond: fps, frameInterval: max(1, vsyncInterval))
    }
}

/// Pure Adaptive V-Sync controller balancing input latency and
/// tearing prevention from live display refresh rate, device power
/// & thermal state, and hysteresis-filtered GPU backpressure.
/// Branch-for-branch the trunk `AdaptiveVSyncController`.
final class AdaptiveVSyncController {
    private let stepDownBehindFrames: Int
    private let stepUpHealthyFrames: Int
    private var consecutiveBehindFrames = 0
    private var consecutiveHealthyFrames = 0
    private(set) var isSteppedDownForLoad = false

    init(stepDownBehindFrames: Int = AdaptiveVSyncController.defaultStepDownBehindFrames,
         stepUpHealthyFrames: Int = AdaptiveVSyncController.defaultStepUpHealthyFrames) {
        self.stepDownBehindFrames = stepDownBehindFrames
        self.stepUpHealthyFrames = stepUpHealthyFrames
    }

    /// Records whether the GPU fell behind the target V-Sync
    /// deadline on the latest frame. Returns `true` if the load
    /// step-down state transitioned (requiring a renderer update).
    /// A single-frame glitch never flips state.
    @discardableResult
    func recordFrameHealth(gpuFallenBehind: Bool) -> Bool {
        if gpuFallenBehind {
            consecutiveBehindFrames += 1
            consecutiveHealthyFrames = 0
            if !isSteppedDownForLoad && consecutiveBehindFrames >= stepDownBehindFrames {
                isSteppedDownForLoad = true
                return true
            }
        } else {
            consecutiveBehindFrames = 0
            if isSteppedDownForLoad {
                consecutiveHealthyFrames += 1
                if consecutiveHealthyFrames >= stepUpHealthyFrames {
                    isSteppedDownForLoad = false
                    consecutiveHealthyFrames = 0
                    return true
                }
            }
        }
        return false
    }

    /// Clears adaptive GPU-load hysteresis (e.g. when switching
    /// modes or resuming).
    func resetLoadState() {
        consecutiveBehindFrames = 0
        consecutiveHealthyFrames = 0
        isSteppedDownForLoad = false
    }

    /// Resolves concrete frame-pacing parameters for the active
    /// mode, display refresh rate, and power snapshot.
    func resolve(mode: VSyncMode, displayRefreshHz: Float, power: DevicePowerState) -> VSyncDecision {
        let refreshHz = AdaptiveVSyncController.sanitizeRefreshHz(displayRefreshHz)

        // Explicit in-app Battery Saver always caps cleanly to
        // 30 FPS regardless of V-Sync mode.
        if power.appBatterySaver {
            let ecoDivisor = AdaptiveVSyncController.divisorForTarget(refreshHz, Float(WorldRenderOptimization.batterySaverTargetFps))
            let ecoFps = min(refreshHz / Float(ecoDivisor), Float(WorldRenderOptimization.batterySaverTargetFps))
            return VSyncDecision(
                mode: mode,
                displayRefreshHz: refreshHz,
                vsyncInterval: ecoDivisor,
                targetFps: ecoFps,
                surfaceFrameRateHint: Float(WorldRenderOptimization.batterySaverTargetFps),
                headRoomRatio: 0.12,
                scaleRate: 0.15,
                historySize: 12,
                fixedSourceCompatibility: true,
                steppedDownForLoad: false,
                statusBadge: "Eco \(Int(ecoFps.rounded()))Hz"
            )
        }

        switch mode {
        case .strict:
            return VSyncDecision(
                mode: mode,
                displayRefreshHz: refreshHz,
                vsyncInterval: 1,
                targetFps: refreshHz,
                surfaceFrameRateHint: refreshHz,
                headRoomRatio: 0.15,
                scaleRate: 0.125,
                historySize: 15,
                fixedSourceCompatibility: true,
                steppedDownForLoad: false,
                statusBadge: "Strict \(Int(refreshHz.rounded()))Hz"
            )
        case .lowLatency:
            return VSyncDecision(
                mode: mode,
                displayRefreshHz: refreshHz,
                vsyncInterval: 1,
                targetFps: refreshHz,
                surfaceFrameRateHint: 0,
                headRoomRatio: 0.0,
                scaleRate: 0.20,
                historySize: 5,
                fixedSourceCompatibility: false,
                steppedDownForLoad: false,
                statusBadge: "Low-Lat \(Int(refreshHz.rounded()))Hz"
            )
        case .adaptive:
            return resolveAdaptive(refreshHz: refreshHz, power: power)
        }
    }

    private func resolveAdaptive(refreshHz: Float, power: DevicePowerState) -> VSyncDecision {
        // 1. OS Battery Saver, thermal throttling, or low unplugged
        // battery -> clean 30 FPS divisor.
        if power.isPowerConstrained {
            let divisor = AdaptiveVSyncController.divisorForTarget(refreshHz, Float(WorldRenderOptimization.batterySaverTargetFps))
            let fps = min(refreshHz / Float(divisor), Float(WorldRenderOptimization.batterySaverTargetFps))
            let reason: String
            if power.thermalThrottling {
                reason = "thermal"
            } else if power.osPowerSaveMode {
                reason = "saver"
            } else {
                reason = "low-bat"
            }
            return VSyncDecision(
                mode: .adaptive,
                displayRefreshHz: refreshHz,
                vsyncInterval: divisor,
                targetFps: fps,
                surfaceFrameRateHint: Float(WorldRenderOptimization.batterySaverTargetFps),
                headRoomRatio: 0.12,
                scaleRate: 0.15,
                historySize: 12,
                fixedSourceCompatibility: true,
                steppedDownForLoad: false,
                statusBadge: "Adapt \(Int(fps.rounded()))Hz (\(reason))"
            )
        }

        // 2. Unplugged normal battery: balance smoothness & power
        // on high-refresh displays.
        if power.isUnpluggedNormal {
            if refreshHz >= AdaptiveVSyncController.highRefresh120ThresholdHz {
                // 120/144 Hz on battery -> clean half-rate (60/72
                // FPS), or quarter-rate if GPU overloaded.
                let baseDivisor = 2
                let effectiveDivisor: Int
                if isSteppedDownForLoad {
                    effectiveDivisor = max(AdaptiveVSyncController.divisorForTarget(refreshHz, Float(WorldRenderOptimization.batterySaverTargetFps)), 3)
                } else {
                    effectiveDivisor = baseDivisor
                }
                let fps = refreshHz / Float(effectiveDivisor)
                return VSyncDecision(
                    mode: .adaptive,
                    displayRefreshHz: refreshHz,
                    vsyncInterval: effectiveDivisor,
                    targetFps: fps,
                    surfaceFrameRateHint: fps,
                    headRoomRatio: isSteppedDownForLoad ? 0.12 : 0.10,
                    scaleRate: 0.16,
                    historySize: 10,
                    fixedSourceCompatibility: true,
                    steppedDownForLoad: isSteppedDownForLoad,
                    statusBadge: "Adapt \(Int(fps.rounded()))Hz"
                )
            }

            if refreshHz >= AdaptiveVSyncController.highRefresh90ThresholdHz {
                // 90 Hz on battery: step to tear-free 45 Hz when
                // battery <= 40% or GPU behind; otherwise hint
                // 60 Hz for seamless LTPO/VRR panels while keeping
                // clean native pacing.
                let stepHalf = isSteppedDownForLoad
                    || (1 ... DevicePowerState.moderateBatteryThresholdPercent).contains(power.batteryPercent)
                let divisor = stepHalf ? 2 : 1
                let fps = refreshHz / Float(divisor)
                let surfaceHint: Float = stepHalf ? fps : 60
                return VSyncDecision(
                    mode: .adaptive,
                    displayRefreshHz: refreshHz,
                    vsyncInterval: divisor,
                    targetFps: fps,
                    surfaceFrameRateHint: surfaceHint,
                    headRoomRatio: stepHalf ? 0.12 : 0.09,
                    scaleRate: 0.16,
                    historySize: 10,
                    fixedSourceCompatibility: stepHalf,
                    steppedDownForLoad: isSteppedDownForLoad,
                    statusBadge: "Adapt \(Int(fps.rounded()))Hz"
                )
            }

            // 60 Hz on battery: lock 60 FPS with balanced headroom,
            // step to tear-free 30 FPS under GPU load.
            let divisor = isSteppedDownForLoad ? 2 : 1
            let fps = refreshHz / Float(divisor)
            return VSyncDecision(
                mode: .adaptive,
                displayRefreshHz: refreshHz,
                vsyncInterval: divisor,
                targetFps: fps,
                surfaceFrameRateHint: fps,
                headRoomRatio: isSteppedDownForLoad ? 0.12 : 0.08,
                scaleRate: 0.16,
                historySize: 9,
                fixedSourceCompatibility: isSteppedDownForLoad,
                steppedDownForLoad: isSteppedDownForLoad,
                statusBadge: "Adapt \(Int(fps.rounded()))Hz"
            )
        }

        // 3. Plugged in & cool: favour low latency at native refresh
        // rate, stepping cleanly to half-rate only if GPU falls behind.
        let divisor = isSteppedDownForLoad ? 2 : 1
        let fps = refreshHz / Float(divisor)
        return VSyncDecision(
            mode: .adaptive,
            displayRefreshHz: refreshHz,
            vsyncInterval: divisor,
            targetFps: fps,
            surfaceFrameRateHint: fps,
            headRoomRatio: isSteppedDownForLoad ? 0.12 : 0.06,
            scaleRate: 0.18,
            historySize: isSteppedDownForLoad ? 11 : 7,
            fixedSourceCompatibility: isSteppedDownForLoad,
            steppedDownForLoad: isSteppedDownForLoad,
            statusBadge: isSteppedDownForLoad ? "Adapt \(Int(fps.rounded()))Hz (load)" : "Adapt \(Int(fps.rounded()))Hz"
        )
    }

    // MARK: - Constants + pure helpers (trunk companion object)

    static let defaultRefreshHz: Float = 60
    static let minRefreshHz: Float = 24
    static let maxRefreshHz: Float = 240
    static let highRefresh90ThresholdHz: Float = 85
    static let highRefresh120ThresholdHz: Float = 110
    static let defaultStepDownBehindFrames = 6
    static let defaultStepUpHealthyFrames = 90
    static let framePacingToleranceNs: Int64 = 2_000_000

    static func sanitizeRefreshHz(_ rawHz: Float) -> Float {
        if rawHz.isNaN || rawHz.isInfinite || rawHz <= 0 { return defaultRefreshHz }
        return min(max(rawHz, minRefreshHz), maxRefreshHz)
    }

    static func divisorForTarget(_ refreshHz: Float, _ targetFps: Float) -> Int {
        if targetFps <= 0 { return 1 }
        return min(max(Int((refreshHz / targetFps).rounded()), 1), 8)
    }

    /// Pure frame gate honouring `decision.vsyncInterval` and
    /// `decision.targetFps` across 60/90/120/144 Hz panels without
    /// causing double-skip judder.
    static func shouldRenderFrame(
        frameTimeNanos: Int64,
        lastRenderedFrameNanos: Int64,
        decision: VSyncDecision,
        capturingCubemap: Bool = false
    ) -> Bool {
        if capturingCubemap || lastRenderedFrameNanos == 0 || decision.vsyncInterval <= 1 {
            return true
        }
        let elapsedNs = frameTimeNanos - lastRenderedFrameNanos
        if elapsedNs < 0 { return true }
        let targetIntervalNs = Int64(1_000_000_000.0 / Double(max(decision.targetFps, 1)))
        return elapsedNs >= max(targetIntervalNs - framePacingToleranceNs, 0)
    }
}

// MARK: - Persisted render preferences (trunk `Prefs` render keys)

/// The shell's persisted graphics & render preferences: the trunk
/// `Prefs` render keys (`draw_distance_meters`,
/// `max_drawn_objects`, `mesh_lod_factor`,
/// `dynamic_resolution_enabled`, `battery_saver_enabled`,
/// `vsync_mode`, `render_engine_backend` (mirror cycle 177),
/// `predictive_texture_preloading`,
/// `saved_graphics_presets_v1`, `haptic_feedback_enabled`) in Swift
/// types, with the trunk's defaults. The trunk stores each key flat
/// in SharedPreferences; iOS stores one JSON blob per account (the
/// shell's settings-store pattern) — the trunk key for each field
/// is recorded on the field so a preset blob means the same thing
/// on both platforms.
///
/// Defaults are the TRUNK defaults (F116.2): draw 128 m, objects
/// 1000, LOD 1.25x — NOT the coordinator brief's 160/1200/1.0x and
/// NOT `LodPreferences`' viewer defaults (192 m / 1.0x). See the
/// file header: the renderer leg must reconcile the two iOS
/// stores (O116.1).
struct GraphicsRenderPreferences: Codable, Equatable, AccountJSONPreferences {
    /// 3D viewport draw distance in metres (32–512 m, default 128).
    /// Trunk key `draw_distance_meters`.
    var drawDistanceMeters: Float
    /// Maximum rendered objects in the 3D scene (300–2500,
    /// default 1000). Trunk key `max_drawn_objects`.
    var maxDrawnObjects: Int
    /// Mesh LOD bias factor (`RenderVolumeLODFactor`, 0.5x–4.0x,
    /// default 1.25x). Trunk key `mesh_lod_factor`.
    var lodFactor: Float
    /// Filament GPU-timed dynamic resolution scaling (default on).
    /// Trunk key `dynamic_resolution_enabled`.
    var dynamicResolutionEnabled: Bool
    /// Battery Saver mode: 50%–72% render scale + 30 FPS cap
    /// (default off). Trunk key `battery_saver_enabled`.
    var batterySaverEnabled: Bool
    /// DeltaFPS-style adaptive quality (mirror cycle 142, pc
    /// `be19cf5b` slice 5): auto-lower the applied preset under
    /// sustained low FPS, restore toward the user's ceiling under
    /// sustained headroom. Default OFF — the user's preset is never
    /// changed silently until they opt in (the PC's
    /// `AppConfig.adaptiveQualityEnabled`, trunk key
    /// `adaptive_quality_enabled`). The controller lives in
    /// `AdaptiveQuality.swift`; the bridge arms it from this flag.
    var adaptiveQualityEnabled: Bool
    /// The adaptive-quality ceiling: the preset level the user last
    /// picked by hand (nil = never picked — the bridge then falls
    /// back to the matched preset, or Recommended when custom, the
    /// PC's `armAdaptiveQuality` rule). Stored separately from the
    /// applied preset fields ON PURPOSE: the Windows leg's
    /// cycle-142 spec flags CEILING EROSION on PC — applying an
    /// adaptive step persists the lowered preset, so re-deriving
    /// the ceiling from the applied fields ratchets it down across
    /// sessions. iOS does not copy that defect: the ceiling is
    /// written only when the user picks a preset by hand
    /// (`SessionBridge.noteUserPreset`), never by an adaptive step.
    var adaptiveQualityCeilingLevel: Int?
    /// V-Sync & frame pacing policy key (`adaptive` / `strict` /
    /// `low_latency`, default `adaptive`). Trunk key `vsync_mode`.
    /// Unknown stored keys resolve to Adaptive via `VSyncMode.byKey`.
    var vsyncModeKey: String
    /// Selected 3D rendering backend key (`metal` /
    /// `metal_reduced`, default `metal`). Trunk key
    /// `render_engine_backend` (mirror cycle 177, trunk
    /// `24c0ee3d`). Unknown stored keys resolve to Metal via
    /// `RenderBackend.byKey`. NOT a preset field — presets never
    /// change the backend (same rule as `vsyncModeKey`): a
    /// hand-picked preset leaves it untouched.
    var renderBackendKey: String
    /// Predictive frustum mipmap preloading (default on). Trunk
    /// key `predictive_texture_preloading`. Pref only — the
    /// preloader engine has no iOS equivalent yet (O116.6).
    var predictiveTexturePreloading: Bool
    /// Tactile haptic feedback (default on). Trunk key
    /// `haptic_feedback_enabled`. Gates all SwiftUI `.sensoryFeedback`
    /// triggers via `@Environment(\.hapticsEnabled)`.
    var hapticFeedbackEnabled: Bool
    /// User-saved named graphics presets (max 12). Trunk key
    /// `saved_graphics_presets_v1` (JSON, `SavedGraphicsPresetCodec`).
    var savedPresets: [SavedGraphicsPreset]
    /// Aurora atmosphere (mirror cycle 181, Android c6c98df0):
    /// sun/moon radial god rays toggle. Trunk `Prefs.kt` key
    /// `aurora_god_rays_enabled`, default true. NOT a preset
    /// field — presets never change it (same rule as
    /// `vsyncModeKey`).
    var auroraGodRaysEnabled: Bool
    /// Crepuscular god-ray intensity multiplier in [0, 1],
    /// default 0.65. Trunk key `aurora_god_rays_intensity`.
    var auroraGodRaysIntensity: Float
    /// Night/twilight northern lights sky dome toggle. Trunk
    /// key `aurora_sky_enabled`, default true.
    var auroraSkyEnabled: Bool
    /// Northern lights intensity multiplier in [0, 1], default
    /// 0.55. Trunk key `aurora_sky_intensity`.
    var auroraSkyIntensity: Float
    /// Atmospheric fog density multiplier in [0, 2] (1.0 =
    /// region EEP baseline), default 1.0. Trunk key
    /// `aurora_fog_density_multiplier`.
    var auroraFogDensityMultiplier: Float
    /// Bloom glow strength multiplier in [0, 1.5], default
    /// 0.55. Trunk key `aurora_bloom_strength`. The renderer
    /// applies it only while glow is on (`bridge.glowOn`).
    var auroraBloomStrength: Float
    /// Progressive avatar/attachment streaming priority toggle,
    /// default true. Trunk key
    /// `aurora_progressive_avatar_streaming`.
    var auroraProgressiveAvatarStreaming: Bool
    /// SSAO quality key (`off`/`low`/`medium`/`high`, default
    /// `medium`). Trunk key `ssao_quality` (Android PR #386
    /// `Prefs.ssaoQuality`). Optional on purpose: a stored
    /// per-account blob from before cycle 514 has no such key,
    /// and a non-optional field would fail the whole decode and
    /// reset every graphics preference to defaults — the iOS
    /// store must not copy that failure mode. Nil/unknown reads
    /// as `.medium` via `SsaoQuality.byKey`. This IS a preset
    /// field: applying a preset/snapshot rewrites it.
    var ssaoQualityKey: String?

    var ssaoQuality: SsaoQuality { SsaoQuality.byKey(ssaoQualityKey) }
    /// Anti-aliasing mode key (`none`/`fxaa`/`taa`/`msaa_4x`,
    /// default `fxaa`). Trunk key `anti_aliasing_mode`
    /// (Android PR #386). Optional for the same pre-515-blob
    /// decode reason as `ssaoQualityKey`; nil/unknown reads as
    /// `.fxaa`. This IS a preset field.
    var antiAliasingModeKey: String?

    var antiAliasingMode: AntiAliasingMode { AntiAliasingMode.byKey(antiAliasingModeKey) }
    /// Screen-space reflections toggle (Android PR #386,
    /// trunk key `ssr_enabled`, default false). Optional for
    /// the same pre-516-blob decode reason as
    /// `antiAliasingModeKey`; nil reads as false. This IS a
    /// preset field: applying a preset/snapshot rewrites it.
    var ssrEnabled: Bool?

    var resolvedSsrEnabled: Bool { ssrEnabled ?? false }
    /// NOTE (cycle 181): `skyAuroraForcePreview` is NOT stored
    /// here — on Android `ViewerHost.setAuroraSkyForcePreview`
    /// writes the flow only, never the prefs, and it resets on
    /// relog. It lives in the bridge as a session-only flag
    /// (see `AuroraRenderSettings.skyAuroraForcePreview`).

    var vsyncMode: VSyncMode { VSyncMode.byKey(vsyncModeKey) }

    /// The trunk `Prefs` defaults.
    static let `default` = GraphicsRenderPreferences(
        drawDistanceMeters: WorldRenderOptimization.defaultDrawDistanceMeters,
        maxDrawnObjects: WorldRenderOptimization.defaultDrawnObjects,
        lodFactor: WorldRenderOptimization.defaultLodFactor,
        dynamicResolutionEnabled: true,
        batterySaverEnabled: false,
        adaptiveQualityEnabled: false,
        adaptiveQualityCeilingLevel: nil,
        vsyncModeKey: VSyncMode.default.key,
        renderBackendKey: RenderBackend.default.key,
        predictiveTexturePreloading: true,
        hapticFeedbackEnabled: true,
        savedPresets: [],
        auroraGodRaysEnabled: true,
        auroraGodRaysIntensity: 0.65,
        auroraSkyEnabled: true,
        auroraSkyIntensity: 0.55,
        auroraFogDensityMultiplier: 1.0,
        auroraBloomStrength: 0.55,
        auroraProgressiveAvatarStreaming: true,
        ssaoQualityKey: SsaoQuality.default.key,
        antiAliasingModeKey: AntiAliasingMode.default.key,
        ssrEnabled: false
    )

    /// Clamp every ranged field into its trunk range. A stored
    /// value outside its range is clamped, never trusted as-is.
    /// Note the trunk clamps on READ (getter `coerceIn`) and on
    /// WRITE (setter `clamp*`); this struct clamps on both load
    /// and before save, which is the same net rule.
    func clamped() -> GraphicsRenderPreferences {
        GraphicsRenderPreferences(
            drawDistanceMeters: WorldRenderOptimization.clampDrawDistance(drawDistanceMeters),
            maxDrawnObjects: WorldRenderOptimization.clampMaxObjects(maxDrawnObjects),
            lodFactor: WorldRenderOptimization.clampLodFactor(lodFactor),
            dynamicResolutionEnabled: dynamicResolutionEnabled,
            batterySaverEnabled: batterySaverEnabled,
            adaptiveQualityEnabled: adaptiveQualityEnabled,
            adaptiveQualityCeilingLevel: adaptiveQualityCeilingLevel.map { min(max($0, 0), GraphicsPreset.allCases.count - 1) },
            vsyncModeKey: vsyncMode.key,
            renderBackendKey: RenderBackend.byKey(renderBackendKey).key,
            predictiveTexturePreloading: predictiveTexturePreloading,
            hapticFeedbackEnabled: hapticFeedbackEnabled,
            savedPresets: Array(savedPresets.prefix(SavedGraphicsPresetCodec.maxSavedPresets)),
            auroraGodRaysEnabled: auroraGodRaysEnabled,
            auroraGodRaysIntensity: min(max(auroraGodRaysIntensity, 0), 1),
            auroraSkyEnabled: auroraSkyEnabled,
            auroraSkyIntensity: min(max(auroraSkyIntensity, 0), 1),
            auroraFogDensityMultiplier: min(max(auroraFogDensityMultiplier, 0), 2),
            auroraBloomStrength: min(max(auroraBloomStrength, 0), 1.5),
            auroraProgressiveAvatarStreaming: auroraProgressiveAvatarStreaming,
            ssaoQualityKey: ssaoQuality.key,
            antiAliasingModeKey: antiAliasingMode.key,
            ssrEnabled: resolvedSsrEnabled
        )
    }

    /// Build the full quality snapshot for preset matching and the
    /// status line. The four fields iOS already owns elsewhere come
    /// from the caller: `shadowDetail` from the bridge
    /// (`linkpoint.shadowDetail`, default 2 — the trunk preset
    /// default is 1, see O116.3), `glowOn` from the bridge. The
    /// remaining four have NO iOS store yet (O116.2) and take the
    /// trunk codec decode defaults (shadow scale 1.0, sky IBL on,
    /// GPU skinning on, VRAM 256 MB, ARC 120,000).
    func snapshot(
        shadowDetail: Int = 1,
        shadowResolutionScale: Float = 1.0,
        glowOn: Bool = true,
        dynamicSkyIbl: Bool = true,
        gpuSkinningEnabled: Bool = true,
        vramBudgetMb: Int = 256,
        maxAvatarComplexity: Int = 120_000
    ) -> GraphicsQualitySnapshot {
        GraphicsQualitySnapshot(
            drawDistanceMeters: drawDistanceMeters,
            maxDrawnObjects: maxDrawnObjects,
            lodFactor: lodFactor,
            dynamicResolutionEnabled: dynamicResolutionEnabled,
            shadowDetail: shadowDetail,
            shadowResolutionScale: shadowResolutionScale,
            glowOn: glowOn,
            dynamicSkyIbl: dynamicSkyIbl,
            gpuSkinningEnabled: gpuSkinningEnabled,
            vramBudgetMb: vramBudgetMb,
            maxAvatarComplexity: maxAvatarComplexity,
            ssaoQuality: ssaoQuality,
            antiAliasingMode: antiAliasingMode,
            ssrEnabled: resolvedSsrEnabled
        )
    }

    /// Apply a preset: the preset's snapshot fields that this
    /// struct owns. `vsyncModeKey`, Battery Saver, predictive
    /// preloading, and haptics are NOT part of a preset (the trunk
    /// preset carries no such fields) and are left untouched.
    func applyingPreset(_ preset: GraphicsPreset) -> GraphicsRenderPreferences {
        var next = self
        let snap = preset.toSnapshot()
        next.drawDistanceMeters = snap.drawDistanceMeters
        next.maxDrawnObjects = snap.maxDrawnObjects
        next.lodFactor = snap.lodFactor
        next.dynamicResolutionEnabled = snap.dynamicResolutionEnabled
        next.ssaoQualityKey = snap.ssaoQuality.key
        next.antiAliasingModeKey = snap.antiAliasingMode.key
        next.ssrEnabled = snap.ssrEnabled
        return next
    }

    /// Apply a saved snapshot: same owned-field rule as
    /// `applyingPreset`.
    func applyingSnapshot(_ snapshot: GraphicsQualitySnapshot) -> GraphicsRenderPreferences {
        var next = self
        let snap = snapshot.clamped()
        next.drawDistanceMeters = snap.drawDistanceMeters
        next.maxDrawnObjects = snap.maxDrawnObjects
        next.lodFactor = snap.lodFactor
        next.dynamicResolutionEnabled = snap.dynamicResolutionEnabled
        next.ssaoQualityKey = snap.ssaoQuality.key
        next.antiAliasingModeKey = snap.antiAliasingMode.key
        next.ssrEnabled = snap.ssrEnabled
        return next
    }

    /// Reset to the trunk's recommended preset (Mid), leaving the
    /// non-preset fields (V-Sync, Battery Saver, predictive
    /// preloading, haptics, saved presets, aurora atmosphere)
    /// untouched — exactly like the trunk's
    /// `resetGraphicsToRecommended`.
    func resetToRecommended() -> GraphicsRenderPreferences {
        applyingPreset(GraphicsPreset.recommended)
    }

    // MARK: - Per-account persistence (UserDefaults)

    static let prefsDomain = "graphicsRender"

    func normalizedForPersistence() -> GraphicsRenderPreferences {
        clamped()
    }
}

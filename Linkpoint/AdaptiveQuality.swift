// Linkpoint for iOS — Adaptive quality (DeltaFPS) (mirror cycle 142).
//
// The official viewer's DeltaFPS work and Cool VL's low-VRAM
// engineering share one idea: when the frame rate stays low,
// quality steps DOWN on its own; when headroom returns, it steps
// back UP — but never above the level the user chose. This file is
// that decision, ported verbatim from linkpoint-pc `be19cf5b`
// slice 5 (`PcRenderOptimization.kt`, twin `c257520`):
//
// - `AdaptiveQualityController` mirrors `PcAdaptiveQualityController`
//   field for field: the same thresholds (LOW_FPS 24, HIGH_FPS 55),
//   the same evidence counts (6 low samples to drop, 20 high samples
//   to restore), the same 10-sample cooldown, the same MIN_LEVEL 0,
//   the same decision reasons ("no sample", "cooldown",
//   "sustained low fps (…)", "sustained headroom (…)", "holding").
// - The preset ladder is the iOS `GraphicsPreset` (0 Low … 6 Ultra,
//   `byLevel` clamps — the PC `PcGraphicsPreset.byLevel`), and the
//   ceiling is the user's chosen preset, exactly as on PC.
// - The PC `AppConfig.adaptiveQualityEnabled` opt-in (default off,
//   trunk key `adaptive_quality_enabled`) is the iOS
//   `GraphicsRenderPreferences.adaptiveQualityEnabled` — same
//   default, same key, same "never change the user's preset
//   silently until they opt in" rule.
//
// iOS parameters (translation, never a PC copy):
// - No `JCheckBox` / Swing settings panel: the opt-in is a SwiftUI
//   Toggle in `GraphicsSettingsView` (Quality and Speed section),
//   with a status line that reads the bridge's session state.
// - No bridge-app `View3DPanel`: the FPS feed is the
//   `AdaptiveQualitySession.feed(fps:)` seam below, fed by
//   `SessionBridge.feedAdaptiveFpsSample(_:)` — the call the
//   future Metal world view makes with each computed FPS value
//   (~2/sec, the PC `onFpsSample` cadence).
//
// HONEST LINES (carried from the spec, not softened):
// - The Metal world view does not exist yet (O116.5), so NOTHING
//   feeds FPS samples today: the session arms at the ceiling and
//   the applied level never moves. No frame rate is guessed, no
//   sampler is fabricated — `feed(fps:)` is called by nothing
//   until the renderer leg wires it, and the status line says so
//   ("waiting for frame-rate samples").
// - There is no separate VRAM counter on iOS, exactly as on PC:
//   the preset ladder itself is the texture/VRAM discipline —
//   every step down lowers draw distance, object budget and LOD
//   together, which bounds the texture working set.
// - Applying an adaptive step rewrites the stored preset fields,
//   which on PC would raise the ceiling — the PC re-pins
//   `currentLevel` after applying, and this session does the same
//   by NOT re-arming on an adaptive apply (the bridge's
//   `applyAdaptivePreset` persists without calling `arm`); only a
//   manual settings change re-arms, exactly like the PC's
//   `armAdaptiveQuality` on settings apply. AND the ceiling itself
//   is stored separately (`adaptiveQualityCeilingLevel`, written
//   only on a hand-picked preset) — the Windows leg's cycle-142
//   spec flags CEILING EROSION on PC, where re-deriving the
//   ceiling from the applied fields ratchets it down across
//   sessions; iOS does not copy that defect (D142.8).
// - Threading: this session is NOT synchronised — the PC's
//   controller has the same gap (evaluate on the render thread,
//   onUserPreset on the EDT). The renderer leg must feed samples
//   and manual picks from one thread (main) when it wires the
//   feed (D142.9); until then nothing calls it concurrently.
// - Battery Saver's 30 FPS cap sits inside the 24–55 dead band,
//   so with Battery Saver on, adaptive quality can neither drop
//   nor restore — it is inert (D142.10, also true on PC).
// - No Xcode compile on this VM — Apple proof pending.

import Foundation

/// A decision from `AdaptiveQualityController.evaluate` — verbatim
/// mirror of the PC `PcAdaptiveQualityDecision`.
struct AdaptiveQualityDecision: Equatable {
    /// The preset level to apply, or nil = keep the current level.
    var targetLevel: Int?
    /// Why, for the status line / log ("low fps", "headroom",
    /// "cooldown", "no sample", "holding").
    var reason: String
}

/// The DeltaFPS decision, pure: consumes FPS samples and the user's
/// ceiling preset level, and emits a target level only when the
/// evidence is sustained (hysteresis + cooldown, so a single busy
/// frame or a teleport spike never flaps the settings). Verbatim
/// mirror of the PC `PcAdaptiveQualityController`.
final class AdaptiveQualityController {
    /// The user's chosen preset level: adaptive quality never
    /// exceeds it.
    var ceilingLevel: Int
    /// The level currently applied. Starts at the ceiling.
    var currentLevel: Int

    private var lowSamples = 0
    private var highSamples = 0
    private var samplesSinceChange = AdaptiveQualityController.cooldownSamples

    init(ceilingLevel: Int, currentLevel: Int? = nil) {
        self.ceilingLevel = ceilingLevel
        self.currentLevel = currentLevel ?? ceilingLevel
    }

    /// Feed one FPS sample (~2/sec from the world view). Returns a
    /// decision; `targetLevel` is non-null only on the sample that
    /// should change the applied level.
    func evaluate(fps: Int) -> AdaptiveQualityDecision {
        if fps <= 0 { return AdaptiveQualityDecision(targetLevel: nil, reason: "no sample") }
        samplesSinceChange += 1
        if fps < Self.lowFps {
            lowSamples += 1
            highSamples = 0
        } else if fps > Self.highFps {
            highSamples += 1
            lowSamples = 0
        } else {
            lowSamples = 0
            highSamples = 0
        }
        if samplesSinceChange < Self.cooldownSamples {
            return AdaptiveQualityDecision(targetLevel: nil, reason: "cooldown")
        }
        if lowSamples >= Self.lowSamplesToDrop && currentLevel > Self.minLevel {
            currentLevel -= 1
            lowSamples = 0
            samplesSinceChange = 0
            return AdaptiveQualityDecision(targetLevel: currentLevel, reason: "sustained low fps (\(fps))")
        }
        if highSamples >= Self.highSamplesToRestore && currentLevel < ceilingLevel {
            currentLevel += 1
            highSamples = 0
            samplesSinceChange = 0
            return AdaptiveQualityDecision(targetLevel: currentLevel, reason: "sustained headroom (\(fps))")
        }
        return AdaptiveQualityDecision(targetLevel: nil, reason: "holding")
    }

    /// The user picked a new preset by hand: it becomes the ceiling
    /// and the applied level.
    func onUserPreset(level: Int) {
        ceilingLevel = level
        currentLevel = level
        lowSamples = 0
        highSamples = 0
        samplesSinceChange = Self.cooldownSamples
    }

    // PC companion constants, verbatim.
    static let lowFps = 24
    static let highFps = 55
    static let lowSamplesToDrop = 6
    static let highSamplesToRestore = 20
    static let cooldownSamples = 10
    static let minLevel = 0
}

/// The session-scoped host the bridge owns: arms the controller from
/// the stored preferences and owns the FPS-feed seam. The PC
/// `SessionWindow` keeps the controller in a nullable field and
/// arms it from the stored config (`armAdaptiveQuality`); this
/// session is that field plus its arming, in one place.
final class AdaptiveQualitySession {
    /// Nil while adaptive quality is off — exactly the PC's
    /// `adaptiveQuality: PcAdaptiveQualityController? = null`.
    private(set) var controller: AdaptiveQualityController?

    /// The last decision reason, for the settings status line.
    private(set) var lastReason: String = "off"

    /// (Re)arm the controller from the stored preferences — the PC
    /// `armAdaptiveQuality`: disabled → no controller; ceiling =
    /// the currently matched preset level (or Recommended when
    /// custom). An existing controller whose ceiling is unchanged
    /// is kept, with its counters and applied level intact.
    func arm(enabled: Bool, ceilingLevel: Int) {
        if !enabled {
            controller = nil
            lastReason = "off"
            return
        }
        if let existing = controller, existing.ceilingLevel == ceilingLevel {
            // Kept untouched — counters, applied level and last
            // reason all survive, exactly like the PC reusing its
            // existing controller when the ceiling is unchanged.
            return
        }
        controller = AdaptiveQualityController(ceilingLevel: ceilingLevel)
        lastReason = "armed at \(GraphicsPreset.byLevel(ceilingLevel).label)"
    }

    /// The user picked a preset by hand — the PC
    /// `applyGraphicsPresetFromUi` re-pin. No-op while off.
    func onUserPreset(_ preset: GraphicsPreset) {
        guard let controller else { return }
        controller.onUserPreset(level: preset.rawValue)
        lastReason = "manual preset \(preset.label)"
    }

    /// THE FPS-FEED SEAM. The future Metal world view calls this
    /// with each computed FPS value (~2/sec, the PC `onFpsSample`
    /// cadence); it returns the decision so the caller can apply a
    /// step. Called by NOTHING today — the world view does not
    /// exist — so the applied level stays at the ceiling and
    /// `lastReason` stays "waiting for frame-rate samples". Never
    /// call this with a guessed or fabricated frame rate.
    func feed(fps: Int) -> AdaptiveQualityDecision? {
        guard let controller else { return nil }
        let decision = controller.evaluate(fps: fps)
        lastReason = decision.reason
        return decision
    }

    /// One line for the settings status line.
    var statusText: String {
        guard let controller else { return "Adaptive quality off" }
        if lastReason.hasPrefix("armed at") {
            return "Adaptive quality on — ceiling \(GraphicsPreset.byLevel(controller.ceilingLevel).label), waiting for frame-rate samples"
        }
        return "Adaptive quality — \(lastReason) (ceiling \(GraphicsPreset.byLevel(controller.ceilingLevel).label), applied \(GraphicsPreset.byLevel(controller.currentLevel).label))"
    }
}

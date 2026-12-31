// Linkpoint for iOS — U-74 Accessibility pack (design §14).
//
// The Settings ACCESSIBILITY section: text size, colourblind
// preset, high contrast (disabled), reduce motion, input
// remapping (see AccessibilityRemap.swift), comfort field of
// view, live captions (honest-unavailable), screen reader
// (informational). Mirror cycle 43.
//
// Grounded (read-only — no base half exists yet):
// - Design §14 U-74: "full input remapping (keyboard +
//   controller, hold↔toggle), UI text scaling, colourblind
//   presets (protan/deutan/tritan) that recolour cues rather
//   than filtering the screen, high-contrast outlines, live
//   voice captions, reduced motion. Shell. Medium."
// - Survey: Apple session 347 (session347-u74-survey.md,
//   F347.1–F347.11, T1–T7, O347.1–O347.7).
// - Windows reference spec (u74-accessibility-spec.md, 936
//   lines): the M2 row shape this file mirrors into iOS
//   parameters — §2 rows, §3 cue table, §6.1 five-field file
//   format, §8 proposed C-ABI names (PROPOSED-ONLY).
//
// iOS parameters honoured (survey F347.4 / F347.11):
// - Touch input, single-window phone/tablet form factor:
//   SwiftUI Form + NavigationStack sheet, no UIKit. Safe
//   areas / notch are the sheet's own.
// - No background execution: the file is read at login while
//   the app is foregrounded, written on Apply while
//   foregrounded.
// - Dynamic Type is free with semantic fonts (survey F347.4)
//   — the shell text-size setting is a multiplier ON TOP of
//   it (O347.2: system on iOS; the multiplier is the stored
//   value, applied through the linkpointTextScale environment
//   key — see D-A11Y-1).
// - VoiceOver reads the accessibility tree; every control in
//   the sheet carries a label (T20 audit).
//
// Decisions (D-A11Y-1…D-A11Y-10 — see docs/ACCESSIBILITY-IOS.md):
// - D-A11Y-1: text size = System (Dynamic Type, live today) /
//   Large (1.25×) / Extra Large (1.50×); the multiplier is
//   defined here and the sheet renders scaled; app-wide
//   adoption rides the K19 typography-token pass (O-U74-IOS-1).
// - D-A11Y-2: ONE Okabe-Ito cue mapping for all three presets
//   (Windows D-U74-3, taken verbatim). No M2 cue host exists
//   on iOS yet — no CHAT · 2010 screen, no radar dots, no
//   nameplates — so the preset is stored and the resolver is
//   tested; cues apply per host as they land (O-U74-IOS-2).
// - D-A11Y-3: high contrast toggle DISABLED with the honest
//   line; no file is written while disabled (D-U67-6 precedent).
// - D-A11Y-4: reduce motion initialises from the iOS Reduce
//   Motion system setting at fresh install, never re-read over
//   a stored value; scope is UI transitions only (the E-3
//   light fade is UNCHANGED; the Director smoothing gate is a
//   U-66 follow-up needing the session flag = the base half).
// - D-A11Y-5: captions row honest-unavailable, never a toggle.
// - D-A11Y-6: screen reader informational row (VoiceOver +
//   the U-60 text client); no toggle — nothing to toggle.
// - D-A11Y-7: comfort FOV = Standard only (60°); Narrow is
//   not offered until the camera-preset range pins its value
//   (G-U74-6). The row edits the active preset's fovRadians
//   through the existing camera path.
// - D-A11Y-8: remap editor = table + hold↔toggle column
//   (LIVE, persists) + conflict banner; key rebind capture
//   waits on the GameController / UIKeyCommand input path
//   (O-U74-IOS-3). See AccessibilityRemap.swift.
// - D-A11Y-9: persistence = Application Support/
//   linkpoint/accessibility/<grid>_<name>/
//   accessibility-settings.txt, v1 text, fail-safe parse.
// - D-A11Y-10: NO session push in v1 — no base half, no
//   C-ABI names (`lp_accessibility_get_settings` /
//   `lp_accessibility_set_settings` are PROPOSED-ONLY in the
//   C-ABI pre-stage). The file is the store; the push waits
//   on the U-74 base claim.
//
// UNVERIFIED-ON-APPLE: no Xcode compile here — the
// first-Xcode-build pass confirms the file, the sheet, and
// the bridge wiring. No live leg — Joe-gated.

import Foundation
import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// Text size (Windows spec §2.1, O347.2 iOS reading):
/// `system` follows Dynamic Type (the default — what the
/// shell already does everywhere via semantic fonts);
/// `large` / `extraLarge` apply the shell multiplier on top
/// of Dynamic Type. The multipliers are the Windows spec's
/// values (1.25× / 1.50×, matching the Windows text-size
/// slider steps) — the iOS shell takes the same numbers so
/// a setting saved here reads back identically on every
/// shell (T2/T3: 16 pt → 20.0 / 24.0 pt; 14 pt → 17.5 /
/// 21.0 pt; 12 pt → 15.0 / 18.0 pt).
enum AccessibilityTextScale: String, CaseIterable, Equatable, Hashable {
    case system
    case large
    case extraLarge = "extra_large"

    /// The stored default — follow the system setting.
    static let `default`: AccessibilityTextScale = .system

    /// The multiplier applied on top of Dynamic Type.
    var multiplier: CGFloat {
        switch self {
        case .system: return 1.0
        case .large: return 1.25
        case .extraLarge: return 1.50
        }
    }

    /// The picker label.
    var displayName: String {
        switch self {
        case .system: return "System"
        case .large: return "Large"
        case .extraLarge: return "Extra Large"
        }
    }
}

/// Colourblind preset (Windows spec §2.2): the stored
/// value records the user's type so per-type tuning can
/// land later without a migration. v1 ships ONE Okabe-Ito
/// mapping applied by all three presets (D-U74-3) — the
/// preset selects the mapping; it does not pick between
/// three different mappings that do not exist yet.
enum AccessibilityColourblindPreset: String, CaseIterable, Equatable, Hashable {
    case off
    case protan
    case deutan
    case tritan

    /// The stored default — no preset.
    static let `default`: AccessibilityColourblindPreset = .off

    /// The picker label.
    var displayName: String {
        switch self {
        case .off: return "Off"
        case .protan: return "Protanopia"
        case .deutan: return "Deuteranopia"
        case .tritan: return "Tritanopia"
        }
    }
}

/// Live captions mode for incoming WebRTC voice chat.
/// - `off`: in-app live captions disabled (default).
/// - `onDevice`: on-device `SFSpeechRecognizer` captions over WebRTC playout audio.
/// - `unavailable`: legacy v1 value preserved for fail-safe file round-tripping.
enum AccessibilityCaptionsMode: String, CaseIterable, Equatable, Hashable {
    case off
    case onDevice = "on_device"
    case unavailable

    /// Default preference on fresh installs: opt-in disabled until enabled by the user.
    static let `default`: AccessibilityCaptionsMode = .off

    /// Whether in-app on-device live captions are enabled.
    var isInAppEnabled: Bool {
        self == .onDevice
    }
}

/// The U-74 accessibility settings: the five fields of the
/// Windows spec §6.1 format. The remap table is NOT a field
/// here (K-U74-1) — it lives in the shell-owned controller
/// mappings file (see AccessibilityRemap.swift).
struct AccessibilitySettingsValue: Equatable {
    var textScale: AccessibilityTextScale
    var colourblind: AccessibilityColourblindPreset
    var highContrast: Bool
    var reduceMotion: Bool
    var captionsMode: AccessibilityCaptionsMode

    /// The viewer defaults: follow Dynamic Type, no preset,
    /// no high contrast, motion as the system leaves it
    /// (see `freshInstall()`), live captions off.
    static let `default` = AccessibilitySettingsValue(
        textScale: .system,
        colourblind: .off,
        highContrast: false,
        reduceMotion: false,
        captionsMode: .off
    )

    /// The fresh-install value: the defaults, except reduce
    /// motion initialises from the iOS Reduce Motion system
    /// setting (Windows D-U74-10, iOS reading). No file is
    /// written for this — the value lives in memory until
    /// the first Apply (D-U67-6 precedent: a value the user
    /// never chose must not be written as if they had).
    /// The system setting is never re-read over a stored
    /// value.
    static func freshInstall() -> AccessibilitySettingsValue {
        #if canImport(UIKit)
            let systemReduceMotion = UIAccessibility.isReduceMotionEnabled
        #else
            let systemReduceMotion = false
        #endif
        return AccessibilitySettingsValue(
            textScale: .system,
            colourblind: .off,
            highContrast: false,
            reduceMotion: systemReduceMotion,
            captionsMode: .off
        )
    }

    /// Effective high-contrast state combining the in-app preference
    /// with iOS Increase Contrast (`colorSchemeContrast == .increased`).
    static func effectiveHighContrast(
        inApp: Bool,
        systemIncreasedContrast: Bool
    ) -> Bool {
        inApp || systemIncreasedContrast
    }

    init(
        textScale: AccessibilityTextScale = .system,
        colourblind: AccessibilityColourblindPreset = .off,
        highContrast: Bool = false,
        reduceMotion: Bool = false,
        captionsMode: AccessibilityCaptionsMode = .off
    ) {
        self.textScale = textScale
        self.colourblind = colourblind
        self.highContrast = highContrast
        self.reduceMotion = reduceMotion
        self.captionsMode = captionsMode
    }

    // MARK: - The v1 file format (Windows spec §6.1)

    /// The exact text the file holds — the same five keys,
    /// in the spec's order, so a setting saved here reads
    /// back identically on every shell once the base claim
    /// pins this format. The claim governs the format; this
    /// is the spec's recommendation, mirrored verbatim.
    func serialize() -> String {
        """
        # linkpoint-accessibility-settings v1
        colourblind=\(colourblind.rawValue)
        high_contrast=\(highContrast)
        text_scale=\(textScale.rawValue)
        reduce_motion=\(reduceMotion)
        captions_mode=\(captionsMode.rawValue)
        """
            + "\n"
    }

    /// Fail-safe parse (TextModeSettings pattern): blank
    /// lines, `#` comments and unknown keys are ignored; a
    /// missing or unparseable value fails safe to its
    /// default — `colourblind` to `off`, `text_scale` to
    /// `system`, the booleans to `false`, `captions_mode`
    /// to `unavailable`. A bad file can never silently
    /// blind the client or silently enable a preset.
    /// `high_contrast=true` in a file is honoured on READ
    /// (the value is the value) but the sheet never writes
    /// it while the toggle is disabled — a mint that lands
    /// later reads the same file.
    static func parse(_ text: String?) -> AccessibilitySettingsValue {
        var value = AccessibilitySettingsValue.default
        guard let text else { return value }
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[line.startIndex ..< eq].trimmingCharacters(in: .whitespaces)
            let raw = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "colourblind":
                value.colourblind = AccessibilityColourblindPreset(rawValue: raw) ?? .off
            case "high_contrast":
                value.highContrast = raw.lowercased() == "true" || raw == "1"
            case "text_scale":
                value.textScale = AccessibilityTextScale(rawValue: raw) ?? .system
            case "reduce_motion":
                value.reduceMotion = raw.lowercased() == "true" || raw == "1"
            case "captions_mode":
                // Support `off`, `on_device`, and legacy `unavailable`;
                // unrecognized values fail safe to `.off`.
                value.captionsMode = AccessibilityCaptionsMode(rawValue: raw) ?? .off
            default:
                continue
            }
        }
        return value
    }
}

// MARK: - The shell text-scale environment

// `EnvironmentValues.linkpointTextScale` is defined in
// `UiFontScale.swift` so both `LinkpointCore` (SwiftPM) and
// the iOS app target share a single definition.

/// The in-app reduce-motion preference, carried through the
/// view hierarchy so UI animation gates combine it with the
/// iOS system `\.accessibilityReduceMotion` setting.
/// LinkpointApp publishes it at the root from the saved
/// accessibility settings next to `\.linkpointTextScale`.
private struct LinkpointReduceMotionKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct LinkpointHighContrastKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct LinkpointColourblindPresetKey: EnvironmentKey {
    static let defaultValue: AccessibilityColourblindPreset = .off
}

private struct LinkpointDifferentiateWithoutColorKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct LinkpointReduceTransparencyKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var linkpointReduceMotion: Bool {
        get { self[LinkpointReduceMotionKey.self] }
        set { self[LinkpointReduceMotionKey.self] = newValue }
    }

    var linkpointHighContrast: Bool {
        get { self[LinkpointHighContrastKey.self] }
        set { self[LinkpointHighContrastKey.self] = newValue }
    }

    var linkpointColourblindPreset: AccessibilityColourblindPreset {
        get { self[LinkpointColourblindPresetKey.self] }
        set { self[LinkpointColourblindPresetKey.self] = newValue }
    }

    var linkpointDifferentiateWithoutColor: Bool {
        get { self[LinkpointDifferentiateWithoutColorKey.self] }
        set { self[LinkpointDifferentiateWithoutColorKey.self] = newValue }
    }

    var linkpointReduceTransparency: Bool {
        get { self[LinkpointReduceTransparencyKey.self] }
        set { self[LinkpointReduceTransparencyKey.self] = newValue }
    }
}

/// UI motion, reduced or not (survey F347.8, Windows spec
/// §5): with reduce motion ON, UI transitions become
/// crossfades; interaction feedback is kept (feedback is
/// not motion). The E-3 0.2 s light fade is renderer-side
/// and is NOT gated here — it is a light, not UI motion.
enum AccessibilityMotion {
    /// Pure-SwiftUI transition descriptor for overlays and floating banners,
    /// enabling deterministic unit testing of Reduce Motion selection.
    enum OverlayTransitionStyle: Equatable {
        case crossfade
        case scaleFade(scale: CGFloat)
        case edgeFade(edge: Edge)

        var transition: AnyTransition {
            switch self {
            case .crossfade:
                return .opacity
            case .scaleFade(let scale):
                return .opacity.combined(with: .scale(scale: scale))
            case .edgeFade(let edge):
                return .move(edge: edge).combined(with: .opacity)
            }
        }
    }

    /// Motion contract schema version mirrored from `docs/motion-contracts.v1.json`.
    static let contractVersion: Int = MotionTokenPolicy.contractVersion

    /// Crossfade duration used for overlays when Reduce Motion is active
    /// (`docs/motion-contracts.v1.json#reducedMotionPolicy.overlay`).
    static let reducedCrossfadeDuration: Double = MotionTokenPolicy.reducedOverlayDuration

    /// Standard overlay transition duration when Reduce Motion is off
    /// (`docs/motion-contracts.v1.json#profiles.STANDARD.durations.overlayMs`).
    static let standardOverlayDuration: Double = MotionTokenPolicy.tokens(for: .standard).overlayDuration

    /// Resolves the effective motion profile for a layout pack, collapsing to
    /// `.reduced` whenever in-app or system Reduce Motion is active.
    static func effectiveProfile(
        for pack: LayoutPack,
        inApp: Bool,
        system: Bool
    ) -> MotionProfile {
        shouldReduceMotion(inApp: inApp, system: system) ? .reduced : pack.motionProfile
    }

    /// Resolves canonical timing and spring parameters for `profile`, collapsing
    /// to `.reduced` whenever in-app or system Reduce Motion is active.
    static func tokens(
        for profile: MotionProfile,
        inApp: Bool,
        system: Bool
    ) -> MotionProfileTokens {
        let effective: MotionProfile = shouldReduceMotion(inApp: inApp, system: system)
            ? .reduced
            : profile
        return MotionTokenPolicy.tokens(for: effective)
    }

    /// Resolves the settle animation for a layout motion profile: `nil` when
    /// Reduce Motion is active or `profile == .reduced` (`INSTANT`), a bounded
    /// spring when `EXPRESSIVE`, or an ease-out duration curve for `STANDARD`.
    static func settleAnimation(
        profile: MotionProfile,
        inApp: Bool,
        system: Bool
    ) -> Animation? {
        if shouldReduceMotion(inApp: inApp, system: system) || profile == .reduced {
            return MotionTokenPolicy.reducedSpatialMode == .instant ? nil : .easeInOut(duration: reducedCrossfadeDuration)
        }
        let resolved = MotionTokenPolicy.tokens(for: profile)
        if resolved.springEnabled {
            return .spring(
                response: resolved.springResponse,
                dampingFraction: resolved.springDampingFraction
            )
        }
        return .easeOut(duration: resolved.settleDuration)
    }

    /// Resolves the press feedback animation for a layout motion profile: `nil`
    /// when Reduce Motion is active or `profile == .reduced`, or an ease-in-out
    /// curve at `pressDuration` otherwise.
    static func pressAnimation(
        profile: MotionProfile,
        inApp: Bool,
        system: Bool
    ) -> Animation? {
        if shouldReduceMotion(inApp: inApp, system: system) || profile == .reduced {
            return MotionTokenPolicy.reducedImperativeMode == .instant ? nil : .easeInOut(duration: reducedCrossfadeDuration)
        }
        return .easeInOut(duration: MotionTokenPolicy.tokens(for: profile).pressDuration)
    }

    /// Whether infinite/ambient animations are allowed under the current
    /// Reduce Motion state (`reducedMotionPolicy.infinite == DISABLED`).
    static func allowsInfiniteMotion(inApp: Bool, system: Bool) -> Bool {
        if shouldReduceMotion(inApp: inApp, system: system) {
            return MotionTokenPolicy.reducedInfiniteMode != .disabled
        }
        return true
    }

    /// Shared UI motion gate: returns true when either the
    /// in-app reduce-motion toggle or the iOS system Reduce
    /// Motion setting is enabled.
    static func shouldReduceMotion(inApp: Bool, system: Bool) -> Bool {
        inApp || system
    }

    /// The transition a sheet uses for its own content
    /// changes: crossfade when reduce motion is on, the
    /// standard slide otherwise.
    static func transition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .slide
    }

    /// Resolves the animation for imperative state updates (such as
    /// `ScrollViewProxy.scrollTo`), returning `nil` when either the in-app
    /// or system Reduce Motion setting is active (WCAG 2.2 SCR40 analogue).
    static func imperativeAnimation(
        inApp: Bool,
        system: Bool,
        animation: Animation? = .default
    ) -> Animation? {
        shouldReduceMotion(inApp: inApp, system: system) ? nil : animation
    }

    /// Runs `body` inside `withAnimation(animation)` when motion is allowed,
    /// or executes `body` immediately without animation when either the
    /// in-app or system Reduce Motion setting is active.
    @discardableResult
    static func withMotionSafeAnimation<Result>(
        inApp: Bool,
        system: Bool,
        animation: Animation? = .default,
        _ body: () throws -> Result
    ) rethrows -> Result {
        if let resolved = imperativeAnimation(inApp: inApp, system: system, animation: animation) {
            return try withAnimation(resolved, body)
        }
        return try body()
    }

    /// Resolves the transition style for modal/card overlays: pure `.crossfade`
    /// when Reduce Motion is active, or `.scaleFade` otherwise (WCAG 2.2 C39 analogue).
    static func overlayTransitionStyle(
        inApp: Bool,
        system: Bool,
        scale: CGFloat = 0.96
    ) -> OverlayTransitionStyle {
        shouldReduceMotion(inApp: inApp, system: system)
            ? .crossfade
            : .scaleFade(scale: scale)
    }

    /// Transition for modal and progress card overlays: `.opacity` crossfade
    /// when Reduce Motion is active, `.opacity.combined(with: .scale)` otherwise.
    static func overlayTransition(
        inApp: Bool,
        system: Bool,
        scale: CGFloat = 0.96
    ) -> AnyTransition {
        overlayTransitionStyle(inApp: inApp, system: system, scale: scale).transition
    }

    /// Resolves the transition style for edge-anchored toasts/banners:
    /// `.crossfade` when Reduce Motion is active, or `.edgeFade` otherwise.
    static func toastTransitionStyle(
        inApp: Bool,
        system: Bool,
        edge: Edge = .top
    ) -> OverlayTransitionStyle {
        shouldReduceMotion(inApp: inApp, system: system)
            ? .crossfade
            : .edgeFade(edge: edge)
    }

    /// Transition for floating toast overlays: `.opacity` crossfade when
    /// Reduce Motion is active, `.move(edge:).combined(with: .opacity)` otherwise.
    static func toastTransition(
        inApp: Bool,
        system: Bool,
        edge: Edge = .top
    ) -> AnyTransition {
        toastTransitionStyle(inApp: inApp, system: system, edge: edge).transition
    }

    /// Timing curve for overlay presentation and dismissal: keeps a short
    /// crossfade when Reduce Motion is active, or uses `standard` otherwise.
    static func overlayAnimation(
        inApp: Bool,
        system: Bool,
        standard: Animation = .easeInOut(duration: standardOverlayDuration)
    ) -> Animation {
        shouldReduceMotion(inApp: inApp, system: system)
            ? .easeInOut(duration: reducedCrossfadeDuration)
            : standard
    }

    /// Profile-aware overlay timing curve from `MotionTokenPolicy`: resolves to
    /// the 150 ms crossfade when Reduce Motion is active (`CROSSFADE`), a bounded
    /// spring when `EXPRESSIVE`, or the profile overlay duration for `STANDARD`.
    static func overlayAnimation(
        for profile: MotionProfile,
        inApp: Bool,
        system: Bool
    ) -> Animation {
        if shouldReduceMotion(inApp: inApp, system: system) || profile == .reduced {
            let duration = MotionTokenPolicy.reducedOverlayMode == .crossfade
                ? reducedCrossfadeDuration
                : 0.0
            return .easeInOut(duration: duration)
        }
        let resolved = MotionTokenPolicy.tokens(for: profile)
        if resolved.springEnabled {
            return .spring(
                response: resolved.springResponse,
                dampingFraction: resolved.springDampingFraction
            )
        }
        return .easeInOut(duration: resolved.overlayDuration)
    }
}

// MARK: - Colourblind cue resolver (Windows spec §3, D-U74-3/D-U74-4)

/// The cues the colourblind preset recolours. Rule for
/// every row (T5): the cue is never colour-only — shape
/// and/or label carries the meaning with colour removed.
enum AccessibilityCue: String, CaseIterable {
    case chatOther
    case chatSelf
    case chatObject
    case chatSystem
    case radarFriend
    case radarStranger
    case speaking
    case voiceLevel
    case nameTag
    case cameraActive
    case minimap
}

/// The Okabe-Ito cue mapping (Wong 2011, published): one
/// mapping for all three presets in v1 (D-U74-3). The swap
/// happens at the cue-role level — a host asks this
/// resolver for a cue's colour instead of setting its own
/// hex (D-U74-4). Turning the preset off restores the
/// roles exactly; the stored colours are never rewritten
/// (F347.5: the palette is applied while painting, never
/// to the stored colour).
enum AccessibilityCueColors {
    /// The Okabe-Ito palette (eight colours, published).
    enum Palette {
        static let black = "#000000"
        static let orange = "#E69F00"
        static let skyBlue = "#56B4E9"
        static let bluishGreen = "#009E73"
        static let yellow = "#F0E442"
        static let blue = "#0072B2"
        static let vermillion = "#D55E00"
        static let reddishPurple = "#CC79A7"
    }

    /// The opaque RGB token a cue paints under `preset`, or nil when
    /// the cue is unchanged by the preset (`.off`, `.chatSystem`, `.minimap`).
    static func rgb(
        for cue: AccessibilityCue,
        preset: AccessibilityColourblindPreset
    ) -> LinkpointRGB? {
        guard preset != .off else { return nil }
        switch cue {
        case .chatOther: return LinkpointRGB(hex: 0xFF0072B2)
        case .chatSelf: return LinkpointRGB(hex: 0xFF009E73)
        case .chatObject: return LinkpointRGB(hex: 0xFFE69F00)
        case .chatSystem: return nil
        case .radarFriend: return LinkpointRGB(hex: 0xFF009E73)
        case .radarStranger: return LinkpointRGB(hex: 0xFFD55E00)
        case .speaking: return LinkpointRGB(hex: 0xFFE69F00)
        case .voiceLevel: return LinkpointRGB(hex: 0xFF56B4E9)
        case .nameTag: return LinkpointRGB(hex: 0xFF0072B2)
        case .cameraActive: return LinkpointRGB(hex: 0xFF009E73)
        case .minimap: return nil
        }
    }

    /// The opaque RGB token a semantic status role paints under `preset`,
    /// or nil when unchanged (`.off` or `.neutral`).
    static func statusRGB(
        for role: LinkpointStatusRole,
        preset: AccessibilityColourblindPreset
    ) -> LinkpointRGB? {
        guard preset != .off else { return nil }
        switch role {
        case .positive: return LinkpointRGB(hex: 0xFF009E73)
        case .warning: return LinkpointRGB(hex: 0xFFE69F00)
        case .error: return LinkpointRGB(hex: 0xFFD55E00)
        case .neutral: return nil
        }
    }

    /// Resolves `cue` under `preset` (falling back to `fallback` when `.off`
    /// or unchanged) and clamps contrast against `background` to WCAG AA
    /// (4.5:1) or WCAG AAA (7.0:1) in high-contrast mode.
    static func resolvedRGB(
        for cue: AccessibilityCue,
        preset: AccessibilityColourblindPreset,
        fallback: LinkpointRGB,
        against background: LinkpointRGB,
        highContrast: Bool
    ) -> LinkpointRGB {
        let raw = rgb(for: cue, preset: preset) ?? fallback
        let minRatio = highContrast ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText
        return ColorContrast.ensureMinContrast(fg: raw, bg: background, minRatio: minRatio)
    }

    /// SwiftUI `Color` convenience for `resolvedRGB(for:preset:fallback:against:highContrast:)`.
    static func resolvedColor(
        for cue: AccessibilityCue,
        preset: AccessibilityColourblindPreset,
        fallback: LinkpointRGB,
        against background: LinkpointRGB,
        highContrast: Bool
    ) -> Color {
        resolvedRGB(
            for: cue,
            preset: preset,
            fallback: fallback,
            against: background,
            highContrast: highContrast
        ).color
    }

    /// The colour a cue paints under `preset`, or nil when
    /// the cue is unchanged by the preset: `.off` leaves
    /// every cue at its default token; `chatSystem` stays
    /// muted (italic carries it — never colour); `minimap`
    /// has no single colour — its markers paint through
    /// `.radarFriend` / `.radarStranger` (see `MinimapView`);
    /// the redundancy is shape + label per marker.
    static func color(
        for cue: AccessibilityCue,
        preset: AccessibilityColourblindPreset
    ) -> Color? {
        rgb(for: cue, preset: preset)?.color
    }

    /// The shape / label that carries a cue's meaning with
    /// colour removed (Windows spec §3 redundancy column).
    /// A cue with no redundancy is never recoloured.
    static func redundancy(for cue: AccessibilityCue) -> String {
        switch cue {
        case .chatOther: return "Name text itself"
        case .chatSelf: return "\"You\" prefix / outgoing role"
        case .chatObject: return "Object name + object role"
        case .chatSystem: return "Italic type style (never colour)"
        case .radarFriend: return "Filled circle + friend label"
        case .radarStranger: return "Hollow diamond + name"
        case .speaking: return "Speaker icon + \"speaking\" label"
        case .voiceLevel: return "Segmented bar (level = segments)"
        case .nameTag: return "Trust-rank glyph + label"
        case .cameraActive: return "\"ACTIVE\" text (never colour alone)"
        case .minimap: return "Shape + label per marker"
        }
    }

    /// The cues whose host exists on iOS: minimap/radar markers
    /// (`.minimap`, `.radarFriend`, `.radarStranger`), live local
    /// chat speakers (`.chatOther`, `.chatSelf`, `.chatObject`),
    /// and live voice indicators (`.speaking`, `.voiceLevel`).
    static let m2CuesWithIOSHost: [AccessibilityCue] = [
        .minimap,
        .radarFriend,
        .radarStranger,
        .chatOther,
        .chatSelf,
        .chatObject,
        .speaking,
        .voiceLevel,
    ]
}

extension Color {
    /// A colour from a `#RRGGBB` hex string. Returns
    /// `.clear` for a malformed string — the palette above
    /// is literal, so this never fires for a shipped cue;
    /// it exists so a bad constant cannot crash a render.
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

// MARK: - Per-account persistence (Application Support file)

/// The per-account accessibility settings file. Pure file
/// I/O — no base calls, no session needed, so the sheet can
/// load and save before any login (the push itself needs
/// the base half, which does not exist yet — D-A11Y-10).
/// Follows the CameraPresetStore / LanguagePreferenceStore
/// shape exactly: one file per account, sanitized names.
enum AccessibilitySettingsStore: AccountTextFileStore {
    /// Subdirectory under `Application Support/linkpoint/`.
    static let category = "accessibility"

    /// The file name inside the account directory. The
    /// format version lives inside the file (`#
    /// linkpoint-accessibility-settings v1`), not in the
    /// name — a v2 format, if one ever lands, reuses this
    /// file.
    static let fileName = "accessibility-settings.txt"
}

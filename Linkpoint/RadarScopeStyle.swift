// RadarScopeStyle.swift — Mirror cycle 351 (STAGED, not landed)
//
// The Android `RadarScreen` scope 4-pack style branches
// (`PeopleScreens.kt:462-880`, blob `4f540701…` at Android `d7557524`,
// commit `a60b1d1c`, v2.0.0.106) as SwiftUI: the scope frame, the
// crosshair, the design-pack reticles, the say/shout range rings, the
// heading cone, and the sweep rim + vector ray. This leg (R3) is the
// third bounded piece of the §1c remainder (R1 SettingsThemeStyle
// staged cycle 349; R2 AppearancePicker staged cycle 350; R4
// MoreScreens, R5 DesignPackShells + Root dispatch + CRT riders
// follow).
//
// iOS PARAMETERS (translation, never a copy of Android code):
// - dp == pt for layout (1:1). The scope is a SwiftUI `Canvas` in
//   `RadarScopeOverlayView`, not a Compose `Canvas` — same draw
//   order as the trunk (frame rect → crosshair → reticle block →
//   shout ring → say halo → say ring → cone → sweep rim + ray).
// - `MaterialTheme.shapes.medium` is the pack `cornerMedium` and
//   `shapes.small` is `cornerSmall` (the same mapping
//   `LayoutPackTile` already uses); the view takes a `LayoutPack`
//   and derives the chrome from it.
// - Android's `outline` local in `RadarScreen` is
//   `cs.outlineVariant`, so the `else` arms here resolve to
//   `scheme.outlineVariant`, not `scheme.outline`.
// - The trunk draws the cone wedge with `drawArc(useCenter: true)`
//   and the sweep rim with `drawArc(useCenter: false)`; SwiftUI
//   `Path.addArc` angle handedness is easy to get backwards without
//   a run, so both are drawn from `arcPoints` — explicit
//   cos/sin polygons in screen coordinates (y down, angle 0° =
//   east, increasing angle = clockwise on screen), the same
//   convention as Android's `drawArc`. `arcPoints` is itself a
//   tested static.
// - The say/shout radii are fractions of the canvas width:
//   say 20/256, shout 96/256 (`RadarAccessibility.SAY_RANGE_METERS`
//   / `SHOUT_RANGE_METERS` / `REGION_SIZE_METERS`); the cone radius
//   is `max(sayRadius * 1.45, 24)`.
// - CRT (D351-1, R5 rider): the style statics take
//   `crtEnabled: Bool = true` — the Android composition-local
//   default (`Theme.kt:56`,
//   `staticCompositionLocalOf { true }`). The VIEW takes
//   `crtEffectsEnabled: Bool = false`: there is no
//   `CrtScanlineOverlay` on iOS and no `crtEffectsEnabled` host
//   pref (s904 Q3, still open), so the mount site passes `false`
//   until R5 lands the CRT pref — the same stance as D350-1, and
//   the CRT-dependent alphas then read their non-CRT values
//   (PIP_BOY crosshair 0.30, ring 0.22, cone 0.26). The two
//   defaults are deliberately different and both are pinned by
//   tests; do not "fix" one to match the other.
// - MOUNT (D351-2): iOS has NO `RadarScreen` view — live
//   `RadarParity.swift` is data only (slash commands, teleport
//   history, autopilot, friend/wire types) and `MinimapView` is a
//   different surface (its own range rings / wedge / markers,
//   cycle 141). This file is staged UNMOUNTED: `RadarScopeOverlayView`
//   is the scope canvas a future `RadarScreen` host composes with
//   the avatar dots, self dot, and map backdrop (all pre-existing
//   trunk elements, NOT part of R3 and NOT drawn here). No patch
//   is staged this cycle — there is no live file to patch into
//   without conflating the radar scope with the minimap; the
//   coordinator decides whether the scope canvas belongs in a new
//   `RadarScreen` view or a `MinimapView` reconciliation.
// - No movement, no dispatch, no `setMovement`: this piece touches
//   no input path. Forward/back behaviour is unchanged — there is
//   none on iOS to change. V-910.1 is held: no chat-bar geometry
//   is defined or touched here.
// - No chat-bar geometry lives here. The V-910.1 correction from
//   cycle 348 (LCARS chat-bar inputShape 20/10/20/10, feed
//   16/8/8/8) is untouched by this piece and is NOT redefined:
//   the staged `WorldChatBarGeometry.swift` (cycle 348) already
//   carries the source values. Do not regress it.
//
// SOURCE PINS (fresh this leg, gh.py reads only):
// - `PeopleScreens.kt` blob
//   `4f540701fcd24eb4fc0d0ec661bd0d05b0dad377` (61,276 B, 1,182
//   lines; git-blob SHA recomputed locally, MATCH). Parent blob
//   `324d91b7285338b8335e693861b36737de0ddcb1` (49,114 B, 987
//   lines, MATCH). Local diff +208/−13 (the compare is
//   authoritative); all 24 hunks sit inside `RadarScreen` (:462+).
// - Live iOS `RadarParity.swift` blob
//   `fef6527d29de07db6f3e172245926f93c0ac2aef` (40,755 B, 933
//   lines, MATCH); `Theme.swift` blob
//   `ffb50572650e02f7f1beb4e3817d5731a42eb707` (41,921 B, 994
//   lines, MATCH); pbxproj blob
//   `bda7b232503de84480e1075b319f9e050eeda290` (89,405 B, MATCH).
//   Apple head `22510a82`, tree `610b9842` (350 entries, not
//   truncated). Heads fresh (`heads918.txt`, exit 0): base
//   `f251ca87`, Android `d7557524`, pc `9637acf8`, Apple
//   `22510a82`, mac `0777d76b` (cycle-350 record fill), linux
//   `2ae9d3d5` (cycle-350 Linux leg LANDED) — cycle 350 CLOSED by
//   the coordinator ~04:45 CST. U-67 NOT landed (base unchanged).
// - No Android parity spec existed when this leg ran — worked from
//   the diff + blobs directly, per the brief.

import SwiftUI

/// The `RadarScreen` scope style tables from Android
/// `PeopleScreens.kt` — pure, scheme-free numbers. Colour tokens
/// resolve through `LinkpointScheme` at the view layer
/// (`RadarScopeOverlayView`); every number here is pinned by
/// `RadarScopeStyleTests`.
enum RadarScopeStyle {
    // MARK: - Scope frame (surface / border / shape)

    /// LIQUID_GLASS + M3_EXPRESSIVE use `shapes.medium`
    /// (pack `cornerMedium`); every other chrome uses `shapes.small`
    /// (pack `cornerSmall`). Trunk `PeopleScreens.kt:539-542`.
    static func usesMediumShape(for chrome: NavChrome) -> Bool {
        switch chrome {
        case .liquidGlass, .m3Expressive: return true
        default: return false
        }
    }

    /// Which surface the scope frame fills. Trunk `:543-548`:
    /// PIP_BOY / BOTTOM_TERMINAL → `cs.background`; LIQUID_GLASS →
    /// `surfaceContainerLow` at α0.78; M3_EXPRESSIVE →
    /// `surfaceContainer`; else `surfaceContainerLow`.
    enum SurfaceKind: Equatable {
        case background
        case surfaceContainerLow(alpha: CGFloat)
        case surfaceContainer
    }

    static func surfaceKind(for chrome: NavChrome) -> SurfaceKind {
        switch chrome {
        case .pipBoy, .bottomTerminal: return .background
        case .liquidGlass: return .surfaceContainerLow(alpha: 0.78)
        case .m3Expressive: return .surfaceContainer
        default: return .surfaceContainerLow(alpha: 1.0)
        }
    }

    /// Border token for the scope frame. Trunk `:549-555`.
    enum BorderToken: Equatable {
        case primary
        case onSurface
        case outlineVariant
    }

    /// Frame border width (pt). PIP_BOY / STARGATE_COMMAND 1.5,
    /// M3_EXPRESSIVE 1.25, LIQUID_GLASS + else 1. Trunk `:549-555`.
    static func frameBorderWidth(for chrome: NavChrome) -> CGFloat {
        switch chrome {
        case .pipBoy, .stargateCommand: return 1.5
        case .m3Expressive: return 1.25
        default: return 1.0
        }
    }

    static func borderToken(for chrome: NavChrome) -> BorderToken {
        switch chrome {
        case .pipBoy, .stargateCommand, .m3Expressive: return .primary
        case .liquidGlass: return .onSurface
        default: return .outlineVariant
        }
    }

    /// Frame border alpha. PIP_BOY 0.78, STARGATE_COMMAND 0.58,
    /// LIQUID_GLASS 0.22, M3_EXPRESSIVE 0.45, else full outline.
    /// Trunk `:549-555`.
    static func borderAlpha(for chrome: NavChrome) -> CGFloat {
        switch chrome {
        case .pipBoy: return 0.78
        case .stargateCommand: return 0.58
        case .liquidGlass: return 0.22
        case .m3Expressive: return 0.45
        default: return 1.0
        }
    }

    // MARK: - Scope geometry

    /// Scope radius is 0.46 × the smaller canvas dimension.
    /// Trunk `:590` (`min(size.width, size.height) * 0.46f`).
    static func scopeRadius(minDimension: CGFloat) -> CGFloat {
        minDimension * 0.46
    }

    /// Say-ring radius as a fraction of canvas width: 20/256.
    /// Trunk `:760`.
    static let sayRadiusFactor: CGFloat = 20.0 / 256.0

    /// Shout-ring radius as a fraction of canvas width: 96/256.
    /// Trunk `:761`.
    static let shoutRadiusFactor: CGFloat = 96.0 / 256.0

    /// Heading-cone radius: `max(sayRadius * 1.45, 24)`.
    /// Trunk `:795`.
    static func coneRadius(sayRadius: CGFloat) -> CGFloat {
        max(sayRadius * 1.45, 24)
    }

    // MARK: - Frame rect + crosshair

    /// Frame-rect colour token. Trunk `:591-597`: PIP_BOY /
    /// STARGATE_COMMAND / M3_EXPRESSIVE → primary, LIQUID_GLASS →
    /// onSurface, else `outline` (`outlineVariant`).
    enum FrameToken: Equatable {
        case primary
        case onSurface
        case outlineVariant
    }

    static func frameToken(for chrome: NavChrome) -> FrameToken {
        switch chrome {
        case .pipBoy, .stargateCommand, .m3Expressive: return .primary
        case .liquidGlass: return .onSurface
        default: return .outlineVariant
        }
    }

    /// Frame-rect alpha. PIP_BOY 0.72, STARGATE_COMMAND 0.52,
    /// LIQUID_GLASS 0.24, M3_EXPRESSIVE 0.42, else full outline.
    /// Trunk `:591-597`.
    static func frameAlpha(for chrome: NavChrome) -> CGFloat {
        switch chrome {
        case .pipBoy: return 0.72
        case .stargateCommand: return 0.52
        case .liquidGlass: return 0.24
        case .m3Expressive: return 0.42
        default: return 1.0
        }
    }

    /// Frame-rect stroke width: M3_EXPRESSIVE 2.5, everything else 2.
    /// Trunk `:598`.
    static func frameStrokeWidth(for chrome: NavChrome) -> CGFloat {
        chrome == .m3Expressive ? 2.5 : 2.0
    }

    /// Crosshair alpha. Trunk `:600-605`: PIP_BOY 0.42 iff CRT on
    /// else 0.30; STARGATE_COMMAND 0.34; LIQUID_GLASS 0.20; else
    /// outline at 0.35. The `crtEnabled` default (`true`) is the
    /// Android composition-local default (`Theme.kt:56`).
    static func crosshairAlpha(for chrome: NavChrome, crtEnabled: Bool = true) -> CGFloat {
        switch chrome {
        case .pipBoy: return crtEnabled ? 0.42 : 0.30
        case .stargateCommand: return 0.34
        case .liquidGlass: return 0.20
        default: return 0.35
        }
    }

    /// Crosshair colour token: PIP_BOY / STARGATE_COMMAND → primary,
    /// LIQUID_GLASS → onSurface, else `outlineVariant`.
    static func crosshairToken(for chrome: NavChrome) -> FrameToken {
        switch chrome {
        case .pipBoy, .stargateCommand: return .primary
        case .liquidGlass: return .onSurface
        default: return .outlineVariant
        }
    }

    /// Map-backdrop dim alpha (only drawn when the backdrop is
    /// shown). PIP_BOY 0.54, everything else 0.42. Trunk `:577`.
    static func backdropDimAlpha(for chrome: NavChrome) -> CGFloat {
        chrome == .pipBoy ? 0.54 : 0.42
    }

    // MARK: - Say / shout range rings

    /// Shout-ring (96 m, dashed 8/6) alpha: tertiary at 0.52 for
    /// PIP_BOY, 0.42 otherwise. Trunk `:764-772`.
    static func shoutRingAlpha(for chrome: NavChrome) -> CGFloat {
        chrome == .pipBoy ? 0.52 : 0.42
    }

    /// Shout-ring stroke width: M3_EXPRESSIVE 2, everything else 1.5.
    /// Trunk `:769`.
    static func ringStrokeWidth(for chrome: NavChrome) -> CGFloat {
        chrome == .m3Expressive ? 2.0 : 1.5
    }

    /// Shout-ring dash pattern. Trunk `:771` (`floatArrayOf(8f, 6f)`).
    static let ringDash: [CGFloat] = [8, 6]

    /// The extra halo drawn around the say ring. Trunk `:773-786`:
    /// LIQUID_GLASS → primary α0.16 stroked at width 6;
    /// M3_EXPRESSIVE → primaryContainer α0.18 filled; nothing else.
    enum SayHalo: Equatable {
        case none
        case liquid
        case m3
    }

    static func sayHalo(for chrome: NavChrome) -> SayHalo {
        switch chrome {
        case .liquidGlass: return .liquid
        case .m3Expressive: return .m3
        default: return .none
        }
    }

    /// Say-ring (20 m) alpha: primary at 0.85 for PIP_BOY, 0.65
    /// otherwise. Trunk `:787-792`.
    static func sayRingAlpha(for chrome: NavChrome) -> CGFloat {
        chrome == .pipBoy ? 0.85 : 0.65
    }

    /// Say-ring stroke width: M3_EXPRESSIVE 2.4, everything else 1.75.
    /// Trunk `:791`.
    static func sayRingStrokeWidth(for chrome: NavChrome) -> CGFloat {
        chrome == .m3Expressive ? 2.4 : 1.75
    }

    // MARK: - Heading cone + sweep

    /// Heading-cone (50° wedge) alpha. Trunk `:797-803`: PIP_BOY
    /// 0.34 iff CRT on else 0.26; STARGATE_COMMAND 0.30;
    /// LIQUID_GLASS 0.22; M3_EXPRESSIVE 0.32; else 0.26.
    static func coneAlpha(for chrome: NavChrome, crtEnabled: Bool = true) -> CGFloat {
        switch chrome {
        case .pipBoy: return crtEnabled ? 0.34 : 0.26
        case .stargateCommand: return 0.30
        case .liquidGlass: return 0.22
        case .m3Expressive: return 0.32
        default: return 0.26
        }
    }

    /// The crisp sweep arc rim + leading vector ray draw only for
    /// PIP_BOY and STARGATE_COMMAND. Trunk `:812`.
    static func hasSweepRimAndRay(for chrome: NavChrome) -> Bool {
        switch chrome {
        case .pipBoy, .stargateCommand: return true
        default: return false
        }
    }

    /// Sweep rim alpha (primary, stroked 1.75). Trunk `:814-823`.
    static let sweepRimAlpha: CGFloat = 0.82

    /// Vector-ray alpha (primary, stroked 1.75). Trunk `:825-836`.
    static let sweepRayAlpha: CGFloat = 0.90

    /// Sweep rim + ray stroke width. Trunk `:822`, `:834`.
    static let sweepStrokeWidth: CGFloat = 1.75

    /// Cone / sweep angular width in degrees. Trunk `:798`
    /// (`yawDeg - 25f`, sweep `50f`).
    static let coneSweepDegrees: CGFloat = 50

    // MARK: - PIP_BOY reticle

    /// PIP_BOY perimeter-ring alpha: 0.32 iff CRT on else 0.22.
    /// Trunk `:650-656`.
    static func pipBoyRingAlpha(crtEnabled: Bool = true) -> CGFloat {
        crtEnabled ? 0.32 : 0.22
    }

    /// PIP_BOY perimeter-ring stroke width. Trunk `:655`.
    static let pipBoyRingWidth: CGFloat = 1.4

    /// One of the 16 perimeter tick marks. Trunk `:657-674`: ticks
    /// every 22.5°, cardinal ticks (every 4th) 9 long / 2 wide /
    /// α0.72, minor ticks 4.5 long / 1.2 wide / α0.38.
    struct Tick: Equatable {
        var angleDegrees: CGFloat
        var length: CGFloat
        var width: CGFloat
        var alpha: CGFloat
    }

    static func pipBoyTicks() -> [Tick] {
        (0 ..< 16).map { i in
            let cardinal = i % 4 == 0
            return Tick(
                angleDegrees: CGFloat(i) * 22.5,
                length: cardinal ? 9 : 4.5,
                width: cardinal ? 2 : 1.2,
                alpha: cardinal ? 0.72 : 0.38
            )
        }
    }

    /// Grid steps for the PIP_BOY crosshair ticks: 1...7 skipping 4
    /// (the centre step is the crosshair itself). Trunk `:675-697`.
    static let pipBoyGridSteps: [Int] = [1, 2, 3, 5, 6, 7]

    /// PIP_BOY grid tick half-length. Trunk `:684`, `:690`
    /// (`scopeCenter ± 4f`).
    static let pipBoyGridHalfTick: CGFloat = 4

    /// PIP_BOY grid tick alpha / width. Trunk `:682`, `:688`.
    static let pipBoyGridAlpha: CGFloat = 0.45
    static let pipBoyGridWidth: CGFloat = 1.2

    // MARK: - STARGATE_COMMAND reticle

    /// STARGATE perimeter-ring alpha / width. Trunk `:701-707`.
    static let stargateRingAlpha: CGFloat = 0.36
    static let stargateRingWidth: CGFloat = 1.75

    /// One of the 7 chevron spokes. Trunk `:708-722`: angles start
    /// at -90° and step 360/7; spoke 0 is primary at width 3.2,
    /// the rest are secondary at α0.85 and width 2.2; spokes run
    /// from `scopeRadius - 8` to `scopeRadius + 4`.
    struct Chevron: Equatable {
        var angleDegrees: CGFloat
        var isPrimary: Bool
        var width: CGFloat
    }

    static func stargateChevrons() -> [Chevron] {
        (0 ..< 7).map { i in
            Chevron(
                angleDegrees: -90 + CGFloat(i) * (360.0 / 7.0),
                isPrimary: i == 0,
                width: i == 0 ? 3.2 : 2.2
            )
        }
    }

    /// Chevron spoke radial offsets. Trunk `:713-714`.
    static let stargateChevronOuterOffset: CGFloat = 4
    static let stargateChevronInnerOffset: CGFloat = 8

    /// Non-primary chevron alpha. Trunk `:711`.
    static let stargateSecondaryAlpha: CGFloat = 0.85

    /// Corner-bracket leg length / alpha / width. Trunk `:723-736`
    /// (`b = 14f`, primary α0.85, width 2.5).
    static let stargateBracketLeg: CGFloat = 14
    static let stargateBracketAlpha: CGFloat = 0.85
    static let stargateBracketWidth: CGFloat = 2.5

    // MARK: - LIQUID_GLASS / M3_EXPRESSIVE reticles

    /// LIQUID_GLASS halo ring: primary α0.14 stroked at width 5.
    /// Trunk `:739-745`.
    static let liquidHaloAlpha: CGFloat = 0.14
    static let liquidHaloWidth: CGFloat = 5

    /// LIQUID_GLASS inner ring: onSurface α0.24 stroked at width 1.2.
    /// Trunk `:746-751`.
    static let liquidRingAlpha: CGFloat = 0.24
    static let liquidRingWidth: CGFloat = 1.2

    /// M3_EXPRESSIVE tonal ring: primaryContainer α0.14 filled.
    /// Trunk `:754-759`.
    static let m3FillAlpha: CGFloat = 0.14

    /// M3_EXPRESSIVE crisp ring: primary α0.34 stroked at width 2.
    /// Trunk `:760-765`.
    static let m3RingAlpha: CGFloat = 0.34
    static let m3RingWidth: CGFloat = 2

    // MARK: - Polar sqrt distance rings (WHISPER 10m / CHAT 20m / SHOUT 100m)

    /// Dashed stroke patterns for the three concentric polar chat rings.
    static let polarWhisperDash: [CGFloat] = [4, 4]
    static let polarChatDash: [CGFloat] = [6, 4]
    static let polarShoutDash: [CGFloat] = [8, 6]

    /// High-contrast WCAG AA ring stroke alphas for polar scope rings.
    static func polarRingAlpha(for band: RadarDistanceBand, chrome: NavChrome) -> CGFloat {
        switch band {
        case .whisper:
            return chrome == .pipBoy ? 0.92 : 0.82
        case .chat:
            return chrome == .pipBoy ? 0.85 : 0.72
        case .shout:
            return chrome == .pipBoy ? 0.76 : 0.62
        case .outOfRange:
            return 0.45
        }
    }

    /// Ring stroke width for concentric polar chat rings.
    static func polarRingStrokeWidth(for band: RadarDistanceBand, chrome: NavChrome) -> CGFloat {
        let base: CGFloat = chrome == .m3Expressive ? 2.0 : 1.5
        switch band {
        case .whisper: return base + 0.25
        case .chat: return base
        case .shout: return base
        case .outOfRange: return 1.0
        }
    }

    // MARK: - Arc polygons

    /// Points along an arc in screen coordinates (y down, angle 0°
    /// = east, increasing angle = clockwise on screen) — the same
    /// convention as Android `drawArc`. Returns `steps + 1` points
    /// from `startDegrees` to `endDegrees` inclusive. Used for the
    /// filled heading cone and the stroked sweep rim so neither
    /// depends on `Path.addArc` handedness.
    static func arcPoints(
        center: CGPoint,
        radius: CGFloat,
        startDegrees: CGFloat,
        endDegrees: CGFloat,
        steps: Int = 24
    ) -> [CGPoint] {
        guard steps > 0, radius > 0 else { return [] }
        return (0 ... steps).map { step in
            let degrees = startDegrees + (endDegrees - startDegrees) * CGFloat(step) / CGFloat(steps)
            let radians = degrees * .pi / 180
            return CGPoint(
                x: center.x + radius * cos(radians),
                y: center.y + radius * sin(radians)
            )
        }
    }
}

/// The `RadarScreen` scope canvas from Android `PeopleScreens.kt`
/// as a SwiftUI `Canvas` — frame, crosshair, design-pack reticle,
/// say/shout rings, heading cone, sweep rim + ray.
///
/// STAGED UNMOUNTED (D351-2): iOS has no `RadarScreen` host view yet.
/// The future host composes this with the avatar dots, the self dot,
/// and the map backdrop (pre-existing trunk elements, NOT drawn
/// here) and passes the live yaw + self position. The canvas itself
/// is decorative — the host supplies the radar summary label (the
/// `RadarParity` / `MinimapView` accessibility pattern).
struct RadarScopeOverlayView: View {
    var layout: LayoutPack
    /// CRT effects switch. Defaults to `false` (D351-1): no
    /// `crtEffectsEnabled` host pref exists on iOS yet, so the mount
    /// passes `false` until R5 lands the CRT pref. The style
    /// statics default `crtEnabled` to `true` (the Android
    /// composition-local default) — the two defaults differ on
    /// purpose; see the file header.
    var crtEffectsEnabled: Bool = CrtEffectsPreference.shared.isEnabled
    /// Body yaw in degrees, same sign as the trunk's `yawDeg`
    /// (`-degrees(bodyYawRadians)`).
    var yawDegrees: CGFloat = 0
    /// Self position in unit canvas coordinates (0...1); the trunk
    /// projects the avatar's region position here. Defaults to the
    /// canvas centre (the scope centre when no position is known).
    var selfPoint: CGPoint = CGPoint(x: 0.5, y: 0.5)
    /// Whether the map backdrop is shown — the dim only applies then.
    var showMapBackdrop: Bool = false
    /// When true, renders self-centered sqrt polar `WHISPER 10m`, `CHAT 20m`,
    /// and `SHOUT 100m` dashed rings around the scope centre instead of the
    /// legacy linear 256 m box rings.
    var usePolarRings: Bool = false

    @Environment(\.linkpointTheme) private var theme

    private var chrome: NavChrome { layout.navChrome }

    var body: some View {
        Canvas { context, size in
            draw(into: &context, size: size)
        }
        .accessibilityHidden(true)
    }

    private func draw(into context: inout GraphicsContext, size: CGSize) {
        let scheme = theme.scheme
        let chrome = self.chrome
        let crt = crtEffectsEnabled
        let rect = CGRect(origin: .zero, size: size)
        let scopeCenter = CGPoint(x: size.width / 2, y: size.height / 2)
        let scopeRadius = RadarScopeStyle.scopeRadius(minDimension: min(size.width, size.height))
        let center = usePolarRings
            ? scopeCenter
            : CGPoint(x: selfPoint.x * size.width, y: selfPoint.y * size.height)
        let sayRadius = usePolarRings
            ? RadarPolarScopeModel.polarRingRadius(
                distanceMetres: RadarPolarScopeModel.chatRangeMetres,
                scopeRadius: scopeRadius
            )
            : RadarScopeStyle.sayRadiusFactor * size.width
        let shoutRadius = usePolarRings
            ? RadarPolarScopeModel.polarRingRadius(
                distanceMetres: RadarPolarScopeModel.shoutRangeMetres,
                scopeRadius: scopeRadius
            )
            : RadarScopeStyle.shoutRadiusFactor * size.width
        let coneRadius = RadarScopeStyle.coneRadius(sayRadius: sayRadius)
        let primary = scheme.primary.color
        let secondary = scheme.secondary.color
        let tertiary = scheme.tertiary.color
        let primaryContainer = scheme.primaryContainer.color
        let onSurface = scheme.onSurface.color
        let outlineVariant = scheme.outlineVariant.color

        func tokenColor(_ token: RadarScopeStyle.FrameToken, alpha: CGFloat) -> Color {
            switch token {
            case .primary: return primary.opacity(alpha)
            case .onSurface: return onSurface.opacity(alpha)
            case .outlineVariant: return outlineVariant.opacity(alpha)
            }
        }

        // Scope surface + border (trunk Surface, :556-565).
        let cornerRadius = RadarScopeStyle.usesMediumShape(for: chrome)
            ? layout.cornerMedium : layout.cornerSmall
        let surfacePath = Path(roundedRect: rect, cornerRadius: cornerRadius)
        switch RadarScopeStyle.surfaceKind(for: chrome) {
        case .background:
            context.fill(surfacePath, with: .color(scheme.background.color))
        case .surfaceContainerLow(let alpha):
            context.fill(surfacePath, with: .color(scheme.surfaceContainerLow.color.opacity(alpha)))
        case .surfaceContainer:
            context.fill(surfacePath, with: .color(scheme.surfaceContainer.color))
        }
        let borderToken = RadarScopeStyle.borderToken(for: chrome)
        let borderColor: Color = {
            switch borderToken {
            case .primary: return primary
            case .onSurface: return onSurface
            case .outlineVariant: return outlineVariant
            }
        }()
        context.stroke(
            surfacePath,
            with: .color(borderColor.opacity(RadarScopeStyle.borderAlpha(for: chrome))),
            lineWidth: RadarScopeStyle.frameBorderWidth(for: chrome)
        )

        // Map-backdrop dim (trunk Box, :574-579) — only when shown.
        if showMapBackdrop {
            context.fill(
                Path(rect),
                with: .color(scheme.scrim.color.opacity(RadarScopeStyle.backdropDimAlpha(for: chrome)))
            )
        }

        // Frame rect (trunk drawRect, :598).
        context.stroke(
            Path(rect),
            with: .color(tokenColor(
                RadarScopeStyle.frameToken(for: chrome),
                alpha: RadarScopeStyle.frameAlpha(for: chrome)
            )),
            lineWidth: RadarScopeStyle.frameStrokeWidth(for: chrome)
        )

        // Quadrant crosshairs, 1 pt (trunk :606-619).
        let crosshair = tokenColor(
            RadarScopeStyle.crosshairToken(for: chrome),
            alpha: RadarScopeStyle.crosshairAlpha(for: chrome, crtEnabled: crt)
        )
        var crosshairPath = Path()
        crosshairPath.move(to: CGPoint(x: size.width / 2, y: 0))
        crosshairPath.addLine(to: CGPoint(x: size.width / 2, y: size.height))
        crosshairPath.move(to: CGPoint(x: 0, y: size.height / 2))
        crosshairPath.addLine(to: CGPoint(x: size.width, y: size.height / 2))
        context.stroke(crosshairPath, with: .color(crosshair), lineWidth: 1)

        // Design-pack reticle block (trunk when(navChrome), :647-766).
        drawReticle(
            into: &context,
            size: size,
            scopeCenter: scopeCenter,
            scopeRadius: scopeRadius,
            primary: primary,
            secondary: secondary,
            primaryContainer: primaryContainer,
            onSurface: onSurface,
            crt: crt
        )

        if usePolarRings {
            // Concentric dashed WHISPER 10m, CHAT 20m, and SHOUT 100m sqrt polar rings.
            let whisperRadius = RadarPolarScopeModel.polarRingRadius(
                distanceMetres: RadarPolarScopeModel.whisperRangeMetres,
                scopeRadius: scopeRadius
            )
            let polarRings: [(band: RadarDistanceBand, radius: CGFloat, color: Color, dash: [CGFloat])] = [
                (.shout, shoutRadius, tertiary, RadarScopeStyle.polarShoutDash),
                (.chat, sayRadius, primary, RadarScopeStyle.polarChatDash),
                (.whisper, whisperRadius, secondary, RadarScopeStyle.polarWhisperDash),
            ]
            for ring in polarRings where ring.radius > 0 {
                let ringRect = CGRect(
                    x: center.x - ring.radius,
                    y: center.y - ring.radius,
                    width: ring.radius * 2,
                    height: ring.radius * 2
                )
                context.stroke(
                    Path(ellipseIn: ringRect),
                    with: .color(ring.color.opacity(RadarScopeStyle.polarRingAlpha(for: ring.band, chrome: chrome))),
                    style: StrokeStyle(
                        lineWidth: RadarScopeStyle.polarRingStrokeWidth(for: ring.band, chrome: chrome),
                        dash: ring.dash
                    )
                )
            }
        } else {
            // Shout ring, dashed 8/6 (trunk :764-772).
            let shoutRect = CGRect(
                x: center.x - shoutRadius, y: center.y - shoutRadius,
                width: shoutRadius * 2, height: shoutRadius * 2
            )
            context.stroke(
                Path(ellipseIn: shoutRect),
                with: .color(tertiary.opacity(RadarScopeStyle.shoutRingAlpha(for: chrome))),
                style: StrokeStyle(lineWidth: RadarScopeStyle.ringStrokeWidth(for: chrome), dash: RadarScopeStyle.ringDash)
            )

            // Say halo (trunk :773-786).
            let sayRect = CGRect(
                x: center.x - sayRadius, y: center.y - sayRadius,
                width: sayRadius * 2, height: sayRadius * 2
            )
            switch RadarScopeStyle.sayHalo(for: chrome) {
            case .liquid:
                context.stroke(
                    Path(ellipseIn: sayRect),
                    with: .color(primary.opacity(RadarScopeStyle.liquidHaloAlpha)),
                    lineWidth: RadarScopeStyle.liquidHaloWidth
                )
            case .m3:
                context.fill(
                    Path(ellipseIn: sayRect),
                    with: .color(primaryContainer.opacity(RadarScopeStyle.m3FillAlpha))
                )
            case .none:
                break
            }

            // Say ring (trunk :787-792).
            context.stroke(
                Path(ellipseIn: sayRect),
                with: .color(primary.opacity(RadarScopeStyle.sayRingAlpha(for: chrome))),
                lineWidth: RadarScopeStyle.sayRingStrokeWidth(for: chrome)
            )
        }

        // Heading cone, 50° wedge (trunk drawArc useCenter, :794-810).
        let coneStart = yawDegrees - RadarScopeStyle.coneSweepDegrees / 2
        let coneEnd = yawDegrees + RadarScopeStyle.coneSweepDegrees / 2
        var conePath = Path()
        conePath.move(to: center)
        for point in RadarScopeStyle.arcPoints(center: center, radius: coneRadius, startDegrees: coneStart, endDegrees: coneEnd) {
            conePath.addLine(to: point)
        }
        conePath.closeSubpath()
        context.fill(
            conePath,
            with: .color(primary.opacity(RadarScopeStyle.coneAlpha(for: chrome, crtEnabled: crt)))
        )

        // Sweep rim + vector ray, PIP_BOY / STARGATE_COMMAND only
        // (trunk :812-837).
        if RadarScopeStyle.hasSweepRimAndRay(for: chrome) {
            var rimPath = Path()
            let rimPoints = RadarScopeStyle.arcPoints(center: center, radius: coneRadius, startDegrees: coneStart, endDegrees: coneEnd)
            if let first = rimPoints.first {
                rimPath.move(to: first)
                for point in rimPoints.dropFirst() {
                    rimPath.addLine(to: point)
                }
            }
            context.stroke(
                rimPath,
                with: .color(primary.opacity(RadarScopeStyle.sweepRimAlpha)),
                lineWidth: RadarScopeStyle.sweepStrokeWidth
            )
            let yawRadians = yawDegrees * .pi / 180
            let rayEnd = CGPoint(
                x: center.x + coneRadius * cos(yawRadians),
                y: center.y + coneRadius * sin(yawRadians)
            )
            var rayPath = Path()
            rayPath.move(to: center)
            rayPath.addLine(to: rayEnd)
            context.stroke(
                rayPath,
                with: .color(primary.opacity(RadarScopeStyle.sweepRayAlpha)),
                lineWidth: RadarScopeStyle.sweepStrokeWidth
            )
        }
    }

    private func drawReticle(
        into context: inout GraphicsContext,
        size: CGSize,
        scopeCenter: CGPoint,
        scopeRadius: CGFloat,
        primary: Color,
        secondary: Color,
        primaryContainer: Color,
        onSurface: Color,
        crt: Bool
    ) {
        let chrome = self.chrome
        switch chrome {
        case .pipBoy:
            // Perimeter ring (trunk :650-656).
            context.stroke(
                Path(ellipseIn: CGRect(
                    x: scopeCenter.x - scopeRadius, y: scopeCenter.y - scopeRadius,
                    width: scopeRadius * 2, height: scopeRadius * 2
                )),
                with: .color(primary.opacity(RadarScopeStyle.pipBoyRingAlpha(crtEnabled: crt))),
                lineWidth: RadarScopeStyle.pipBoyRingWidth
            )
            // 16 perimeter ticks (trunk :657-674).
            for tick in RadarScopeStyle.pipBoyTicks() {
                let radians = tick.angleDegrees * .pi / 180
                let inner = scopeRadius - tick.length
                var tickPath = Path()
                tickPath.move(to: CGPoint(
                    x: scopeCenter.x + cos(radians) * inner,
                    y: scopeCenter.y + sin(radians) * inner
                ))
                tickPath.addLine(to: CGPoint(
                    x: scopeCenter.x + cos(radians) * scopeRadius,
                    y: scopeCenter.y + sin(radians) * scopeRadius
                ))
                context.stroke(tickPath, with: .color(primary.opacity(tick.alpha)), lineWidth: tick.width)
            }
            // Crosshair grid ticks, steps 1...7 skipping 4 (trunk :675-697).
            for step in RadarScopeStyle.pipBoyGridSteps {
                let fraction = CGFloat(step) / 8
                let tx = size.width * fraction
                let ty = size.height * fraction
                let half = RadarScopeStyle.pipBoyGridHalfTick
                let gridColor = primary.opacity(RadarScopeStyle.pipBoyGridAlpha)
                var gridPath = Path()
                gridPath.move(to: CGPoint(x: tx, y: scopeCenter.y - half))
                gridPath.addLine(to: CGPoint(x: tx, y: scopeCenter.y + half))
                gridPath.move(to: CGPoint(x: scopeCenter.x - half, y: ty))
                gridPath.addLine(to: CGPoint(x: scopeCenter.x + half, y: ty))
                context.stroke(gridPath, with: .color(gridColor), lineWidth: RadarScopeStyle.pipBoyGridWidth)
            }
        case .stargateCommand:
            // Perimeter ring (trunk :701-707).
            context.stroke(
                Path(ellipseIn: CGRect(
                    x: scopeCenter.x - scopeRadius, y: scopeCenter.y - scopeRadius,
                    width: scopeRadius * 2, height: scopeRadius * 2
                )),
                with: .color(primary.opacity(RadarScopeStyle.stargateRingAlpha)),
                lineWidth: RadarScopeStyle.stargateRingWidth
            )
            // 7 chevron spokes (trunk :708-722).
            for chevron in RadarScopeStyle.stargateChevrons() {
                let radians = chevron.angleDegrees * .pi / 180
                let inner = scopeRadius - RadarScopeStyle.stargateChevronInnerOffset
                let outer = scopeRadius + RadarScopeStyle.stargateChevronOuterOffset
                var spokePath = Path()
                spokePath.move(to: CGPoint(
                    x: scopeCenter.x + cos(radians) * inner,
                    y: scopeCenter.y + sin(radians) * inner
                ))
                spokePath.addLine(to: CGPoint(
                    x: scopeCenter.x + cos(radians) * outer,
                    y: scopeCenter.y + sin(radians) * outer
                ))
                let spokeColor = chevron.isPrimary
                    ? primary
                    : secondary.opacity(RadarScopeStyle.stargateSecondaryAlpha)
                context.stroke(spokePath, with: .color(spokeColor), lineWidth: chevron.width)
            }
            // Angular corner brackets (trunk :723-736).
            let leg = RadarScopeStyle.stargateBracketLeg
            let bracketColor = primary.opacity(RadarScopeStyle.stargateBracketAlpha)
            let corners: [(CGPoint, CGPoint, CGPoint)] = [
                (CGPoint(x: 0, y: 0), CGPoint(x: leg, y: 0), CGPoint(x: 0, y: leg)),
                (CGPoint(x: size.width, y: 0), CGPoint(x: size.width - leg, y: 0), CGPoint(x: size.width, y: leg)),
                (CGPoint(x: 0, y: size.height), CGPoint(x: leg, y: size.height), CGPoint(x: 0, y: size.height - leg)),
                (CGPoint(x: size.width, y: size.height), CGPoint(x: size.width - leg, y: size.height), CGPoint(x: size.width, y: size.height - leg)),
            ]
            for (corner, first, second) in corners {
                var bracketPath = Path()
                bracketPath.move(to: corner)
                bracketPath.addLine(to: first)
                bracketPath.move(to: corner)
                bracketPath.addLine(to: second)
                context.stroke(bracketPath, with: .color(bracketColor), lineWidth: RadarScopeStyle.stargateBracketWidth)
            }
        case .liquidGlass:
            // Halo ring + inner ring (trunk :739-751).
            let haloRect = CGRect(
                x: scopeCenter.x - scopeRadius, y: scopeCenter.y - scopeRadius,
                width: scopeRadius * 2, height: scopeRadius * 2
            )
            context.stroke(
                Path(ellipseIn: haloRect),
                with: .color(primary.opacity(RadarScopeStyle.liquidHaloAlpha)),
                lineWidth: RadarScopeStyle.liquidHaloWidth
            )
            context.stroke(
                Path(ellipseIn: haloRect),
                with: .color(onSurface.opacity(RadarScopeStyle.liquidRingAlpha)),
                lineWidth: RadarScopeStyle.liquidRingWidth
            )
        case .m3Expressive:
            // Tonal fill + crisp ring (trunk :754-765).
            let ringRect = CGRect(
                x: scopeCenter.x - scopeRadius, y: scopeCenter.y - scopeRadius,
                width: scopeRadius * 2, height: scopeRadius * 2
            )
            context.fill(
                Path(ellipseIn: ringRect),
                with: .color(primaryContainer.opacity(RadarScopeStyle.m3FillAlpha))
            )
            context.stroke(
                Path(ellipseIn: ringRect),
                with: .color(primary.opacity(RadarScopeStyle.m3RingAlpha)),
                lineWidth: RadarScopeStyle.m3RingWidth
            )
        default:
            break
        }
    }
}

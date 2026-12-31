// SettingsThemeStyle.swift — Mirror cycle 349 (STAGED, not landed)
//
// The Android `SettingsThemeStyle` object (`SettingsThemeStyle.kt`,
// blob `28b87d21…` at Android `d7557524`, commit `a60b1d1c`,
// v2.0.0.106) as pure Swift value tables: list spacing, button
// shape, badge shape, and the preset-group header-strip mark, for
// all 12 layout packs. This leg (R1) is the 4-new-pack delta —
// PIP_BOY / STARGATE_COMMAND / LIQUID_GLASS / M3_EXPRESSIVE — but
// the three tables and the header mark are `when` switches, so
// they are authored whole: the pre-existing arms (LCARS,
// BOTTOM_TERMINAL, LEFT_RAIL, BOTTOM_EDITORIAL and the `else`
// default) were never on iOS either — the live
// `PresetGroupHeaderStrip` renders one fixed 10x10 marker for every
// chrome — and they are the context the 4 new arms sit in. See
// LANDING-NOTE §2 / D349-1.
//
// iOS PARAMETERS (translation, never a copy of Android code):
// - dp == pt for layout (1:1); `RoundedCornerShape(999.dp)` is a
//   pill, rendered as a `Capsule` — never a 999 pt radius.
// - Android `Shape` has no SwiftUI value twin, so the tables
//   return `SettingsShape` (rectangle / rounded / pill) and views
//   apply it with `clipToSettingsShape(_:)`.
// - `PresetGroupHeaderStrip` itself stays in `AppearanceViews.swift`;
//   this file supplies only its mark model (`headerMark(for:)`)
//   and the patch in this directory wires it in. The strip's
//   preview swatches are clipped with `badgeShape`, as on Android.
// - No chat-bar geometry lives here. The V-910.1 correction from
//   cycle 348 (LCARS chat-bar inputShape 20/10/20/10, feed
//   16/8/8/8) is untouched by this piece and is NOT redefined:
//   the staged `WorldChatBarGeometry.swift` (cycle 348) already
//   carries the source values. Do not regress it.
// - No movement, no dispatch, no `setMovement`: this piece touches
//   no input path. Forward/back behaviour is unchanged — there is
//   none on iOS to change (see LANDING-NOTE §5).
//
// SOURCE PINS (fresh this leg, gh.py reads only):
// - `SettingsThemeStyle.kt` blob `28b87d21bab361ff6e01efa1bed129aa6962ecb1`
//   (17,688 B, 418 lines; git-blob SHA recomputed locally, match).
//   Diff `cea65f1a...a60b1d1c`: +30/−11 in this file (the brief's
//   "+41 lines" counts the four sites' added lines with context;
//   the compare is authoritative).
// - `LayoutPacks.kt` blob `3d6acd3799498e0a8359a0214f93708bdc496a80`
//   (14,447 B): cornerSmall POLISHED 10, TERMINAL 2, LCARS 12,
//   METRO 0, RULE_RAIL 4, PRESS 0, ORBITAL 14, COMPACT 6,
//   PIP_BOY 2, STARGATE 4, LIQUID_GLASS 16, M3_EXPRESSIVE 12 —
//   matching live iOS `Theme.swift` exactly.
// - `SettingsThemeStyleTest.kt` blob `e2a1a10a00883fa0959ff12e0da9e76ae27a2c18`
//   (3,608 B, 78 lines): the trunk test asserts `listSpacing >= 8`
//   for every pack; the XCTest file mirrors that floor plus the
//   exact per-pack tables.

import SwiftUI

/// The Android `Shape` the style tables return, as a pure value.
/// `pill` is `RoundedCornerShape(999.dp)` — a capsule, never a
/// 999 pt corner radius.
enum SettingsShape: Equatable {
    case rectangle
    case rounded(CGFloat)
    case pill
}

/// The accent mark at the head of a preset-group header strip —
/// the Android `PresetGroupHeaderStrip` `when (layout.navChrome)`
/// arms, as pure values. The `else` arm is a 10 pt square clipped
/// to the pack's `badgeShape`.
enum PresetGroupHeaderMark: Equatable {
    /// LCARS: 22x10 pill bar.
    case pillBar(width: CGFloat, height: CGFloat)
    /// BOTTOM_TERMINAL "::" / PIP_BOY "[::]" — monospace label text.
    case text(String)
    /// STARGATE_COMMAND: 14x6 bar with a 2 pt radius.
    case roundedBar(width: CGFloat, height: CGFloat, cornerRadius: CGFloat)
    /// LEFT_RAIL / BOTTOM_EDITORIAL: 3x16 vertical bar.
    case verticalBar(width: CGFloat, height: CGFloat)
    /// All other chromes: 10 pt square clipped to `badgeShape`.
    case shapedSquare(size: CGFloat, shape: SettingsShape)
}

// Exhaustiveness (s1103): NavChrome has 17 cases; the 5 classic-skin
// chromes (winamp/win95/frutiger/psp/macAqua, cycle 370) take the
// rectangle/glossy arms matching their cornerSmall + spacingUnit,
// headerMark else-arm shapedSquare. Android HEAD delegates these
// tables to LookResolver (look.card) — full migration is queued;
// this keeps the navChrome tables compiling meanwhile.
/// The Android `SettingsThemeStyle` object: list spacing, button
/// shape, badge shape, and the preset-group header-strip mark.
/// Pure functions of `LayoutPack` — no view state, no environment.
enum SettingsThemeStyle {
    /// `SettingsThemeStyle.listSpacing` — `SettingsThemeStyle.kt:86`.
    /// 4-new-pack arms: PIP_BOY 10, STARGATE_COMMAND 12,
    /// LIQUID_GLASS + M3_EXPRESSIVE 14.
    static func listSpacing(_ layout: LayoutPack) -> CGFloat {
        switch layout.navChrome {
        case .compactDock, .bottomTerminal, .pipBoy,
             .winampClassic, .win95Classic, .brutalist, .cyberpunk:
            return 10
        case .lcarsSplitFrame, .stargateCommand:
            return 12
        case .bottomDock, .bottomEditorial, .topPivot,
             .liquidGlass, .m3Expressive, .frutigerAero,
             .pspXmb, .macAqua, .skeuomorph:
            return 14
        case .leftRail, .orbitalHud, .swissGrid:
            return 12
        }
    }

    /// `SettingsThemeStyle.buttonShape` — `SettingsThemeStyle.kt:95`.
    /// 4-new-pack arms: PIP_BOY 2, STARGATE_COMMAND 4,
    /// LIQUID_GLASS + M3_EXPRESSIVE pill.
    static func buttonShape(_ layout: LayoutPack) -> SettingsShape {
        switch layout.navChrome {
        case .topPivot, .winampClassic, .win95Classic, .swissGrid, .brutalist:
            return .rectangle
        case .bottomTerminal, .pipBoy, .cyberpunk:
            return .rounded(2)
        case .bottomEditorial:
            return .rounded(2)
        case .leftRail, .stargateCommand:
            return .rounded(4)
        case .compactDock:
            return .rounded(8)
        case .lcarsSplitFrame, .orbitalHud, .liquidGlass, .m3Expressive,
             .frutigerAero, .macAqua:
            return .pill
        case .pspXmb, .skeuomorph:
            return .rounded(layout.cornerSmall)
        case .bottomDock:
            // `RoundedCornerShape(layout.cornerSmall)` — POLISHED is 10.
            return .rounded(layout.cornerSmall)
        }
    }

    /// `SettingsThemeStyle.badgeShape` — `SettingsThemeStyle.kt:109`.
    /// 4-new-pack arms: PIP_BOY 2, STARGATE_COMMAND 4,
    /// LIQUID_GLASS + M3_EXPRESSIVE pill.
    static func badgeShape(_ layout: LayoutPack) -> SettingsShape {
        switch layout.navChrome {
        case .topPivot, .winampClassic, .win95Classic, .swissGrid, .brutalist:
            return .rectangle
        case .bottomTerminal, .bottomEditorial, .pipBoy, .cyberpunk:
            return .rounded(2)
        case .leftRail, .stargateCommand, .skeuomorph:
            return .rounded(4)
        case .compactDock:
            return .rounded(6)
        case .lcarsSplitFrame, .orbitalHud, .bottomDock,
             .liquidGlass, .m3Expressive, .frutigerAero,
             .pspXmb, .macAqua:
            return .pill
        }
    }

    /// The `PresetGroupHeaderStrip` marker —
    /// `SettingsThemeStyle.kt:320-350`. 4-new-pack arms: PIP_BOY
    /// "[::]" text, STARGATE_COMMAND 14x6 rounded-2 bar. The
    /// pre-existing arms are ported whole with them (D349-1):
    /// LCARS 22x10 pill, BOTTOM_TERMINAL "::", LEFT_RAIL /
    /// BOTTOM_EDITORIAL 3x16 bar, else 10 pt square in `badgeShape`.
    static func headerMark(for layout: LayoutPack) -> PresetGroupHeaderMark {
        switch layout.navChrome {
        case .lcarsSplitFrame:
            return .pillBar(width: 22, height: 10)
        case .bottomTerminal:
            return .text("::")
        case .pipBoy:
            return .text("[::]")
        case .stargateCommand:
            return .roundedBar(width: 14, height: 6, cornerRadius: 2)
        case .leftRail, .bottomEditorial, .swissGrid:
            return .verticalBar(width: 3, height: 16)
        case .bottomDock, .topPivot, .compactDock,
             .orbitalHud, .liquidGlass, .m3Expressive,
             .winampClassic, .win95Classic, .frutigerAero,
             .pspXmb, .macAqua, .brutalist, .skeuomorph, .cyberpunk:
            return .shapedSquare(size: 10, shape: badgeShape(layout))
        }
    }
}

extension SettingsShape {
    /// The corner radius a `RoundedRectangle` needs to render this
    /// shape at the given height: rectangle 0, `rounded` its radius,
    /// `pill` half the height (a capsule at this size). Used where
    /// the trunk clips with the shape AND strokes it — the Android
    /// `.border(…, shape)` draws inside, so the swatch overlay
    /// needs a radius, not a clip.
    func cornerRadius(forHeight height: CGFloat) -> CGFloat {
        switch self {
        case .rectangle: return 0
        case .rounded(let radius): return radius
        case .pill: return height / 2
        }
    }
}

extension View {
    /// Applies a `SettingsShape` as a clip — the SwiftUI rendering
    /// of an Android `Shape` table value. Rectangle clips square,
    /// `rounded` clips to that radius, `pill` clips to a capsule.
    @ViewBuilder
    func clipToSettingsShape(_ shape: SettingsShape) -> some View {
        switch shape {
        case .rectangle:
            self.clipShape(Rectangle())
        case .rounded(let radius):
            self.clipShape(RoundedRectangle(cornerRadius: radius))
        case .pill:
            self.clipShape(Capsule())
        }
    }
}

/// Android `CornerProfile` (LayoutPacks.kt:78-82): the corner
/// geometry profile from linkpoint-design layout-schema.v3.
/// iOS `LayoutPack` carries no cornerProfile field, so the
/// canonical per-pack values (GeneratedCanonicalLayoutPacks.kt
/// at Android d99a63bb) resolve by canonical pack key, the
/// same pattern as DensityTokenPolicy. Unknown keys take the
/// Android field default, ROUNDED (LayoutPacks.kt:181).
enum CornerProfile: String, Equatable {
    case sharp
    case rounded
    case pilled

    static func forLayoutKey(_ key: String) -> CornerProfile {
        let canonical =
            SemanticLookPrimitivesPolicy.resolveCanonicalKey(key) ?? key
        switch canonical {
        case "lcars", "orbital":
            return .pilled
        case "terminal", "pipboy", "win95", "swiss", "brutalist",
             "metro", "rule_rail", "press", "cyberpunk", "stargate",
             "winamp":
            return .sharp
        default:
            return .rounded
        }
    }
}

/// The Android `Shape` `LookResolver.buttonShapeFor` returns,
/// as a pure value. Separate from `SettingsShape` because the
/// semantic table also yields a chamfer cut corner, which the
/// settings tables never produce. `pill` is
/// `RoundedCornerShape(999.dp)` — a capsule.
enum SemanticButtonShape: Equatable {
    case rectangle
    case rounded(CGFloat)
    case cut(CGFloat)
    case pill
}

/// Android `LookResolver.buttonShapeFor` (LookResolver.kt:
/// 175-199 at d99a63bb): the semantic button shape from the
/// pack's card style, not its nav chrome. The SOFT arm is
/// Android 24849b84: pill only for Mac Aqua chrome or a
/// PILLED corner profile — a large cornerSmall alone no
/// longer pills (polished, cornerSmall 10 / ROUNDED, is a
/// 10 pt rounded button; orbital, PILLED, stays a pill).
/// Host adoption (replacing the navChrome table above) is
/// queued; this policy is the migration target named in the
/// exhaustiveness note at the top of this file.
enum SemanticButtonShapePolicy {
    static func buttonShape(
        card: CardStyle,
        navChrome: NavChrome,
        cornerSmall: CGFloat,
        cornerMedium: CGFloat,
        cornerProfile: CornerProfile
    ) -> SemanticButtonShape {
        let small = sanitised(cornerSmall)
        switch card {
        case .flat:
            return .rectangle
        case .cap, .tonal:
            return .pill
        case .chamfer:
            return .cut(max(small, 4))
        case .box, .crt, .rule, .quiet:
            return small == 0 ? .rectangle : .rounded(small)
        case .bevel:
            // isSharpBevel (LookResolver.kt:95): bevel card
            // with a zero small or medium corner.
            let sharpBevel = small == 0 || sanitised(cornerMedium) == 0
            return sharpBevel ? .rectangle : .rounded(max(small, 8))
        case .gloss:
            return navChrome == .frutigerAero
                ? .rounded(small) : .pill
        case .frosted:
            return .rounded(max(small, 10))
        case .soft:
            return navChrome == .macAqua || cornerProfile == .pilled
                ? .pill : .rounded(max(small, 8))
        }
    }

    static func buttonShape(for layout: LayoutPack) -> SemanticButtonShape {
        buttonShape(
            card: layout.semanticLook.card,
            navChrome: layout.navChrome,
            cornerSmall: layout.cornerSmall,
            cornerMedium: layout.cornerMedium,
            cornerProfile: CornerProfile.forLayoutKey(layout.key))
    }

    private static func sanitised(_ value: CGFloat) -> CGFloat {
        value.isFinite ? max(value, 0) : 0
    }
}

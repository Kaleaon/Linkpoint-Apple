// FeaturedDesignCombo.swift — Mirror cycle 356 (STAGED, not landed)
//
// The Android `FeaturedDesignCombo` table + `FeaturedDesignCombosStrip`
// (`LayoutPacks.kt:279-286,346-351` + `AppearancePicker.kt:180-186,
// 234-240,355-418`, blob `3d6acd37…` / `5e08c1e3…` at Android
// `d7557524`, commit `a60b1d1c`, v2.0.0.106) as SwiftUI: the six
// one-tap curated design combos (layout pack × colour pack), in
// catalogue order. iOS had NO combo table at all (cycle-355
// finding 3) — palettes + packs were mirrored in cycle 337, the
// combo table never was. This leg authors it.
//
// iOS PARAMETERS (translation, never a copy of Android code):
// - dp == pt for layout (1:1). The strip is a SwiftUI view in the
//   `AppearanceView` sheet (NavigationStack + ScrollView), not a
//   ModalBottomSheet; touch-first, single-window phone/tablet.
// - The chip shape and the title casing follow the ACTIVE layout
//   (the trunk strip's `LocalLinkpointLayout.current`), NOT the
//   combo's own layout (`AppearancePicker.kt:362,412`):
//   shape = `SettingsThemeStyle.buttonShape(activeLayout)`
//   (staged-349, lands before this leg), title =
//   `formatTitle` rule (uppercase iff the active layout
//   uppercases headers — `SettingsThemeStyle.kt:83-84`, inlined
//   here as `comboTitle`, same as the 350 card's `previewTitle`;
//   D350-2: if `formatTitle` is ever ported, both should call it).
// - Selected styling follows the live iOS tile idiom
//   (`PaletteRow` / `LayoutPackTile` in `AppearanceViews.swift`):
//   selected bg `primaryContainer` α0.30 with a 2 pt primary
//   border, unselected `surfaceContainerLow` with a 1 pt
//   `outlineVariant` border — the trunk's 0.65 / 1.5 dp values
//   are translated to the sheet's established selected-row
//   values, not copied raw.
// - Swatch dots are the trunk's three tokens (`bg`, `pri`, `sec`
//   — `AppearancePicker.kt:399-408`), 10 pt, from the combo's
//   palette via `PaletteDef.color(_:)`.
// - Gated haptic on tap: performs `.selection` feedback via
//   `.gatedSensoryFeedback`, respecting `@Environment(\.hapticsEnabled)`
//   (Graphics & Quality → Haptic feedback).
// - The strip mounts between the live preview card (staged-350)
//   and the "Layout pack" header — the trunk order
//   (`AppearancePicker.kt:175-193`): card, combos strip,
//   divider, layout section. See `AppearanceViews.swift.patch`
//   in this directory; it anchors on the 350-applied file, so
//   350 MUST land before 356.
// - A combo tap applies layout THEN palette through the
//   existing bridge path (`bridge.setLayout` /
//   `bridge.setPalette` — `SessionBridge.swift:8293-8303`),
//   exactly the trunk `onSelectCombo` order
//   (`AppearancePicker.kt:183-186`). No new apply path.
//   `setLayout` / `setPalette` persist per account (or hold
//   pending pre-login), the same as tapping a layout tile then
//   a palette row. No joystick state is touched anywhere on
//   this path: the NEUTRAL-reset rule (staged-347
//   `SessionBridge.setMovementControlStyle`, cycle-348 §5) does
//   NOT fire here, and per that rule a chrome switch must NOT
//   add a joystick reset — none is added.
// - No movement, no dispatch, no `setMovement`: this piece
//   touches no input path. Forward/back behaviour is
//   unchanged — there is none on iOS to change. V-910.1 is
//   held: no chat-bar geometry is defined or touched here;
//   the staged `WorldChatBarGeometry.swift` (cycle 348) still
//   carries the source values. Do not regress it.
//
// NAMESPACE TRAP (pinned from source, not assumed):
// `liquid_glass` is BOTH a layout-pack key (`LayoutPacks.kt:239`)
// and a palette key (`Palettes.kt:48`) — separate tables, separate
// lookups (`LayoutPacks.byKey` vs `Palettes.byKey`). `pipboy` is a
// pack key; the combo palettes are `pipboy_green` / `pipboy_amber`.
// The vectors + XCTest cases assert the namespaces stay separate.
//
// FALLBACK (pinned from source — Android has NO combo fallback):
// the trunk has no combo-by-id lookup at all — the strip iterates
// `FEATURED_COMBOS` directly, so an unknown combo id can never be
// emitted by the UI. `combo(withId:)` therefore returns `nil` for
// an unknown id and the caller applies nothing (no silent wrong
// combo). The component keys DO have trunk fallbacks, mirrored
// verbatim on iOS: unknown layout key → `LayoutPacks.default`
// (POLISHED — `LayoutPacks.kt:276,288`); unknown palette key →
// the first palette (`ink` — `Palettes.kt:61`). All twelve combos
// resolve, so neither fallback fires for the table itself.
//
// SOURCE PINS (fresh this leg, gh_fetch.py --blob reads):
// - `LayoutPacks.kt` blob `3d6acd3799498e0a8359a0214f93708bdc496a80`
//   (14,455 B; git-blob SHA recomputed locally, MATCH).
// - `Palettes.kt` blob `7c14e8c395e95dce156e04ff30721f8f3140a6f2`
//   (31,927 B; git-blob SHA recomputed locally, MATCH).
// - `AppearancePicker.kt` blob
//   `5e08c1e3db9d14006bd766f0f0c3ff9b43d85c47` (42,958 B; MATCH).
// - `SettingsThemeStyle.kt` blob
//   `28b87d21bab361ff6e01efa1bed129aa6962ecb1` (17,688 B; MATCH).

import SwiftUI

/// One curated design combo — the Android `FeaturedDesignCombo`
/// data class (`LayoutPacks.kt:346-351`): id + label + layout-pack
/// key + palette key, in that field order.
struct FeaturedDesignCombo: Equatable, Identifiable {
    var id: String
    var label: String
    var layoutKey: String
    var paletteKey: String
}

/// The twelve featured combos — the Android `FEATURED_COMBOS` table
/// (`LayoutPacks.kt:384-398` @ 853f4c00), same order, same ids, same labels,
/// same keys, verbatim.
enum FeaturedDesignCombos {
    static let all: [FeaturedDesignCombo] = [
        FeaturedDesignCombo(
            id: "liquid_glass_light", label: "Liquid Glass",
            layoutKey: "liquid_glass", paletteKey: "liquid_glass"
        ),
        FeaturedDesignCombo(
            id: "pipboy_3000", label: "Pip-Boy 3000",
            layoutKey: "pipboy", paletteKey: "pipboy_green"
        ),
        FeaturedDesignCombo(
            id: "mojave_amber", label: "Mojave Amber",
            layoutKey: "pipboy", paletteKey: "pipboy_amber"
        ),
        FeaturedDesignCombo(
            id: "metro_zune_hd", label: "Zune Metro",
            layoutKey: "metro", paletteKey: "metro_zune"
        ),
        FeaturedDesignCombo(
            id: "winamp_classic_combo", label: "Winamp 2.x",
            layoutKey: "winamp", paletteKey: "winamp_classic"
        ),
        FeaturedDesignCombo(
            id: "win95_desktop", label: "Windows 95",
            layoutKey: "win95", paletteKey: "win95_classic"
        ),
        FeaturedDesignCombo(
            id: "frutiger_aero_glass", label: "Frutiger Aero",
            layoutKey: "frutiger_aero", paletteKey: "aero_aurora"
        ),
        FeaturedDesignCombo(
            id: "psp_xmb_wave", label: "PSP XMB",
            layoutKey: "psp_xmb", paletteKey: "xmb_wave"
        ),
        FeaturedDesignCombo(
            id: "mac_aqua_gel", label: "Mac OS Aqua",
            layoutKey: "mac_aqua", paletteKey: "aqua_pinstripe"
        ),
        FeaturedDesignCombo(
            id: "stargate_atlantis", label: "Stargate Atlantis",
            layoutKey: "stargate", paletteKey: "stargate_atlantis"
        ),
        FeaturedDesignCombo(
            id: "m3_expressive_dark", label: "M3 Expressive", // linkpoint-copy-opt-out: Material 3 Expressive design system product name
            layoutKey: "m3_expressive", paletteKey: "material_design_dark"
        ),
        FeaturedDesignCombo(
            id: "lcars_tng", label: "LCARS TNG",
            layoutKey: "lcars", paletteKey: "lcars_tng"
        ),
    ]

    /// Lookup by combo id. The trunk has no such lookup (the strip
    /// iterates the table), so an unknown id returns `nil` and the
    /// caller applies nothing — never a silent wrong combo.
    static func combo(withId id: String) -> FeaturedDesignCombo? {
        all.first { $0.id == id }
    }

    /// The trunk `SettingsThemeStyle.formatTitle` rule for a combo
    /// label (`SettingsThemeStyle.kt:83-84`), against the ACTIVE
    /// layout: uppercase iff the active layout uppercases headers.
    /// (D350-2: `formatTitle` itself is still not ported to iOS;
    /// same inline rule as the 350 card's `previewTitle`.)
    static func comboTitle(_ combo: FeaturedDesignCombo, activeLayout: LayoutPack) -> String {
        activeLayout.uppercaseHeaders ? combo.label.uppercased() : combo.label
    }

    /// The trunk strip's selection rule
    /// (`AppearancePicker.kt:377`): selected iff BOTH the layout
    /// and the palette match the combo's pair.
    static func isSelected(
        _ combo: FeaturedDesignCombo,
        currentLayoutKey: String,
        currentPaletteKey: String
    ) -> Bool {
        currentLayoutKey == combo.layoutKey && currentPaletteKey == combo.paletteKey
    }

    /// The three swatch tokens the trunk chip draws from the combo
    /// palette (`AppearancePicker.kt:399-408`).
    static let chipSwatchTokens = ["bg", "pri", "sec"]
}

/// The featured-combos strip — the Android
/// `FeaturedDesignCombosStrip` (`AppearancePicker.kt:355-418`) in
/// iOS parameters: a "Featured Design Combos" section title over a
/// horizontally scrolling row of combo chips. Mounted in
/// `AppearanceView` between the live preview card and the "Layout
/// pack" header (see `AppearanceViews.swift.patch`).
struct FeaturedDesignCombosStrip: View {
    var currentLayoutKey: String
    var currentPaletteKey: String
    var onSelectCombo: (FeaturedDesignCombo) -> Void

    @Environment(\.linkpointTheme) private var theme

    /// The active layout — the trunk strip reads
    /// `LocalLinkpointLayout.current` for the chip shape and the
    /// title rule, NOT the combo's own layout.
    private var activeLayout: LayoutPack { LayoutPacks.byKey(currentLayoutKey) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            #if canImport(UIKit)
                AccessibleSectionHeader(
                    "Featured Design Combos",
                    level: .h2,
                    useThemeHeaderCasing: true,
                    font: .subheadline,
                    fontWeight: .semibold,
                    foregroundColor: theme.scheme.primary.color
                )
            #else
                Text(theme.header("Featured Design Combos"))
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.scheme.primary.color)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityHeading(.h2)
            #endif
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FeaturedDesignCombos.all) { combo in
                        FeaturedDesignComboChip(
                            combo: combo,
                            activeLayout: activeLayout,
                            selected: FeaturedDesignCombos.isSelected(
                                combo,
                                currentLayoutKey: currentLayoutKey,
                                currentPaletteKey: currentPaletteKey
                            ),
                            onTap: { onSelectCombo(combo) }
                        )
                    }
                }
            }
            .accessibilityIdentifier("appearance_featured_combos")
        }
    }
}

/// One combo chip — the trunk strip's `Surface` + row
/// (`AppearancePicker.kt:378-418`): the combo palette's three
/// swatch dots + the (active-layout-cased) label, 48 pt minimum
/// height, shape from the active layout's button shape.
private struct FeaturedDesignComboChip: View {
    var combo: FeaturedDesignCombo
    var activeLayout: LayoutPack
    var selected: Bool
    var onTap: () -> Void

    @Environment(\.linkpointTheme) private var theme
    @State private var tapHapticCount = 0

    /// The combo's palette — resolved through `Palettes.byKey`,
    /// so an unknown key falls back to the first palette (`ink`),
    /// the trunk rule (`Palettes.kt:61`). All twelve combos resolve.
    private var comboPalette: PaletteDef { Palettes.byKey(combo.paletteKey) }

    private var shape: SettingsShape { SettingsThemeStyle.buttonShape(activeLayout) }

    var body: some View {
        Button {
            tapHapticCount += 1
            onTap()
        } label: {
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(FeaturedDesignCombos.chipSwatchTokens, id: \.self) { token in
                        RoundedRectangle(cornerRadius: 3) // linkpoint-theme-opt-out: theme preview swatch
                            .fill(comboPalette.color(token).color)
                            .frame(width: 10, height: 10)
                            .overlay {
                                RoundedRectangle(cornerRadius: 3) // linkpoint-theme-opt-out: theme preview swatch
                                    .stroke(theme.scheme.outlineVariant.color, lineWidth: 0.5)
                            }
                    }
                }
                Text(FeaturedDesignCombos.comboTitle(combo, activeLayout: activeLayout))
                    .linkpointFont(.subheadline)
                    .fontWeight(selected ? .bold : .medium)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(minHeight: 48)
            .background(
                selected
                    ? theme.scheme.primaryContainer.color.opacity(0.30)
                    : theme.scheme.surfaceContainerLow.color
            )
            .clipToSettingsShape(shape)
            .overlay {
                chipBorder
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("featured_combo_\(combo.id)")
        .gatedSensoryFeedback(.selection, trigger: tapHapticCount)
    }

    /// The chip border, drawn in the chip's own shape — the trunk
    /// `.border(…, shape)` (`AppearancePicker.kt:382-385`), same
    /// switch the 350 card's badge uses: 2 pt primary when
    /// selected, 1 pt outline variant otherwise.
    @ViewBuilder
    private var chipBorder: some View {
        let color = selected
            ? theme.scheme.primary.color
            : theme.scheme.outlineVariant.color
        let width: CGFloat = selected ? 2 : 1
        switch shape {
        case .rectangle:
            Rectangle().stroke(color, lineWidth: width)
        case .rounded(let radius):
            RoundedRectangle(cornerRadius: radius).stroke(color, lineWidth: width)
        case .pill:
            Capsule().stroke(color, lineWidth: width)
        }
    }
}

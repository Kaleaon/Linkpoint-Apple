// AppearancePreview.swift — Mirror cycle 350 (STAGED, not landed)
//
// The Android `LiveDesignPreviewCard` (`AppearancePicker.kt:273-356`,
// blob `5e08c1e3…` at Android `d7557524`, commit `a60b1d1c`,
// v2.0.0.106) as SwiftUI: the live card showing the currently
// selected Layout Pack × Colour Pack, with the 72x48 wireframe
// preview, the chrome-formatted title, the pack subtitle, and the
// palette-family + status badges. This leg (R2) is the second bounded
// piece of the §1c remainder (R1 SettingsThemeStyle staged cycle
// 349; R3 PeopleScreens, R4 MoreScreens, R5 DesignPackShells + Root
// dispatch + CRT riders follow).
//
// iOS PARAMETERS (translation, never a copy of Android code):
// - dp == pt for layout (1:1). The card is a SwiftUI view in the
//   `AppearanceView` sheet (NavigationStack + ScrollView), not a
//   ModalBottomSheet; touch-first, single-window phone/tablet.
// - `MaterialTheme.shapes.medium` is the pack `cornerMedium`
//   (the same mapping `LayoutPackTile` already uses).
// - `SettingsThemeStyle.formatTitle` does not exist on iOS (R1
//   staged only the tables + header mark), so the title rule is
//   inlined here as `previewTitle`: uppercase iff
//   `layout.uppercaseHeaders` — the trunk rule
//   (`SettingsThemeStyle.kt:83-84`). If a later leg ports
//   `formatTitle` to `SettingsThemeStyle`, this card should call
//   it instead (D350-2, optional follow-up, not required).
// - The badge is the Android `SettingsAccentBadge`
//   (`SettingsThemeStyle.kt:189-216`) translated with the iOS
//   `ColorContrast` helpers (`blend` / `ensureMinContrast`, both
//   present in `Theme.swift`): bg blends `surfaceContainerHigh`
//   toward the accent by 0.24, fg is contrast-enforced to WCAG AA,
//   border 1 pt accent α0.55 except TOP_PIVOT, shape from the
//   staged-349 `SettingsThemeStyle.badgeShape` (cycle 349 lands
//   before this leg, so the symbol resolves at landing).
// - CRT (D350-1, R5 rider): the card takes `crtEffectsEnabled`
//   only for the PIP_BOY badge ("CRT ON" / "CRT OFF"). There is
//   no `CrtScanlineOverlay` on iOS and no `crtEffectsEnabled` host
//   pref (s904 Q3, still open), so the overlay mount Android does
//   (`AppearancePicker.kt:348-353`) is NOT included here — the
//   mount site passes `false` until R5 lands the CRT pref. The
//   badge then truthfully reads "CRT OFF".
// - No movement, no dispatch, no `setMovement`: this piece touches
//   no input path. Forward/back behaviour is unchanged — there is
//   none on iOS to change (see LANDING-NOTE §5). V-910.1 is held:
//   no chat-bar geometry is defined or touched here.
// - No chat-bar geometry lives here. The V-910.1 correction from
//   cycle 348 (LCARS chat-bar inputShape 20/10/20/10, feed
//   16/8/8/8) is untouched by this piece and is NOT redefined:
//   the staged `WorldChatBarGeometry.swift` (cycle 348) already
//   carries the source values. Do not regress it.
//
// SOURCE PINS (fresh this leg, gh.py reads only):
// - `AppearancePicker.kt` blob
//   `5e08c1e3db9d14006bd766f0f0c3ff9b43d85c47` (42,958 B, 954
//   lines; git-blob SHA recomputed locally, match). Diff
//   `cea65f1a...a60b1d1c`: +279/−5 in this file (the compare is
//   authoritative).
// - `LayoutWireframePreview` arms reconciled against the same blob
//   in `AppearanceViews.swift.patch` (this directory): V-907.2
//   (four approximation deltas) and V-907.3 (frame-radius table)
//   are closed by that patch, not by this file.

import SwiftUI

/// Layout-pack tile chrome (session 1769). Android
/// `LayoutPackTile` (AppearancePicker.kt:2009-2098, read
/// live @5b5ac291) does NOT tint a tile by its own pack's
/// surface/preview chrome -- that per-pack material is
/// the live preview card's (cycle 921). The tile follows
/// the ACTIVE look: selected tiles take the subtle
/// primary container tint, unselected tiles sit on
/// `surfaceContainerLow` (Android's LCARS branch resolves
/// to the same slot), and the border is 2pt selected,
/// 0.5pt under an active top-pivot (Metro) layout, else
/// the active pack's border width floored at 1.
enum LayoutPackTileChromePolicy {
    static func borderWidth(
        selected: Bool, activeLayout: LayoutPack
    ) -> CGFloat {
        if selected { return 2 }
        if activeLayout.navChrome == .topPivot { return 0.5 }
        return max(activeLayout.borderWidth, 1)
    }

    /// The selected tile's container tint, or nil when
    /// unselected (caller falls back to surfaceContainerLow).
    static func selectedContainerTint(
        selected: Bool, scheme: LinkpointScheme
    ) -> SubtleContainerTint? {
        selected ? scheme.subtleContainerTint(tone: .primary) : nil
    }
}

/// The live Layout Pack × Colour Pack preview card — the Android
/// `LiveDesignPreviewCard`, in iOS parameters. Mounted first in the
/// appearance sheet, above the layout-pack section (see the mount
/// hunk in `AppearanceViews.swift.patch`).
struct LiveDesignPreviewCard: View {
    var layout: LayoutPack
    var palette: PaletteDef
    var crtEffectsEnabled: Bool = CrtEffectsPreference.shared.isEnabled

    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.accessibilityReduceTransparency)
    private var reduceTransparency

    private var isPipBoy: Bool { layout.navChrome == .pipBoy }

    /// The card title — `SettingsThemeStyle.formatTitle` applied
    /// to the trunk's PIP_BOY-bracketed form
    /// (`AppearancePicker.kt:313-317`): `"[ <layout> · <palette> ]"`
    /// for PIP_BOY, `"<layout> · <palette>"` otherwise, uppercased
    /// iff `layout.uppercaseHeaders`.
    static func previewTitle(layout: LayoutPack, palette: PaletteDef) -> String {
        let raw = layout.navChrome == .pipBoy
            ? "[ \(layout.name) · \(palette.name) ]"
            : "\(layout.name) · \(palette.name)"
        return layout.uppercaseHeaders ? raw.uppercased() : raw
    }

    /// The card border width — `activeLayout.borderWidth`
    /// coerced to at least 1 (`AppearancePicker.kt:288`).
    static func cardBorderWidth(layout: LayoutPack) -> CGFloat {
        max(layout.borderWidth, 1)
    }

    /// Mirror cycle 1139 bevel preview-card host plan
    /// (Android 348f248f, policy s2054), completed
    /// s2057: only the skeuomorph tactile preview
    /// chrome bevels (raised, rimless, cornerMedium).
    /// Android AppearancePicker gates cardElevation
    /// (tonal + shadow) to skeuomorph/stargate/
    /// cyberpunk preview chromes, else 0; the value
    /// is previewLook.cardElevation =
    /// resolveCardShadowElevation: skeuomorph BEVEL
    /// non-sharp 2 (sharp 0), cyberpunk/stargate
    /// CHAMFER 2 under ShadowPolicy.ELEVATED (both
    /// packs elevated; cyberpunk cornerMedium is 0
    /// and still elevates -- chamfer ignores corner).
    /// Other chromes keep no bevel and no shadow.
    /// Mirror cycle 1141 (Android ec13f6c4): under
    /// high contrast the preview card keeps its tonal
    /// surface but shadow elevation drops to 0 for
    /// every chrome (skeuomorph/stargate/cyberpunk
    /// alike), and the bevel sheen alphas zero via
    /// paletteAlphas(highContrast:) at the overlay.
    /// iOS parameters: theme.highContrast is the
    /// single HC source (no separate local flag);
    /// touch geometry, safe areas and the card
    /// border are untouched -- HC borders are
    /// carried by the theme, not the shadow.
    static func previewCardBevelPlan(
        layout: LayoutPack,
        highContrast: Bool = false
    ) -> SkeuomorphBevelEnabledPolicy.PreviewCardBevel {
        let chrome = SurfaceChromePolicy
            .previewCardChrome(forLayoutKey: layout.key)
        let elevated = SemanticLookPrimitivesPolicy
            .shadowPolicy(forKey: layout.key) == .elevated
        let elevation: Double
        switch chrome {
        case .skeuomorphTactile:
            elevation = layout.cornerMedium > 0 ? 2 : 0
        case .stargateCommand, .cyberpunkChamfer:
            elevation = elevated ? 2 : 0
        default:
            elevation = 0
        }
        return SkeuomorphBevelEnabledPolicy
            .previewCardBevel(
                chrome: chrome,
                cornerMediumPt: Double(layout.cornerMedium),
                cardElevationPt: highContrast ? 0 : elevation
            )
    }

    /// Canonical layout keys shipped on iOS (Android
    /// `LayoutPacks.isCanonical`; the full canonical set also
    /// holds swiss/brutalist/skeuomorph/cyberpunk, not yet on iOS).
    static let canonicalLayoutKeys: Set<String> = [
        "terminal", "pipboy", "lcars", "metro", "frutiger_aero",
        "rule_rail", "press", "liquid_glass", "m3_expressive",
    ]

    static func isCanonicalLayout(_ layout: LayoutPack) -> Bool {
        canonicalLayoutKeys.contains(layout.key)
    }

    /// The badge texts, in render order: the palette-family badge,
    /// the Canonical badge for a canonical layout pack (Android
    /// `shell_appearance_canonical_badge`, mirror cycle 794), then
    /// the PIP_BOY-only CRT badge ("CRT ON" / "CRT OFF") or
    /// the Daylight / Dark badge for every other chrome
    /// (`AppearancePicker.kt:336-346`).
    static func badgeLabels(
        layout: LayoutPack,
        palette: PaletteDef,
        crtEffectsEnabled: Bool,
        locale: Locale = Locale(identifier: "en")
    ) -> [String] {
        var labels = [palette.family.label]
        if isCanonicalLayout(layout) {
            labels.append(L10n.Shell.Appearance.canonicalBadge.localized(in: locale))
        }
        if layout.navChrome == .pipBoy {
            labels.append(
                AppearanceStatusLabels(locale: locale)
                    .crtBadge(enabled: crtEffectsEnabled)
            )
        } else {
            labels.append(palette.light ? "Daylight"
                : AppearanceStatusLabels(locale: locale)
                .modeDark)
        }
        return labels
    }

    /// s1768 SurfaceTreatment/PreviewCardChrome caller
    /// wiring (cycle 921): frosted/gloss packs render
    /// the live preview over a translucent material;
    /// Reduce Transparency (and the theme glass switch,
    /// via translucentSurfaceStyle) resolves opaque.
    private var previewSurfaceStyle: AnyShapeStyle {
        if SurfaceChromePolicy.previewSurfaceIsTranslucent(
            forLayoutKey: layout.key,
            reduceTransparency: reduceTransparency
        ) {
            return theme.translucentSurfaceStyle(
                .regularMaterial,
                reduceTransparency: reduceTransparency
            )
        }
        return AnyShapeStyle(
            theme.scheme.surfaceContainer.color
        )
    }

    var body: some View {
        let borderWidth = Self.cardBorderWidth(layout: layout)
        let bevel = Self.previewCardBevelPlan(
            layout: layout, highContrast: theme.highContrast
        )
        HStack(spacing: 12) {
            // LayoutWireframePreview lives in AppearanceViews.swift, which
            // Package.swift excludes from the SwiftPM core target (it uses
            // SessionBridge). Guard the call so `swift test` on macOS
            // compiles this file; the Xcode iOS app (UIKit present) gets
            // the real preview. Same pattern as the other in-source
            // #if canImport(UIKit) guards noted in Package.swift.
            #if canImport(UIKit)
                LayoutWireframePreview(
                    chrome: layout.navChrome,
                    selected: true
                )
                .frame(width: 72, height: 48)
            #else
                Color.clear
                    .frame(width: 72, height: 48)
            #endif
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.previewTitle(layout: layout, palette: palette))
                    .linkpointFont(.subheadline)
                    .fontWeight(.bold)
                    .foregroundStyle(theme.scheme.primary.color)
                    .lineLimit(1)
                Text(layout.subtitle)
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    AppearancePreviewBadge(
                        text: palette.family.label,
                        accent: theme.scheme.secondary,
                        layout: layout
                    )
                    if Self.isCanonicalLayout(layout) {
                        AppearancePreviewBadge(
                            text: L10n.Shell.Appearance.canonicalBadge.localized(in: locale),
                            accent: theme.scheme.primary,
                            layout: layout
                        )
                    }
                    if isPipBoy {
                        AppearancePreviewBadge(
                            text: AppearanceStatusLabels(
                                locale: locale
                            )
                            .crtBadge(
                                enabled: crtEffectsEnabled
                            ),
                            accent: crtEffectsEnabled
                                ? theme.extra.ok
                                : theme.scheme.onSurfaceVariant,
                            layout: layout
                        )
                    } else {
                        AppearancePreviewBadge(
                            text: palette.light ? "Daylight"
                                : AppearanceStatusLabels(
                                    locale: locale
                                ).modeDark,
                            accent: theme.extra.info,
                            layout: layout
                        )
                    }
                }
            }
        }
        .padding(12)
        .background(
            previewSurfaceStyle,
            in: RoundedRectangle(cornerRadius: layout.cornerMedium)
        )
        .overlay {
            RoundedRectangle(cornerRadius: layout.cornerMedium)
                .stroke(theme.scheme.primary.color.opacity(0.65), lineWidth: borderWidth)
        }
        .overlay {
            if bevel.appliesBevel {
                SkeuomorphPreviewCardBevelOverlay(
                    cornerRadius: CGFloat(bevel.cornerRadiusPt),
                    isLight: palette.light,
                    highContrast: theme.highContrast
                )
            }
        }
        .shadow(
            color: .black.opacity(
                bevel.shadowElevationPt > 0 ? 0.18 : 0
            ),
            radius: CGFloat(bevel.shadowElevationPt),
            x: 0,
            y: bevel.shadowElevationPt > 0 ? 1 : 0
        )
        .accessibilityIdentifier("appearance_live_preview_card")
    }
}

/// Mirror cycle 1139: raised rimless tactile bevel
/// drawn over the skeuomorph preview card, using the
/// s2054 palette alphas verbatim (highlight sheen/arc
/// on top, shadow sheen/arc at the bottom, enabled
/// scale 1). Decorative only: hit testing and
/// VoiceOver pass through to the card, and the card
/// keeps its single-window touch geometry and safe
/// areas untouched.
private struct SkeuomorphPreviewCardBevelOverlay: View {
    var cornerRadius: CGFloat
    var isLight: Bool
    var highContrast: Bool = false

    var body: some View {
        let alphas = SkeuomorphBevelEnabledPolicy
            .paletteAlphas(
                isLight: isLight, raised: true, enabled: true,
                highContrast: highContrast
            )
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(
                    LinearGradient(
                        colors: [
                            LinkpointBevelTokens.highlight(opacity: alphas.topSheen),
                            LinkpointBevelTokens.shadow(
                                opacity: alphas.bottomSheen
                            ),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(
                    LinearGradient(
                        colors: [
                            LinkpointBevelTokens.highlight(opacity: alphas.topArc),
                            LinkpointBevelTokens.shadow(opacity: alphas.bottomArc),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The Android `SettingsAccentBadge` (`SettingsThemeStyle.kt:189-216`)
/// in iOS parameters: shape from the staged-349
/// `SettingsThemeStyle.badgeShape`, bg blends
/// `surfaceContainerHigh` toward the accent by 0.24, fg is
/// contrast-enforced to WCAG AA text, border 1 pt accent α0.55
/// except TOP_PIVOT (which has no border), label text semibold
/// with the pack's header letter-spacing rule.
private struct AppearancePreviewBadge: View {
    var text: String
    var accent: LinkpointRGB
    var layout: LayoutPack

    @Environment(\.linkpointTheme) private var theme

    private var shape: SettingsShape { SettingsThemeStyle.badgeShape(layout) }

    var body: some View {
        let bg = ColorContrast.blend(theme.scheme.surfaceContainerHigh, accent, fraction: 0.24)
        let fg = ColorContrast.ensureMinContrast(fg: accent, bg: bg)
        Text(layout.uppercaseHeaders ? text.uppercased() : text)
            .linkpointFont(.caption)
            .fontWeight(.semibold)
            .tracking(layout.uppercaseHeaders ? 0.9 : 0.2)
            .foregroundStyle(fg.color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(bg.color)
            .clipToSettingsShape(shape)
            .overlay {
                badgeBorder
            }
    }

    @ViewBuilder
    private var badgeBorder: some View {
        if layout.navChrome != .topPivot {
            switch shape {
            case .rectangle:
                Rectangle().stroke(accent.color.opacity(0.55), lineWidth: 1)
            case .rounded(let radius):
                RoundedRectangle(cornerRadius: radius)
                    .stroke(accent.color.opacity(0.55), lineWidth: 1)
            case .pill:
                Capsule().stroke(accent.color.opacity(0.55), lineWidth: 1)
            }
        }
    }
}

/// Appearance mode / CRT / glass status labels (Android
/// d5bbd617): localized in the in-app locale, English
/// degradation per field (blank/raw-key/placeholder
/// values fall back to the English string, so English
/// output is byte-identical). Paused/glass/note fields
/// are seam-ready: the iOS preview card has no
/// power-policy paused state or glass badge yet.
struct AppearanceStatusLabels {
    var modeLight = "Light"
    var modeDark = "Dark"
    var crtOn = "CRT On"
    var crtOff = "CRT Off"
    var badgeCrtOn = "CRT ON"
    var badgeCrtOff = "CRT OFF"
    var badgeCrtPaused = "CRT PAUSED"
    var badgeGlassOn = "GLASS ON"
    var badgeGlassOff = "GLASS OFF"
    var badgeGlassPaused = "GLASS PAUSED"
    var effectsPausedNote =
        "Paused while Battery Saver or thermal "
            + "protection is active"
    var paletteLightCd = "Light palette"
    var paletteDarkCd = "Dark palette"

    init() {}

    init(locale: Locale) {
        self.init()
        modeLight = Self.pick(
            L10n.Shell.Appearance.modeLight
                .localized(in: locale),
            key: "settings_appearance_mode_light",
            fallback: modeLight
        )
        modeDark = Self.pick(
            L10n.Shell.Appearance.modeDark
                .localized(in: locale),
            key: "settings_appearance_mode_dark",
            fallback: modeDark
        )
        crtOn = Self.pick(
            L10n.Shell.Appearance.crtOn
                .localized(in: locale),
            key: "settings_appearance_crt_on",
            fallback: crtOn
        )
        crtOff = Self.pick(
            L10n.Shell.Appearance.crtOff
                .localized(in: locale),
            key: "settings_appearance_crt_off",
            fallback: crtOff
        )
        badgeCrtOn = Self.pick(
            L10n.Shell.Appearance.badgeCrtOn
                .localized(in: locale),
            key: "settings_appearance_badge_crt_on",
            fallback: badgeCrtOn
        )
        badgeCrtOff = Self.pick(
            L10n.Shell.Appearance.badgeCrtOff
                .localized(in: locale),
            key: "settings_appearance_badge_crt_off",
            fallback: badgeCrtOff
        )
        badgeCrtPaused = Self.pick(
            L10n.Shell.Appearance.badgeCrtPaused
                .localized(in: locale),
            key: "settings_appearance_badge_crt_paused",
            fallback: badgeCrtPaused
        )
        badgeGlassOn = Self.pick(
            L10n.Shell.Appearance.badgeGlassOn
                .localized(in: locale),
            key: "settings_appearance_badge_glass_on",
            fallback: badgeGlassOn
        )
        badgeGlassOff = Self.pick(
            L10n.Shell.Appearance.badgeGlassOff
                .localized(in: locale),
            key: "settings_appearance_badge_glass_off",
            fallback: badgeGlassOff
        )
        badgeGlassPaused = Self.pick(
            L10n.Shell.Appearance.badgeGlassPaused
                .localized(in: locale),
            key: "settings_appearance_badge_glass_paused",
            fallback: badgeGlassPaused
        )
        effectsPausedNote = Self.pick(
            L10n.Shell.Appearance.effectsPausedNote
                .localized(in: locale),
            key: "settings_appearance_effects_paused_note",
            fallback: effectsPausedNote
        )
        paletteLightCd = Self.pick(
            L10n.Shell.Appearance.paletteLightCd
                .localized(in: locale),
            key: "settings_appearance_palette_light_cd",
            fallback: paletteLightCd
        )
        paletteDarkCd = Self.pick(
            L10n.Shell.Appearance.paletteDarkCd
                .localized(in: locale),
            key: "settings_appearance_palette_dark_cd",
            fallback: paletteDarkCd
        )
    }

    func mode(light: Bool) -> String {
        light ? modeLight : modeDark
    }

    func crtStatus(enabled: Bool) -> String {
        enabled ? crtOn : crtOff
    }

    // Android badge order: paused wins over on/off.
    func crtBadge(enabled: Bool, paused: Bool = false)
        -> String {
        if paused { return badgeCrtPaused }
        return enabled ? badgeCrtOn : badgeCrtOff
    }

    func glassBadge(enabled: Bool, paused: Bool = false)
        -> String {
        if paused { return badgeGlassPaused }
        return enabled ? badgeGlassOn : badgeGlassOff
    }

    func paletteContentDescription(light: Bool) -> String {
        light ? paletteLightCd : paletteDarkCd
    }

    private static func pick(
        _ value: String, key: String, fallback: String
    ) -> String {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != key,
              !trimmed.contains("%")
        else { return fallback }
        return trimmed
    }
}

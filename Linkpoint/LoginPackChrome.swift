// LoginPackChrome.swift — Mirror cycle 358 (STAGED, not landed)
//
// The login-screen pack header + form container + CRT mount from
// Android commit a60b1d1ce7477f1946cd67cc0c63a1fc678f0500
// ("feat(viewer): add new UI layout packs and movement
// preferences", v2.0.0.106), parent
// cea65f1af32c09f2a428309244150adcc2b96224. Android source pinned
// fresh this cycle: LoginScreen.kt blob
// 1c75ea8fae77a5dd0171a593657753d2eeff7c86 (56,521 B, 1,219
// lines), kept beside this file as LoginScreen-a60b1d1c.kt.
//
// The three Android regions, translated — never copied — into
// iOS parameters (touch input, single-window phone/tablet,
// safe areas; dp → pt 1:1):
//   1. HEADERS (+87, new :327) — `when (layout.navChrome)` with
//      4 arms. The 8 legacy chromes keep their existing header;
//      this file renders nothing for them (EmptyView).
//   2. CONTAINERS (+60, new :840) — `when (layout.navChrome)`
//      wrapping formContent in a per-pack Surface, inner
//      spacing 12. The legacy arm is a passthrough: the live iOS
//      form has no container surface today, and restyling legacy
//      is out of scope, so legacy renders the rows in a plain
//      VStack with the live outer spacing (16) and alignment
//      (.leading) — geometry identical to today. Android's
//      else-arm Surface (medium shape, surface colour) is
//      deliberately NOT applied to legacy on iOS.
//   3. CRT MOUNT (+3, new :1082) — `if (layout.navChrome ==
//      PIP_BOY) CrtScanlineOverlay(enabled = crtEnabled)`.
//      Pip-Boy ONLY, per the cycle-353 CRT reconciliation (one
//      rule, default TRUE at every layer, Pip-Boy only).
//
// NOT in scope: login button, MFA flow, checkboxes, footer,
// error handling — untouched. No behaviour change: headers /
// containers / CRT mount only.
//
// Compile dependencies (land before 358): staged-353
// `CrtScanlineOverlayView` + `CrtEffectsPreference` (this file
// takes `crtEnabled` as an explicit parameter — the D357-1
// precedent: the mount passes
// `CrtEffectsPreference.shared.isEnabled`, it does not read the
// environment, so no environment propagation is assumed at
// login); live `NavChrome` / `LayoutPack` / `LinkpointTheme`
// (Theme.swift). This file mounts nothing from
// staged-cycle351..357 and does NOT compile until 353 lands.
//
// ViewBuilder note (checked this cycle): the live LoginView
// outer VStack already carries 18 direct children and is
// proven green on Appetize (run 159), so the container's
// content builder carrying the same 17 form rows (grid picker
// → disclosure) is inside the proven envelope.
//
// STAGED ONLY — the s896 execution-risk flag is still
// unresolved (twenty-first consecutive flag-blocked iOS leg).
// No git commands, no pushes. Landing needs Joe's call, NOT
// re-asked. See LANDING-NOTE.md in this directory.

import SwiftUI

/// The pack-chrome arm a `NavChrome` selects. `legacy` covers
/// the eight chromes Android's header/container `when` leaves
/// to their existing treatment.
enum LoginPackChromeArm {
    case pipBoy
    case stargateCommand
    case liquidGlass
    case m3Expressive
    case legacy

    static func headerArm(for navChrome: NavChrome) -> LoginPackChromeArm {
        switch navChrome {
        case .pipBoy: return .pipBoy
        case .stargateCommand: return .stargateCommand
        case .liquidGlass: return .liquidGlass
        case .m3Expressive: return .m3Expressive
        default: return .legacy
        }
    }
}

/// Every pinned value from the three Android regions, in one
/// place, so the tests can assert them without rendering.
enum LoginPackChromeSpec {
    // MARK: - Header strings (LoginScreen.kt:327-413)

    /// PIP_BOY header title (LoginScreen.kt:342).
    static let pipBoyTitle = "[ LINKPOINT OS // SIGN IN ]"
    /// PIP_BOY CRT badge, on / off (LoginScreen.kt:348).
    static let pipBoyCrtOnBadge = "CRT:ON"
    static let pipBoyCrtOffBadge = "CRT:OFF"
    /// STARGATE_COMMAND header title (LoginScreen.kt:383).
    static let stargateTitle = "SGC DIALING CONSOLE // GRID LINK"
    /// LIQUID_GLASS header title (LoginScreen.kt:395).
    static let liquidGlassTitle = "Liquid Glass · Grid Access"
    /// M3_EXPRESSIVE header title (LoginScreen.kt:408).
    static let m3ExpressiveTitle = "EXPRESSIVE VIEWER"

    // MARK: - Header geometry (LoginScreen.kt:327-413)

    /// Header stack spacing, PIP_BOY + STARGATE (6.dp).
    static let headerStackSpacing: CGFloat = 6
    /// PIP_BOY divider thickness (1.5.dp) and primary alpha (0.72).
    static let pipBoyDividerThickness: CGFloat = 1.5
    static let pipBoyDividerAlpha: CGFloat = 0.72
    /// STARGATE chevron row: 7 chevrons, 4.dp apart.
    static let stargateChevronCount = 7
    static let stargateChevronSpacing: CGFloat = 4
    /// Chevron height: centre (idx 3) 6.dp, the other six 4.dp.
    static let stargateChevronCentreHeight: CGFloat = 6
    static let stargateChevronHeight: CGFloat = 4
    /// Chevron corner radius (1.dp).
    static let stargateChevronCornerRadius: CGFloat = 1
    /// Primary chevrons at idx 0 / 3 / 6; the rest are secondary
    /// at alpha 0.55.
    static let stargatePrimaryChevronIndices: Set<Int> = [0, 3, 6]
    static let stargateSecondaryChevronAlpha: CGFloat = 0.55
    /// Pill headers (LIQUID_GLASS + M3_EXPRESSIVE): 999.dp radius,
    /// text padding h12 / v4.
    static let pillHeaderCornerRadius: CGFloat = 999
    static let pillHeaderHorizontalPadding: CGFloat = 12
    static let pillHeaderVerticalPadding: CGFloat = 4
    /// LIQUID_GLASS pill fill: primaryContainer at alpha 0.52;
    /// border 1.dp, onSurface at alpha 0.18.
    static let liquidGlassPillFillAlpha: CGFloat = 0.52
    static let liquidGlassPillBorderWidth: CGFloat = 1
    static let liquidGlassPillBorderAlpha: CGFloat = 0.18

    // MARK: - Container geometry (LoginScreen.kt:840-900)

    /// Inner spacing of the form rows inside every pack
    /// container (12.dp).
    static let containerInnerSpacing: CGFloat = 12
    /// PIP_BOY container: 3.dp radius, 1.5.dp border, primary at
    /// alpha 0.78, padding 20.dp.
    static let pipBoyContainerCornerRadius: CGFloat = 3
    static let pipBoyContainerBorderWidth: CGFloat = 1.5
    static let pipBoyContainerBorderAlpha: CGFloat = 0.78
    static let pipBoyContainerPadding: CGFloat = 20
    /// STARGATE_COMMAND container: 4.dp radius, 1.5.dp border,
    /// primary at alpha 0.60, padding 20.dp.
    static let stargateContainerCornerRadius: CGFloat = 4
    static let stargateContainerBorderWidth: CGFloat = 1.5
    static let stargateContainerBorderAlpha: CGFloat = 0.60
    static let stargateContainerPadding: CGFloat = 20
    /// LIQUID_GLASS container: 28.dp radius, 1.dp border,
    /// onSurface at alpha 0.22, padding 22.dp.
    static let liquidGlassContainerCornerRadius: CGFloat = 28
    static let liquidGlassContainerBorderWidth: CGFloat = 1
    static let liquidGlassContainerBorderAlpha: CGFloat = 0.22
    static let liquidGlassContainerPadding: CGFloat = 22
    /// M3_EXPRESSIVE container: 24.dp radius, 1.dp border,
    /// outlineVariant at alpha 0.75, padding 22.dp.
    static let m3ExpressiveContainerCornerRadius: CGFloat = 24
    static let m3ExpressiveContainerBorderWidth: CGFloat = 1
    static let m3ExpressiveContainerBorderAlpha: CGFloat = 0.75
    static let m3ExpressiveContainerPadding: CGFloat = 22
    /// LIQUID_GLASS container fill: surface at alpha 0.86
    /// (LoginScreen.kt:878).
    static let liquidGlassContainerFillAlpha: CGFloat = 0.86

    // MARK: - Accessibility identifiers (Android testTags)

    static let pipBoyHeaderIdentifier = "login_header_pipboy"
    static let stargateHeaderIdentifier = "login_header_stargate"
    static let liquidGlassHeaderIdentifier = "login_header_liquid_glass"
    static let m3ExpressiveHeaderIdentifier = "login_header_m3_expressive"

    // MARK: - CRT mount rule (LoginScreen.kt:1082)

    /// The CRT overlay mounts for Pip-Boy ONLY.
    static func mountsCrtOverlay(for navChrome: NavChrome) -> Bool {
        navChrome == .pipBoy
    }
}

/// The per-pack login header — Android `LoginScreen.kt:327-413`
/// (`when (layout.navChrome)` above the logo row). Renders the
/// four new-pack arms; the eight legacy chromes render nothing,
/// keeping their existing header untouched.
///
/// iOS translation: `labelSmall` → `.linkpointFont(12)` with
/// the pack's `displayDesign` (monospaced for Pip-Boy, default
/// for the rest) via `.fontDesign`; the chevron `Row` with
/// `weight(1f)` bars → an `HStack` whose bars share width with
/// `.frame(maxWidth: .infinity)`; `Surface` pills → background
/// + `clipShape(Capsule())` + capsule-stroke border; the 1.5.dp
/// `HorizontalDivider` → a 1.5 pt `Rectangle`.
struct LoginPackHeaderView: View {
    @Environment(\.linkpointTheme) private var theme

    let navChrome: NavChrome
    /// The CRT pref, passed explicitly by the mount (D357-1
    /// precedent) — drives the PIP_BOY "CRT:ON" / "CRT:OFF" badge.
    let crtEnabled: Bool

    var body: some View {
        let scheme = theme.scheme
        let layout = theme.layout
        switch LoginPackChromeArm.headerArm(for: navChrome) {
        case .pipBoy:
            VStack(alignment: .leading, spacing: LoginPackChromeSpec.headerStackSpacing) {
                HStack {
                    Text(LocalizedStringKey("shell_login_linkpoint_os_sign_in"))
                        .linkpointFont(12)
                        .fontDesign(layout.displayDesign)
                        .foregroundStyle(scheme.primary.color)
                    Spacer()
                    Text(crtEnabled
                        ? LoginPackChromeSpec.pipBoyCrtOnBadge
                        : LoginPackChromeSpec.pipBoyCrtOffBadge)
                        .linkpointFont(12)
                        .fontDesign(layout.displayDesign)
                        .foregroundStyle(scheme.secondary.color)
                }
                Rectangle()
                    .fill(scheme.primary.color.opacity(LoginPackChromeSpec.pipBoyDividerAlpha))
                    .frame(height: LoginPackChromeSpec.pipBoyDividerThickness)
            }
            .accessibilityIdentifier(LoginPackChromeSpec.pipBoyHeaderIdentifier)
        case .stargateCommand:
            VStack(alignment: .leading, spacing: LoginPackChromeSpec.headerStackSpacing) {
                HStack(spacing: LoginPackChromeSpec.stargateChevronSpacing) {
                    ForEach(0 ..< LoginPackChromeSpec.stargateChevronCount, id: \.self) { idx in
                        Rectangle()
                            .fill(LoginPackChromeSpec.stargatePrimaryChevronIndices.contains(idx)
                                ? scheme.primary.color
                                : scheme.secondary.color.opacity(
                                    LoginPackChromeSpec.stargateSecondaryChevronAlpha
                                ))
                            .frame(maxWidth: .infinity)
                            .frame(height: idx == 3
                                ? LoginPackChromeSpec.stargateChevronCentreHeight
                                : LoginPackChromeSpec.stargateChevronHeight)
                            .clipShape(RoundedRectangle(
                                cornerRadius: LoginPackChromeSpec.stargateChevronCornerRadius
                            ))
                    }
                }
                Text(LocalizedStringKey("shell_login_sgc_dialing_console_grid_link"))
                    .linkpointFont(12)
                    .fontDesign(layout.displayDesign)
                    .foregroundStyle(scheme.primary.color)
            }
            .accessibilityIdentifier(LoginPackChromeSpec.stargateHeaderIdentifier)
        case .liquidGlass:
            Text(LocalizedStringKey("shell_login_liquid_glass_grid_access"))
                .linkpointFont(12)
                .fontDesign(layout.displayDesign)
                .foregroundStyle(scheme.onPrimaryContainer.color)
                .padding(.horizontal, LoginPackChromeSpec.pillHeaderHorizontalPadding)
                .padding(.vertical, LoginPackChromeSpec.pillHeaderVerticalPadding)
                .background(scheme.primaryContainer.color.opacity(
                    LoginPackChromeSpec.liquidGlassPillFillAlpha
                ))
                .clipShape(Capsule())
                .overlay {
                    Capsule()
                        .stroke(scheme.onSurface.color.opacity(
                            LoginPackChromeSpec.liquidGlassPillBorderAlpha
                        ),
                        lineWidth: LoginPackChromeSpec.liquidGlassPillBorderWidth)
                }
                .accessibilityIdentifier(LoginPackChromeSpec.liquidGlassHeaderIdentifier)
        case .m3Expressive:
            Text(LocalizedStringKey("shell_login_expressive_viewer"))
                .linkpointFont(12)
                .fontDesign(layout.displayDesign)
                .foregroundStyle(scheme.onPrimaryContainer.color)
                .padding(.horizontal, LoginPackChromeSpec.pillHeaderHorizontalPadding)
                .padding(.vertical, LoginPackChromeSpec.pillHeaderVerticalPadding)
                .background(scheme.primaryContainer.color)
                .clipShape(Capsule())
                .accessibilityIdentifier(LoginPackChromeSpec.m3ExpressiveHeaderIdentifier)
        case .legacy:
            EmptyView()
        }
    }
}

/// The per-pack form container — Android `LoginScreen.kt:840-900`
/// (`when (layout.navChrome)` wrapping `formContent`).
/// The four new packs get their Surface (corner radius, border,
/// padding, inner spacing 12 per `LoginPackChromeSpec`); the
/// eight legacy chromes pass the rows through in a plain VStack
/// with the live outer spacing (16) and alignment (.leading),
/// so legacy geometry is byte-identical to today.
///
/// iOS translation: `Surface(shape/border)` → background +
/// `clipShape(RoundedRectangle)` + rounded-rectangle-stroke
/// overlay; `Column(padding, spacedBy 12)` → `VStack(spacing:
/// 12)` with `.padding`. `cs.background` / `cs.surface` /
/// `cs.surfaceContainerLow` map to the same scheme fields, which
/// the live theme already carries.
struct LoginPackFormContainerView<Content: View>: View {
    @Environment(\.linkpointTheme) private var theme

    let navChrome: NavChrome
    @ViewBuilder let content: () -> Content

    var body: some View {
        let scheme = theme.scheme
        switch LoginPackChromeArm.headerArm(for: navChrome) {
        case .pipBoy:
            VStack(alignment: .leading, spacing: LoginPackChromeSpec.containerInnerSpacing) {
                content()
            }
            .padding(LoginPackChromeSpec.pipBoyContainerPadding)
            .background(scheme.background.color)
            .clipShape(RoundedRectangle(
                cornerRadius: LoginPackChromeSpec.pipBoyContainerCornerRadius
            ))
            .overlay {
                RoundedRectangle(cornerRadius: LoginPackChromeSpec.pipBoyContainerCornerRadius)
                    .stroke(scheme.primary.color.opacity(
                        LoginPackChromeSpec.pipBoyContainerBorderAlpha
                    ),
                    lineWidth: LoginPackChromeSpec.pipBoyContainerBorderWidth)
            }
        case .stargateCommand:
            VStack(alignment: .leading, spacing: LoginPackChromeSpec.containerInnerSpacing) {
                content()
            }
            .padding(LoginPackChromeSpec.stargateContainerPadding)
            .background(scheme.surfaceContainerLow.color)
            .clipShape(RoundedRectangle(
                cornerRadius: LoginPackChromeSpec.stargateContainerCornerRadius
            ))
            .overlay {
                RoundedRectangle(cornerRadius: LoginPackChromeSpec.stargateContainerCornerRadius)
                    .stroke(scheme.primary.color.opacity(
                        LoginPackChromeSpec.stargateContainerBorderAlpha
                    ),
                    lineWidth: LoginPackChromeSpec.stargateContainerBorderWidth)
            }
        case .liquidGlass:
            VStack(alignment: .leading, spacing: LoginPackChromeSpec.containerInnerSpacing) {
                content()
            }
            .padding(LoginPackChromeSpec.liquidGlassContainerPadding)
            .background(scheme.surface.color.opacity(
                LoginPackChromeSpec.liquidGlassContainerFillAlpha
            ))
            .clipShape(RoundedRectangle(
                cornerRadius: LoginPackChromeSpec.liquidGlassContainerCornerRadius
            ))
            .overlay {
                RoundedRectangle(cornerRadius: LoginPackChromeSpec.liquidGlassContainerCornerRadius)
                    .stroke(scheme.onSurface.color.opacity(
                        LoginPackChromeSpec.liquidGlassContainerBorderAlpha
                    ),
                    lineWidth: LoginPackChromeSpec.liquidGlassContainerBorderWidth)
            }
        case .m3Expressive:
            VStack(alignment: .leading, spacing: LoginPackChromeSpec.containerInnerSpacing) {
                content()
            }
            .padding(LoginPackChromeSpec.m3ExpressiveContainerPadding)
            .background(scheme.surfaceContainerLow.color)
            .clipShape(RoundedRectangle(
                cornerRadius: LoginPackChromeSpec.m3ExpressiveContainerCornerRadius
            ))
            .overlay {
                RoundedRectangle(cornerRadius: LoginPackChromeSpec.m3ExpressiveContainerCornerRadius)
                    .stroke(scheme.outlineVariant.color.opacity(
                        LoginPackChromeSpec.m3ExpressiveContainerBorderAlpha
                    ),
                    lineWidth: LoginPackChromeSpec.m3ExpressiveContainerBorderWidth)
            }
        case .legacy:
            // Passthrough: the live form's outer VStack is
            // `VStack(alignment: .leading, spacing: 16)` — this
            // arm reproduces it exactly, so legacy geometry is
            // unchanged by the wrap.
            VStack(alignment: .leading, spacing: 16) {
                content()
            }
        }
    }
}

/// The CRT overlay mount — Android `LoginScreen.kt:1082`:
/// `if (layout.navChrome == PIP_BOY)
/// CrtScanlineOverlay(enabled = crtEnabled)`. Pip-Boy ONLY.
/// `CrtScanlineOverlayView` is staged-353 (lands before this
/// piece); the mount is non-blocking (`.allowsHitTesting(false)`,
/// matching staged-353's non-blocking overlay) and sits as an
/// `.overlay` on the login `ScrollView` at landing — the
/// SwiftUI translation of Android's overlay inside the outer
/// `BoxWithConstraints`.
struct LoginCrtOverlayMountView: View {
    let navChrome: NavChrome
    let crtEnabled: Bool

    var body: some View {
        if LoginPackChromeSpec.mountsCrtOverlay(for: navChrome) {
            CrtScanlineOverlayView(enabled: crtEnabled)
                .allowsHitTesting(false)
        }
    }
}

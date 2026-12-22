// Mirror cycle 544 (iOS): Android PR #345 (merge c13261d7,
// head 03a2ce76, base 391adaa4, 15 files) "Wire semantic
// look primitives and sync canonical layout tokens",
// translated to iOS parameters: touch, single-window
// phone/tablet, safe areas owned by the shell, VoiceOver
// traits instead of TalkBack roles. Never a copy of the
// Android/macOS shell code.
//
// Android delta: ThemedCard / ThemedContentColumn consume
// ResolvedLook card/measure/listSpacing tokens; the
// segmented sub-view bar dispatches on look.seg
// (FILL/PIVOT/TEXT) instead of navChrome; chat thread
// switcher strips gate on look.chips; canonical tokens
// sync (swiss head STACK gap 16, brutalist seg TEXT chips
// off gap 4, cyberpunk gap 4, metro void background on,
// retro_os canonical alias of win95; 14 canonical + 7
// extension = 21 packs).
//
// Prior iOS credit, not duplicated: Theme.swift LayoutPack
// (17 packs, no look field), ColorContrast / LinkpointRGB,
// FocusRingPolicy (cycle 510). Code search HeadStyle /
// CardStyle / LayoutLook / ThemedCard total 0 — genuine
// gap. iOS has 10 of the 14 canonical packs; swiss,
// brutalist, skeuomorph and cyberpunk packs themselves
// are catch-up G-544-1, as is live wiring. This file is
// the pure contract the wiring will consume.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize owed G-544-2.

import Foundation

/// Android `HeadStyle` (LayoutPacks.kt), same five cases.
enum HeadStyle: String, Equatable, CaseIterable {
    case stack, sweep, pivot, rule, editorial
}

/// Android `CardStyle`, same eight cases.
enum CardStyle: String, Equatable, CaseIterable {
    case box, flat, soft, rule, quiet, cap, tonal, chamfer
}

/// Android `SegStyle`, same three cases. The segmented bar
/// dispatches on this, never on NavChrome (PR #345).
enum SegStyle: String, Equatable, CaseIterable {
    case fill, pivot, text
}

/// Android `LayoutLook`: semantic tokens on every pack.
struct LayoutLook: Equatable {
    var head: HeadStyle
    var card: CardStyle
    var seg: SegStyle
    var chips: Bool
    var gap: Double
    var measure: Double?

    init(head: HeadStyle, card: CardStyle, seg: SegStyle,
         chips: Bool, gap: Double, measure: Double? = nil) {
        self.head = head
        self.card = card
        self.seg = seg
        self.chips = chips
        self.gap = gap
        self.measure = measure
    }
}

enum SemanticLookPrimitivesPolicy {
    // MARK: - Canonical token sync (PR #345)

    /// The 14 canonical packs after PR #345, look tokens
    /// verbatim from GeneratedCanonicalLayoutPacks.kt at
    /// c13261d7. Android counts: 14 canonical + 7 extension
    /// = 21. iOS ships 10 of these 14 (see missing below)
    /// plus the same 7 extension packs = 17.
    static let canonicalLooks: [(key: String, look: LayoutLook)] = [
        ("terminal", LayoutLook(head: .stack, card: .box, seg: .fill, chips: true, gap: 9)),
        ("pipboy", LayoutLook(head: .stack, card: .box, seg: .fill, chips: true, gap: 10)),
        ("swiss", LayoutLook(head: .stack, card: .rule, seg: .text, chips: false, gap: 16)),
        ("brutalist", LayoutLook(head: .stack, card: .box, seg: .text, chips: false, gap: 4)),
        ("skeuomorph", LayoutLook(head: .stack, card: .soft, seg: .fill, chips: true, gap: 12)),
        ("lcars", LayoutLook(head: .sweep, card: .cap, seg: .fill, chips: true, gap: 6)),
        ("metro", LayoutLook(head: .pivot, card: .flat, seg: .pivot, chips: false, gap: 2)),
        ("frutiger_aero", LayoutLook(head: .stack, card: .soft, seg: .fill, chips: true, gap: 11)),
        ("rule_rail", LayoutLook(head: .rule, card: .rule, seg: .text, chips: false, gap: 0)),
        ("press", LayoutLook(head: .editorial, card: .quiet, seg: .text, chips: false, gap: 0, measure: 520)),
        ("liquid_glass", LayoutLook(head: .stack, card: .soft, seg: .fill, chips: true, gap: 12)),
        ("m3_expressive", LayoutLook(head: .stack, card: .tonal, seg: .fill, chips: true, gap: 10)),
        ("cyberpunk", LayoutLook(head: .sweep, card: .chamfer, seg: .fill, chips: true, gap: 4)),
        ("win95", LayoutLook(head: .sweep, card: .box, seg: .fill, chips: false, gap: 8)),
    ]

    /// Canonical packs iOS does not ship yet (G-544-1).
    static let canonicalPacksMissingOnIOS: [String] =
        ["swiss", "brutalist", "skeuomorph", "cyberpunk"]

    /// PR #345: metro now forces the pure-black void
    /// background. Theme.swift still carries false; the
    /// flip is live wiring (G-544-1), pinned here so it
    /// cannot drift silently.
    static let metroUseVoidBackground = true

    /// Canonical aliases, the full Android table
    /// (`LpLayoutPackDescriptors.ALIASES`, sourced from
    /// `CanonicalLayoutPacks.ALIASES`): the eight PR #345
    /// aliases plus the eight hyphenated forms, including
    /// `psp-xmb` / `mac-aqua` (Android 0b99ce42). Android
    /// resolveKey: blank/unknown -> nil, alias ->
    /// registered key. `LayoutPacks.byKey` consumes this
    /// table (session 1452), so a stored alias key resolves
    /// to its pack instead of falling back to the default.
    static let canonicalAliases: [String: String] = [
        "art_deco": "rule_rail",
        "modern_glass": "liquid_glass",
        "material3": "m3_expressive",
        "retro_os": "win95",
        "sweep": "lcars",
        "tiles": "metro",
        "glass": "frutiger_aero",
        "rules": "rule_rail",
        "retro-os": "win95",
        "frutiger-aero": "frutiger_aero",
        "art-deco": "rule_rail",
        "modern-glass": "liquid_glass",
        "windows-phone-metro": "metro",
        "ink-terminal-modern": "terminal",
        "psp-xmb": "psp_xmb",
        "mac-aqua": "mac_aqua",
    ]

    static func resolveCanonicalKey(_ key: String?) -> String? {
        guard let key, !key.trimmingCharacters(
            in: .whitespaces
        ).isEmpty else { return nil }
        let mapped = canonicalAliases[key] ?? key
        return canonicalLooks.contains { $0.key == mapped }
            ? mapped : nil
    }

    /// Android isCanonical: both "retro_os" and "win95"
    /// are canonical; unknown/blank are not.
    static func isCanonical(_ key: String?) -> Bool {
        resolveCanonicalKey(key) != nil
    }

    static func canonicalLook(forKey key: String?) -> LayoutLook? {
        guard let resolved = resolveCanonicalKey(key) else {
            return nil
        }
        return canonicalLooks.first { $0.key == resolved }?.look
    }

    /// Android LookResolver.listSpacingFor, verbatim.
    static func listSpacing(for look: LayoutLook) -> Double {
        switch look.card {
        case .box: return min(max(look.gap + 2, 10), 12)
        case .chamfer, .cap, .rule: return 12
        case .quiet, .flat, .tonal: return 14
        case .soft: return look.gap >= 11 ? 14 : 12
        }
    }

    // MARK: - ThemedCard

    /// Resolved card chrome. Colour tokens stay symbolic
    /// (the shell maps them to scheme colours and runs
    /// ColorContrast, cycle 510 pattern); geometry and
    /// semantics resolve here.
    struct CardChrome: Equatable {
        /// Corner radius; nil = square (FLAT, or BOX at 0).
        var cornerRadius: Double?
        /// CAP cards square the leading corners only.
        var leadingCornersSquare: Bool
        var hasBorder: Bool
        var elevation: Double
        var accentBarWidth: Double
        /// Accent sits on the leading edge, so RTL flips
        /// it automatically (Android draws at start too).
        var accentOnLeadingEdge: Bool
        var topRuleWidth: Double
        var bottomRuleWidth: Double
        /// Content inset for the accent bar. Android pads
        /// by the full bar width even when the bar colour
        /// is transparent; here a hidden bar insets 0.
        var contentLeadingInset: Double
        /// Clickable cards: >= 48 pt height (Android 48 dp;
        /// above the 44 pt HIG floor) and button trait.
        var minimumHeight: Double?
        var isButton: Bool
    }

    static func cardChrome(
        look: LayoutLook, cornerMedium: Double,
        borderWidth: Double,
        clickable: Bool, accentVisible: Bool = true,
        useDefaultBorder: Bool = true
    ) -> CardChrome {
        let accentWidth: Double
        switch look.card {
        case .cap: accentWidth = 10
        case .flat: accentWidth = 4
        default: accentWidth = 0
        }
        // Android cardBorder: FLAT/CAP/TONAL borderless,
        // others bordered when width > 0 (BOX/CHAMFER
        // floor the width at 1 in the resolver).
        let flooredBorder = (look.card == .box
            || look.card == .chamfer)
            ? max(borderWidth, 1) : borderWidth
        let bordered: Bool
        switch look.card {
        case .flat, .cap, .tonal: bordered = false
        default: bordered = flooredBorder > 0
        }
        let radius: Double?
        switch look.card {
        case .flat: radius = nil
        case .box: radius = cornerMedium == 0 ? nil : cornerMedium
        case .chamfer: radius = max(cornerMedium, 6)
        default: radius = cornerMedium
        }
        return CardChrome(
            cornerRadius: radius,
            leadingCornersSquare: look.card == .cap,
            hasBorder: useDefaultBorder && bordered,
            elevation: (look.card == .soft
                || look.card == .tonal) ? 4 : 0,
            accentBarWidth: accentWidth,
            accentOnLeadingEdge: true,
            topRuleWidth: look.card == .rule ? 1 : 0,
            bottomRuleWidth: look.card == .quiet ? 1 : 0,
            contentLeadingInset: accentVisible ? accentWidth : 0,
            minimumHeight: clickable ? 48 : nil,
            isButton: clickable
        )
    }

    // MARK: - ThemedContentColumn

    struct ContentColumn: Equatable {
        /// Reading measure cap (press 520); nil = full width.
        var maximumWidth: Double?
        var spacing: Double
        /// Column centres in the available width; on iPhone
        /// the measure exceeds the screen and is inert, on
        /// iPad it is what keeps lines readable.
        var centered: Bool
    }

    static func contentColumn(
        look: LayoutLook, spacingOverride: Double? = nil
    ) -> ContentColumn {
        // Sanitise: a non-finite or non-positive measure
        // from a future token sync must not collapse the
        // column (Android widthIn would).
        let measure = look.measure.flatMap {
            $0.isFinite && $0 > 0 ? $0 : nil
        }
        let spacing = spacingOverride.flatMap {
            $0.isFinite && $0 >= 0 ? $0 : nil
        } ?? listSpacing(for: look)
        return ContentColumn(maximumWidth: measure,
                             spacing: spacing, centered: true)
    }

    // MARK: - Segmented sub-view bar

    struct SegmentedBar: Equatable {
        var hidden: Bool
        var outerHorizontalPadding: Double
        var outerVerticalPadding: Double
        var innerPadding: Double
        var itemSpacing: Double
        var scrollable: Bool
        var minimumItemHeight: Double
        var minimumItemWidth: Double
        /// PIVOT renders lowercase (Metro); the VoiceOver
        /// label must keep the original casing.
        var displayLowercase: Bool
        var accessibilityLabelKeepsCase: Bool
        var selectedUnderline: Bool
        var containerBordered: Bool
        var uppercaseLabels: Bool
    }

    /// Dispatch on seg style only. `hideOnLcars` survives
    /// from Android: the LCARS shell owns sub-navigation.
    static func segmentedBar(
        look: LayoutLook, isLcarsChrome: Bool,
        hideOnLcars: Bool, scrollable: Bool,
        uppercaseLabels: Bool
    ) -> SegmentedBar {
        let seg = look.seg
        return SegmentedBar(
            hidden: hideOnLcars && isLcarsChrome,
            outerHorizontalPadding: seg == .pivot ? 12 : 8,
            outerVerticalPadding: seg == .fill ? 4
                : (seg == .pivot ? 2 : 0),
            innerPadding: seg == .fill ? 4 : 0,
            itemSpacing: seg == .fill ? 4
                : (seg == .pivot ? 16 : 8),
            scrollable: scrollable || seg == .pivot,
            minimumItemHeight: 48,
            minimumItemWidth: 64,
            displayLowercase: seg == .pivot,
            accessibilityLabelKeepsCase: true,
            selectedUnderline: seg != .fill,
            containerBordered: seg == .fill,
            uppercaseLabels: seg == .pivot
                ? false : uppercaseLabels
        )
    }

    // MARK: - Chat chip strips

    enum ThreadSwitcher: Equatable {
        case chipStrip
        /// Chips off must not strand the user: Android
        /// simply hides the strip, leaving no switcher.
        /// iOS falls back to a list/menu affordance.
        case listFallback
        case hidden
    }

    static func threadSwitcher(
        look: LayoutLook, threadCount: Int
    ) -> ThreadSwitcher {
        guard threadCount > 0 else { return .hidden }
        return look.chips ? .chipStrip : .listFallback
    }
}


// Mirror cycle 917 (iOS): Android 2f3707b9..071dba0a
// (PR #3037) desktopAdaptation token schema +
// LookResolver floater chrome, translated to iOS
// parameters. iOS is single-window touch: there is no
// desktop menu bar, taskbar, or draggable floater, so
// the 24-field token contract lands verbatim as data
// (defaults from layout-variations.json via Android
// DesktopAdaptation.DEFAULT) and only the sheet-header
// derivation is expressed here -- header height and
// action size floored at the 44 pt touch target (the
// desktop 26/24 dp values never shrink a touch
// target), safe areas stay owned by the shell. The
// genuine behaviour rules carried over: isSweepDesk
// excludes CHAMFER cards (cyberpunk sweep+chamfer is
// not LCARS desk chrome), the elbow badge shows
// LCARS/SYS by active state on sweep-desk only, pill
// action buttons on sweep-desk vs outlined otherwise
// (no Win95 bevel/titlebar grammar on iOS -- win95
// head is .sweep here, a pre-existing divergence),
// and actionButtonAlpha: the minimum alpha in
// [0.85, 1] whose composited foreground meets WCAG
// AA text contrast. Per-palette desktopAdaptation
// tables (generated on Android) and sheet wiring are
// owed; no caller invented.
enum DesktopHeaderStyle: String, Equatable, CaseIterable {
    case standard, geometricStepped, rule, glass
    case terminalBar, lcarsElbow, flat, editorial
}

enum DesktopCornerStyle: String, Equatable, CaseIterable {
    case rounded, sharp, pill, quiet
}

enum DesktopTextTransform: String, Equatable, CaseIterable {
    case uppercase, none, lowercase
}

enum DesktopDockAlignment: String, Equatable, CaseIterable {
    case left, center, right
}

enum DesktopAccentBand: String, Equatable, CaseIterable {
    case primary, secondary
}

struct DesktopShadowSpec: Equatable {
    var enabled: Bool
    var offsetX: Double
    var offsetY: Double
    var blurRadius: Double
    var colorAlpha: Double
    var color: LinkpointRGB

    static let none = DesktopShadowSpec(
        enabled: false, offsetX: 0, offsetY: 0,
        blurRadius: 0, colorAlpha: 0, color: .black)
}

struct DesktopWindowChromeTokens: Equatable {
    var titleBarHeight: Double
    var headerStyle: DesktopHeaderStyle
    var cornerStyle: DesktopCornerStyle
    var panelRadius: Double
    var controlRadius: Double
    var borderWidth: Double
    var shadow: DesktopShadowSpec
}

struct DesktopMenuBarTokens: Equatable {
    var height: Double
    var fontSize: Double
    var letterSpacingEm: Double
    var textTransform: DesktopTextTransform
    var dropdownRadius: Double
    var dropdownShadow: DesktopShadowSpec
}

struct DesktopTaskbarTokens: Equatable {
    var height: Double
    var buttonRadius: Double
    var dockAlignment: DesktopDockAlignment
    var quickChatBorderRadius: Double
}

struct DesktopCameraHudTokens: Equatable {
    var panelRadius: Double
    var buttonRadius: Double
    var shadow: DesktopShadowSpec
}

struct DesktopSweepTokens: Equatable {
    var elbowWidth: Double
    var titleCapRadius: Double
    var accentBand: DesktopAccentBand
    var showElbowBar: Bool
}

/// Complete 24-field desktopAdaptation contract
/// (windowChrome 7 + menuBar 6 + taskbar 4 +
/// cameraHud 3 + sweep 4).
struct DesktopAdaptation: Equatable {
    var windowChrome: DesktopWindowChromeTokens
    var menuBar: DesktopMenuBarTokens
    var taskbar: DesktopTaskbarTokens
    var cameraHud: DesktopCameraHudTokens
    var sweep: DesktopSweepTokens

    static let `default` = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26, headerStyle: .standard,
            cornerStyle: .rounded, panelRadius: 10,
            controlRadius: 8, borderWidth: 1,
            shadow: DesktopShadowSpec(
                enabled: true, offsetX: 0, offsetY: 14,
                blurRadius: 36,
                colorAlpha: 128.0 / 255.0, color: .black)),
        menuBar: DesktopMenuBarTokens(
            height: 28, fontSize: 11,
            letterSpacingEm: 0.06,
            textTransform: .uppercase,
            dropdownRadius: 10,
            dropdownShadow: DesktopShadowSpec(
                enabled: true, offsetX: 0, offsetY: 12,
                blurRadius: 28,
                colorAlpha: 102.0 / 255.0, color: .black)),
        taskbar: DesktopTaskbarTokens(
            height: 40, buttonRadius: 8,
            dockAlignment: .left,
            quickChatBorderRadius: 8),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 10, buttonRadius: 8,
            shadow: DesktopShadowSpec(
                enabled: true, offsetX: 0, offsetY: 8,
                blurRadius: 20,
                colorAlpha: 77.0 / 255.0, color: .black)),
        sweep: DesktopSweepTokens(
            elbowWidth: 30, titleCapRadius: 10,
            accentBand: .primary, showElbowBar: true))
}

enum SheetActionButtonStyle: Equatable {
    case pill
    case outlined
}

struct SheetChromePlan: Equatable {
    var isSweepDesk: Bool
    var elbowBadgeVisible: Bool
    var elbowBadgeLabel: String
    var headerHeight: Double
    var headerLeadingPadding: Double
    var panelRadius: Double
    var borderWidth: Double
    var actionButtonStyle: SheetActionButtonStyle
    var actionButtonSize: Double
    var actionButtonCornerRadius: Double
    var titleLetterSpacingEm: Double
}

enum SheetChromeAdaptationPolicy {
    static let touchFloor: Double = 44

    static func isSweepDesk(look: LayoutLook) -> Bool {
        look.head == .sweep && look.card != .chamfer
    }

    static func plan(
        look: LayoutLook,
        isActive: Bool,
        adaptation: DesktopAdaptation = .default
    ) -> SheetChromePlan {
        let sweepDesk = isSweepDesk(look: look)
        let chrome = adaptation.windowChrome
        return SheetChromePlan(
            isSweepDesk: sweepDesk,
            elbowBadgeVisible: sweepDesk
                && adaptation.sweep.showElbowBar,
            elbowBadgeLabel: isActive ? "LCARS" : "SYS",
            headerHeight: max(
                touchFloor, chrome.titleBarHeight),
            headerLeadingPadding: sweepDesk ? 0 : 9,
            panelRadius: chrome.panelRadius,
            borderWidth: sweepDesk ? 2 : 1,
            actionButtonStyle: sweepDesk
                ? .pill : .outlined,
            actionButtonSize: touchFloor,
            actionButtonCornerRadius: sweepDesk
                ? 999 : chrome.controlRadius,
            titleLetterSpacingEm: 0.14)
    }

    /// Minimum alpha in [preferredAlpha, 1] for a
    /// translucent action-button foreground composited
    /// over the header background to meet WCAG AA
    /// text contrast; preferredAlpha (0.85) is kept
    /// untouched when it already clears the floor,
    /// and 1 is returned when even opaque cannot.
    static func actionButtonAlpha(
        foreground: LinkpointRGB,
        background: LinkpointRGB,
        preferredAlpha: Double = 0.85,
        minRatio: Double = ColorContrast.wcagAAText
    ) -> Double {
        let base = min(max(preferredAlpha, 0), 1)
        func compositedContrast(_ alpha: Double) -> Double {
            ColorContrast.contrastRatio(
                ColorContrast.blend(
                    background, foreground,
                    fraction: alpha),
                background)
        }
        if compositedContrast(base) >= minRatio {
            return base
        }
        var lo = base
        var hi = 1.0
        for _ in 0..<16 {
            let mid = (lo + hi) * 0.5
            if compositedContrast(mid) >= minRatio {
                hi = mid
            } else {
                lo = mid
            }
        }
        return hi
    }
}

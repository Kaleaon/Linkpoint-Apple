// Linkpoint for iOS — whole-UI font scaling (mirror cycle 144,
// be19cf5b slice 6).
//
// The Swift mirror of the pc's `PcUiFontScale`
// (`app/src/main/kotlin/app/linkpoint/pc/
// AccessibilitySettings.kt`, modernization pass 2): the
// explicit shell text scale (System / Large / Extra Large —
// the multipliers already defined in
// `AccessibilityTextScale`: 1.0 / 1.25 / 1.50) applied to the
// WHOLE UI, not just the chat panes. Before this chunk the
// scale reached only the Accessibility sheet's own preview
// line (O-U74-IOS-1: the K19 typography-token pass, still
// open for the rest of the shell); the login screen and the
// connected session header now read it through the token
// below, and the rest of the shell adopts it as surfaces
// are touched.
//
// iOS parameters honoured (D144.2): this is an EXPLICIT
// user scale setting, NOT system Dynamic Type as the
// mechanism — the trunk behaviour is an explicit scale, so
// Dynamic Type is never wired as the mechanism. Dynamic
// Type still applies ON TOP of the shell multiplier
// (D-A11Y-1 / O347.2, preserved): the token builds its
// `Font` through `UIFontMetrics`, so a base size is first
// multiplied by the shell scale and then scaled by the
// device's Dynamic Type category.
//
// The no-compounding property is structural on the SwiftUI
// side and by original-capture on the UIKit side (D144.3):
// - SwiftUI: a view is a value type re-created on every
//   render; `.linkpointFont(_:)` re-derives from the BASE
//   point size each time, never from the previously scaled
//   font — switching scales repeatedly cannot compound,
//   and SYSTEM (1.0x) restores the base sizes exactly.
// - UIKit: `apply(to:scale:)` walks the view tree and
//   captures each font's ORIGINAL point size on first pass
//   (associated object, key `"linkpoint.baseFontSize"` — the
//   same key string as the pc's Swing client property) and
//   re-derives from that original on every later pass.
//
// Persistence (D144.1): the scale ALREADY persists per
// account — `AccessibilitySettingsStore` writes
// `text_scale=` into the per-account
// `accessibility-settings.txt` file (cycle 43); the bridge
// publishes it at the app root
// (`LinkpointApp.swift`: `.environment(\.linkpointTextScale,
// bridge.accessibilitySettings.textScale.multiplier)`), so
// the whole tree reads it live on Apply. No second
// UserDefaults copy is created — one source of truth.
//
// The setting is surfaced in the settings UI by the
// Accessibility sheet's Text size picker (cycle 43) —
// this chunk adds no new row and changes NO visible
// string (D144.4: the LoginView catalogue case question,
// D143.2, is untouched).
//
// UIKit hosts (D144.5): the tree today has NO UIKit font
// host — the only UIViews are the `WKWebView` in
// `JoinWebView` (web content, not shell type) and the
// `WorldSurfaceView` accessibility container (no font) —
// so `apply(to:scale:)` is verified by vectors only until
// a UIKit font host lands; the first Xcode build confirms
// it. No font is guessed for the web view.
//
// UNVERIFIED-ON-APPLE: no Xcode compile here — the
// first-Xcode-build pass confirms this file, the token
// wiring in LoginView / the session header, and the UIKit
// walk. No live leg — Joe-gated.

import Foundation
import SwiftUI
#if canImport(UIKit)
import ObjectiveC
import UIKit
#endif

// MARK: - Shell text-scale environment

/// The shell text-scale multiplier, carried through the
/// view hierarchy so scaled surfaces read it from the
/// environment instead of the store. `LinkpointApp` publishes
/// it at the root from the saved settings (next to
/// `\.locale` and `\.linkpointTheme`).
private struct LinkpointTextScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.0
}

extension EnvironmentValues {
    var linkpointTextScale: CGFloat {
        get { self[LinkpointTextScaleKey.self] }
        set { self[LinkpointTextScaleKey.self] = newValue }
    }
}

// MARK: - Semantic typography roles

/// Semantic typography roles mapped to Apple's base point sizes
/// and paired with the active `LayoutPack`'s display or body
/// `Font.Design`. Every role scales by `linkpointTextScale`
/// on top of Dynamic Type (`UIFontMetrics`) with zero compounding.
enum LinkpointTextStyle: CaseIterable, Hashable, Sendable {
    case largeTitle
    case title
    case title2
    case title3
    case headline
    case body
    case callout
    case subheadline
    case footnote
    case caption
    case caption2

    /// Apple HIG default base point size at `.large` Dynamic Type.
    var basePointSize: CGFloat {
        switch self {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline: return 17
        case .body: return 17
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        }
    }

    /// True for display/title roles that follow `layout.displayDesign`;
    /// false for body/chrome roles that follow `layout.bodyDesign`.
    var isDisplay: Bool {
        switch self {
        case .largeTitle, .title, .title2, .title3:
            return true
        case .headline, .body, .callout, .subheadline, .footnote, .caption, .caption2:
            return false
        }
    }

    /// Default weight matching Apple's semantic text styles
    /// (`.headline` is semibold; all other roles default to regular).
    var defaultWeight: Font.Weight? {
        switch self {
        case .headline: return .semibold
        default: return nil
        }
    }

    /// Resolves the `Font.Design` for this role under `layout`.
    func design(for layout: LayoutPack) -> Font.Design {
        isDisplay ? layout.displayDesign : layout.bodyDesign
    }
}

/// Whole-UI font scaling: the pure size function, the
/// SwiftUI token, and the UIKit tree walk. Mirrors
/// `PcUiFontScale` in iOS parameters — never a copy of
/// the Swing walk.
enum UiFontScale {

    /// The associated-object key holding a UIKit view's
    /// ORIGINAL font point size, captured on first walk —
    /// the same key string as the pc's Swing client
    /// property (`"linkpoint.baseFontSize"`), so a setting
    /// saved here reads back identically on every shell.
    static let baseSizeKey = "linkpoint.baseFontSize"

    /// Pure scaled size for `basePt` under an explicit
    /// `multiplier` (1.0 / 1.25 / 1.50). Always re-derived
    /// from `basePt`, so repeated scale changes never compound.
    static func scaledSize(
        _ basePt: CGFloat,
        multiplier: CGFloat
    ) -> CGFloat {
        basePt * multiplier
    }

    /// The `Font` for a base point size under a shell
    /// multiplier, optional weight, and `Font.Design`:
    /// the base is multiplied by the scale, then
    /// `UIFontMetrics` scales the result by the device's
    /// Dynamic Type category — the multiplier sits ON TOP
    /// of Dynamic Type (D-A11Y-1), never instead of it.
    static func font(
        basePt: CGFloat,
        scale: CGFloat,
        design: Font.Design = .default,
        weight: Font.Weight? = nil
    ) -> Font {
        #if canImport(UIKit)
        let scaledPt = UIFontMetrics.default.scaledValue(for: basePt * scale)
        return Font.system(size: scaledPt, weight: weight, design: design)
        #else
        return Font.system(size: basePt * scale, weight: weight, design: design)
        #endif
    }

    #if canImport(UIKit)
    /// The scaled size for `basePt` under `scale` (pure;
    /// selftest-pinned on the pc side and mirrored here):
    /// 12 pt LARGE → 15 pt, EXTRA_LARGE → 18 pt, SYSTEM →
    /// 12 pt. The pc's `scaledSize` verbatim, in Swift
    /// types.
    static func scaledSize(
        _ basePt: CGFloat,
        scale: AccessibilityTextScale
    ) -> CGFloat {
        scaledSize(basePt, multiplier: scale.multiplier)
    }

    // MARK: - UIKit tree walk (PcUiFontScale.applyToTree)

    /// Apply `scale` to every font in the view tree rooted
    /// at `root`. Returns the number of views whose font
    /// was (re)set. Each font is re-derived from the
    /// ORIGINAL point size captured on first walk, so
    /// switching scales repeatedly never compounds and
    /// SYSTEM (1.0x) restores the originals exactly.
    /// Views with no font (plain UIViews, the web view,
    /// the world surface) are walked past, never counted.
    @discardableResult
    static func apply(
        to root: UIView,
        scale: AccessibilityTextScale
    ) -> Int {
        var count = 0
        walk(root, scale: scale, count: &count)
        return count
    }

    /// One step of the walk: re-derive this view's font
    /// from its captured original, then recurse into its
    /// subviews.
    private static func walk(
        _ view: UIView,
        scale: AccessibilityTextScale,
        count: inout Int
    ) {
        if let label = view as? UILabel {
            rederive(labelFont: label, scale: scale, count: &count)
        } else if let field = view as? UITextField {
            rederive(textFieldFont: field, scale: scale, count: &count)
        } else if let textView = view as? UITextView {
            rederive(textViewFont: textView, scale: scale, count: &count)
        } else if let button = view as? UIButton {
            if let titleLabel = button.titleLabel {
                rederive(labelFont: titleLabel, scale: scale, count: &count)
            }
        }
        for subview in view.subviews {
            walk(subview, scale: scale, count: &count)
        }
    }

    /// Re-derive one label's font from its captured
    /// original (or capture the original first).
    private static func rederive(
        labelFont label: UILabel,
        scale: AccessibilityTextScale,
        count: inout Int
    ) {
        guard let font = label.font else { return }
        let base = baseSize(for: label) ?? font.pointSize
        captureBaseSize(base, for: label)
        let target = scaledSize(base, scale: scale)
        if abs(target - font.pointSize) > 0.01 {
            label.font = font.withSize(target)
        }
        count += 1
    }

    /// Re-derive one text field's font from its captured
    /// original (or capture the original first).
    private static func rederive(
        textFieldFont field: UITextField,
        scale: AccessibilityTextScale,
        count: inout Int
    ) {
        guard let font = field.font else { return }
        let base = baseSize(for: field) ?? font.pointSize
        captureBaseSize(base, for: field)
        let target = scaledSize(base, scale: scale)
        if abs(target - font.pointSize) > 0.01 {
            field.font = font.withSize(target)
        }
        count += 1
    }

    /// Re-derive one text view's font from its captured
    /// original (or capture the original first).
    private static func rederive(
        textViewFont textView: UITextView,
        scale: AccessibilityTextScale,
        count: inout Int
    ) {
        guard let font = textView.font else { return }
        let base = baseSize(for: textView) ?? font.pointSize
        captureBaseSize(base, for: textView)
        let target = scaledSize(base, scale: scale)
        if abs(target - font.pointSize) > 0.01 {
            textView.font = font.withSize(target)
        }
        count += 1
    }

    // MARK: - Original-size capture (associated object)

    /// The associated-object key for the captured original
    /// size. One static address, shared by every view —
    /// the key is the address itself, never the string.
    private static var baseSizeAssociationKey: UInt8 = 0

    /// The original point size captured for `view` on its
    /// first walk, or nil when this view has never been
    /// walked.
    private static func baseSize(for view: UIView) -> CGFloat? {
        // Run 129 lesson, corrected by run 133: `?.doubleValue.map(...)`
        // does NOT map the Optional — Swift's optional chaining applies
        // to the whole postfix chain after `?.`, so `.map` is called on
        // the unwrapped Double, which has none (run 133:
        // UiFontScale.swift:225:71). Unwrap first, then convert.
        guard let number = objc_getAssociatedObject(
            view, &baseSizeAssociationKey) as? NSNumber else { return nil }
        return CGFloat(number.doubleValue)
    }

    /// Capture `base` as `view`'s original point size —
    /// only on first walk; a later walk never overwrites
    /// the original with an already-scaled size.
    private static func captureBaseSize(
        _ base: CGFloat,
        for view: UIView
    ) {
        guard baseSize(for: view) == nil else { return }
        objc_setAssociatedObject(
            view, &baseSizeAssociationKey,
            NSNumber(value: Double(base)),
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
    #endif
}

extension View {

    /// The shell-scaled font for a base point size: reads
    /// the `linkpointTextScale` environment value the app
    /// root publishes from the saved settings, so the
    /// whole tree follows a scale change live. Optional
    /// `weight` and `design` override the default regular
    /// weight and layout body design.
    func linkpointFont(
        _ basePt: CGFloat,
        weight: Font.Weight? = nil,
        design: Font.Design? = nil
    ) -> some View {
        modifier(LinkpointFontModifier(basePt: basePt, weight: weight, design: design))
    }

    /// Semantic typography modifier that maps `style` to its
    /// Apple base point size, pairs it with the active
    /// `LayoutPack`'s `displayDesign` or `bodyDesign`, and
    /// scales by `linkpointTextScale` on top of Dynamic Type
    /// with zero compounding.
    func linkpointFont(
        _ style: LinkpointTextStyle,
        weight: Font.Weight? = nil,
        monospacedDigit: Bool = false
    ) -> some View {
        modifier(LinkpointSemanticFontModifier(
            style: style,
            weight: weight,
            forceMonospaced: false,
            monospacedDigit: monospacedDigit
        ))
    }

    /// Semantic monospaced typography modifier that maps
    /// `style` to its Apple base point size with `.monospaced`
    /// design and scales by `linkpointTextScale` on top of
    /// Dynamic Type with zero compounding.
    func linkpointMonospacedFont(
        _ style: LinkpointTextStyle,
        weight: Font.Weight? = nil
    ) -> some View {
        modifier(LinkpointSemanticFontModifier(
            style: style,
            weight: weight,
            forceMonospaced: true,
            monospacedDigit: false
        ))
    }
}

/// The modifier behind `.linkpointFont(_:weight:design:)`:
/// reads the shell scale and theme from the environment and
/// applies the scaled font. Each render re-derives from the
/// base point size — repeated switches never compound.
private struct LinkpointFontModifier: ViewModifier {
    @Environment(\.linkpointTextScale) private var textScale
    @Environment(\.linkpointTheme) private var theme

    let basePt: CGFloat
    let weight: Font.Weight?
    let design: Font.Design?

    func body(content: Content) -> some View {
        let resolvedDesign = design ?? theme.layout.bodyDesign
        content.font(UiFontScale.font(
            basePt: basePt,
            scale: textScale,
            design: resolvedDesign,
            weight: weight
        ))
    }
}

/// The modifier behind `.linkpointFont(_ style:)` and
/// `.linkpointMonospacedFont(_ style:)`: resolves the role's
/// base size and layout design from `@Environment(\.linkpointTheme)`
/// and scales by `@Environment(\.linkpointTextScale)`.
private struct LinkpointSemanticFontModifier: ViewModifier {
    @Environment(\.linkpointTextScale) private var textScale
    @Environment(\.linkpointTheme) private var theme

    let style: LinkpointTextStyle
    let weight: Font.Weight?
    let forceMonospaced: Bool
    let monospacedDigit: Bool

    func body(content: Content) -> some View {
        let resolvedDesign: Font.Design = forceMonospaced
            ? .monospaced
            : style.design(for: theme.layout)
        let resolvedWeight = weight ?? style.defaultWeight
        let baseFont = UiFontScale.font(
            basePt: style.basePointSize,
            scale: textScale,
            design: resolvedDesign,
            weight: resolvedWeight
        )
        content.font(monospacedDigit ? baseFont.monospacedDigit() : baseFont)
    }
}

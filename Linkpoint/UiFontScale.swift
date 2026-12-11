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
import ObjectiveC
import SwiftUI
import UIKit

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

    /// The scaled size for `basePt` under `scale` (pure;
    /// selftest-pinned on the pc side and mirrored here):
    /// 12 pt LARGE → 15 pt, EXTRA_LARGE → 18 pt, SYSTEM →
    /// 12 pt. The pc's `scaledSize` verbatim, in Swift
    /// types.
    static func scaledSize(
        _ basePt: CGFloat,
        scale: AccessibilityTextScale
    ) -> CGFloat {
        basePt * scale.multiplier
    }

    /// The `Font` for a base point size under a shell
    /// multiplier: the base is multiplied by the scale,
    /// then `UIFontMetrics` scales the result by the
    /// device's Dynamic Type category — the multiplier
    /// sits ON TOP of Dynamic Type (D-A11Y-1), never
    /// instead of it.
    static func font(
        basePt: CGFloat,
        scale: CGFloat
    ) -> Font {
        Font(UIFontMetrics.default.scaledFont(
            for: UIFont.systemFont(ofSize: basePt * scale)))
    }

    /// Apple HIG default Dynamic Type base point sizes (Large category)
    /// for standard SwiftUI `Font.TextStyle` values.
    static func basePointSize(for style: Font.TextStyle) -> CGFloat {
        switch style {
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
        @unknown default: return 17
        }
    }

    /// Matching `UIFont.TextStyle` for `UIFontMetrics` Dynamic Type scaling.
    static func uiTextStyle(for style: Font.TextStyle) -> UIFont.TextStyle {
        switch style {
        case .largeTitle: return .largeTitle
        case .title: return .title1
        case .title2: return .title2
        case .title3: return .title3
        case .headline: return .headline
        case .body: return .body
        case .callout: return .callout
        case .subheadline: return .subheadline
        case .footnote: return .footnote
        case .caption: return .caption1
        case .caption2: return .caption2
        @unknown default: return .body
        }
    }

    /// The `Font` for a semantic `Font.TextStyle` under a shell multiplier:
    /// scales the Apple base point size by `scale` (preserving exact 1.0x
    /// rendering under `.system`), then scales by Dynamic Type via `UIFontMetrics`.
    static func font(
        style: Font.TextStyle,
        scale: CGFloat
    ) -> Font {
        let basePt = basePointSize(for: style)
        let weight: UIFont.Weight = (style == .headline) ? .semibold : .regular
        let baseFont = UIFont.systemFont(ofSize: basePt * scale, weight: weight)
        return Font(UIFontMetrics(forTextStyle: uiTextStyle(for: style)).scaledFont(for: baseFont))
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
}

extension View {

    /// The shell-scaled font for a base point size: reads
    /// the `linkpointTextScale` environment value the app
    /// root publishes from the saved settings, so the
    /// whole tree follows a scale change live. The base
    /// point sizes are Apple's semantic sizes
    /// (largeTitle 34, title2 22, body 17, subheadline 15,
    /// footnote 13, caption 12) — a view that used
    /// `.font(.subheadline)` takes `.linkpointFont(15)`,
    /// and SYSTEM (1.0x) renders it at exactly 15 pt.
    /// `.fontWeight` still chains after this, as before.
    func linkpointFont(_ basePt: CGFloat) -> some View {
        modifier(LinkpointFontModifier(basePt: basePt))
    }

    /// Semantic text-style overload of `.linkpointFont(_:)`: maps standard
    /// SwiftUI styles (`body`, `subheadline`, `footnote`, `caption`,
    /// `caption2`, `headline`, `title2`, etc.) to their Apple base point
    /// sizes and scales them by `linkpointTextScale` on top of Dynamic Type.
    func linkpointFont(_ style: Font.TextStyle) -> some View {
        modifier(LinkpointTextStyleFontModifier(style: style))
    }
}

/// The modifier behind `.linkpointFont(_:)`: reads the
/// shell scale from the environment and applies the
/// scaled font. Each render re-derives from the base
/// point size — repeated switches never compound.
private struct LinkpointFontModifier: ViewModifier {
    @Environment(\.linkpointTextScale) private var textScale

    let basePt: CGFloat

    func body(content: Content) -> some View {
        content.font(UiFontScale.font(basePt: basePt, scale: textScale))
    }
}

/// The modifier behind `.linkpointFont(_ style: Font.TextStyle)`:
/// reads `linkpointTextScale` and applies the semantic scaled font.
private struct LinkpointTextStyleFontModifier: ViewModifier {
    @Environment(\.linkpointTextScale) private var textScale

    let style: Font.TextStyle

    func body(content: Content) -> some View {
        content.font(UiFontScale.font(style: style, scale: textScale))
    }
}

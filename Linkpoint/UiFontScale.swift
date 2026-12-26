// Linkpoint for iOS — whole-UI font scaling (mirror cycle 144,
// be19cf5b slice 6; extended with LinkpointTextStyle semantic tokens).
//
// The Swift mirror of the pc's `PcUiFontScale`
// (`app/src/main/kotlin/app/linkpoint/pc/
// AccessibilitySettings.kt`, modernization pass 2): the
// explicit shell text scale (System / Large / Extra Large —
// the multipliers already defined in
// `AccessibilityTextScale`: 1.0 / 1.25 / 1.50) applied to the
// WHOLE UI, not just the chat panes.
//
// iOS parameters honoured (D144.2): this is an EXPLICIT
// user scale setting, NOT system Dynamic Type as the
// mechanism — the trunk behaviour is an explicit scale, so
// Dynamic Type is never wired as the mechanism. Dynamic
// Type still applies ON TOP of the shell multiplier
// (D-A11Y-1 / O347.2, preserved): each token builds its
// `Font` through style-specific `UIFontMetrics(forTextStyle:)`,
// so a base size is first multiplied by the shell scale and
// then scaled by the device's Dynamic Type category.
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
// UIKit hosts (D144.5): the tree today has NO UIKit font
// host — the only UIViews are the `WKWebView` in
// `JoinWebView` (web content, not shell type) and the
// `WorldSurfaceView` accessibility container (no font) —
// so `apply(to:scale:)` is verified by vectors only until
// a UIKit font host lands; the first Xcode build confirms
// it. No font is guessed for the web view.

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

/// Apple HIG semantic text styles backed by exact baseline
/// point sizes, paired with the active `LayoutPack`'s display
/// or body `Font.Design`, and style-specific `UIFontMetrics`
/// curves. Every role scales by `linkpointTextScale` on top of
/// Dynamic Type with zero compounding.
enum LinkpointTextStyle: String, CaseIterable, Equatable, Hashable, Sendable {
    case largeTitle
    case title2
    case title3
    case headline
    case body
    case callout
    case subheadline
    case footnote
    case caption
    case caption2

    /// Apple HIG default (Dynamic Type `.large`) base point size.
    var basePointSize: CGFloat {
        switch self {
        case .largeTitle: return 34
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
        case .largeTitle, .title2, .title3:
            return true
        case .headline, .body, .callout, .subheadline, .footnote, .caption, .caption2:
            return false
        }
    }

    /// Semantic default weight: `.headline` is semibold; all
    /// other styles default to regular.
    var defaultWeight: Font.Weight {
        switch self {
        case .headline: return .semibold
        default: return .regular
        }
    }

    /// Resolves the `Font.Design` for this role under `layout`.
    func design(for layout: LayoutPack) -> Font.Design {
        isDisplay ? layout.displayDesign : layout.bodyDesign
    }

    #if canImport(UIKit)
        /// The corresponding `UIFont.TextStyle` for style-specific
        /// `UIFontMetrics(forTextStyle:)` Dynamic Type scaling.
        var uiTextStyle: UIFont.TextStyle {
            switch self {
            case .largeTitle: return .largeTitle
            case .title2: return .title2
            case .title3: return .title3
            case .headline: return .headline
            case .body: return .body
            case .callout: return .callout
            case .subheadline: return .subheadline
            case .footnote: return .footnote
            case .caption: return .caption1
            case .caption2: return .caption2
            }
        }
    #endif
}

/// Whole-UI font scaling: the pure size function, the
/// SwiftUI semantic and numeric tokens, and the UIKit tree walk.
/// Mirrors `PcUiFontScale` in iOS parameters — never a copy of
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

    /// The scaled size for a semantic `LinkpointTextStyle`
    /// under `scale`, derived directly from its base point
    /// size (no compounding across repeated scale switches).
    static func scaledSize(
        for style: LinkpointTextStyle,
        scale: AccessibilityTextScale
    ) -> CGFloat {
        scaledSize(style.basePointSize, scale: scale)
    }

    /// The `Font` for a semantic `LinkpointTextStyle` under a
    /// shell multiplier: the style's base point size is
    /// multiplied by `scale`, then `UIFontMetrics(forTextStyle:)`
    /// scales the result for `dynamicTypeSize` (or the current
    /// trait collection when `nil`) — the multiplier sits ON TOP
    /// of Dynamic Type (D-A11Y-1), never instead of it. Preserves
    /// `.headline` semibold weight and supports `.monospaced`
    /// design and `.monospacedDigit()`.
    static func font(
        style: LinkpointTextStyle,
        scale: CGFloat,
        weight: Font.Weight? = nil,
        design: Font.Design = .default,
        monospacedDigit: Bool = false,
        dynamicTypeSize: DynamicTypeSize? = nil
    ) -> Font {
        #if canImport(UIKit)
            let scaled = scaledUIFont(
                style: style,
                scale: scale,
                weight: weight,
                design: design,
                dynamicTypeSize: dynamicTypeSize
            )
            var result = Font(scaled)
        #else
            let targetSize = style.basePointSize * scale
            let resolvedWeight = weight ?? style.defaultWeight
            var result = Font.system(
                size: targetSize,
                weight: resolvedWeight,
                design: design
            )
        #endif
        if monospacedDigit {
            result = result.monospacedDigit()
        }
        return result
    }

    /// The `Font` for a base point size under a shell
    /// multiplier: the base is multiplied by the scale,
    /// then `UIFontMetrics.default` scales the result for
    /// `dynamicTypeSize` (or the current trait collection
    /// when `nil`) — the multiplier sits ON TOP of Dynamic
    /// Type (D-A11Y-1), never instead of it.
    static func font(
        basePt: CGFloat,
        scale: CGFloat,
        weight: Font.Weight? = nil,
        design: Font.Design = .default,
        monospacedDigit: Bool = false,
        dynamicTypeSize: DynamicTypeSize? = nil
    ) -> Font {
        #if canImport(UIKit)
            let scaled = scaledUIFont(
                basePt: basePt,
                scale: scale,
                weight: weight,
                design: design,
                dynamicTypeSize: dynamicTypeSize
            )
            var result = Font(scaled)
        #else
            let targetSize = basePt * scale
            var result = Font.system(
                size: targetSize,
                weight: weight,
                design: design
            )
        #endif
        if monospacedDigit {
            result = result.monospacedDigit()
        }
        return result
    }

    #if canImport(UIKit)
        /// Resolves the trait-scaled `UIFont` for a semantic
        /// `LinkpointTextStyle`, applying `scale` to `basePointSize`
        /// before `UIFontMetrics(forTextStyle:)` scales for
        /// `dynamicTypeSize` (or the current trait collection when `nil`).
        static func scaledUIFont(
            style: LinkpointTextStyle,
            scale: CGFloat,
            weight: Font.Weight? = nil,
            design: Font.Design = .default,
            dynamicTypeSize: DynamicTypeSize? = nil
        ) -> UIFont {
            let targetSize = style.basePointSize * scale
            let resolvedWeight = weight ?? style.defaultWeight
            let uiWeight = uiFontWeight(resolvedWeight)
            let traits = dynamicTypeSize.map {
                UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory($0))
            }
            // scaledFont rounds to whole points (21.25 -> 21 at
            // .large) and scaledValue still snaps to half points
            // (21.25 -> 21.5, Appetize 49783648043), breaking the
            // exact shell multiplier. At .large, the default
            // category, Dynamic Type scaling is the identity, so
            // use the target size directly; other categories go
            // through scaledValue and rebuild at that size.
            let scaledSize: CGFloat
            if dynamicTypeSize == .large {
                scaledSize = targetSize
            } else {
                scaledSize = UIFontMetrics(forTextStyle: style.uiTextStyle).scaledValue(
                    for: targetSize,
                    compatibleWith: traits
                )
            }
            return makeUIFont(size: scaledSize, weight: uiWeight, design: design)
        }

        /// Resolves the trait-scaled `UIFont` for an explicit `basePt`,
        /// applying `scale` before `UIFontMetrics.default` scales for
        /// `dynamicTypeSize` (or the current trait collection when `nil`).
        static func scaledUIFont(
            basePt: CGFloat,
            scale: CGFloat,
            weight: Font.Weight? = nil,
            design: Font.Design = .default,
            dynamicTypeSize: DynamicTypeSize? = nil
        ) -> UIFont {
            let targetSize = basePt * scale
            let uiWeight = uiFontWeight(weight)
            let traits = dynamicTypeSize.map {
                UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory($0))
            }
            // Identity at .large, scaledValue otherwise, as in
            // the semantic variant: metrics snap the exact
            // shell multiplier to half points at the default
            // category.
            let scaledSize: CGFloat
            if dynamicTypeSize == .large {
                scaledSize = targetSize
            } else {
                scaledSize = UIFontMetrics.default.scaledValue(
                    for: targetSize,
                    compatibleWith: traits
                )
            }
            return makeUIFont(size: scaledSize, weight: uiWeight, design: design)
        }

        private static func makeUIFont(
            size: CGFloat,
            weight: UIFont.Weight,
            design: Font.Design
        ) -> UIFont {
            switch design {
            case .monospaced:
                return UIFont.monospacedSystemFont(ofSize: size, weight: weight)
            case .rounded:
                let base = UIFont.systemFont(ofSize: size, weight: weight)
                if let descriptor = base.fontDescriptor.withDesign(.rounded) {
                    return UIFont(descriptor: descriptor, size: size)
                }
                return base
            case .serif:
                let base = UIFont.systemFont(ofSize: size, weight: weight)
                if let descriptor = base.fontDescriptor.withDesign(.serif) {
                    return UIFont(descriptor: descriptor, size: size)
                }
                return base
            default:
                return UIFont.systemFont(ofSize: size, weight: weight)
            }
        }

        private static func uiFontWeight(_ weight: Font.Weight?) -> UIFont.Weight {
            guard let weight else { return .regular }
            switch weight {
            case .ultraLight: return .ultraLight
            case .thin: return .thin
            case .light: return .light
            case .regular: return .regular
            case .medium: return .medium
            case .semibold: return .semibold
            case .bold: return .bold
            case .heavy: return .heavy
            case .black: return .black
            default: return .regular
            }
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
                view, &baseSizeAssociationKey
            ) as? NSNumber else { return nil }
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
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
        }
    #endif
}

// MARK: - Static lint policy (unscaled .font / fixed .system(size: ban)

/// Static source-scan guard rejecting raw `.font(` or fixed
/// `.system(size:` calls in SwiftUI view files so every screen
/// continues to scale through `.linkpointFont(_:)`.
enum UiFontScalePolicy {
    /// Files exempt from raw `.font(` scanning because they
    /// implement the font-scaling modifier itself.
    static let exemptFiles: Set<String> = [
        "UiFontScale.swift",
    ]

    /// Brand logotypes are exempt under WCAG 1.4.4 Resize Text;
    /// `LinkpointLogoFullView` in `MapRadarLogoAccessibility.swift`
    /// already scales via `@ScaledMetric` (`titleSize` / `subtitleSize`).
    static func isExemptLine(fileName: String, trimmedLine: String) -> Bool {
        if exemptFiles.contains(fileName) {
            return true
        }
        // Canvas GraphicsContext.draw needs a Text-returning
        // .font(_:); routing it through UiFontScale.font keeps
        // Dynamic Type scaling, so that form is compliant.
        if trimmedLine.contains(".font(UiFontScale.font(") {
            return true
        }
        if fileName == "MapRadarLogoAccessibility.swift"
            && (trimmedLine.contains("size: titleSize")
                || trimmedLine.contains("size: subtitleSize")) {
            return true
        }
        return false
    }

    /// Scan `(name, content)` source tuples and return
    /// `"<name>:<line>"` entries for every non-comment line
    /// containing raw `.font(` or `.system(size:` outside the
    /// explicit allowlist.
    static func rawFontViolations(
        sources: [(name: String, content: String)]
    ) -> [String] {
        var violations: [String] = []
        for source in sources {
            if exemptFiles.contains(source.name) { continue }
            var inBlockComment = false
            let lines = source.content.split(
                separator: "\n",
                omittingEmptySubsequences: false
            )
            for (index, rawLine) in lines.enumerated() {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if inBlockComment {
                    if trimmed.contains("*/") {
                        inBlockComment = false
                    }
                    continue
                }
                if trimmed.hasPrefix("/*") {
                    if !trimmed.contains("*/") {
                        inBlockComment = true
                    }
                    continue
                }
                if trimmed.hasPrefix("//") || trimmed.isEmpty {
                    continue
                }
                // Strip trailing line comments before scanning.
                let codePart: String
                if let commentRange = trimmed.range(of: "//") {
                    codePart = String(trimmed[..<commentRange.lowerBound])
                } else {
                    codePart = trimmed
                }
                if isExemptLine(fileName: source.name, trimmedLine: codePart) {
                    continue
                }
                if codePart.contains(".font(") || codePart.contains(".system(size:") {
                    violations.append("\(source.name):\(index + 1)")
                }
            }
        }
        return violations
    }
}

extension View {
    /// Semantic typography modifier that maps `style` to its
    /// Apple base point size, pairs it with the active
    /// `LayoutPack`'s `displayDesign` or `bodyDesign` (unless an
    /// explicit `design` override is provided), and scales by
    /// `linkpointTextScale` on top of style-specific Dynamic Type
    /// (`UIFontMetrics`) with zero compounding.
    func linkpointFont(
        _ style: LinkpointTextStyle,
        weight: Font.Weight? = nil,
        design: Font.Design? = nil,
        monospacedDigit: Bool = false
    ) -> some View {
        modifier(LinkpointTextStyleModifier(
            style: style,
            weight: weight,
            design: design,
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
        modifier(LinkpointTextStyleModifier(
            style: style,
            weight: weight,
            design: .monospaced,
            monospacedDigit: false
        ))
    }

    /// The shell-scaled font for an explicit base point size:
    /// reads the `linkpointTextScale` environment value the app
    /// root publishes from the saved settings, so the whole tree
    /// follows a scale change live. Optional `weight` and `design`
    /// override the default regular weight and layout body design.
    func linkpointFont(
        _ basePt: CGFloat,
        weight: Font.Weight? = nil,
        design: Font.Design? = nil,
        monospacedDigit: Bool = false
    ) -> some View {
        modifier(LinkpointFontModifier(
            basePt: basePt,
            weight: weight,
            design: design,
            monospacedDigit: monospacedDigit
        ))
    }
}

/// The modifier behind `.linkpointFont(_ style:weight:design:monospacedDigit:)`
/// and `.linkpointMonospacedFont(_ style:weight:)`: resolves the role's
/// base size and layout design from `@Environment(\.linkpointTheme)`
/// (unless an explicit `design` override is passed), observes live
/// `@Environment(\.dynamicTypeSize)`, and scales by
/// `@Environment(\.linkpointTextScale)`.
private struct LinkpointTextStyleModifier: ViewModifier {
    @Environment(\.linkpointTextScale) private var textScale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let style: LinkpointTextStyle
    let weight: Font.Weight?
    let design: Font.Design?
    let monospacedDigit: Bool

    func body(content: Content) -> some View {
        let resolvedDesign = design ?? style.design(for: theme.layout)
        content.font(UiFontScale.font(
            style: style,
            scale: textScale,
            weight: weight,
            design: resolvedDesign,
            monospacedDigit: monospacedDigit,
            dynamicTypeSize: dynamicTypeSize
        ))
    }
}

/// The modifier behind `.linkpointFont(_ basePt:weight:design:monospacedDigit:)`:
/// reads the shell scale, theme, and live `dynamicTypeSize` from the
/// environment and applies the scaled font. Each render re-derives from
/// the base point size — repeated switches never compound.
private struct LinkpointFontModifier: ViewModifier {
    @Environment(\.linkpointTextScale) private var textScale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let basePt: CGFloat
    let weight: Font.Weight?
    let design: Font.Design?
    let monospacedDigit: Bool

    func body(content: Content) -> some View {
        let resolvedDesign = design ?? theme.layout.bodyDesign
        content.font(UiFontScale.font(
            basePt: basePt,
            scale: textScale,
            weight: weight,
            design: resolvedDesign,
            monospacedDigit: monospacedDigit,
            dynamicTypeSize: dynamicTypeSize
        ))
    }
}

/// Session 1960 (iOS): Android ae1678ac routed the AR sheet's
/// metric-pill line height through `metadataLineHeight(...)`
/// (Theme.kt), backed by `clampMetadataFontSize` /
/// `clampMetadataLineHeight` (LayoutPacks.kt): when a pack's
/// `minMetadataDp` floor (terminal packs 12, others 0 --
/// already mirrored as `LayoutPack.minMetadataDp` in
/// LayoutModel.swift) raises a metadata font size, the line
/// height scales by the same ratio so monospaced lines are
/// not vertically clipped. iOS had the floor value but no
/// clamp seam. Translation: pt for sp; the host resolves
/// font size and line height as a pair through this policy
/// (never one without the other) before applying Dynamic
/// Type on top. Android asymmetries preserved and flagged:
/// a zero/negative font size is raised to the floor by the
/// font clamp yet leaves the line height unscaled (its
/// `fontSize <= 0` guard), and a negative line height scales
/// proportionally rather than being sanitised. Non-finite
/// inputs are the one iOS addition: unchanged, never NaN out.
enum MetadataTypographyFloorPolicy {
    /// Font size raised to the pack floor when below it;
    /// unchanged when the floor is off (<= 0), the size is
    /// non-finite, or it already meets the floor.
    static func clampedFontSizePt(
        sizePt: Double, minMetadataPt: Int
    ) -> Double {
        guard minMetadataPt > 0, sizePt.isFinite else {
            return sizePt
        }
        let floor = Double(minMetadataPt)
        return sizePt < floor ? floor : sizePt
    }

    /// Line height scaled by floor/fontSize exactly when the
    /// font clamp raises the size; unchanged when the floor
    /// is off, either input is non-finite, the font size is
    /// non-positive, or it already meets the floor.
    static func clampedLineHeightPt(
        fontSizePt: Double, lineHeightPt: Double,
        minMetadataPt: Int
    ) -> Double {
        guard minMetadataPt > 0, fontSizePt.isFinite,
              lineHeightPt.isFinite else {
            return lineHeightPt
        }
        let floor = Double(minMetadataPt)
        guard fontSizePt > 0, fontSizePt < floor else {
            return lineHeightPt
        }
        return lineHeightPt * (floor / fontSizePt)
    }
}

/// Session 1961 (iOS): Android ae1678ac routed its last raw
/// `LocalDensity.current.fontScale` layout-guard reads
/// (DestinationsGuidePane, WorldViewportAndOverlayHost
/// chat-bar threshold) through `currentEffectiveFontScale()`
/// (Theme.kt): `effectiveFontScale(fontScale, largeType)`
/// floors the scale at `LARGE_TYPE_FONT_SCALE_FLOOR` (1.35)
/// when large type is on, preserving any higher OS font
/// scale, and is the identity otherwise. iOS had no seam
/// (search effectiveFontScale / largeType: 0). Translation:
/// the host passes its system font scale (Dynamic Type /
/// shell multiplier as the surface already derives it) and
/// its large-type flag -- iOS has no separate large-type
/// setting yet, so which setting drives the flag is the
/// host's call, never guessed here. Android behaviour
/// preserved: a zero/negative scale under large type still
/// floors to 1.35 (its bare `maxOf`). Non-finite is the one
/// iOS addition: unchanged, never silently floored to 1.35
/// (Swift `max(.nan, 1.35)` would hide the garbage).
enum EffectiveFontScalePolicy {
    /// Android `LARGE_TYPE_FONT_SCALE_FLOOR`.
    static let largeTypeFontScaleFloor: Double = 1.35

    /// Effective scale for responsive layout guards:
    /// floored at 1.35 under large type, identity otherwise.
    static func effectiveFontScale(
        fontScale: Double, largeTypeEnabled: Bool
    ) -> Double {
        guard largeTypeEnabled, fontScale.isFinite else {
            return fontScale
        }
        return max(fontScale, largeTypeFontScaleFloor)
    }
}

/// Mirror cycle 1106 (iOS): Android 9a22c0f3 routed the
/// last raw `LocalDensity.current.fontScale` layout-guard
/// reads (minimap overlay + viewport host, top-center
/// banner slot, block-keypad axis stack + preset grid)
/// through `currentEffectiveFontScale()`, so in-app Large
/// Type (floor 1.35, s1961 `EffectiveFontScalePolicy`)
/// actually trips those breakpoints; it also moved chat
/// top-banner vertical padding from literals to density
/// tokens (compact/micro, STANDARD-identical 6/4). iOS
/// audit @a39b7c50: the floor existed but no breakpoint
/// consumed it (bannerStartPadding / shouldStackAxisButtons
/// / TwoByTwo / minimapChrome / chat_reconnecting_banner
/// searches: 0; compactSpacing only in docs). This is the
/// pure verdict layer; hosts (minimap overlay, top banner
/// slot, keypad, chat banners) and the density-token
/// producer remain owed and must feed measured widths
/// inside the safe area, the shell/Dynamic Type scale the
/// surface already derives, and the large-type flag --
/// which setting drives that flag is still the host's
/// call, never guessed here. Unknown/non-finite width is
/// never "narrow" (Android always had a measured width;
/// iOS must not collapse chrome on an unmeasured pass).
/// Non-finite scale never trips a breakpoint (the s1961
/// garbage rule, carried through).
enum LargeTypeBreakpointPolicy {
    /// Android top-banner + keypad axis-stack threshold.
    static let largeFontBreakpoint: Double = 1.5
    /// Android keypad preset-grid threshold. Note the
    /// 1.35 large-type floor alone trips this arm.
    static let presetGridFontBreakpoint: Double = 1.3
    /// Android top-banner narrow-container breakpoint.
    static let bannerNarrowWidthPt: Double = 340
    static let bannerWideStartPaddingPt: Double = 64
    static let bannerStartPaddingPt: Double = 12
    /// Android keypad narrow screen/container breakpoints.
    static let keypadNarrowScreenWidthPt: Double = 360
    static let keypadNarrowContainerWidthPt: Double = 320

    private static func effective(
        fontScale: Double, largeTypeEnabled: Bool
    ) -> Double {
        EffectiveFontScalePolicy.effectiveFontScale(
            fontScale: fontScale,
            largeTypeEnabled: largeTypeEnabled)
    }

    private static func isNarrow(
        _ widthPt: Double?, below breakpoint: Double
    ) -> Bool {
        guard let widthPt, widthPt.isFinite else {
            return false
        }
        return widthPt < breakpoint
    }

    /// Minimap chrome-metrics font-scale input: the
    /// effective scale, never the raw system scale. The
    /// floor is idempotent, so a callee that also pairs
    /// scale + large-type flag (Android computeMinimap
    /// ChromeMetrics does) sees no double floor.
    static func minimapChromeFontScale(
        fontScale: Double, largeTypeEnabled: Bool
    ) -> Double {
        effective(
            fontScale: fontScale,
            largeTypeEnabled: largeTypeEnabled)
    }

    /// Top-center banner leading padding: 64pt when the
    /// effective scale reaches 1.5 or the container is
    /// narrower than 340pt, else 12pt.
    static func topBannerStartPaddingPt(
        containerWidthPt: Double?,
        fontScale: Double,
        largeTypeEnabled: Bool
    ) -> Double {
        let scale = effective(
            fontScale: fontScale,
            largeTypeEnabled: largeTypeEnabled)
        if (scale.isFinite && scale >= largeFontBreakpoint)
            || isNarrow(
                containerWidthPt,
                below: bannerNarrowWidthPt) {
            return bannerWideStartPaddingPt
        }
        return bannerStartPaddingPt
    }

    /// Block-keypad axis buttons stack vertically once
    /// the effective scale reaches 1.5. Large type alone
    /// (floor 1.35) does NOT stack them -- verbatim.
    static func shouldStackKeypadAxisButtons(
        fontScale: Double, largeTypeEnabled: Bool
    ) -> Bool {
        let scale = effective(
            fontScale: fontScale,
            largeTypeEnabled: largeTypeEnabled)
        return scale.isFinite
            && scale >= largeFontBreakpoint
    }

    /// Block-keypad preset row uses the two-by-two grid
    /// for more than three presets when narrow (screen
    /// <360pt or container <320pt) or the effective
    /// scale reaches 1.3 -- which the 1.35 large-type
    /// floor trips on its own. Android dropped its old
    /// max(raw, effective) here; effective alone governs.
    static func shouldUseTwoByTwoPresetGrid(
        screenWidthPt: Double?,
        containerWidthPt: Double?,
        fontScale: Double,
        largeTypeEnabled: Bool,
        presetCount: Int
    ) -> Bool {
        guard presetCount > 3 else { return false }
        let scale = effective(
            fontScale: fontScale,
            largeTypeEnabled: largeTypeEnabled)
        return isNarrow(
                screenWidthPt,
                below: keypadNarrowScreenWidthPt)
            || isNarrow(
                containerWidthPt,
                below: keypadNarrowContainerWidthPt)
            || (scale.isFinite
                && scale >= presetGridFontBreakpoint)
    }

    /// Chat top banners whose vertical padding Android
    /// moved onto density tokens. Horizontal padding
    /// stays listSpacing for all three.
    enum ChatTopBanner {
        case reconnecting
        case incomingCall
        case incomingCallFeedback
    }

    /// Vertical padding token role per banner:
    /// reconnecting + incoming-call use compactSpacing,
    /// incoming-call feedback uses microSpacing.
    static func chatBannerUsesMicroSpacing(
        _ banner: ChatTopBanner
    ) -> Bool {
        banner == .incomingCallFeedback
    }

    /// Resolved vertical padding from the host's density
    /// tokens. Garbage token values fall back to the
    /// STANDARD-identical Android literals the tokens
    /// replaced: compact 6pt, micro 4pt.
    static func chatBannerVerticalPaddingPt(
        _ banner: ChatTopBanner,
        compactSpacingPt: Double,
        microSpacingPt: Double
    ) -> Double {
        if chatBannerUsesMicroSpacing(banner) {
            return microSpacingPt.isFinite
                && microSpacingPt >= 0
                ? microSpacingPt : 4
        }
        return compactSpacingPt.isFinite
            && compactSpacingPt >= 0
            ? compactSpacingPt : 6
    }
}

// Session 2015: chat-banner density-token consumer.
// The s2011 producer + s2012 resolved-layout host now
// feed the c1106 chat top banners directly by layout
// pack key, so a banner host no longer hand-supplies
// compact/micro values. Unknown/nil/blank keys keep
// the STANDARD-identical literals Android replaced
// (vertical compact 6 / micro 4, horizontal list 10),
// never a guessed profile. Compact-density forcing is
// the producer's rule, passed through verbatim.
// UNVERIFIED-ON-APPLE.

extension LargeTypeBreakpointPolicy {
    /// Vertical padding for a chat top banner in the
    /// resolved layout pack: compactSpacing, or
    /// microSpacing for incoming-call feedback.
    static func chatBannerVerticalPaddingPt(
        _ banner: ChatTopBanner,
        forLayoutKey key: String?,
        compactDensityEnabled: Bool = false
    ) -> Double {
        guard let tokens = DensityTokenPolicy.tokens(
            forLayoutKey: key,
            compactDensityEnabled: compactDensityEnabled)
        else {
            return chatBannerUsesMicroSpacing(banner)
                ? 4 : 6
        }
        return chatBannerVerticalPaddingPt(
            banner,
            compactSpacingPt: tokens.compactSpacingPt,
            microSpacingPt: tokens.microSpacingPt)
    }

    /// Horizontal padding for every chat top banner:
    /// listSpacing in the resolved layout pack
    /// (Android verbatim), STANDARD 10pt fallback.
    static func chatBannerHorizontalPaddingPt(
        forLayoutKey key: String?,
        compactDensityEnabled: Bool = false
    ) -> Double {
        guard let tokens = DensityTokenPolicy.tokens(
            forLayoutKey: key,
            compactDensityEnabled: compactDensityEnabled),
            tokens.listSpacingPt.isFinite,
            tokens.listSpacingPt >= 0
        else { return 10 }
        return tokens.listSpacingPt
    }
}

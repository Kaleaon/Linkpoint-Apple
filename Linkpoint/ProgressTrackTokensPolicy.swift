// Mirror cycle 581 — progress track tokens and the
// ThemedCard kit migration, iOS translation of Android
// PR #640 (merge e63c6fe3, head 0219763a, 8 files
// +246/-95), newest substantive landing in
// b576dba4..e63c6fe3. Unshipped on Android (no
// v2.0.0.575 tag; merged 2026-12-14T17:27Z).
//
// Android: LookResolver.trackShapeFor resolves a
// progressTrackShape for all 21 packs; linear/stacked
// tracks default to it (shape optional override) and
// border with controlBorderWidth, not fixed 1dp; call
// sites drop MaterialTheme.shapes overrides; state
// block, skeletons, async failure card, inline banner
// and destination cards migrate raw bordered Surface
// to ThemedCard — badgeShape icon boxes, tileShape log
// boxes, progressTrackShape skeleton bars, semantic
// border alpha 0.45 only when the look is bordered,
// accent bars error/offline, compact two-column
// padding plus single-line ellipsis.
//
// iOS before: progressTrackShape/trackShape search
// 0/0 at c17662fa. CardStyle + ThemedCard chrome exist
// (cycle 544); this adds the track token + kit plan,
// no duplication. Cycle-578 stale kind kept — Android
// diff has no STALE and must not regress it.
//
// iOS parameters: touch 44pt rows, single window,
// safe areas shell-owned, Dynamic Type ellipsis,
// VoiceOver progress value, leading-edge accent (RTL
// flips). No macOS code/settings. Defects not copied:
// 999dp pill literal (radius = height/2 here), NaN
// corner/progress propagation (sanitised), inflow-only
// accent asymmetry, source-grep tests.

import Foundation

enum ProgressTrackTokensPolicy {
    static let linearTrackHeight = 6.0
    static let stackedTrackHeight = 16.0
    static let minimumSegmentWidth = 3.0
    static let minimumTouchTargetPoints = 44.0
    static let semanticBorderAlpha = 0.45
    static let errorContainerAlpha = 0.28
    static let stateIconBoxSize = 44.0

    enum TrackShape: Equatable {
        case rectangle
        case pill
        case chamfer(cut: Double)
        case rounded(radius: Double)
    }

    private static func sanitised(_ value: Double) -> Double {
        value.isFinite && value > 0 ? value : 0
    }

    /// Android trackShapeFor, exact table over the
    /// twelve-case CardStyle (s1767); cornerSmall
    /// in points. Sharp bevel reads as cornerSmall
    /// 0 here (win95 0/0 exact; Android also checks
    /// cornerMedium).
    static func progressTrackShape(
        card: CardStyle, cornerSmall: Double
    ) -> TrackShape {
        let corner = sanitised(cornerSmall)
        switch card {
        case .flat:
            return .rectangle
        case .cap, .tonal:
            return .pill
        case .chamfer:
            return .chamfer(cut: max(corner, 4))
        case .box, .crt, .rule, .quiet:
            return corner == 0
                ? .rectangle : .rounded(radius: corner)
        case .bevel:
            if corner == 0 { return .rectangle }
            return corner >= 10
                ? .pill : .rounded(radius: max(corner, 6))
        case .soft, .gloss, .frosted:
            return corner >= 10
                ? .pill : .rounded(radius: max(corner, 6))
        }
    }

    /// Pill radius height/2; chamfer/rounded clamp to
    /// height/2 so a 6pt track cannot self-intersect.
    static func resolvedRadius(
        shape: TrackShape, height: Double
    ) -> Double {
        let h = sanitised(height)
        guard h > 0 else { return 0 }
        switch shape {
        case .rectangle:
            return 0
        case .pill:
            return h / 2
        case .chamfer(let cut):
            return min(sanitised(cut), h / 2)
        case .rounded(let radius):
            return min(sanitised(radius), h / 2)
        }
    }

    struct TrackChrome: Equatable {
        var shape: TrackShape
        var height: Double
        /// Floors at 1: PR #640 asserts
        /// controlBorderWidth >= 1; outline is a WCAG
        /// non-text cue and must not vanish.
        var borderWidth: Double
        var radius: Double
        var minimumRowHeight: Double
    }

    static func trackChrome(
        card: CardStyle, cornerSmall: Double,
        controlBorderWidth: Double, stacked: Bool,
        shapeOverride: TrackShape? = nil
    ) -> TrackChrome {
        let shape = shapeOverride ?? progressTrackShape(
            card: card, cornerSmall: cornerSmall
        )
        let height = stacked
            ? stackedTrackHeight : linearTrackHeight
        return TrackChrome(
            shape: shape, height: height,
            borderWidth: max(sanitised(controlBorderWidth), 1),
            radius: resolvedRadius(shape: shape, height: height),
            minimumRowHeight: minimumTouchTargetPoints
        )
    }

    static func clampedProgress(_ progress: Double) -> Double {
        progress.isFinite ? min(max(progress, 0), 1) : 0
    }

    /// Stacked segments: bad fractions drop, survivors
    /// keep 3pt minimum, total never exceeds track.
    static func segmentWidths(
        fractions: [Double], trackWidth: Double
    ) -> [Double] {
        let width = sanitised(trackWidth)
        guard width > 0 else { return fractions.map { _ in 0 } }
        var remaining = width
        return fractions.map { fraction in
            guard fraction.isFinite, fraction > 0,
                  remaining > 0 else { return 0 }
            let granted = min(
                max(fraction * width, minimumSegmentWidth),
                remaining
            )
            remaining -= granted
            return granted
        }
    }

    // MARK: - ThemedCard kit migration

    enum StateKind: Equatable {
        case empty, loading, error, offline, stale
    }

    enum ContainerRole: Equatable {
        case themedDefault
        case errorContainer(alpha: Double)
        case errorContainerSolid
        case primaryContainerSolid
    }

    enum AccentRole: Equatable {
        case none, error, warning, primary
    }

    struct KitCardPlan: Equatable {
        var container: ContainerRole
        /// Nil when borderless (flat/cap/tonal).
        var semanticBorderWidth: Double?
        var semanticBorderAlpha: Double
        var useDefaultBorder: Bool
        var accent: AccentRole
        var accentOnLeadingEdge: Bool
        var iconBoxUsesBadgeShape: Bool
        var detailBoxUsesTileShape: Bool
        var skeletonBarShape: TrackShape
    }

    private static func lookIsBordered(_ card: CardStyle) -> Bool {
        switch card {
        case .flat, .cap, .tonal: return false
        default: return true
        }
    }

    private static func plan(
        card: CardStyle, cornerSmall: Double,
        controlBorderWidth: Double,
        container: ContainerRole, accent: AccentRole,
        useDefaultBorder: Bool
    ) -> KitCardPlan {
        KitCardPlan(
            container: container,
            semanticBorderWidth: lookIsBordered(card)
                ? max(sanitised(controlBorderWidth), 1) : nil,
            semanticBorderAlpha: semanticBorderAlpha,
            useDefaultBorder: useDefaultBorder,
            accent: accent, accentOnLeadingEdge: true,
            iconBoxUsesBadgeShape: true,
            detailBoxUsesTileShape: true,
            skeletonBarShape: progressTrackShape(
                card: card, cornerSmall: cornerSmall
            )
        )
    }

    /// State block: error 0.28 container + semantic
    /// border + error accent, default border off;
    /// offline/stale warning accent (stale never
    /// ok/live, cycle 578); empty/loading plain.
    static func stateBlockPlan(
        kind: StateKind, card: CardStyle,
        cornerSmall: Double, controlBorderWidth: Double
    ) -> KitCardPlan {
        switch kind {
        case .error:
            return plan(
                card: card, cornerSmall: cornerSmall,
                controlBorderWidth: controlBorderWidth,
                container: .errorContainer(
                    alpha: errorContainerAlpha
                ),
                accent: .error, useDefaultBorder: false
            )
        case .offline, .stale:
            return plan(
                card: card, cornerSmall: cornerSmall,
                controlBorderWidth: controlBorderWidth,
                container: .themedDefault, accent: .warning,
                useDefaultBorder: true
            )
        case .empty, .loading:
            return plan(
                card: card, cornerSmall: cornerSmall,
                controlBorderWidth: controlBorderWidth,
                container: .themedDefault, accent: .none,
                useDefaultBorder: true
            )
        }
    }

    /// Async failure / inline banner: solid semantic
    /// container, default border off, semantic accent.
    static func asyncBannerPlan(
        isError: Bool, card: CardStyle,
        cornerSmall: Double, controlBorderWidth: Double
    ) -> KitCardPlan {
        plan(
            card: card, cornerSmall: cornerSmall,
            controlBorderWidth: controlBorderWidth,
            container: isError
                ? .errorContainerSolid
                : .primaryContainerSolid,
            accent: isError ? .error : .primary,
            useDefaultBorder: false
        )
    }

    struct CompactCardPadding: Equatable {
        var leading: Double
        var trailing: Double
        var vertical: Double
        var maximumLines: Int
        var truncatesWithEllipsis: Bool
    }

    /// Two-column cards: leading 8 when accent bar
    /// eats width else 12; trailing 12, vertical 8,
    /// one line ellipsised (Dynamic Type safeguard).
    static func compactCardPadding(
        accentBarWidth: Double
    ) -> CompactCardPadding {
        CompactCardPadding(
            leading: sanitised(accentBarWidth) > 0 ? 8 : 12,
            trailing: 12, vertical: 8,
            maximumLines: 1, truncatesWithEllipsis: true
        )
    }
}

// Session 1948 (Android 9ceb8180 wave31): a
// state block (loading / error / empty) hosted
// in an unbounded-height parent -- a lazy-list
// row is the Android case -- must not run its
// own vertical scroll. Compose throws on
// infinite max-height constraints; the SwiftUI
// analogue is a nested ScrollView inside a
// List / LazyVStack row, which collapses or
// fights the parent scroll. Only scroll when
// the host measured a bounded height; otherwise
// the block lays out at intrinsic height and
// the parent owns scrolling. This is distinct
// from CompactHeightSheetScrollPolicy: that
// unifies a whole sheet body under 480 pt,
// this guards one state block's own scroll at
// any bounded height. Garbage heights (nil,
// non-finite, zero, negative) are unbounded.
// UNVERIFIED-ON-APPLE.
enum StateBlockScrollPolicy {
    struct Decision: Equatable {
        /// Wrap the block content in its own
        /// vertical ScrollView.
        let usesOwnScroll: Bool
        /// Lay out at intrinsic height; the
        /// parent (list / sheet) scrolls.
        let parentOwnsScroll: Bool
    }

    static func decision(
        scrollable: Bool,
        boundedHeightPt: Double?
    ) -> Decision {
        let bounded = boundedHeightPt.map {
            $0.isFinite && $0 > 0
        } ?? false
        let own = scrollable && bounded
        return Decision(
            usesOwnScroll: own,
            parentOwnsScroll: !own)
    }
}

// Mirror cycle 1060 — state-block host wiring
// seam over StateBlockScrollPolicy (s1948).
// Hosts declare their context instead of
// passing a raw height: a lazy-list row or an
// unknown host is unbounded by declaration, so
// a stray finite measurement there must not
// re-enable a nested ScrollView. Only a
// bounded sheet host may own-scroll, and its
// effective height is the measured height
// minus the bottom safe-area inset and the
// keyboard height (iOS single-window params:
// safe areas and keyboard are shell-owned, the
// block never insets itself). Garbage insets
// count as zero; an effective height at or
// below zero is unbounded. Scroll indicators,
// the height cap, the scroll gesture, and the
// VoiceOver adjustable action exist only when
// the block own-scrolls; otherwise the parent
// list/sheet gesture and scrolling apply.
// UNVERIFIED-ON-APPLE.
enum StateBlockScrollHostPolicy {
    enum HostContext: Equatable {
        /// Sheet/pane host that measured a
        /// bounded height for the block.
        case boundedSheet
        /// List / LazyVStack row: unbounded,
        /// parent owns scrolling.
        case lazyListRow
        /// Host did not declare a bound:
        /// treated as unbounded.
        case unknown
    }

    struct Plan: Equatable {
        let usesOwnScroll: Bool
        let parentOwnsScroll: Bool
        /// Height the block may cap itself to
        /// when own-scrolling; nil = intrinsic.
        let effectiveBoundedHeightPt: Double?
        let showsScrollIndicators: Bool
        let capsHeightToEffectiveBound: Bool
        let scrollGestureEnabled: Bool
        let accessibilityAdjustable: Bool
    }

    private static func sanitisedInset(
        _ value: Double
    ) -> Double {
        value.isFinite && value > 0 ? value : 0
    }

    static func plan(
        host: HostContext,
        scrollable: Bool,
        measuredHeightPt: Double?,
        safeAreaBottomPt: Double = 0,
        keyboardHeightPt: Double = 0
    ) -> Plan {
        var effective: Double?
        if host == .boundedSheet,
           let measured = measuredHeightPt,
           measured.isFinite, measured > 0 {
            let remaining = measured
                - sanitisedInset(safeAreaBottomPt)
                - sanitisedInset(keyboardHeightPt)
            effective = remaining > 0 ? remaining : nil
        }
        let decision = StateBlockScrollPolicy.decision(
            scrollable: scrollable,
            boundedHeightPt: effective)
        let own = decision.usesOwnScroll
        return Plan(
            usesOwnScroll: own,
            parentOwnsScroll: decision.parentOwnsScroll,
            effectiveBoundedHeightPt: effective,
            showsScrollIndicators: own,
            capsHeightToEffectiveBound: own,
            scrollGestureEnabled: own,
            accessibilityAdjustable: own)
    }
}

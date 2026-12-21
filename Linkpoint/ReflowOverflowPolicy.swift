// Linkpoint for iOS — reflow / overflow policy (mirror cycle 498).
//
// Translation of Android PR #257 ("Implement FlowRow reflow, overflow
// menus, and single-axis scrollable panels", merge 4b59010c) into iOS
// parameters: SwiftUI single-window phone/tablet, touch input, safe
// areas / notch, Dynamic Type instead of Android fontScale, and the
// 44pt HIG touch-target floor (D90.1) instead of Android's 48dp.
//
// The wrapping geometry itself already exists on iOS as
// `WrappingFlowLayout` (the FlowRow analogue); what PR #257 adds and iOS
// lacked is the decision layer around it: when secondary header actions
// collapse into an overflow menu, which actions stay inline, how panels
// scroll on a single axis without nested-scroll traps, and the text
// line limits that keep controls reachable at compact widths and large
// text sizes (WCAG 2.2 SC 1.4.4 Resize Text, SC 1.4.10 Reflow).
//
// Deliberately Foundation-only so `LinkpointCore` compiles it and
// `LinkpointTests` unit-tests it under `swift test` (Appetize step 8);
// the SwiftUI surfaces consume these decisions (live wiring owed).
//
// Defects in the Android original that are NOT copied:
// - `shouldCollapseHeaderActions` compared the raw window width; on iOS
//   the caller must pass the safe-area-adjusted available width, and a
//   non-positive / non-finite width collapses (fail-safe) instead of
//   comparing false and clipping.
// - A non-finite or sub-1.0 font scale is clamped, never trusted raw.
// - Overflow actions carry an explicit enabled state and a stable
//   identifier; duplicate identifiers are de-duplicated (first wins)
//   instead of rendering two menu rows with the same test tag.
// - An empty overflow set never shows a menu trigger.

import Foundation

/// One action that may render inline or inside an overflow menu.
struct ReflowOverflowAction: Equatable, Sendable {
    enum Placement: Equatable, Sendable {
        /// Always inline, even when collapsed (Android: the balance pill,
        /// the 48dp Chat / Teleport primary buttons).
        case primary
        /// Inline when expanded, overflow menu when collapsed.
        case secondary
    }

    /// Stable identifier, used as the accessibility identifier / test tag
    /// (Android preserved `testTag`s such as `topbar_notifications_menu_item`
    /// across the collapse so automation survives reflow).
    let identifier: String
    /// Localization key for the visible title; never a hardcoded string.
    let titleKey: String
    let placement: Placement
    let isDestructive: Bool
    let isEnabled: Bool

    init(
        identifier: String,
        titleKey: String,
        placement: Placement = .secondary,
        isDestructive: Bool = false,
        isEnabled: Bool = true
    ) {
        self.identifier = identifier
        self.titleKey = titleKey
        self.placement = placement
        self.isDestructive = isDestructive
        self.isEnabled = isEnabled
    }
}

/// Result of partitioning actions for the current layout state.
struct ReflowActionPartition: Equatable, Sendable {
    let inline: [ReflowOverflowAction]
    let overflow: [ReflowOverflowAction]

    /// The overflow ("more") trigger renders only when something is
    /// actually inside it; Android always rendered the trigger in the
    /// collapsed header even if a future edit emptied the menu.
    var showsOverflowTrigger: Bool { !overflow.isEmpty }
}

/// How a panel body may scroll. PR #257's rule is single-axis: one
/// vertical scroll owner per panel, no nested vertical scrollers, and
/// horizontal chip/button strips become wrapping flow rows instead of
/// horizontal scroll traps.
enum ReflowPanelScrollPlan: Equatable, Sendable {
    /// Body does not scroll; content must fit or wrap.
    case none
    /// The panel body is the single vertical scroll owner; inner lists
    /// render as plain non-scrolling stacks.
    case singleVertical
    /// A would-be nested vertical scroller is flattened into the outer
    /// single-axis scroller (Android replaced nested `LazyColumn`s with
    /// plain `Column`s inside scrollable panels).
    case flattenNested
    /// A horizontal strip wraps via `WrappingFlowLayout` instead of
    /// scrolling sideways.
    case flowWrap
}

enum ReflowOverflowPolicy {
    /// Android collapses secondary header actions below the
    /// 840dp wide breakpoint (declutter slice 5, c383a0f6;
    /// was 420dp, which left six actions on foldable /
    /// split-view widths). On iOS this is compared against
    /// the safe-area-adjusted available width in points.
    static let collapseWidthThreshold: Double = 840
    /// Android collapses above fontScale 1.3; the iOS caller passes the
    /// Dynamic Type scale factor relative to the default text size.
    static let collapseTextScaleThreshold: Double = 1.3
    /// iOS touch-target floor (HIG, D90.1) — not Android's 48dp.
    static let minTouchTarget: Double = 44
    /// Flow-row spacing, matching `WrappingFlowLayout` defaults.
    static let flowHorizontalSpacing: Double = 8
    static let flowVerticalSpacing: Double = 8
    /// Text line limits from PR #257: panel/radio titles wrap to 2,
    /// summaries to 3, status copy to 4 — never single-line clipping.
    static let titleLineLimit = 2
    static let summaryLineLimit = 3
    static let statusLineLimit = 4

    /// Whether secondary actions collapse into the overflow menu.
    ///
    /// - Parameters:
    ///   - availableWidth: safe-area-adjusted width in points. A
    ///     non-positive or non-finite width (layout not yet measured)
    ///     collapses, so controls stay reachable instead of clipped.
    ///   - textScale: Dynamic Type scale factor; clamped to >= 1.0,
    ///     non-finite treated as 1.0.
    static func shouldCollapseHeaderActions(
        availableWidth: Double,
        textScale: Double
    ) -> Bool {
        guard availableWidth.isFinite, availableWidth > 0 else { return true }
        let scale = textScale.isFinite ? max(textScale, 1.0) : 1.0
        return availableWidth < collapseWidthThreshold
            || scale > collapseTextScaleThreshold
    }

    /// Partition actions into inline vs overflow for the layout state.
    /// Order is preserved within each group; duplicate identifiers keep
    /// the first occurrence; blank identifiers are dropped (they cannot
    /// carry a stable accessibility identifier). Disabled actions are
    /// retained in place so their state stays discoverable.
    static func partition(
        _ actions: [ReflowOverflowAction],
        collapsed: Bool
    ) -> ReflowActionPartition {
        var seen: Set<String> = []
        var inline: [ReflowOverflowAction] = []
        var overflow: [ReflowOverflowAction] = []
        for action in actions {
            let id = action.identifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, seen.insert(id).inserted else { continue }
            if collapsed && action.placement == .secondary {
                overflow.append(action)
            } else {
                inline.append(action)
            }
        }
        return ReflowActionPartition(inline: inline, overflow: overflow)
    }

    /// Scroll plan for a panel body.
    ///
    /// - Parameters:
    ///   - scrollableBody: the panel opts into a scrollable body
    ///     (Android `ThemedToolPanel(scrollableBody:)`).
    ///   - hasNestedVerticalScroller: an inner list would scroll
    ///     vertically inside the body — flattened, never nested.
    ///   - hasHorizontalStrip: a chip/button strip would scroll
    ///     horizontally — wrapped as a flow row instead.
    static func panelScrollPlan(
        scrollableBody: Bool,
        hasNestedVerticalScroller: Bool,
        hasHorizontalStrip: Bool
    ) -> ReflowPanelScrollPlan {
        if hasHorizontalStrip { return .flowWrap }
        if scrollableBody && hasNestedVerticalScroller { return .flattenNested }
        if scrollableBody { return .singleVertical }
        if hasNestedVerticalScroller { return .singleVertical }
        return .none
    }
}

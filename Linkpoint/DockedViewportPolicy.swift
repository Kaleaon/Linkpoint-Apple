// Mirror cycle 569 — iOS translation of Android PR #531
// (merge 4f85235d) "Promote QuickPrefs and Camera Controls
// to unified draggable docked viewport host", at contract/
// policy level in iOS parameters: touch-first single-window
// phone/tablet SwiftUI scene, safe areas/notch + home
// indicator, software keyboard, strict scene lifecycle and
// background limits, iOS sandbox/entitlements — no Android
// or macOS shell code copied. The 3D viewport stays live and
// interactive above the dock: no scrim, no modal sheet for
// live-preview tools.
//
// Contract mirrored: QuickPrefs and Camera Controls join the
// non-modal docked host; non-visual tools (tools menu,
// voice mixer, RLVA audit, Lovense control) stay modal;
// AO docks too (cycle 572 alignment: Android head classifies
// AO as DOCKED_VIEWPORT in WorldScreen — the #531 PR body's
// modal claim was stale, reconciled cycle 570);
// three detents peek/compact (36%)/expanded (56%) with peek
// 112pt default, compact floor 180, expanded floor 240,
// velocity-aware snap (600/s), tap-to-cycle handle, peek
// toggle restoring the last non-peek detent, header chevron
// synchronised with peek, and a viewport-proportional action
// sheet cap (56%, floor 240, fallback 420).
//
// Origin defects NOT copied (docs/MIRROR-CYCLE-569.md):
// floors can exceed a short viewport (240 of 300 = 80%,
// covering the scene the dock exists to preserve — here
// heights are capped to the safe-area/keyboard-available
// height and ordering peek <= compact <= expanded holds);
// NaN/infinite height or velocity propagates through
// comparisons and lands on expanded (here: sanitised to
// typed fallbacks); fling threshold mixes px/s velocity
// with dp heights, so it varies with density (here: pt/s
// against pt heights); tap cycle jumps peek -> expanded,
// skipping compact (here: peek -> compact -> expanded ->
// peek); peek restore defaults to expanded when no non-peek
// detent was recorded (here: compact, the opening detent).

import Foundation

/// Which host a world tool mounts in.
enum DockedHostKind: Equatable {
    /// Non-modal dock over the live 3D viewport, no scrim.
    case dockedViewport
    /// Modal sheet; the scene behind it is not interactive.
    case modalSheet
}

/// World tools named by the mirrored contract. Live-preview
/// tools dock; non-visual tools stay modal.
enum DockedWorldTool: Equatable, CaseIterable {
    case quickPrefs
    case cameraControls
    case phototools
    case eepEditor
    case poser
    case bodyShape
    case buildStudio
    case toolsMenu
    case ao
    case voiceMixer
    case rlvaAudit
    case lovenseControl

    var hostKind: DockedHostKind {
        switch self {
        case .quickPrefs, .cameraControls, .phototools, .eepEditor,
             .poser, .bodyShape, .buildStudio, .ao:
            return .dockedViewport
        case .toolsMenu, .voiceMixer, .rlvaAudit, .lovenseControl:
            return .modalSheet
        }
    }

    /// Docked tools keep the upper viewport interactive:
    /// no dimming scrim is ever presented for them.
    var presentsScrim: Bool { hostKind == .modalSheet }
}

enum DockedViewportDetent: Equatable, CaseIterable {
    case peek
    case compact
    case expanded

    /// VoiceOver adjustable-action / tap order.
    var nextInCycle: DockedViewportDetent {
        switch self {
        case .peek: return .compact
        case .compact: return .expanded
        case .expanded: return .peek
        }
    }

    var previousInCycle: DockedViewportDetent {
        switch self {
        case .peek: return .expanded
        case .compact: return .peek
        case .expanded: return .compact
        }
    }
}

/// Layout inputs in iOS points, from the single window's
/// geometry: full height, safe-area insets (notch / Dynamic
/// Island top, home indicator bottom) and the software
/// keyboard height when it overlaps the dock.
struct DockedViewportGeometry: Equatable {
    var windowHeight: Double
    var topSafeInset: Double
    var bottomSafeInset: Double
    var keyboardHeight: Double

    init(windowHeight: Double, topSafeInset: Double = 0,
         bottomSafeInset: Double = 0, keyboardHeight: Double = 0) {
        self.windowHeight = windowHeight
        self.topSafeInset = topSafeInset
        self.bottomSafeInset = bottomSafeInset
        self.keyboardHeight = keyboardHeight
    }

    /// Height the dock may occupy without covering the top
    /// safe area or sliding under the keyboard. The keyboard
    /// already covers the bottom safe area, so the larger of
    /// the two is subtracted, never both.
    var availableHeight: Double {
        let window = DockedViewportPolicy.sanitised(windowHeight)
        guard window > 0 else { return 0 }
        let top = max(0, DockedViewportPolicy.sanitised(topSafeInset))
        let bottom = max(
            max(0, DockedViewportPolicy.sanitised(bottomSafeInset)),
            max(0, DockedViewportPolicy.sanitised(keyboardHeight)))
        return max(0, window - top - bottom)
    }
}

enum DockedViewportPolicy {
    static let compactFraction = 0.36
    static let expandedFraction = 0.56
    static let defaultPeekHeight = 112.0
    static let minimumPeekHeight = 72.0
    static let minimumCompactHeight = 180.0
    static let minimumExpandedHeight = 240.0
    static let fallbackCompactHeight = 280.0
    static let fallbackExpandedHeight = 420.0
    /// Points per second; negative is an upward (expanding)
    /// drag, positive downward (collapsing).
    static let flingVelocityThreshold = 600.0
    /// iOS minimum touch target for the drag handle and the
    /// header chevron/close controls (Android used 48dp).
    static let minimumTouchTarget = 44.0
    /// Detent indicator dots on the handle.
    static let indicatorDotCount = 3

    /// Non-finite input becomes 0 rather than propagating
    /// through comparisons.
    static func sanitised(_ value: Double) -> Double {
        value.isFinite ? value : 0
    }

    /// Height for a detent within the available (safe-area /
    /// keyboard-adjusted) height. Ordering always holds:
    /// peek <= compact <= expanded <= available, except the
    /// no-geometry fallback (available == 0), which returns
    /// the origin's 112/280/420 so first layout has a size.
    static func height(
        for detent: DockedViewportDetent,
        geometry: DockedViewportGeometry,
        peekHeight: Double = defaultPeekHeight
    ) -> Double {
        let available = geometry.availableHeight
        let safePeek = max(minimumPeekHeight, sanitised(peekHeight))
        guard available > 0 else {
            switch detent {
            case .peek: return min(safePeek, fallbackCompactHeight)
            case .compact: return fallbackCompactHeight
            case .expanded: return fallbackExpandedHeight
            }
        }
        let expanded = min(
            available,
            max(minimumExpandedHeight, available * expandedFraction))
        let compact = min(
            expanded,
            max(minimumCompactHeight, available * compactFraction))
        switch detent {
        case .peek: return min(safePeek, compact)
        case .compact: return compact
        case .expanded: return expanded
        }
    }

    /// Velocity-aware snap on drag end. A fling moves one
    /// detent step in its direction from the nearest detent
    /// boundary; a slow release settles on the nearest
    /// detent. Non-finite velocity is treated as a slow
    /// release; non-finite height settles on compact.
    static func resolveSnapDetent(
        currentHeight: Double,
        velocityPointsPerSecond: Double,
        geometry: DockedViewportGeometry,
        peekHeight: Double = defaultPeekHeight
    ) -> DockedViewportDetent {
        let peekH = height(for: .peek, geometry: geometry, peekHeight: peekHeight)
        let compactH = height(for: .compact, geometry: geometry, peekHeight: peekHeight)
        let expandedH = height(for: .expanded, geometry: geometry, peekHeight: peekHeight)
        guard currentHeight.isFinite else { return .compact }
        let h = currentHeight
        let velocity = sanitised(velocityPointsPerSecond)
        if velocity <= -flingVelocityThreshold {
            return h < (peekH + compactH) * 0.5 ? .compact : .expanded
        }
        if velocity >= flingVelocityThreshold {
            return h > (compactH + expandedH) * 0.5 ? .compact : .peek
        }
        if h < (peekH + compactH) * 0.5 { return .peek }
        if h < (compactH + expandedH) * 0.5 { return .compact }
        return .expanded
    }

    /// Header chevron / collapse toggle: peek collapses,
    /// expanding restores the last non-peek detent, or
    /// compact (the opening detent) if none was recorded.
    static func togglePeek(
        current: DockedViewportDetent,
        lastNonPeekDetent: DockedViewportDetent
    ) -> DockedViewportDetent {
        guard current == .peek else { return .peek }
        return lastNonPeekDetent == .peek ? .compact : lastNonPeekDetent
    }

    /// The header chevron points up (expand) exactly when
    /// the dock is peeked, down (collapse) otherwise — one
    /// source of truth, so header and host cannot disagree.
    static func chevronPointsUp(detent: DockedViewportDetent) -> Bool {
        detent == .peek
    }

    /// Viewport-proportional cap for the object/avatar action
    /// sheet: long lists scroll inside it instead of covering
    /// the upper scene. Capped to the available height.
    static func actionSheetMaxHeight(
        geometry: DockedViewportGeometry
    ) -> Double {
        height(for: .expanded, geometry: geometry)
    }
}

/// What the SwiftUI shell must build for the docked host.
/// A plan, not a view: the shell consumes it in its own
/// parameters (DragGesture, VoiceOver adjustable action,
/// safe-area padding) — live wiring is a catch-up.
struct DockedViewportHostPlan: Equatable {
    var tool: DockedWorldTool
    var detent: DockedViewportDetent
    var height: Double
    var handleTouchHeight: Double
    var indicatorDotCount: Int
    var presentsScrim: Bool
    var viewportRemainsInteractive: Bool
    var chevronPointsUp: Bool
    /// VoiceOver label/state for the handle, e.g.
    /// "Docked panel, compact" with increment/decrement.
    var accessibilityLabel: String
    var accessibilityValue: String

    static func plan(
        tool: DockedWorldTool,
        detent: DockedViewportDetent,
        geometry: DockedViewportGeometry,
        peekHeight: Double = DockedViewportPolicy.defaultPeekHeight
    ) -> DockedViewportHostPlan {
        let docked = tool.hostKind == .dockedViewport
        return DockedViewportHostPlan(
            tool: tool,
            detent: detent,
            height: DockedViewportPolicy.height(
                for: detent, geometry: geometry, peekHeight: peekHeight),
            handleTouchHeight: DockedViewportPolicy.minimumTouchTarget,
            indicatorDotCount: DockedViewportPolicy.indicatorDotCount,
            presentsScrim: tool.presentsScrim,
            viewportRemainsInteractive: docked,
            chevronPointsUp: DockedViewportPolicy.chevronPointsUp(detent: detent),
            accessibilityLabel: "Docked panel",
            accessibilityValue: "\(detent)")
    }
}

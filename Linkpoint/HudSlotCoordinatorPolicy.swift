// Mirror cycle 474 (iOS catch-up for cycle 472): Android PR #238
// merge 8741f096 "hud-slot-coordinator-themed-chrome" (8f
// +700/-187), translated to iOS parameters: touch, single-window
// phone/tablet, safe areas, strict lifecycle. iOS has no system
// Back button, so Android's Back dismissal order becomes the
// single dismissal order for the close gesture / swipe-down /
// hardware-keyboard Escape, driven from ONE list (below).
//
// Credited prior iOS work, not duplicated: ThemedHudChip +
// ThemedToolChromeGeometry.hudChipColors (ThemedToolChrome.swift),
// ColorContrast + LinkpointScheme (Theme.swift), WorldToolsMenu
// chips, Minimap/MinimapView. This file adds only the PR #238
// delta as pure policy: measured top-slot clearance, mutually
// exclusive transient-overlay coordination, and themed HUD
// surface colours. Host wiring (WorldCockpit adopting the state,
// minimap 196 pt width + 48 pt targets at call sites) is catch-up.
//
// Android defects deliberately NOT copied (cycle 472 record):
//  - coordinator was not single-source (hand-duplicated Back/Zen
//    logic diverging from the model) -> `dismissalOrder` is the
//    one list every query and transition reads.
//  - sharedMedia was absent from the model -> it is a first-class
//    slot here, in Android's dismissal position.
//  - no viewport clamp on the top clearance -> clearance clamps
//    so the overlay still fits the viewport/safe area.
//  - contrast checked against an opaque reference, not the
//    composited surface -> alpha is composited over the backdrop
//    before the WCAG check.
//  - brittle source-string tests -> behaviour tests only.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

// MARK: - Slot geometry (Android WorldHudCoordinator constants)

enum HudSlotGeometry {
    /// Vertical gutter below the measured top HUD stack
    /// (Android HUD_SLOT_VERTICAL_GUTTER = 8.dp).
    static let verticalGutter: Double = 8
    /// Floor for the top bar so persistent top-end controls (Zen
    /// toggle, MCP kill switch) are cleared before the first
    /// measurement (Android HUD_MIN_TOP_BAR_HEIGHT = 58.dp).
    static let minTopBarHeight: Double = 58
    /// Minimap overlay width (PR #238: 176 -> 196).
    static let minimapWidth: Double = 196
    /// Minimum touch target for HUD controls (PR #238 raises
    /// 32/36 dp targets to 48; above the 44 pt HIG floor).
    static let minTouchTarget: Double = 48

    /// Top offset for floating drawers, minimap, autopilot strip
    /// and MCP approval cards: below the measured top HUD stack
    /// (floored at `minTopBarHeight`) plus the gutter, inside the
    /// safe area. When the viewport and overlay heights are known
    /// the result is clamped so the overlay's bottom edge stays
    /// inside the viewport (never above the safe-area top).
    static func topClearance(
        measuredTopHudHeight: Double,
        safeAreaTop: Double = 0,
        viewportHeight: Double? = nil,
        overlayHeight: Double? = nil,
        gutter: Double = verticalGutter,
        minTopBarHeight: Double = minTopBarHeight
    ) -> Double {
        let measured = max(measuredTopHudHeight, 0)
        var clearance = safeAreaTop + max(measured, minTopBarHeight) + gutter
        if let viewportHeight, let overlayHeight {
            let latestStart = viewportHeight - max(overlayHeight, 0)
            clearance = min(clearance, max(latestStart, safeAreaTop))
        }
        return max(clearance, safeAreaTop)
    }
}

// MARK: - Transient overlay coordination

/// One mutually exclusive tool drawer slot (Android
/// ActiveWorldTool; `.none` is represented by nil).
enum HudToolSlot: Equatable, CaseIterable {
    case ao
    case areaSearch
    case bodyShape
    case buildStudio
    case diagnostics
    case gestures
    case lovenseControl
    case mcpCenter
    case phototools
    case poser
    case quickPrefs
    case rlvaAudit
    case toolsMenu
    case voiceMixer
}

/// One dismissible transient overlay, in dismissal priority
/// order. This list is the single source: `anyTransientOverlayOpen`,
/// `hasDismissibleOverlay` and `dismissTopOverlay()` all read it,
/// so they cannot diverge the way Android's hand-duplicated
/// Back/Zen branches did.
enum HudOverlaySlot: Equatable, CaseIterable {
    case diagnosticPick
    case hudEditLayout
    case hoverPopover
    case hudMenu
    case cameraControls
    case sharedMedia
    case selectedPick
    case activeTool
}

/// Immutable coordination model for mutually exclusive transient
/// HUD overlays over the 3D viewport (Android
/// WorldHudOverlayState + the sharedMedia slot Android left out).
///
/// Rules (PR #238):
/// - Expanding camera controls closes any tool drawer / pick.
/// - Opening a tool drawer or pick collapses camera controls and
///   the hover popover.
/// - Dismissal order: diagnostic > edit > hover > menu > camera
///   > sharedMedia > pick > tool.
/// - Zen mode resets everything.
struct HudOverlayState: Equatable {
    var activeTool: HudToolSlot? = nil
    var hasSelectedPick = false
    var camControlsExpanded = false
    var showHoverPopover = false
    var hudMenuOpen = false
    var hudEditLayoutMode = false
    var diagnosticPickMode = false
    var hasSharedMediaTarget = false

    /// The dismissal priority list — the single source of truth.
    static let dismissalOrder: [HudOverlaySlot] = [
        .diagnosticPick, .hudEditLayout, .hoverPopover, .hudMenu,
        .cameraControls, .sharedMedia, .selectedPick, .activeTool,
    ]

    func isOpen(_ slot: HudOverlaySlot) -> Bool {
        switch slot {
        case .diagnosticPick: return diagnosticPickMode
        case .hudEditLayout: return hudEditLayoutMode
        case .hoverPopover: return showHoverPopover
        case .hudMenu: return hudMenuOpen
        case .cameraControls: return camControlsExpanded
        case .sharedMedia: return hasSharedMediaTarget
        case .selectedPick: return hasSelectedPick
        case .activeTool: return activeTool != nil
        }
    }

    /// Highest-priority open overlay, if any.
    var topOverlay: HudOverlaySlot? {
        Self.dismissalOrder.first { isOpen($0) }
    }

    var anyTransientOverlayOpen: Bool { topOverlay != nil }
    var hasDismissibleOverlay: Bool { topOverlay != nil }

    private func closing(_ slot: HudOverlaySlot) -> HudOverlayState {
        var next = self
        switch slot {
        case .diagnosticPick: next.diagnosticPickMode = false
        case .hudEditLayout: next.hudEditLayoutMode = false
        case .hoverPopover: next.showHoverPopover = false
        case .hudMenu: next.hudMenuOpen = false
        case .cameraControls: next.camControlsExpanded = false
        case .sharedMedia: next.hasSharedMediaTarget = false
        case .selectedPick: next.hasSelectedPick = false
        case .activeTool: next.activeTool = nil
        }
        return next
    }

    /// Dismiss exactly the top overlay (close gesture / Escape);
    /// no-op when nothing is open.
    func dismissTopOverlay() -> HudOverlayState {
        guard let top = topOverlay else { return self }
        return closing(top)
    }

    func openTool(_ tool: HudToolSlot?) -> HudOverlayState {
        guard let tool else {
            var next = self
            next.activeTool = nil
            return next
        }
        var next = self
        next.activeTool = tool
        next.hasSelectedPick = false
        next.camControlsExpanded = false
        next.showHoverPopover = false
        return next
    }

    func toggleTool(_ tool: HudToolSlot) -> HudOverlayState {
        activeTool == tool ? openTool(nil) : openTool(tool)
    }

    func openPick() -> HudOverlayState {
        var next = self
        next.hasSelectedPick = true
        next.activeTool = nil
        next.camControlsExpanded = false
        next.showHoverPopover = false
        return next
    }

    func dismissPick() -> HudOverlayState { closing(.selectedPick) }

    func setCameraControlsExpanded(_ expanded: Bool) -> HudOverlayState {
        var next = self
        if expanded {
            next.camControlsExpanded = true
            next.activeTool = nil
            next.hasSelectedPick = false
        } else {
            next.camControlsExpanded = false
            next.showHoverPopover = false
        }
        return next
    }

    func setHoverPopoverVisible(_ visible: Bool) -> HudOverlayState {
        var next = self
        next.showHoverPopover = visible
        return next
    }

    func setSharedMediaTarget(present: Bool) -> HudOverlayState {
        var next = self
        next.hasSharedMediaTarget = present
        return next
    }

    /// Zen mode: every transient overlay closes (same list, so
    /// Zen can never drift from dismissal again).
    func resetForZenMode() -> HudOverlayState { HudOverlayState() }
}

// MARK: - Themed HUD surface colours (Android hudSurfaceColors)

enum HudSurfaceColors {
    /// WCAG AA foreground + composited background for a themed HUD
    /// surface. Reference background follows Android: container
    /// override wins; LCARS sits on pure black; bottom-terminal /
    /// Pip-Boy on the scheme background; Liquid Glass on
    /// surfaceContainerHigh; otherwise the panel container colour
    /// the caller resolved from the pack. Unlike Android, a
    /// translucent container is composited over `backdrop` (what
    /// actually shows through — the 3D viewport) before the
    /// contrast check, and the returned background is that
    /// composited colour.
    static func resolve(
        navChrome: NavChrome,
        scheme: LinkpointScheme,
        panelContainer: LinkpointRGB,
        containerOverride: LinkpointRGB? = nil,
        contentOverride: LinkpointRGB? = nil,
        containerAlpha: Double = 1,
        backdrop: LinkpointRGB? = nil
    ) -> (foreground: LinkpointRGB, background: LinkpointRGB) {
        let reference: LinkpointRGB
        if let containerOverride {
            reference = containerOverride
        } else {
            switch navChrome {
            case .lcarsSplitFrame:
                reference = .black
            case .bottomTerminal, .pipBoy:
                reference = scheme.background
            case .liquidGlass:
                reference = scheme.surfaceContainerHigh
            default:
                reference = panelContainer
            }
        }
        let alpha = min(max(containerAlpha, 0), 1)
        let background: LinkpointRGB
        if alpha < 1, let backdrop {
            background = ColorContrast.blend(backdrop, reference, fraction: alpha)
        } else {
            background = reference
        }
        let foreground = ColorContrast.bestOnColor(
            container: background,
            preferred: contentOverride ?? scheme.onSurface,
            alternate: scheme.onSurface,
            minRatio: ColorContrast.wcagAAText
        )
        return (foreground, background)
    }
}

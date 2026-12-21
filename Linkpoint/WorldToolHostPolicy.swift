// Mirror cycle 534 (iOS): Android PR #370 merge
// f342236a2f2bed6162186dde506cda40664b8666 "Split world tools
// into dockable viewport and flat modal sheet hosts" (head
// 8cf88b10, 17f +1056/-769). Live 3D visual editors move to a
// non-modal bottom-docked viewport host (no scrim, upper
// viewport touch passes through to the renderer, single drag
// pill, safe-area + keyboard insets, viewport-relative max
// height); utility/menu drawers stay in a flat modal sheet
// host. Hosted panels render embedded: no outer surface,
// border, shadow, elevation or outer padding, while header,
// divider, pane title, header focus and scrollable body are
// retained. Fixed 420-460 height caps are removed in favour
// of scrollable bodies bounded by the host; several docked
// tools gain a 48pt collapse/expand header toggle; the
// system-dialog sheet max height becomes viewport-relative.
//
// iOS PARAMETERS (translation, never Android/macOS copy):
// single-window touch shell — the docked host is a bottom
// safe-area inset overlay above the home indicator, NOT a
// SwiftUI .sheet (a sheet is modal and would block viewport
// orbit gestures); utility tools use a real .sheet with
// presentation detents and the system grabber. Keyboard
// avoidance is the keyboard layout guide / safe-area keyboard
// inset, applied to docked, modal, camera-controls,
// shared-media and places surfaces alike. Collapse state is
// per-tool SceneStorage so it survives scene recreation but
// not a cold relaunch contract. Touch targets stay >= 44pt
// (origin uses 48). Credited, not duplicated:
// DockedPanelHostViews (existing docked panel views),
// ThemedToolChrome (existing panel chrome),
// HudMeasuredSlotPolicy (cycle 528 measured HUD slots — this
// policy owns tool-host routing/geometry, not HUD slots),
// UnifiedShapeEditorPolicy (cycle 531 shape-editor state
// inside the docked Body Shape host).
//
// Origin defects recorded, not copied: (1) chat bar hidden by
// presentationMode alone, so it vanished while the dock was
// suspended by a pick/snapshot/zen — here chat hides only
// when the dock is actually resolved visible; (2) dock max
// height max(0.56H, 240) can exceed a short landscape
// viewport and ignores keyboard/safe-area — here it is
// clamped to the available height; (3) voice mixer routed to
// the modal host even when the split cockpit owns it,
// presenting an empty sheet — here that resolves to no host
// with an explicit reason; (4) EEP editor docked without the
// collapse toggle its docked siblings gained — here every
// docked tool is collapsible; (5) removing fixed caps left
// standalone (non-embedded) drawers unbounded — here every
// hosted body is scrollable AND host-bounded; (6) decorative
// drag pill with no gesture or semantics — here the pill is
// accessibility-hidden and the collapse toggle is the
// accessible control; (7) system-dialog fallback 480 with an
// unknown window height could exceed the window — kept only
// as the unknown-height fallback, clamped whenever the
// height is known. Source-text tests in the origin are not
// copied; these are behavioural contracts.

import Foundation

/// How a world tool is presented. Origin:
/// WorldToolPresentationMode { NONE, DOCKED_VIEWPORT,
/// MODAL_SHEET }.
public enum WorldToolPresentationMode: String, CaseIterable, Sendable {
    case none
    case dockedViewport
    case modalSheet
}

/// The single active world tool. Origin: ActiveWorldTool with
/// a presentationMode per entry; exactly one tool is active
/// at a time (no stacking).
public enum WorldTool: String, CaseIterable, Sendable {
    case none
    case toolsMenu
    case quickPrefs
    case ao
    case phototools
    case eepEditor
    case poser
    case bodyShape
    case voiceMixer
    case rlvaAudit
    case lovenseControl
    case buildStudio
    case avatarHealth
    case animationExplorer

    public var presentationMode: WorldToolPresentationMode {
        switch self {
        case .none:
            return .none
        case .phototools, .eepEditor, .poser, .bodyShape, .buildStudio,
             .animationExplorer:
            // Live visual editors: the 3D viewport must stay
            // visible and orbitable while they are open.
            return .dockedViewport
        case .toolsMenu, .quickPrefs, .ao, .voiceMixer,
             .rlvaAudit, .lovenseControl, .avatarHealth:
            return .modalSheet
        }
    }

    /// Every docked tool is collapsible (origin defect 4:
    /// EEP shipped without the toggle). Modal tools use
    /// sheet detents instead of a collapse toggle.
    public var isCollapsible: Bool {
        presentationMode == .dockedViewport
    }

    /// SceneStorage key for the per-tool collapse state.
    public var collapseStorageKey: String {
        "worldToolDockCollapsed.\(rawValue)"
    }
}

/// Why a tool with a presentation mode is not currently
/// hosted. The tool selection itself is retained across
/// suspension (origin behaviour); only hosting pauses.
public enum WorldToolSuspension: String, Sendable {
    case zenMode
    case pickPresent
    case snapshotPreview
    /// Split cockpit already owns the voice mixer; presenting
    /// the modal host would show an empty sheet (defect 3).
    case splitCockpitOwnsVoice
}

public struct WorldToolHostContext: Sendable {
    public var zenMode: Bool
    public var pickPresent: Bool
    public var snapshotPreview: Bool
    public var splitCockpitDocked: Bool
    public var chatBarVisible: Bool

    public init(
        zenMode: Bool = false,
        pickPresent: Bool = false,
        snapshotPreview: Bool = false,
        splitCockpitDocked: Bool = false,
        chatBarVisible: Bool = true
    ) {
        self.zenMode = zenMode
        self.pickPresent = pickPresent
        self.snapshotPreview = snapshotPreview
        self.splitCockpitDocked = splitCockpitDocked
        self.chatBarVisible = chatBarVisible
    }
}

public struct WorldToolHostResolution: Equatable, Sendable {
    /// Host actually presented; .none when suspended or no
    /// tool is active.
    public var host: WorldToolPresentationMode
    public var suspension: WorldToolSuspension?
    /// Chat bar shows only when it was visible and no docked
    /// host is actually on screen (origin defect 1).
    public var chatBarShown: Bool
    /// Docked host has no scrim and lets upper-viewport touch
    /// reach the renderer; modal sheet blocks it.
    public var viewportTouchPassesThrough: Bool
    public var scrimShown: Bool
}

public enum WorldToolHostPolicy {
    // Origin constants (dp -> pt, same numeric values).
    public static let dockMaxHeightFraction = 0.56
    public static let dockMinHeight = 240.0
    public static let dockMaxWidth = 560.0
    public static let hostHorizontalPadding = 12.0
    public static let hostBottomPadding = 12.0
    public static let dragPillWidth = 36.0
    public static let dragPillHeight = 4.0
    public static let dragPillTopPadding = 10.0
    public static let dragPillBottomPadding = 4.0
    public static let collapseToggleMinTarget = 48.0
    public static let systemDialogMaxHeightFraction = 0.65
    public static let systemDialogMinHeight = 240.0
    public static let systemDialogUnknownHeightFallback = 480.0
    public static let collapseLabel = "Collapse tool panel"
    public static let expandLabel = "Expand tool panel"

    public static func resolve(
        tool: WorldTool,
        context: WorldToolHostContext
    ) -> WorldToolHostResolution {
        let mode = tool.presentationMode
        var suspension: WorldToolSuspension?
        if mode != .none {
            if context.zenMode {
                suspension = .zenMode
            } else if context.pickPresent {
                suspension = .pickPresent
            } else if context.snapshotPreview {
                suspension = .snapshotPreview
            } else if tool == .voiceMixer && context.splitCockpitDocked {
                suspension = .splitCockpitOwnsVoice
            }
        }
        let host: WorldToolPresentationMode =
            (mode == .none || suspension != nil) ? .none : mode
        return WorldToolHostResolution(
            host: host,
            suspension: suspension,
            chatBarShown: context.chatBarVisible && host != .dockedViewport,
            viewportTouchPassesThrough: host != .modalSheet,
            scrimShown: host == .modalSheet
        )
    }

    /// Switching tools never stacks hosts: the new tool's
    /// mode fully replaces the old host. Closing (selecting
    /// .none) clears hosting and restores the chat bar.
    public static func resolveTransition(
        from: WorldTool,
        to: WorldTool,
        context: WorldToolHostContext
    ) -> WorldToolHostResolution {
        _ = from
        return resolve(tool: to, context: context)
    }

    /// Docked host max height: origin max(0.56H, 240),
    /// clamped to the height actually available above the
    /// home-indicator safe area and the keyboard (defect 2).
    /// A collapsed dock is header-only and ignores this cap.
    public static func dockMaxHeight(
        viewportHeight: Double,
        safeAreaBottom: Double = 0,
        keyboardHeight: Double = 0
    ) -> Double {
        guard viewportHeight > 0 else { return 0 }
        let available = viewportHeight
            - max(0, safeAreaBottom) - max(0, keyboardHeight)
        guard available > 0 else { return 0 }
        let desired = max(
            viewportHeight * dockMaxHeightFraction,
            min(dockMinHeight, viewportHeight)
        )
        return min(desired, available)
    }

    /// Docked host width: full width minus host padding,
    /// capped at 560 (origin widthIn max when docked).
    public static func dockWidth(viewportWidth: Double) -> Double {
        guard viewportWidth > 0 else { return 0 }
        return min(
            max(0, viewportWidth - 2 * hostHorizontalPadding),
            dockMaxWidth
        )
    }

    /// System-dialog sheet max height: origin
    /// max(0.65H, 240) with a 480 unknown-height fallback,
    /// clamped to the available height when H is known
    /// (defect 7).
    public static func systemDialogMaxHeight(
        windowHeight: Double,
        safeAreaBottom: Double = 0,
        keyboardHeight: Double = 0
    ) -> Double {
        guard windowHeight > 0 else {
            return systemDialogUnknownHeightFallback
        }
        let available = windowHeight
            - max(0, safeAreaBottom) - max(0, keyboardHeight)
        guard available > 0 else { return 0 }
        let desired = max(
            windowHeight * systemDialogMaxHeightFraction,
            min(systemDialogMinHeight, windowHeight)
        )
        return min(desired, available)
    }
}

/// Flat embedded chrome contract. Origin:
/// ThemedToolPanel(embeddedInSheet:) omits the outer Surface,
/// border, shadow/elevation and outer padding, retaining
/// paneTitle semantics, header/divider, header focus
/// requester and scrollableBody. Exactly one drag pill /
/// grabber exists per host, owned by the host, never by the
/// embedded panel (single-chrome rule).
public struct WorldToolChrome: Equatable, Sendable {
    public var embeddedInSheet: Bool
    public var outerSurface: Bool
    public var outerBorder: Bool
    public var outerShadow: Bool
    public var outerPadding: Double
    public var headerShown: Bool
    public var paneTitleRetained: Bool
    public var headerFocusRetained: Bool
    public var scrollableBody: Bool
    /// Body is always bounded by the host max height, even
    /// standalone (origin defect 5).
    public var hostBoundedBody: Bool
    public var panelDragPillShown: Bool

    public static func resolve(
        embeddedInSheet: Bool,
        standaloneOuterPadding: Double
    ) -> WorldToolChrome {
        WorldToolChrome(
            embeddedInSheet: embeddedInSheet,
            outerSurface: !embeddedInSheet,
            outerBorder: !embeddedInSheet,
            outerShadow: !embeddedInSheet,
            outerPadding: embeddedInSheet
                ? 0 : max(0, standaloneOuterPadding),
            headerShown: true,
            paneTitleRetained: true,
            headerFocusRetained: true,
            scrollableBody: true,
            hostBoundedBody: true,
            panelDragPillShown: false
        )
    }

    /// Close-button label: explicit override wins when
    /// non-blank after trimming, else "Close <title>"
    /// (origin closeContentDescription).
    public static func closeLabel(
        title: String,
        override: String?
    ) -> String {
        if let override {
            let trimmed = override.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            if !trimmed.isEmpty { return trimmed }
        }
        return "Close \(title)"
    }
}

/// Surfaces that must avoid the keyboard and respect the
/// bottom safe area. Origin added imePadding() +
/// navigationBarsPadding() to the docked host, tool modal,
/// camera-controls sheet, shared-media sheet and places
/// drawer; iOS translation is keyboard-guide + home-indicator
/// safe-area insets on every one of them.
public enum WorldToolInsetSurface: String, CaseIterable, Sendable {
    case dockedToolHost
    case modalToolSheet
    case cameraControlsSheet
    case sharedMediaSheet
    case placesDrawer

    public var requiresKeyboardAvoidance: Bool { true }
    public var requiresBottomSafeArea: Bool { true }
}

/// Collapse contract for docked tools: header, toggle and
/// close stay visible; only the body hides. The toggle is
/// the accessible control (>= 48pt target, explicit label);
/// the drag pill is decorative and accessibility-hidden
/// (origin defect 6).
public struct WorldToolCollapse: Equatable, Sendable {
    public var collapsed: Bool
    public var bodyShown: Bool
    public var headerShown: Bool
    public var toggleLabel: String
    public var toggleMinTarget: Double
    public var dragPillAccessibilityHidden: Bool

    public static func resolve(
        tool: WorldTool,
        collapsed: Bool
    ) -> WorldToolCollapse? {
        guard tool.isCollapsible else { return nil }
        return WorldToolCollapse(
            collapsed: collapsed,
            bodyShown: !collapsed,
            headerShown: true,
            toggleLabel: collapsed
                ? WorldToolHostPolicy.expandLabel
                : WorldToolHostPolicy.collapseLabel,
            toggleMinTarget: WorldToolHostPolicy.collapseToggleMinTarget,
            dragPillAccessibilityHidden: true
        )
    }
}

// Mirror cycle 484 (iOS): Android PR #278 "Implement slot-managed
// World HUD and categorized bottom-sheet tool hub" (merge
// 7ba8e83b00402c58b68d4054ed9e5ce2b42d5e48, feature
// 4e861ba703a8d4098211570d48c1ef98158da4a8, head
// 979a28e958676a0fcc0378131f85dbec7e06ba45; 19 files
// +2243/-1947, WorldScreen.kt +1773/-1673), translated to iOS
// parameters: touch, single-window phone/tablet, safe areas,
// strict lifecycle. Pure Foundation policy; the SwiftUI host
// mounts it with .sheet (medium/large detents, swipe-down +
// close button — iOS has no system Back), leading/trailing
// corners (RTL-correct, like Android Start/End), and
// scenePhase backgrounding resetting transient reveal state.
//
// Credited prior iOS work, not duplicated: cycle 474
// HudSlotCoordinatorPolicy (PR #238 measured top clearance,
// mutually exclusive overlays, dismissal order, 48 pt targets,
// 196 pt minimap), WorldToolsMenu (cycle 347 flat chip drawer —
// superseded in shape by the categorized sheet model below),
// QuickPrefsViews, WorldMovementPad / WorldBottomEndCluster,
// MinimapView. This file adds only the PR #278 delta.
//
// Android defects deliberately NOT copied:
//  - chrome-coverage formula is an estimate that omits the
//    top-start mute chip / XR / release-keys chips, secondary
//    stats row, banner slot and paddings, yet is asserted as a
//    hard <=15% guarantee -> kept verbatim for parity but named
//    an estimate, with `additionalChromeArea` so a host can add
//    measured extras instead of trusting the constant.
//  - AUTO_HIDE never auto-hides: no idle timer, and the manual
//    revealed flag survives placement/zen/keyboard changes ->
//    reveal state here resets on placement change, zen, keyboard
//    and backgrounding (host supplies any idle timer).
//  - banner visibility gates were re-derived inline at the call
//    site (zen/DND/blank rules scattered) -> gates live in the
//    selector, one source.
//  - More destinations were stringly typed ("GESTURES", ...)
//    with silent fall-through -> typed enum, Android keys kept
//    only as the wire spelling.
//  - anyBottomSheetExpanded also counts pick/shared-media (not
//    sheets) -> named `anySheetOrPickExpanded`; minimap rule
//    itself is preserved exactly.
//  - brittle source-string contract tests -> behaviour tests.
// UNVERIFIED-ON-APPLE (no Xcode/swift on VM); Appetize owed.

import Foundation

// MARK: - Thumbstick placement (SavedAccountProfiles/Prefs/ViewerHost)

/// Bottom-corner placement for the movement pad and the opposing
/// Cam/Fly cluster. Persisted under `thumbstick_placement`
/// (Android Prefs key verbatim; iOS host stores it in
/// UserDefaults / @AppStorage).
enum ThumbstickPlacement: String, Equatable, CaseIterable {
    case left = "LEFT"
    case right = "RIGHT"
    case autoHide = "AUTO_HIDE"

    static let defaultsKey = "thumbstick_placement"

    var label: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        case .autoHide: return "Auto-Hide"
        }
    }

    var shortLabel: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        case .autoHide: return "Auto"
        }
    }

    /// Android `fromKey`: trim, case-insensitive, default LEFT
    /// for nil/unknown.
    static func fromKey(_ raw: String?) -> ThumbstickPlacement {
        guard let raw else { return .left }
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return allCases.first { $0.rawValue.caseInsensitiveCompare(key) == .orderedSame } ?? .left
    }

    var persistedKey: String { rawValue }
    var quickPrefsIdentifier: String { "quick_prefs_thumbstick_\(rawValue.lowercased())" }
}

// MARK: - Bottom slots (WorldHudSlotLayout)

enum HudBottomCorner: Equatable {
    case bottomLeading
    case bottomTrailing
}

struct WorldHudBottomSlots: Equatable {
    var movementPadCorner: HudBottomCorner
    var camFlyCorner: HudBottomCorner
    var autoHideWhenIdle: Bool
    var macroStripSlot: HudMacroStripSlot = .bottomCenterAboveChatBar
}

/// Slot registration for the collapsible pinned HUD tap macro strip so it
/// clears `WorldChatBar`, `WorldMovementPad`, and the seated `Stand` button.
enum HudMacroStripSlot: Equatable, Sendable {
    case bottomCenterAboveChatBar
    case hidden
}

enum WorldHudSlotLayout {
    private static let macroStripMaxWidthPt: Double = 380
    private static let macroStripSpacingAboveChatBarPt: Double = 8
    private static let seatedStandClearancePt: Double = 56

    static func resolve(_ placement: ThumbstickPlacement) -> WorldHudBottomSlots {
        switch placement {
        case .left:
            return WorldHudBottomSlots(movementPadCorner: .bottomLeading,
                                       camFlyCorner: .bottomTrailing,
                                       autoHideWhenIdle: false,
                                       macroStripSlot: .bottomCenterAboveChatBar)
        case .right:
            return WorldHudBottomSlots(movementPadCorner: .bottomTrailing,
                                       camFlyCorner: .bottomLeading,
                                       autoHideWhenIdle: false,
                                       macroStripSlot: .bottomCenterAboveChatBar)
        case .autoHide:
            return WorldHudBottomSlots(movementPadCorner: .bottomLeading,
                                       camFlyCorner: .bottomTrailing,
                                       autoHideWhenIdle: true,
                                       macroStripSlot: .bottomCenterAboveChatBar)
        }
    }

    /// Computes bottom padding for the collapsible HUD macro strip so it clears
    /// `WorldChatBar` and the seated `Stand` button without overlapping bottom chrome.
    static func macroStripBottomPadding(
        chatBarClearance: Double,
        isSeated: Bool,
        isCompactWidth: Bool
    ) -> Double {
        let base = max(chatBarClearance, 0) + macroStripSpacingAboveChatBarPt
        if isSeated && isCompactWidth {
            return base + seatedStandClearancePt
        }
        return base
    }

    /// Computes the horizontal width cap for the collapsible HUD macro strip
    /// inside the viewport so it never collides with leading/trailing clusters.
    static func macroStripMaxWidth(viewportWidth: Double, horizontalInset: Double = 16) -> Double {
        let available = max(viewportWidth - horizontalInset * 2, 160)
        return min(available, macroStripMaxWidthPt)
    }

    /// Joystick diameter: 112 pt compact phone (<600 pt wide),
    /// else 136 pt (Android WorldScreen).
    static func joystickDiameter(viewportWidth: Double) -> Double {
        viewportWidth < 600 ? 112 : 136
    }

    /// Android default-chrome coverage estimate, verbatim areas:
    /// top-start 210x48 + zen 48x48 + circular joystick +
    /// 48x48 style toggle + cam/fly 132x48 + chat bar
    /// (width-16, capped 680) x48. Estimate only (see header);
    /// pass measured extras via `additionalChromeArea`.
    static func defaultChromeCoverageFraction(
        viewportWidth: Double,
        viewportHeight: Double,
        joystickDiameter: Double? = nil,
        additionalChromeArea: Double = 0
    ) -> Double {
        guard viewportWidth > 0, viewportHeight > 0 else { return 1 }
        let diameter = joystickDiameter ?? Self.joystickDiameter(viewportWidth: viewportWidth)
        let radius = diameter * 0.5
        let chatBarWidth = min(max(viewportWidth - 16, 0), 680)
        let total = 210 * 48 + 48 * 48
            + Double.pi * radius * radius
            + 48 * 48 + 132 * 48 + chatBarWidth * 48
            + max(additionalChromeArea, 0)
        return min(max(total / (viewportWidth * viewportHeight), 0), 1)
    }
}

/// AUTO_HIDE reveal state. Android: 48 dp reveal button
/// (`world_movement_reveal_button`) / hide button
/// (`world_movement_hide_button`), joystick state reset to
/// neutral on toggle. iOS adds the resets Android omitted.
struct MovementPadRevealState: Equatable {
    var placement: ThumbstickPlacement
    private(set) var revealed: Bool = false

    var padVisible: Bool { placement != .autoHide || revealed }
    var revealButtonVisible: Bool { placement == .autoHide && !revealed }
    var hideButtonVisible: Bool { placement == .autoHide && revealed }

    mutating func reveal() { revealed = true }
    mutating func hide() { revealed = false }

    mutating func setPlacement(_ next: ThumbstickPlacement) {
        placement = next
        revealed = false
    }

    /// Zen entry, keyboard (IME) appearance, and app
    /// backgrounding all collapse the pad back to its reveal
    /// button; the host also neutralizes joystick input.
    mutating func resetTransient() { revealed = false }
}

// MARK: - Top-center banner queue (WorldHudBannerQueue)

/// Single-item top-center banner kinds, highest priority first.
enum TopCenterBannerKind: Equatable, CaseIterable {
    case hudAdjust
    case diagnosticPick
    case mcpApproval
    case lovenseConsent
    case renderFallback
    case autopilot
    case captureStatus
}

struct TopCenterBannerInputs: Equatable {
    var zenMode = false
    var hudEditLayoutMode = false
    var displayedHudPresent = false
    var diagnosticPickMode = false
    var mcpApprovalPending = false
    var doNotDisturb = false
    var lovenseEnabled = false
    var lovenseConsentPending = false
    var renderFallbackVisible = false
    var autopilotWaypointActive = false
    var autopilotActive = false
    var captureStatus: String?
}

enum WorldHudBannerQueue {
    /// Android call-site gates, encoded once: everything is
    /// suppressed in Zen except MCP approval (safety surface);
    /// Lovense consent also respects Do Not Disturb; capture
    /// status must be non-blank.
    static func selectHighestPriority(_ input: TopCenterBannerInputs) -> TopCenterBannerKind? {
        if !input.zenMode && input.hudEditLayoutMode && input.displayedHudPresent { return .hudAdjust }
        if !input.zenMode && input.diagnosticPickMode { return .diagnosticPick }
        if input.mcpApprovalPending { return .mcpApproval }
        if !input.zenMode && !input.doNotDisturb && input.lovenseEnabled && input.lovenseConsentPending {
            return .lovenseConsent
        }
        if !input.zenMode && input.renderFallbackVisible { return .renderFallback }
        if !input.zenMode && (input.autopilotWaypointActive || input.autopilotActive) { return .autopilot }
        if !input.zenMode, let status = input.captureStatus,
           !status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .captureStatus
        }
        return nil
    }
}

// MARK: - Four-slot scaffold + sheet/minimap rules

enum WorldHudSlotArchitecture {
    /// Safe-area insets apply unconditionally, Zen included
    /// (Android WindowInsets.safeDrawing on the HUD root).
    static let safeAreaInsetsUnconditional = true
    static let minTouchTarget: Double = 48
    static let topStartPills = ["Voice", "Quick", "Tools"]
    static let bannerMaxWidth: Double = 460
    static let toolsGridColumns = 3
    /// Bottom clearance above the persistent chat bar.
    static func bottomClearance(chatBarVisible: Bool) -> Double { chatBarVisible ? 70 : 16 }
    static func chatBarVisible(zenMode: Bool, pickPresent: Bool) -> Bool { !zenMode && !pickPresent }

    /// Cam/tools sheets present only outside Zen with no pick
    /// active (Android `!zenMode && pick == null`); swipe-down,
    /// close button and Escape all dismiss to no-tool.
    static func sheetPresentable(zenMode: Bool, pickPresent: Bool) -> Bool {
        !zenMode && !pickPresent
    }

    /// Android `anyBottomSheetExpanded` (pick/shared-media
    /// included, hence the honest name).
    static func anySheetOrPickExpanded(
        camControlsExpanded: Bool,
        activeToolPresent: Bool,
        pickPresent: Bool,
        sharedMediaPresent: Bool
    ) -> Bool {
        camControlsExpanded || activeToolPresent || pickPresent || sharedMediaPresent
    }

    /// Minimum unoccluded clear span before the banner falls
    /// back to symmetric margins (Android
    /// `HUD_TOP_BANNER_MIN_CLEAR_SPAN`).
    static let bannerMinClearSpan: Double = 200
    /// Wide-viewport threshold: compact widths keep symmetric
    /// margins and ignore trailing occlusion (Android
    /// `HUD_COMPACT_PHONE_MAX_WIDTH`, 600).
    static let bannerWideViewportMinWidth: Double = 600

    struct TopBannerSlotLayout: Equatable {
        var maxWidth: Double
        var endPadding: Double

        /// Leading edge centering the banner inside the clear
        /// span `[edgeMargin, viewportWidth - endPadding]`
        /// (Android `WorldHudSlotLayout.solveTopSlots`).
        func bannerLeft(viewportWidth: Double, edgeMargin: Double = 12) -> Double {
            let clearSpanEnd = max(viewportWidth - endPadding, edgeMargin)
            let clearSpanWidth = max(clearSpanEnd - edgeMargin, 0)
            return edgeMargin + max(clearSpanWidth - maxWidth, 0) * 0.5
        }
    }

    /// Clear-span layout for the top-center banner (Android
    /// `computeTopBannerSlotLayout`, 2d50431e): on wide
    /// viewports the banner centers within the span left of
    /// the minimap / trailing drawer instead of shrinking
    /// around the viewport center. A clear span under
    /// `bannerMinClearSpan` (expanded full-width panel) falls
    /// back to symmetric margins at the default cap so
    /// safety-critical banners stay readable.
    static func topBannerSlotLayout(
        viewportWidth: Double,
        minimapVisible: Bool,
        minimapWidth: Double,
        edgeMargin: Double = 12,
        minimapEndPadding: Double = 10,
        gutter: Double = 8,
        trailingOcclusionWidth: Double = 0
    ) -> TopBannerSlotLayout {
        let width = viewportWidth.isFinite ? max(viewportWidth, 0) : 0
        let defaultMax = min(max(width - edgeMargin * 2, 0), bannerMaxWidth)
        let minimapOcclusion = minimapVisible && width >= bannerWideViewportMinWidth
            ? minimapEndPadding + max(minimapWidth, 0) + gutter
            : 0
        let effectiveOcclusion = max(minimapOcclusion, trailingOcclusionWidth)
        if effectiveOcclusion <= 0 || width < bannerWideViewportMinWidth {
            return TopBannerSlotLayout(maxWidth: defaultMax, endPadding: edgeMargin)
        }
        let endPadding = max(edgeMargin, effectiveOcclusion)
        let clearSpanWidth = max(width - edgeMargin - endPadding, 0)
        if clearSpanWidth < bannerMinClearSpan {
            return TopBannerSlotLayout(maxWidth: defaultMax, endPadding: edgeMargin)
        }
        return TopBannerSlotLayout(
            maxWidth: min(defaultMax, clearSpanWidth),
            endPadding: endPadding
        )
    }

    /// Floating minimap auto-hides while any sheet/pick is up,
    /// and never shows in Zen.
    static func showMinimap(zenMode: Bool, anySheetOrPickExpanded: Bool) -> Bool {
        !zenMode && !anySheetOrPickExpanded
    }
}

// MARK: - Categorized World Tools sheet

enum WorldToolsSection: Equatable, CaseIterable {
    case inWorldDaily
    case safetyAndIntegrations
    case openInMore

    var title: String {
        switch self {
        case .inWorldDaily: return "In-World Daily"
        case .safetyAndIntegrations: return "Safety & Integrations"
        case .openInMore: return "Open in More"
        }
    }
}

/// Typed More destinations (Android string keys kept as spelling).
enum MoreDestination: String, Equatable, CaseIterable {
    case gestures = "GESTURES"
    case areaSearch = "AREA_SEARCH"
    case mcpAgent = "MCP_AGENT"
    case diagnostics = "DIAGNOSTICS"

    /// Opening one sets the return tab to World (1-tap
    /// `more_return_tab_chip` back).
    var returnsToWorld: Bool { true }
}

struct WorldToolsVisibility: Equatable {
    var poserEnabled = false
    var minimapVisible = false
    var aoEnabled = false
    var aoSlotShortLabel: String?
    var statsVisible = false
    var developerMode = false
    var rlvaEnabled = false
    var rlvaRestrictionCount = 0
    var lovenseEnabled = false
    var lovensePanicStopped = false
    var mcpRunning = false
    var mcpKillSwitchEngaged = false

    var hasSafetyIntegrations: Bool {
        rlvaEnabled || lovenseEnabled || mcpRunning || mcpKillSwitchEngaged
    }
}

struct WorldToolItem: Equatable {
    var section: WorldToolsSection
    var label: String
    var identifier: String
    var moreDestination: MoreDestination?
}

enum WorldToolsSheetModel {
    static let sheetIdentifier = "world_tools_drawer"
    static let contentIdentifier = "world_tools_bottom_sheet_content"
    static let closeIdentifier = "world_tools_close_button"
    static let title = "World Tools"

    /// Visible items in Android order. Daily is a 3-column grid;
    /// Inspect is developer-only; the searchable teleport-history
    /// dropdown expands under Teleports (host-mounted). Safety
    /// pills appear only when enabled/active (<=2 taps from HUD);
    /// Panic Stop rides with Lovense, Kill Switch with MCP
    /// running-or-engaged. Duplicate stand/camera-mode chips are
    /// gone: stand lives in the bottom thumb zone, camera modes
    /// in the Cam sheet.
    static func visibleItems(_ v: WorldToolsVisibility) -> [WorldToolItem] {
        var items: [WorldToolItem] = [
            .init(section: .inWorldDaily, label: "Photo", identifier: "world_phototools_chip"),
            .init(section: .inWorldDaily,
                  label: v.poserEnabled ? "Poser · ON" : "Poser",
                  identifier: "world_poser_chip"),
            .init(section: .inWorldDaily,
                  label: v.minimapVisible ? "Mini-Map · ON" : "Mini-Map",
                  identifier: "world_minimap_chip"),
            .init(section: .inWorldDaily,
                  label: v.aoEnabled ? "AO · \(v.aoSlotShortLabel ?? "")" : "AO",
                  identifier: "world_ao_chip"),
            .init(section: .inWorldDaily, label: "Quick-Touch", identifier: "world_quick_touch_chip"),
            .init(section: .inWorldDaily, label: "Teleports", identifier: "world_teleports_chip"),
            .init(section: .inWorldDaily, label: "Body Shape", identifier: "world_body_shape_chip"),
            .init(section: .inWorldDaily,
                  label: v.statsVisible ? "Stats · ON" : "Stats",
                  identifier: "world_stats_toggle_chip"),
        ]
        if v.developerMode {
            items.append(.init(section: .inWorldDaily, label: "Inspect 3D",
                               identifier: "world_inspect_3d_button"))
        }
        if v.rlvaEnabled {
            items.append(.init(section: .safetyAndIntegrations,
                               label: v.rlvaRestrictionCount > 0
                                   ? "RLVa (\(v.rlvaRestrictionCount))" : "RLVa",
                               identifier: "world_rlva_badge"))
        }
        if v.lovenseEnabled {
            items.append(.init(section: .safetyAndIntegrations,
                               label: v.lovensePanicStopped ? "Lovense · Paused" : "Lovense",
                               identifier: "world_lovense_badge"))
            items.append(.init(section: .safetyAndIntegrations, label: "Panic Stop",
                               identifier: "world_lovense_panic_stop_chip"))
        }
        if v.mcpRunning || v.mcpKillSwitchEngaged {
            items.append(.init(section: .safetyAndIntegrations, label: "Kill Switch",
                               identifier: "world_mcp_kill_switch_chip"))
        }
        items += [
            .init(section: .openInMore, label: "Gestures",
                  identifier: "world_gestures_chip", moreDestination: .gestures),
            .init(section: .openInMore, label: "Area Search",
                  identifier: "world_area_search_chip", moreDestination: .areaSearch),
            .init(section: .openInMore, label: "MCP Agent",
                  identifier: "world_mcp_agent_chip", moreDestination: .mcpAgent),
            .init(section: .openInMore, label: "Diagnostics",
                  identifier: "world_diagnostics_more_chip", moreDestination: .diagnostics),
        ]
        return items
    }
}

// MARK: - Cam sheet (replaces floating camera/hover panels)

enum CamSheetModel {
    static let sheetIdentifier = "world_cam_bottom_sheet"
    static let title = "Camera & Hover"
    static let sections = ["Camera Mode", "Angle Presets", "Zoom & Pitch", "Hover Height"]
    /// Mode chips in Android order (ORBIT/FOCUS/FREE_PAN/
    /// MOUSELOOK labels).
    static let modeIdentifiers = [
        "world_cam_mode_follow", "world_cam_mode_free_orbit",
        "world_cam_mode_pan_only", "world_cam_mode_mouselook",
    ]
    /// Bookmarks row only when saved bookmarks exist; Set Angle /
    /// My Angle always present.
    static func bookmarkIdentifiers(bookmarkIds: [String]) -> [String] {
        bookmarkIds.map { "world_cam_bookmark_\($0)" }
    }

    // Hover height: single canonical location, range -0.5...0.5 m,
    // snap-to-zero inside 0.015, reset enabled beyond 0.004,
    // +/- step 0.01 with immediate sync.
    static let hoverRange: ClosedRange<Double> = -0.5 ... 0.5
    static func snappedHover(_ value: Double) -> Double {
        let clamped = min(max(value, hoverRange.lowerBound), hoverRange.upperBound)
        return abs(clamped) < 0.015 ? 0 : clamped
    }

    static func hoverResetEnabled(_ value: Double) -> Bool { abs(value) > 0.004 }
    static func steppedHover(_ value: Double, direction: Int) -> Double {
        snappedHover(value + (direction < 0 ? -0.01 : 0.01))
    }
}

// MARK: - Quick Prefs deduplication

enum QuickPrefsModel {
    static let subtitle = "Presence · Thumbstick · Lighting · Graphics"
    /// Retained sections; Movement Style, Joystick Axis Mode,
    /// Always Run, Flight Mode, Hover Height and Camera Presets
    /// were removed as duplicates (canonical homes: movement pad
    /// toggle, Cam sheet).
    static let retainedSections = [
        "Presence", "Thumbstick Placement", "Sky & Lighting", "Graphics & Performance",
    ]
    static let removedDuplicateIdentifiers = [
        "quick_prefs_movement_style_", "quick_prefs_hover_height_slider",
        "quick_prefs_camera_preset_", "quick_prefs_fly_toggle",
    ]
}
